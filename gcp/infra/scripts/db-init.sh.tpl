#!/bin/bash
# Startup idempotente de la VM nexacloud-db.
# La contraseña NO se escribe aqui: se obtiene en tiempo de arranque desde
# Secret Manager con el token de la service account de la instancia.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
umask 077

META="http://metadata.google.internal/computeMetadata/v1"
HDR="Metadata-Flavor: Google"
SECRET_NAME="nexacloud-db-password"
PG_PORT="9876"
DB_NAME="nexacloud"
DB_USER="nexacloud"

log() { echo "[db-init] $*"; }

# ---------------------------------------------------------------- 1. Paquetes
log "Instalando PostgreSQL"
apt-get update -y
apt-get install -y postgresql postgresql-contrib curl python3

# ------------------------------------------------------- 2. Datos de la VM
PROJECT_ID=$(curl -sf -H "$HDR" "$META/project/project-id")
PRIVATE_IP=$(curl -sf -H "$HDR" "$META/instance/network-interfaces/0/ip")
SECRET_URL="https://secretmanager.googleapis.com/v1/projects/$PROJECT_ID/secrets/$SECRET_NAME/versions/latest:access"
log "Proyecto=$PROJECT_ID IP_privada=$PRIVATE_IP"

# ----------------------------------------- 3. Contraseña desde Secret Manager
log "Leyendo la contrasena desde Secret Manager"
DB_PASSWORD=""
for attempt in $(seq 1 12); do
    ACCESS_TOKEN=$(curl -sf -H "$HDR" "$META/instance/service-accounts/default/token" \
        | python3 -c 'import json,sys; print(json.load(sys.stdin)["access_token"])' || true)
    if [ -n "$ACCESS_TOKEN" ]; then
        DB_PASSWORD=$(curl -sf -H "Authorization: Bearer $ACCESS_TOKEN" "$SECRET_URL" \
            | python3 -c 'import base64,json,sys; print(base64.b64decode(json.load(sys.stdin)["payload"]["data"]).decode())' || true)
        if [ -n "$DB_PASSWORD" ]; then
            break
        fi
    fi
    log "Secreto aun no disponible (intento $attempt), reintentando"
    sleep 10
done

if [ -z "$DB_PASSWORD" ]; then
    log "ERROR: no fue posible leer el secreto $SECRET_NAME"
    exit 1
fi
log "Contrasena obtenida correctamente"

# --------------------------------------------------- 4. Configurar PostgreSQL
PG_MAJOR=$(ls /etc/postgresql | sort -V | tail -n1)
PG_CONF="/etc/postgresql/$PG_MAJOR/main/postgresql.conf"
PG_HBA="/etc/postgresql/$PG_MAJOR/main/pg_hba.conf"
log "Configurando PostgreSQL $PG_MAJOR"

# Escucha solo en la IP privada de esta VM y en el puerto de la empresa
sed -i -E "s|^[#[:space:]]*port[[:space:]]*=.*|port = $PG_PORT|" "$PG_CONF"
sed -i -E "s|^[#[:space:]]*listen_addresses[[:space:]]*=.*|listen_addresses = '$PRIVATE_IP'|" "$PG_CONF"
sed -i -E "s|^[#[:space:]]*password_encryption[[:space:]]*=.*|password_encryption = 'scram-sha-256'|" "$PG_CONF"

# Solo la base nexacloud y su usuario, y solo desde las subredes autorizadas
# (variable db_allowed_subnets de Terraform). El bloque se reescribe en cada
# arranque: primero se quitan las reglas generadas por versiones anteriores y
# luego se agrega el bloque marcado, para que un cambio de subredes no deje
# reglas viejas abiertas.
add_hba() {
    grep -qF "$1" "$PG_HBA" || echo "$1" >> "$PG_HBA"
}
HBA_BEGIN="# BEGIN nexacloud hba"
HBA_END="# END nexacloud hba"
sed -i -E '/^host[[:space:]]+nexacloud[[:space:]]+nexacloud[[:space:]]+[0-9a-fA-F.:]+(\/[0-9]+)?[[:space:]]+scram-sha-256$/d' "$PG_HBA"
sed -i "/^$HBA_BEGIN$/,/^$HBA_END$/d" "$PG_HBA"
echo "$HBA_BEGIN" >> "$PG_HBA"
${hba_rules}
echo "$HBA_END" >> "$PG_HBA"

systemctl enable postgresql
systemctl restart postgresql

# Esperar a que acepte conexiones
for attempt in $(seq 1 30); do
    if sudo -u postgres psql -p "$PG_PORT" -tAc "SELECT 1" >/dev/null 2>&1; then
        break
    fi
    sleep 2
done

# ------------------------------------------ 5. Usuario y base (idempotente)
if ! sudo -u postgres psql -p "$PG_PORT" -tAc "SELECT 1 FROM pg_roles WHERE rolname='$DB_USER'" | grep -q 1; then
    log "Creando rol $DB_USER"
    sudo -u postgres psql -p "$PG_PORT" -c "CREATE ROLE $DB_USER LOGIN" >/dev/null
fi

PW_FILE=$(mktemp)
cat > "$PW_FILE" <<SQLPW
ALTER ROLE $DB_USER WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE PASSWORD '$DB_PASSWORD';
SQLPW
# Se pasa por stdin: el descriptor lo abre root y psql (usuario postgres) lo
# hereda, sin necesidad de darle permiso de lectura sobre el archivo temporal.
sudo -u postgres psql -p "$PG_PORT" -v ON_ERROR_STOP=1 -q < "$PW_FILE"
rm -f "$PW_FILE"

if ! sudo -u postgres psql -p "$PG_PORT" -tAc "SELECT 1 FROM pg_database WHERE datname='$DB_NAME'" | grep -q 1; then
    log "Creando base $DB_NAME"
    sudo -u postgres psql -p "$PG_PORT" -c "CREATE DATABASE $DB_NAME OWNER $DB_USER" >/dev/null
fi

# ------------------------------------ 6. Esquema inicial (idempotente)
HAS_TABLE=$(sudo -u postgres psql -p "$PG_PORT" -d "$DB_NAME" -tAc "SELECT to_regclass('public.empleado') IS NOT NULL")
if [ "$HAS_TABLE" != "t" ]; then
    log "Cargando DDL inicial"
    DDL_FILE=$(mktemp)
    cat > "$DDL_FILE" <<'DDL_EOF'
${ddl_sql}
DDL_EOF
    sudo -u postgres psql -p "$PG_PORT" -d "$DB_NAME" -v ON_ERROR_STOP=1 -q < "$DDL_FILE"
    rm -f "$DDL_FILE"
else
    log "La tabla public.empleado ya existe, no se recarga el DDL"
fi

# El usuario de aplicacion queda como dueno de los objetos del esquema public
sudo -u postgres psql -p "$PG_PORT" -d "$DB_NAME" -v ON_ERROR_STOP=1 -q <<SQLOWN
DO \$\$
DECLARE r record;
BEGIN
    FOR r IN SELECT tablename FROM pg_tables WHERE schemaname='public' LOOP
        EXECUTE format('ALTER TABLE public.%I OWNER TO $DB_USER', r.tablename);
    END LOOP;
    FOR r IN SELECT sequencename FROM pg_sequences WHERE schemaname='public' LOOP
        EXECUTE format('ALTER SEQUENCE public.%I OWNER TO $DB_USER', r.sequencename);
    END LOOP;
END
\$\$;
SQLOWN

log "Configuracion de la base de datos completada"
