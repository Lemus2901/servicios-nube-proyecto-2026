locals {
  bucket_imagenes = "${var.project_id}-images"
  bucket_error    = "${var.project_id}-error"

  imagenes_dir = var.imagenes_dir != "" ? var.imagenes_dir : "${path.module}/../imagenes"

  # Solo archivos de imagen de primer nivel en el directorio de imágenes
  imagenes = try([
    for f in fileset(local.imagenes_dir, "*") : f
    if can(regex("\\.(jpg|jpeg|png|gif|webp|svg)$", lower(f)))
  ], [])

  mime_types = {
    jpg  = "image/jpeg"
    jpeg = "image/jpeg"
    png  = "image/png"
    gif  = "image/gif"
    webp = "image/webp"
    svg  = "image/svg+xml"
  }
}

resource "google_storage_bucket" "imagenes" {
  name                        = local.bucket_imagenes
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true

  labels = {
    app = "nexacloud"
  }

  versioning {
    enabled = false
  }

  # El soft delete (7 dias por defecto) retiene objetos borrados y se factura.
  soft_delete_policy {
    retention_duration_seconds = 0
  }
}

resource "google_storage_bucket" "error" {
  name                        = local.bucket_error
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true

  labels = {
    app = "nexacloud"
  }

  versioning {
    enabled = false
  }

  soft_delete_policy {
    retention_duration_seconds = 0
  }
}

# Página de error propia que servirá la función de la fase 5 con HTTP 503 real
resource "google_storage_bucket_object" "error_html" {
  name         = "error.html"
  bucket       = google_storage_bucket.error.name
  source       = "${path.module}/assets/error.html"
  content_type = "text/html; charset=utf-8"
}

# Imágenes corporativas de la galería
resource "google_storage_bucket_object" "imagenes" {
  for_each = toset(local.imagenes)

  name          = each.value
  bucket        = google_storage_bucket.imagenes.name
  source        = "${local.imagenes_dir}/${each.value}"
  content_type  = lookup(local.mime_types, lower(reverse(split(".", each.value))[0]), "application/octet-stream")
  cache_control = "public, max-age=3600"
}
