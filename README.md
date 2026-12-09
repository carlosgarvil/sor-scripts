# sor-scripts

Scripts de PowerShell para el módulo **Sistemas Operativos en Red (SOR)**, 2º de SMR.

## Guías de corrección de fichas (las ejecuta el alumnado)

En el **cliente Windows 10**, con sesión de `SOR\Administrator` y `SRV-DC01-XX` encendido, abre PowerShell y pega:

```powershell
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
irm https://raw.githubusercontent.com/carlosgarvil/sor-scripts/main/correccion/Corregir-Ficha-SOR-02-12.ps1 | iex
```

- `irm` descarga el script y `iex` lo ejecuta en memoria: no se guarda ningún `.ps1`, así que no le afecta la directiva de ejecución.
- **Dirección corta (GitHub Pages):** `irm carlosgarvil.github.io/sor-scripts/g/0212.txt | iex`. Los archivos de `g/` son lanzadores de una línea, solo con caracteres ASCII, que descargan el script completo de `raw.githubusercontent.com`. Se usa `.txt` porque GitHub Pages sirve los `.ps1` como binarios y PowerShell estropearía las tildes; el script real se descarga como texto UTF-8.
- Es una **guía**, no se entrega: muestra en la consola qué está bien (`[OK]`, en verde) y qué falta (`[FALLO]`, en rojo, con el apartado de la ficha) y guarda lo mismo en el Escritorio (`Guia_SOR_...txt`). Se puede ejecutar tantas veces como se quiera.
- Solo se ejecutan así los scripts de este repositorio. No ejecutes con `irm | iex` scripts de origen desconocido.

| Script | Ficha |
|---|---|
| `correccion/Corregir-Ficha-SOR-02-12.ps1` | 02/12/2026 · Skills (I) usuarios y directivas (guía) |
| `correccion/Corregir-Ficha-SOR-02-12-cifrado.ps1` | La misma, en modo examen (cifrada) |
| `correccion/Corregir-Ficha-SOR-03-12.ps1` | 03/12/2026 · Usuarios locales, plantillas y derechos (guía) · corto: `g/0312.txt` |

En las guías, lo que un script no puede comprobar (lo que se ve en la sesión de otro usuario, las respuestas de «Mi registro», las capturas…) sale como `[MANUAL]` y no cuenta en el total: no se simula. Las partes opcionales de la ficha salen como `[OPCIONAL]` y tampoco cuentan.

### Modo examen (cifrado)

Los scripts `*-cifrado.ps1` muestran las comprobaciones en pantalla, pero solo guardan en el Escritorio un archivo **cifrado** `Entrega_SOR_...cms` con la parte pública del certificado del profesor. Ese archivo es el que se sube a Classroom. Si se abre, solo se ve un bloque `-----BEGIN CMS-----`: es normal.

El archivo cifrado incluye además evidencias del laboratorio que no salen en pantalla (SID y GUID del dominio, GUID y fecha de creación de cada objeto, identificador de la máquina virtual). Sirven para detectar entregas fabricadas o copiadas.

Los scripts de `correccion/` están en UTF-8 **sin BOM** para que funcionen con `irm | iex`.

### Para el profesor (modo examen)

`correccion/profesor/descifrar-entregas.sh` (Ubuntu) descifra con `openssl` todas las entregas `.cms` de una carpeta y crea un resumen `.csv` con alumno, cliente, resultado y SID del dominio. Si dos entregas tienen el mismo SID (vienen del mismo laboratorio), lo marca. Por defecto usa la clave de `~/certificado-sor`:

```bash
./descifrar-entregas.sh ~/Descargas/entregas
```

La clave privada **nunca** se sube a este repositorio.

## Informes de Active Directory

Informe de texto con el servidor, las unidades organizativas, los usuarios, los grupos y las GPO.

| Carpeta | Script | Dónde se ejecuta |
|---|---|---|
| `informes/servidor` | `Informe-AD.ps1` | En el controlador de dominio. Guarda el informe en su Escritorio. |
| `informes/cliente-cifrado` | `1-Crear-Certificado-Profesor.ps1` | Profesor, una vez, en su equipo. |
| | `2-Informe-AD-remoto.ps1` | Alumnado, en el cliente. Guarda el informe cifrado. |
| | `3-Descifrar-Informes.ps1` | Profesor, para descifrar los informes. |
| `informes/profesor` | `Informe-AD-profesor.ps1` | Portátil del profesor, por WinRM. |
| | `Informe-AD-ssh-profesor.ps1` | Portátil del profesor, por SSH. El script no se copia al servidor. |

Los scripts de `informes/` están en UTF-8 **con BOM**, para que las tildes salgan bien al ejecutarlos como archivo en Windows PowerShell 5.1.

Si Windows no deja ejecutar un `.ps1` descargado:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
```

## Guías

- `guias/Guia-entrega-examen.md`: cómo prepara el alumnado el adaptador `PUENTE` y qué hace al entregar.

## Buzón de entregas en un contenedor del IES (recomendado)

La misma aplicación de `servidor-entregas/` puede ir en un contenedor LXC de Proxmox dentro de la red del instituto. Así solo se puede entregar desde dentro del centro, el disco no se borra y no hace falta internet, solo la red local.

1. En Proxmox, crea un contenedor Debian 12 o Ubuntu 24.04 (1 núcleo, 512 MB de RAM, 4 GB de disco) con IP fija en la red del IES.
2. Dentro del contenedor, como root:

   ```bash
   apt update && apt install -y git
   git clone https://github.com/carlosgarvil/sor-scripts
   cd sor-scripts/servidor-entregas && bash instalar.sh
   ```

   Al terminar muestra la dirección (`http://IP:8080`) y el token del profesor. Las entregas se guardan en `/srv/entregas/<ficha>/`.
3. Pon esa dirección en `$urlBuzon` del script cifrado.
4. Comprueba desde un cliente del aula que llega: `Test-NetConnection IP -Port 8080`.

Para recoger las entregas en Ubuntu: `scp -r root@IP:/srv/entregas/SOR-02-12 .` o la descarga en .zip con el token (abajo).

## Buzón de entregas en Render (prueba)

`servidor-entregas/` es una aplicación mínima (Flask) que recibe las entregas cifradas directamente desde el script, además de Classroom. No pide autenticación al alumnado: como las entregas van cifradas con el certificado del profesor, nadie más puede leerlas.

| Dirección | Para qué |
|---|---|
| `GET /` | Comprobar que está en marcha (y despertarlo) |
| `POST /entregas/<ficha>?alumno=...&cliente=...` | Recibe una entrega `.cms` (máx. 256 KB) |
| `GET /profesor/<ficha>?token=...` | Lista las entregas recibidas |
| `GET /profesor/<ficha>.zip?token=...` | Descarga todas las entregas de esa ficha en un .zip |

**Desplegar:** en Render, *New → Blueprint*, elige este repositorio y usa `render.yaml`. Crea el servicio `sor-entregas` y genera un `TOKEN_PROFESOR` aleatorio (lo ves en *Environment*). Después pon la dirección del servicio en `$urlBuzon` del script cifrado.

**Descargar y descifrar en Ubuntu:**

```bash
curl -o entregas.zip "https://TU-SERVICIO.onrender.com/profesor/SOR-02-12.zip?token=TU_TOKEN"
unzip entregas.zip -d entregas && ./correccion/profesor/descifrar-entregas.sh entregas
```

**Ojo con el plan gratuito:** el disco se borra cuando el servicio se duerme (tras unos 15 minutos sin uso), se reinicia o se vuelve a desplegar. Descarga el .zip en cuanto terminen de entregar. Classroom sigue siendo la entrega oficial.

## SOM (1º SMR) · guías de corrección

Mientras no haya un repositorio propio para SOM, sus guías están en `som/`. Se ejecutan en PowerShell **dentro de la VM con Windows 10** y no necesitan administrador.

| Script | Ficha | Dirección corta |
|---|---|---|
| `som/Corregir-Ficha-SOM-15-12.ps1` | 15/12/2026 · Actualizaciones, atributos y permisos NTFS | `irm carlosgarvil.github.io/sor-scripts/g/som-1512.txt \| iex` |

Piden el nombre del alumno y comprueban que el equipo se llama `PC-` seguido de sus iniciales o su nombre. Lo que no se ve desde Windows (las instantáneas de VirtualBox, lo que pasa en el Explorador, las respuestas) sale como `[MANUAL]`.
