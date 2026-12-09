# ============================================================
#  Corregir-Ficha-SOR-02-12.ps1
#  Comprueba la ficha del 02/12/2026 · Skills (I) usuarios y directivas
#  (tareas 5 y 8, y la limpieza del experimento de herencia).
#
#  Dónde se ejecuta: en el CLIENTE Windows 10, con sesión de
#  SOR\Administrator y SRV-DC01-XX encendido. Usa las RSAT del cliente:
#  no hace falta sesión remota.
#
#  Resultado: en el Escritorio, un .txt con la corrección y un .zip
#  para entregar (el .txt y su huella SHA-256). El texto también se
#  copia al portapapeles.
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

# ---------- Guardar ----------
$escritorio = [Environment]::GetFolderPath('Desktop')
$archivo = Join-Path $escritorio ("Correccion_SOR_02-12_{0}_{1}.txt" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd_HH-mm'))
$lineas | Out-File -FilePath $archivo -Encoding UTF8
Write-Host ""
Write-Host "Guardado en: $archivo" -ForegroundColor Green

# Paquete para entregar: el .txt y su huella SHA-256 dentro de un .zip
try {
    $hash    = (Get-FileHash -Path $archivo -Algorithm SHA256).Hash
    $nombre  = Split-Path $archivo -Leaf
    $archSha = [IO.Path]::ChangeExtension($archivo, 'sha256')
    "$hash  $nombre" | Out-File -FilePath $archSha -Encoding ASCII
    $zip = [IO.Path]::ChangeExtension($archivo, 'zip')
    Compress-Archive -Path $archivo, $archSha -DestinationPath $zip -Force
    Remove-Item $archSha
    Write-Host "Para entregar: $zip" -ForegroundColor Green
} catch {
    Write-Host "No se pudo crear el .zip: entrega el archivo .txt del Escritorio." -ForegroundColor Yellow
}

# El portapapeles a veces está ocupado (por ejemplo, por el portapapeles
# compartido de VirtualBox): se intenta tres veces y, si no, se avisa.
$copiado = $false
for ($i = 1; $i -le 3 -and -not $copiado; $i++) {
    try {
        $lineas -join "`r`n" | Set-Clipboard -ErrorAction Stop
        $copiado = $true
    } catch {
        Start-Sleep -Milliseconds 500
    }
}
if ($copiado) {
    Write-Host "El resultado también está copiado en el portapapeles." -ForegroundColor Green
} else {
    Write-Host "No se pudo copiar al portapapeles: entrega el archivo del Escritorio." -ForegroundColor Yellow
}
}
