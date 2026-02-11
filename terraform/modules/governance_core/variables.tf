variable "source_project_id" {
  description = "Die volle GCP Project ID des Quellsystems (z.B. 'myposter-data-hub')"
  type        = string
}

variable "governance_project_id" {
  description = "In welchem Projekt sollen Dataset und SA erstellt werden?"
  type        = string
}

variable "region" {
  description = "GCP Region für das Dataset"
  type        = string
  default     = "europe-west3"
}

variable "location_suffix" {
  description = "Ein optionaler Suffix für den Dataset-Namen (z.B. 'eu' oder 'europe_west3')"
  type        = string
  default     = "" # Standardmäßig leer
}

variable "location_override" {
  description = "Die exakte GCP Location (z.B. 'EU' oder 'europe-west3'), in der das Log-Dataset erstellt werden soll."
  type        = string
}

