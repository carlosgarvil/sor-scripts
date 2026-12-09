# ============================================================
#  Informe-AD.ps1
#  Genera un informe de texto con:
#    - Datos del servidor (nombre, SO, IP, dominio)
#    - Unidades organizativas
#    - Usuarios
#    - Grupos y sus miembros
#    - GPO y dónde están vinculadas
#  Ejecutar en el controlador de dominio, como administrador.
# ============================================================

Import-Module ActiveDirectory
Import-Module GroupPolicy

# $true  = oculta los usuarios y grupos que crea Windows (Administrador, Admins. del dominio...)
# $false = los muestra todos
$ocultarDelSistema = $true

# El informe se guarda en el Escritorio con el nombre del servidor y la fecha
$escritorio = [Environment]::GetFolderPath("Desktop")
$fecha      = Get-Date -Format "yyyy-MM-dd_HH-mm"
$archivo    = "$escritorio\Informe_AD_$($env:COMPUTERNAME)_$fecha.txt"

# Aquí se van acumulando las líneas del informe
$informe = New-Object System.Collections.Generic.List[string]

function Titulo($texto) {
    $informe.Add("")
    $informe.Add("=" * 70)
    $informe.Add("  $texto")
    $informe.Add("=" * 70)
}

# ------------------------------------------------------------
# 1. SERVIDOR
# ------------------------------------------------------------
$dominio = Get-ADDomain
$so      = (Get-CimInstance Win32_OperatingSystem).Caption
$ips     = (Get-NetIPAddress -AddressFamily IPv4 |
            Where-Object { $_.IPAddress -ne "127.0.0.1" }).IPAddress -join ", "

Titulo "INFORME DE ACTIVE DIRECTORY"
$informe.Add("Nombre del servidor : $env:COMPUTERNAME")
$informe.Add("Sistema operativo   : $so")
$informe.Add("Direccion IP        : $ips")
$informe.Add("Dominio             : $($dominio.DNSRoot)")
$informe.Add("Nombre NetBIOS      : $($dominio.NetBIOSName)")
$informe.Add("Fecha del informe   : $(Get-Date -Format 'dd/MM/yyyy HH:mm')")

# ------------------------------------------------------------
# 2. UNIDADES ORGANIZATIVAS
# ------------------------------------------------------------
$uos = @(Get-ADOrganizationalUnit -Filter * | Sort-Object DistinguishedName)

Titulo "UNIDADES ORGANIZATIVAS ($($uos.Count))"
foreach ($uo in $uos) {
    $informe.Add("- $($uo.Name)")
    $informe.Add("    Ruta: $($uo.DistinguishedName)")
}

# ------------------------------------------------------------
# 3. USUARIOS
# ------------------------------------------------------------
$usuarios = @(Get-ADUser -Filter * -Properties isCriticalSystemObject |
              Where-Object { -not ($ocultarDelSistema -and $_.isCriticalSystemObject) } |
              Sort-Object SamAccountName)

Titulo "USUARIOS ($($usuarios.Count))"
$tablaUsuarios = $usuarios | Format-Table -AutoSize `
    @{Label = "Usuario";   Expression = { $_.SamAccountName }},
    @{Label = "Nombre";    Expression = { $_.Name }},
    @{Label = "Activo";    Expression = { if ($_.Enabled) { "Si" } else { "No" } }},
    @{Label = "Ubicacion"; Expression = { ($_.DistinguishedName -split ",", 2)[1] }} |
    Out-String -Width 250
$informe.Add($tablaUsuarios)

# ------------------------------------------------------------
# 4. GRUPOS Y MIEMBROS
# ------------------------------------------------------------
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
            foreach ($m in $miembros) {
                $informe.Add("    * $($m.Name) ($($m.objectClass))")
            }
        }
    } catch {
        $informe.Add("    (no se pudieron leer los miembros)")
    }
}

# ------------------------------------------------------------
# 5. GPO Y VÍNCULOS
# ------------------------------------------------------------
$listaGpo = @(Get-GPO -All | Sort-Object DisplayName)

Titulo "DIRECTIVAS DE GRUPO - GPO ($($listaGpo.Count))"
foreach ($gpo in $listaGpo) {
    $informe.Add("- $($gpo.DisplayName)")
    $informe.Add("    Estado     : $($gpo.GpoStatus)")
    $informe.Add("    Creada     : $($gpo.CreationTime)")
    $informe.Add("    Modificada : $($gpo.ModificationTime)")

    # Dónde está vinculada (dominio o UO)
    [xml]$detalle = Get-GPOReport -Guid $gpo.Id -ReportType Xml
    $vinculos = $detalle.GPO.LinksTo
    if (-not $vinculos) {
        $informe.Add("    Vinculada a: (no está vinculada)")
    } else {
        foreach ($v in $vinculos) {
            $activo = if ($v.Enabled -eq "true") { "activo" } else { "desactivado" }
            $informe.Add("    Vinculada a: $($v.SOMPath)  [$activo]")
        }
    }
}

# ------------------------------------------------------------
# GUARDAR Y ABRIR
# ------------------------------------------------------------
$informe.Add("")
$informe.Add("=== Fin del informe ===")
$informe | Out-File -FilePath $archivo -Encoding UTF8

Write-Host "Informe guardado en: $archivo" -ForegroundColor Green
notepad $archivo
