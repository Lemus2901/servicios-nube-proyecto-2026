"""Función de imágenes: lista el bucket privado y devuelve URLs firmadas V4.

GET /  ->  {"images": ["https://storage.googleapis.com/...?X-Goog-Signature=..."]}

El bucket no es público: cada URL se firma con la service account de la función
usando la API IAM signBlob (por eso la SA tiene
roles/iam.serviceAccountTokenCreator sobre sí misma).
"""

import json
import os
from datetime import timedelta

import google.auth
from google.auth.transport import requests as google_requests
from google.cloud import storage

BUCKET = os.environ.get("BUCKET_IMAGENES", "")
EXPIRA_MINUTOS = int(os.environ.get("URL_EXPIRA_MINUTOS", "30"))

CORS = {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET,OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, x-api-key",
}


def _json(payload, status):
    headers = dict(CORS)
    headers["Content-Type"] = "application/json"
    return json.dumps(payload), status, headers


def imagenes(request):
    if request.method == "OPTIONS":
        return "", 204, CORS

    if not BUCKET:
        return _json({"error": "BUCKET_IMAGENES no está configurado"}, 500)

    credentials, project = google.auth.default(
        scopes=["https://www.googleapis.com/auth/cloud-platform"]
    )
    credentials.refresh(google_requests.Request())

    client = storage.Client(credentials=credentials, project=project)
    urls = []
    for blob in client.list_blobs(BUCKET):
        if blob.name.endswith("/"):
            continue
        urls.append(
            blob.generate_signed_url(
                version="v4",
                expiration=timedelta(minutes=EXPIRA_MINUTOS),
                method="GET",
                service_account_email=credentials.service_account_email,
                access_token=credentials.token,
            )
        )

    urls.sort()
    return _json({"images": urls}, 200)
