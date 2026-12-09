"""Función de error del balanceador: sirve error.html del bucket privado.

Responde siempre con HTTP 503 real (no 200): es la tercera respuesta del
balanceador de carga, y el verificador exige un código de error.
"""

import os

from google.cloud import storage

BUCKET = os.environ.get("BUCKET_ERROR", "")
OBJETO = os.environ.get("OBJETO_ERROR", "error.html")

CORS = {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET,OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, x-api-key",
}

HTML_RESPALDO = """<!DOCTYPE html>
<html lang="es"><head><meta charset="utf-8">
<title>503 · Servicio no disponible</title></head>
<body><h1>503</h1><p>Servicio no disponible. Inténtalo de nuevo en unos segundos.</p>
</body></html>"""


def _responder(html):
    headers = dict(CORS)
    headers["Content-Type"] = "text/html; charset=utf-8"
    headers["Cache-Control"] = "no-store"
    return html, 503, headers


def error(request):
    if request.method == "OPTIONS":
        return "", 204, CORS

    if not BUCKET:
        return _responder(HTML_RESPALDO)

    try:
        html = (
            storage.Client()
            .bucket(BUCKET)
            .blob(OBJETO)
            .download_as_bytes()
            .decode("utf-8")
        )
    except Exception as exc:  # noqa: BLE001
        print(f"No se pudo leer {OBJETO} de {BUCKET}: {exc}")
        html = HTML_RESPALDO

    return _responder(html)
