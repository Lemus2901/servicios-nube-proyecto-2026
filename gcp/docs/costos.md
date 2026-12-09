# Estimación de costos — NexaCloud en Google Cloud

> **Esto es una estimación, no una cotización.** Los precios son de lista, en USD,
> para `us-central1`, consultados el **8 de diciembre de 2026** en la API de catálogo
> de facturación de Google Cloud y en las páginas oficiales. No incluyen impuestos,
> descuentos por compromiso ni créditos. La factura real puede variar por el tráfico,
> los redondeos y cambios de precio.

## Método

- 730 horas por mes (24×7) y 6 meses.
- Precios unitarios tomados de `cloudbilling.googleapis.com` (Compute Engine,
  Networking, Cloud Storage, Cloud Run, API Gateway, Secret Manager, Monitoring).
- Cada rubro se calcula como `cantidad × precio unitario`; la tabla muestra la fórmula.
- La columna **Tipo** distingue lo que se midió en el despliegue de lo que es una
  **estimación** de uso.

## Precios unitarios

| Concepto | Unidad | USD | Tipo | Fuente / nota |
|---|---|---|---|---|
| E2 vCPU | vCPU·h | 0,02181159 | precio de lista | SKU «E2 Instance Core running in Americas» |
| E2 RAM | GiB·h | 0,00292353 | precio de lista | SKU «E2 Instance Ram running in Americas» |
| Disco `pd-balanced` | GiB·mes | 0,10 | precio de lista | SKU «Balanced PD Capacity» |
| Disco `pd-standard` | GiB·mes | 0,04 | precio de lista | SKU «Standard PD Capacity» |
| IP externa estática **sin usar** | h | 0,01 | precio de lista | SKU «Static Ip Charge»; adjunta a una VM encendida no se cobra |
| Regla de reenvío del ALB global | h | 0,025 | precio de lista | SKU «Cloud Load Balancer Forwarding Rule Minimum Global» |
| Procesamiento del ALB (entrada) | GiB | 0,008 | precio de lista | «Global External Application Load Balancer Inbound Data Processing» (us-central1) |
| Cloud NAT, por VM | h | 0,0014 | precio de lista | «Networking Cloud Nat Gateway Uptime» |
| Procesamiento de Cloud NAT | GiB | 0,045 | precio de lista | «Networking Cloud Nat Data Processing» |
| Salida a internet (Américas) | GiB | 0,12 | precio de lista | Primeros 10.240 GiB/mes; Norteamérica→Norteamérica 0,105 |
| Cloud Storage Standard regional | GiB·mes | 0,020 | precio de lista | Primeros 5 GiB/mes gratis |
| Cloud Storage Class A | operación | 0,000005 | precio de lista | Primeras 5.000/mes gratis |
| Cloud Storage Class B | operación | 0,0000004 | precio de lista | Primeras 50.000/mes gratis |
| Cloud Run functions, solicitudes | solicitud | 0,0000004 | precio de lista | 2 M/mes gratis; equivale a 0,40 USD/M |
| Cloud Run functions, CPU | vCPU·s | 0,000024 | precio de lista | 180.000 vCPU·s/mes gratis |
| Cloud Run functions, memoria | GiB·s | 0,0000025 | precio de lista | 360.000 GiB·s/mes gratis |
| API Gateway | llamada | 0,000003 | precio de lista | 2 M/mes gratis; equivale a 3,00 USD/M |
| Secret Manager, versión activa | versión·mes | 0,06 | precio de lista | Primeras 6 gratis |
| Secret Manager, accesos | acceso | 0,000003 | precio de lista | Primeros 10.000/mes gratis |
| Cloud Monitoring | — | 0,00 | precio de lista | Métricas de sistema y alertas dentro del nivel gratuito (150 MiB/mes) |

## Supuestos de uso

| Supuesto | Valor | Tipo | Por qué |
|---|---|---|---|
| Horas por mes | 730 | fijo | 24×7 |
| VM web | 1 × e2-small (0,5 vCPU, 2 GiB), 20 GB `pd-balanced` | medido | `gcloud compute instances list` |
| VM base de datos | 1 × e2-micro (0,25 vCPU, 1 GiB), 10 GB `pd-standard` | medido | ídem |
| VMs de respuesta | 2 × e2-micro, 10 GB `pd-balanced` cada una | medido | MIG regional en dos zonas |
| Discos totales | 40 GB `pd-balanced` + 10 GB `pd-standard` | medido | ídem |
| Regla de reenvío | 1 global, HTTP:80 | medido | `nexacloud-http` |
| Cloud NAT | 1 VM asignada (la base) | medido | la BD no tiene IP pública; la web sí |
| Salida a internet | 7 GiB/mes | **estimación** | páginas de la app, imágenes firmadas y respuestas del balanceador |
| Procesamiento del ALB | 2,5 GiB/mes | **estimación** | 1/3 de las peticiones al balanceador |
| Procesamiento de NAT | 2 GiB/mes | **estimación** | `apt` de la BD y egreso mínimo |
| Llamadas a funciones / gateway | < 2 M/mes | **estimación** | muy por debajo del nivel gratuito |
| Almacenamiento | ~6 MB (10 imágenes + `error.html`) | medido | primeros 5 GiB gratis |
| Respaldos / HA | ninguno | decisión | el enunciado no los pide y encarecen |

## Costo mensual

| Componente | Fórmula | USD/mes | Tipo |
|---|---|---|---|
| VM web (e2-small) | 730 × (0,5 × 0,02181159 + 2 × 0,00292353) | 12,23 | medido |
| VM base de datos (e2-micro) | 730 × (0,25 × 0,02181159 + 1 × 0,00292353) | 6,11 | medido |
| 2 VMs de respuesta (e2-micro) | 2 × 6,11 | 12,23 | medido |
| Discos | 40 × 0,10 + 10 × 0,04 | 4,40 | medido |
| Regla de reenvío del ALB | 730 × 0,025 | 18,25 | medido |
| Procesamiento del ALB | 2,5 × 0,008 | 0,02 | estimación |
| Cloud NAT (1 VM) | 730 × 0,0014 | 1,02 | medido |
| Procesamiento de NAT | 2 × 0,045 | 0,09 | estimación |
| Salida a internet | 7 × 0,12 | 0,84 | estimación |
| Cloud Storage, funciones, API Gateway, Secret Manager, Monitoring | dentro del nivel gratuito | 0,00 | estimación |
| **Total** | suma exacta 55,197 | **55,20** | mezcla |

## Proyección a 6 meses

| Escenario | USD/mes | USD a 6 meses | Comentario |
|---|---|---|---|
| Base | 55,20 | 331,18 | el de las tablas anteriores |
| Nivel gratuito aplicable | 48,57 | 291,37 | descuenta 1 e2-micro, 10 GB `pd-standard` y 1 GiB de salida |
| Carga intensa | ≈ 73 | ≈ 438 | 150 GiB de salida y 10× funciones |
| Holgura +10 % | 60,72 | 364,30 | recomendada para imprevistos |

El nivel gratuito de Compute Engine cubre **una** e2-micro por mes; el proyecto tiene
tres (la base y las dos respuestas), así que solo se descuenta una. Los 331,18 USD
salen de la suma exacta de los rubros, no del mensual redondeado.

## Qué no incluye

- Impuestos, retenciones o cargos de la pasarela de pago.
- Soporte de Google Cloud (no contratado).
- Dominio, DNS o certificados TLS (el balanceador es HTTP:80).
- Respaldos, réplicas o alta disponibilidad (no desplegados).
- Tráfico muy superior al supuesto; cada GiB extra de salida cuesta 0,12 USD y cada
  GiB procesado por NAT 0,045 USD.
- Si se exigiera Cloud SQL, el costo sería otro y, además, no permitiría el puerto
  9876 de la app.

## Cómo contrastarlo con la calculadora oficial

1. Abre <https://cloud.google.com/products/calculator> y selecciona **us-central1**.
2. Agrega **Compute Engine**: 1 e2-small 24×7, 1 e2-micro 24×7 y 2 e2-micro 24×7;
   discos 20 + 10 + 10 GB `pd-balanced` y 10 GB `pd-standard`.
3. Agrega **Cloud Load Balancing**: 1 regla de reenvío global (HTTP) y 2,5 GiB de
   procesamiento de entrada.
4. Agrega **Cloud NAT**: 1 VM y 2 GiB procesados.
5. Agrega **Salida de red**: 7 GiB/mes desde América.
6. Deja Cloud Storage, Cloud Run functions, API Gateway, Secret Manager y Monitoring
   en el nivel gratuito (el uso estimado no lo supera).
7. Compara el total mensual con **55,20 USD**; la calculadora puede diferir por
   redondeos, impuestos o por el precio vigente del día de la consulta.

## Nota sobre el state

El state de Terraform contiene la contraseña de la base y la API key en claro; por eso
no se versiona ni se entrega. Esta estimación no necesita secretos: solo precios y
cantidades.
