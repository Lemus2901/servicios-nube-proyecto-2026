#!/usr/bin/env bash
# Inicializa una VM de respuesta del balanceador: pagina HTML propia servida
# por un servidor HTTP de Python en el puerto 3000, como servicio systemd.
# La pagina muestra el ID real de la instancia, su nombre y su zona, leidos del
# servidor de metadatos de GCP.
set -euo pipefail
exec > >(tee -a /var/log/nexacloud-respuesta.log) 2>&1

mkdir -p /opt/respuesta

cat > /opt/respuesta/servidor.py <<'PY'
#!/usr/bin/env python3
"""Servidor de la pagina de respuesta del balanceador de NexaCloud."""
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

META = "http://metadata.google.internal/computeMetadata/v1"
PUERTO = 3000


def metadato(ruta):
    peticion = urllib.request.Request(META + ruta, headers={"Metadata-Flavor": "Google"})
    with urllib.request.urlopen(peticion, timeout=3) as respuesta:
        return respuesta.read().decode("utf-8").strip()


INSTANCIA_ID = metadato("/instance/id")
INSTANCIA_NOMBRE = metadato("/instance/name")
ZONA = metadato("/instance/zone").rsplit("/", 1)[-1]
NODO = "A" if ZONA.endswith("-a") else "B"
COLOR = "#38bdf8" if NODO == "A" else "#a78bfa"

PLANTILLA = """<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>NexaCloud · Servidor __NODO__</title>
<meta name="nexacloud-instance-id" content="__ID__">
<meta name="nexacloud-instance-name" content="__NAME__">
<meta name="nexacloud-zone" content="__ZONE__">
<style>
  :root { --accent: __COLOR__; }
  * { box-sizing: border-box; }
  body {
    margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
    background: radial-gradient(1200px 600px at 20% 0%, #1e293b 0%, #0b1120 55%, #070b14 100%);
    color: #e2e8f0; padding: 24px;
  }
  .card {
    width: 100%; max-width: 720px; background: rgba(15, 23, 42, .72);
    border: 1px solid rgba(148, 163, 184, .18); border-top: 4px solid var(--accent);
    border-radius: 22px; padding: 40px 36px; box-shadow: 0 30px 80px rgba(0, 0, 0, .45);
  }
  .brand {
    display: flex; align-items: center; gap: 10px; font-weight: 700; letter-spacing: .14em;
    text-transform: uppercase; font-size: .78rem; color: #94a3b8;
  }
  .dot { width: 10px; height: 10px; border-radius: 50%; background: var(--accent); box-shadow: 0 0 18px var(--accent); }
  .nodo { font-size: 3.2rem; font-weight: 800; line-height: 1; color: var(--accent); opacity: .92; margin-top: 22px; }
  h1 { font-size: 2rem; margin: 8px 0 10px; }
  p.lead { margin: 0 0 26px; color: #94a3b8; line-height: 1.55; }
  .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: 14px; }
  .item { background: rgba(2, 6, 23, .6); border: 1px solid rgba(148, 163, 184, .14); border-radius: 14px; padding: 16px 18px; }
  .item .k { font-size: .68rem; text-transform: uppercase; letter-spacing: .12em; color: #64748b; margin-bottom: 6px; }
  .item .v { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 1rem; word-break: break-all; }
  .item .v.big { font-size: 1.3rem; font-weight: 700; color: #f8fafc; }
  .foot {
    margin-top: 26px; display: flex; justify-content: space-between; gap: 12px; flex-wrap: wrap;
    font-size: .78rem; color: #64748b; border-top: 1px solid rgba(148, 163, 184, .12); padding-top: 18px;
  }
  .pill {
    display: inline-block; margin-top: 6px; font-size: .74rem; font-weight: 600; color: var(--accent);
    border: 1px solid rgba(148, 163, 184, .28); border-radius: 999px; padding: 5px 12px;
  }
  @media (max-width: 520px) { h1 { font-size: 1.5rem; } .card { padding: 28px 22px; } .nodo { font-size: 2.4rem; } }
</style>
</head>
<body>
<main class="card">
  <div class="brand"><span class="dot"></span> NexaCloud · Infraestructura</div>
  <div class="nodo">Servidor __NODO__</div>
  <h1>Respuesta del balanceador</h1>
  <p class="lead">
    Esta pagina la genera un servidor de respuesta independiente de la intranet.
    El balanceador de carga reparte las solicitudes entre dos servidores y la
    pagina de error para demostrar el enrutamiento ponderado.
  </p>
  <span class="pill">Activo · HTTP 3000 · Google Cloud</span>
  <div class="grid">
    <div class="item"><div class="k">ID de instancia</div><div class="v big">__ID__</div></div>
    <div class="item"><div class="k">Nombre de la instancia</div><div class="v">__NAME__</div></div>
    <div class="item"><div class="k">Zona</div><div class="v">__ZONE__</div></div>
    <div class="item"><div class="k">Servidor</div><div class="v">Nodo __NODO__</div></div>
  </div>
  <div class="foot">
    <span>NexaCloud · intranet corporativa</span>
    <span>us-central1 · proyecto nexacloud-pxzu-2026</span>
  </div>
</main>
</body>
</html>
"""

PAGINA = (PLANTILLA
          .replace("__ID__", INSTANCIA_ID)
          .replace("__NAME__", INSTANCIA_NOMBRE)
          .replace("__ZONE__", ZONA)
          .replace("__NODO__", NODO)
          .replace("__COLOR__", COLOR))


class Manejador(BaseHTTPRequestHandler):
    def do_GET(self):
        cuerpo = PAGINA.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(cuerpo)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(cuerpo)

    def do_HEAD(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()

    def log_message(self, formato, *args):
        pass


if __name__ == "__main__":
    print(f"NexaCloud respuesta: id={INSTANCIA_ID} nombre={INSTANCIA_NOMBRE} zona={ZONA}", flush=True)
    ThreadingHTTPServer(("0.0.0.0", PUERTO), Manejador).serve_forever()
PY

chmod 755 /opt/respuesta/servidor.py

cat > /etc/systemd/system/nexacloud-respuesta.service <<'UNIT'
[Unit]
Description=NexaCloud respuesta (pagina HTML del balanceador)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/bin/python3 /opt/respuesta/servidor.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable nexacloud-respuesta.service
systemctl restart nexacloud-respuesta.service
echo "== Listo: nexacloud-respuesta.service $(systemctl is-active nexacloud-respuesta.service) =="
