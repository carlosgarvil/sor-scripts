"""
Buzón de entregas cifradas de SOR.

- POST /entregas/<ficha>?alumno=...&cliente=...   (sin autenticación)
  Recibe una entrega cifrada (.cms, texto que empieza por -----BEGIN CMS-----)
  y la guarda en disco. Como va cifrada con el certificado del profesor,
  nadie más puede leerla.
- GET /profesor/<ficha>?token=...       lista las entregas recibidas
- GET /profesor/<ficha>.zip?token=...   descarga todas las entregas en un .zip
- GET /                                 comprobación de que el servicio está vivo

El token del profesor se define en la variable de entorno TOKEN_PROFESOR.
Ojo: en el plan gratuito de Render el disco se borra al reiniciar o redesplegar.
"""
import datetime
import hmac
import io
import os
import re
import unicodedata
import zipfile

from flask import Flask, abort, jsonify, request, send_file

app = Flask(__name__)
app.config["MAX_CONTENT_LENGTH"] = 256 * 1024  # una entrega ocupa unos pocos KB

CARPETA = os.environ.get("CARPETA_ENTREGAS", os.path.join(os.path.dirname(__file__), "entregas"))
TOKEN = os.environ.get("TOKEN_PROFESOR", "")


def limpio(texto, maximo=40):
    """Quita tildes y símbolos para usarlo en un nombre de archivo."""
    t = unicodedata.normalize("NFKD", texto or "").encode("ascii", "ignore").decode()
    t = re.sub(r"[^A-Za-z0-9_-]+", "_", t).strip("_")
    return t[:maximo] or "sin_nombre"


def carpeta_ficha(ficha):
    return os.path.join(CARPETA, limpio(ficha, 30))


def es_profesor():
    dado = request.args.get("token") or request.headers.get("X-Token", "")
    return bool(TOKEN) and hmac.compare_digest(dado, TOKEN)


@app.get("/")
def salud():
    return "Buzón de entregas de SOR: funcionando\n", 200, {"Content-Type": "text/plain; charset=utf-8"}


@app.post("/entregas/<ficha>")
def recibir(ficha):
    datos = request.get_data()
    try:
        texto = datos.decode("ascii").strip()
    except UnicodeDecodeError:
        abort(400, "La entrega debe ser el archivo cifrado (.cms)")
    if not (texto.startswith("-----BEGIN CMS-----") and texto.endswith("-----END CMS-----")):
        abort(400, "La entrega debe ser el archivo cifrado (.cms)")

    alumno = limpio(request.args.get("alumno", ""))
    cliente = limpio(request.args.get("cliente", ""), 20)
    ahora = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d_%H-%M-%S")
    destino = carpeta_ficha(ficha)
    os.makedirs(destino, exist_ok=True)
    nombre = f"{ahora}_{cliente}_{alumno}.cms"
    with open(os.path.join(destino, nombre), "w", encoding="ascii") as f:
        f.write(texto + "\n")
    return jsonify(ok=True, archivo=nombre)


@app.get("/profesor/<ficha>.zip")
def descargar(ficha):
    if not es_profesor():
        abort(403)
    origen = carpeta_ficha(ficha)
    memoria = io.BytesIO()
    with zipfile.ZipFile(memoria, "w", zipfile.ZIP_DEFLATED) as z:
        if os.path.isdir(origen):
            for nombre in sorted(os.listdir(origen)):
                z.write(os.path.join(origen, nombre), nombre)
    memoria.seek(0)
    return send_file(memoria, mimetype="application/zip", as_attachment=True,
                     download_name=f"entregas_{limpio(ficha, 30)}.zip")


@app.get("/profesor/<ficha>")
def listar(ficha):
    if not es_profesor():
        abort(403)
    origen = carpeta_ficha(ficha)
    archivos = sorted(os.listdir(origen)) if os.path.isdir(origen) else []
    return jsonify(ficha=ficha, total=len(archivos), entregas=archivos)
