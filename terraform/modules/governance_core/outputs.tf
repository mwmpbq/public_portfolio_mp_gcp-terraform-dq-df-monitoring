output "sa_email" {
  description = "Die E-Mail des erstellten Service Accounts"
  value       = google_service_account.obs_runner.email
}

output "dataset_id" {
  description = "Die ID des erstellten Datasets"
  value       = google_bigquery_dataset.obs_dataset.dataset_id
}

output "location" {
  description = "Die echte BigQuery Location des Log-Datasets (z.B. 'EU')"
  value       = google_bigquery_dataset.obs_dataset.location
}

output "region_for_dataplex" {
  description = "Die Single-Region für die Dataplex Control Plane (z.B. 'europe-west3')"
  
  # Logik:
  # 1. Schaue in der Map nach der BQ-Location.
  # 2. Wenn es einen Eintrag gibt, nutze ihn.
  # 3. Wenn nicht, nutze die BQ-Location direkt (da sie schon eine Single-Region ist).
  value = lookup(local.dataplex_control_plane_map, google_bigquery_dataset.obs_dataset.location, google_bigquery_dataset.obs_dataset.location)
}
output "datadog_feed_view_id" {
  value       = google_bigquery_table.local_feed_view.table_id
  description = "Der Name der lokalen Datadog-View"
}

output "project_id" {
  value       = var.governance_project_id
  description = "Die ID des Governance-Projekts"
}