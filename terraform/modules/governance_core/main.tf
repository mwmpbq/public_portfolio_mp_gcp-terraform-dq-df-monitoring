locals {
  # Übersetzungstabelle: BigQuery Multi-Region -> Dataplex Single-Region
  dataplex_control_plane_map = {
    "EU" = "europe-west3" # Frankfurt
    "US" = "us-central1" # Iowa
  }
}

# Wir brauchen die Projekt-Nummer (z.B. 123456789), nicht nur die ID (my-project),
# um die E-Mail des Dataplex Service Agents zu konstruieren.
data "google_project" "governance_hub" {
  project_id = var.governance_project_id
}

# 1. Der Service Account (Der "Runner")
resource "google_service_account" "obs_runner" {
  project      = var.governance_project_id
  # Wir nutzen die volle Projekt-ID.
  # ACHTUNG: GCP erlaubt max 30 Zeichen für SAs.
  # Falls Ihre Projekt-IDs sehr lang sind, müssten wir hier kürzen.
  account_id   = "sa-obs-${var.source_project_id}"
  display_name = "Observability Runner für ${var.source_project_id}"
  description  = "Führt DQ und Freshness Checks aus."
  
  # HINWEIS: Service Accounts dürfen gelöscht werden (kein prevent_destroy)
}

# 2. Das Dataset (Der "Speicher" für Logs)
resource "google_bigquery_dataset" "obs_dataset" {
  project       = var.governance_project_id
  
  # NEUE LOGIK: Wenn Suffix da ist, hänge ihn an.
  # aus 'kartenliebe-data-hub' und 'eu' wird 'obs_1_kartenliebe_data_hub_eu'
  dataset_id    = "obs_1_${replace(var.source_project_id, "-", "_")}_${replace(lower(var.location_suffix), "-", "_")}"
  
  friendly_name = "Observability Logs: ${var.source_project_id} [${var.location_override}]"
  description   = "Enthält Logs und Ergebnisse für ${var.source_project_id} aus der Location ${var.location_override}"
  
  # Wir nutzen jetzt den explizit übergebenen Override
  location      = var.location_override
  
  # WICHTIG: Datasets sollen für die Historie bestehen bleiben und dürfen niemals gelöscht werden
  lifecycle {
    prevent_destroy = true
  }
}

# 3. Die zentrale Freshness-Log-Tabelle
resource "google_bigquery_table" "freshness_logs" {
  dataset_id = google_bigquery_dataset.obs_dataset.dataset_id
  project    = var.governance_project_id
  table_id   = "freshness_results"

  # Tabelle darf gelöscht werden (deletion_protection = false)
  deletion_protection = false

  # Partitionierung nach Tag
  time_partitioning {
    type  = "DAY"
    field = "scan_timestamp"
  }

  # Clustering EXAKT nach Vorgabe: Erst Zeit, dann Tabelle
  clustering = ["scan_timestamp", "monitored_table_id"]

  # Das Schema als JSON-String (Hier war der Fehler)
  schema = <<EOF
[
  { "name": "monitored_project_id", "type": "STRING", "mode": "REQUIRED" },
  { "name": "monitored_dataset_id", "type": "STRING", "mode": "REQUIRED" },
  { "name": "monitored_table_id",   "type": "STRING", "mode": "REQUIRED" },
  { "name": "tier",                 "type": "INTEGER" },
  { "name": "owner",                "type": "STRING" },
  { "name": "check_method",         "type": "STRING", "mode": "REQUIRED" },
  { "name": "watermark_column_name","type": "STRING" },
  { "name": "scan_timestamp",       "type": "TIMESTAMP", "mode": "REQUIRED" },
  { "name": "data_watermark_timestamp", "type": "TIMESTAMP" },
  { "name": "latency_seconds",      "type": "INTEGER" },
  { "name": "effective_threshold_seconds", "type": "INTEGER" },
  { "name": "is_breach",            "type": "BOOLEAN" }
]
EOF
}

# 4. Die zentrale DQ-Results-Tabelle (Dataplex schreibt hier rein)
resource "google_bigquery_table" "dq_results" {
  dataset_id = google_bigquery_dataset.obs_dataset.dataset_id
  project    = var.governance_project_id
  table_id   = "dq_results"

  # Tabelle darf gelöscht werden (deletion_protection = false)
  deletion_protection = false

  # Partitionierung nach Tag
  time_partitioning {
    type  = "DAY"
    field = "job_start_time"
  }

  # Clustering nach Tabellen-Identifikation (innerhalb von STRUCT)
  clustering = ["job_start_time", "rule_type"]

  # Vollständiges Dataplex Data Quality Scan Results Schema
  schema = <<EOF
[
  {
    "name": "data_quality_scan",
    "type": "RECORD",
    "fields": [
      { "name": "resource_name", "type": "STRING" },
      { "name": "project_id", "type": "STRING" },
      { "name": "location", "type": "STRING" },
      { "name": "data_scan_id", "type": "STRING" },
      { "name": "display_name", "type": "STRING" }
    ]
  },
  {
    "name": "data_source",
    "type": "RECORD",
    "fields": [
      { "name": "resource_name", "type": "STRING" },
      { "name": "dataplex_entity_project_id", "type": "STRING" },
      { "name": "dataplex_entity_project_number", "type": "INT64" },
      { "name": "dataplex_lake_id", "type": "STRING" },
      { "name": "dataplex_zone_id", "type": "STRING" },
      { "name": "dataplex_entity_id", "type": "STRING" },
      { "name": "table_project_id", "type": "STRING" },
      { "name": "table_project_number", "type": "INT64" },
      { "name": "dataset_id", "type": "STRING" },
      { "name": "table_id", "type": "STRING" }
    ]
  },
  { "name": "data_quality_job_id", "type": "STRING" },
  { "name": "data_quality_job_configuration", "type": "JSON" },
  { "name": "job_labels", "type": "JSON" },
  { "name": "job_start_time", "type": "TIMESTAMP" },
  { "name": "job_end_time", "type": "TIMESTAMP" },
  {
    "name": "job_quality_result",
    "type": "RECORD",
    "fields": [
      { "name": "passed", "type": "BOOL" },
      { "name": "score", "type": "FLOAT64" },
      { "name": "incremental_start", "type": "STRING" },
      { "name": "incremental_end", "type": "STRING" }
    ]
  },
  { "name": "job_dimension_result", "type": "JSON" },
  { "name": "job_rows_scanned", "type": "INT64" },
  { "name": "rule_name", "type": "STRING" },
  { "name": "rule_description", "type": "STRING" },
  { "name": "rule_type", "type": "STRING" },
  { "name": "rule_evaluation_type", "type": "STRING" },
  { "name": "rule_column", "type": "STRING" },
  { "name": "rule_dimension", "type": "STRING" },
  { "name": "rule_threshold_percent", "type": "FLOAT64" },
  { "name": "rule_parameters", "type": "JSON" },
  { "name": "rule_passed", "type": "BOOL" },
  { "name": "rule_rows_evaluated", "type": "INT64" },
  { "name": "rule_rows_passed", "type": "INT64" },
  { "name": "rule_rows_passed_percent", "type": "FLOAT64" },
  { "name": "rule_rows_null", "type": "INT64" },
  { "name": "rule_failed_records_query", "type": "STRING" },
  { "name": "created_on", "type": "TIMESTAMP" },
  { "name": "last_updated", "type": "TIMESTAMP" },
  { "name": "rule_assertion_row_count", "type": "INT64" }
]
EOF
}

# 5. Lokale Datadog Feed View
resource "google_bigquery_table" "local_feed_view" {
  project    = var.governance_project_id
  dataset_id = google_bigquery_dataset.obs_dataset.dataset_id
  table_id   = "local_datadog_feed"

  # Explizite Abhängigkeit: View referenziert beide Tabellen
  depends_on = [
    google_bigquery_table.freshness_logs,
    google_bigquery_table.dq_results
  ]

  view {
    query = templatefile("${path.module}/templates/local_datadog_feed.sql.tftpl", {
      project_id = var.governance_project_id
      dataset_id = google_bigquery_dataset.obs_dataset.dataset_id
    })
    use_legacy_sql = false
  }
}


# 5. Berechtigung für den Google Dataplex Service Agent
# Dieser "Roboter" braucht Leserechte auf der Quelle, um Metadaten/Schema zu prüfen.
resource "google_project_iam_member" "dataplex_agent_source_access" {
  project = var.source_project_id # Das Projekt, das wir onboarden (z.B. kartenliebe)
  role    = "roles/bigquery.dataViewer"
  
  # Die E-Mail folgt immer dem Format: service-[PROJECT_NUMBER]@gcp-sa-dataplex...
  member  = "serviceAccount:service-${data.google_project.governance_hub.number}@gcp-sa-dataplex.iam.gserviceaccount.com"
}
# 6. Berechtigung für den Service Account (Runner) im Governance Hub
# Der Runner-SA muss das Recht haben, im zentralen Governance-Projekt
# BigQuery-Jobs zu erstellen, da dort die Abrechnung stattfindet.
resource "google_project_iam_member" "obs_runner_job_user" {
  project = var.governance_project_id
  role    = "roles/bigquery.jobUser"
  member  = google_service_account.obs_runner.member
}

# 7. Berechtigung für den Service Account (Runner) im Source-Projekt
# Der Runner-SA muss Leserechte auf BigQuery-Tabellen im Source-Projekt haben,
# um Freshness Checks und DQ Scans durchführen zu können.
resource "google_project_iam_member" "obs_runner_source_data_viewer" {
  project = var.source_project_id
  role    = "roles/bigquery.dataViewer"
  member  = google_service_account.obs_runner.member
}

# 8. Berechtigung für den Service Account (Runner) auf dem Observability Dataset
# Der Runner-SA muss Schreibrechte auf das Observability Dataset haben,
# um Freshness-Ergebnisse in die freshness_results Tabelle zu schreiben.
resource "google_bigquery_dataset_iam_member" "obs_runner_dataset_editor" {
  project    = var.governance_project_id
  dataset_id = google_bigquery_dataset.obs_dataset.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = google_service_account.obs_runner.member
}