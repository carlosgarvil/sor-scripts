# ============================================================
#  Corregir-Ficha-SOM-15-12.ps1
#  Guía de corrección de la ficha de SOM del 15/12/2026 ·
#  Actualizaciones, atributos y permisos NTFS.
#
#  Dónde se ejecuta: en PowerShell DENTRO de la VM con Windows 10,
#  con el cable de red conectado. No hace falta administrador; si se
#  abre como administrador puede comprobar también Microsoft Defender.
#
#  Es una GUÍA para el alumnado: muestra en la consola qué está bien
#  ([OK]) y qué falta o está mal ([FALLO]) y guarda lo mismo en un
#  .txt en el Escritorio. Lo que no se puede comprobar desde Windows
#  sale como [MANUAL]: no se simula ni cuenta en el total.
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
             elseif ($texto -like '`[MANUAL`]*') { 'Magenta' }
             elseif ($texto -like '==*') { 'Cyan' }
             else { 'Gray' }
    Write-Host $texto -ForegroundColor $color
}

function Mensaje($err) { ($err.Exception.Message -split "`r?`n")[0] }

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

function Manual($texto) { Escribe "[MANUAL] $texto" }

function Titulo($texto) { Escribe ""; Escribe "== $texto ==" }

# Quita tildes y pasa a mayúsculas, para comparar nombres
function Normaliza($texto) {
    $t = $texto.Normalize([Text.NormalizationForm]::FormD)
    (-join ($t.ToCharArray() | Where-Object {
        [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne 'NonSpacingMark' })).ToUpper()
}

# ---------- Datos del alumno ----------
do {
    $alumno = Read-Host "Escribe tu nombre y apellidos"
} until ($alumno.Trim().Split(' ', [StringSplitOptions]::RemoveEmptyEntries).Count -ge 2)

$equipo  = $env:COMPUTERNAME
$version = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$so      = Get-CimInstance Win32_OperatingSystem

# ---------- Cabecera ----------
Escribe "GUÍA DE CORRECCIÓN · SOM · Ficha 15/12/2026 · Actualizaciones, atributos y permisos NTFS"
Escribe "Alumno/a      : $alumno"
Escribe "Equipo        : $equipo"
Escribe "Windows       : $($version.ProductName) $($version.DisplayVersion) · compilación $($version.CurrentBuild).$($version.UBR)"
Escribe "Instalado el  : $($so.InstallDate.ToString('dd/MM/yyyy HH:mm'))"
Escribe "Fecha         : $(Get-Date -Format 'dd/MM/yyyy HH:mm')"

try {

# ---------- La máquina ----------
Titulo "Tu máquina (ficha del 11/12, apartado 6)"

Comprueba "El equipo lleva tu nombre: PC- seguido de tus iniciales o tu nombre" {
    $h = Normaliza $equipo
    if ($h -like 'DESKTOP-*') { return "se llama $equipo, el nombre que pone Windows al azar: cámbialo con Rename-Computer" }
    if ($h -notlike 'PC-*') { return "se llama ${equipo}: tiene que empezar por PC-" }
    # Sin «de», «la», «del»…: «Juan de la Cruz Gil» -> JCG
    $palabras  = @((Normaliza $alumno).Split(' ', [StringSplitOptions]::RemoveEmptyEntries) |
                   Where-Object { $_ -notin 'DE', 'LA', 'DEL', 'LAS', 'LOS', 'Y', 'E' })
    $letras    = $palabras | ForEach-Object { [string]$_[0] }
    $iniciales = -join $letras
    $resto     = $h.Substring(3)
    # Vale con todas las iniciales, con las de nombre y primer apellido, o con el nombre o un apellido
    $coincide  = ($resto -like "*$iniciales*") -or
                 ($letras.Count -ge 2 -and $resto -like "*$(-join $letras[0..1])*") -or
                 ($palabras | Where-Object { $_.Length -ge 3 -and $resto -like "*$_*" })
    if (-not $coincide) { return "se llama $equipo y no se reconoce tu nombre ni tus iniciales ($iniciales)" }
    $true
}

Comprueba "La edición es Windows 10 Pro" {
    if ($version.EditionID -ne 'Professional') { return "la edición es $($version.EditionID) ($($version.ProductName))" }
    $true
}

# ---------- Actualizaciones ----------
Titulo "Actualizaciones (apartados 2 y 6)"

# Historial de Windows Update: instalaciones correctas después de instalar Windows
$historial = @()
try {
    $buscador = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
    $n = $buscador.GetTotalHistoryCount()
    if ($n -gt 0) {
        $desde = $so.InstallDate.ToUniversalTime()
        $historial = @($buscador.QueryHistory(0, $n) | Where-Object {
            $_.Operation -eq 1 -and $_.ResultCode -eq 2 -and $_.Date -gt $desde })
    }
} catch { }

Comprueba "Windows Update ha instalado actualizaciones (sin contar las definiciones de Defender)" {
    $reales = @($historial | Where-Object {
        $_.Title -notlike '*inteligencia de seguridad*' -and $_.Title -notlike '*Security Intelligence*' })
    if (-not $reales) { return "no hay ninguna instalada con éxito: lanza Buscar actualizaciones y espera a que termine" }
    $true
}

# La acumulativa se informa, pero no cuenta: con Windows 10 sin soporte puede que no
# llegue ninguna si la ISO ya traía la última (es justo la pregunta 2 de la ficha).
$acumulativa = $historial | Where-Object {
    $_.Title -like '*acumulativa para Windows 10*' -or $_.Title -like '*Cumulative Update for Windows 10*' } |
    Sort-Object Date -Descending | Select-Object -First 1
if ($acumulativa) {
    Escribe "        Última acumulativa instalada: $($acumulativa.Title)"
} else {
    Escribe "[AVISO] No se ha instalado ninguna actualización acumulativa. Puede ser normal si tu ISO ya traía la última de Windows 10: piénsalo para la pregunta 2."
}

Comprueba "No hay ningún reinicio pendiente de Windows Update" {
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') {
        return "Windows está esperando un reinicio: reinicia y vuelve a ejecutar la guía"
    }
    $true
}

# Defender: según la configuración puede pedir administrador; si no se puede leer, no cuenta
$defender = $null
try { $defender = Get-MpComputerStatus } catch { }
if ($defender) {
    Comprueba "Las definiciones de Microsoft Defender se han actualizado en los últimos 7 días" {
        $dias = ((Get-Date) - $defender.AntivirusSignatureLastUpdated).TotalDays
        if ($dias -gt 7) { return "la última actualización es del $($defender.AntivirusSignatureLastUpdated.ToString('dd/MM/yyyy'))" }
        $true
    }
} else {
    Manual "No se pudo leer el estado de Microsoft Defender: abre PowerShell como administrador para comprobarlo."
}

# ---------- Atributos ----------
Titulo "Atributos (apartado 4)"

Comprueba "Existe la carpeta C:\Pruebas" {
    if (-not (Test-Path C:\Pruebas -PathType Container)) { return "no existe" }
    $true
}

Comprueba "Existe C:\Pruebas\nota.txt" {
    if (-not (Test-Path C:\Pruebas\nota.txt -PathType Leaf)) { return "no existe" }
    $true
}

Comprueba "nota.txt ya no es de solo lectura ni está oculto (attrib -R -H, pregunta 7)" {
    $a = (Get-Item C:\Pruebas\nota.txt -Force).Attributes
    $quedan = @()
    if ($a -band [IO.FileAttributes]::ReadOnly) { $quedan += 'R (solo lectura)' }
    if ($a -band [IO.FileAttributes]::Hidden)   { $quedan += 'H (oculto)' }
    if ($quedan) { return "todavía tiene: $($quedan -join ', ')" }
    $true
}

Comprueba "Has cambiado el texto de nota.txt y lo has guardado (preguntas 6 y 7)" {
    $texto = (Get-Content C:\Pruebas\nota.txt -Raw -Force).Trim()
    if ($texto -eq 'Hola desde SOM') { return "sigue con el texto original: cámbialo en el Bloc de notas y guárdalo" }
    $true
}

# ---------- Permisos ----------
Titulo "Permisos NTFS, solo mirando (apartado 5)"

Comprueba "No has cambiado los permisos de C:\Pruebas (solo tiene permisos heredados)" {
    $acl = Get-Acl C:\Pruebas
    if ($acl.AreAccessRulesProtected) { return "se ha quitado la herencia" }
    $propios = @($acl.Access | Where-Object { -not $_.IsInherited })
    if ($propios) { return "tiene permisos añadidos a mano: $(($propios | ForEach-Object IdentityReference) -join ', ')" }
    $true
}

# ---------- Lo que no se puede comprobar ----------
Titulo "Lo que tienes que revisar tú (no se puede comprobar desde Windows)"
Manual "Las instantáneas «Recién instalado» y «Actualizado» están en VirtualBox, fuera de Windows: revísalas en el Ubuntu."
Manual "El historial de actualizaciones y el intento de desinstalar la última (pregunta 14): al volver a la instantánea no queda rastro."
Manual "Lo que se ve en el Explorador (archivos ocultos, el error al guardar) y la comparación con ls -ld en Ubuntu."
Manual "Las respuestas de las preguntas 1 a 15, las tablas de antes/después y de permisos, y el exit check."

} catch {
    Escribe ""
    Escribe "[ERROR] La guía se detuvo antes de terminar: $(Mensaje $_)"
} finally {

# ---------- Resumen ----------
Titulo "Resumen"
Escribe "Comprobaciones correctas: $($script:ok) de $($script:total)"
if ($script:ok -eq $script:total) {
    Escribe "¡Todo lo comprobable está bien! Revisa los puntos [MANUAL] y completa tu ficha."
} else {
    Escribe "Revisa los puntos en [FALLO]: entre paréntesis tienes el apartado de la ficha."
    Escribe "Puedes volver a ejecutar esta guía tantas veces como quieras."
}

# ---------- Guardar ----------
try {
    $escritorio = [Environment]::GetFolderPath('Desktop')
    $archivo = Join-Path $escritorio ("Guia_SOM_15-12_{0}_{1}.txt" -f $equipo, (Get-Date -Format 'yyyy-MM-dd_HH-mm'))
    $lineas | Out-File -FilePath $archivo -Encoding UTF8
    Write-Host ""
    Write-Host "Guardado también en: $archivo" -ForegroundColor Green
} catch {
    Write-Host "No se pudo guardar el .txt: $(Mensaje $_)" -ForegroundColor Yellow
}
}
