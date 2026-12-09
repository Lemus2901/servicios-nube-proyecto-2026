#!/usr/bin/env bash
# Genera app/verificador/config.json a partir de los outputs de Terraform.
#
# El archivo contiene la API key, asi que se crea con permisos 600 y no debe
# subirse a git. Uso:
#   infra/scripts/generar-config-verificador.sh [ruta-de-salida]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DESTINO="${1:-$ROOT/app/verificador/config.json}"
EMPRESA="${COMPANY_NAME:-NexaCloud}"

cd "$ROOT/infra"

terraform output -json | EMPRESA="$EMPRESA" DESTINO="$DESTINO" python3 -c '
import json
import os
import sys

datos = json.load(sys.stdin)


def valor(clave):
    return datos[clave]["value"]


config = {
    "nombre_empresa": os.environ["EMPRESA"],
    "app_url": valor("app_url"),
    "balanceador_url": valor("balanceador_url"),
    "api_imagenes_url": valor("api_imagenes_url"),
    "api_registro_url": valor("api_registro_url"),
    "api_key": valor("api_key"),
    "bucket_imagenes": valor("bucket_imagenes"),
    "bucket_error": valor("bucket_error"),
    "region": valor("region"),
}

destino = os.environ["DESTINO"]
with open(destino, "w", encoding="utf-8") as archivo:
    json.dump(config, archivo, indent=2, ensure_ascii=False)
    archivo.write("\n")
os.chmod(destino, 0o600)
print(f"Escrito {destino} (permisos 600). Contiene la API key: no lo subas a git.")
'
