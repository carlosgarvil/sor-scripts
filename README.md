# sor-scripts

Scripts de PowerShell para el módulo **Sistemas Operativos en Red (SOR)**, 2º de SMR.

## Corrección de fichas (las ejecuta el alumnado)

En el **cliente Windows 10**, con sesión de `SOR\Administrator` y `SRV-DC01-XX` encendido, abre PowerShell y pega:

```powershell
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
irm https://raw.githubusercontent.com/carlosgarvil/sor-scripts/main/correccion/Corregir-Ficha-SOR-02-12.ps1 | iex
```

- `irm` descarga el script y `iex` lo ejecuta en memoria: no se guarda ningún `.ps1`, así que no le afecta la directiva de ejecución.
- En el Escritorio quedan `Correccion_SOR_...txt` y `Correccion_SOR_...zip`. **Se entrega el .zip**: lleva el .txt y su huella SHA-256. El texto también se copia al portapapeles.
- Solo se ejecutan así los scripts de este repositorio. No ejecutes con `irm | iex` scripts de origen desconocido.

| Script | Ficha |
|---|---|
| `correccion/Corregir-Ficha-SOR-02-12.ps1` | 02/12/2026 · Skills (I) usuarios y directivas |
| `correccion/Corregir-Ficha-SOR-02-12-cifrado.ps1` | La misma, en versión evaluable (cifrada) |

### Versión evaluable (cifrada)

Los scripts `*-cifrado.ps1` muestran las comprobaciones en pantalla, pero solo guardan en el Escritorio un archivo **cifrado** `Entrega_SOR_...cms` con la parte pública del certificado del profesor. Ese archivo es el que se sube a Classroom. Si se abre, solo se ve un bloque `-----BEGIN CMS-----`: es normal.

El archivo cifrado incluye además evidencias del laboratorio que no salen en pantalla (SID y GUID del dominio, GUID y fecha de creación de cada objeto, identificador de la máquina virtual). Sirven para detectar entregas fabricadas o copiadas.

Los scripts de `correccion/` están en UTF-8 **sin BOM** para que funcionen con `irm | iex`.

### Para el profesor

`correccion/profesor/Comprobar-Entregas.ps1` abre todos los `Correccion_*.zip` de una carpeta (por ejemplo, la descarga de Classroom), comprueba que cada .txt conserva su huella SHA-256 y muestra una tabla con el alumno, el resultado y si el archivo está `OK` o `ALTERADO`. También guarda la tabla en un .csv.

La huella detecta cambios hechos a mano en el .txt, pero no es una firma: quien sepa calcular un SHA-256 puede rehacerla.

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
