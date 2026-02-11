# Scheduled Query Resource
resource "google_bigquery_data_transfer_config" "freshness_check" {
  # UPDATE: Naming Convention nach Doku
  # Format: [Typ] [Project]: [Dataset] [Table]
  display_name = "[Freshness] ${var.target_project}: ${var.target_dataset} ${var.target_table}"
  
  # KORREKTUR: Explizit das Projekt setzen, in dem der Job erstellt wird
  project = var.governance_project_id

  location = var.region
  
  data_source_id = "scheduled_query"
  schedule       = var.schedule
  
  destination_dataset_id = "" 
  service_account_name   = var.service_account_email

  params = {
    query = templatefile(
      "${path.module}/templates/freshness_${lower(var.freshness_type)}.sql.tftpl",
      {
        target_project        = var.target_project
        target_dataset        = var.target_dataset
        target_table          = var.target_table
        governance_project_id = var.governance_project_id
        governance_dataset_id = var.governance_dataset_id
        content_check_column  = var.content_check_column
        freshness_threshold   = var.freshness_threshold
        tier                  = var.tier
        owner                 = var.owner
        partition_column      = var.partition_column
        timestamp_column      = var.timestamp_column
        source_timezone       = var.source_timezone
        slo_hour              = var.slo_hour
        # Active Window (optional) - für Streaming-Tabellen mit reduziertem Datenvolumen nachts
        active_window_start_hour = var.active_window_start_hour
        active_window_end_hour   = var.active_window_end_hour
        active_window_timezone   = var.active_window_timezone
      }
    )
  }
}