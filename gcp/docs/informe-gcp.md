# Informe técnico — NexaCloud en Google Cloud

| | |
|---|---|
| Proyecto | `nexacloud-pxzu-2026` |
| Región | `us-central1` (Iowa) |
| Zonas | `us-central1-a`, `us-central1-b` |
| Fecha | 8 de diciembre de 2026 |
| Infraestructura | Terraform en `infra/` |
| Funciones | `funciones/` (Python 3.12, Cloud Run functions gen2) |
| Verificador | `app/verificador/verificar.py` (sin modificar) + copia adaptada en `verificador-gcp/` |

---

## 1. Resumen ejecutivo

La intranet de NexaCloud quedó desplegada en Google Cloud **solo con Terraform** y
**sin pasos manuales de despliegue** (el único paso humano es abrir una vez el enlace
de verificación del correo de alertas): cuatro máquinas virtuales, tres buckets
privados, tres funciones, un API Gateway con API key, un balanceador de aplicación
externo global con reparto ponderado, alertas por correo y todos los secretos en
Secret Manager.

| Comprobación | Resultado |
|---|---|
| Verificador adaptado, ejecución completa | **75 / 75** |
| App, empleados y galería | 21 empleados y 10 imágenes desde PostgreSQL y Cloud Storage |
| API de imágenes / registro | 200 con `x-api-key`, 401 sin llave, 201 y 400 según validación |
| Balanceador (120 muestras) | 2 servidores distintos + página 503 propia, reparto 30 % / 38 % / 32 % |
| Monitoreo | canal de correo + alerta de CPU > 70 % durante 1 min, probada con carga real |
| Costo estimado | **55,20 USD/mes** · **331,18 USD a 6 meses** (precios de lista, sin impuestos) |

La intranet se publica en `http://35.232.113.199:3000` y el balanceador en
`http://136.68.168.26`, igual que en la Entrega 1 la EC2 y el ALB.

---

## 2. Arquitectura

### 2.1 Diagrama de red

```mermaid
flowchart TB
  U["Usuarios de la intranet<br/>y verificador"]

  subgraph GC["Google Cloud · nexacloud-pxzu-2026 · us-central1"]
    LB["Application Load Balancer global<br/>HTTP:80 · 136.68.168.26"]
    GW["API Gateway<br/>nexacloud-gateway-5nsut2ds<br/>x-api-key"]
    F1["Función imágenes<br/>gen2 · Python 3.12"]
    F2["Función registro<br/>gen2 · Python 3.12"]
    F3["Función error<br/>gen2 · Python 3.12"]
    GCS[("Cloud Storage privado<br/>imágenes · página de error<br/>código de las funciones")]
    SM["Secret Manager<br/>contraseña de la BD<br/>API key"]
    MON["Cloud Monitoring<br/>alerta de CPU<br/>canal de correo"]

    subgraph VPC["VPC nexacloud-vpc"]
      subgraph PA["public-a · 10.0.1.0/24"]
        WEB["nexacloud-web<br/>e2-small · 10.0.1.2<br/>Next.js :3000"]
        R1["nexacloud-respuesta-n7b5<br/>e2-micro · 10.0.1.3 · :3000"]
      end
      subgraph PB["public-b · 10.0.2.0/24"]
        R2["nexacloud-respuesta-gmcx<br/>e2-micro · 10.0.1.4 · :3000"]
      end
      subgraph PR["private-a · 10.0.11.0/24"]
        DB["nexacloud-db<br/>e2-micro · 10.0.11.4<br/>PostgreSQL :9876"]
      end
      NAT["Cloud NAT"]
    end
  end

  U -->|"HTTP :80"| LB
  LB -->|"peso 2"| R1
  LB -->|"peso 2"| R2
  LB -->|"peso 1"| F3
  U -->|"HTTP :3000"| WEB
  WEB -->|"x-api-key"| GW
  GW --> F1
  GW --> F2
  F1 -->|"URLs firmadas V4"| GCS
  F3 -->|"lee error.html"| GCS
  F2 -->|"pg8000 :9876"| DB
  WEB -->|"pg :9876"| DB
  DB --> NAT
  MON -.->|"CPU > 70 % / 1 min"| WEB
  SM -.->|"secretos al arrancar"| WEB
```

Versión exportada: [`docs/img/arquitectura-red.svg`](img/arquitectura-red.svg).

### 2.2 Topología y direccionamiento

| Recurso | Nombre | Tipo / detalle | Zona | IP |
|---|---|---|---|---|
| VPC | `nexacloud-vpc` | modo personalizado, sin VPC default | global | — |
| Subred | `public-a` | `10.0.1.0/24`, Private Google Access | us-central1 | — |
| Subred | `public-b` | `10.0.2.0/24`, Private Google Access | us-central1 | — |
| Subred | `private-a` | `10.0.11.0/24`, Private Google Access | us-central1 | — |
| Router + NAT | `nexacloud-router` | salida a internet de la BD | us-central1 | — |
| VM web | `nexacloud-web` | e2-small, 20 GB `pd-balanced`, Node 20 + systemd | us-central1-a | `10.0.1.2` / `35.232.113.199` |
| VM base de datos | `nexacloud-db` | e2-micro, 10 GB `pd-standard`, PostgreSQL 16 en `:9876` | us-central1-a | `10.0.11.4` (solo privada) |
| MIG de respuesta | `nexacloud-respuesta` | 2 × e2-micro, una por zona, 10 GB `pd-balanced` | us-central1-a y -b | `10.0.1.3`, `10.0.1.4` |
| IP global | `nexacloud-lb-ip` | reservada antes del despliegue | global | `136.68.168.26` |
| IP regional | `nexacloud-web-ip` | estática, para no recompilar si la VM se recrea | us-central1 | `35.232.113.199` |

La etiqueta `app=nexacloud` está en las VMs, las plantillas, los buckets, las
funciones, las políticas y los recursos que admiten etiquetas.

### 2.3 Recursos gestionados

| Servicio | Recurso | Detalle |
|---|---|---|
| Cloud Storage | `nexacloud-pxzu-2026-images` | 10 imágenes, acceso uniforme, prevención de acceso público `enforced`, soft delete desactivado |
| Cloud Storage | `nexacloud-pxzu-2026-error` | `error.html` (2.659 bytes), mismas políticas |
| Cloud Storage | `nexacloud-pxzu-2026-sources` | ZIP de las tres funciones |
| Cloud Run functions | `nexacloud-imagenes` | lista el bucket y firma URLs V4 (SignBlob sobre su propia SA), 256 MB |
| Cloud Run functions | `nexacloud-registro` | valida 6 campos e inserta con `pg8000`; 400 con la lista de campos faltantes |
| Cloud Run functions | `nexacloud-error` | devuelve `error.html` con **HTTP 503 real**; ingress solo desde el balanceador |
| API Gateway | `nexacloud-gateway-5nsut2ds.uc.gateway.dev` | `GET /imagenes`, `POST /empleados`, `x-api-key` obligatoria |
| API key | `nexacloud-api-key` | restringida al servicio gestionado del gateway |
| Balanceador | `nexacloud-http` | ALB externo global, HTTP:80, URL map ponderado 2:1 |
| Monitoreo | `NexaCloud - CPU alta en la VM web` | `cpu/utilization` de `nexacloud-web`, > 0,7 durante 60 s, `auto_close` 30 min, severidad `WARNING` |
| Secret Manager | `nexacloud-db-password`, `nexacloud-api-key` | leídos por las VMs al arrancar; nunca en el repositorio |

### 2.4 Flujo del balanceador (reparto 2:1)

```mermaid
sequenceDiagram
  participant C as Cliente
  participant LB as ALB 136.68.168.26
  participant R as VMs de respuesta (peso 2)
  participant E as Función error (peso 1)
  C->>LB: GET /
  alt 2 de cada 3 peticiones
    LB->>R: HTTP :3000 (health check en /)
    R-->>C: 200 con ID, nombre y zona reales
  else 1 de cada 3
    LB->>E: invocación serverless (NEG)
    E-->>C: 503 con error.html del bucket privado
  end
```

Versión exportada: [`docs/img/balanceador-flujo.svg`](img/balanceador-flujo.svg).

El reparto es probabilístico, no por sesión: por eso el verificador pide que las
respuestas se **alternen al azar** y que ninguna supere el 45 %.

---

## 3. Decisiones de diseño y su justificación

### 3.1 PostgreSQL en una VM privada, no Cloud SQL
El enunciado y la app exigen el puerto **9876** (`DB_PORT` en `.env.example`, consultas
y verificador). Cloud SQL **no permite cambiar el puerto** (siempre 5432). Como la app
no se modifica, la única opción que cumple el contrato es PostgreSQL en una VM con IP
privada. Se mitigó lo que se puede sin encarecer: sin IP pública, `pg_hba.conf` con
`scram-sha-256`, entrada restringida por firewall y por `pg_hba` a la subred de la app
y a la de las funciones, contraseña en Secret Manager y script de arranque idempotente.
No hay réplicas, respaldo automático ni alta disponibilidad: son decisiones de costo y
el enunciado no las pide. La VM está en una sola zona (`us-central1-a`), igual que la
web.

La IP y el puerto de la base **no están escritos a mano**: la VM web recibe `DB_HOST`
del `network_ip` del recurso `google_compute_instance.db_vm` y la función de registro
usa esa misma referencia con `DB_PORT=9876`. Si la VM de la base se recrea y cambia de
IP, el siguiente `terraform apply` actualiza la metadata de la web y las variables de
la función; no hay ningún `10.0.11.x` en el código de la app ni en el de las funciones.

### 3.2 La IP del balanceador se reserva antes de compilar
`LOAD_BALANCER_URL` se lee en `npm run build` y Next.js **inserta el valor en el
bundle**. Por eso la fase 2 reservó `136.68.168.26` antes de crear la VM web; cambiar
la IP después obligaría a reconstruir. Lo mismo aplica a `APP_URL`: se usa una IP
estática regional (`35.232.113.199`) para que recrear la VM no cambie la URL.

La IP externa de la VM web **no es efímera**: `google_compute_address.web` la reserva
y `access_config.nat_ip` la adjunta (estado `IN_USE`, tipo `EXTERNAL`). Mientras está
adjunta a la VM encendida no cuesta; si se reserva y se deja sin usar cuesta
0,01 USD/h (≈ 7,30 USD/mes). Si algún día cambiara, se regenera el config con
`infra/scripts/generar-config-verificador.sh` (lee los outputs) y, para la app, hay que
reconstruir la VM o volver a ejecutar el build porque `APP_URL` se inserta en el bundle.

### 3.3 Balanceador con URL map ponderado
Se usó un **ALB externo global** (`EXTERNAL_MANAGED`) con `default_route_action` y dos
`weighted_backend_services` (2 y 1). No se puede combinar `default_service` con
`weighted_backend_services` en la misma URL map; la API lo rechaza, así que la ruta
por defecto es el reparto ponderado. El backend de respuesta es el **MIG regional**
(una instancia por zona) con health check `GET /` en el puerto 3000, y el backend de
error es un **serverless NEG** hacia la función de error.

### 3.4 La función de error es la única pública
El balanceador **no puede firmar peticiones hacia Cloud Run** mediante OIDC, así que
un NEG serverless necesita que el servicio permita `allUsers` → `run.invoker`. Se
aceptó como excepción deliberada: la función solo devuelve una página estática, no
acepta parámetros ni datos y no toca la base. Las funciones de imágenes y registro
siguen privadas y solo las invoca el gateway con su SA (`roles/run.invoker`).

Además, la función de error tiene `ingress_settings = "ALLOW_INTERNAL_AND_GCLB"`: el
balanceador externo entra por el NEG serverless, pero el acceso directo a su URL
`*.run.app` desde internet devuelve **404**. Así la página 503 solo se alcanza a través
del balanceador, con su reparto y sus límites.

### 3.5 API Gateway con API key y audiencia JWT
El gateway exige `x-api-key` en `GET /imagenes` y `POST /empleados`, y usa
`x-google-backend` con `jwt_audience` para invocar las funciones con OIDC. La key está
restringida al servicio gestionado del gateway (`apikeys.googleapis.com` con
`user_project_override`), no a "todas las APIs". Sin llave responde **401**
(`UNAUTHENTICATED`); con una llave inválida responde **400**; el verificador acepta
cualquier respuesta que no sea 2xx. El enunciado de la Entrega 1 mencionaba 403, pero
API Gateway no devuelve ese código para estos dos casos; se documenta para el profesor
en lugar de ocultarlo.

### 3.6 Buckets privados y URLs firmadas
Ambos buckets tienen `public_access_prevention = enforced` y acceso uniforme. La
galería no expone objetos: la función firma URLs **V4** (15 minutos) con SignBlob
sobre su propia service account. Así el navegador abre las imágenes sin credenciales
y el listado anónimo sigue en 403. Las imágenes corporativas se suben con `for_each`
desde `./imagenes` (ignorado por git: son datos, no código).

### 3.7 Secretos y credenciales
Nada sensible está en el repositorio: `infra/terraform.tfvars` (IP de SSH y correo)
está ignorado, la contraseña de la BD y la API key se generan con `random_password`
y viven en Secret Manager. Las VMs leen el secreto con el token del servidor de
metadatos; la función de registro lo recibe como variable de entorno secreta. La
autenticación con Google Cloud es **ADC**, sin llaves JSON.

### 3.8 Todo por startup scripts
No hay pasos manuales: `web-init.sh.tpl` instala Node 20, lee los secretos, clona el
repositorio en el commit fijado, crea `.env`, ejecuta `npm run build` y deja un
servicio systemd habilitado; `db-init.sh.tpl` instala PostgreSQL, carga
`ddl-empleado.sql` y es idempotente; `respuesta-init.sh` publica la página con el ID
numérico real de la instancia y su zona. Los scripts se declaran en `metadata` (no en
`metadata_startup_script`, que es ForceNew) para poder actualizarlos sin recrear.

### 3.9 Verificador: original intacto, copia adaptada
`app/verificador/verificar.py` **no se modificó**. En GCP el ID de instancia es
numérico, no `i-0123…`, y los buckets no son S3. La copia `verificador-gcp/` cambia
solo tres cosas: lee el ID de `<meta name="nexacloud-instance-id">` (con la expresión
regular original como respaldo), consulta `storage.googleapis.com/<bucket>` en lugar
de S3 y lo documenta en su cabecera. No se tocó ningún umbral ni puntaje. Es una
herramienta de comprobación local; la entrega sigue usando el original.

### 3.10 Monitoreo
La alerta filtra por el **ID de la instancia web**, no por todas las instancias, para
que un pico en las VMs de respuesta no dispare el correo. El umbral de 70 % durante
1 minuto se eligió porque la app es dinámica y una compilación o una prueba de carga
lo superan con claridad (la prueba real marcó 148 % y 281 % de un vCPU), mientras que
el reposo está por debajo del 2 %.

La política tiene **severidad `WARNING`**: el sitio sigue disponible y la alerta pide
revisar, no declara una caída. La documentación del incidente usa las variables de
Cloud Monitoring `${resource.label.instance_id}` y `${resource.label.zone}` (etiqueta
en singular, sin `$` final), así que el correo muestra el ID y la zona reales de la
instancia; se comprobó en la política ya aplicada. Un cambio de estas variables o del
umbral se hace en `monitoring.tf` y se aplica en el lugar, sin recrear nada.

---

## 4. Reglas de firewall y su justificación

La VPC es propia y **no** se creó la VPC default; no hay reglas `default-allow-*`.
El ingreso por defecto es denegar y la salida es permitir (el egreso se controla con
NAT y con IAM, no con reglas de salida).

| Regla | Puertos | Origen | Destino | Por qué |
|---|---|---|---|---|
| `allow-ssh` | TCP 22 | `TU_IP_PUBLICA/32` | tag `ssh-access` | Administración desde la IP del estudiante, un solo host. Si la IP cambia, se actualiza `my_ip` en `terraform.tfvars`; nunca se abre a `0.0.0.0/0`. |
| `allow-ssh-iap` | TCP 22 | `35.235.240.0/20` | tag `ssh-iap` | SSH por Identity-Aware Proxy: rango oficial de IAP, autenticado con IAM. Permite administrar la BD y las VMs de respuesta aunque no tengan IP pública. |
| `allow-db` | TCP 9876 | `10.0.11.0/24` | tag `db` | Solo las funciones con Direct VPC egress (private-a) llegan a PostgreSQL por su subred. Las VMs de respuesta (public-b) ya no tienen acceso: no usan la base. |
| `allow-db-web` | TCP 9876 | SA `nexacloud-web-sa` | SA `nexacloud-db-sa` | La VM web es la única instancia de la subred pública que puede hablar con la base. Se filtra por **service account de origen y destino**, no por IP ni por etiqueta, así que otra VM en public-a no puede suplantarla. |
| `allow-web` | TCP 3000 | `0.0.0.0/0` | tag `web` | La intranet debe ser pública en `:3000` porque así la evalúa el verificador (en la Entrega 1 era la EC2). No se abren 80/443 en esa VM: el balanceador no sirve la app. |
| `allow-respuesta-lb` | TCP 3000 | `130.211.0.0/22`, `35.191.0.0/16` | tag `respuesta` | Solo los balanceadores y los health checks de Google llegan a las VMs de respuesta. Sin esta regla el MIG quedaría unhealthy; con ella, un `curl` desde otra VM falla (correcto). |

`pg_hba.conf` se genera con `db_allowed_subnets` (`10.0.1.0/24` y `10.0.11.0/24`) y se
reescribe en cada arranque dentro de un bloque marcado, sin dejar reglas viejas. Hay
**dos capas**: el firewall es más estricto (SA de la web y subred de funciones) y
PostgreSQL vuelve a exigir `scram-sha-256` desde esas redes. Se comprobó desde las VMs:
la web abre el 9876 y una VM de respuesta queda bloqueada.

Las VMs de respuesta y la BD no tienen IP pública; salen a internet (solo la BD, para
`apt`) por Cloud NAT. Las funciones usan Direct VPC egress con
`VPC_EGRESS_PRIVATE_RANGES_ONLY`: llegan a la BD por la red privada y a las APIs de
Google por Private Google Access.

---

## 5. Identidades y permisos

| Service account | Rol | Alcance |
|---|---|---|
| `nexacloud-db-sa` | `secretmanager.secretAccessor` | solo el secreto de la contraseña |
| `nexacloud-web-sa` | `secretmanager.secretAccessor` | contraseña de la BD y API key |
| `nexacloud-respuesta-sa` | sin roles | solo metadatos (ID, nombre, zona) |
| `nexacloud-fn-imagenes-sa` | `storage.objectViewer` + `iam.serviceAccountTokenCreator` sobre sí misma | bucket de imágenes y firma V4 |
| `nexacloud-fn-registro-sa` | `secretmanager.secretAccessor` | contraseña de la BD |
| `nexacloud-fn-error-sa` | `storage.objectViewer` | bucket de la página de error |
| `nexacloud-gateway-sa` | `run.invoker` sobre las dos funciones de la API | solo invocar, nada más |

No hay roles primitivos (`owner`, `editor`) en ninguna service account.

---

## 6. Verificación

### 6.1 Resultados (ejecución completa, 8 de diciembre de 2026)

```
App          5/5 + 5/5
Empleados    3/3 + 12/12     21 de 21 empleados
Galería      3/3 + 3/3 + 3/3 + 3/3 + 3/3
Nuevo        4/4 + 4/4 + 2/2 + 5/5
Balanceador  5/5 + 2/2 + 2/2 + 6/6 + 2/2 + 3/3
Puntaje automático: 75 / 75
```

Detalle relevante del balanceador con 120 muestras:

- Dos servidores distintos: IDs `4008240719796189127` y `5228504412501391303`.
- 38 de 120 respuestas fueron la página de error (32 %, sin ID de servidor).
- Reparto entre los dos servidores y la página de error: **30 % / 38 % / 32 %**
  (el verificador exige 22–45 % por respuesta).
- Alternancia: cambió de respuesta en **67 %** de las peticiones.
- La página 503 es la propia: `<title>503 · Servicio no disponible — NexaCloud</title>`,
  2.659 bytes, servida desde el bucket privado.
- `--validar`: app 200, balanceador 503, API de imágenes 200, API de registro 405 a
  `GET` (correcto), ambos buckets privados.

La nota de "SSH abierto" es un **autodiagnóstico esperado**: la regla está limitada a
`TU_IP_PUBLICA/32` y la prueba se ejecutó desde ese mismo host, así que ve el puerto
22. Desde otra red no responde; IAP sigue disponible.

El detalle completo quedó en [`docs/verificacion-gcp.txt`](verificacion-gcp.txt).

### 6.2 Cómo reproducirla

```bash
cd infra
terraform init
terraform apply            # pide confirmación; no hay pasos manuales

# Genera app/verificador/config.json (permisos 600, contiene la API key)
../infra/scripts/generar-config-verificador.sh

cd ..
python3 verificador-gcp/verificar_gcp_local.py \
  --config app/verificador/config.json --validar

python3 verificador-gcp/verificar_gcp_local.py \
  --config app/verificador/config.json --muestras 120
```

El verificador original del profesor se puede ejecutar con el mismo `config.json`:
las secciones de app, empleados, galería y nuevo pasan igual; la de balanceador y los
IDs de instancia son las que la copia adapta a GCP.

---

## 7. Estimación de costos a 6 meses

### 7.1 Supuestos

- Región `us-central1`, precios de lista en USD del **8 de diciembre de 2026**
  (Cloud Billing Catalog API y páginas oficiales de precios).
- 730 horas por mes (24×7) y 6 meses.
- Sin impuestos, sin descuentos por compromiso, sin nivel gratuito (se comenta aparte).
- Tráfico de referencia: 7 GiB/mes de salida a internet (páginas de la app, imágenes
  firmadas y respuestas del balanceador), 2,5 GiB/mes procesados por el balanceador y
  2 GiB/mes por NAT (paquetes de `apt` y egreso mínimo de las funciones).
- Las funciones, el gateway y los secretos están dentro del nivel gratuito para este
  volumen.

El detalle completo —cada precio unitario con su SKU, cada cantidad y una columna que
distingue lo **medido** de lo **estimado**— está en [`docs/costos.md`](costos.md). Las
cifras de esta sección son una **estimación**, no una cotización: los precios pueden
cambiar y la factura real depende del tráfico.

### 7.2 Precios unitarios usados

| Concepto | Precio |
|---|---|
| E2 vCPU | 0,02181159 USD/h |
| E2 RAM | 0,00292353 USD/GiB·h |
| Disco `pd-balanced` | 0,10 USD/GiB·mes |
| Disco `pd-standard` | 0,04 USD/GiB·mes |
| Regla de reenvío del ALB global | 0,025 USD/h |
| Procesamiento del ALB (entrada) | 0,008 USD/GiB |
| Cloud NAT (por VM) | 0,0014 USD/h |
| Procesamiento de Cloud NAT | 0,045 USD/GiB |
| Salida a internet (Américas) | 0,12 USD/GiB (0,105 si el destino es Norteamérica) |
| Cloud Storage Standard regional | 0,020 USD/GiB·mes (primeros 5 GiB gratis) |
| Cloud Run functions | 2 M solicitudes, 180.000 vCPU·s y 360.000 GiB·s gratis/mes; luego 0,40 USD/M, 0,000024 USD/vCPU·s y 0,0000025 USD/GiB·s |
| API Gateway | 2 M llamadas gratis/mes; luego 3,00 USD/M |
| Secret Manager | 6 versiones activas y 10.000 accesos gratis/mes; luego 0,06 USD/versión y 0,03 USD/10.000 accesos |
| Cloud Monitoring | métricas de sistema y alertas sin cargo dentro del nivel gratuito |

### 7.3 Costo mensual

| Componente | Cálculo | USD/mes |
|---|---|---|
| VM web (e2-small: 0,5 vCPU + 2 GiB) | 730 h × 0,01675286 | 12,23 |
| VM base de datos (e2-micro: 0,25 vCPU + 1 GiB) | 730 h × 0,00837643 | 6,11 |
| 2 VMs de respuesta (e2-micro) | 2 × 6,11 | 12,23 |
| Discos: 20 + 10 + 10 GB `pd-balanced` y 10 GB `pd-standard` | 4,00 + 0,40 | 4,40 |
| Regla de reenvío del balanceador | 730 h × 0,025 | 18,25 |
| Procesamiento del balanceador (2,5 GiB) | 2,5 × 0,008 | 0,02 |
| Cloud NAT (1 VM) | 730 h × 0,0014 | 1,02 |
| Procesamiento de NAT (2 GiB) | 2 × 0,045 | 0,09 |
| Salida a internet (7 GiB) | 7 × 0,12 | 0,84 |
| Funciones, API Gateway, Storage, Secret Manager, Monitoring | dentro del nivel gratuito | 0,00 |
| **Total mensual** | | **55,20** |

### 7.4 Total a 6 meses

| Escenario | USD/mes | USD a 6 meses |
|---|---|---|
| **Base (el de la tabla)** | **55,20** | **331,18** |
| Con nivel gratuito aplicable (1 e2-micro + 10 GB `pd-standard` + 1 GiB de salida) | 48,57 | 291,37 |
| Con pruebas de carga intensas (150 GiB de salida y 10× funciones) | ≈ 73 | ≈ 438 |
| Holgura recomendada (+10 % sobre la base) | 60,72 | 364,30 |

Notas:

- La fila base usa la suma exacta de los rubros (55,197 USD/mes); el mensual de la
  tabla está redondeado a 55,20 y el total a 6 meses es 331,18.
- El nivel gratuito de Compute Engine cubre **una** e2-micro al mes; el proyecto tiene
  tres (BD y dos respuestas), así que solo se descuenta una.
- El rubro más caro es la regla de reenvío del balanceador (18,25 USD/mes), no las
  VMs. Si se apagara el balanceador entre entregas, se ahorraría completo; las VMs
  siguen siendo el 55 % del total.
- Si el enunciado exigiera Cloud SQL, el cambio no sería de costo sino de contrato:
  Cloud SQL no permite el puerto 9876 y habría que modificar la app o el enunciado.
- No se incluyen: impuestos, soporte, dominio, certificados, respaldos (no hay) ni
  tráfico muy superior al supuesto.
- Mientras el proyecto no se use, `terraform destroy` elimina todo; la IP global y la
  regional se pueden conservar para no recompilar. La base se recrea con el DDL y las
  21 filas de ejemplo en el primer arranque.

---

## 8. Operación

### 8.1 Orden de despliegue

1. `terraform apply` (fases 1–10 en un solo estado). La IP del balanceador ya está
   reservada y el startup de la web la usa al compilar.
2. La VM web tarda unos **8 minutos** en instalar Node, clonar, compilar y arrancar
   systemd. Mientras compila, el balanceador ya responde 200/503.
3. Confirmar el correo de verificación del canal de Cloud Monitoring (una sola vez).
4. Generar `app/verificador/config.json` con el script y correr el verificador.

### 8.2 Cambios frecuentes

- **Script de arranque:** se actualiza `metadata` y se reinicia la VM o se ejecuta
  `sudo google_metadata_script_runner startup`.
- **Commit de la app:** `app_commit` en `terraform.tfvars`; el siguiente arranque
  clona ese commit (la app no se versiona aquí).
- **IP de SSH:** `my_ip` en `terraform.tfvars`, luego `terraform apply`.
- **Correo de alertas:** `alert_email`; el canal se recrea y hay que reconfirmar.

### 8.3 Destrucción

```bash
cd infra
terraform destroy
```

Los buckets deben estar vacíos o se conservan según `force_destroy`; el estado y los
secretos se destruyen con el resto. No ejecutar sin respaldo de lo que se quiera
conservar.

### 8.4 Secretos y state

El state de Terraform contiene la contraseña de la base y la API key **en claro**
(`random_password` y las versiones de Secret Manager). Por eso **no se versiona ni se
entrega**: `.gitignore` cubre `*.tfstate*`, `.terraform/`, `*.tfvars`, `config.json`,
`.env`, `*.pem` e `/imagenes/`. Se comprobó con `git log -p --all` que ninguno de los
dos valores aparece en el historial; el único archivo con la API key en el árbol de
trabajo es `app/verificador/config.json` (permisos 600, ignorado por git) y el paquete
de entrega lo incluye aparte, como pide el enunciado.

---

## 9. Limitaciones y pendientes

1. **Confirmación del correo:** Cloud Monitoring exige abrir el enlace del primer
   mensaje; sin eso no entrega alertas. Es el único paso humano.
2. **Cloud SQL:** se documentó por qué se usó PostgreSQL en VM. Falta la respuesta del
   profesor si Cloud SQL era obligatorio.
3. **IDs del verificador:** la copia adaptada no simula nada; falta confirmar si el
   profesor acepta leer el ID numérico de GCP en la etiqueta de la página.
4. **Sin alta disponibilidad:** web y BD viven en `us-central1-a`. Las respuestas sí
   están en dos zonas. Es una decisión de costo, no un olvido.
5. **Sin respaldos:** no hay snapshots ni copias de la BD; el DDL y los datos de
   ejemplo se recrean solos.
6. **HTTP sin TLS:** el enunciado pide HTTP:80; un dominio con HTTPS requeriría
   certificado gestionado y cambiaría `app_url`/`balanceador_url`.
7. **Presupuesto:** creado un budget mensual de **245.000 COP** (≈ 70 USD al cambio
   del 9 de diciembre de 2026) para la cuenta `01ED63-77976E-E7DF2D`, filtrado por el
   proyecto, con umbrales 50 %, 90 % y 100 % (122.500 / 220.500 / 245.000 COP). La
   cuenta factura en pesos colombianos; las alertas llegan a los administradores de
   facturación (el correo del estudiante). Un budget **avisa, no corta** el servicio ni
   genera cobros. Si hay créditos de la prueba gratuita, se incluyen en el cálculo.

---

## Anexo. Equivalencias AWS → GCP

| Entrega 1 (AWS) | Entrega 2 (GCP) |
|---|---|
| VPC + subredes | VPC `nexacloud-vpc` + 3 subredes, sin VPC default |
| Security groups | reglas de firewall con etiquetas de red |
| EC2 Ubuntu | Compute Engine Ubuntu 24.04 (e2-small / e2-micro) |
| RDS PostgreSQL :9876 | PostgreSQL en VM privada :9876 (Cloud SQL no cambia el puerto) |
| S3 privado | Cloud Storage con `public_access_prevention=enforced` |
| Lambda | Cloud Run functions gen2 (Python 3.12) |
| API Gateway + API key | API Gateway de GCP + API key (`x-api-key`) |
| ALB ponderado | ALB externo global con URL map ponderado 2:1 |
| CloudWatch + SNS | Cloud Monitoring + canal de correo |
| IP elástica | IP estática global reservada antes del build |
| User data | startup scripts en `metadata`, idempotentes |
