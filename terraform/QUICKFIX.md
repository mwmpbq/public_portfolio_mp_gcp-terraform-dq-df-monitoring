# ⚡ Quickfix: Aktueller prevent_destroy Fehler

## Problem

```
Error: Instance cannot be destroyed
Resource module.governance_sets["kartenliebe-data-hub-EU"].google_bigquery_dataset.obs_dataset has
lifecycle.prevent_destroy set, but the plan calls for this resource to be destroyed.
```

## Ursache

Terraform versucht, die Governance-Datasets zu löschen (weil vermutlich keine Tabellen mehr in `tables/` existieren), aber `prevent_destroy` verhindert das.

## Sofortige Lösung

### Schritt 1: Entferne Module aus dem State (Datasets bleiben physisch)

```bash
cd terraform

# Für jedes betroffene Projekt:
terraform state rm 'module.governance_sets["kartenliebe-data-hub-EU"]'
terraform state rm 'module.governance_sets["myposter-data-hub-EU"]'
```

### Schritt 2: Prüfe Inventory

```bash
# Stelle sicher, dass Projekte in tables/projects.yaml existieren
cat ../tables/projects.yaml
```

### Schritt 3: Terraform Apply

```bash
terraform plan   # Prüfe was passiert
terraform apply
```

**Ergebnis:** Terraform erstellt Governance-Infrastruktur basierend auf Inventory.

---

## Dauerhafte Lösung (Inventory-System)

Wir haben jetzt ein Inventory-System implementiert:

### Schritt 1: Prüfe `../tables/projects.yaml`

```bash
cat ../tables/projects.yaml
```

Die Datei enthält deine Projekte:

```yaml
governance_sets:
  - key: kartenliebe-data-hub-EU
    project_id: kartenliebe-data-hub
    location: EU
    status: active
    
  - key: myposter-data-hub-EU
    project_id: myposter-data-hub
    location: EU
    status: active
```

### Schritt 2: Validierung (optional)

```bash
cd ..
python scripts/validate_inventory.py
cd terraform
```

### Schritt 3: Terraform Plan & Apply

```bash
terraform plan   # Prüfe was passiert
terraform apply
```

**Was passiert:**
- Terraform liest `../tables/projects.yaml`
- Projekte bleiben immer in der Konfiguration
- Keine automatischen Löschversuche mehr

---

## Workflow ab jetzt

### Neues Projekt hinzufügen:

1. **ERST** Projekt zu `tables/projects.yaml` hinzufügen:
```yaml
  - key: new-project-EU
    project_id: new-project
    location: EU
    status: active
    description: "Beschreibung"
```

2. **DANN** Tabellen-YAMLs erstellen
3. `terraform apply` ausführen

### Projekt archivieren (keine aktiven Tabellen mehr):

1. Status in `tables/projects.yaml` ändern:
```yaml
  - key: old-project-EU
    project_id: old-project
    location: EU
    status: archived  # <-- Geändert
```

2. `terraform apply`
   - Service Account wird gelöscht
   - Monitoring-Jobs werden gelöscht
   - **Dataset bleibt bestehen** (mit allen historischen Daten)

### Projekt reaktivieren:

1. Status zurück auf `active` setzen
2. `terraform apply`
   - Service Account wird neu erstellt
   - Monitoring-Jobs werden neu erstellt
   - Dataset wird wiederverwendet

---

## Validation

Prüfe vor `terraform apply`, ob alle Projekte in der Inventory sind:

```bash
python scripts/validate_inventory.py
```

Dieser Check läuft auch automatisch in der CI/CD-Pipeline!

---

## Hilfe

Bei weiteren Fragen siehe:
- [terraform/README.md](README.md)
- [framework/05_PLAYBOOKS/governance_resource_management.md](../framework/05_PLAYBOOKS/governance_resource_management.md)