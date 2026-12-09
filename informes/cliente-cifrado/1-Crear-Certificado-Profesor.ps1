# ============================================================
#  1-Crear-Certificado-Profesor.ps1
#  LO EJECUTA SOLO EL PROFESOR, UNA VEZ, EN SU PROPIO EQUIPO.
#  Crea un certificado de cifrado de documentos:
#    - La parte PUBLICA se pega en el script del alumnado (sirve para cifrar).
#    - La parte PRIVADA se queda en este equipo (sirve para descifrar).
# ============================================================

$cert = New-SelfSignedCertificate `
    -Subject "CN=Profesor SOR - Informes AD" `
    -Type DocumentEncryptionCert `
    -KeyUsage KeyEncipherment, DataEncipherment `
    -KeyExportPolicy Exportable `
    -CertStoreLocation Cert:\CurrentUser\My `
    -NotAfter (Get-Date).AddYears(5)

$escritorio = [Environment]::GetFolderPath("Desktop")

# 1. Parte pública en Base64, lista para copiar y pegar en el script del alumnado
$publico = [Convert]::ToBase64String($cert.RawData)
$publico | Out-File "$escritorio\certificado_publico.txt" -Encoding ASCII

# 2. Copia de seguridad de la clave privada (protegida con contraseña)
#    ¡Guárdala en un pendrive! Si pierdes este equipo sin ella, no podrás descifrar nada.
$clavePfx = Read-Host "Contrasena para la copia de seguridad (.pfx)" -AsSecureString
Export-PfxCertificate -Cert $cert -FilePath "$escritorio\certificado_profesor_PRIVADO.pfx" -Password $clavePfx | Out-Null

Write-Host ""
Write-Host "Certificado creado. Huella: $($cert.Thumbprint)" -ForegroundColor Green
Write-Host "En el Escritorio tienes:"
Write-Host "  - certificado_publico.txt            -> copia su contenido en Informe-AD-remoto.ps1"
Write-Host "  - certificado_profesor_PRIVADO.pfx   -> copia de seguridad. NO se la des a nadie."
