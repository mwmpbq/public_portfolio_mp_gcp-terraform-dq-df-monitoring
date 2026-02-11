# terraform/modules/observability_agent/main.tf

# 1. Docker Repository (falls noch nicht vorhanden)
resource "google_artifact_registry_repository" "agent_repo" {
  project       = var.project_id
  location      = var.region
  repository_id = "observability-agents" # Name des Repositories
  description   = "Docker Repository for monitoring agents"
  format        = "DOCKER"
}

# 2. Zentrales Monitoring Dataset für Watermarks
resource "google_bigquery_dataset" "monitoring" {
  project       = var.project_id
  dataset_id    = var.watermark_dataset_id
  friendly_name = "Observability Monitoring"
  description   = "Zentrale Tabellen für das Monitoring-System (Watermarks, Aggregationen)"
  location      = "EU"
}

# 3. Watermark-Tabelle für Datadog Feed State Tracking
resource "google_bigquery_table" "datadog_watermarks" {
  project             = var.project_id
  dataset_id          = google_bigquery_dataset.monitoring.dataset_id
  table_id            = "datadog_watermarks"
  deletion_protection = false

  schema = jsonencode([
    {
      name        = "view_fqdn"
      type        = "STRING"
      mode        = "REQUIRED"
      description = "Fully qualified name of the monitored view (project.dataset.view)"
    },
    {
      name        = "last_processed_timestamp"
      type        = "TIMESTAMP"
      mode        = "REQUIRED"
      description = "Timestamp of the last successfully processed metric"
    },
    {
      name        = "updated_at"
      type        = "TIMESTAMP"
      mode        = "NULLABLE"
      description = "When this watermark was last updated"
    }
  ])
}

# 4. Der Cloud Run Service, der den Datadog Feed ausführt
# ARCHITEKTUR v2: Schlanker Python-Container mit HTTP API (kein Datadog Agent mehr)
resource "google_cloud_run_v2_service" "agent" {
  name     = var.service_name
  location = var.region
  project  = var.project_id

  # Kein öffentlicher Zugriff nötig
  ingress = "INGRESS_TRAFFIC_INTERNAL_ONLY"

  template {
    # Der Service nutzt die Identität, die wir in iam.tf erstellt haben
    service_account = google_service_account.agent.email
    
    # Always-on: Genau eine Instanz läuft dauerhaft
    scaling {
      min_instance_count = 1
      max_instance_count = 1
    }

    containers {
      # Neues schlankes Image ohne Datadog Agent
      image = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.agent_repo.name}/datadog-feed:latest"

      # Health-Port für Cloud Run Probes
      ports {
        container_port = 8080
      }
      
      # Datadog API Konfiguration
      env {
        name  = "DD_SITE"
        value = "datadoghq.eu"
      }
      env {
        name = "DD_API_KEY"
        value_source {
          secret_key_ref {
            secret  = var.dd_api_key_secret_id
            version = "latest"
          }
        }
      }
      
      # View-Konfiguration (welche Views abgefragt werden)
      env {
        name  = "MONITORED_VIEWS_CONFIG"
        value = var.monitored_views_json
      }
      
      # Watermark-Tabelle für State Tracking
      env {
        name  = "WATERMARK_TABLE"
        value = "${var.project_id}.${google_bigquery_dataset.monitoring.dataset_id}.${google_bigquery_table.datadog_watermarks.table_id}"
      }
      
      # Poll-Intervall (Default: 300s = 5 Minuten)
      env {
        name  = "POLL_INTERVAL"
        value = tostring(var.poll_interval_seconds)
      }
      
      # Health-Server Port
      env {
        name  = "HEALTH_PORT"
        value = "8080"
      }

      # Startup Probe: Warten bis der Health-Server bereit ist
      startup_probe {
        initial_delay_seconds = 5
        period_seconds        = 5
        failure_threshold     = 12
        timeout_seconds       = 3
        
        http_get {
          path = "/health"
          port = 8080
        }
      }
      
      # Liveness Probe: Prüfen ob der Service noch läuft
      liveness_probe {
        period_seconds    = 30
        timeout_seconds   = 3
        failure_threshold = 3
        
        http_get {
          path = "/health"
          port = 8080
        }
      }

      # Ressourcen
      # HINWEIS: Cloud Run mit cpu_idle=false erfordert min. 1 vCPU + 512Mi
      resources {
        cpu_idle = false
        limits = {
          "cpu"    = "1000m"  # Min 1 vCPU für cpu_idle=false
          "memory" = "512Mi"  # Min 512Mi für cpu_idle=false
        }
      }
    }
  }
}