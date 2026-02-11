# Observability Agent Module

Dieses Terraform-Modul deployed den **Datadog Metrics Feed Service** als Cloud Run Service. Der Service liest Metriken aus BigQuery Views und sendet sie mit korrektem Timestamp an die Datadog HTTP API.

## Architektur

```
┌─────────────────────────────────────────────────────────────────────┐
│                      Terraform Modul Ressourcen                     │
├─────────────────────────────────────────────────────────────────────┤
│                                                                     │
│  ┌─────────────────────────────────────────────────────────────┐   │
│  │  google_artifact_registry_repository.agent_repo             │   │
│  │  └─ Docker Repository für Service Images                    │   │
│  └─────────────────────────────────────────────────────────────┘   │
│                                                                     │
│  ┌─────────────────────────────────────────────────────────────┐   │
│  │  google_bigquery_dataset.monitoring                         │   │
│  │  └─ obs_4_monitoring (zentrale Monitoring-Tabellen)         │   │
│  │                                                              │   │
│  │  google_bigquery_table.datadog_watermarks                   │   │
│  │  └─ State Tracking für bereits gesendete Metriken           │   │
│  └─────────────────────────────────────────────────────────────┘   │
│                                                                     │
│  ┌─────────────────────────────────────────────────────────────┐   │
│  │  google_cloud_run_v2_service.agent                          │   │
│  │  └─ Always-on Container (min_instances=1)                   │   │
│  │  └─ Python Service sendet Metriken alle 5 Minuten           │   │
│  └─────────────────────────────────────────────────────────────┘   │
│                                                                     │
│  ┌─────────────────────────────────────────────────────────────┐   │
│  │  google_service_account.agent                               │   │
│  │  └─ Identität für den Cloud Run Service                     │   │
│  │  └─ Berechtigungen: BQ Read, BQ Write (Watermarks), Secret  │   │
│  └─────────────────────────────────────────────────────────────┘   │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
```

## Verwendung

```hcl
module "observability_agent" {
  source = "./modules/observability_agent"

  project_id           = "data-governance-hub"
  region               = "europe-west1"
  dd_api_key_secret_id = "datadog-api-key"
  
  monitored_views_json = jsonencode([
    {
      project_id = "data-governance-hub"
      dataset_id = "obs_1_myposter_data_hub_eu"
      view_id    = "local_datadog_feed"
    },
    {
      project_id = "data-governance-hub"
      dataset_id = "obs_1_kartenliebe_data_hub_eu"
      view_id    = "local_datadog_feed"
    }
  ])
}
```

## Inputs

| Name | Beschreibung | Typ | Default | Required |
|------|--------------|-----|---------|----------|
| `project_id` | GCP Projekt-ID für das Deployment | `string` | - | ✅ |
| `region` | GCP Region (z.B. europe-west1) | `string` | - | ✅ |
| `dd_api_key_secret_id` | Secret Manager Secret ID für Datadog API Key | `string` | - | ✅ |
| `monitored_views_json` | JSON-Array der zu überwachenden Views | `string` | - | ✅ |
| `service_name` | Name des Cloud Run Service | `string` | `gov-bq-datadog` | ❌ |
| `watermark_dataset_id` | Dataset für Watermark-Tabelle | `string` | `obs_4_monitoring` | ❌ |
| `poll_interval_seconds` | Intervall zwischen Datadog-Pushes | `number` | `300` | ❌ |

## Outputs

| Name | Beschreibung |
|------|--------------|
| (keine) | Outputs können bei Bedarf hinzugefügt werden |

## Ressourcen

Dieses Modul erstellt folgende GCP-Ressourcen:

### Artifact Registry
- `google_artifact_registry_repository.agent_repo` - Docker Repository für Service-Images

### BigQuery
- `google_bigquery_dataset.monitoring` - Zentrales Monitoring Dataset
- `google_bigquery_table.datadog_watermarks` - State Tracking Tabelle

### Cloud Run
- `google_cloud_run_v2_service.agent` - Der Metrics Feed Service

### IAM
- `google_service_account.agent` - Dedizierte Service-Identität
- `google_project_iam_member.bq_reader` - BigQuery Leserechte
- `google_project_iam_member.bq_job_user` - BigQuery Job-Ausführung
- `google_secret_manager_secret_iam_member.secret_access` - Secret Manager Zugriff
- `google_bigquery_dataset_iam_member.watermark_writer` - Schreibrechte auf Watermarks

## Watermark-Tabelle Schema

Die Tabelle `datadog_watermarks` speichert den letzten verarbeiteten Timestamp pro View:

```sql
CREATE TABLE datadog_watermarks (
  view_fqdn STRING NOT NULL,                    -- z.B. "project.dataset.view"
  last_processed_timestamp TIMESTAMP NOT NULL,  -- Letzter gesendeter Timestamp
  updated_at TIMESTAMP                          -- Wann der Watermark aktualisiert wurde
)
```

## Architektur v2 vs. v1

Dieses Modul verwendet **Architektur v2** (HTTP API):

| Aspekt | v1 (Datadog Agent) | v2 (HTTP API) |
|--------|-------------------|---------------|
| Image | `custom-dd-agent` | `datadog-feed` |
| Größe | ~512MB | ~128MB |
| CPU | 1000m | 500m |
| Memory | 512Mi | 256Mi |
| Timestamp | Empfangszeit (now) | Korrekt aus BigQuery |
| Backdating | ❌ | ✅ (bis 1h) |
| Duplikate | Alle Zeilen | Nur neue (Watermark) |

## Deployment

### Voraussetzungen

1. Docker Image muss in Artifact Registry gepusht sein:
   ```bash
   cd services/datadog-agent
   docker build -t europe-west1-docker.pkg.dev/data-governance-hub/observability-agents/datadog-feed:latest .
   docker push europe-west1-docker.pkg.dev/data-governance-hub/observability-agents/datadog-feed:latest
   ```

2. Datadog API Key muss als Secret existieren:
   ```bash
   echo -n "your-api-key" | gcloud secrets create datadog-api-key --data-file=-
   ```

### Terraform Apply

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

## Troubleshooting

### Service startet nicht

1. Image existiert im Repository?
   ```bash
   gcloud artifacts docker images list europe-west1-docker.pkg.dev/data-governance-hub/observability-agents
   ```

2. Health Check prüfen:
   ```bash
   gcloud run services describe gov-bq-datadog --region=europe-west1
   ```

### Keine Metriken in Datadog

1. Cloud Run Logs prüfen:
   ```bash
   gcloud run services logs read gov-bq-datadog --region=europe-west1 --limit=50
   ```

2. Watermark-Tabelle prüfen:
   ```sql
   SELECT * FROM `data-governance-hub.obs_4_monitoring.datadog_watermarks`
   ```

3. Views haben Daten?
   ```sql
   SELECT COUNT(*), MAX(metric_timestamp) 
   FROM `data-governance-hub.obs_1_myposter_data_hub_eu.local_datadog_feed`
   ```

### Watermark zurücksetzen

```sql
-- Alle Watermarks löschen (nächster Lauf holt letzte Stunde)
DELETE FROM `data-governance-hub.obs_4_monitoring.datadog_watermarks`
WHERE TRUE;
```
