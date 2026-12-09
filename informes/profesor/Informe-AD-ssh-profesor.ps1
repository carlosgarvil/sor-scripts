# ============================================================
#  Informe-AD-ssh-profesor.ps1
#  Se ejecuta en el PORTÁTIL DEL PROFESOR (Windows 11 Home vale).
#  El script del informe está SOLO aquí: viaja por SSH, se ejecuta
#  en el servidor del alumno y el resultado vuelve a este equipo.
#  En el servidor no se copia ni se guarda nada.
#
#  Requisitos:
#   - Portátil: cliente SSH (viene con Windows 10/11).
#   - Servidor del alumno: servicio sshd en marcha y la interfaz en
#     modo puente (VirtualBox: Adaptador puente / VMware: Bridged).
# ============================================================

# Carpeta donde se guardan los informes
$carpeta = Join-Path ([Environment]::GetFolderPath("Desktop")) "Informes_Examen"
New-Item -ItemType Directory -Path $carpeta -Force | Out-Null

# Archivo temporal de huellas SSH: se borra antes de cada conexión, porque
# en el aula la misma IP puede ser hoy de un servidor y mañana de otro.
$huellas = Join-Path $env:TEMP "informes_ad_known_hosts"

# ------------------------------------------------------------
# SCRIPT QUE SE EJECUTA EN EL SERVIDOR
# Devuelve el informe codificado en Base64 entre dos marcas, para
# que las tildes y eñes lleguen bien sea cual sea el idioma del servidor.
# ------------------------------------------------------------
$scriptRemoto = @'
$ProgressPreference = 'SilentlyContinue'
Import-Module ActiveDirectory
Import-Module GroupPolicy

# $true = oculta usuarios y grupos que crea Windows (Administrador, Admins. del dominio...)
$ocultarDelSistema = $true

$informe = New-Object System.Collections.Generic.List[string]

function Titulo($texto) {
    $informe.Add("")
    $informe.Add("=" * 70)
    $informe.Add("  $texto")
    $informe.Add("=" * 70)
}

# --- SERVIDOR ---
$dominioAD = Get-ADDomain
$so        = (Get-CimInstance Win32_OperatingSystem).Caption
$ips       = (Get-NetIPAddress -AddressFamily IPv4 |
              Where-Object { $_.IPAddress -ne "127.0.0.1" }).IPAddress -join ", "

Titulo "INFORME DE ACTIVE DIRECTORY"
$informe.Add("Nombre del servidor : $env:COMPUTERNAME")
$informe.Add("Sistema operativo   : $so")
$informe.Add("Direcciones IP      : $ips")
$informe.Add("Dominio             : $($dominioAD.DNSRoot)")
$informe.Add("Nombre NetBIOS      : $($dominioAD.NetBIOSName)")
$informe.Add("Fecha del informe   : $(Get-Date -Format 'dd/MM/yyyy HH:mm')")

# --- UNIDADES ORGANIZATIVAS ---
$uos = @(Get-ADOrganizationalUnit -Filter * | Sort-Object DistinguishedName)
Titulo "UNIDADES ORGANIZATIVAS ($($uos.Count))"
foreach ($uo in $uos) {
    $informe.Add("- $($uo.Name)")
    $informe.Add("    Ruta: $($uo.DistinguishedName)")
}

# --- USUARIOS ---
$usuarios = @(Get-ADUser -Filter * -Properties isCriticalSystemObject |
              Where-Object { -not ($ocultarDelSistema -and $_.isCriticalSystemObject) } |
              Sort-Object SamAccountName)
Titulo "USUARIOS ($($usuarios.Count))"
$tabla = $usuarios | Format-Table -AutoSize `
    @{Label = "Usuario";   Expression = { $_.SamAccountName }},
    @{Label = "Nombre";    Expression = { $_.Name }},
    @{Label = "Activo";    Expression = { if ($_.Enabled) { "Si" } else { "No" } }},
    @{Label = "Ubicacion"; Expression = { ($_.DistinguishedName -split ",", 2)[1] }} |
    Out-String -Width 250
$informe.Add($tabla)

# --- GRUPOS Y MIEMBROS ---
$grupos = @(Get-ADGroup -Filter * -Properties isCriticalSystemObject |
            Where-Object { -not ($ocultarDelSistema -and $_.isCriticalSystemObject) } |
            Sort-Object Name)
Titulo "GRUPOS ($($grupos.Count))"
foreach ($grupo in $grupos) {
    $informe.Add("- $($grupo.Name)  [Ambito: $($grupo.GroupScope) | Tipo: $($grupo.GroupCategory)]")
    try {
        $miembros = @(Get-ADGroupMember -Identity $grupo -ErrorAction Stop | Sort-Object Name)
        if ($miembros.Count -eq 0) {
            $informe.Add("    (sin miembros)")
        } else {
            foreach ($m in $miembros) { $informe.Add("    * $($m.Name) ($($m.objectClass))") }
        }
    } catch {
        $informe.Add("    (no se pudieron leer los miembros)")
    }
}

# --- GPO Y VÍNCULOS ---
$listaGpo = @(Get-GPO -All | Sort-Object DisplayName)
Titulo "DIRECTIVAS DE GRUPO - GPO ($($listaGpo.Count))"
foreach ($gpo in $listaGpo) {
    $informe.Add("- $($gpo.DisplayName)")
    $informe.Add("    Estado     : $($gpo.GpoStatus)")
    $informe.Add("    Creada     : $($gpo.CreationTime)")
    $informe.Add("    Modificada : $($gpo.ModificationTime)")
    [xml]$detalle = Get-GPOReport -Guid $gpo.Id -ReportType Xml
    $vinculos = $detalle.GPO.LinksTo
    if (-not $vinculos) {
        $informe.Add("    Vinculada a: (no esta vinculada)")
    } else {
        foreach ($v in $vinculos) {
            $activo = if ($v.Enabled -eq "true") { "activo" } else { "desactivado" }
            $informe.Add("    Vinculada a: $($v.SOMPath)  [$activo]")
        }
    }
}

$informe.Add("")
$informe.Add("=== Fin del informe ===")

# Salida: informe en Base64 entre marcas
$texto = $informe -join "`r`n"
'==INICIO=='
[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($texto))
'==FIN=='
'@

# El script viaja en Base64 por la entrada estándar de SSH.
# En el servidor, PowerShell lo lee, lo decodifica y lo ejecuta.
$scriptB64     = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($scriptRemoto))
$comandoRemoto = 'powershell -NoProfile -NonInteractive -Command iex([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String([Console]::In.ReadToEnd())))'

# ---------------- BUCLE: un alumno cada vez -----------------
do {
    Write-Host ""
    Write-Host "----- Nuevo servidor -----" -ForegroundColor Cyan

    $ip = Read-Host "IP del servidor del alumno"
    $usuario = Read-Host "Usuario (Enter = Administrador; si falla, prueba DOMINIO\Administrador)"
    if ([string]::IsNullOrWhiteSpace($usuario)) { $usuario = "Administrador" }

    Remove-Item $huellas -ErrorAction SilentlyContinue
    Write-Host "Conectando con $ip como $usuario (te pedira la contrasena)..." -ForegroundColor Cyan

    $salida = $scriptB64 | & ssh.exe `
        -o ConnectTimeout=10 `
        -o StrictHostKeyChecking=no `
        -o "UserKnownHostsFile=$huellas" `
        -o LogLevel=ERROR `
        -l $usuario $ip $comandoRemoto

    $todo = ($salida | Out-String)
    if ($LASTEXITCODE -ne 0 -and $todo -notmatch '==INICIO==') {
        Write-Host "ERROR: no se pudo conectar o ejecutar en $ip (codigo $LASTEXITCODE)." -ForegroundColor Red
    } elseif ($todo -match '==INICIO==\s*([A-Za-z0-9+/=\s]+?)\s*==FIN==') {
        $b64     = $Matches[1] -replace '\s', ''
        $informe = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))

        # Nombre del servidor sacado del propio informe
        $servidor = "DESCONOCIDO"
        if ($informe -match 'Nombre del servidor\s*:\s*(\S+)') { $servidor = $Matches[1] }

        $fecha   = Get-Date -Format "yyyy-MM-dd_HH-mm"
        $archivo = Join-Path $carpeta "Informe_AD_$($servidor)_$fecha.txt"
        $informe | Out-File -FilePath $archivo -Encoding UTF8
        Write-Host "OK -> $archivo" -ForegroundColor Green
    } else {
        Write-Host "ERROR: el servidor respondio, pero no devolvio el informe. Esto es lo que llego:" -ForegroundColor Red
        Write-Host $todo
    }

    $otro = Read-Host "¿Capturar otro servidor? (S/N)"
} while ($otro -match '^[sS]')

Remove-Item $huellas -ErrorAction SilentlyContinue
Write-Host "Informes en: $carpeta" -ForegroundColor Green
explorer $carpeta
