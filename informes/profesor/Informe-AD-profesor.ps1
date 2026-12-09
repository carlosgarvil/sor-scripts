# ============================================================
#  Informe-AD-profesor.ps1
#  Se ejecuta en el PC DEL PROFESOR (no unido a ningún dominio).
#  Se conecta por IP al servidor de un alumno, saca el informe de
#  Active Directory y lo guarda como Informe_AD_SRV-DC01-XX_<fecha>.txt
#  Al terminar pregunta si quieres capturar otro alumno.
#
#  Requisitos en este PC (una sola vez, PowerShell como administrador):
#     Start-Service WinRM
#     Set-Item WSMan:\localhost\Client\TrustedHosts -Value "*" -Force
# ============================================================

$contrasenaPorDefecto = "Malaga.2023"

# Carpeta donde se guardan los informes
$carpeta = Join-Path ([Environment]::GetFolderPath("Desktop")) "Informes_Examen"
New-Item -ItemType Directory -Path $carpeta -Force | Out-Null

# Bloque que se ejecuta EN EL SERVIDOR del alumno
$bloque = {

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

    # Devuelve al PC del profesor el nombre del servidor y las líneas del informe
    [PSCustomObject]@{
        Servidor = $env:COMPUTERNAME
        Lineas   = $informe.ToArray()
    }
}

# ---------------- BUCLE: un alumno cada vez -----------------
do {
    Write-Host ""
    Write-Host "----- Nuevo alumno -----" -ForegroundColor Cyan

    $ip = Read-Host "IP del servidor del alumno"
    $dominioNetBIOS = Read-Host "Dominio del alumno (nombre NetBIOS, ej. EMPRESA05)"
    $admin = Read-Host "Usuario administrador (Enter = Administrador)"
    if ([string]::IsNullOrWhiteSpace($admin)) { $admin = "Administrador" }
    $usuario = "$dominioNetBIOS\$admin"

    $clave = Read-Host "Contrasena (Enter = la de por defecto)" -AsSecureString
    if ($clave.Length -eq 0) {
        $clave = ConvertTo-SecureString $contrasenaPorDefecto -AsPlainText -Force
    }
    $credencial = New-Object System.Management.Automation.PSCredential ($usuario, $clave)

    Write-Host "Conectando con $ip como $usuario ..." -ForegroundColor Cyan
    try {
        $resultado = Invoke-Command -ComputerName $ip -Credential $credencial `
                                    -Authentication Negotiate -ScriptBlock $bloque -ErrorAction Stop

        $fecha   = Get-Date -Format "yyyy-MM-dd_HH-mm"
        $archivo = Join-Path $carpeta "Informe_AD_$($resultado.Servidor)_$fecha.txt"
        $resultado.Lineas | Out-File -FilePath $archivo -Encoding UTF8

        Write-Host "OK -> $archivo" -ForegroundColor Green
    } catch {
        Write-Host "ERROR con $ip : $($_.Exception.Message)" -ForegroundColor Red
    }

    $otro = Read-Host "¿Capturar otro alumno? (S/N)"
} while ($otro -match '^[sS]')

Write-Host "Informes en: $carpeta" -ForegroundColor Green
explorer $carpeta
