# Terraform Governance Infrastructure

## 🎯 Übersicht

Dieses Terraform-Projekt verwaltet die Governance-Infrastruktur für BigQuery-Datasets über ein **Inventory-System**.

Es erstellt automatisch:
- **Datasets** für Monitoring-Logs (werden niemals gelöscht - `prevent_destroy`)
- **Service Accounts** für Monitoring-Jobs (werden normal verwaltet)
- **Freshness-** und **Data-Quality-Jobs** (werden normal verwaltet)

## 🚀 Quick Start

```bash
cd terraform

# Standard Terraform-Workflow
terraform plan
terraform apply
```

**Das war's!** Keine Wrapper, keine Import-Scripts mehr nötig.

## 📋 Wichtige Konzepte

### Dataset-Persistenz

**Problem:** Wenn alle Tabellen eines Projekts aus `tables/` entfernt werden, will Terraform die zugehörigen Datasets löschen.

**Lösung:** 
- Datasets haben `lifecycle { prevent_destroy = true }`
- Terraform kann sie niemals löschen
- Beim Re-Onboarding werden sie automatisch wieder importiert

**Wichtig:** Nur **Datasets** bleiben persistent! Service Accounts, Tabellen und Monitoring-Jobs werden normal gelöscht.

### Inventory-System

Die Datei [`../tables/projects.yaml`](../tables/projects.yaml) definiert alle Governance-Projekte.
Terraform liest diese Datei und erstellt die entsprechende Infrastruktur.

**Validation:**
```bash
# Lokale Prüfung
python ../scripts/validate_inventory.py

# Läuft automatisch in CI/CD
```

## 🔧 Workflow-Beispiele

### Szenario 1: Neues Projekt onboarden

```bash
# 1. Neue table YAML erstellen
echo "..." > ../tables/new-project/table.yaml

# 2. Terraform mit Wrapper ausführen
./tf.sh plan   # Dataset wird automatisch erstellt
./tf.sh apply
```

### Szenario 2: Alle Tabellen eines Projekts entfernen

```bash
# 1. Alle YAMLs für 'old-project' löschen
rm -rf ../tables/old-project/

# 2. Terraform mit Wrapper ausführen
./tf.sh plan   # Zeigt: Service Accounts & Jobs werden gelöscht
./tf.sh apply  # Dataset bleibt bestehen (prevent_destroy)
```

### Szenario 3: Projekt wieder hinzufügen (Re-Onboarding)

```bash
# 1. Neue table YAML für 'old-project' erstellen
echo "..." > ../tables/old-project/new-table.yaml

# 2. Terraform mit Wrapper ausführen
./tf.sh plan   # Wrapper importiert automatisch das bestehende Dataset
               # Erstellt Service Account neu
./tf.sh apply
```

## 🐛 Troubleshooting

### Fehler: "Dataset already exists"

**Ursache:** Dataset existiert physisch, aber Terraform will es neu erstellen.

**Lösung:** Projekt zur [`../tables/projects.yaml`](../tables/projects.yaml) hinzufügen und `terraform apply` ausführen.

### Fehler: "Error when reading or editing Dataset: resourceInUse"

**Ursache:** Terraform versucht, ein Dataset zu löschen, das noch in Verwendung ist.

**Lösung:** Das sollte durch `prevent_destroy = true` verhindert werden. Falls der Fehler trotzdem auftritt:
1. Prüfe, ob `prevent_destroy` im Dataset korrekt gesetzt ist
2. Führe `terraform refresh` aus
3. Kontaktiere das Team

### Validation schlägt fehl

**Ursache:** Tabellen referenzieren Projekt, das nicht in [`../tables/projects.yaml`](../tables/projects.yaml) existiert.

**Lösung:**
```bash
# Zeigt fehlende Projekte an
python ../scripts/validate_inventory.py

# Füge Projekt zu tables/projects.yaml hinzu
```

## 📁 Verzeichnisstruktur

```
terraform/
├── main.tf                  # Hauptkonfiguration
├── variables.tf             # Variablen
├── backend.tf               # State-Backend
├── versions.tf              # Provider-Versionen
├── QUICKFIX.md              # Sofort-Hilfe bei Fehlern
└── modules/
    ├── governance_core/     # Dataset, SA, Tabellen, Views
    ├── freshness/           # Freshness-Monitoring (siehe README.md)
    ├── data_quality/        # Data-Quality-Checks
    └── observability_agent/ # Datadog Metrics Feed (siehe README.md)

tables/
├── projects.yaml            # Governance Projects Inventory ⭐
└── <project>/               # Table-Konfigurationen
    └── <dataset>/
        └── table.yaml

scripts/
└── validate_inventory.py    # Validation (läuft in CI)
```

## 🔐 Berechtigungen

Terraform apply benötigt:
- `roles/bigquery.admin` auf Governance-Projekt
- `roles/iam.serviceAccountAdmin` auf Governance-Projekt
- `roles/dataplex.admin` auf Governance-Projekt
- Lesezugriff auf Source-Projekte (für Dataset-Location-Lookup)

## 🎓 Best Practices

1. **Inventory zuerst:** Projekte IMMER zu [`../tables/projects.yaml`](../tables/projects.yaml) hinzufügen, bevor Tabellen-YAMLs erstellt werden
2. **Validierung nutzen:** `python ../scripts/validate_inventory.py` vor jedem Commit
3. **Datasets niemals manuell löschen:** Sie sind für die Historie wichtig
4. **Status `archived` nutzen:** Statt Projekte zu löschen, auf `archived` setzen
5. **Bei Problemen:** Siehe [QUICKFIX.md](QUICKFIX.md) oder [Playbook](../framework/05_PLAYBOOKS/governance_resource_management.md)

## 📚 Weitere Dokumentation

- [Konzept](../framework/01_CONCEPT.md) - Inkl. Latency-Berechnung v2.0
- [Architektur](../framework/02_ARCHITECTURE.md) - Threshold-Formeln
- [Freshness Modul](./modules/freshness/README.md) - Detaillierte Doku zur Latency-Berechnung
- [Playbook: Governance Resource Management](../framework/05_PLAYBOOKS/governance_resource_management.md)
- [Hauptprojekt README](../README.md)