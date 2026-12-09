#!/usr/bin/env bash
# Arma la carpeta entrega/ con lo que se entrega al profesor:
#   config.json  (contiene la API key, permisos 600)
#   docs/informe-gcp.md y docs/img/*.svg
#   docs/costos.md
#   docs/diferencias-verificador.md
#
# Excluye a proposito: tfstate, tfvars, .env, llaves y la carpeta imagenes/.
# Al final lista el contenido y comprueba que no haya secretos fuera de
# config.json. Nunca imprime la API key ni la contrasena.
#
# Uso: scripts/empaquetar-entrega.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/entrega"
GENERADOR="$ROOT/infra/scripts/generar-config-verificador.sh"

if [[ ! -x "$GENERADOR" ]]; then
    echo "ERROR: no existe $GENERADOR" >&2
    exit 1
fi

for archivo in docs/informe-gcp.md docs/costos.md docs/diferencias-verificador.md; do
    if [[ ! -f "$ROOT/$archivo" ]]; then
        echo "ERROR: falta $archivo" >&2
        exit 1
    fi
done

echo "== Limpiando $OUT =="
rm -rf "$OUT"
mkdir -p "$OUT/docs/img"

echo "== Generando config.json desde los outputs de Terraform =="
"$GENERADOR" "$OUT/config.json"
chmod 600 "$OUT/config.json"

echo "== Copiando documentación =="
cp "$ROOT/docs/informe-gcp.md" "$ROOT/docs/costos.md" \
    "$ROOT/docs/diferencias-verificador.md" "$OUT/docs/"
shopt -s nullglob
diagramas=("$ROOT"/docs/img/*.svg "$ROOT"/docs/img/*.png)
if (( ${#diagramas[@]} > 0 )); then
    cp "${diagramas[@]}" "$OUT/docs/img/"
else
    echo "AVISO: no hay diagramas en docs/img/ (se enlazan igual desde el informe)."
fi
shopt -u nullglob

cat > "$OUT/LEEME.txt" <<'TXT'
NexaCloud – Entrega 2 (Google Cloud)
====================================

Contenido:
  config.json                      Configuración del verificador, incluida la API key.
                                   Es el ÚNICO archivo con un secreto. No lo publiques.
  docs/informe-gcp.md              Informe técnico (decisiones, red, verificaciones).
  docs/costos.md                   Estimación de costos con precios unitarios y supuestos.
  docs/diferencias-verificador.md  Diff y razones de la copia del verificador para GCP.
  docs/img/                        Diagramas Mermaid exportados a SVG.

El state de Terraform, los .tfvars, los .env y las llaves NO se incluyen: contienen
secretos en claro y no forman parte de la entrega.
TXT

echo "== Comprobando archivos prohibidos =="
prohibidos="$(find "$OUT" -type f \
    \( -name '*.tfstate*' -o -name '*.tfvars' -o -name '.env' -o -name '*.pem' \
       -o -name '*.key' -o -name '*.p12' -o -name 'id_rsa*' \) -print)"
configs="$(find "$OUT" -type f -name 'config.json' ! -path "$OUT/config.json" -print)"
carpetas="$(find "$OUT" -type d -name 'imagenes' -print)"
if [[ -n "$prohibidos$configs$carpetas" ]]; then
    echo "ERROR: el paquete contiene archivos prohibidos:" >&2
    printf '%s\n' "$prohibidos" "$configs" "$carpetas" >&2
    exit 1
fi
echo "OK: sin tfstate, tfvars, .env, llaves ni carpeta imagenes/."

echo "== Comprobando que no haya secretos fuera de config.json =="
API_KEY="$(cd "$ROOT/infra" && terraform output -raw api_key)"
DB_PASS="$(gcloud secrets versions access latest --secret=nexacloud-db-password 2>/dev/null || true)"
API_KEY="$API_KEY" DB_PASS="$DB_PASS" OUT="$OUT" python3 - <<'PY'
import os
import re
from pathlib import Path

out = Path(os.environ["OUT"])
secretos = {
    "API key": os.environ.get("API_KEY", ""),
    "contraseña de la BD": os.environ.get("DB_PASS", ""),
}
genericos = {
    "API key de Google": re.compile(r"AIza[0-9A-Za-z_-]{35}"),
    "llave privada": re.compile(r"BEGIN (RSA |OPENSSH |EC )?PRIVATE KEY"),
    "tfstate": re.compile(r'"terraform_version"\s*:'),
}
problemas = []
for ruta in sorted(out.rglob("*")):
    if not ruta.is_file() or ruta == out / "config.json":
        continue
    texto = ruta.read_text(errors="ignore")
    for nombre, valor in secretos.items():
        if valor and valor in texto:
            problemas.append(f"{ruta.relative_to(out)}: contiene la {nombre}")
    for nombre, patron in genericos.items():
        if patron.search(texto):
            problemas.append(f"{ruta.relative_to(out)}: parece contener {nombre}")
if problemas:
    print("ERROR: secretos fuera de config.json:")
    for p in problemas:
        print("  -", p)
    raise SystemExit(1)
print("OK: ningún secreto fuera de config.json.")
PY

echo
echo "== Contenido de entrega/ =="
( cd "$OUT" && find . -type f -printf '%M %8s  %p\n' | sort -k3 )
echo
echo "Total: $(du -sh "$OUT" | cut -f1)"
echo "Listo: $OUT (config.json con permisos 600; no lo subas a git)."
