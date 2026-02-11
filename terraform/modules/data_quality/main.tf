# KORREKTUR: `locals` muss auf der obersten Ebene des Moduls definiert werden,
# nicht innerhalb der Ressource.
locals {
  # Kürzt "INCREMENTAL" zu "inc"
  scan_type_prefix_short = substr(lower(var.scan_type), 0, 3) 
}

resource "google_dataplex_datascan" "dq_job" {
  # NEUES NAMING: Integriert den Scan-Typ
  data_scan_id = "obs-dq-${local.scan_type_prefix_short}-${replace(var.target_table_id, "_", "-")}-${substr(md5("${var.target_project_id}-${var.target_dataset_id}"), 0, 8)}"
  display_name = "[DQ-${upper(var.scan_type)}] ${var.target_project_id}: ${var.target_dataset_id} ${var.target_table_id}"
  
  description  = "Data Quality Scan (${var.scan_type}) für ${var.target_project_id}.${var.target_dataset_id}.${var.target_table_id}"
  location     = var.region
  project      = var.project_id
  
  labels = {
    "managed-by"      = "terraform"
    "component"       = "data-quality"
    "scan-type"       = lower(var.scan_type)
    "target-project"  = replace(lower(var.target_project_id), ":", "-")
    "target-dataset"  = lower(var.target_dataset_id)
    "target-table"    = lower(var.target_table_id)
    "service-tier"    = tostring(var.tier)
    "owner"           = replace(replace(lower(var.owner), "@", "-at-"), ".", "-dot-")
    "dataplex-region" = var.region  # Für Dataplex Console URL Generierung
  }

  data {
    resource = "//bigquery.googleapis.com/projects/${var.target_project_id}/datasets/${var.target_dataset_id}/tables/${var.target_table_id}"
  }

  execution_spec {
    trigger {
      schedule {
        cron = var.schedule
      }
    }
    # NEUE LOGIK: Setze 'field' nur, wenn es ein inkrementeller Scan ist.
    field = var.scan_type == "INCREMENTAL" && var.scan_scope != null ? var.scan_scope.partition_column : null
  }

  data_quality_spec {
    post_scan_actions {
      bigquery_export {
        results_table = "//bigquery.googleapis.com/projects/${var.project_id}/datasets/${var.results_dataset_id}/tables/${var.results_table_id}"
      }
    }
    
    row_filter = "true"

    # STANDARD CHECKS
    dynamic "rules" {
      for_each = [for r in var.rules : r if r.type == "NOT_NULL"]
      content {
        column    = rules.value.column
        dimension = rules.value.dimension
        non_null_expectation {} 
      }
    }

    dynamic "rules" {
      for_each = [for r in var.rules : r if r.type == "UNIQUE"]
      content {
        column    = rules.value.column
        dimension = rules.value.dimension
        uniqueness_expectation {} 
      }
    }

    # RANGE
    dynamic "rules" {
      for_each = [for r in var.rules : r if r.type == "RANGE"]
      content {
        column    = rules.value.column
        dimension = rules.value.dimension
        range_expectation {
          min_value          = rules.value.min_value
          max_value          = rules.value.max_value
          strict_min_enabled = coalesce(rules.value.strict_min, false)
          strict_max_enabled = coalesce(rules.value.strict_max, false)
        }
      }
    }

    # REGEX
    dynamic "rules" {
      for_each = [for r in var.rules : r if r.type == "REGEX"]
      content {
        column    = rules.value.column
        dimension = rules.value.dimension
        regex_expectation {
          regex = rules.value.pattern
        }
      }
    }

    # IN_LIST
    dynamic "rules" {
      for_each = [for r in var.rules : r if r.type == "IN_LIST"]
      content {
        column    = rules.value.column
        dimension = rules.value.dimension
        set_expectation {
          values = rules.value.values
        }
      }
    }

    # SQL_ASSERTION
    dynamic "rules" {
      for_each = [for r in var.rules : r if r.type == "SQL_ASSERTION"]
      content {
        dimension = rules.value.dimension
        row_condition_expectation {
          sql_expression = rules.value.sql
        }
      }
    }

    # ROW_COUNT
    dynamic "rules" {
      for_each = [for r in var.rules : r if r.type == "ROW_COUNT"]
      content {
        dimension = "COMPLETENESS"
        table_condition_expectation {
          sql_expression = "COUNT(*) >= ${rules.value.min_rows}"
        }
      }
    }

    # SQL_AGGREGATE_ASSERTION: Freies SQL auf Tabellenebene
    dynamic "rules" {
      for_each = [for r in var.rules : r if r.type == "SQL_AGGREGATE_ASSERTION"]
      content {
        dimension = "CORRECTNESS" # Oder eine neue Dimension "BUSINESS_LOGIC"
        table_condition_expectation {
          sql_expression = rules.value.sql
        }
      }
    }
  }
}