# ------------------------------------------------------------------------------
# 1. INFRASTRUCTURE & ROUTING
# ------------------------------------------------------------------------------
variable "governance_project_id" {
  description = "Projekt ID des Governance Hubs (wo der Job läuft)"
  type        = string
}

variable "governance_dataset_id" {
  description = "Dataset ID für Logs (z.B. 'obs_1_myposter_data_hub')"
  type        = string
}

variable "target_project" {
  description = "Projekt ID der zu überwachenden Tabelle"
  type        = string
}

variable "target_dataset" {
  description = "Dataset ID der zu überwachenden Tabelle"
  type        = string
}

variable "target_table" {
  description = "Tabellen Name"
  type        = string
}

# ------------------------------------------------------------------------------
# 2. METADATA & ALERTING
# ------------------------------------------------------------------------------
variable "tier" {
  description = "Service Tier (1, 2, 3)"
  type        = number
}

variable "owner" {
  description = "Team Email oder Identifier"
  type        = string
}

# ------------------------------------------------------------------------------
# 3. LOGIC CONTROL (SWITCH)
# ------------------------------------------------------------------------------
variable "freshness_type" {
  description = "Modus: 'BATCH' oder 'STREAMING'"
  type        = string
  
  # Validierung: Terraform bricht ab, wenn wir Quatsch eingeben
  validation {
    condition     = contains(["BATCH", "STREAMING"], var.freshness_type)
    error_message = "freshness_type must be either 'BATCH' or 'STREAMING'."
  }
}

variable "freshness_threshold" {
  description = "Max. erlaubte Latenz in Sekunden"
  type        = number
}

variable "slo_hour" {
  description = <<-EOT
    SLO-Stunde (UTC) für BATCH Freshness Checks.
    Extrahiert aus schedule_bq (z.B. "every day 07:00" → 7).
    Wird verwendet um die SLO-Deadline zu berechnen gegen die Latency gemessen wird.
    Nur relevant für type=BATCH.
  EOT
  type        = number
  default     = 6 # Default: 06:00 UTC
}

# ------------------------------------------------------------------------------
# 4. PATTERN SPECIFICS (Optional via Defaults)
# ------------------------------------------------------------------------------
# Für Pattern A (Batch)
variable "content_check_column" {
  description = "Spalte für Smart Content Scan (z.B. 'revenue'). Default für Batch."
  type        = string
  default     = "NULL" # Wird im SQL ignoriert, wenn nicht genutzt
}

variable "partition_column" {
  description = "Spalte für Partition Pruning"
  type        = string
  default     = "_PARTITIONDATE" # Standard in BigQuery
}

# Für Pattern B (Streaming)
variable "timestamp_column" {
  description = "Zeitstempel-Spalte für Streaming Checks"
  type        = string
  default     = "event_timestamp"
}

variable "source_timezone" {
  description = "Zeitzone der Quell-Spalte (z.B. 'Europe/Berlin')"
  type        = string
  default     = "UTC"
}

# ------------------------------------------------------------------------------
# 5. ACTIVE WINDOW (Optional - für Streaming)
# ------------------------------------------------------------------------------
# Ermöglicht die Definition eines Zeitfensters, in dem SLO-Breaches bewertet werden.
# Außerhalb des Fensters wird is_breach = NULL gesetzt (kein Alert).
# Wenn nicht konfiguriert: 24/7 Bewertung.

variable "active_window_start_hour" {
  description = <<-EOT
    Start-Stunde des aktiven SLO-Fensters (0-23, lokale Zeit).
    Beispiel: 8 = 08:00 Uhr
    NULL = Fenster deaktiviert (24/7 Bewertung)
  EOT
  type        = number
  default     = null
  # NOTE: Validation für nullable number hat einen Terraform-Bug
  # https://github.com/hashicorp/terraform/issues/25609
  # Validierung erfolgt implizit durch die SQL-Logik (EXTRACT(HOUR...) liefert 0-23)
}

variable "active_window_end_hour" {
  description = <<-EOT
    End-Stunde des aktiven SLO-Fensters (0-23, lokale Zeit).
    Beispiel: 23 = 23:00 Uhr (Fenster endet um 23:00)
    NULL = Fenster deaktiviert (24/7 Bewertung)
  EOT
  type        = number
  default     = null
  # NOTE: Validation für nullable number hat einen Terraform-Bug
  # https://github.com/hashicorp/terraform/issues/25609
}

variable "active_window_timezone" {
  description = <<-EOT
    Zeitzone für das aktive Fenster.
    Default: Europe/Berlin (MEZ/MESZ)
  EOT
  type        = string
  default     = "Europe/Berlin"
}

# ------------------------------------------------------------------------------
# 6. EXECUTION CONFIG
# ------------------------------------------------------------------------------
variable "service_account_email" {
  description = "Die E-Mail des Service Accounts, der den Job ausführt"
  type        = string
}

variable "schedule" {
  description = "Cron-Schedule (z.B. 'every 24 hours' oder 'every 15 minutes')"
  type        = string
  default     = "every 24 hours"
}

variable "region" {
  description = "GCP Region (muss zur Region des Datasets passen)"
  type        = string
  default     = "europe-west3"
}