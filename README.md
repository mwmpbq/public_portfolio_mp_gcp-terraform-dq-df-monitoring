# GCP Data Governance & Monitoring Framework

![Language](https://img.shields.io/badge/Python-3.9+-blue?logo=python&logoColor=white)
![IaC](https://img.shields.io/badge/Terraform-1.5+-844FBA?logo=terraform&logoColor=white)
![Framework](https://img.shields.io/badge/Dataform-Core-orange?logo=google-cloud&logoColor=white)
![Cloud](https://img.shields.io/badge/Google_Cloud-Platform-red?logo=google-cloud&logoColor=white)
![CI/CD](https://img.shields.io/badge/GitHub_Actions-CI-2088FF?logo=github-actions&logoColor=white)

> [!NOTE]
> This repository represents a polished and refactored excerpt of a private project originally developed in the past. It has been cleaned and migrated to a fresh repository for portfolio presentation purposes.

A robust governance and monitoring framework designed for Google Cloud Platform (GCP) data pipelines. This project enforces data quality standards, SLA compliance, and schema governance across Dataform projects using automated CI/CD checks and standardized configuration policies.

---

## 📋 Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Technology Stack](#technology-stack)
- [Installation](#installation)
- [Configuration](#configuration)
- [Deployment](#deployment)
- [Local Development](#local-development)
- [Observability](#observability)
- [Error Handling](#error-handling)
- [Security](#security)

## Overview

In modern data platform engineering, maintaining data quality and consistency across decentralized teams is a major challenge. This framework solves that by implementing a **Policy-as-Code** approach. It allows Data Engineers and Product Owners to define SLAs, data contracts, and quality checks in simple YAML configurations, which are then enforced automatically before any code is merged.

### AI-Driven Workflow Automation

The `ai_context/` directory contains blueprints and prompts designed for **AI-assisted YAML generation**. This enables:

*   **Coding Agents**: Use the blueprints to auto-generate table configurations from natural language requirements.
*   **Jira Integration**: Automate the workflow: `Jira Requirement → AI Agent → YAML Configuration → Pull Request`.
*   **Consistency**: Ensures all generated configs follow governance standards without manual templating.

This approach dramatically reduces onboarding time for new data assets and minimizes human error in policy definition.

### Design Principles

A core tenet of this framework is **tool and platform agnosticism**:

*   **Cloud Portability**: While implemented on GCP, the YAML-based policy definitions are cloud-neutral. The same governance logic could be adapted to AWS, Azure, or Snowflake with minimal changes to the validation layer.
*   **Monitoring Flexibility**: The observability layer (currently Datadog) is decoupled via standardized views. Switching to Grafana, Prometheus, or any other monitoring tool requires only updating the agent module—policies remain unchanged.
*   **Future-Proof**: By separating policy (YAML) from execution (Terraform/Python), the framework can evolve with the ecosystem without rewriting governance rules.

### Future Vision: Metadata Hub

This repository is architected to serve as a **centralized metadata hub** for the entire data platform:

*   **Data Catalog Integration**: Table YAMLs can be ingested by tools like DataHub, Amundsen, or Atlan to populate lineage and ownership metadata.
*   **Cross-Platform Governance**: Extend beyond BigQuery to govern Dataproc jobs, Cloud Functions, or even external APIs.
*   **Semantic Layer**: The `dictionary/` already provides a foundation for a company-wide business glossary, which could power BI tools and data discovery platforms.

## Architecture

The system operates as a gatekeeper within the CI/CD pipeline:

1.  **Definition**: Data Owners define table metadata, SLAs, and quality rules in `tables/**/*.yaml`.
2.  **Validation**: On every Pull Request, the `ci_governance.yml` workflow triggers the validation engine (`scripts/validate_tables.py`).
3.  **Enforcement**: The script validates:
    *   Structural integrity required by the global `defaults.yaml`.
    *   Business logic checks (e.g., Tier 1 requires PII declarations).
    *   FinOps compliance (e.g., scan scopes for cost control).
4.  **Feedback**: CI/CD fails with clear error messages if policies are violated, preventing bad data practices from reaching production.

## Technology Stack

*   **Language**: Python 3.9+ (Validation Logic)
*   **Configuration**: YAML (Policy Definitions)
*   **Infrastructure**: Terraform (Cloud-agnostic IaC)
*   **Orchestration**: GitHub Actions (CI/CD)
*   **Target Platform**: Google Cloud Platform (GCP), BigQuery, Dataform
*   **Observability**: Datadog (swappable via agent module)
*   **AI Tooling**: AI-assisted configuration generation via `ai_context/`

## Installation

To use the validation framework locally, minimal setup is required.

1.  Clone the repository.
2.  Install dependencies:
    ```bash
    pip install -r requirements.txt
    ```

## Configuration

### Global Defaults
The `defaults/defaults.yaml` file defines the standard behavior for different data tiers (e.g., Critical vs. Experimental).

### Table Definitions
Each data asset is defined in a YAML file under `tables/`. Example structure:

```yaml
id: "marketing_kpi"
tier: 1
product_owner:
  email: "team@example.com"
outbound_sla:
  correctness:
    scan_scope:
      granularity: "daily"
```

### Dictionary
Shared business terms are defined in `dictionary/` to ensure consistent naming conventions across the platform.

## Deployment

Deployment is handled via **GitHub Actions**. Use the provided workflow `.github/workflows/ci_governance.yml` to integrate this framework into your repository.

*   **Trigger**: Pull Requests to `master`.
*   **Action**: Runs `validate_tables.py` against changed files.

## Local Development

You can validate your configurations locally before pushing:

```bash
# Run the validation script
python scripts/validate_tables.py
```

The script adapts to your environment (automatically handling encoding on Windows).

## Observability

The validation script provides rich console output with emojis (🚀, ❌, ✅) to quickly identify the status of the checks.
*   **Success**: Returns exit code `0`.
*   **Failure**: Returns exit code `1` and lists specific errors per file.

## Error Handling

The framework uses aggressive error handling to ensure no invalid configuration passes silently.
*   **Syntax Errors**: Caught during YAML parsing.
*   **Logic Errors**: (e.g., defining both Inbound and Outbound contracts simultaneously) are flagged as specific "LOGIC ERROR".
*   **Policy Violations**: Flagged as "TIER VIOLATION" or "FINOPS VIOLATION".

## Security

*   **No Hardcoded Secrets**: Configuration is strictly metadata. Credentials are managed via `os.environ` and standard secret management patterns.
*   **PII Tagging**: Tier 1 datasets require explicit PII declarations, ensuring compliance with GDPR/data privacy standards.
