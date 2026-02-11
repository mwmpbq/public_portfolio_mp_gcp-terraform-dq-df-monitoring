# ==============================================================================
# 0. CONFIGURATION LOADER
# ==============================================================================
locals {
  # 1. Lade Governance Projects Inventory
  projects_inventory_raw = yamldecode(file("../tables/projects.yaml"))
  projects_inventory = local.projects_inventory_raw.governance_sets
  
  # 2. Lade globale Defaults
  global_defaults = yamldecode(file("../defaults/defaults.yaml"))
  
  # 3. Lade alle Table-YAMLs (für Freshness/DQ Jobs)
  all_yaml_content = {
    for f in fileset("../tables/", "**/*.yaml") :
    f => yamldecode(file("../tables/${f}"))
    if f != "projects.yaml"  # Exclude inventory file
  }
  
  # 4. Flatten table configs
  flat_table_list = flatten([
    for path, content_list in local.all_yaml_content : [
      for table_config in content_list : merge(
        table_config,
        { config_path = path }
      )
    ]
  ])

  # 5. Create tables map
  tables_map = { for tbl in local.flat_table_list : tbl.id => tbl }
}

# ==============================================================================
# 1. LOCATION LOOKUP für Tabellen
# ==============================================================================
data "google_bigquery_dataset" "source_locations" {
  for_each = local.tables_map
  
  project    = split(".", each.value.id)[0]
  dataset_id = split(".", each.value.id)[1]
}

# ==============================================================================
# 2. GOVERNANCE SETS (aus Inventory)
# ==============================================================================
locals {
  # Füge Location zu jeder Tabelle hinzu
  tables_with_location = {
    for id, config in local.tables_map :
    id => merge(config, {
      location = data.google_bigquery_dataset.source_locations[id].location
    })
  }
  
  # Erstelle governance_sets aus der Inventory-Datei (NUR active)
  governance_sets = {
    for proj in local.projects_inventory :
    proj.key => {
      project_id = proj.project_id
      location   = proj.location
    }
    if proj.status == "active"
  }
  
  # Validierung: Prüfe ob alle Tabellen ein entsprechendes Governance-Set haben
  table_projects = distinct([
    for id, tbl in local.tables_with_location :
    "${split(".", id)[0]}-${tbl.location}"
  ])
  
  missing_governance_sets = [
    for proj_key in local.table_projects :
    proj_key
    if !contains(keys(local.governance_sets), proj_key)
  ]
}

# Validierungs-Check: Fehl schlagen wenn Projekte fehlen
resource "null_resource" "validate_inventory" {
  count = length(local.missing_governance_sets) > 0 ? 1 : 0
  
  provisioner "local-exec" {
    command = <<-EOT
      echo "ERROR: Folgende Projekte fehlen in tables/projects.yaml:"
      echo "${join("\n", local.missing_governance_sets)}"
      echo ""
      echo "Bitte füge diese Projekte zu tables/projects.yaml hinzu:"
      %{for proj_key in local.missing_governance_sets~}
      echo "  - key: ${proj_key}"
      echo "    project_id: ${split("-", proj_key)[0]}"
      echo "    location: ${element(split("-", proj_key), length(split("-", proj_key)) - 1)}"
      echo "    status: active"
      echo ""
      %{endfor~}
      exit 1
    EOT
  }
  
  triggers = {
    missing = join(",", local.missing_governance_sets)
  }
}

# ==============================================================================
# 3. ONBOARDING (Governance Module)
# ==============================================================================
module "governance_sets" {
  for_each = local.governance_sets

  source                = "./modules/governance_core"
  governance_project_id = var.gcp_project_id
  
  source_project_id     = each.value.project_id
  location_override     = each.value.location
  location_suffix       = each.value.location
}

# ==============================================================================
# 4. FRESHNESS JOBS
# ==============================================================================
locals {
  # Hilfsfunktion: Extrahiere Stunde aus schedule_bq String
  # Format: "every day HH:MM" → HH (als Zahl)
  # Beispiel: "every day 07:00" → 7
  extract_hour_from_schedule = {
    for id, tbl in local.tables_with_location :
    id => try(
      # Versuche die Stunde aus dem schedule_bq zu extrahieren
      # Regex: Suche nach "HH:MM" am Ende des Strings
      tonumber(regex("(\\d{2}):\\d{2}$", try(
        tbl.outbound_sla.freshness.tf_params.schedule_bq,
        local.global_defaults.tier_defaults[tostring(tbl.tier)].freshness.schedule_bq
      ))[0]),
      6  # Default: 06:00 UTC wenn Extraktion fehlschlägt
    )
    if try(tbl.outbound_sla.freshness, null) != null
  }
}

module "freshness_jobs" {
  # Nur erstellen, wenn 'freshness' Block existiert
  for_each = { for id, tbl in local.tables_with_location : id => tbl if try(tbl.outbound_sla.freshness, null) != null }

  source = "./modules/freshness"

  # Wiring mit Governance Set
  governance_project_id = var.gcp_project_id
  governance_dataset_id = module.governance_sets["${split(".", each.key)[0]}-${each.value.location}"].dataset_id
  service_account_email = module.governance_sets["${split(".", each.key)[0]}-${each.value.location}"].sa_email
  region                = module.governance_sets["${split(".", each.key)[0]}-${each.value.location}"].location

  target_project = split(".", each.key)[0]
  target_dataset = split(".", each.key)[1]
  target_table   = split(".", each.key)[2]

  freshness_type       = each.value.outbound_sla.freshness.type
  freshness_threshold  = each.value.outbound_sla.freshness.tf_params.threshold_seconds
  
  # Schedule mit Fallback
  # 1. Versuche tf_params.schedule_bq in der Tabellen-YAML
  # 2. Wenn null, nimm global_defaults -> tier_defaults -> [Tier der Tabelle] -> freshness -> schedule_bq
  schedule = try(
    each.value.outbound_sla.freshness.tf_params.schedule_bq,
    local.global_defaults.tier_defaults[tostring(each.value.tier)].freshness.schedule_bq
  )
  
  # NEU: SLO-Stunde aus schedule_bq extrahiert (für Latency-Berechnung)
  slo_hour = local.extract_hour_from_schedule[each.key]

  # Für BATCH: partition_column (mit Default)
  partition_column = try(
    each.value.outbound_sla.freshness.tf_params.partition_column,
    "_PARTITIONDATE"  # Default für BATCH wenn nicht angegeben
  )
  
  # Für STREAMING: timestamp_column (mit Default)
  timestamp_column = try(
    each.value.outbound_sla.freshness.tf_params.timestamp_column,
    "event_timestamp"  # Default für STREAMING
  )
  
  # Für STREAMING: source_timezone (NEU - BUGFIX für APL/CET-Daten)
  # Definiert die Zeitzone der Quell-Spalte für korrekte UTC-Konvertierung
  source_timezone = try(
    each.value.outbound_sla.freshness.tf_params.source_timezone,
    "UTC"  # Default: UTC (keine Konvertierung nötig)
  )
  
  # Content Check Column (optional)
  content_check_column = try(
    each.value.outbound_sla.freshness.tf_params.content_check_column,
    "NULL"  # Default wenn nicht gesetzt
  )
  
  # Active Window (optional) - für Streaming-Tabellen mit reduziertem Nachtverkehr
  # Wenn nicht gesetzt: 24/7 Bewertung (null = kein Fenster)
  active_window_start_hour = try(
    each.value.outbound_sla.freshness.tf_params.active_window.start_hour,
    null  # Default: kein Fenster (24/7)
  )
  active_window_end_hour = try(
    each.value.outbound_sla.freshness.tf_params.active_window.end_hour,
    null  # Default: kein Fenster (24/7)
  )
  active_window_timezone = try(
    each.value.outbound_sla.freshness.tf_params.active_window.timezone,
    "Europe/Berlin"  # Default: lokale Zeitzone
  )
  
  tier  = each.value.tier
  owner = each.value.product_owner.email
}

# ==============================================================================
# 5. DATA QUALITY JOBS - AUTOMATIC SCAN SEGREGATION
# ==============================================================================
locals {
  # Definiere welche Regeltypen einen FULL Scan benötigen
  full_scan_rule_types = ["SQL_AGGREGATE_ASSERTION", "ROW_COUNT"]
  
  # Erstelle separate Scan-Konfigurationen pro Tabelle
  dq_scan_configs = merge(
    # INCREMENTAL Scans
    {
      for id, tbl in local.tables_with_location :
      "${id}::incremental" => {
        table_id      = id
        table_config  = tbl
        scan_type     = "INCREMENTAL"
        scan_suffix   = "inc"
        rules = [
          for r in try(tbl.outbound_sla.correctness.tf_params.rules, tbl.inbound_contract.correctness.tf_params.rules, [])
          : r if !contains(local.full_scan_rule_types, r.type) || try(r.execution_mode, "INCREMENTAL") == "INCREMENTAL"
        ]
      }
      if try(tbl.outbound_sla.correctness, tbl.inbound_contract.correctness, null) != null &&
         length([
           for r in try(tbl.outbound_sla.correctness.tf_params.rules, tbl.inbound_contract.correctness.tf_params.rules, [])
           : r if !contains(local.full_scan_rule_types, r.type) || try(r.execution_mode, "INCREMENTAL") == "INCREMENTAL"
         ]) > 0
    },
    # FULL Scans
    {
      for id, tbl in local.tables_with_location :
      "${id}::full" => {
        table_id      = id
        table_config  = tbl
        scan_type     = "FULL"
        scan_suffix   = "full"
        rules = [
          for r in try(tbl.outbound_sla.correctness.tf_params.rules, tbl.inbound_contract.correctness.tf_params.rules, [])
          : r if contains(local.full_scan_rule_types, r.type) && try(r.execution_mode, "INCREMENTAL") == "FULL"
        ]
      }
      if try(tbl.outbound_sla.correctness, tbl.inbound_contract.correctness, null) != null &&
         length([
           for r in try(tbl.outbound_sla.correctness.tf_params.rules, tbl.inbound_contract.correctness.tf_params.rules, [])
           : r if contains(local.full_scan_rule_types, r.type) && try(r.execution_mode, "INCREMENTAL") == "FULL"
         ]) > 0
    }
  )
}

module "dq_jobs" {
  for_each = local.dq_scan_configs

  source = "./modules/data_quality"
  depends_on = [
    module.governance_sets
  ]

  # --- Wiring ---
  project_id            = var.gcp_project_id
  region                = module.governance_sets["${split(".", each.value.table_id)[0]}-${each.value.table_config.location}"].region_for_dataplex
  service_account_email = module.governance_sets["${split(".", each.value.table_id)[0]}-${each.value.table_config.location}"].sa_email
  results_dataset_id    = module.governance_sets["${split(".", each.value.table_id)[0]}-${each.value.table_config.location}"].dataset_id
  results_table_id      = "dq_results"

  # --- Target ---
  target_project_id = split(".", each.value.table_id)[0]
  target_dataset_id = split(".", each.value.table_id)[1]
  target_table_id   = split(".", each.value.table_id)[2]

  # --- Metadata ---
  tier  = each.value.table_config.tier
  owner = each.value.table_config.product_owner.email

  # --- Scan Configuration (auto-segregated) ---
  scan_type = each.value.scan_type
  
  # scan_scope nur für INCREMENTAL Scans
  scan_scope = each.value.scan_type == "INCREMENTAL" ? try(
    each.value.table_config.outbound_sla.correctness.scan_scope,
    each.value.table_config.inbound_contract.correctness.scan_scope,
    null
  ) : null
  
  # Gefilterte Regeln basierend auf Scan-Typ
  rules = each.value.rules
  
  # Schedule mit Fallback
  schedule = try(
    each.value.table_config.outbound_sla.correctness.tf_params.schedule_cron,
    each.value.table_config.inbound_contract.correctness.tf_params.schedule_cron,
    local.global_defaults.tier_defaults[tostring(each.value.table_config.tier)].correctness.schedule_cron
  )
}

# ==============================================================================
# 6. OBSERVABILITY AGENT (Datadog)
# ==============================================================================

locals {
  # Wir sammeln alle Views ein, die durch die Governance Sets erstellt wurden.
  # Da wir "for_each" genutzt haben, ist module.governance_sets eine Map.
  all_monitoring_views = [
    for key, set in module.governance_sets : {
      project_id = var.gcp_project_id # Das Governance Projekt
      dataset_id = set.dataset_id     # Das Dataset (z.B. obs_1_...)
      view_id    = set.datadog_feed_view_id # Der Name der View (local_datadog_feed)
    }
  ]
}

module "datadog_agent" {
  source = "./modules/observability_agent"

  project_id           = var.gcp_project_id
  region               = var.region
  dd_api_key_secret_id = var.dd_api_key_secret_id
  service_name         = "gov-bq-datadog"

  # NEU: Wir übergeben die Liste als JSON-String
  monitored_views_json = jsonencode(local.all_monitoring_views)
}