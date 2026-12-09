"""Función de registro: inserta un empleado en public.empleado.

POST /  con JSON:
  {"nombre","apellido","fecha_nacimiento","direccion","correo_electronico","cargo"}
  -> 201 {"id": N}     si todo fue bien
  -> 400 {"campos": [...]} si falta algún campo obligatorio

La consulta es parametrizada (pg8000 usa %s) para evitar inyección SQL.
La conexión va por la red privada de la VPC (Direct VPC egress) al puerto 9876.
"""

import json
import os

import pg8000.dbapi

CAMPOS = [
    "nombre",
    "apellido",
    "fecha_nacimiento",
    "direccion",
    "correo_electronico",
    "cargo",
]

SQL = """
INSERT INTO public.empleado
    (nombre, apellido, fecha_nacimiento, direccion, correo_electronico, cargo)
VALUES (%s, %s, %s, %s, %s, %s)
RETURNING id
"""

CORS = {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "POST,OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, x-api-key",
}


def _json(payload, status):
    headers = dict(CORS)
    headers["Content-Type"] = "application/json"
    return json.dumps(payload, ensure_ascii=False), status, headers


def _conectar():
    return pg8000.dbapi.connect(
        host=os.environ["DB_HOST"],
        port=int(os.environ.get("DB_PORT", "9876")),
        user=os.environ["DB_USER"],
        password=os.environ["DB_PASSWORD"],
        database=os.environ["DB_DATABASE"],
        timeout=8,
    )


def registro(request):
    if request.method == "OPTIONS":
        return "", 204, CORS

    if request.method != "POST":
        return _json({"error": "método no permitido"}, 405)

    datos = request.get_json(silent=True)
    if not isinstance(datos, dict):
        return _json({"error": "cuerpo JSON inválido"}, 400)

    faltantes = [c for c in CAMPOS if not str(datos.get(c) or "").strip()]
    if faltantes:
        return _json(
            {"error": "faltan campos obligatorios", "campos": faltantes}, 400
        )

    valores = tuple(str(datos[c]).strip() for c in CAMPOS)

    try:
        conexion = _conectar()
        try:
            cursor = conexion.cursor()
            cursor.execute(SQL, valores)
            nuevo_id = cursor.fetchone()[0]
            conexion.commit()
            cursor.close()
        finally:
            conexion.close()
    except Exception as exc:  # noqa: BLE001 - se reporta sin exponer detalles
        print(f"Error insertando empleado: {exc}")
        return _json({"error": "no fue posible registrar el empleado"}, 500)

    return _json({"id": nuevo_id, "mensaje": "Empleado registrado"}, 201)
