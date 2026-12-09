locals {
  openapi_spec = templatefile("${path.module}/openapi.yaml.tpl", {
    uri_imagenes = google_cloudfunctions2_function.imagenes.service_config[0].uri
    uri_registro = google_cloudfunctions2_function.registro.service_config[0].uri
  })

  # El id de configuración cambia con el spec, para que API Gateway cree una
  # configuración nueva en lugar de intentar mutar una ya publicada.
  api_config_id = "nexacloud-cfg-${substr(sha256(local.openapi_spec), 0, 8)}"
}

# Service account que usa el gateway para invocar las funciones (ID token)
resource "google_service_account" "gateway" {
  account_id   = "nexacloud-gateway-sa"
  display_name = "SA del API Gateway"
}

resource "google_cloud_run_service_iam_member" "gateway_invoker_imagenes" {
  location = var.region
  service  = google_cloudfunctions2_function.imagenes.name
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.gateway.email}"
}

resource "google_cloud_run_service_iam_member" "gateway_invoker_registro" {
  location = var.region
  service  = google_cloudfunctions2_function.registro.name
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.gateway.email}"
}

resource "google_api_gateway_api" "nexacloud" {
  provider   = google-beta
  api_id     = "nexacloud-api"
  project    = var.project_id
  depends_on = [google_project_service.apigateway]
}

resource "google_api_gateway_api_config" "nexacloud" {
  provider      = google-beta
  api           = google_api_gateway_api.nexacloud.api_id
  api_config_id = local.api_config_id
  project       = var.project_id

  openapi_documents {
    document {
      path     = "openapi.yaml"
      contents = base64encode(local.openapi_spec)
    }
  }

  gateway_config {
    backend_config {
      google_service_account = google_service_account.gateway.email
    }
  }

  depends_on = [
    google_cloud_run_service_iam_member.gateway_invoker_imagenes,
    google_cloud_run_service_iam_member.gateway_invoker_registro,
  ]
}

resource "google_api_gateway_gateway" "nexacloud" {
  provider   = google-beta
  api_config = google_api_gateway_api_config.nexacloud.id
  gateway_id = "nexacloud-gateway"
  project    = var.project_id
  region     = var.region
}

resource "google_apikeys_key" "nexacloud" {
  project      = var.project_id
  name         = "nexacloud-api-key"
  display_name = "NexaCloud API key"

  restrictions {
    api_targets {
      service = google_api_gateway_api.nexacloud.managed_service
    }
  }

  depends_on = [google_project_service.apikeys]
}

# API Gateway no habilita por sí mismo el servicio gestionado que crea; sin
# esto las peticiones fallan con 403 "... is not enabled for the project".
resource "google_project_service" "api_managed" {
  project            = var.project_id
  service            = google_api_gateway_api.nexacloud.managed_service
  disable_on_destroy = false

  depends_on = [google_api_gateway_api.nexacloud]
}
