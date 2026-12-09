# ============================================================
#  2-Informe-AD-remoto.ps1
#  Se ejecuta en el CLIENTE. Se conecta al servidor SRV-DC01-XX,
#  saca el informe de Active Directory y lo guarda CIFRADO
#  en el Escritorio del cliente. Solo el profesor puede abrirlo.
#  Informe: servidor, UO, usuarios, grupos y GPO.
# ============================================================

# ---------- CONFIGURACIÓN -----------------------------------
# Parte pública del certificado del profesor (contenido de certificado_publico.txt)
$certificadoProfesor = "PEGA_AQUI_EL_CERTIFICADO_PUBLICO"

# ------------------------------------------------------------

if ($certificadoProfesor -like "PEGA_AQUI*") {
    Write-Host "Falta pegar el certificado del profesor en el script." -ForegroundColor Red
    return
}

# 1. Nombre del servidor: se piden los dos dígitos (XX de SRV-DC01-XX)
do {
    $numero = Read-Host "Numero de tu servidor (dos digitos, ej. 05)"
} until ($numero -match '^\d{2}$')
$servidor = "SRV-DC01-$numero"

# 2. Usuario administrador (Administrador o Administrator, según el idioma)
do {
    $nombreAdmin = Read-Host "Usuario administrador del dominio (Administrador / Administrator)"
} until (-not [string]::IsNullOrWhiteSpace($nombreAdmin))
$dominio = (Get-CimInstance Win32_ComputerSystem).Domain
if ($nombreAdmin -match '[@\\]') {
    $usuario = $nombreAdmin                  # ya viene como DOMINIO\usuario o usuario@dominio
} else {
    $usuario = "$nombreAdmin@$dominio"
}

# 3. Contraseña del administrador (no se ve al escribirla)
$claveSegura = Read-Host "Contrasena de $usuario" -AsSecureString
$credencial  = New-Object System.Management.Automation.PSCredential ($usuario, $claveSegura)

Write-Host "Conectando con $servidor como $usuario ..." -ForegroundColor Cyan

# 4. Todo lo que hay dentro de este bloque se ejecuta EN EL SERVIDOR
$bloque = {

    Import-Module ActiveDirectory
    Import-Module GroupPolicy

    # $true = oculta usuarios y grupos que crea Windows (Administrator, Domain Admins...)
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
    $informe.Add("Direccion IP        : $ips")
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

    # Devuelve las líneas al cliente
    $informe
}

# 5. Ejecutar el bloque en el servidor y recoger el resultado
try {
    $lineas = Invoke-Command -ComputerName $servidor -Credential $credencial -ScriptBlock $bloque -ErrorAction Stop
} catch {
    Write-Host "No se pudo conectar con $servidor : $($_.Exception.Message)" -ForegroundColor Red
    return
}

# 6. Cifrar con el certificado público del profesor y guardar en el Escritorio
#    (el informe en claro nunca se guarda en disco)
$rutaCer = Join-Path $env:TEMP "certificado_profesor.cer"
[IO.File]::WriteAllBytes($rutaCer, [Convert]::FromBase64String($certificadoProfesor))

$escritorio = [Environment]::GetFolderPath("Desktop")
$fecha      = Get-Date -Format "yyyy-MM-dd_HH-mm"
$archivo    = "$escritorio\Informe_AD_$($servidor)_$($fecha)_cifrado.txt"

try {
    Protect-CmsMessage -To $rutaCer -Content ($lineas -join "`r`n") -OutFile $archivo -ErrorAction Stop
    Write-Host "Informe CIFRADO guardado en: $archivo" -ForegroundColor Green
    Write-Host "Entrega este archivo al profesor. Solo el puede abrirlo."
} catch {
    Write-Host "Error al cifrar: $($_.Exception.Message)" -ForegroundColor Red
} finally {
    Remove-Item $rutaCer -ErrorAction SilentlyContinue
}
