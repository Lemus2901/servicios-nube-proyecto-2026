resource "google_compute_network" "vpc" {
  name                    = "nexacloud-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "public_a" {
  name                     = "public-a"
  ip_cidr_range            = "10.0.1.0/24"
  network                  = google_compute_network.vpc.id
  region                   = var.region
  private_ip_google_access = true
}

resource "google_compute_subnetwork" "public_b" {
  name                     = "public-b"
  ip_cidr_range            = "10.0.2.0/24"
  network                  = google_compute_network.vpc.id
  region                   = var.region
  private_ip_google_access = true
}

resource "google_compute_subnetwork" "private_a" {
  name                     = "private-a"
  ip_cidr_range            = "10.0.11.0/24"
  network                  = google_compute_network.vpc.id
  region                   = var.region
  private_ip_google_access = true
}

# Cloud Router y NAT para salida de la VM privada
resource "google_compute_router" "router" {
  name    = "nexacloud-router"
  network = google_compute_network.vpc.name
  region  = var.region
}

resource "google_compute_router_nat" "nat" {
  name                               = "nexacloud-nat"
  router                             = google_compute_router.router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}
