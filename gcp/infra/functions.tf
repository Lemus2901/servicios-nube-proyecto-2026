locals {
  bucket_fuentes = "${var.project_id}-sources"
}

resource "google_storage_bucket" "fuentes" {
  name                        = local.bucket_fuentes
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true

  labels = {
    app = "nexacloud"
  }

  soft_delete_policy {
    retention_duration_seconds = 0
  }
}

# ---------------------------------------------------------------- Empaquetado
data "archive_file" "imagenes" {
  type        = "zip"
  source_dir  = "${path.module}/../funciones/imagenes"
  output_path = "${path.module}/.build/imagenes.zip"
}

data "archive_file" "registro" {
  type        = "zip"
  source_dir  = "${path.module}/../funciones/registro"
  output_path = "${path.module}/.build/registro.zip"
}

data "archive_file" "error" {
  type        = "zip"
  source_dir  = "${path.module}/../funciones/error"
  output_path = "${path.module}/.build/error.zip"
}

resource "google_storage_bucket_object" "imagenes_zip" {
  name   = "imagenes-${data.archive_file.imagenes.output_md5}.zip"
  bucket = google_storage_bucket.fuentes.name
  source = data.archive_file.imagenes.output_path
}

resource "google_storage_bucket_object" "registro_zip" {
  name   = "registro-${data.archive_file.registro.output_md5}.zip"
  bucket = google_storage_bucket.fuentes.name
  source = data.archive_file.registro.output_path
}

resource "google_storage_bucket_object" "error_zip" {
  name   = "error-${data.archive_file.error.output_md5}.zip"
  bucket = google_storage_bucket.fuentes.name
  source = data.archive_file.error.output_path
}

# ------------------------------------------------------- Service accounts
resource "google_service_account" "fn_imagenes" {
  account_id   = "nexacloud-fn-imagenes"
  display_name = "SA de la funcion de imagenes"
}

resource "google_service_account" "fn_registro" {
  account_id   = "nexacloud-fn-registro"
  display_name = "SA de la funcion de registro"
}

resource "google_service_account" "fn_error" {
  account_id   = "nexacloud-fn-error"
  display_name = "SA de la funcion de error"
}

# Permisos mínimos por función
resource "google_storage_bucket_iam_member" "fn_imagenes_viewer" {
  bucket = google_storage_bucket.imagenes.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.fn_imagenes.email}"
}

# La SA se firma a sí misma las URLs V4 (signBlob vía IAM Credentials API)
resource "google_service_account_iam_member" "fn_imagenes_sign" {
  service_account_id = google_service_account.fn_imagenes.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "serviceAccount:${google_service_account.fn_imagenes.email}"
}

resource "google_storage_bucket_iam_member" "fn_error_viewer" {
  bucket = google_storage_bucket.error.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.fn_error.email}"
}

resource "google_secret_manager_secret_iam_member" "fn_registro_secret" {
  secret_id = google_secret_manager_secret.db_password.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.fn_registro.email}"
}

# ---------------------------------------------------------------- Funciones
resource "google_cloudfunctions2_function" "imagenes" {
  provider    = google-beta
  name        = "nexacloud-imagenes"
  location    = var.region
  description = "Galeria: lista el bucket privado y devuelve URLs firmadas V4"

  build_config {
    runtime     = "python312"
    entry_point = "imagenes"

    source {
      storage_source {
        bucket = google_storage_bucket.fuentes.name
        object = google_storage_bucket_object.imagenes_zip.name
      }
    }
  }

  service_config {
    max_instance_count    = 3
    available_memory      = "256M"
    timeout_seconds       = 60
    service_account_email = google_service_account.fn_imagenes.email
    ingress_settings      = "ALLOW_ALL"

    environment_variables = {
      BUCKET_IMAGENES    = google_storage_bucket.imagenes.name
      URL_EXPIRA_MINUTOS = "30"
    }
  }

  depends_on = [
    google_project_service.cloudfunctions,
    google_project_service.run,
    google_project_service.cloudbuild,
    google_project_service.artifactregistry,
    google_project_service.iamcredentials,
    google_storage_bucket_iam_member.fn_imagenes_viewer,
    google_service_account_iam_member.fn_imagenes_sign,
  ]
}

resource "google_cloudfunctions2_function" "registro" {
  provider    = google-beta
  name        = "nexacloud-registro"
  location    = var.region
  description = "Registro de empleados en PostgreSQL (puerto 9876, red privada)"

  build_config {
    runtime     = "python312"
    entry_point = "registro"

    source {
      storage_source {
        bucket = google_storage_bucket.fuentes.name
        object = google_storage_bucket_object.registro_zip.name
      }
    }
  }

  service_config {
    max_instance_count    = 3
    available_memory      = "256M"
    timeout_seconds       = 30
    service_account_email = google_service_account.fn_registro.email
    ingress_settings      = "ALLOW_ALL"

    # Direct VPC egress: la función sale por la subred privada de la BD
    direct_vpc_network_interface {
      network    = google_compute_network.vpc.id
      subnetwork = google_compute_subnetwork.private_a.id
    }
    direct_vpc_egress = "VPC_EGRESS_PRIVATE_RANGES_ONLY"

    environment_variables = {
      DB_HOST     = google_compute_instance.db_vm.network_interface[0].network_ip
      DB_PORT     = "9876"
      DB_USER     = "nexacloud"
      DB_DATABASE = "nexacloud"
    }

    secret_environment_variables {
      key        = "DB_PASSWORD"
      project_id = var.project_id
      secret     = google_secret_manager_secret.db_password.secret_id
      version    = "latest"
    }
  }

  depends_on = [
    google_project_service.cloudfunctions,
    google_project_service.run,
    google_project_service.cloudbuild,
    google_project_service.artifactregistry,
    google_project_service.iamcredentials,
    google_secret_manager_secret_iam_member.fn_registro_secret,
  ]
}

resource "google_cloudfunctions2_function" "error" {
  provider    = google-beta
  name        = "nexacloud-error"
  location    = var.region
  description = "Pagina de error estatica servida desde el bucket privado con HTTP 503"

  build_config {
    runtime     = "python312"
    entry_point = "error"

    source {
      storage_source {
        bucket = google_storage_bucket.fuentes.name
        object = google_storage_bucket_object.error_zip.name
      }
    }
  }

  service_config {
    max_instance_count    = 3
    available_memory      = "256M"
    timeout_seconds       = 30
    service_account_email = google_service_account.fn_error.email

    # Solo el balanceador externo puede invocarla. El trafico directo a
    # *.run.app desde internet queda bloqueado; el NEG serverless sigue
    # entrando como Cloud Load Balancing.
    ingress_settings = "ALLOW_INTERNAL_AND_GCLB"

    environment_variables = {
      BUCKET_ERROR = google_storage_bucket.error.name
      OBJETO_ERROR = "error.html"
    }
  }

  depends_on = [
    google_project_service.cloudfunctions,
    google_project_service.run,
    google_project_service.cloudbuild,
    google_project_service.artifactregistry,
    google_storage_bucket_iam_member.fn_error_viewer,
    google_storage_bucket_object.error_html,
  ]
}
