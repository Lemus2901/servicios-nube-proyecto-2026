# NexaCloud en Google Cloud

Migración a Google Cloud de la intranet de la Entrega 1 (AWS), hecha **solo con
Terraform** y sin pasos manuales de despliegue. Proyecto `nexacloud-pxzu-2026`,
región `us-central1`.

| | |
|---|---|
| Intranet | <http://35.232.113.199:3000> |
| Balanceador (2:1) | <http://136.68.168.26> |
| API Gateway | `https://nexacloud-gateway-5nsut2ds.uc.gateway.dev` (`x-api-key`) |
| Informe técnico | [`docs/informe-gcp.md`](docs/informe-gcp.md) |
| Decisiones por fase | [`docs/decisiones.md`](docs/decisiones.md) |
| Verificación | [`docs/verificacion-gcp.txt`](docs/verificacion-gcp.txt) |

## Estructura

```
infra/              Terraform: red, firewall, BD, storage, funciones, gateway,
                    servidores, balanceador, monitoreo y salidas
funciones/          Código de las tres Cloud Run functions (Python 3.12)
verificador-gcp/    Copia adaptada del verificador (el original no se modifica)
docs/               Enunciado, informe, decisiones y resultados
app/                Intranet Next.js (no se modifica; ignorada por git)
imagenes/           Imágenes corporativas para el bucket (ignoradas por git)
```

## Despliegue

Requisitos: `gcloud` autenticado con ADC (`gcloud auth application-default login`),
Terraform 1.6 o superior y permisos de propietario en el proyecto.

```bash
cd infra
cp terraform.tfvars.example terraform.tfvars   # y completa tus datos
terraform init
terraform plan
terraform apply
```

`terraform.tfvars` (ignorado por git) necesita:

```hcl
project_id  = "nexacloud-pxzu-2026"
region      = "us-central1"
my_ip       = "203.0.113.10/32"   # tu IP para SSH
alert_email = "tu-correo@ejemplo.com"
```

La IP del balanceador ya está reservada; `LOAD_BALANCER_URL` se inyecta en
`npm run build`, por eso no se puede cambiar después sin reconstruir la VM web.

## Verificación

```bash
# Genera app/verificador/config.json (permisos 600: contiene la API key)
infra/scripts/generar-config-verificador.sh

python3 verificador-gcp/verificar_gcp_local.py \
  --config app/verificador/config.json --validar

python3 verificador-gcp/verificar_gcp_local.py \
  --config app/verificador/config.json --muestras 120
```

Resultado actual: **75 / 75**. El verificador original del profesor
(`app/verificador/verificar.py`) no se modificó; la copia adaptada solo lee el ID
numérico de GCP y consulta los buckets en `storage.googleapis.com`, como se explica
en [`verificador-gcp/README.md`](verificador-gcp/README.md).

## Costos

**55,20 USD/mes** y **331,18 USD a 6 meses** (precios de lista del 8 de diciembre de
2026, sin impuestos ni nivel gratuito). El desglose, los supuestos y los escenarios
están en el [informe](docs/informe-gcp.md#7-estimación-de-costos-a-6-meses).

Para apagar todo:

```bash
cd infra && terraform destroy
```

## Seguridad

- Sin secretos en el repositorio: contraseña de la BD y API key en Secret Manager;
  `terraform.tfvars` y `app/verificador/config.json` están ignorados por git.
- ADC, sin llaves JSON.
- SSH solo desde `my_ip/32` o por IAP (`35.235.240.0/20`).
- Buckets con `public_access_prevention=enforced`; las imágenes se sirven con URLs
  firmadas V4.
- Las funciones de la API son privadas; solo la de error es pública porque el
  balanceador no puede firmar peticiones (ver decisiones).
