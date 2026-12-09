output "load_balancer_ip" {
  value       = google_compute_global_address.lb_ip.address
  description = "IP estática global para el Application Load Balancer"
}

output "db_private_ip" {
  value       = google_compute_instance.db_vm.network_interface[0].network_ip
  description = "IP privada de la VM de base de datos (para fases posteriores)"
}

output "bucket_imagenes" {
  value       = google_storage_bucket.imagenes.name
  description = "Bucket privado con las imágenes de la galería"
}

output "bucket_error" {
  value       = google_storage_bucket.error.name
  description = "Bucket privado con la página de error del balanceador"
}

output "region" {
  value       = var.region
  description = "Región de GCP usada por el proyecto"
}

output "api_imagenes_uri" {
  value       = google_cloudfunctions2_function.imagenes.service_config[0].uri
  description = "URL directa de la función de imágenes"
}

output "api_registro_uri" {
  value       = google_cloudfunctions2_function.registro.service_config[0].uri
  description = "URL directa de la función de registro"
}

output "api_error_uri" {
  value       = google_cloudfunctions2_function.error.service_config[0].uri
  description = "URL directa de la función de error"
}

output "bucket_fuentes" {
  value       = google_storage_bucket.fuentes.name
  description = "Bucket con el código empaquetado de las funciones"
}

output "api_gateway_url" {
  value       = "https://${google_api_gateway_gateway.nexacloud.default_hostname}"
  description = "URL base del API Gateway (requiere x-api-key)"
}

output "api_imagenes_url" {
  value       = "https://${google_api_gateway_gateway.nexacloud.default_hostname}/imagenes"
  description = "Endpoint GET de la galería en API Gateway"
}

output "api_registro_url" {
  value       = "https://${google_api_gateway_gateway.nexacloud.default_hostname}/empleados"
  description = "Endpoint POST de registro en API Gateway"
}

output "api_key" {
  value       = google_apikeys_key.nexacloud.key_string
  description = "API key de NexaCloud (no versionar)"
  sensitive   = true
}

output "app_url" {
  value       = "http://${google_compute_address.web.address}:3000"
  description = "URL publica de la intranet (app_url del verificador)"
}

output "web_ip" {
  value       = google_compute_address.web.address
  description = "IP publica estatica de la VM web"
}

output "respuesta_instance_group" {
  value       = google_compute_region_instance_group_manager.respuesta.instance_group
  description = "Instance group regional con las dos VMs de respuesta"
}

output "balanceador_url" {
  value       = "http://${google_compute_global_address.lb_ip.address}"
  description = "URL del balanceador (balanceador_url del verificador)"
}
