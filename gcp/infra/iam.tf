resource "google_service_account" "db_sa" {
  account_id   = "nexacloud-db-sa"
  display_name = "Service Account para la VM de Base de Datos"
}

resource "google_secret_manager_secret_iam_member" "db_sa_accessor" {
  secret_id = google_secret_manager_secret.db_password.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.db_sa.email}"
}
