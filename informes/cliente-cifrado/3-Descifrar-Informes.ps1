# ============================================================
#  3-Descifrar-Informes.ps1
#  LO EJECUTA SOLO EL PROFESOR, en el equipo donde creó el certificado
#  (o donde haya importado el .pfx).
#  Descifra todos los informes *_cifrado.txt de una carpeta.
# ============================================================

$carpeta = Read-Host "Carpeta con los informes cifrados (Enter = Escritorio)"
if ([string]::IsNullOrWhiteSpace($carpeta)) {
    $carpeta = [Environment]::GetFolderPath("Desktop")
}

$cifrados = Get-ChildItem -Path $carpeta -Filter "*_cifrado.txt" -Recurse
if (-not $cifrados) {
    Write-Host "No hay archivos *_cifrado.txt en $carpeta" -ForegroundColor Yellow
    return
}

foreach ($f in $cifrados) {
    $destino = $f.FullName -replace "_cifrado\.txt$", "_descifrado.txt"
    try {
        Unprotect-CmsMessage -Path $f.FullName -ErrorAction Stop |
            Out-File -FilePath $destino -Encoding UTF8
        Write-Host "OK    $($f.Name)" -ForegroundColor Green
    } catch {
        Write-Host "ERROR $($f.Name) : $($_.Exception.Message)" -ForegroundColor Red
    }
}
