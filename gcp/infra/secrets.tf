resource "random_password" "db_password" {
  length  = 24
  special = false
}

resource "google_secret_manager_secret" "db_password" {
  secret_id = "nexacloud-db-password"

  replication {
    auto {}
  }

  depends_on = [google_project_service.secretmanager]
}

resource "google_secret_manager_secret_version" "db_password_v1" {
  secret      = google_secret_manager_secret.db_password.id
  secret_data = random_password.db_password.result
}

# La API key de API Gateway se guarda en Secret Manager para que la VM web la
# lea al arrancar sin quedar escrita en el metadato de la instancia.
resource "google_secret_manager_secret" "api_key" {
  secret_id = "nexacloud-api-key"

  replication {
    auto {}
  }

  depends_on = [google_project_service.secretmanager]
}

resource "google_secret_manager_secret_version" "api_key_v1" {
  secret      = google_secret_manager_secret.api_key.id
  secret_data = google_apikeys_key.nexacloud.key_string
}
