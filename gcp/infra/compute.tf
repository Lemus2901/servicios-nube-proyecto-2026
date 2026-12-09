resource "google_compute_instance" "web" {
  name         = "nexacloud-web"
  machine_type = "e2-small"
  zone         = "${var.region}-a"

  tags = ["web", "ssh-access", "ssh-iap"]

  labels = {
    app = "nexacloud"
  }

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = 20
      type  = "pd-balanced"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.public_a.id

    access_config {
      nat_ip = google_compute_address.web.address
    }
  }

  service_account {
    email  = google_service_account.web_sa.email
    scopes = ["cloud-platform"]
  }

  # Node 20, stress, clonado de la app, .env con secretos de Secret Manager,
  # npm run build (LOAD_BALANCER_URL ya conocido) y servicio systemd.
  # No hay pasos manuales ni credenciales en el script.
  metadata = {
    startup-script = templatefile("${path.module}/scripts/web-init.sh.tpl", {
      company_name     = var.company_name
      app_repo_url     = var.app_repo_url
      app_commit       = var.app_commit
      db_host          = google_compute_instance.db_vm.network_interface[0].network_ip
      api_imagenes_url = "https://${google_api_gateway_gateway.nexacloud.default_hostname}/imagenes"
      api_registro_url = "https://${google_api_gateway_gateway.nexacloud.default_hostname}/empleados"
      lb_url           = "http://${google_compute_global_address.lb_ip.address}"
    })
  }

  depends_on = [
    google_project_service.compute,
    google_secret_manager_secret_version.db_password_v1,
    google_secret_manager_secret_version.api_key_v1,
    google_secret_manager_secret_iam_member.web_sa_db_password,
    google_secret_manager_secret_iam_member.web_sa_api_key,
  ]
}

# --------------------------------------------------------- Servidores de respuesta

resource "google_compute_instance_template" "respuesta" {
  name_prefix  = "nexacloud-respuesta-"
  machine_type = "e2-micro"

  tags = ["respuesta", "ssh-iap"]

  labels = {
    app = "nexacloud"
  }

  disk {
    source_image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
    auto_delete  = true
    boot         = true
    disk_size_gb = 10
    disk_type    = "pd-balanced"
  }

  network_interface {
    subnetwork = google_compute_subnetwork.public_a.id
    # Sin IP publica: solo la alcanza el balanceador y los health checks.
  }

  service_account {
    email  = google_service_account.respuesta_sa.email
    scopes = ["cloud-platform"]
  }

  # Pagina HTML propia con el ID real de la instancia, nombre y zona.
  metadata = {
    startup-script = file("${path.module}/scripts/respuesta-init.sh")
  }

  lifecycle {
    create_before_destroy = true
  }
}

# Grupo regional: una instancia en cada zona (us-central1-a y us-central1-b),
# ambas dentro del mismo backend del balanceador.
resource "google_compute_region_instance_group_manager" "respuesta" {
  name               = "nexacloud-respuesta"
  region             = var.region
  base_instance_name = "nexacloud-respuesta"
  target_size        = 2

  distribution_policy_zones = ["${var.region}-a", "${var.region}-b"]

  version {
    instance_template = google_compute_instance_template.respuesta.id
  }

  named_port {
    name = "http"
    port = 3000
  }

  depends_on = [google_project_service.compute]
}
