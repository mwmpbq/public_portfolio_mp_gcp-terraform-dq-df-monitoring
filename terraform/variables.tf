# terraform/variables.tf
variable "gcp_project_id" {
  description = "Die ID des Governance Hub Projekts"
  type        = string
  default     = "data-governance-hub"
}

variable "gcp_region" {
  description = "Standard Region für Ressourcen"
  type        = string
  default     = "europe-west3"
}

variable "dd_api_key_secret_id" {
  description = "Die ID des Secrets im Secret Manager für den Datadog API Key (z.B. projects/my-project/secrets/datadog-api-key)"
  type        = string
}

variable "region" {
  description = "Die primäre GCP-Region für Deployments wie Cloud Run."
  type        = string
  default     = "europe-west3"
}