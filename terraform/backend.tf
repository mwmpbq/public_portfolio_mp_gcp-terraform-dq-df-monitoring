terraform {
  backend "gcs" {
    bucket = "tf-state-data-governance-hub" # Der Bucket, den wir eben erstellt haben
    prefix = "terraform/state"              # Ordnerstruktur im Bucket
  }
}