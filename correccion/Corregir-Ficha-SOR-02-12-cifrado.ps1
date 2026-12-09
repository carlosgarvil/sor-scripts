# ============================================================
#  Corregir-Ficha-SOR-02-12-cifrado.ps1
#  VERSIÓN EVALUABLE (cifrada) de la corrección de la ficha del
#  02/12/2026 · Skills (I) usuarios y directivas.
#
#  Dónde se ejecuta: en el CLIENTE Windows 10, con sesión de
#  SOR\Administrator y SRV-DC01-XX encendido. Usa las RSAT del cliente.
#
#  - Las comprobaciones se muestran en pantalla.
#  - En el Escritorio se guarda SOLO la versión cifrada (.cms) con el
#    certificado del profesor. No se guarda ningún .txt legible.
#  - El .cms incluye, además, evidencias del laboratorio (GUID, SID,
#    fechas de creación) que no aparecen en pantalla.
#  - Se entrega el .cms en Classroom. Solo el profesor puede abrirlo.
# ============================================================

$ErrorActionPreference = 'Stop'

$alumno = Read-Host "Escribe tu nombre y apellidos"

$lineas = New-Object System.Collections.Generic.List[string]
$script:ok = 0
$script:total = 0

function Escribe($texto) { $lineas.Add($texto); Write-Host $texto }

function Comprueba($descripcion, [scriptblock]$prueba) {
    # $prueba devuelve $true/$false, o un texto con el motivo del fallo
    $script:total++
    try {
        $r = & $prueba
        if ($r -eq $true) {
            $script:ok++
            Escribe "[OK]    $descripcion"
        } elseif ($r -is [string]) {
            Escribe "[FALLO] $descripcion -> $r"
        } else {
            Escribe "[FALLO] $descripcion"
        }
    } catch {
        # Solo la primera línea del error, para que el informe se lea bien
        $msg = ($_.Exception.Message -split "`r?`n")[0]
        Escribe "[FALLO] $descripcion -> $msg"
    }
}

function Titulo($texto) {
    Escribe ""
    Escribe "== $texto =="
}

function Existe-GPO($nombre) {
    try { Get-GPO -Name $nombre -ErrorAction Stop | Out-Null; $true } catch { $false }
}

# Evidencias: solo van al archivo cifrado, no se muestran en pantalla
$evidencias = New-Object System.Collections.Generic.List[string]
function Evidencia($etiqueta, [scriptblock]$dato) {
    try   { $evidencias.Add(("{0,-34}: {1}" -f $etiqueta, (& $dato))) }
    catch { $evidencias.Add(("{0,-34}: (no disponible)" -f $etiqueta)) }
}

# ---------- Requisitos ----------
foreach ($m in 'ActiveDirectory', 'GroupPolicy') {
    if (-not (Get-Module -ListAvailable -Name $m)) {
        Write-Host "Falta el módulo $m (RSAT). Instálalo antes de ejecutar la corrección." -ForegroundColor Red
        return
    }
}
Import-Module ActiveDirectory, GroupPolicy

# Si el controlador de dominio no responde, se sigue igualmente:
# cada comprobación dará su propio FALLO y el informe se guarda.
$errorDominio = $null
try {
    $dominio = Get-ADDomain
    $dom     = $dominio.DistinguishedName
    $dc      = (Get-ADDomainController).HostName
} catch {
    $errorDominio = ($_.Exception.Message -split "`r?`n")[0]
    $dominio = $null; $dom = ''; $dc = '(no responde)'
}

# ---------- Cabecera ----------
Escribe "CORRECCIÓN · SOR · Ficha 02/12/2026 · Skills (I) usuarios y directivas"
Escribe "Alumno/a      : $alumno"
Escribe "Cliente       : $env:COMPUTERNAME"
Escribe "Usuario       : $env:USERDOMAIN\$env:USERNAME"
Escribe "Dominio       : $($dominio.DNSRoot)"
Escribe "Controlador   : $dc"
Escribe "Fecha         : $(Get-Date -Format 'dd/MM/yyyy HH:mm')"
if ($errorDominio) {
    Escribe "[ERROR] No se puede contactar con el dominio: $errorDominio"
    Escribe "        ¿Está encendido SRV-DC01-XX y has iniciado sesión como SOR\Administrator?"
}

# Todo lo que sigue va dentro de try/finally: pase lo que pase,
# al final se escribe el resumen y se guarda el archivo.
try {

# ---------- Tarea 5 ----------
Titulo "Tarea 5 · OU, grupos y usuarios"

foreach ($nombre in 'Especialistas', 'Comerciales') {
    $ouDN = "OU=$nombre,$dom"

    Comprueba "Existe la OU $nombre en la raíz del dominio" {
        [bool](Get-ADOrganizationalUnit -Identity $ouDN)
    }

    Comprueba "Existe el grupo $nombre (global, de seguridad) dentro de la OU $nombre" {
        $g = Get-ADGroup -Identity $nombre
        if ($g.DistinguishedName -ne "CN=$nombre,$ouDN") { return "está en $($g.DistinguishedName)" }
        if ($g.GroupScope -ne 'Global')     { return "el ámbito es $($g.GroupScope)" }
        if ($g.GroupCategory -ne 'Security') { return "el tipo es $($g.GroupCategory)" }
        $true
    }
}

$usuarios = [ordered]@{
    'Especialistas' = @('tecnico1', 'tecnico2')
    'Comerciales'   = @('comercial1', 'comercial2')
}

foreach ($grupo in $usuarios.Keys) {
    foreach ($u in $usuarios[$grupo]) {
        Comprueba "El usuario $u existe, está habilitado y está en la OU $grupo" {
            $usr = Get-ADUser -Identity $u
            if (-not $usr.Enabled) { return "está deshabilitado" }
            if ($usr.DistinguishedName -notlike "*,OU=$grupo,$dom") { return "está en $($usr.DistinguishedName)" }
            $true
        }
    }
    Comprueba "El grupo $grupo contiene a $($usuarios[$grupo] -join ' y ')" {
        $miembros = @(Get-ADGroupMember -Identity $grupo | Select-Object -ExpandProperty SamAccountName)
        $faltan = @($usuarios[$grupo] | Where-Object { $miembros -notcontains $_ })
        if ($faltan.Count) { return "faltan: $($faltan -join ', ')" }
        $true
    }
}

# ---------- Tarea 8 (a) ----------
Titulo "Tarea 8 (a) · Bloqueo de cuenta en la Default Domain Policy"

Comprueba "Umbral de bloqueo = 3 intentos" {
    $pol = Get-ADDefaultDomainPasswordPolicy
    if ($pol.LockoutThreshold -ne 3) { return "vale $($pol.LockoutThreshold)" }
    $true
}
Comprueba "Duración del bloqueo = 1 minuto" {
    $pol = Get-ADDefaultDomainPasswordPolicy
    if ($pol.LockoutDuration.TotalMinutes -ne 1) { return "vale $($pol.LockoutDuration)" }
    $true
}
Comprueba "Restablecer el contador tras 1 minuto" {
    $pol = Get-ADDefaultDomainPasswordPolicy
    if ($pol.LockoutObservationWindow.TotalMinutes -ne 1) { return "vale $($pol.LockoutObservationWindow)" }
    $true
}

try {
    $bloqueadas = @(Search-ADAccount -LockedOut | Select-Object -ExpandProperty SamAccountName)
    if ($bloqueadas.Count) {
        Escribe "[AVISO] Cuentas bloqueadas ahora mismo: $($bloqueadas -join ', ') (no resta: se desbloquean solas al minuto)"
    }
} catch { }

# ---------- Tarea 8 (b) ----------
Titulo "Tarea 8 (b) · GPO Skills_SinPanel"

Comprueba "Existe la GPO Skills_SinPanel con la configuración de usuario activa" {
    if (-not (Existe-GPO 'Skills_SinPanel')) { return "la GPO Skills_SinPanel no existe" }
    $g = Get-GPO -Name Skills_SinPanel
    if ($g.GpoStatus -in 'UserSettingsDisabled', 'AllSettingsDisabled') { return "estado: $($g.GpoStatus)" }
    $true
}

Comprueba "Skills_SinPanel está vinculada al dominio y el vínculo está habilitado" {
    if (-not (Existe-GPO 'Skills_SinPanel')) { return "la GPO Skills_SinPanel no existe" }
    $v = (Get-GPInheritance -Target $dom).GpoLinks | Where-Object DisplayName -eq 'Skills_SinPanel'
    if (-not $v) { return "no está vinculada al dominio" }
    if (-not $v.Enabled) { return "el vínculo está deshabilitado" }
    $true
}

Comprueba "Directiva «Prohibir el acceso a Configuración de PC y a Panel de control» habilitada" {
    if (-not (Existe-GPO 'Skills_SinPanel')) { return "la GPO Skills_SinPanel no existe" }
    $r = Get-GPRegistryValue -Name Skills_SinPanel `
        -Key 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -ValueName NoControlPanel
    if ($r.Value -ne 1) { return "valor $($r.Value)" }
    $true
}

Comprueba "Filtrado de seguridad: Especialistas tiene GpoApply" {
    if (-not (Existe-GPO 'Skills_SinPanel')) { return "la GPO Skills_SinPanel no existe" }
    $permisos = Get-GPPermission -Name Skills_SinPanel -All
    $p = $permisos | Where-Object { $_.Trustee.Name -eq 'Especialistas' }
    if (-not $p) { return "Especialistas no aparece en los permisos" }
    if ($p.Permission -ne 'GpoApply') { return "tiene $($p.Permission)" }
    $true
}

Comprueba "Usuarios autentificados tiene solo Lectura (GpoRead), no GpoApply" {
    if (-not (Existe-GPO 'Skills_SinPanel')) { return "la GPO Skills_SinPanel no existe" }
    $permisos = Get-GPPermission -Name Skills_SinPanel -All
    # S-1-5-11 = Usuarios autentificados / Authenticated Users, en cualquier idioma
    $p = $permisos | Where-Object { $_.Trustee.Sid.Value -eq 'S-1-5-11' }
    if (-not $p) { return "no aparece: sin Lectura la GPO no se aplica a nadie" }
    if ($p.Permission -ne 'GpoRead') { return "tiene $($p.Permission)" }
    $true
}

# ---------- Limpieza del experimento ----------
Titulo "Experimento de herencia · limpieza"

# La GPO de prueba NO se borra: se deja desvinculada. Así se comprueba
# que el experimento se hizo de verdad (si no existe, no se hizo).
Comprueba "Existe la GPO Prueba_SinEjecutar (el experimento se hizo)" {
    if (-not (Existe-GPO 'Prueba_SinEjecutar')) { return "no existe: no se hizo el experimento o se borró" }
    $true
}

Comprueba "Prueba_SinEjecutar quita el comando Ejecutar (NoRun = 1)" {
    if (-not (Existe-GPO 'Prueba_SinEjecutar')) { return "la GPO Prueba_SinEjecutar no existe" }
    $r = Get-GPRegistryValue -Name Prueba_SinEjecutar `
        -Key 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -ValueName NoRun
    if ($r.Value -ne 1) { return "valor $($r.Value)" }
    $true
}

Comprueba "Prueba_SinEjecutar ya no está vinculada a ningún sitio" {
    if (-not (Existe-GPO 'Prueba_SinEjecutar')) { return "la GPO Prueba_SinEjecutar no existe" }
    [xml]$x = Get-GPOReport -Name Prueba_SinEjecutar -ReportType Xml
    $v = @($x.GPO.LinksTo | Where-Object { $_ })
    if ($v.Count) { return "sigue vinculada a: $(($v | ForEach-Object SOMPath) -join ', ')" }
    $true
}

Comprueba "La herencia ya no está bloqueada en la OU Comerciales" {
    try { Get-ADOrganizationalUnit -Identity "OU=Comerciales,$dom" | Out-Null }
    catch { return "la OU Comerciales no existe" }
    $h = Get-GPInheritance -Target "OU=Comerciales,$dom"
    if ($h.GpoInheritanceBlocked) { return "sigue bloqueada" }
    $true
}

} catch {
    Escribe ""
    Escribe "[ERROR] La corrección se detuvo antes de terminar: $(($_.Exception.Message -split "`r?`n")[0])"
} finally {

# ---------- Resumen ----------
Titulo "Resumen"
Escribe "Comprobaciones correctas: $($script:ok) de $($script:total)"

# ---------- Evidencias (solo en el archivo cifrado) ----------
Evidencia "Fecha UTC"                { (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss') }
Evidencia "Cliente: MachineGuid"     { (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Cryptography').MachineGuid }
Evidencia "Cliente: UUID de la VM"   { (Get-CimInstance Win32_ComputerSystemProduct).UUID }
Evidencia "Dominio: SID"             { (Get-ADDomain).DomainSID.Value }
Evidencia "Dominio: GUID"            { (Get-ADDomain).ObjectGUID }
Evidencia "Controlador: nombre"      { (Get-ADDomainController).Name }
Evidencia "Default Domain Policy mod." { (Get-GPO -Name 'Default Domain Policy').ModificationTime.ToString('yyyy-MM-dd HH:mm:ss') }
foreach ($o in 'Especialistas', 'Comerciales') {
    Evidencia "OU $o" {
        $x = Get-ADOrganizationalUnit -Identity "OU=$o,$dom" -Properties whenCreated
        "$($x.ObjectGUID) creada $($x.whenCreated.ToString('yyyy-MM-dd HH:mm:ss'))"
    }
    Evidencia "Grupo $o" {
        $x = Get-ADGroup -Identity $o -Properties whenCreated
        "$($x.ObjectGUID) creado $($x.whenCreated.ToString('yyyy-MM-dd HH:mm:ss'))"
    }
}
foreach ($u in 'tecnico1', 'tecnico2', 'comercial1', 'comercial2') {
    Evidencia "Usuario $u" {
        $x = Get-ADUser -Identity $u -Properties whenCreated
        "$($x.ObjectGUID) $($x.SID.Value) creado $($x.whenCreated.ToString('yyyy-MM-dd HH:mm:ss'))"
    }
}
Evidencia "GPO Prueba_SinEjecutar" {
    $x = Get-GPO -Name Prueba_SinEjecutar
    "$($x.Id) creada $($x.CreationTime.ToString('yyyy-MM-dd HH:mm:ss')) modificada $($x.ModificationTime.ToString('yyyy-MM-dd HH:mm:ss'))"
}
Evidencia "GPO Skills_SinPanel" {
    $x = Get-GPO -Name Skills_SinPanel
    "$($x.Id) creada $($x.CreationTime.ToString('yyyy-MM-dd HH:mm:ss')) modificada $($x.ModificationTime.ToString('yyyy-MM-dd HH:mm:ss'))"
}

# ---------- Cifrar y guardar ----------
# Parte PÚBLICA del certificado del profesor: solo sirve para cifrar.
$certificadoProfesor = 'MIIELzCCApegAwIBAgIUTzQs/DWoryJ728uofNFBVhVmnmowDQYJKoZIhvcNAQELBQAwJjEkMCIGA1UEAwwbUHJvZmVzb3IgU09SIC0gQ29ycmVjY2lvbmVzMB4XDTI2MTIwOTEzMjQ1MFoXDTMxMTIwODEzMjQ1MFowJjEkMCIGA1UEAwwbUHJvZmVzb3IgU09SIC0gQ29ycmVjY2lvbmVzMIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEA4KpnZCv7o6HMuEqsvL9YEoufeMjYiA5pryovN9oWmFVagh/JtbEVtunkK3Uz651hmYsbEH9cTFZTZavX2LTEsC1JfVzmMqx3DiPFhd5vaewb9iXRsQ2MzQJ1ZI9LtgtpU9WpX6KE+TzxhlM+vIIk8GHio1X41M3SV0MEUuvvBDR15IVdrG7KqVKrG14DZUmPfRB8XywHH1qilyd9c7NNl1PmzBuvd54k/EIXDKZp3QVjOUs1TSPYda6d3O5xX8nlNvg376CQPIb2ZhAY8i6NF/r4YlyawTod2n3ReBQpA3RSmbMQCeOWi8sURi8+xDf6JN7ExEH4o5KiMKTWj1nDmGOB2xZGMUWq55QNuCNWcA/lDdTLetYaf8TdDzKfYq2oZtu3ByZmfbK1QOfKR0QuRgbs5dSgRh442IdeV11U7X8CPMU4LP6g7R8xRUmkWCjlXVEtXXkoH/H8srMNT++BM+8kKOY5wBCTFqfDp5/c9OuGyzAfqWR0QcQXvQwcyRkJAgMBAAGjVTBTMAwGA1UdEwEB/wQCMAAwDgYDVR0PAQH/BAQDAgQwMBQGA1UdJQQNMAsGCSsGAQQBgjdQATAdBgNVHQ4EFgQUwFsjvg8cl3A0/QRhGMoHyLkdwSIwDQYJKoZIhvcNAQELBQADggGBAAbwFSoXRjG4sy9mfUZrz/TRhEm6G7cd9e72iqqN8azFXP25h+MvFaXnai3Dpgt4Ur6DulB3+9Kd5DyGQsSKNqf329s5Pnkxdid2H9cAa40zi823Tf0mENv0mSNUvAFi0GltnIL6bt6hcK9MscsSwmNyOsWx4W8Xt6DZflKf4Fzvz1ws7YAK+a0PdGFc8+7BR05bedeUrx8Eugx7qXZyC9U8rUfpB2OjE3HVSe4J2TXeG47+IBGqBn787Bcn/MAtbYWxMbbah9u1XLpDWkBpvSFqsVSznp1Aqk71xbpoTK/FZapDVazK4DDc1940MiqQyY3S0WxKgN5Chiy/84lKfh1mLMnL+dPBezqboam/A/rhv+ulD09wTOKQ9YkwBUtaix29YCCU7oMtgklzk+7kCRu+9zN+dEo/b5Rn7Nc4pAM/z+Wn8usReN0F7O1FisUZmg3S65Gm6s7BONO9y4uuTTf0Wm344B1iBx+o53hFOi3RXCq9Hx4iF2xg23jxt4TH2A=='

# Buzón de entregas (además de Classroom): el contenedor del IES, por
# ejemplo 'http://10.0.0.50:8080', o un servicio de Render. Si se deja
# con CAMBIAR, el envío se salta y solo queda el archivo del Escritorio.
$urlBuzon = 'http://CAMBIAR:8080'
$fichaBuzon = 'SOR-02-12'
$cifradoOK = $false

$escritorio = [Environment]::GetFolderPath('Desktop')
$archivo = Join-Path $escritorio ("Entrega_SOR_02-12_{0}_{1}.cms" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd_HH-mm'))
$rutaCer = Join-Path $env:TEMP "certificado_profesor_sor.cer"

$contenido = @($lineas) + '' + '== Evidencias (solo las ve el profesor) ==' + @($evidencias)

try {
    [IO.File]::WriteAllBytes($rutaCer, [Convert]::FromBase64String($certificadoProfesor))
    Protect-CmsMessage -To $rutaCer -Content ($contenido -join "`r`n") -OutFile $archivo -ErrorAction Stop
    Write-Host ""
    Write-Host "Entrega cifrada guardada en: $archivo" -ForegroundColor Green
    Write-Host "Súbela a Classroom tal cual. Si la abres verás texto ilegible: es normal." -ForegroundColor Green
    $cifradoOK = $true
} catch {
    Write-Host ""
    Write-Host "No se pudo cifrar la entrega: $(($_.Exception.Message -split "`r?`n")[0])" -ForegroundColor Red
    Write-Host "Avisa al profesor. No se ha guardado ningún archivo." -ForegroundColor Red
} finally {
    Remove-Item $rutaCer -ErrorAction SilentlyContinue
}

# ---------- Envío al buzón del profesor ----------
if ($cifradoOK -and $urlBuzon -notlike '*CAMBIAR*') {
    try {
        [Net.ServicePointManager]::SecurityProtocol = 'Tls12'
        Write-Host "Enviando la entrega al profesor (puede tardar hasta un minuto)..." -ForegroundColor Cyan
        Invoke-RestMethod -Uri "$urlBuzon/" -TimeoutSec 90 | Out-Null   # despierta el servicio
        $consulta = "alumno=$([uri]::EscapeDataString($alumno))&cliente=$([uri]::EscapeDataString($env:COMPUTERNAME))"
        $r = Invoke-RestMethod -Uri "$urlBuzon/entregas/$fichaBuzon`?$consulta" -Method Post `
                -Body (Get-Content -Path $archivo -Raw) -ContentType 'text/plain' -TimeoutSec 60
        Write-Host "Entrega recibida por el profesor: $($r.archivo)" -ForegroundColor Green
        Write-Host "Aun así, súbela también a Classroom." -ForegroundColor Green
    } catch {
        Write-Host "No se pudo enviar al buzón: $(($_.Exception.Message -split "`r?`n")[0])" -ForegroundColor Yellow
        Write-Host "No pasa nada: sube a Classroom el archivo del Escritorio." -ForegroundColor Yellow
    }
}
}
