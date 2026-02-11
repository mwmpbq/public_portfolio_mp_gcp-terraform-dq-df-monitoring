# terraform/modules/observability_agent/variables.tf

variable "project_id" {
  description = "Die GCP Projekt-ID, in der der Agent deployed wird."
  type        = string
}

variable "region" {
  description = "Die GCP Region (z.B. europe-west1)."
  type        = string
}

variable "dd_api_key_secret_id" {
  description = "Der Name (ID) des Secrets im Secret Manager, das den Datadog API Key enthält."
  type        = string
}

variable "service_name" {
  description = "Basis-Name für den Cloud Run Service und den Service Account."
  type        = string
  default     = "gov-bq-datadog"
}
variable "monitored_views_json" {
  description = "JSON-Liste aller zu überwachenden BigQuery Views (Project, Dataset, Table)."
  type        = string
}

variable "watermark_dataset_id" {
  description = "Das Dataset, in dem die Watermark-Tabelle erstellt wird (zentral im Governance Hub)."
  type        = string
  default     = "obs_4_monitoring"
}

variable "poll_interval_seconds" {
  description = "Intervall in Sekunden zwischen den Datadog-Pushes."
  type        = number
  default     = 300
}