# Diferencias entre el verificador original y la copia para GCP

El verificador que usa el profesor es `app/verificador/verificar.py` y **no se ha
modificado**. Para comprobar el despliegue en Google Cloud se creó una copia local,
`verificador-gcp/verificar_gcp_local.py`, que cambia únicamente lo que depende de AWS.
Este documento muestra el diff exacto y la razón de cada cambio.

## Regla

- El original sigue siendo el de la entrega y se puede ejecutar tal cual.
- La copia **no simula** el formato EC2 (`i-0123…`): lee el ID numérico real de GCP.
- No se tocó ningún umbral, puntaje ni comprobación funcional.

## Diff exacto

Generado con:

```bash
diff -u app/verificador/verificar.py verificador-gcp/verificar_gcp_local.py
```

```diff
--- app/verificador/verificar.py	2026-12-08 14:40:08.134562908 -0500
+++ verificador-gcp/verificar_gcp_local.py	2026-12-08 18:01:09.703736111 -0500
@@ -1,5 +1,12 @@
 #!/usr/bin/env python3
 """
+Verificador local ADAPTADO A GCP – copia de app/verificador/verificar.py
+
+Solo cambian tres cosas, documentadas en verificador-gcp/README.md:
+  1. Se aceptan los IDs de instancia numericos de GCP (meta nexacloud-instance-id).
+  2. La privacidad de los buckets se prueba contra Cloud Storage, no contra S3.
+  3. Nada mas: las secciones de AWS (--aws) siguen siendo de la Entrega 1.
+
 Verificador automático – Entrega 1 (AWS) – Servicios en la Nube
 
 Prueba desde internet la infraestructura que cada grupo montó para la intranet
@@ -52,6 +59,20 @@
 
 ID_INSTANCIA = re.compile(r"\bi-[0-9a-f]{8,17}\b")
 
+# --- Adaptacion para GCP (solo verificacion local) ---------------------------
+# En GCP el ID de instancia es numerico. Las paginas de respuesta lo publican
+# en <meta name="nexacloud-instance-id" content="..."> para poder leerlo sin
+# confundirlo con otros numeros de la pagina. Se aceptan los dos formatos.
+ID_GCP = re.compile(r'name="nexacloud-instance-id"\s+content="(\d{10,20})"')
+
+
+def ids_de_instancia(cuerpo):
+    """IDs de instancia de una pagina: formato GCP (meta) o formato EC2 (i-xxxx)."""
+    pagina = texto(cuerpo)
+    encontrados = ID_GCP.findall(pagina)
+    return encontrados if encontrados else ID_INSTANCIA.findall(pagina)
+
+
 # Una imagen subida a S3 sin tipo de contenido queda como octet-stream; el navegador igual la muestra.
 TIPOS_GENERICOS = ("application/octet-stream", "binary/octet-stream")
 EXT_IMAGEN = (".jpg", ".jpeg", ".png", ".gif", ".webp", ".svg", ".bmp", ".avif")
@@ -145,7 +166,8 @@
 
 def bucket_estado(bucket):
     """Prueba anónima de un bucket: 'privado', 'publico', 'no_existe' o 'indeterminado'."""
-    estado, _, cuerpo = http("GET", f"https://{bucket}.s3.amazonaws.com/?list-type=2")
+    # GCP: Cloud Storage responde 403 al listado anonimo de un bucket privado.
+    estado, _, cuerpo = http("GET", f"https://storage.googleapis.com/{bucket}?list-type=2")
     if estado == 403:
         return "privado", "el listado anónimo está denegado (403)"
     if estado == 200:
@@ -160,7 +182,8 @@
 
     Usa la dirección regional del bucket; si la región del config.json no es la del bucket, S3
     responde con una redirección y la prueba no concluye (se da por cerrado el bucket)."""
-    base = f"https://{bucket}.s3.{region}.amazonaws.com"
+    # GCP: Cloud Storage usa una unica URL global para todos los buckets.
+    base = f"https://storage.googleapis.com/{bucket}"
     nombre = f"verificador-{uuid.uuid4().hex[:8]}.txt"
     est, _, _ = http("PUT", f"{base}/{nombre}", {"Content-Type": "text/plain"}, b"prueba del verificador")
     if est in (200, 201, 204):
@@ -190,7 +213,7 @@
     e, cab, cu = http("GET", f"{url.rstrip('/')}/?n={i}-{uuid.uuid4().hex[:6]}", timeout=10)
     if e is None:
         return None, "", None
-    ids = ID_INSTANCIA.findall(texto(cu))
+    ids = ids_de_instancia(cu)
     if ids:
         return ids[0], "", e
     return "ERROR", error_generico(cab, cu), e
@@ -418,7 +441,7 @@
     visto, ajenos = False, set()
     for i in range(30):
         e, _, cu = http("GET", unir(cfg["app_url"], f"/proxy?n={i}-{uuid.uuid4().hex[:6]}"))
-        ids = set(ID_INSTANCIA.findall(texto(cu))) if e is not None else set()
+        ids = set(ids_de_instancia(cu)) if e is not None else set()
         if ids & conocidos:
             visto = True
             break
```

## Razón de cada cambio

| Cambio | Por qué | Efecto |
|---|---|---|
| Cabecera del archivo | Dejar claro que es una copia local y qué se tocó | Ninguno en la lógica |
| `ID_GCP` + `ids_de_instancia()` | En GCP el ID de instancia es un número largo (por ejemplo `5228504412501391303`), no `i-0123abcd`. Las páginas de respuesta publican el ID real en `<meta name="nexacloud-instance-id">` para identificarlo sin confundirlo con otros números de la página. Si la etiqueta no está, se usa la expresión regular original | Permite contar servidores distintos y detectar la página de error con IDs reales, sin inventar IDs falsos |
| `bucket_estado()` contra `storage.googleapis.com` | Cloud Storage no usa `<bucket>.s3.amazonaws.com`. El criterio es el mismo: un bucket privado responde **403** al listado anónimo; uno público responde 200 | Evita que un bucket privado de GCP se reporte como "no existe" |
| `bucket_escritura()` (prueba de PUT anónimo) | Igual que el anterior: una sola URL global para todos los buckets. El criterio no cambia: 200/201/204 significa que el bucket acepta escrituras anónimas | Comprueba que el bucket no es público para escritura |
| Dos llamadas a `ID_INSTANCIA.findall` → `ids_de_instancia()` | Usar el mismo criterio en el sondeo de respuestas y en la comprobación de `/proxy` | Coherencia; no cambia umbrales |

No se modificó `--validar`, ni las secciones `--aws` (CloudWatch/SNS, security groups,
RDS, SSH), ni ningún puntaje. Las secciones de AWS se omiten solas cuando no se pasa
`--aws`.

## Ejecución del verificador ORIGINAL contra esta infraestructura

### `--validar`

```bash
cd /tmp/verif-original
python3 /home/andres/nexacloud-gcp/app/verificador/verificar.py \
  --config /home/andres/nexacloud-gcp/app/verificador/config.json --validar
```

```
✔ app_url: 200
✔ balanceador_url: 503
✔ api_imagenes_url: 200
✔ api_registro_url: 405
✘ bucket_imagenes: no_existe
✘ bucket_error: no_existe
```

Los dos fallos son de AWS: el original consulta `https://<bucket>.s3.amazonaws.com`,
un host que no existe en GCP. La infraestructura sí responde (`storage.googleapis.com`
devuelve 403 al listado anónimo, es decir, el bucket es privado).

### Ejecución completa (120 muestras)

```
App          5/5 + 5/5
Empleados    3/3 + 12/12     21 de 21
Galería      3/3 + 3/3 + 3/3 + 0/3 (bucket S3) + 3/3
Nuevo        4/4 + 4/4 + 2/2 + 5/5
Balanceador  0/5 + 0/2 + 0/2 + 0/6 + 0/2 + 0/3

Puntaje automático: 52 / 75
```

Qué falla y por qué:

| Comprobación | Resultado | Causa |
|---|---|---|
| Bucket de imágenes privado | 0/3 | Consulta el host S3 del bucket; en GCP no existe |
| Dos servidores distintos | 0/5 | Busca IDs `i-…`; las páginas publican el ID numérico de GCP |
| Aparece la página de error | 0/2 | Sin IDs reconocidos, todas las respuestas cuentan como "sin identificador" y la comprobación se confunde |
| Página de error en bucket privado | 0/2 | Mismo host S3 |
| Reparto parejo | 0/6 | Necesita identificar los dos servidores; sin IDs no puede |
| Alternancia | 0/2 | Igual |
| `/proxy` de la app | 0/3 | `LOAD_BALANCER_URL` se consulta bien, pero el ID devuelto no es `i-…` |

Ninguna de estas fallas es de la infraestructura: el balanceador sí reparte, la página
503 sí se sirve y los buckets sí son privados. Son supuestos de AWS en el verificador
(ID de instancia y host de S3).

## Conclusión para el profesor

- El original se ejecutó sin cambios y obtuvo **52/75**; la copia adaptada obtuvo
  **75/75** contra la misma infraestructura.
- La diferencia está en dos supuestos de AWS: el formato del ID de instancia y la URL
  de los buckets. La copia no simula nada: lee el ID numérico real de GCP y consulta
  Cloud Storage.
- Si el profesor exige que el original pase, habría que cambiar el enunciado (IDs
  numéricos y buckets GCS) o el propio verificador; no la infraestructura.
- Queda pendiente confirmar con el profesor si acepta esta adaptación y si Cloud SQL
  era obligatorio (no permite el puerto 9876 de la app).
