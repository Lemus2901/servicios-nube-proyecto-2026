variable "project_id" {}
variable "region" {}
variable "my_ip" {}

variable "company_name" {
  description = "Nombre de la empresa que muestra la intranet (COMPANY_NAME del .env)"
  type        = string
  default     = "NexaCloud"
}

variable "app_repo_url" {
  description = "Repositorio de la app Next.js que clona la VM web"
  type        = string
  default     = "https://github.com/vincent-restrepo/servicios-nube-proyecto-2026"
}

variable "app_commit" {
  description = "Commit exacto de la app que se compila (reproducible)"
  type        = string
  default     = "094ccc6f156d8be32532a066737473f467360fa5"
}

variable "db_allowed_subnets" {
  description = "Subredes (CIDR) autorizadas a conectarse a PostgreSQL en el puerto 9876. Alimenta pg_hba.conf. La regla de firewall es mas estricta: solo la SA de la VM web y la subred privada de las funciones."
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.11.0/24"]
}

variable "alert_email" {
  description = "Correo que recibe las alertas de Cloud Monitoring (no se versiona)"
  type        = string
}
