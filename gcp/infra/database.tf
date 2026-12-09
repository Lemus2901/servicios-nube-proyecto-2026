resource "google_compute_instance" "db_vm" {
  name         = "nexacloud-db"
  machine_type = "e2-micro"
  zone         = "${var.region}-a"

  tags = ["db", "ssh-iap"]

  labels = {
    app = "nexacloud"
  }

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = 10
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.private_a.id
    # Sin access_config: la VM no tiene IP publica
  }

  service_account {
    email  = google_service_account.db_sa.email
    scopes = ["cloud-platform"]
  }

  # El script se ejecuta en la VM y lee la contrasena desde Secret Manager.
  # No contiene credenciales: ver scripts/db-init.sh.tpl
  # Se declara via metadata (no metadata_startup_script) porque ese atributo es
  # ForceNew y recrearia la VM en cada cambio del script.
  metadata = {
    startup-script = templatefile("${path.module}/scripts/db-init.sh.tpl", {
      ddl_sql = file("${path.module}/../app/database/ddl-empleado.sql")
      hba_rules = join("\n", [
        for cidr in var.db_allowed_subnets :
        "add_hba \"host    $DB_NAME    $DB_USER    ${cidr}    scram-sha-256\""
      ])
    })
  }

  depends_on = [
    google_project_service.compute,
    google_secret_manager_secret_version.db_password_v1,
    google_secret_manager_secret_iam_member.db_sa_accessor,
  ]
}
