# Verificador local adaptado a GCP

`verificar_gcp_local.py` es una **copia** de `app/verificador/verificar.py`
(Entrega 1, AWS). El original **no se modifica**: sigue siendo el que usa el
profesor. Esta copia sirve para comprobar el despliegue en Google Cloud sin
simular nada.

## Los tres únicos cambios

1. **IDs de instancia.** En GCP el ID es numérico; en AWS tenía la forma
   `i-0123abcd`. Las páginas de respuesta publican el ID real en
   `<meta name="nexacloud-instance-id" content="...">` y esta copia lo lee.
   Si la página no trae esa etiqueta, se usa la expresión regular original de
   EC2.
2. **Privacidad de los buckets.** Se consulta
   `https://storage.googleapis.com/<bucket>` en lugar de
   `https://<bucket>.s3.amazonaws.com`. El criterio es el mismo: un bucket
   privado responde **403** al listado anónimo.
3. **Cabecera del archivo**, que explica lo anterior.

No se toca ninguna puntuación, ningún umbral ni ninguna comprobación. Las
secciones `--aws` (CloudWatch, SNS, security groups, RDS) siguen siendo de la
Entrega 1 y en GCP se omiten solas.

## Uso

```bash
# Con el config.json del proyecto (o uno propio)
python3 verificador-gcp/verificar_gcp_local.py \
  --config app/verificador/config.json

# Solo una sección
python3 verificador-gcp/verificar_gcp_local.py \
  --config app/verificador/config.json --seccion balanceador --muestras 120
```

## Resultado de la última ejecución (GCP)

```
Puntaje automático: 75 / 75
```
