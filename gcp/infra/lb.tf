# Balanceador de aplicacion externo global (HTTP:80) con reparto ponderado:
#   2/3 -> servidores de respuesta (dos VMs, una por zona)
#   1/3 -> funcion de error (serverless NEG)
#
# La intranet NO pasa por el balanceador: se publica directo en la VM web.

# Health check de las VMs de respuesta: GET / en el puerto 3000
resource "google_compute_health_check" "respuesta" {
  name                = "nexacloud-hc-respuesta"
  check_interval_sec  = 10
  timeout_sec         = 5
  healthy_threshold   = 2
  unhealthy_threshold = 3

  http_health_check {
    port         = 3000
    request_path = "/"
  }
}

resource "google_compute_backend_service" "respuesta" {
  name                  = "nexacloud-backend-respuesta"
  protocol              = "HTTP"
  port_name             = "http"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  timeout_sec           = 30

  health_checks = [google_compute_health_check.respuesta.id]

  backend {
    group           = google_compute_region_instance_group_manager.respuesta.instance_group
    balancing_mode  = "UTILIZATION"
    max_utilization = 0.8
  }
}

# Serverless NEG hacia la funcion de error (Cloud Run functions gen2)
resource "google_compute_region_network_endpoint_group" "error" {
  name                  = "nexacloud-error-neg"
  region                = var.region
  network_endpoint_type = "SERVERLESS"

  cloud_run {
    service = google_cloudfunctions2_function.error.name
  }
}

resource "google_compute_backend_service" "error" {
  name                  = "nexacloud-backend-error"
  protocol              = "HTTP"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  timeout_sec           = 30

  backend {
    group = google_compute_region_network_endpoint_group.error.id
  }
}

# El balanceador no puede firmar peticiones hacia Cloud Run: la funcion de error
# debe permitir invocaciones sin autenticar. Solo sirve una pagina estatica 503,
# no expone datos ni acepta parametros.
resource "google_cloud_run_service_iam_member" "error_public" {
  location = var.region
  service  = google_cloudfunctions2_function.error.name
  role     = "roles/run.invoker"
  member   = "allUsers"
}

# Reparto ponderado 2:1 en la ruta por defecto (sin default_service: la API no
# permite combinar defaultService con defaultRouteAction.weightedBackendServices)
resource "google_compute_url_map" "lb" {
  name = "nexacloud-lb"

  default_route_action {
    weighted_backend_services {
      backend_service = google_compute_backend_service.respuesta.id
      weight          = 2
    }
    weighted_backend_services {
      backend_service = google_compute_backend_service.error.id
      weight          = 1
    }
  }
}

resource "google_compute_target_http_proxy" "lb" {
  name    = "nexacloud-http-proxy"
  url_map = google_compute_url_map.lb.id
}

resource "google_compute_global_forwarding_rule" "lb" {
  name                  = "nexacloud-http"
  target                = google_compute_target_http_proxy.lb.id
  port_range            = "80"
  ip_address            = google_compute_global_address.lb_ip.address
  load_balancing_scheme = "EXTERNAL_MANAGED"
}
