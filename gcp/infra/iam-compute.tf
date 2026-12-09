resource "google_service_account" "web_sa" {
  account_id   = "nexacloud-web-sa"
  display_name = "Service Account de la VM web de la intranet"
}

resource "google_service_account" "respuesta_sa" {
  account_id   = "nexacloud-respuesta-sa"
  display_name = "Service Account de las VMs de respuesta del balanceador"
}

# La VM web lee dos secretos al arrancar: la contrasena de PostgreSQL y la API key.
resource "google_secret_manager_secret_iam_member" "web_sa_db_password" {
  secret_id = google_secret_manager_secret.db_password.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.web_sa.email}"
}

resource "google_secret_manager_secret_iam_member" "web_sa_api_key" {
  secret_id = google_secret_manager_secret.api_key.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.web_sa.email}"
}
