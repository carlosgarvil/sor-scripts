#!/usr/bin/env bash
# ============================================================
#  instalar.sh · Buzón de entregas de SOR en un contenedor LXC
#  (Proxmox, Debian 12 o Ubuntu 24.04). Ejecútalo como root DENTRO
#  del contenedor, desde la carpeta servidor-entregas del repositorio:
#
#     apt update && apt install -y git
#     git clone https://github.com/carlosgarvil/sor-scripts
#     cd sor-scripts/servidor-entregas && bash instalar.sh
#
#  Deja el servicio escuchando en el puerto 8080, arrancando solo con
#  el contenedor y guardando las entregas en /srv/entregas.
# ============================================================
set -euo pipefail

PUERTO="${PUERTO:-8080}"
APP_DIR=/opt/sor-entregas
DATOS=/srv/entregas
ENV_FILE=/etc/sor-entregas.env

[[ $EUID -eq 0 ]] || { echo "Ejecútalo como root." >&2; exit 1; }
cd "$(dirname "$0")"

echo "== Paquetes =="
apt-get update -qq
apt-get install -y -qq python3 python3-venv openssl >/dev/null

echo "== Usuario y carpetas =="
id entregas &>/dev/null || useradd --system --home "$APP_DIR" --shell /usr/sbin/nologin entregas
install -d -o entregas -g entregas "$APP_DIR" "$DATOS"
install -m 644 app.py requirements.txt "$APP_DIR/"

echo "== Entorno de Python =="
python3 -m venv "$APP_DIR/venv"
"$APP_DIR/venv/bin/pip" install -q -r "$APP_DIR/requirements.txt"

echo "== Token del profesor =="
if [[ ! -f "$ENV_FILE" ]]; then
    echo "TOKEN_PROFESOR=$(openssl rand -hex 16)" > "$ENV_FILE"
    echo "CARPETA_ENTREGAS=$DATOS" >> "$ENV_FILE"
    chmod 600 "$ENV_FILE"
fi

echo "== Servicio systemd =="
cat > /etc/systemd/system/sor-entregas.service <<UNIT
[Unit]
Description=Buzón de entregas de SOR
After=network-online.target
Wants=network-online.target

[Service]
User=entregas
Group=entregas
EnvironmentFile=$ENV_FILE
WorkingDirectory=$APP_DIR
ExecStart=$APP_DIR/venv/bin/gunicorn --workers 2 --bind 0.0.0.0:$PUERTO app:app
Restart=on-failure

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now sor-entregas
sleep 2

IP=$(hostname -I | awk '{print $1}')
echo
systemctl --no-pager --lines=0 status sor-entregas || true
echo
echo "Buzón funcionando en: http://$IP:$PUERTO/"
echo "Token del profesor   : $(grep TOKEN_PROFESOR "$ENV_FILE" | cut -d= -f2)"
echo "Entregas en          : $DATOS/<ficha>/"
echo
echo "En el script cifrado pon:  \$urlBuzon = 'http://$IP:$PUERTO'"
