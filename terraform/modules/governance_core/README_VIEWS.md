# Governance Views: `local_datadog_feed`

Dieses Dokument beschreibt die Architektur der Monitoring-Schnittstelle (Views), die in jedem Governance-Dataset (`obs_1_*`) automatisch erstellt wird.

## 1. Konzept: Dezentrale Schnittstellen (Facade Pattern)

Anstatt Datadog direkten Zugriff auf Rohdaten-Tabellen zu geben, stellen wir pro Governance-Set eine standardisierte View `local_datadog_feed` bereit.

Diese View fungiert als **Facade**:
1. **Abstraktion:** Sie versteckt die Komplexität der darunterliegenden Tabellen (`freshness_results`, `dq_results`).
2. **Normalisierung:** Sie wandelt unterschiedliche Prüfergebnisse in ein einheitliches Metrik-Schema um.
3. **Anreicherung:** Sie generiert dynamische Metadaten (Tags) und URL-Komponenten für Datadog Context Links.

## 2. Schema (The Metric Interface)

Jede View liefert strikt dieses Schema zurück, das vom Datadog Agent erwartet wird:

| Spalte | Typ | Beschreibung |
| :--- | :--- | :--- |
| `metric_timestamp` | TIMESTAMP | Zeitpunkt der Messung/des Scans. |
| `metric_name` | STRING | Hierarchischer Name (z.B. `dwh.freshness.latency_seconds`, `dwh.quality.rule_status`). |
| `metric_value` | FLOAT64 | Der numerische Wert (Latenz in Sekunden oder 0/1 für Status). |
| `tags` | ARRAY<STRING> | Liste von Key:Value Paaren (z.B. `["owner:sales", "service_tier:1"]`). |

## 3. Implementierte Metriken

Die View aggregiert Daten aus drei Quellen mittels `UNION ALL`:

### A. Freshness Feed
- **Quelle:** Tabelle `freshness_results`
- **Metrik:** `dwh.freshness.latency_seconds`
- **Logik:** Berechnet die Differenz zwischen Jetzt und dem Zeitstempel der Datenbereitstellung.

### B. Data Quality Status Feed
- **Quelle:** Tabelle `dq_results` (Dataplex Ergebnisse)
- **Metrik:** `dwh.quality.rule_status` (einheitlicher Name für alle DQ-Regeln)
- **Logik:** Binärer Status. `0` = Test bestanden, `1` = Test fehlgeschlagen.

### C. Data Quality Volume Feed
- **Quelle:** Tabelle `dq_results` (Dataplex Ergebnisse)
- **Metrik:** `dwh.volume.scanned_rows`
- **Logik:** Anzahl der gescannten Zeilen pro DQ-Scan.

## 4. Tagging Strategie

Tags sind der Schlüssel für "Actionable Alerts". Folgende Tags werden automatisch generiert:

### Gemeinsame Tags (alle Metriken)
- **`table_path`**: Vollqualifizierter Pfad (`project.dataset.table`).
- **`owner`**: E-Mail des Verantwortlichen (aus `projects.yaml`).
- **`service_tier`**: Kritikalitätsstufe (1, 2, 3).
- **`is_breach`**: Boolean (`true`/`false`), ob ein Problem vorliegt (SLA-Verletzung oder fehlgeschlagene Regel).

### Freshness-spezifische Tags
- **`check_method`**: Das verwendete Pattern (`BATCH_CONTENT_SCAN` oder `STREAMING_HIGH_VOL`).
- **`watermark_column`**: Name der Spalte, die für die Watermark-Ermittlung verwendet wurde (z.B. `order_date`, `event_timestamp`).
- **`last_watermark`**: ISO-8601 Timestamp der letzten Daten (z.B. `2025-12-08T15:30:00Z`). Ermöglicht sofortiges Erkennen, wie veraltet die Daten sind.

### Data Quality-spezifische Tags
- **`rule_name`**: Generierter Name aus column_type (z.B. `od_order_id_null_check`).
- **`rule_type`**: Normalisierter Typ der Regel (z.B. `null_check`, `uniqueness_check`).
- **`rule_column`**: Betroffene Spalte oder `table_level` für Table-Level-Checks.
- **`rule_parameters`**: JSON mit Regel-Parametern (z.B. `{"min_value":"0"}`, `{"regex":"^..."}`).
- **`rule_dimension`**: Dimension der Regel (z.B. `CORRECTNESS`, `COMPLETENESS`).
- **`managed-by`**: Quelle der DQ-Regeln (z.B. `terraform`).

### Row-Level Metriken (nur Data Quality)
- **`rule_rows_evaluated`**: Anzahl der geprüften Zeilen.
- **`rule_rows_passed`**: Anzahl der bestandenen Zeilen.
- **`rule_rows_not_passed`**: Anzahl der nicht bestandenen Zeilen.
- **`rule_rows_passed_percent`**: Prozentsatz der bestandenen Zeilen (0-100).
- **`rule_rows_not_passed_percent`**: Prozentsatz der nicht bestandenen Zeilen (0-100).

### URL-Komponenten für Datadog Context Links

Da Datadog Sonderzeichen in Tag-Werten normalisiert (`;`, `?`, `=` werden zu `_`), werden URLs in einzelne Komponenten aufgeteilt:

#### BigQuery URL-Komponenten
- **`url_bq_project`**: BigQuery Projekt-ID
- **`url_bq_dataset`**: BigQuery Dataset-ID
- **`url_bq_table`**: BigQuery Table-ID

#### Dataplex URL-Komponenten (nur Data Quality)
- **`url_dataplex_scan_id`**: Dataplex Scan ID (z.B. `obs-dq-inc-mp-fact-orders-table-511b9b23`)
- **`url_dataplex_location`**: Dataplex Region (z.B. `europe-west3`)
- **`url_dataplex_project`**: Dataplex Projekt-ID (z.B. `data-governance-hub`)

## 5. Datadog Context Links

Mit den URL-Komponenten können in Datadog Context Links erstellt werden:

### BigQuery Table Link
```
https://console.cloud.google.com/bigquery?project={{url_bq_project.value}}&p={{url_bq_project.value}}&d={{url_bq_dataset.value}}&t={{url_bq_table.value}}&page=table
```

### Dataplex Scan Link
```
https://console.cloud.google.com/dataplex/govern/data-profiling-and-quality/quality/{{url_dataplex_scan_id.value}};location={{url_dataplex_location.value}}?project={{url_dataplex_project.value}}
```

**Konfiguration in Datadog:**
1. Dashboard → Widget bearbeiten → Context Links
2. Neuen Link hinzufügen mit Name und URL wie oben

## 6. Automatisierung

Die View wird via Terraform Template (`templates/local_datadog_feed.sql.tftpl`) generiert.
Dies stellt sicher, dass Änderungen am Schema sofort auf alle überwachten Datasets ausgerollt werden.