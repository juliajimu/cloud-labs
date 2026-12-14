# 🧪 Cloud Labs — Hands-on AWS & Infrastructure as Code

> **Curated collection of reproducible AWS labs** — from networking fundamentals to serverless architectures, containers, and security hardening.  
> Each lab is **infrastructure-as-code first**, versioned, tested, and documented.

---

## 📁 Repository Structure

```
cloud-labs/
├── 01-networking/              # VPC, Subnets, NAT, TGW, VPC Endpoints
│   ├── basic-vpc/
│   ├── multi-az-vpc/
│   ├── transit-gateway/
│   └── vpc-endpoints/
├── 02-compute/                 # EC2, Auto Scaling, Launch Templates
│   ├── ec2-basics/
│   ├── auto-scaling-group/
│   └── spot-fleet/
├── 03-serverless/              # Lambda, API Gateway, Step Functions, EventBridge
│   ├── lambda-basics/
│   ├── api-gateway-rest/
│   ├── api-gateway-http/
│   ├── step-functions-workflow/
│   └── eventbridge-rules/
├── 04-containers/              # ECS, EKS, Fargate, App Runner
│   ├── ecs-fargate-service/
│   ├── eks-cluster/
│   ├── eks-addons/
│   └── app-runner/
├── 05-data/                    # RDS, DynamoDB, ElastiCache, S3, Athena
│   ├── rds-postgres/
│   ├── dynamodb-table/
│   ├── elasticache-redis/
│   ├── s3-static-hosting/
│   └── athena-query/
├── 06-security/                # IAM, KMS, Secrets Manager, GuardDuty, Config
│   ├── iam-roles-policies/
│   ├── kms-encryption/
│   ├── secrets-manager/
│   ├── guardduty-setup/
│   └── aws-config-rules/
├── 07-observability/           # CloudWatch, X-Ray, Grafana, Prometheus
│   ├── cloudwatch-dashboards/
│   ├── xray-tracing/
│   ├── grafana-prometheus/
│   └── alerting-strategies/
├── 08-cicd/                    # CodePipeline, CodeBuild, GitHub Actions, ArgoCD
│   ├── codepipeline-basic/
│   ├── github-actions-aws/
│   └── argocd-gitops/
├── 09-genai-ml/                # Bedrock, SageMaker, Comprehend, Rekognition
│   ├── bedrock-claude/
│   ├── bedrock-titan-embeddings/
│   ├── sagemaker-notebook/
│   └── comprehend-pii/
└── 10-cost-optimization/       # CUR, Compute Optimizer, Trusted Advisor
    ├── cur-athena-dashboard/
    ├── compute-optimizer/
    └── savings-plans/
```

---

## 🚀 Quick Start

### Prerequisites
- **AWS CLI** configured (`aws configure` or `aws sso login`)
- **Terraform** ≥ 1.6
- **Python** 3.10+ (for validation scripts)
- **Make** (optional, for convenience commands)

### Deploy a Lab
```bash
# Navigate to any lab
cd 01-networking/basic-vpc

# Initialize Terraform
make init          # or: terraform init

# Plan (dry-run)
make plan          # or: terraform plan

# Apply
make apply         # or: terraform apply

# Destroy when done
make destroy       # or: terraform destroy
```

### Validate All Labs (CI-style)
```bash
# From repo root
make validate-all  # Runs terraform fmt, validate, and checkov on all labs
```

---

## 📋 Lab Template (every lab follows this)

```
lab-name/
├── main.tf              # Root module composition
├── variables.tf         # Input variables with descriptions
├── outputs.tf           # Useful outputs for chaining
├── versions.tf          # Provider & Terraform version constraints
├── providers.tf         # Provider config (aliases for multi-region/account)
├── locals.tf            # Computed values, naming conventions
├── data.tf              # Data sources (AMIs, AZs, etc.)
├── modules/             # Private submodules (if needed)
│   └── <submodule>/
├── examples/            # Example usages
│   └── complete/
├── test/                # Terratest / Terramate tests
│   └── *_test.go
├── .github/
│   └── workflows/
│       └── terraform.yml    # Lab-specific CI
├── docs/
│   ├── architecture.md      # Mermaid diagram + explanation
│   ├── decisions.md         # ADR log for this lab
│   └── runbook.md           # Operations: scale, debug, rotate
├── Makefile               # Convenience targets
├── .terraform-docs.yml    # Auto-generate docs from variables/outputs
├── .tflint.hcl            # Linting rules
├── .checkov.yaml          # Security scanning config
└── README.md              # Lab-specific: purpose, deploy, verify, clean
```

---

## 🔧 Tooling & Quality Gates

| Tool | Purpose | Config File |
|------|---------|-------------|
| **terraform fmt** | Formatting | — |
| **terraform validate** | Syntax validation | — |
| **tflint** | Linting (naming, unused, deprecation) | `.tflint.hcl` |
| **checkov** | Security & compliance scanning | `.checkov.yaml` |
| **tfsec** | Static security analysis | — |
| **terratest** | Integration testing (Go) | `test/*_test.go` |
| **terraform-docs** | Auto-generate README tables | `.terraform-docs.yml` |
| **pre-commit** | Local hooks | `.pre-commit-config.yaml` |

### Pre-commit Setup (one-time)
```bash
pip install pre-commit
pre-commit install
pre-commit run --all-files
```

---

## 🏷 Naming Conventions

| Resource | Pattern | Example |
|----------|---------|---------|
| **Terraform resources** | `<purpose>_<type>` | `vpc_main`, `sg_web`, `iam_role_lambda` |
| **Variables** | `snake_case`, prefixed by scope | `vpc_cidr`, `lambda_timeout` |
| **Outputs** | `snake_case`, descriptive | `vpc_id`, `lambda_arn` |
| **Tags** | `Environment`, `Owner`, `ManagedBy`, `CostCenter` | `Environment=lab`, `ManagedBy=terraform` |
| **S3 Buckets** | `<org>-<env>-<purpose>-<random>` | `edu-lab-tfstate-a1b2c3` |

---

## 🧪 Testing Strategy

### Unit (fast, no AWS)
```bash
# Syntax + linting
terraform fmt -check -recursive
terraform validate
tflint --recursive
checkov -d .
```

### Integration (requires AWS credentials)
```bash
# Terratest example (Go)
cd 01-networking/basic-vpc/test
go test -v -timeout 30m
```

### CI Pipeline (`.github/workflows/terraform.yml`)
```yaml
# Runs on every PR:
# 1. fmt + validate + tflint + checkov (all labs)
# 2. Plan on changed labs only
# 3. Comment plan summary on PR
# 4. Require approval for apply (manual dispatch)
```

---

## 📚 Documentation Standards

Every lab **must** include:

1. **`README.md`** — Purpose, architecture diagram (Mermaid), deploy steps, verification, cleanup, cost estimate
2. **`docs/architecture.md`** — Detailed diagram + component explanation
3. **`docs/decisions.md`** — ADR log (see [ADR template](docs/adr-template.md))
4. **`docs/runbook.md`** — Day-2 ops: scaling, debugging, secret rotation, backup/restore

### Mermaid Diagram Example
```mermaid
graph TB
    subgraph VPC[VPC 10.0.0.0/16]
        subgraph Public[Public Subnets]
            NAT[NAT Gateway]
            ALB[ALB]
        end
        subgraph Private[Private Subnets]
            EC2[EC2 / ECS]
            RDS[(RDS)]
        end
    end
    IGW[IGW] --> Public
    NAT --> IGW
    ALB --> Private
    EC2 --> RDS
```

---

## 💰 Cost Awareness

| Lab Category | Estimated Monthly Cost (us-east-1) | Notes |
|--------------|-----------------------------------|-------|
| Networking (VPC, TGW) | $5–15 | NAT Gateway ~$45/mo if running 24/7 |
| Compute (EC2, ASG) | $10–50 | Use Spot + stop after lab |
| Serverless (Lambda, API GW) | $0–5 | Free tier covers most labs |
| Containers (EKS) | $70+ | Cluster ~$73/mo + nodes — **destroy after** |
| Data (RDS, DynamoDB) | $5–30 | Delete snapshots |
| GenAI (Bedrock) | $1–20 | Pay per token — monitor usage |

> ⚠️ **Always run `make destroy` after finishing a lab.**  
> Set AWS Budget alerts at $10/25/50.

---

## 🤝 Contributing

1. Fork → Create lab in appropriate category
2. Follow the **Lab Template** structure exactly
3. Add tests (at least `terraform validate` + `tflint`)
4. Update this README's structure table
5. Open PR with: **Lab name**, **AWS services used**, **Estimated cost**, **Learning objective**

---

## 📖 Learning Path (Suggested Order)

| Phase | Labs | Goal |
|-------|------|------|
| **1. Foundations** | 01-networking → 02-compute → 05-data | Core AWS primitives |
| **2. Serverless First** | 03-serverless → 09-genai-ml | Event-driven, pay-per-use |
| **3. Containers** | 04-containers → 08-cicd (ArgoCD) | Kubernetes on AWS |
| **4. Operations** | 06-security → 07-observability → 10-cost-optimization | Production readiness |

---

## 🔗 Related Repos

- [`infra-as-code`](https://github.com/tu-usuario/infra-as-code) — Reusable Terraform modules extracted from these labs
- [`ai-automation`](https://github.com/tu-usuario/ai-automation) — GenAI applied to cloud operations
- [`eks-gitops-lab`](https://github.com/tu-usuario/eks-gitops-lab) — Full EKS + ArgoCD + Observability stack

---

## 📄 License

MIT License — Use freely for learning, teaching, and building.  
**Not for production use without review.** See individual labs for third-party licenses.

---

> **⭐ Star this repo** if it helps your cloud journey!  
> **🐛 Issues welcome** — broken labs, missing docs, new lab requests.  
> **💡 Discussions** — ask questions, share variations, propose improvements.