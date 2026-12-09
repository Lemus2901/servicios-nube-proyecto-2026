variable "imagenes_dir" {
  description = "Directorio local con las imágenes corporativas a subir al bucket. Vacío = ./imagenes en la raíz del repositorio."
  type        = string
  default     = ""
}
