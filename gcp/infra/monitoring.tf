# Canal de correo y alerta de CPU de la VM web.
# El correo llega desde Cloud Monitoring; hay que confirmar la suscripcion
# con el enlace del primer mensaje de verificacion.

resource "google_monitoring_notification_channel" "email" {
  display_name = "NexaCloud - alertas por correo"
  type         = "email"

  labels = {
    email_address = var.alert_email
  }

  user_labels = {
    app = "nexacloud"
  }

  depends_on = [google_project_service.monitoring]
}

resource "google_monitoring_alert_policy" "cpu_web" {
  display_name = "NexaCloud - CPU alta en la VM web"
  combiner     = "OR"
  enabled      = true
  # WARNING: la app sigue disponible; es una senal para revisar, no una caida.
  severity = "WARNING"

  conditions {
    display_name = "CPU de nexacloud-web mayor que 70 % durante 1 minuto"

    condition_threshold {
      # Solo la VM web: el resto de instancias no dispara esta alerta.
      filter = join(" AND ", [
        "resource.type = \"gce_instance\"",
        "resource.labels.instance_id = \"${google_compute_instance.web.instance_id}\"",
        "metric.type = \"compute.googleapis.com/instance/cpu/utilization\"",
      ])

      comparison      = "COMPARISON_GT"
      threshold_value = 0.7
      duration        = "60s"

      trigger {
        count = 1
      }

      aggregations {
        alignment_period   = "60s"
        per_series_aligner = "ALIGN_MEAN"
      }
    }
  }

  # Si la condicion deja de cumplirse, la alerta se cierra sola.
  alert_strategy {
    auto_close = "1800s"
  }

  documentation {
    content   = <<-EOT
      La VM web de NexaCloud supero el 70 % de CPU durante 1 minuto.

      - Maquina: nexacloud-web (us-central1-a)
      - ID de instancia: $${resource.label.instance_id}
      - Zona: $${resource.label.zone}

      Revisar la pagina /administracion/estado de la intranet y, si corresponde,
      la prueba de carga.
    EOT
    mime_type = "text/markdown"
  }

  user_labels = {
    app = "nexacloud"
  }

  notification_channels = [google_monitoring_notification_channel.email.id]

  depends_on = [
    google_project_service.monitoring,
    google_compute_instance.web,
  ]
}
