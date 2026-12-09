# ============================================================
#  Corregir-Ficha-SOR-03-12.ps1
#  Guía de corrección de la ficha del 03/12/2026 ·
#  Usuarios locales, plantillas y derechos.
#
#  Dónde se ejecuta: en el CLIENTE Windows 10, con sesión de
#  SOR\Administrator, SRV-DC01-XX encendido y FUERA de cualquier
#  sesión remota. Si se abre PowerShell como administrador, puede
#  comprobar también el intento de inicio de sesión de comercial4.
#
#  Es una GUÍA para el alumnado: muestra en la consola qué está bien
#  ([OK]) y qué falta o está mal ([FALLO]) y guarda lo mismo en un
#  .txt en el Escritorio. Lo que un script no puede comprobar sale
#  como [MANUAL]: no se simula ni cuenta en el total.
# ============================================================

$ErrorActionPreference = 'Stop'

$lineas = New-Object System.Collections.Generic.List[string]
$script:ok = 0
$script:total = 0

function Escribe($texto) {
    $lineas.Add($texto)
    $color = if ($texto -like '`[OK`]*') { 'Green' }
             elseif ($texto -like '`[FALLO`]*' -or $texto -like '`[ERROR`]*') { 'Red' }
             elseif ($texto -like '`[AVISO`]*') { 'Yellow' }
             elseif ($texto -like '`[MANUAL`]*' -or $texto -like '`[OPCIONAL`]*') { 'Magenta' }
             elseif ($texto -like '==*') { 'Cyan' }
             else { 'Gray' }
    Write-Host $texto -ForegroundColor $color
}

function Mensaje($err) { ($err.Exception.Message -split "`r?`n")[0] }

# Comprobación que cuenta para el total
function Comprueba($descripcion, [scriptblock]$prueba) {
    $script:total++
    try {
        $r = & $prueba
        if ($r -eq $true) { $script:ok++; Escribe "[OK]    $descripcion" }
        elseif ($r -is [string]) { Escribe "[FALLO] $descripcion -> $r" }
        else { Escribe "[FALLO] $descripcion" }
    } catch {
        Escribe "[FALLO] $descripcion -> $(Mensaje $_)"
    }
}

# Comprobación de una parte opcional: informa, pero no cuenta
function Opcional($descripcion, [scriptblock]$prueba) {
    try {
        $r = & $prueba
        if ($r -eq $true) { Escribe "[OPCIONAL] $descripcion -> hecho" }
        else { Escribe "[OPCIONAL] $descripcion -> $r" }
    } catch {
        Escribe "[OPCIONAL] $descripcion -> $(Mensaje $_)"
    }
}

# Lo que no se puede comprobar con un script
function Manual($texto) { Escribe "[MANUAL] $texto" }

function Titulo($texto) { Escribe ""; Escribe "== $texto ==" }

function Existe-GPO($nombre) {
    try { Get-GPO -Name $nombre -ErrorAction Stop | Out-Null; $true } catch { $false }
}

# Miembros de un grupo local por su SID. Get-LocalGroupMember falla en algunos
# Windows 10 si el grupo tiene cuentas huérfanas; en ese caso se lee con ADSI.
function Miembros-Locales($sid) {
    try {
        Get-LocalGroupMember -SID $sid | ForEach-Object {
            [PSCustomObject]@{ Nombre = $_.Name; DelDominio = ($_.PrincipalSource -eq 'ActiveDirectory') }
        }
    } catch {
        $grupo = (Get-LocalGroup -SID $sid).Name
        ([ADSI]"WinNT://$env:COMPUTERNAME/$grupo,group").Invoke('Members') | ForEach-Object {
            $ruta = $_.GetType().InvokeMember('AdsPath', 'GetProperty', $null, $_, $null)
            $partes = $ruta -replace '^WinNT://', '' -split '/'
            # WinNT://SOR/tecnico1 = del dominio · WinNT://SOR/CLIENTE/local02 = local
            [PSCustomObject]@{ Nombre = "$($partes[-2])\$($partes[-1])"; DelDominio = ($partes.Count -eq 2) }
        }
    }
}

# Número de horas permitidas en logonHours (168 bits, uno por hora de la semana)
function Horas-Permitidas($bytes) {
    if (-not $bytes) { return 168 }   # sin restricción = todas las horas
    $n = 0
    foreach ($b in $bytes) { for ($i = 0; $i -lt 8; $i++) { if ($b -band (1 -shl $i)) { $n++ } } }
    $n
}

# Ruta de un archivo de la GPO dentro de SYSVOL
function Ruta-SYSVOL($gpoNombre, $relativa) {
    $g = Get-GPO -Name $gpoNombre
    "\\$($dominio.DNSRoot)\SYSVOL\$($dominio.DNSRoot)\Policies\{$($g.Id)}\$relativa"
}

# ---------- Requisitos ----------
if ($PSSenderInfo) {
    Write-Host "Estás dentro de una sesión remota. Sal con Exit-PSSession y ejecuta la guía en el cliente." -ForegroundColor Red
    return
}
if ((Get-CimInstance Win32_ComputerSystem).DomainRole -ge 4) {
    Write-Host "Esto es un controlador de dominio. Ejecuta la guía en el CLIENTE." -ForegroundColor Red
    return
}
foreach ($m in 'ActiveDirectory', 'GroupPolicy') {
    if (-not (Get-Module -ListAvailable -Name $m)) {
        Write-Host "Falta el módulo $m (RSAT). Instálalo antes de ejecutar la guía." -ForegroundColor Red
        return
    }
}
Import-Module ActiveDirectory, GroupPolicy

$errorDominio = $null
try {
    $dominio = Get-ADDomain
    $dom     = $dominio.DistinguishedName
    $dc      = (Get-ADDomainController).HostName
} catch {
    $errorDominio = Mensaje $_
    $dominio = $null; $dom = ''; $dc = '(no responde)'
}
$esAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

# SID de los grupos, para comparar permisos y derechos en cualquier idioma
$sidComerciales = $null; $sidEspecialistas = $null
try { $sidComerciales   = (Get-ADGroup Comerciales).SID.Value } catch { }
try { $sidEspecialistas = (Get-ADGroup Especialistas).SID.Value } catch { }

# ---------- Cabecera ----------
Escribe "GUÍA DE CORRECCIÓN · SOR · Ficha 03/12/2026 · Usuarios locales, plantillas y derechos"
Escribe "Cliente       : $env:COMPUTERNAME"
Escribe "Usuario       : $env:USERDOMAIN\$env:USERNAME$(if ($esAdmin) { ' (PowerShell como administrador)' })"
Escribe "Dominio       : $($dominio.DNSRoot)"
Escribe "Controlador   : $dc"
Escribe "Fecha         : $(Get-Date -Format 'dd/MM/yyyy HH:mm')"
if ($errorDominio) {
    Escribe "[ERROR] No se puede contactar con el dominio: $errorDominio"
    Escribe "        ¿Está encendido SRV-DC01-XX y has iniciado sesión como SOR\Administrator?"
}

try {

# ---------- 1. Usuarios locales ----------
Titulo "1. Usuarios locales frente a usuarios de dominio (apartado 1)"

Comprueba "Existe la cuenta local local02 en el cliente y está habilitada" {
    $u = Get-LocalUser -Name local02
    if (-not $u.Enabled) { return "está deshabilitada" }
    $true
}

Comprueba "local02 está en el grupo local Usuarios (S-1-5-32-545)" {
    $m = Miembros-Locales 'S-1-5-32-545' | Where-Object { $_.Nombre -like '*\local02' }
    if (-not $m) { return "no está en el grupo" }
    $true
}

Comprueba "local02 ha iniciado sesión en el cliente (tiene perfil en C:\Users)" {
    $sid = (Get-LocalUser -Name local02).SID.Value
    $p = Get-CimInstance Win32_UserProfile | Where-Object SID -eq $sid
    if (-not $p) { return "no hay perfil: todavía no se ha iniciado sesión como .\local02" }
    $true
}

Comprueba "local02 no existe en el dominio (es solo del cliente)" {
    try { Get-ADUser local02 | Out-Null; return "existe una cuenta local02 en AD: la cuenta tiene que ser local" }
    catch [Microsoft.ActiveDirectory.Management.ADIdentityNotFoundException] { }
    Get-LocalUser -Name local02 | Out-Null   # además, tiene que existir en local
    $true
}

Comprueba "SOR\tecnico1 está en el grupo local Administradores del cliente (S-1-5-32-544)" {
    $m = Miembros-Locales 'S-1-5-32-544' | Where-Object { $_.Nombre -like '*\tecnico1' }
    if (-not $m) { return "no está en el grupo" }
    if (-not ($m | Where-Object DelDominio)) { return "está, pero es una cuenta local, no la del dominio" }
    $true
}

# ---------- 2.3. Carpeta de perfiles ----------
Titulo "2.3. Carpeta compartida de perfiles en SRV-DC01-XX (apartado 2.3)"

Comprueba "Existe el recurso compartido Perfiles$ y apunta a C:\Perfiles" {
    $s = Invoke-Command -ComputerName $dc -ScriptBlock { Get-SmbShare -Name 'Perfiles$' | Select-Object Name, Path }
    if ($s.Path -ne 'C:\Perfiles') { return "apunta a $($s.Path)" }
    $true
}

# Lee los permisos NTFS de C:\Perfiles en el servidor (SID y derechos en número)
function Permisos-Perfiles {
    Invoke-Command -ComputerName $dc -ScriptBlock {
        $acl = Get-Acl C:\Perfiles
        [PSCustomObject]@{
            Protegida = $acl.AreAccessRulesProtected
            Reglas    = @($acl.Access | ForEach-Object {
                [PSCustomObject]@{
                    Sid      = $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value
                    Derechos = [int]$_.FileSystemRights
                    Tipo     = "$($_.AccessControlType)"
                }
            })
        }
    }
}

Comprueba "C:\Perfiles no hereda permisos (herencia quitada)" {
    if (-not (Permisos-Perfiles).Protegida) { return "sigue heredando: falta /inheritance:r" }
    $true
}

Comprueba "SYSTEM, Administradores y CREATOR OWNER tienen control total en C:\Perfiles" {
    $reglas = (Permisos-Perfiles).Reglas
    $faltan = foreach ($p in @{ 'S-1-5-18' = 'SYSTEM'; 'S-1-5-32-544' = 'Administradores'; 'S-1-3-0' = 'CREATOR OWNER' }.GetEnumerator()) {
        $r = $reglas | Where-Object { $_.Sid -eq $p.Key -and $_.Tipo -eq 'Allow' -and ((($_.Derechos -band 2032127) -eq 2032127) -or ($_.Derechos -band 268435456)) }
        if (-not $r) { $p.Value }
    }
    if ($faltan) { return "sin control total: $($faltan -join ', ')" }
    $true
}

Comprueba "Comerciales puede listar y crear carpetas en C:\Perfiles (RD,AD), sin más" {
    if (-not $sidComerciales) { return "no existe el grupo Comerciales" }
    $r = (Permisos-Perfiles).Reglas | Where-Object { $_.Sid -eq $sidComerciales -and $_.Tipo -eq 'Allow' }
    if (-not $r) { return "Comerciales no aparece en los permisos" }
    $d = 0; $r | ForEach-Object { $d = $d -bor $_.Derechos }
    if (($d -band 5) -ne 5) { return "le falta leer (RD) o crear carpetas (AD)" }
    if ($d -band 2) { return "tiene permiso de escritura de archivos (WD): solo debe tener RD y AD" }
    $true
}

Comprueba "Especialistas tiene lectura (RX) en C:\Perfiles, sin escritura" {
    if (-not $sidEspecialistas) { return "no existe el grupo Especialistas" }
    $r = (Permisos-Perfiles).Reglas | Where-Object { $_.Sid -eq $sidEspecialistas -and $_.Tipo -eq 'Allow' }
    if (-not $r) { return "Especialistas no aparece en los permisos" }
    $d = 0; $r | ForEach-Object { $d = $d -bor $_.Derechos }
    if (($d -band 131241) -ne 131241) { return "no tiene lectura y ejecución completa" }
    if ($d -band 6) { return "tiene permisos de escritura: debe ser solo lectura" }
    $true
}

# ---------- 2.4. Plantilla ----------
Titulo "2.4. Plantilla _plantilla_comercial (apartado 2.4)"

$propsUsuario = 'MemberOf', 'Department', 'Company', 'Title', 'Description', 'ProfilePath', 'logonHours',
                'PasswordLastSet', 'whenCreated'

Comprueba "Existe _plantilla_comercial en la OU Comerciales y está deshabilitada" {
    $p = Get-ADUser _plantilla_comercial
    if ($p.DistinguishedName -notlike "*,OU=Comerciales,$dom") { return "está en $($p.DistinguishedName)" }
    if ($p.Enabled) { return "está habilitada: una plantilla debe estar deshabilitada" }
    $true
}

Comprueba "La plantilla está en el grupo Comerciales" {
    $p = Get-ADUser _plantilla_comercial -Properties MemberOf
    if (-not ($p.MemberOf | Where-Object { $_ -like 'CN=Comerciales,*' })) { return "no es miembro de Comerciales" }
    $true
}

Comprueba "Organización de la plantilla: Puesto Comercial, Departamento Ventas, Compañía SOR" {
    $p = Get-ADUser _plantilla_comercial -Properties $propsUsuario
    $mal = @()
    if ($p.Title -ne 'Comercial') { $mal += "Puesto='$($p.Title)'" }
    if ($p.Department -ne 'Ventas') { $mal += "Departamento='$($p.Department)'" }
    if ($p.Company -ne 'SOR') { $mal += "Compañía='$($p.Company)'" }
    if ($mal) { return ($mal -join ', ') }
    $true
}

Comprueba "Ruta de perfil de la plantilla: \\SRV-DC01-XX\Perfiles$\_plantilla_comercial" {
    $p = Get-ADUser _plantilla_comercial -Properties ProfilePath
    if ($p.ProfilePath -notlike '\\*\Perfiles$\_plantilla_comercial') { return "es '$($p.ProfilePath)'" }
    $true
}

Comprueba "Horario de la plantilla: 65 horas por semana (L-V, 8:00-21:00)" {
    $p = Get-ADUser _plantilla_comercial -Properties logonHours
    $h = Horas-Permitidas $p.logonHours
    if ($h -eq 168) { return "no tiene horario: puede iniciar sesión a cualquier hora" }
    if ($h -ne 65) { return "tiene $h horas permitidas por semana; L-V de 8 a 21 son 65" }
    $true
}

# ---------- 2.5. Copias de la plantilla ----------
Titulo "2.5. Comerciales creados copiando la plantilla (apartado 2.5)"

foreach ($u in 'comercial3', 'comercial4') {
    Comprueba "$u existe, está habilitado y está en la OU Comerciales" {
        $x = Get-ADUser $u
        if (-not $x.Enabled) { return "está deshabilitado: hay que desmarcar «La cuenta está deshabilitada» al copiar" }
        if ($x.DistinguishedName -notlike "*,OU=Comerciales,$dom") { return "está en $($x.DistinguishedName)" }
        $true
    }
    Comprueba "$u heredó de la plantilla: grupo Comerciales, Ventas, SOR y el mismo horario" {
        $x = Get-ADUser $u -Properties $propsUsuario
        $mal = @()
        if (-not ($x.MemberOf | Where-Object { $_ -like 'CN=Comerciales,*' })) { $mal += "no está en Comerciales" }
        if ($x.Department -ne 'Ventas') { $mal += "Departamento='$($x.Department)'" }
        if ($x.Company -ne 'SOR') { $mal += "Compañía='$($x.Company)'" }
        if ((Horas-Permitidas $x.logonHours) -ne 65) { $mal += "el horario no es el de la plantilla" }
        if ($mal) { return ($mal -join '; ') + ": ¿lo copiaste de la plantilla?" }
        $true
    }
    Comprueba "Ruta de perfil de $u adaptada: \\SRV-DC01-XX\Perfiles$\$u" {
        $x = Get-ADUser $u -Properties ProfilePath
        if ($x.ProfilePath -notlike "\\*\Perfiles$\$u") { return "es '$($x.ProfilePath)'" }
        $true
    }
}

foreach ($u in 'comercial1', 'comercial2') {
    Comprueba "$u (de la tarea 5) tiene ruta de perfil \\SRV-DC01-XX\Perfiles$\$u" {
        $x = Get-ADUser $u -Properties ProfilePath
        if (-not $x.ProfilePath) { return "no tiene ruta de perfil: falta el Set-ADUser" }
        if ($x.ProfilePath -notlike "\\*\Perfiles$\$u") { return "es '$($x.ProfilePath)'" }
        $true
    }
}

# ---------- 2.6. Inicio de sesión de comercial3 ----------
Titulo "2.6. Inicio de sesión de comercial3 con perfil móvil (apartado 2.6)"

Comprueba "comercial3 cambió su contraseña al iniciar sesión por primera vez" {
    $x = Get-ADUser comercial3 -Properties PasswordLastSet, whenCreated
    if (-not $x.PasswordLastSet) { return "todavía tiene pendiente el cambio de contraseña: no ha iniciado sesión" }
    if (($x.PasswordLastSet - $x.whenCreated).TotalMinutes -lt 1) {
        return "la contraseña no ha cambiado desde que se creó: ¿marcaste que debe cambiarla?"
    }
    $true
}

Comprueba "En el servidor existe la carpeta del perfil móvil de comercial3 (C:\Perfiles\comercial3.V*)" {
    $c = Invoke-Command -ComputerName $dc -ScriptBlock {
        Get-ChildItem C:\Perfiles -Directory -Filter 'comercial3.V*' | Select-Object -ExpandProperty Name
    }
    if (-not $c) { return "no existe: inicia y cierra sesión como SOR\comercial3 en el cliente" }
    $true
}

# ---------- 2.7. Opcional ----------
Titulo "2.7. Lo mismo con PowerShell (opcional, no cuenta)"

Opcional "comercial5 creado con -Instance, en Comerciales y con ruta de perfil" {
    try { $x = Get-ADUser comercial5 -Properties MemberOf, ProfilePath } catch { return "no hecho" }
    $mal = @()
    if (-not ($x.MemberOf | Where-Object { $_ -like 'CN=Comerciales,*' })) { $mal += "no está en Comerciales" }
    if ($x.ProfilePath -notlike '\\*\Perfiles$\comercial5') { $mal += "ruta de perfil '$($x.ProfilePath)'" }
    if ($mal) { return "existe, pero: " + ($mal -join '; ') }
    $true
}

# ---------- 2.9. Unidad I: ----------
Titulo "2.9. GPO Skills_UnidadI: unidad I: para Especialistas (apartado 2.9)"

Comprueba "Existe la GPO Skills_UnidadI y está vinculada a sor.local" {
    if (-not (Existe-GPO 'Skills_UnidadI')) { return "la GPO Skills_UnidadI no existe" }
    $v = (Get-GPInheritance -Target $dom).GpoLinks | Where-Object DisplayName -eq 'Skills_UnidadI'
    if (-not $v) { return "no está vinculada al dominio" }
    if (-not $v.Enabled) { return "el vínculo está deshabilitado" }
    $true
}

# Lee la preferencia de asignación de unidad desde SYSVOL
function Unidad-I {
    $ruta = Ruta-SYSVOL 'Skills_UnidadI' 'User\Preferences\Drives\Drives.xml'
    if (-not (Test-Path $ruta)) { return $null }
    [xml]$x = Get-Content -Path $ruta -Raw
    @($x.Drives.Drive) | Where-Object { $_.Properties.letter -eq 'I' } | Select-Object -First 1
}

Comprueba "La GPO asigna la unidad I: a \\SRV-DC01-XX\Perfiles$ (Crear, volver a conectar)" {
    if (-not (Existe-GPO 'Skills_UnidadI')) { return "la GPO Skills_UnidadI no existe" }
    $d = Unidad-I
    if (-not $d) { return "no hay ninguna asignación de la unidad I: en la GPO" }
    $mal = @()
    if ($d.Properties.path -notlike '\\*\Perfiles$') { $mal += "ruta '$($d.Properties.path)'" }
    if ($d.Properties.action -ne 'C') { $mal += "la acción no es Crear" }
    if ($d.Properties.persistent -ne '1') { $mal += "no está marcado Volver a conectar" }
    if ($mal) { return ($mal -join '; ') }
    $true
}

Comprueba "La unidad I: solo se aplica al grupo Especialistas (destinatarios a nivel de elemento)" {
    if (-not (Existe-GPO 'Skills_UnidadI')) { return "la GPO Skills_UnidadI no existe" }
    $d = Unidad-I
    if (-not $d) { return "no hay ninguna asignación de la unidad I: en la GPO" }
    $g = @($d.Filters.FilterGroup)
    if (-not ($g | Where-Object { $_.sid -eq $sidEspecialistas -or $_.name -like '*\Especialistas' })) {
        return "no tiene el filtro de grupo SOR\Especialistas"
    }
    $true
}

# ---------- 3. Derechos ----------
Titulo "3. Permiso frente a derecho (apartados 3.1 a 3.6)"

Comprueba "Existe la OU Equipos y el cliente está dentro" {
    $c = Get-ADComputer $env:COMPUTERNAME
    if ($c.DistinguishedName -notlike "*,OU=Equipos,$dom") { return "el cliente está en $($c.DistinguishedName)" }
    $true
}

# Lee los derechos de usuario de la GPO desde SYSVOL (GptTmpl.inf)
function Denegados-SOR03 {
    $ruta = Ruta-SYSVOL 'SOR03_Derechos' 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf'
    if (-not (Test-Path $ruta)) { return $null }
    $l = Get-Content -Path $ruta | Where-Object { $_ -match '^\s*SeDenyInteractiveLogonRight\s*=' }
    if (-not $l) { return $null }
    @((($l -split '=', 2)[1]).Split(',') | ForEach-Object { $_.Trim().TrimStart('*') })
}

Comprueba "La GPO SOR03_Derechos deniega el inicio de sesión local a SOR\Comerciales" {
    if (-not (Existe-GPO 'SOR03_Derechos')) { return "la GPO SOR03_Derechos no existe" }
    $d = Denegados-SOR03
    if (-not $d) { return "no tiene definido «Denegar el inicio de sesión local»" }
    if (-not ($d | Where-Object { $_ -eq $sidComerciales -or $_ -like '*Comerciales' })) {
        return "el derecho no incluye a Comerciales (tiene: $($d -join ', '))"
    }
    $true
}

Comprueba "SOR03_Derechos NO deniega el inicio de sesión a Usuarios del dominio" {
    if (-not (Existe-GPO 'SOR03_Derechos')) { return "la GPO SOR03_Derechos no existe" }
    $d = Denegados-SOR03
    $usuariosDominio = "$($dominio.DomainSID.Value)-513"
    if ($d | Where-Object { $_ -eq $usuariosDominio -or $_ -like '*Usuarios del dominio' -or $_ -like '*Domain Users' }) {
        return "¡está denegado a Usuarios del dominio! Nadie del dominio podría entrar en el cliente"
    }
    $true
}

Comprueba "Limpieza: SOR03_Derechos existe pero ya no está vinculada (apartado 3.6)" {
    if (-not (Existe-GPO 'SOR03_Derechos')) { return "la GPO SOR03_Derechos no existe" }
    [xml]$x = Get-GPOReport -Name SOR03_Derechos -ReportType Xml
    $v = @($x.GPO.LinksTo | Where-Object { $_ })
    if ($v.Count) { return "sigue vinculada a: $(($v | ForEach-Object SOMPath) -join ', ') -> los comerciales no pueden entrar en el cliente" }
    $true
}

# Prueba de comercial4: solo se puede ver en el registro de Seguridad, que exige administrador
if ($esAdmin) {
    Opcional "Hay un intento de inicio de sesión de comercial4 rechazado por falta del derecho" {
        $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4625 } -MaxEvents 3000 -ErrorAction Stop |
            Where-Object {
                $x = [xml]$_.ToXml()
                $datos = @{}; $x.Event.EventData.Data | ForEach-Object { $datos[$_.Name] = $_.'#text' }
                $datos.TargetUserName -eq 'comercial4' -and $datos.Status -eq '0xc000015b'
            } | Select-Object -First 1
        if (-not $ev) { return "no se encuentra en el registro de Seguridad del cliente" }
        $true
    }
} else {
    Manual "El intento de comercial4 (apartado 3.5) solo se ve en el registro de Seguridad: vuelve a lanzar la guía con PowerShell como administrador para comprobarlo."
}

# ---------- Lo que no se puede comprobar ----------
Titulo "Lo que tienes que revisar tú (no se puede comprobar con un script)"
Manual "Que tecnico1 ve la unidad I: y qué pasa al entrar en comercial3.V6 (apartado 2.9): se ve en su sesión, no desde aquí."
Manual "Que comercial4 vuelve a poder entrar en el cliente después de la limpieza (apartado 3.6)."
Manual "Las respuestas de «Mi registro», las tablas, las preguntas finales y las capturas 1 a 4."

} catch {
    Escribe ""
    Escribe "[ERROR] La guía se detuvo antes de terminar: $(Mensaje $_)"
} finally {

# ---------- Resumen ----------
Titulo "Resumen"
Escribe "Comprobaciones correctas: $($script:ok) de $($script:total)"
if ($script:ok -eq $script:total) {
    Escribe "¡Todo lo comprobable está bien! Revisa los puntos [MANUAL] y completa tus registros."
} else {
    Escribe "Revisa los puntos en [FALLO]: entre paréntesis tienes el apartado de la ficha."
    Escribe "Puedes volver a ejecutar esta guía tantas veces como quieras."
}

# ---------- Guardar ----------
try {
    $escritorio = [Environment]::GetFolderPath('Desktop')
    $archivo = Join-Path $escritorio ("Guia_SOR_03-12_{0}_{1}.txt" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd_HH-mm'))
    $lineas | Out-File -FilePath $archivo -Encoding UTF8
    Write-Host ""
    Write-Host "Guardado también en: $archivo" -ForegroundColor Green
} catch {
    Write-Host "No se pudo guardar el .txt: $(Mensaje $_)" -ForegroundColor Yellow
}
}
