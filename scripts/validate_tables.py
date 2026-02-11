import yaml
import os
import sys
import glob

# --- KONFIGURATION ---
REPO_ROOT = "."
DEFAULTS_FILE = os.path.join(REPO_ROOT, "defaults/defaults.yaml")
TABLES_DIR = os.path.join(REPO_ROOT, "tables")

def validate_defaults(filepath):
    """Prüft die globale Policy Datei (defaults.yaml) auf Struktur."""
    errors = []
    try:
        with open(filepath, 'r') as f:
            data = yaml.safe_load(f)
        if not data: return ["Defaults Datei ist leer."]
        if 'tier_defaults' not in data: return ["Root-Element 'tier_defaults' fehlt."]
        
        tiers = data['tier_defaults']
        for t in [1, 2, 3]:
            if t not in tiers: errors.append(f"Tier {t} fehlt in den Defaults.")
    except Exception as e:
        return [f"Syntax Fehler in defaults.yaml: {str(e)}"]
    return errors

def validate_table_config(filepath, data):
    """Prüft eine einzelne Tabellen-YAML gegen Governance-Regeln."""
    errors = []
    # Fallback ID, falls Syntax kaputt ist
    table_id = data.get('id', os.path.basename(filepath))

    # 1. Pflichtfelder
    required_fields = ['id', 'description', 'tier', 'product_owner', 'key_stakeholder']
    for field in required_fields:
        if field not in data: errors.append(f"MISSING FIELD: '{field}' ist Pflicht.")

    # 2. Tier 1 Strictness
    if data.get('tier') == 1:
        if 'pii' not in data: 
            errors.append(f"TIER 1 VIOLATION: 'pii' (true/false) fehlt.")
        if not data.get('product_owner', {}).get('email'): 
            errors.append(f"TIER 1 VIOLATION: 'product_owner.email' fehlt.")

    # 3. Logic: Inbound vs Outbound (XOR)
    has_out = 'outbound_sla' in data
    has_in = 'inbound_contract' in data
    if has_out and has_in: 
        errors.append(f"LOGIC ERROR: Beides definiert (outbound & inbound). Nur eins erlaubt.")
    if not has_out and not has_in: 
        errors.append(f"LOGIC ERROR: Weder outbound noch inbound definiert.")

    # 4. FinOps: Scan Scope
    active_block = data.get('outbound_sla') or data.get('inbound_contract')
    if active_block and 'correctness' in active_block:
        correctness = active_block['correctness']
        if 'scan_scope' not in correctness:
             errors.append(f"FINOPS VIOLATION: 'correctness' Block fehlt 'scan_scope' (Partitioning).")
        else:
            scope = correctness['scan_scope']
            if 'granularity' not in scope or 'offset' not in scope:
                errors.append(f"FINOPS VIOLATION: 'scan_scope' unvollständig (benötigt granularity & offset).")

    return [f"[{table_id}] {e}" for e in errors]

def main():
    # Force UTF-8 output for Windows terminals
    if sys.platform == "win32":
        sys.stdout.reconfigure(encoding='utf-8')
        sys.stderr.reconfigure(encoding='utf-8')

    print("🚀 Starte Governance Validierung...")
    all_errors = []

    # SCHRITT 1: Defaults prüfen
    if os.path.exists(DEFAULTS_FILE):
        errs = validate_defaults(DEFAULTS_FILE)
        if errs: all_errors.extend([f"DEFAULTS: {e}" for e in errs])
    else:
        all_errors.append(f"CRITICAL: {DEFAULTS_FILE} nicht gefunden!")

    # SCHRITT 2: Tabellen prüfen
    files = glob.glob(os.path.join(TABLES_DIR, "**/*.yaml"), recursive=True)
    if files:
        print(f"🔍 Prüfe {len(files)} Tabellen-Configs...")
        for filepath in files:
            try:
                with open(filepath, 'r') as f:
                    data = yaml.safe_load(f)
                    # Support für 'tables' Liste (Master Template) oder Einzel-Objekt
                    if 'tables' in data and isinstance(data['tables'], list):
                        for t in data['tables']: all_errors.extend(validate_table_config(filepath, t))
                    elif isinstance(data, dict):
                        all_errors.extend(validate_table_config(filepath, data))
            except Exception as e:
                all_errors.append(f"ERROR {filepath}: {e}")
    else:
        print("⚠️  Keine Tabellen-Configs gefunden.")

    # SCHRITT 3: Auswertung
    if all_errors:
        print(f"\n❌ VALIDIERUNG FEHLGESCHLAGEN ({len(all_errors)} Fehler):")
        for err in all_errors: print(f"   🔴 {err}")
        sys.exit(1) # Fail CI
    else:
        print("\n✅ Validierung erfolgreich.")
        sys.exit(0) # Pass CI

if __name__ == "__main__":
    main()