# terraform/modules/observability_agent/iam.tf

# 1. Die Identität: Ein dedizierter Service Account für den Agenten
resource "google_service_account" "agent" {
  account_id   = "sa-${var.service_name}"
  display_name = "Datadog Agent Service Account (${var.service_name})"
  description  = "Identität für den Datadog Agent Container. Darf BigQuery lesen und Metriken senden."
}

# 2. Berechtigung: BigQuery Daten LESEN (auf Projekt-Ebene)
# Nötig, um die View `datadog_feed` abzufragen
resource "google_project_iam_member" "bq_reader" {
  project = var.project_id
  role    = "roles/bigquery.dataViewer"
  member  = "serviceAccount:${google_service_account.agent.email}"
}

# 3. Berechtigung: BigQuery Jobs AUSFÜHREN
# Nötig, um überhaupt SQL-Queries im Projekt starten zu dürfen
resource "google_project_iam_member" "bq_job_user" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.agent.email}"
}

# 4. Berechtigung: Secret Manager LESEN
# Nötig, um den Datadog API Key zur Laufzeit sicher zu holen
resource "google_secret_manager_secret_iam_member" "secret_access" {
  secret_id = var.dd_api_key_secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.agent.email}"
}

# 5. Berechtigung: BigQuery Daten SCHREIBEN auf Monitoring Dataset
# Nötig, um die Watermark-Tabelle zu aktualisieren (State Tracking)
resource "google_bigquery_dataset_iam_member" "watermark_writer" {
  project    = var.project_id
  dataset_id = var.watermark_dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:${google_service_account.agent.email}"
}