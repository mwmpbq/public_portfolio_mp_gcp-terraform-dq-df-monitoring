terraform {
  # "~> 1.6.0" bedeutet: Alles ab 1.6.0 bis (aber nicht inklusive) 1.7.0
  # Das garantiert Kompatibilität mit Ihrem DevOps Team.
  required_version = "~> 1.6.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}