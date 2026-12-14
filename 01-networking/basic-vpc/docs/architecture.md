# Architecture Deep-Dive: Basic VPC Lab

> Detailed component breakdown, data flows, and design rationale.

---

## 🎯 Design Principles

1. **High Availability First** — Every component deployed across ≥2 AZs
2. **Least Privilege Networking** — Database subnets have **zero** internet access
3. **Observability Built-In** — Flow logs, structured naming, consistent tagging
4. **Cost Awareness** — Gateway endpoints (free) preferred over interface endpoints
5. **Extensibility** — Outputs designed for consumption by downstream labs

---

## 🔧 Component Details

### VPC (`aws_vpc.main`)
- **CIDR**: `10.0.0.0/16` (65,536 IPs) — allows growth, peering flexibility
- **DNS Hostnames/Support**: Enabled — required for RDS, ELB, VPC Endpoints
- **Tenancy**: Default — dedicated tenancy adds cost, not needed for labs

### Subnet Strategy (cidrsubnet-based)

```
VPC: 10.0.0.0/16
│
├─ Public (bits 16-19 = 0-3):     10.0.0.0/20,  10.0.16.0/20,  10.0.32.0/20  (4096 IPs each)
├─ Private (bits 16-19 = 4-7):    10.0.64.0/20, 10.0.80.0/20,  10.0.96.0/20  (4096 IPs each)
└─ Database (bits 16-19 = 8-11):  10.0.128.0/20, 10.0.144.0/20, 10.0.160.0/20 (4096 IPs each)
```

**Why /20 subnets?**
- 4,094 usable IPs per subnet — ample for ENIs, Lambda, RDS, EKS nodes
- 16 possible /20s in a /16 — we use 9 max (3 AZs × 3 tiers), leaving room for future tiers (e.g., `edge`, `mgmt`, `shared`)
- Aligns with AWS best practice: "Use /20 or larger for subnets" (VPC CNI needs /20+ for EKS)

### NAT Gateway — One Per AZ

```
Private Subnet AZ1 → NAT Gateway AZ1 → IGW
Private Subnet AZ2 → NAT Gateway AZ2 → IGW
Private Subnet AZ3 → NAT Gateway AZ3 → IGW
```

**Why not single NAT?**
- **AZ failure = total internet loss for private workloads** in other AZs
- **Cost**: ~$32/mo per NAT (us-east-1) — acceptable for lab, critical for prod
- **Route Tables**: One private RT per AZ → respective NAT (not shared)

### VPC Endpoints

| Type | Services | Cost | Use Case |
|------|----------|------|----------|
| **Gateway** | S3, DynamoDB | **Free** | Data plane access — no ENI, no hourly charge |
| **Interface** | SSM, Logs, Secrets Manager, ECR, EC2, KMS | $0.01/hr/AZ | Control plane — private API access without NAT |

**Interface Endpoint Security Group** allows HTTPS (443) from VPC CIDR only.

### VPC Flow Logs

- **Destination**: CloudWatch Logs (not S3) — easier querying for labs
- **Traffic Type**: `ALL` (accept + reject) — security analysis
- **Retention**: 30 days — configurable via variable
- **IAM Role**: Dedicated role with minimal `logs:*` permissions

---

## 🔄 Data Flows

### 1. Public Workload → Internet
```
EC2 (public subnet) → IGW → Internet
```
- Security Group controls inbound
- Network ACL: default allow all (stateless)

### 2. Private Workload → Internet (Updates, APIs)
```
EC2 (private subnet) → NAT Gateway (same AZ) → IGW → Internet
```
- Source IP = NAT Gateway EIP
- Return traffic routed via private RT → NAT → private subnet

### 3. Private Workload → AWS Services (S3, DynamoDB)
```
EC2 (private subnet) → Gateway Endpoint → S3/DDB (AWS backbone)
```
- **No NAT, no IGW, no data transfer charges**
- Route table has prefix list route for `com.amazonaws.region.s3`

### 4. Private Workload → AWS Control Plane (SSM, Secrets Manager)
```
EC2 (private subnet) → Interface Endpoint ENI (private subnet) → Service
```
- DNS resolves to private IP of endpoint ENI
- Traffic stays in VPC → AWS backbone

### 5. Database Subnet → Anywhere
```
RDS (database subnet) → **NO ROUTE TO INTERNET**
```
- Database RT has only local VPC route
- Access only from private subnets (SG: private SG → database SG on port 5432)

---

## 🏷 Tagging Strategy

Every resource gets:
```hcl
common_tags = {
  Project     = "edu-lab"
  Environment = "lab"
  ManagedBy   = "terraform"
  Lab         = "basic-vpc"
  Owner       = "edu"
  CostCenter  = "learning"
  Repository  = "github.com/edu/cloud-labs"
}
```

**Additional per-resource tags:**
- `Name` = `${name_prefix}-<resource-type>-<qualifier>`
- Kubernetes tags for future EKS: `kubernetes.io/cluster/<name> = "shared"`

---

## 🔐 Security Baseline

| Control | Implementation |
|---------|----------------|
| **Network Segmentation** | 3-tier subnets (public/private/database) |
| **No Direct Internet to Private** | NAT Gateway only — no IGW route in private RT |
| **No Internet to Database** | Database RT has no 0.0.0.0/0 route |
| **Flow Logs** | All traffic (accept/reject) → CloudWatch |
| **Private AWS Access** | Gateway + Interface endpoints — no NAT traversal |
| **Least Privilege IAM** | Flow logs role: only `logs:PutLogEvents` etc. |
| **Encryption in Transit** | Interface endpoints use TLS 1.2+ |
| **Default SG** | Restrictive — only VPC CIDR on 443 for endpoints |

---

## 📈 Scaling Considerations

| Dimension | Current | Scale Path |
|-----------|---------|------------|
| **AZs** | 2-3 | Increase `az_count` (max 3 for most regions) |
| **Subnet Size** | /20 (4K IPs) | Use /18 or /19 if needed (reduces total subnets) |
| **NAT Gateways** | 1/AZ | Fixed — 1 per AZ for HA |
| **Interface Endpoints** | 7 | Add more via `interface_endpoint_services` variable |
| **Flow Log Volume** | ~10 GB/mo | Increase retention, add Athena partitioning |
| **Peering/Transit Gateway** | None | Add TGW attachment in new `01-networking/transit-gateway` lab |

---

## 🔗 Integration Points (Downstream Labs)

This VPC exports via `outputs.tf`:
- `vpc_id` — for all resources needing VPC
- `private_subnet_ids` — for EC2, RDS, ECS, Lambda, EKS nodes
- `public_subnet_ids` — for ALB, NAT, bastion, VPN
- `database_subnet_ids` — for RDS, ElastiCache, Redshift
- `vpc_endpoint_*_id` — for verifying endpoint connectivity
- `flow_logs_group_arn` — for log subscription filters, Athena

**Consumption Pattern:**
```hcl
data "terraform_remote_state" "vpc" {
  backend = "s3"
  config = { bucket = "tfstate-bucket", key = "01-networking/basic-vpc/terraform.tfstate" }
}

resource "aws_db_subnet_group" "rds" {
  subnet_ids = data.terraform_remote_state.vpc.outputs.database_subnet_ids
}
```

---

## 🎨 Diagram Source (Mermaid)

The architecture diagram in `README.md` is the source of truth. Edit there, not here.

```mermaid
%% Copy from README.md for editing
```

---

## 📝 Related ADRs

See `docs/decisions.md` for Architecture Decision Records:
- ADR-001: CIDR Allocation Strategy (/20 subnets via cidrsubnet)
- ADR-002: One NAT Gateway Per AZ (HA over cost)
- ADR-003: Gateway Endpoints Over Interface for S3/DDB
- ADR-004: Flow Logs to CloudWatch (vs S3)
- ADR-005: Database Subnet Tier with Zero Internet