#!/usr/bin/env bash
# Inicializa la VM web de NexaCloud: Node 20, stress, clona la intranet,
# escribe el .env (leyendo secretos de Secret Manager), compila y deja el
# servicio systemd habilitado al arranque. Idempotente: si ya compilo una vez
# (marca .build-ok) no vuelve a compilar.
set -euo pipefail
exec > >(tee -a /var/log/nexacloud-web.log) 2>&1

PROJECT_ID="$(curl -sf -H 'Metadata-Flavor: Google' \
  http://metadata.google.internal/computeMetadata/v1/project/project-id)"
APP_DIR=/opt/nexacloud/app
META=http://metadata.google.internal/computeMetadata/v1

echo "== Paquetes base =="
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y ca-certificates curl git zip unzip jq stress

if ! command -v node >/dev/null 2>&1 || [ "$(node -v | cut -c2- | cut -d. -f1)" -lt 20 ]; then
  echo "== Node.js 20 =="
  curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
  apt-get install -y nodejs
fi

echo "== Swap 2G (por si el build de Next.js se queda corto en e2-small) =="
if ! swapon --show | grep -q '/swapfile'; then
  fallocate -l 2G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

# Lee un secreto de Secret Manager con el token del servidor de metadatos.
get_secret() {
  local name="$1" token data intento
  token="$(curl -sf -H 'Metadata-Flavor: Google' \
    "$META/instance/service-accounts/default/token" | jq -r .access_token)"
  for intento in $(seq 1 24); do
    data="$(curl -sf -H "Authorization: Bearer $token" \
      "https://secretmanager.googleapis.com/v1/projects/$PROJECT_ID/secrets/$name/versions/latest:access" \
      | jq -r .payload.data | base64 -d)"
    if [ -n "$data" ] && [ "$data" != "null" ]; then
      printf '%s' "$data"
      return 0
    fi
    echo "  esperando secreto $name ($intento/24)"
    sleep 5
  done
  return 1
}

echo "== Secretos =="
DB_PASSWORD="$(get_secret nexacloud-db-password)"
API_KEY="$(get_secret nexacloud-api-key)"

echo "== Usuario y codigo =="
id -u nexacloud >/dev/null 2>&1 || \
  useradd --system --create-home --home-dir /opt/nexacloud --shell /bin/bash nexacloud
mkdir -p /opt/nexacloud
chown -R nexacloud:nexacloud /opt/nexacloud

if [ ! -d "$APP_DIR/.git" ]; then
  sudo -u nexacloud git clone "${app_repo_url}" "$APP_DIR"
fi
sudo -u nexacloud git -C "$APP_DIR" fetch --quiet origin
sudo -u nexacloud git -C "$APP_DIR" checkout --quiet "${app_commit}"

cat > "$APP_DIR/.env" <<ENV
COMPANY_NAME="${company_name}"
DB_USER=nexacloud
DB_PASSWORD=$DB_PASSWORD
DB_HOST=${db_host}
DB_DATABASE=nexacloud
AWS_S3_LAMBDA_URL=${api_imagenes_url}
AWS_S3_LAMBDA_APIKEY=$API_KEY
AWS_DB_LAMBDA_URL=${api_registro_url}
AWS_DB_LAMBDA_APIKEY=$API_KEY
STRESS_PATH="/usr/bin/stress"
LOAD_BALANCER_URL="${lb_url}"
PORT=3000
ENV
chown nexacloud:nexacloud "$APP_DIR/.env"
chmod 600 "$APP_DIR/.env"

if [ ! -f "$APP_DIR/.build-ok" ]; then
  echo "== npm ci =="
  sudo -u nexacloud bash -lc "cd $APP_DIR && npm ci --no-audit --no-fund"
  echo "== npm run build (LOAD_BALANCER_URL=${lb_url}) =="
  sudo -u nexacloud bash -lc "cd $APP_DIR && NODE_OPTIONS=--max-old-space-size=1536 npm run build"
  touch "$APP_DIR/.build-ok"
  chown nexacloud:nexacloud "$APP_DIR/.build-ok"
else
  echo "== Build ya existente: se omite (borra .build-ok para forzarlo) =="
fi

cat > /etc/systemd/system/nexacloud-web.service <<'UNIT'
[Unit]
Description=NexaCloud intranet (Next.js)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=nexacloud
WorkingDirectory=/opt/nexacloud/app
Environment=PORT=3000
Environment=NODE_ENV=production
ExecStart=/usr/bin/npm start
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable nexacloud-web.service
systemctl restart nexacloud-web.service
echo "== Listo: nexacloud-web.service $(systemctl is-active nexacloud-web.service) =="
