# Decisiones de Diseño - NexaCloud GCP

## Fase 2: Balanceador de Carga e IP Estática
- Se ha reservado una dirección IP estática global externa llamada `nexacloud-lb-ip`.
- **LOAD_BALANCER_URL**: Será `http://<load_balancer_ip>` (puerto 80).
- **Compilación de la App**: Dado que `LOAD_BALANCER_URL` se lee en tiempo de compilación (`npm run build`), esta IP debe estar disponible y configurada en las variables de entorno de la VM "web" antes de ejecutar la construcción de la aplicación Next.js.

## Fase 3: Base de Datos PostgreSQL
- **Justificación de VM Privada vs Cloud SQL**: La aplicación exige conectarse a PostgreSQL mediante el puerto `9876`. Dado que Cloud SQL impone el uso del puerto estándar `5432` de manera no modificable, se opta por desplegar una VM privada con PostgreSQL escuchando en el puerto `9876` para cumplir con las políticas de la aplicación sin alterar su código.
- **Optimizaciones de Costo**: Se despliega una instancia `e2-micro` de 10GB sin Alta Disponibilidad (Multi-AZ) ni Backups Automáticos para minimizar los costos del proyecto.
- **Seguridad**:
  - Se genera una contraseña usando `random_password` y se almacena en **Secret Manager**.
  - La Service Account de la VM tiene únicamente el rol `secretAccessor` sobre ese secreto específico.
  - No tiene IP pública (solo IP privada en `private-a`).
  - Salida a internet provista únicamente mediante Cloud NAT para la instalación inicial de paquetes.
  - Reglas de Firewall estrictas: Acceso a DB (puerto `9876`) restringido a las subredes de la app (`public-a`, `public-b`); SSH permitido únicamente mediante **IAP (Identity-Aware Proxy)**.
- **Manejo de la Contraseña**:
  - `random_password` con `length = 24` y `special = false`: la contraseña es solo alfanumérica para que no rompa scripts de shell, consultas SQL ni archivos `.env`.
  - El startup script **no contiene la contraseña**: la obtiene en tiempo de arranque desde Secret Manager usando el token de metadatos de la instancia y `secretmanager.googleapis.com`.
  - El startup script es idempotente: si la tabla `public.empleado` ya existe no vuelve a cargar el DDL, y la creación de rol/base se controla con `SELECT` previos.
  - `candidate: la subred donde se desplegará la función de registro (fase 5) se añadirá tanto a `pg_hba.conf` como a la regla de firewall `allow-db` en esa fase.`
- **Metadata del startup script**: el script se declara en `metadata = { startup-script = ... }` y **no** en `metadata_startup_script`. Ese último atributo es *ForceNew* en el provider de Google y recreaba la VM (perdiendo la base) en cada edición del script.
- **Subredes autorizadas como variable**: `var.db_allowed_subnets` alimenta a la vez la regla de firewall `allow-db` y las líneas `host` de `pg_hba.conf` (vía `templatefile`). Añadir una subred nueva (p. ej. la de la función de registro en la fase 5) es cambiar un valor, no reescribir el script ni la regla.
  - Al cambiar la variable, el script se actualiza en los metadatos de la VM, pero **no se re-ejecuta solo**: hay que reiniciar la VM o correr `sudo google_metadata_script_runner startup`.




## Fase 4: Cloud Storage
- Dos buckets privados: `nexacloud-pxzu-2026-images` (galería) y `nexacloud-pxzu-2026-error` (`error.html`).
- `public_access_prevention = "enforced"` + `uniform_bucket_level_access = true`: sin ACLs ni objetos públicos. Verificado: acceso anónimo devuelve 403.
- `force_destroy = true` y `soft_delete_policy = 0`: teardown limpio y sin retención facturable.
- Sin versionado (costos mínimos).
- Las imágenes corporativas se suben con `for_each` sobre `var.imagenes_dir` (por defecto `../imagenes`). El directorio está en `.gitignore`: son datos, no código.
- `content_type` se fija por extensión para que las URLs firmadas se rendericen como imagen en el navegador.
- La galería no publica URLs de GCS: la función de la fase 5 generará **URLs firmadas V4** (bucket privado).

## Fase 5: Cloud Run functions (Python 3.12)
- Tres funciones gen2 creadas con `google_cloudfunctions2_function` del provider **google-beta 7.x** y no del `google` 6.50. `direct_vpc_network_interface` (Direct VPC egress) no existe en 6.x, y subir `google` a 7.x habría puesto en riesgo los recursos ya desplegados. `google` se queda en 6.50 y solo las funciones usan `google-beta`.
- **imágenes**: `objectViewer` sobre el bucket de imágenes + `iam.serviceAccountTokenCreator` **sobre sí misma** para firmar URLs V4 con la API `iamcredentials` (signBlob). Sin claves JSON.
- **registro**: `secretAccessor` únicamente del secreto `nexacloud-db-password`; la contraseña llega como variable de entorno de secreto (no en el código). `INSERT` parametrizado con pg8000. Egress privado por `private-a` (`VPC_EGRESS_PRIVATE_RANGES_ONLY`).
- **error**: `objectViewer` sobre el bucket de error; responde **HTTP 503** real (y 503 también con HTML de respaldo si falla la lectura).
- Costos: 256 MB, `max_instance_count = 3`, sin instancias mínimas.
- Origen del código empaquetado: bucket privado `nexacloud-pxzu-2026-sources`; los zips llevan el hash del código en el nombre para forzar redespliegue.
- Incidencias resueltas: (1) carrera al crear el repositorio `gcf-artifacts` con tres builds simultáneos → segundo `apply`; (2) `pg8000==1.31.2` + `scramp==1.5.0` falla con `make_channel_binding` → fijado `pg8000==1.31.8`.

## Fase 6: API Gateway + API key
- `openapi.yaml.tpl` genera el spec con las URLs reales de las funciones. `securityDefinitions.api_key` en el header `x-api-key` y `security` en cada operación.
- `x-google-backend` con `jwt_audience = <url de la función>`: el gateway firma un **ID token** con su SA (`nexacloud-gateway-sa`, `roles/run.invoker` solo sobre las dos funciones). Las funciones **siguen sin ser invocables públicamente** (no se concede `allUsers`).
- `path_translation: CONSTANT_ADDRESS` para que la ruta pública no dependa del path de la función.
- El `api_config_id` incluye un hash del spec: al cambiar el OpenAPI se crea una configuración nueva (las configs publicadas son inmutables).
- **Managed service**: `google_api_gateway_api` no habilita el servicio gestionado que crea; sin `google_project_service` sobre `managed_service` las llamadas devolvían 403. Se habilita explícitamente.
- `google_apikeys_key` restringida al `managed_service` de esta API (no sirve para otros servicios). La key se marca `sensitive` y no se imprime.
- Provider: `user_project_override = true` + `billing_project` porque `apikeys.googleapis.com` con ADC de usuario exige proyecto de cuota explícito.
- Respuestas verificadas: sin key **401**, con key `GET /imagenes` **200**, `POST /empleados` incompleto **400**, completo **201**.
- Sin CORS: la app Next.js llama a la API desde el servidor (route handler y server component).

## Fase 7: servidores
- **VM web** `nexacloud-web`: e2-small, us-central1-a, subred `public-a`, disco de 20 GB, **IP publica estatica** (`nexacloud-web-ip`) para que `app_url` no cambie si la VM se recrea. Se publica en `http://35.232.113.199:3000` (firewall `allow-web`, TCP 3000). El balanceador de la fase 8 no sirve la intranet: solo las respuestas y la pagina de error, igual que en la Entrega 1.
- **Codigo de la app**: la VM clona el repositorio y hace `checkout` del commit `094ccc6` (fijado en `var.app_commit`). Asi el despliegue es reproducible aunque el repositorio avance. La app no se modifica.
- **Build**: Node 20 (NodeSource), `npm ci`, `npm run build` y swap de 2 GB porque e2-small tiene 2 GB de RAM. `LOAD_BALANCER_URL=http://136.68.168.26` se escribe en `.env` antes del build porque Next.js lo lee al compilar (`next.config.js`, rewrites).
- **Secretos en la VM**: la contrasena de PostgreSQL y la API key se leen al arrancar desde Secret Manager con el token del servidor de metadatos. `nexacloud-web-sa` solo tiene `secretAccessor` sobre esos dos secretos. No hay contrasenas en el metadato ni en el repositorio.
- **Servicio**: `nexacloud-web.service` (systemd, `Restart=always`, habilitado al arranque). Marca `.build-ok` para no recompilar en cada reinicio.
- **Servidores de respuesta**: grupo **regional** `nexacloud-respuesta` con 2 instancias e2-micro, una en us-central1-a y otra en us-central1-b, sin IP publica. Pagina HTML propia (diseno NexaCloud) servida por `python3` en el puerto 3000 con `nexacloud-respuesta.service`; muestra el **ID real, el nombre y la zona** leidos del servidor de metadatos. Acento de color distinto por zona (Nodo A/B).
- **IDs de instancia**: GCP usa IDs numericos, no el formato `i-xxxx` de EC2. Las paginas publican el ID real en `<meta name="nexacloud-instance-id">`. `verificar.py` no se toca; para la comprobacion local se crea `verificador-gcp/verificar_gcp_local.py`, copia con tres cambios documentados (IDs, buckets de GCS). No se simula ningun formato.
- **Verificado**: `/empresa` 200, `/empleados` 200 con los 21 correos, `/galeria` 200 con 10 imagenes, alta de empleado via app -> API Gateway -> funcion -> PostgreSQL y aparece en el directorio.

## Fase 8: balanceador de aplicacion externo global
- HTTP:80 con la IP estatica `136.68.168.26` (reservada en la fase 2). `EXTERNAL_MANAGED` (el balanceador moderno, no el clasico).
- URL map con **reparto ponderado 2:1**: backend de respuesta (peso 2) y backend de la funcion de error (peso 1). No se puede combinar `default_service` con `default_route_action.weighted_backend_services` (lo prohibe la API), asi que solo se usa el route action.
- Backend de respuesta: el MIG regional con las 2 VMs (una por zona), `UTILIZATION` al 80 %, health check `GET /` en el puerto 3000 cada 10 s.
- Backend de error: **serverless NEG** hacia `nexacloud-error` (Cloud Run functions gen2).
- Firewall `allow-respuesta-lb`: puerto 3000 solo desde `130.211.0.0/22` y `35.191.0.0/16` (rangos de los balanceadores y de los health checks de Google). La app no esta detras del balanceador.
- **La funcion de error es publica** (`allUsers` -> `run.invoker`) porque el balanceador no puede firmar peticiones hacia Cloud Run. Solo devuelve la pagina estatica 503; no acepta datos. Las funciones de la API siguen privadas.
- La intranet consulta el balanceador por la rewrite `/proxy` de `next.config.js` (3/3 en el verificador).
- Verificado con 120 muestras: 33 % / 32 % / 35 % (dentro de 22-45 %), 65-71 % de alternancia entre respuestas y 503 propio de NexaCloud (2.659 bytes).

## Fase 9: monitoreo
- Canal de correo de Cloud Monitoring a `var.alert_email` (el correo vive en `terraform.tfvars`, que no se versiona).
- Alerta `NexaCloud - CPU alta en la VM web` sobre `compute.googleapis.com/instance/cpu/utilization`, **filtrada por el ID de la VM web** (no alerta por otras instancias). Media de 60 s, umbral **0,7 (70 %)**, durante **1 minuto**, `auto_close` a los 30 minutos.
- El mensaje de la alerta incluye el nombre de la maquina (`nexacloud-web`), su ID y la zona con las plantillas de Monitoring (`$${resource.labels.instance_id}$$`).
- Prueba real: se lanzo la prueba de carga de la propia intranet (`POST /api/carga?segundos=180`). El CPU de la VM subio a 148 % y 281 % de un vCPU (la metrica no se limita a 100 % en maquinas de 2 vCPU), muy por encima del 70 % durante mas de 2 minutos, asi que la condicion se cumplio.
- Cloud Monitoring exige **confirmar el correo de verificacion** del canal antes de entregar alertas; es el unico paso manual y lo hace el destinatario una sola vez.

## Fase 10: salidas y configuracion del verificador
- `infra/outputs.tf` expone todo lo que necesita el verificador y el informe: `app_url`, `balanceador_url`, `api_gateway_url`, `api_imagenes_url`, `api_registro_url`, `api_key` (sensitive), `bucket_imagenes`, `bucket_error`, `bucket_fuentes`, `load_balancer_ip`, `web_ip`, `db_private_ip`, `region` y `respuesta_instance_group`.
- `infra/scripts/generar-config-verificador.sh` genera `app/verificador/config.json` leyendo `terraform output -json`. Crea el archivo con permisos **600** porque contiene la API key y avisa de que no se versiona. El `.gitignore` de la app ya ignora `verificador/config.json`.
- `--validar` contra la infraestructura real: app 200, balanceador 503 (pagina propia), API de imagenes 200, API de registro 405 a GET (correcto), ambos buckets privados.

## Fase 11: verificacion final, informe y costos
- Ejecucion completa del verificador adaptado contra la infraestructura real: **75/75**. App, empleados (21), galeria (10), alta de empleado y balanceador (120 muestras: 30/38/32 %, alternancia 67 %, 503 propio de 2.659 bytes).
- Los empleados de prueba se borraron al terminar; la tabla quedo otra vez con las 21 filas del DDL.
- El verificador original `app/verificador/verificar.py` sigue sin modificarse. La copia `verificador-gcp/` solo cambia el ID de instancia (numerico en GCP) y la consulta de privacidad de los buckets, y su README lo documenta. Falta la respuesta del profesor sobre ambos puntos.
- `docs/informe-gcp.md`: arquitectura con diagramas (red y secuencia del balanceador), tabla de recursos, decisiones justificadas, reglas de firewall con su razon, IAM, resultados de verificacion, operacion y estimacion de costos.
- Costos: precios de lista de `us-central1` tomados de Cloud Billing Catalog API el 2026-12-08. Resultado: **55,20 USD/mes** y **331,18 USD a 6 meses**, con escenarios (nivel gratuito 48,57 USD/mes; carga intensa ~73 USD/mes). El rubro mas caro es la regla de reenvio del balanceador (18,25 USD/mes).
- `README.md` raiz con el resumen, el despliegue y la verificacion; `infra/terraform.tfvars.example` como plantilla sin secretos.
- Resultado crudo de la ultima ejecucion en `docs/verificacion-gcp.txt`.

## Cierre - Tarea 1: buckets privados
- Comprobados los tres buckets con `gcloud storage buckets describe` y `get-iam-policy`: `nexacloud-pxzu-2026-images`, `-error` y `-sources` tienen `public_access_prevention=enforced` y `uniform_bucket_level_access=true`.
- Ninguna politica IAM incluye `allUsers` ni `allAuthenticatedUsers`; solo la service account de cada funcion (`objectViewer`) y los roles legacy del proyecto.
- Terraform ya declaraba las tres propiedades; no hubo cambios ni plan que aplicar.

## Cierre - Tarea 2: referencias a la IP de la base
- Busqueda en todo el repositorio de `10.0.11.3`: no queda ninguna referencia (solo la menciona `docs/CIERRE.md` como historica). La documentacion ya usa `10.0.11.4`.
- La VM web toma `DB_HOST` de `google_compute_instance.db_vm.network_interface[0].network_ip` y la funcion de registro de la misma referencia, con `DB_PORT=9876`; no hay IP ni puerto escritos a mano en `funciones/`.
- `terraform output db_private_ip` confirma `10.0.11.4`. Anotado en el informe (seccion 3.1).

## Cierre - Tarea 3: pruebas de la API y ingress de la funcion de error
- Codigos medidos con `curl` (la key se lee de `terraform output` y nunca se imprime): `GET /imagenes` 401 sin key / 200 con key; `POST /empleados` 401 sin key, 400 con cuerpo incompleto, 201 con cuerpo valido. Los dos registros de prueba se borraron (tabla en 21).
- Hallazgo: API Gateway responde **401** cuando falta la key y **400** cuando es invalida, no el 403 que mencionaba el enunciado. El verificador acepta cualquier respuesta no 2xx; se documenta la diferencia.
- `run.app` directas: imagenes 403, registro 403 (privadas por IAM). La de error respondia 503 con la pagina, asi que se cambio su `ingress_settings` a `ALLOW_INTERNAL_AND_GCLB` (plan: 0 add, 1 change, 0 destroy; apply en el lugar).
- Despues del apply: `error.run.app` directo responde **404**, el balanceador sigue devolviendo 503 real (10 de 40 muestras, `<title>503 · Servicio no disponible — NexaCloud</title>`, 2.659 bytes) y app/gateway siguen en 200.
- URL firmada V4: GET 200 `image/jpeg` y HEAD (-I) 200.

## Cierre - Tarea 4: endurecer allow-db
- `allow-db` deja de abrir el 9876 a public-a y public-b: queda solo `10.0.11.0/24` (subred privada de las funciones con Direct VPC egress).
- Nueva regla `allow-db-web`: origen SA `nexacloud-web-sa`, destino SA `nexacloud-db-sa`, TCP 9876. Se filtra por service account, no por IP ni etiqueta (el proveedor no permite combinar `source_service_accounts` con `target_tags`).
- `db_allowed_subnets` pasa a `10.0.1.0/24` y `10.0.11.0/24`; `pg_hba.conf` se reescribe en un bloque marcado en cada arranque, sin acumular reglas viejas. Se reejecuto el startup de la BD (idempotente, tabla intacta con 21 filas).
- Plan: 1 add, 2 change, 0 destroy. La VM de la base se actualizo **en el lugar** (solo metadata); no hubo recreacion ni perdida de datos.
- Verificado: app `/empleados` 200 (web -> BD por SA), `POST /empleados` 201 (funcion -> BD por subred privada), registro de prueba borrado. Desde la VM web el 9876 abre; desde `nexacloud-respuesta-gmcx` queda bloqueado.

## Cierre - Tarea 5: IP de la VM web
- La IP externa **no es efimera**: `nexacloud-web-ip` esta reservada (`EXTERNAL`, `IN_USE`) y `access_config.nat_ip = google_compute_address.web.address` la adjunta. La VM usa `35.232.113.199` de forma estable desde la fase 7.
- Costo: **0 USD/mes** mientras esta adjunta a una VM encendida; 0,01 USD/h (~7,30 USD/mes) solo si se reserva sin usar. No hay cambio de Terraform que preparar ni que aplicar.
- Si la IP cambiara: `infra/scripts/generar-config-verificador.sh` regenera `config.json` desde los outputs; la app necesitaria reconstruir la VM (o repetir `npm run build`) porque `APP_URL` queda incrustada en el bundle.

## Cierre - Tarea 6: higiene de secretos
- `.gitignore` cubre `*.tfstate*`, `.terraform/`, `*.tfvars`, `config.json`, `.env`, `*.pem` e `/imagenes/` (ademas de `/app/`, `__pycache__/` y `.build/`).
- `git ls-files` y el historial completo (`git log --all --name-only`) no contienen tfstate, tfvars, config.json, .env, .pem ni imagenes.
- Se buscaron los valores reales (API key de 39 caracteres y password de 24) en `git log -p --all`: **ninguno aparece**. El unico archivo con la key es `app/verificador/config.json` (600, ignorado).
- El state local si contiene ambos secretos en claro; se anota en el informe (8.4) y por eso no se versiona ni se entrega.

## Cierre - Tarea 7: transparencia del verificador
- `docs/diferencias-verificador.md` incluye el `diff -u` exacto (74 lineas) entre `app/verificador/verificar.py` y `verificador-gcp/verificar_gcp_local.py`, con la razon de cada cambio: ID numerico de GCP leido de `<meta name="nexacloud-instance-id">`, endpoints de Cloud Storage en lugar de S3, y nada mas.
- Original ejecutado sin modificarlo: `--validar` falla solo en `bucket_imagenes` y `bucket_error` (`no_existe`, porque consulta `<bucket>.s3.amazonaws.com`). La ejecucion completa (120 muestras) da **52/75**: pierde los 3 puntos del bucket y los 20 del balanceador porque busca IDs `i-...` y hosts S3. App, empleados, galeria y alta siguen pasando.
- La copia adaptada, contra la misma infraestructura, da **75/75**. No se simula ningun ID EC2; las paginas publican el ID real de GCP.
- Registros de prueba del original borrados; tabla en 21 filas.

## Cierre - Tarea 8: informe y costos
- `docs/informe-gcp.md` actualizado: bucket de fuentes, funcion de error publica pero con ingress solo del balanceador, reglas `allow-web`/`allow-db-web`, nota de IP estatica, seccion 8.4 de secretos/state y enlace a `docs/costos.md`.
- `docs/costos.md` nuevo: precios unitarios con SKU y fuente, supuestos de uso y columna **medido / estimacion**; total 55,20 USD/mes y 331,18 USD/6 meses (escenarios de nivel gratuito, carga intensa y +10 %). Se marca como estimacion, no cotizacion, y se explica como contrastarla con la calculadora oficial.
- Diagramas Mermaid exportados a `docs/img/arquitectura-red.svg` y `docs/img/balanceador-flujo.svg` con el servicio Kroki (no hay `mmdc` ni Chrome headless compatible instalado; `google-chrome` existe pero `mmdc` no). Los SVG se enlazan desde el informe.

## Cierre - Tarea 9: paquete de entrega
- `scripts/empaquetar-entrega.sh` arma `entrega/` desde cero: `config.json` (generado con los outputs de Terraform, permisos 600), `docs/informe-gcp.md`, `docs/costos.md`, `docs/diferencias-verificador.md`, los SVG de `docs/img/` y un `LEEME.txt`.
- Comprueba que no haya tfstate, tfvars, .env, llaves ni carpeta `imagenes/`, y busca la API key real, la contraseña de la BD y patrones genéricos en todo el paquete **excepto** `config.json`; falla con codigo distinto de cero si encuentra algo.
- `/entrega/` agregado a `.gitignore`. Resultado actual: 7 archivos, 136 KB, sin secretos fuera de `config.json`.

## Cierre - Tarea 10: presupuesto
- La cuenta de facturacion `01ED63-77976E-E7DF2D` factura en **COP**, no en USD. Se creo el budget `NexaCloud mensual (70 USD ~ 245.000 COP)` (`bdb903f3-f1c0-48e2-848c-ee010546d0db`) con 245.000 COP, equivalente a ~70 USD al cambio del 9 de diciembre de 2026 (3.509,31 COP/USD).
- Umbrales 50 / 90 / 100 % = 122.500 / 220.500 / 245.000 COP, periodo mensual, filtrado al proyecto `nexacloud-pxzu-2026`, con todos los creditos incluidos.
- Hubo que habilitar `billingbudgets.googleapis.com` (cambio no destructivo y sin costo). Un budget solo avisa a los administradores de facturacion: no bloquea servicios ni cobra.

## Cierre - Politica de alertas: variables y severidad
- El correo de la alerta llego y funciona, pero la documentacion mostraba los placeholders sin sustituir: se usaba `$$${resource.labels.instance_id}$$`, que Terraform convierte en `${resource.labels.instance_id}$`. La sintaxis correcta de Cloud Monitoring es **`${resource.label.instance_id}`** y **`${resource.label.zone}`** (etiqueta en singular, sin `$` final). En HCL se escribe `$${...}` para emitir el `${` literal.
- Se agrego `severity = "WARNING"`: la app sigue disponible y la alerta es una senal de revision, no una caida.
- Plan: 0 add, 1 change, 0 destroy; solo `google_monitoring_alert_policy.cpu_web`, en el lugar. Aplicado. Verificado con `gcloud monitoring policies describe`: `severity: WARNING` y el contenido ya trae `${resource.label.instance_id}` / `${resource.label.zone}`.
