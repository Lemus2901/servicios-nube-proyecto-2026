terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.50"
    }
    # Solo para google_cloudfunctions2_function con Direct VPC egress
    # (direct_vpc_network_interface), disponible a partir de la 7.x.
    # Se mantiene `google` en 6.x para no tocar los recursos ya desplegados.
    google-beta = {
      source  = "hashicorp/google-beta"
      version = "~> 7.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region

  # apikeys.googleapis.com exige un proyecto de cuota explícito; con ADC de
  # usuario no viene configurado por defecto.
  user_project_override = true
  billing_project       = var.project_id
}

provider "google-beta" {
  project = var.project_id
  region  = var.region
}
