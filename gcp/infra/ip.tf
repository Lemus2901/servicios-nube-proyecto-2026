resource "google_compute_global_address" "lb_ip" {
  name = "nexacloud-lb-ip"
}

# IP publica estatica de la VM web: la app se publica en http://IP:3000 y la
# direccion no cambia si la VM se recrea.
resource "google_compute_address" "web" {
  name   = "nexacloud-web-ip"
  region = var.region
}
