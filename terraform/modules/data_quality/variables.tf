# 1. Routing & Infrastruktur
variable "project_id" {
  description = "GCP Projekt ID (Governance Hub)"
  type        = string
}

variable "region" {
  description = "GCP Region"
  type        = string
  default     = "europe-west3"
}

variable "service_account_email" {
  description = "Der Runner SA (sa-obs-...)"
  type        = string
}

# 2. Ziel-Definition (Was wird gescannt?)
variable "target_project_id" { type = string }
variable "target_dataset_id" { type = string }
variable "target_table_id"   { type = string }

# 3. Output-Definition (Wo landen die Ergebnisse?)
variable "results_dataset_id" { type = string }
variable "results_table_id"   { type = string }

# 4. Metadaten für Tags (Wichtig für das Dashboard!)
variable "tier"  { type = number }
variable "owner" { type = string }

# 5. DIE REGELN (Das Herzstück)
variable "rules" {
  description = "Liste der DQ Regeln"
  type = list(object({
    type      = string           # PFLICHT: NOT_NULL, UNIQUE, SQL_ASSERTION, RANGE, REGEX, IN_LIST, ROW_COUNT
    column    = optional(string) # PFLICHT für Spalten-Checks
    dimension = optional(string, "CORRECTNESS")
    
    # Parameter für SQL & Table Checks
    sql       = optional(string)
    
    # Parameter für RANGE
    min_value  = optional(string) # String, um auch Datumsangaben zu erlauben
    max_value  = optional(string)
    strict_min = optional(bool, false) # false = >= (inklusiv), true = > (strikt)
    strict_max = optional(bool, false) # false = <= (inklusiv), true = < (strikt)
    
    # Parameter für REGEX
    pattern   = optional(string)
    
    # Parameter für IN_LIST
    values    = optional(list(string))
    
    # Parameter für ROW_COUNT
    min_rows  = optional(number)
  }))
  default = []
}

# 6. Execution Config
variable "schedule" {
  description = "Wann läuft der Scan? (Cron)"
  type        = string
  default     = "0 4 * * *" # Täglich 04:00 Uhr
}

variable "scan_type" {
  description = "Definiert den Scan-Modus: 'INCREMENTAL' oder 'FULL'."
  type        = string
  default     = "INCREMENTAL"
  validation {
    condition     = contains(["INCREMENTAL", "FULL"], var.scan_type)
    error_message = "scan_type must be either 'INCREMENTAL' or 'FULL'."
  }
}

variable "scan_scope" {
  description = "Konfiguration für inkrementelle Scans."
  type = object({
    partition_column = string
  })
  default = null # Ist nur relevant, wenn scan_type = INCREMENTAL
}