# Architecture Decision Records (ADR) — Basic VPC Lab

> **Format**: Based on [Michael Nygard's ADR template](https://cognitect.com/blog/2011/11/15/documenting-architecture-decisions)
> **Statuses**: Proposed → Accepted → Superseded (if replaced)

---

## ADR-001: CIDR Allocation Strategy Using `cidrsubnet`

**Date**: 2024-01-15
**Status**: Accepted
**Deciders**: Edu (solo)
**Tags**: networking, cidr, terraform

### Context
Need a predictable, scalable way to allocate subnets within a VPC CIDR that:
- Supports 3 tiers (public, private, database) across up to 3 AZs
- Leaves room for future tiers (edge, management, shared services)
- Avoids manual CIDR calculation errors
- Works with any valid VPC CIDR (/16 to /20)

### Decision
Use Terraform's `cidrsubnet()` function with a fixed 4-bit extension:
```hcl
public_subnet_cidrs  = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, i)]
private_subnet_cidrs = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, i + 4)]
database_subnet_cidrs = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, i + 8)]
```

This creates /20 subnets from a /16 VPC, allocating:
- Indices 0-3: Public subnets (AZ0, AZ1, AZ2, reserved)
- Indices 4-7: Private subnets (AZ0, AZ1, AZ2, reserved)
- Indices 8-11: Database subnets (AZ0, AZ1, AZ2, reserved)
- Indices 12-15: Future tiers

### Consequences
**Positive**:
- Zero CIDR conflicts by construction
- Easy to add AZs (increment `az_count`)
- Easy to add tiers (use next index block)
- Works for any VPC CIDR size (validates via `cidrhost()`)

**Negative**:
- Fixed /20 subnet size — may be too large for small VPCs (/20 VPC only yields /24 subnets)
- Requires understanding of `cidrsubnet` bit math

**Mitigation**: Variable validation rejects VPC CIDR < /20 for 3 AZs.

---

## ADR-002: One NAT Gateway Per Availability Zone

**Date**: 2024-01-15
**Status**: Accepted
**Deciders**: Edu
**Tags**: networking, ha, cost, nat-gateway

### Context
Private subnets need internet access for updates, container images, external APIs.
Options:
1. Single NAT Gateway in one AZ (cheaper)
2. One NAT Gateway per AZ (HA)
3. NAT Instance (self-managed, cheaper but operational burden)

### Decision
Deploy **one NAT Gateway per AZ**, each in its respective public subnet, with a dedicated private route table per AZ pointing to its local NAT.

### Consequences
**Positive**:
- **AZ failure isolation**: Loss of AZ1 NAT only affects AZ1 private workloads
- **No cross-AZ data transfer charges** for NAT traffic (same AZ)
- **Predictable latency**: Traffic stays in AZ
- **Standard AWS best practice** for production workloads

**Negative**:
- **Cost**: ~$32/mo per NAT Gateway (us-east-1) × 2-3 AZs = $64-96/mo
- **Elastic IP cost**: $0.005/hr each when attached
- **Quota**: Default 5 NAT GW/AZ (usually fine)

**Mitigation**:
- Lab environments: destroy after use (`make destroy`)
- Set AWS Budget alert at $10
- Consider `enable_nat_gateway = false` variable for pure private labs

---

## ADR-003: Gateway Endpoints for S3 and DynamoDB

**Date**: 2024-01-15
**Status**: Accepted
**Deciders**: Edu
**Tags**: networking, vpc-endpoints, cost-optimization

### Context
Private workloads need access to S3 and DynamoDB.
Options:
1. NAT Gateway → Internet → Public S3/DDB endpoints (data transfer charges)
2. Gateway VPC Endpoints (free, prefix-list routing)
3. Interface VPC Endpoints ($0.01/hr/AZ, ENI-based)

### Decision
Use **Gateway VPC Endpoints** for S3 and DynamoDB exclusively.

### Consequences
**Positive**:
- **Zero hourly cost** — only standard S3/DDB request charges
- **No ENIs** — no IP consumption in subnets
- **Prefix list routes** in route tables — automatic, no DNS changes
- **Policy support** — restrict to specific buckets/tables via endpoint policy

**Negative**:
- **Region-locked** — only works for same-region buckets/tables
- **No VPC Endpoint Policies for cross-account** without additional config
- **Cannot use with IPv6** (as of 2024)

**Mitigation**: For cross-region or IPv6, add Interface Endpoints as supplement.

---

## ADR-004: Interface Endpoints for Control Plane Services

**Date**: 2024-01-15
**Status**: Accepted
**Deciders**: Edu
**Tags**: networking, vpc-endpoints, security, ssm

### Context
Private instances need access to AWS control plane APIs:
- Systems Manager (SSM) for session manager, run command
- CloudWatch Logs for agent logging
- Secrets Manager for secret retrieval
- ECR for container image pulls
- KMS for encryption operations

Options:
1. NAT Gateway → Internet → Public endpoints
2. Interface VPC Endpoints (PrivateLink)

### Decision
Deploy **Interface VPC Endpoints** for all control plane services used by private workloads.

Default set:
```hcl
interface_endpoint_services = [
  "com.amazonaws.${region}.ec2",
  "com.amazonaws.${region}.ecr.api",
  "com.amazonaws.${region}.ecr.dkr",
  "com.amazonaws.${region}.logs",
  "com.amazonaws.${region}.secretsmanager",
  "com.amazonaws.${region}.ssm",
  "com.amazonaws.${region}.ssmmessages"
]
```

### Consequences
**Positive**:
- **No internet exposure** for management traffic
- **Private DNS** — SDKs resolve to private IPs automatically
- **Security Group control** — restrict to VPC CIDR on 443
- **Required for SSM Session Manager** without public IPs

**Negative**:
- **Cost**: ~$7.20/mo per endpoint per AZ (us-east-1)
- **7 endpoints × 2 AZs = ~$100/mo** if running 24/7
- **ENI consumption** — 1 ENI per endpoint per AZ

**Mitigation**:
- Variable `enable_vpc_endpoints` to disable entirely
- Destroy after lab
- In prod: evaluate which endpoints are actually needed

---

## ADR-005: Database Subnet Tier with Zero Internet Access

**Date**: 2024-01-15
**Status**: Accepted
**Deciders**: Edu
**Tags**: networking, security, database, rds

### Context
RDS, ElastiCache, and other data stores should never have direct internet access.
Options:
1. Put in private subnets (have NAT route) — risk of misconfiguration
2. Dedicated database subnets with **no 0.0.0.0/0 route**

### Decision
Create a **third subnet tier (database)** with its own route table that has **only local VPC routes** — no NAT, no IGW, no endpoint routes.

### Consequences
**Positive**:
- **Defense in depth**: Even if SG misconfigured, no internet path exists
- **Compliance-friendly**: Meets "no direct internet" requirements
- **Clear separation**: Application vs data layer at network level
- **RDS requirement**: `DBSubnetGroup` needs subnets in ≥2 AZs

**Negative**:
- **More subnets to manage** (3 tiers × AZs)
- **Cannot use Systems Manager** on RDS instances (by design)
- **Patch management**: RDS handles patches; ElastiCache needs maintenance window

**Mitigation**:
- Route table association is explicit — hard to misconfigure
- For bastion access: use SSM Session Manager via private subnets → jump to DB

---

## ADR-006: Flow Logs to CloudWatch Logs (Not S3)

**Date**: 2024-01-15
**Status**: Accepted
**Deciders**: Edu
**Tags**: observability, flow-logs, cloudwatch, cost

### Context
VPC Flow Logs destination options:
1. **CloudWatch Logs** — per-GB ingestion, easy queries, metric filters
2. **S3** — cheaper storage, Athena partitioning, but more setup
3. **Kinesis Data Firehose** — streaming to OpenSearch, Splunk, etc.

### Decision
Send Flow Logs to **CloudWatch Logs** with 30-day retention.

### Consequences
**Positive**:
- **Immediate querying** via CloudWatch Logs Insights
- **Metric filters** → CloudWatch Alarms (e.g., rejected traffic spikes)
- **Subscription filters** → Lambda for real-time processing
- **Simpler IAM** — one log group, one role

**Negative**:
- **Cost**: $0.50/GB ingestion + $0.03/GB storage (vs S3 $0.023/GB)
- **Retention limit**: 10 years max (S3 unlimited)
- **No native partitioning** for Athena (use subscription filter → S3 if needed)

**Mitigation**:
- 30-day retention default (configurable)
- For long-term: add Lambda subscription filter → S3 → Athena
- Volume estimate: ~10 GB/mo for moderate lab traffic

---

## ADR-007: Terraform Backend Configuration via External Config

**Date**: 2024-01-15
**Status**: Accepted
**Deciders**: Edu
**Tags**: terraform, backend, state-management

### Context
Terraform state must be stored remotely for collaboration and locking.
Options:
1. Hardcode backend in `versions.tf` (not portable)
2. Use `-backend-config` at init time (flexible)
3. Use `backend.hcl` file (version-controlled, portable)

### Decision
**Do not hardcode backend** in `versions.tf`. Document required backend config in `README.md` and provide `backend.hcl.example`.

Users initialize with:
```bash
terraform init -backend-config=backend.hcl
```

### Consequences
**Positive**:
- **Repo portable** — works with any S3/DynamoDB backend
- **No secrets in repo** — backend.hcl is gitignored
- **CI-friendly** — inject backend config via environment

**Negative**:
- **Extra step** for new users (documented in README)
- **Easy to forget** — mitigated by Makefile `make init` wrapper

---

## ADR-008: Tag All Resources with Common Tags + Resource-Specific Name

**Date**: 2024-01-15
**Status**: Accepted
**Deciders**: Edu
**Tags**: terraform, tagging, governance, cost-allocation

### Context
Consistent tagging enables:
- Cost allocation (Cost Explorer, CUR)
- Automation (SSM, Config, Nuke)
- Security (GuardDuty, Security Hub)
- Governance (Resource Groups, Tag Policies)

### Decision
Define `local.common_tags` map applied via `provider "aws" { default_tags }` + explicit `Name` tag per resource.

```hcl
common_tags = {
  Project     = var.project_name
  Environment = var.environment
  ManagedBy   = "terraform"
  Lab         = "basic-vpc"
  Owner       = "edu"
  CostCenter  = "learning"
  Repository  = "github.com/edu/cloud-labs"
}
```

### Consequences
**Positive**:
- **100% coverage** — provider default_tags catches all resources
- **Cost allocation ready** — Project, Environment, CostCenter
- **Automation ready** — ManagedBy=terraform for drift detection
- **Audit trail** — Repository, Owner for accountability

**Negative**:
- **Provider default_tags limitation**: Some resources (e.g., `aws_vpc_endpoint` policy) don't inherit
- **Name tag duplication** — explicit per resource

**Mitigation**: Explicit `tags = merge(local.common_tags, { Name = ... })` on all resources.

---

## ADR-009: Kubernetes Tags on Subnets for Future EKS

**Date**: 2024-01-15
**Status**: Accepted
**Deciders**: Edu
**Tags**: networking, eks, kubernetes, future-proofing

### Context
EKS requires specific tags on subnets for ALB Controller, Cluster Autoscaler, and VPC CNI.

### Decision
Proactively tag **all subnets** with Kubernetes tags:
```hcl
"kubernetes.io/cluster/${local.name_prefix}" = "shared"
```
And tier-specific:
- Public: `"kubernetes.io/role/elb" = "1"`
- Private: `"kubernetes.io/role/internal-elb" = "1"`

### Consequences
**Positive**:
- **Zero refactoring** when adding `04-containers/eks-cluster` lab
- **Documents intent** — subnets are EKS-ready
- **No cost** — tags are free

**Negative**:
- **Slight noise** if never using EKS
- **Tag limit**: 50 tags/resource (we use ~10)

**Mitigation**: Negligible — tags are free and harmless.

---

## ADR-010: Makefile as Primary Developer Interface

**Date**: 2024-01-15
**Status**: Accepted
**Deciders**: Edu
**Tags**: developer-experience, make, terraform, ci

### Context
Terraform commands are verbose and repetitive. Developers need consistent, documented workflows.

### Decision
Provide a **Makefile** with standard targets in every lab:
```makefile
init validate fmt plan apply destroy docs lint scan test
```

### Consequences
**Positive**:
- **Consistent UX** across all labs
- **Self-documenting** — `make help` shows all targets
- **CI/CD alignment** — same targets used in GitHub Actions
- **Extensible** — add lab-specific targets (e.g., `make ssh`)

**Negative**:
- **Make dependency** — not on Windows by default (use `make` via Git Bash, WSL, or `just`)
- **Another file to maintain**

**Mitigation**: Document Windows alternatives in README. Keep Makefile simple and portable.

---

## How to Add a New ADR

1. Create new entry in this file with next number (ADR-011)
2. Use template:
   ```markdown
   ## ADR-XXX: Short Title

   **Date**: YYYY-MM-DD
   **Status**: Proposed | Accepted | Superseded
   **Deciders**: Names
   **Tags**: comma, separated

   ### Context
   What problem are we solving?

   ### Decision
   What did we choose?

   ### Consequences
   **Positive**: ...
   **Negative**: ...
   **Mitigation**: ...
   ```
3. Reference in `README.md` and `docs/architecture.md` if relevant
4. If superseding, update old ADR status and link to new one