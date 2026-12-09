
# Terraform Infrastructure

This repository manages GCP infrastructure with Terraform. The current configuration provisions one application assets bucket in a selected environment and stores Terraform state in GCS. It contains environment-specific inputs for `dev`, `stg`, and `prod`.

## Provisioned resources

The root module (`modules`) creates an application assets GCS bucket through `modules/app-bucket`:

- Globally unique name: `${app_prefix}-${environment}-assets`
- Location: `US`
- Storage class: `STANDARD`
- Object versioning enabled
- Uniform bucket-level access enabled
- Public access prevention enforced
- Terraform-managed labels plus the `environment`, `managed_by`, and `repository` labels
- Archived object lifecycle deletion based on `retained_versions`
- Optional force deletion of a non-empty bucket

The environment tfvars files currently use `app-1306` and the same example GCP project ID. Bucket settings differ by environment: `dev` retains 2 archived versions and allows force destruction; `stg` retains 3 and allows force destruction; `prod` retains 7 and disallows force destruction.

The Google provider targets `project_id` and defaults to `us-central1`. The provider region is an input even though the bucket itself is configured as the `US` multi-region.

## Layout

```text
modules/
  main.tf                 Root module and app-bucket module call
  variables.tf            Root input variables
  providers.tf            Google provider
  backend.tf              GCS backend declaration
  outputs.tf              Environment and bucket outputs
  app-bucket/
    main.tf               GCS bucket resource
    variables.tf
    outputs.tf
terraform-inputs/
  dev/dev.tfvars
  stg/stg.tfvars
  prod/prod.tfvars
.github/workflows/
  terraform-deploy-orchestrator.yaml
  terraform-env.yaml
  verify-gcp-wif.yml
```

## Environments and inputs

| Environment | Project input | Force destroy | Retained archived versions |
|---|---|---:|---:|
| `dev` | `project-8c227f98-6fe4-49f5-aa3` | `true` | 2 |
| `stg` | `project-8c227f98-6fe4-49f5-aa3` | `true` | 3 |
| `prod` | `project-8c227f98-6fe4-49f5-aa3` | `false` | 7 |

The root module accepts:

| Variable | Type | Default | Description |
|---|---|---|---|
| `project_id` | string | required | Target GCP project |
| `region` | string | `us-central1` | Google provider region |
| `environment` | string | required | Must be `dev`, `stg`, or `prod` |
| `app_prefix` | string | `app-1306` | Prefix used in the bucket name |
| `force_destroy` | bool | `false` | Permit deletion of a non-empty bucket |
| `retained_versions` | number | `3` | Number of newer archived versions used by the lifecycle rule |
| `labels` | map(string) | `{}` | Additional bucket labels |

The tfvars directory for an environment is loaded as one or more `*.tfvars` files during CI.

## Local validation and plan

Requirements:

- Terraform `~> 1.17`; `.terraform-version` pins `1.17.3`
- Google provider `~> 8.0`
- Google Cloud credentials and access to the configured state bucket for a remote-backend plan

Run formatting and backend-independent validation:

```bash
terraform fmt -check -recursive -diff
terraform -chdir=modules init -backend=false -input=false
terraform -chdir=modules validate
```

For a local plan against GCS state, initialize the selected environment and pass its tfvars:

```bash
terraform -chdir=modules init -input=false -reconfigure \
  -backend-config="bucket=tf-state-1306-dev" \
  -backend-config="prefix=terraform/state"

terraform -chdir=modules plan -input=false \
  -var-file="../terraform-inputs/dev/dev.tfvars"
```

Replace `dev` and `tf-state-1306-dev` for another environment. These commands require GCP authentication and an existing state bucket.

## GitHub Actions workflow

`terraform-deploy-orchestrator.yaml` runs static checks once and then promotes through a sequential environment range.

- **Pull requests to `main`**: plans the affected environments. Changes under `modules` or `.terraform-version` add `dev`; environment tfvars changes select those environments. The workflow has no apply mode for pull requests.
- **Manual dispatch**: choose `start_env`, `end_env`, `branch`, and `plan` or `apply`. The selected range must follow `dev -> stg -> prod` order.
- **Apply guardrails**: apply must be dispatched from `main` with `branch: main`. Production apply additionally requires `confirm_prod_apply: APPLY-PROD`.
- **Promotion**: `stg` starts only after `dev` succeeds or is skipped, and `prod` starts only after `dev` and `stg` succeed or are skipped.

For a plan, `terraform-env.yaml` initializes GCS state, runs `terraform plan -detailed-exitcode`, and publishes the summary. For apply, it:

1. Checks for a plan with changes.
2. Creates a labeled GitHub issue and waits for configured approvers to comment `approve`, `approved`, `lgtm`, or `yes`. `deny` or closing the issue halts the apply.
3. Uploads the binary plan and SHA-256 checksum to `gs://<state-bucket>/tfplans/<run-id>/<env>/`.
4. Downloads and verifies the exact artifacts, initializes the backend, and applies the saved plan.
5. Removes the plan artifacts after the apply attempt.

The reusable pipeline currently sets `min_approvals: 1`, allows one approval from the workflow initiator, and has 60/120/180-minute approval waits for dev/stg/prod respectively. These settings are workflow configuration, not a claim that a GitHub environment protection rule or stricter approval policy is already configured.

## Required external configuration

The workflows read GitHub repository or environment variables. Configure and verify these before running GCP operations:

| Name | Used for |
|---|---|
| `WIF_PROVIDER` | Workload Identity Federation provider resource |
| `WIF_SERVICE_ACCOUNT` | Base service account used by verification and environment resolution |
| `GCP_PROJECT_ID` | Base project used in the environment-resolution step |
| `TF_STATE_BUCKET` | Optional override; defaults to `tf-state-1306-<env>` |
| `WIF_SERVICE_ACCOUNT_DEV`, `WIF_SERVICE_ACCOUNT_STG`, `WIF_SERVICE_ACCOUNT_PROD` | Per-environment service account used for authentication |
| `GCP_PROJECT_ID_DEV`, `GCP_PROJECT_ID_STG`, `GCP_PROJECT_ID_PROD` | Per-environment GCP project used for authentication |
| `APPROVERS_DEV`, `APPROVERS_STG`, `APPROVERS_PROD` | Comma-separated GitHub users or teams allowed to approve apply |

In GCP, the configured Workload Identity pool/provider and service accounts must trust this repository's GitHub OIDC subject and grant the permissions needed for:

- Reading and writing `terraform/state` in each environment state bucket
- Uploading, reading, listing, and deleting plan objects under `tfplans/<run-id>/...`
- Managing the GCS bucket and reading project configuration

The repository does not prove that these WIF pools, providers, service accounts, IAM bindings, state buckets, GitHub variables, environment protection rules, or approver groups exist. Those resources must be created and the values confirmed in the GitHub environment used by the workflow.

The `Verify GCP WIF Authentication` workflow can be dispatched manually to check the OIDC claims and whether the configured base WIF variables authenticate to GCP.
