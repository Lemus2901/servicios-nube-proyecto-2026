resource "google_compute_firewall" "allow_ssh" {
  name    = "allow-ssh"
  network = google_compute_network.vpc.name

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = [var.my_ip]
  target_tags   = ["ssh-access"]
}

# Permitir SSH vía IAP a las instancias etiquetadas con 'ssh-iap'
resource "google_compute_firewall" "allow_ssh_iap" {
  name    = "allow-ssh-iap"
  network = google_compute_network.vpc.name

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["ssh-iap"]
}

# Acceso a PostgreSQL (9876) desde la funcion de registro: Direct VPC egress en
# private-a. La subred public-b ya no se incluye (las VMs de respuesta no usan
# la base) y public-a no se abre entera: para la VM web hay una regla aparte
# basada en su service account.
resource "google_compute_firewall" "allow_db" {
  name    = "allow-db"
  network = google_compute_network.vpc.name

  allow {
    protocol = "tcp"
    ports    = ["9876"]
  }

  source_ranges = [google_compute_subnetwork.private_a.ip_cidr_range]
  target_tags   = ["db"]
}

# Solo la VM web (por su service account, no por IP ni por etiqueta) puede
# llegar al 9876 desde la subred publica. El trafico a la base desde las VMs de
# respuesta o desde cualquier otra instancia de public-a queda denegado.
resource "google_compute_firewall" "allow_db_web" {
  name    = "allow-db-web"
  network = google_compute_network.vpc.name

  allow {
    protocol = "tcp"
    ports    = ["9876"]
  }

  source_service_accounts = [google_service_account.web_sa.email]
  target_service_accounts = [google_service_account.db_sa.email]
}

# La intranet se publica directamente en el puerto 3000 de la VM web.
# El verificador la consulta desde internet (app_url), igual que en la
# Entrega 1 con la EC2. El balanceador no sirve la app: solo las respuestas
# y la pagina de error (fase 8).
resource "google_compute_firewall" "allow_web" {
  name    = "allow-web"
  network = google_compute_network.vpc.name

  allow {
    protocol = "tcp"
    ports    = ["3000"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["web"]
}


# Solo el balanceador y los health checks de Google pueden llegar al puerto 3000
# de las VMs de respuesta. 130.211.0.0/22 y 35.191.0.0/16 son los rangos
# oficiales de los balanceadores y de los health checks.
resource "google_compute_firewall" "allow_respuesta_lb" {
  name    = "allow-respuesta-lb"
  network = google_compute_network.vpc.name

  allow {
    protocol = "tcp"
    ports    = ["3000"]
  }

  source_ranges = ["130.211.0.0/22", "35.191.0.0/16"]
  target_tags   = ["respuesta"]
}
