# ============================================================
#  Comprobar-Entregas.ps1
#  LO EJECUTA EL PROFESOR. Revisa los .zip de las correcciones
#  descargados de Classroom: abre cada uno y comprueba que el .txt
#  sigue teniendo la misma huella SHA-256 que se guardó al generarlo.
#
#  OK       -> el .txt no ha cambiado desde que lo creó el script.
#  ALTERADO -> el .txt se ha modificado después (o el .sha256).
#
#  Ojo: esto detecta cambios hechos a mano en el .txt, pero quien
#  sepa calcular un SHA-256 puede rehacer también la huella.
# ============================================================

$carpeta = Read-Host "Carpeta con los .zip (Enter = Descargas)"
if ([string]::IsNullOrWhiteSpace($carpeta)) {
    $carpeta = Join-Path $env:USERPROFILE "Downloads"
}

$zips = Get-ChildItem -Path $carpeta -Filter "Correccion_*.zip" -Recurse
if (-not $zips) {
    Write-Host "No hay archivos Correccion_*.zip en $carpeta" -ForegroundColor Yellow
    return
}

$resultados = foreach ($z in $zips) {
    $tmp = Join-Path $env:TEMP ("revisar_" + [guid]::NewGuid())
    $estado = ""; $alumno = ""; $nota = ""
    try {
        Expand-Archive -Path $z.FullName -DestinationPath $tmp -Force
        $txt = Get-ChildItem $tmp -Filter *.txt | Select-Object -First 1
        $sha = Get-ChildItem $tmp -Filter *.sha256 | Select-Object -First 1
        if (-not $txt -or -not $sha) {
            $estado = "INCOMPLETO"
        } else {
            $esperado = ((Get-Content $sha.FullName -Raw).Trim() -split '\s+')[0]
            $real     = (Get-FileHash $txt.FullName -Algorithm SHA256).Hash
            $estado   = if ($real -eq $esperado) { "OK" } else { "ALTERADO" }
            $contenido = Get-Content $txt.FullName -Encoding UTF8
            $alumno = (($contenido | Select-String '^Alumno/a\s*:\s*(.*)$').Matches.Groups[1].Value)
            $nota   = (($contenido | Select-String 'Comprobaciones correctas:\s*(.*)$').Matches.Groups[1].Value)
        }
    } catch {
        $estado = "ERROR: $(($_.Exception.Message -split "`r?`n")[0])"
    } finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    [PSCustomObject]@{ Archivo = $z.Name; Alumno = $alumno; Resultado = $nota; Huella = $estado }
}

$resultados | Sort-Object Alumno | Format-Table -AutoSize -Wrap
$csv = Join-Path $carpeta ("Revision_entregas_{0}.csv" -f (Get-Date -Format 'yyyy-MM-dd_HH-mm'))
$resultados | Export-Csv -Path $csv -NoTypeInformation -Encoding UTF8 -Delimiter ';'
Write-Host "Resumen guardado en: $csv" -ForegroundColor Green
