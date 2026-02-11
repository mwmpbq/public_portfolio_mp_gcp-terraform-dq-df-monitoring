# Terraform Module: Freshness

Dieses Modul erstellt BigQuery Scheduled Queries für Freshness-Monitoring von Tabellen.

## Patterns

### Pattern A: BATCH (Tägliche Tabellen)

Für Tabellen mit täglichem Update-Zyklus. Nutzt einen "Smart Content Scan", der:
- Die `partition_column` scannt um den neuesten Watermark zu finden
- Die `content_check_column` prüft um sicherzustellen, dass echte Daten vorhanden sind (nicht nur NULL/0)

### Pattern B: STREAMING (Near-Realtime Tabellen)

Für Tabellen mit kontinuierlichem Datenstrom. Prüft die `timestamp_column` auf Aktualität.

---

## Latency-Berechnung (v2.0)

> **BREAKING CHANGE (v2.0):** Die Latency wird jetzt gegen die **SLO-Deadline** berechnet, nicht gegen den Scan-Zeitpunkt.

### Warum diese Änderung?

**Problem mit v1.0:**
- Latency = `scan_timestamp - watermark_timestamp`
- Verspätete Scans (z.B. Scan um 10:00 statt 07:00) erzeugten falsche Breaches
- Bei DATE-Spalten: Vergleich gegen Scan-Zeitpunkt ergab immer hohe Latency (~8-15h)

**Lösung in v2.0:**
- Latency = `slo_deadline - watermark_timestamp`
- Scan-Zeitpunkt hat keinen Einfluss mehr
- DATE-Spalten werden als End-of-Day (23:59:59 UTC) interpretiert

### Latency-Logik nach Pattern

| Pattern | Latency-Berechnung | Watermark-Interpretation |
|---------|-------------------|-------------------------|
| **BATCH (DATE)** | `SLO_deadline - watermark` | DATE → 23:59:59 UTC (End-of-Day) |
| **BATCH (TIMESTAMP)** | `SLO_deadline - watermark` | Exakter Zeitstempel |
| **STREAMING** | `CURRENT_TIMESTAMP - watermark` | Exakter Zeitstempel |

### threshold_seconds Berechnung

**Für DATE-Spalten:**
```
threshold_seconds = (24 - SLO_hour_UTC) * 3600 + buffer

Beispiel: SLO 07:00 UTC, Tier 2
- Watermark: 23:59:59 UTC (gestern)
- Latency: 7h 0min 1s = 25201s
- Buffer (Tier 2): 7200s
- threshold_seconds = 25201 + 7200 = ~32400 (9h)
```

**Für TIMESTAMP-Spalten (mit "Daten von gestern" Anforderung):**
```
threshold_seconds = SLO_hour_UTC * 3600 + buffer

Beispiel: SLO 06:00 UTC, Tier 2
- Worst-case Watermark: 00:00 UTC (Mitternacht)
- Latency: 6h = 21600s
- Buffer (Tier 2): 7200s
- threshold_seconds = 21600 + 7200 = 28800 (8h)
```

**Für TIMESTAMP-Spalten (mit Intraday-Daten):**
```
threshold_seconds = (SLO_time - expected_watermark) + buffer

Beispiel: Update 05:30 UTC, SLO 06:00 UTC, Tier 2
- Erwartete Latency: 30min = 1800s
- Buffer (Tier 2): 7200s
- threshold_seconds = 1800 + 7200 = 9000 (2.5h)
```

**Buffer nach Tier:**
| Tier | Buffer |
|------|--------|
| 1 (Critical) | 3600s (1h) |
| 2 (Standard) | 7200s (2h) |
| 3 (Basic) | 14400s (4h) |

---

## Input Variables

| Variable | Typ | Required | Beschreibung |
|----------|-----|----------|--------------|
| `governance_project_id` | string | ✓ | Projekt-ID des Governance Hubs |
| `governance_dataset_id` | string | ✓ | Dataset-ID für Logs |
| `target_project` | string | ✓ | Projekt der überwachten Tabelle |
| `target_dataset` | string | ✓ | Dataset der überwachten Tabelle |
| `target_table` | string | ✓ | Tabellenname |
| `freshness_type` | string | ✓ | `BATCH` oder `STREAMING` |
| `freshness_threshold` | number | ✓ | Max. erlaubte Latenz in Sekunden |
| `slo_hour` | number | - | SLO-Stunde (UTC) für BATCH. Default: 6 |
| `partition_column` | string | - | Spalte für Partition Pruning |
| `content_check_column` | string | - | Spalte für Content Check (BATCH) |
| `timestamp_column` | string | - | Zeitstempel-Spalte (STREAMING) |
| `source_timezone` | string | - | Zeitzone der Quell-Spalte. **WICHTIG für STREAMING!** Siehe unten. Default: `UTC` |
| `active_window_start_hour` | number | - | Start des SLO-Fensters (0-23, lokale Zeit). Siehe Active Window. Default: `null` |
| `active_window_end_hour` | number | - | Ende des SLO-Fensters (0-23, lokale Zeit). Default: `null` |
| `active_window_timezone` | string | - | Zeitzone für Active Window. Default: `Europe/Berlin` |
| `schedule` | string | - | Cron-Schedule (z.B. `every day 07:00`) |
| `tier` | number | ✓ | Service Tier (1, 2, 3) |
| `owner` | string | ✓ | Team Email |

---

## Beispiel

```hcl
module "freshness_my_table" {
  source = "./modules/freshness"

  governance_project_id = "my-governance-project"
  governance_dataset_id = "obs_1_my_project"
  service_account_email = "sa-obs-my-project@..."
  region                = "EU"

  target_project = "my-project"
  target_dataset = "my_dataset"
  target_table   = "my_table"

  freshness_type      = "BATCH"
  freshness_threshold = 32400  # 9h für DATE-Spalte mit SLO 07:00
  slo_hour            = 7      # SLO-Zeit: 07:00 UTC
  
  partition_column     = "business_date"  # DATE-Typ
  content_check_column = "revenue"
  
  schedule = "every day 07:00"
  tier     = 2
  owner    = "team@company.com"
}
```

---

## Timezone-Handling (STREAMING)

> **WICHTIG:** Für STREAMING-Pattern mit DATETIME-Spalten, die lokale Zeit enthalten!

### Problem

Viele Datenquellen speichern Zeitstempel als `DATETIME` in lokaler Zeit (z.B. MEZ/MESZ), nicht als UTC-normalisierten `TIMESTAMP`. Wenn `source_timezone` nicht korrekt gesetzt ist, wird die Latency falsch berechnet.

### Beispiel: APL-Daten mit MEZ-Zeitstempel

```yaml
freshness:
  type: "STREAMING"
  tf_params:
    timestamp_column: "od_date_cet"    # DATETIME-Spalte mit MEZ-Zeit
    source_timezone: "Europe/Berlin"   # WICHTIG! Sonst negative Latency!
    threshold_seconds: 2100
```

### Wie es funktioniert

| Szenario | source_timezone | Berechnung | Ergebnis |
|----------|-----------------|------------|----------|
| DATETIME `14:08` (MEZ) | `Europe/Berlin` | `TIMESTAMP(14:08, 'Europe/Berlin')` → `13:08 UTC` | ✅ Korrekt |
| DATETIME `14:08` (MEZ) | `UTC` (Default) | `TIMESTAMP(14:08, 'UTC')` → `14:08 UTC` | ❌ 1h Fehler |

### Wann `source_timezone` setzen?

| Spalten-Typ | Enthält | `source_timezone` |
|-------------|---------|-------------------|
| `TIMESTAMP` | Immer UTC | `UTC` (oder weglassen) |
| `DATETIME` | UTC-Zeit | `UTC` (oder weglassen) |
| `DATETIME` | Lokale Zeit (MEZ) | `Europe/Berlin` |
| `DATETIME` | Lokale Zeit (CET im Namen) | `Europe/Berlin` |

---

## Active Window (STREAMING) - v2.1

> **NEU:** Ermöglicht die Definition eines Zeitfensters für SLO-Bewertung bei Streaming-Tabellen.

### Problem

Streaming-Tabellen wie Live-Dashboards haben oft nachts deutlich weniger Datenvolumen als tagsüber. Beispiel:
- Tagsüber: 100+ Bestellungen pro Stunde
- Nachts: 2-3 Bestellungen pro Stunde

Ohne Active Window würden die SLOs nachts brechen, obwohl kein echtes Problem vorliegt.

### Lösung

Das Active Window definiert ein Zeitfenster, in dem SLO-Breaches bewertet werden:

```yaml
freshness:
  type: "STREAMING"
  tf_params:
    schedule_bq: "every 45 minutes"
    threshold_seconds: 3000
    timestamp_column: "dateSynced"
    active_window:
      start_hour: 7     # 07:00 Uhr (lokale Zeit)
      end_hour: 23      # 23:00 Uhr (lokale Zeit)
      timezone: "Europe/Berlin"
```

### Verhalten

| Uhrzeit (Berlin) | `is_breach` | `check_method` |
|------------------|-------------|----------------|
| 07:00 - 22:59 | TRUE/FALSE | `STREAMING_HIGH_VOL` |
| 23:00 - 06:59 | **NULL** | `STREAMING_HIGH_VOL_OUTSIDE_WINDOW` |

**Wichtig:**
- Die Scheduled Query läuft weiterhin auch nachts
- Metriken (latency_seconds) werden trotzdem erfasst
- Nur `is_breach` wird auf NULL gesetzt → kein Alert
- `check_method` dokumentiert den Zustand für Nachvollziehbarkeit

### Fenster über Mitternacht

Auch über-Mitternacht Fenster werden unterstützt (z.B. Nachtschicht):

```yaml
active_window:
  start_hour: 22    # 22:00 Uhr
  end_hour: 6       # 06:00 Uhr
  timezone: "Europe/Berlin"
# → Aktiv von 22:00 bis 05:59 Uhr
```

### Ohne Active Window

Wenn `active_window` nicht konfiguriert ist, gilt das bisherige Verhalten:
- 24/7 SLO-Bewertung
- Keine NULL-Werte für `is_breach`

---

## Outputs

| Output | Beschreibung |
|--------|--------------|
| `scheduled_query_name` | Name der erstellten Scheduled Query |

---

## freshness_results Tabelle

Die Freshness-Checks schreiben ihre Ergebnisse in die Tabelle `freshness_results` im jeweiligen Governance-Dataset.

### Schema

| Spalte | Typ | Beschreibung |
|--------|-----|--------------|
| `monitored_project_id` | STRING | Projekt der überwachten Tabelle |
| `monitored_dataset_id` | STRING | Dataset der überwachten Tabelle |
| `monitored_table_id` | STRING | Tabellenname |
| `tier` | INTEGER | Service Tier (1, 2, 3) |
| `owner` | STRING | Team Email |
| `check_method` | STRING | Pattern (`BATCH_CONTENT_SCAN` oder `STREAMING_HIGH_VOL`) |
| `watermark_column_name` | STRING | Spalte, die für die Watermark verwendet wurde (z.B. `order_date`, `event_timestamp`) |
| `scan_timestamp` | TIMESTAMP | Zeitpunkt des Scans |
| `data_watermark_timestamp` | TIMESTAMP | Timestamp der neuesten Daten |
| `latency_seconds` | INTEGER | Berechnete Latenz in Sekunden |
| `effective_threshold_seconds` | INTEGER | Konfigurierter Schwellwert |
| `is_breach` | BOOLEAN | `true` wenn Latenz > Threshold |

### Hinweis zu `watermark_column_name`

Diese Spalte dokumentiert, welche Spalte der Quelltabelle für die Watermark-Ermittlung verwendet wurde:

- **BATCH Pattern:** Wert aus `partition_column` (z.B. `order_date`, `_PARTITIONDATE`)
- **STREAMING Pattern:** Wert aus `timestamp_column` (z.B. `event_timestamp`, `od_date_cet`)

Dies ermöglicht eine vollständige Nachvollziehbarkeit der Freshness-Messung und wird auch als Tag `watermark_column` in der Datadog View ausgegeben.