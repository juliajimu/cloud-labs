# Basic VPC Lab — Multi-AZ VPC with Public/Private Subnets

> **Foundation networking pattern** for all AWS workloads. Deploys a production-grade VPC with high availability, security, and observability built-in.

---

## 🎯 Learning Objectives

- [ ] Understand VPC CIDR planning and subnet design
- [ ] Implement multi-AZ architecture for high availability
- [ ] Configure NAT Gateway for private subnet internet access
- [ ] Set up VPC Flow Logs for network monitoring
- [ ] Enable VPC Endpoints for private AWS service access
- [ ] Apply infrastructure-as-code best practices (modules, variables, outputs)

---

## 🏗 Architecture

```mermaid
graph TB
    subgraph AWS[AWS Region: us-east-1]
        subgraph VPC[VPC 10.0.0.0/16]
            subgraph AZ1[us-east-1a]
                IGW[Internet Gateway]
                NAT1[NAT Gateway]
                Public1[Public Subnet\n10.0.0.0/20]
                Private1[Private Subnet\n10.0.16.0/20]
                DB1[Database Subnet\n10.0.32.0/20]
            end
            subgraph AZ2[us-east-1b]
                NAT2[NAT Gateway]
                Public2[Public Subnet\n10.0.1.0/20]
                Private2[Private Subnet\n10.0.17.0/20]
                DB2[Database Subnet\n10.0.33.0/20]
            end
            subgraph AZ3[us-east-1c]
                NAT3[NAT Gateway]
                Public3[Public Subnet\n10.0.2.0/20]
                Private3[Private Subnet\n10.0.18.0/20]
                DB3[Database Subnet\n10.0.34.0/20]
            end
        end

        S3[(S3)] --- VPCE1[Gateway Endpoint]
        DDB[(DynamoDB)] --- VPCE2[Gateway Endpoint]
        SSM[Systems Manager] --- VPCE3[Interface Endpoint]
        Logs[CloudWatch Logs] --- VPCE4[Interface Endpoint]
    end

    Internet((Internet)) --> IGW
    IGW --> Public1 & Public2 & Public3
    Public1 --> NAT1
    Public2 --> NAT2
    Public3 --> NAT3
    NAT1 --> Private1
    NAT2 --> Private2
    NAT3 --> Private3
    Private1 -.-> DB1
    Private2 -.-> DB2
    Private3 -.-> DB3

    VPC -->|Flow Logs| CWL[(CloudWatch Logs)]

    classDef public fill:#e8f5e9,stroke:#2e7d32,stroke-width:2px
    classDef private fill:#fff3e0,stroke:#ef6c00,stroke-width:2px
    classDef database fill:#fce4ec,stroke:#c2185b,stroke-width:2px
    classDef managed fill:#e3f2fd,stroke:#1565c0,stroke-width:2px,stroke-dasharray: 5 5

    class Public1,Public2,Public3,IGW public
    class Private1,Private2,Private3,NAT1,NAT2,NAT3 private
    class DB1,DB2,DB3 database
    class VPCE1,VPCE2,VPCE3,VPCE4 managed
```

---

## 📦 Resources Created

| Resource | Count | Purpose |
|----------|-------|---------|
| `aws_vpc` | 1 | Main VPC with DNS support |
| `aws_internet_gateway` | 1 | Internet access for public subnets |
| `aws_subnet` (public) | 2-3 | Public workloads (ALB, NAT, bastion) |
| `aws_subnet` (private) | 2-3 | Application workloads (EC2, ECS, Lambda) |
| `aws_subnet` (database) | 2-3 | Data layer (RDS, ElastiCache) |
| `aws_nat_gateway` | 2-3 | **One per AZ** for HA |
| `aws_eip` | 2-3 | Elastic IPs for NAT Gateways |
| `aws_route_table` (public) | 1 | Routes to IGW |
| `aws_route_table` (private) | 2-3 | **One per AZ** → respective NAT |
| `aws_route_table` (database) | 1 | No internet route |
| `aws_vpc_endpoint` (gateway) | 2 | S3, DynamoDB (free, no ENI) |
| `aws_vpc_endpoint` (interface) | 7+ | SSM, Logs, Secrets Manager, etc. |
| `aws_vpc_flow_log` | 1 | Network traffic capture → CloudWatch |
| `aws_cloudwatch_log_group` | 1 | Flow logs storage (30-day retention) |

---

## 🚀 Deploy

### Prerequisites
```bash
# AWS credentials configured
aws configure          # or: aws sso login

# Tools installed
terraform --version    # >= 1.6
make --version         # optional, for convenience
```

### Quick Deploy
```bash
cd 01-networking/basic-vpc

# Initialize (downloads providers, sets up backend)
make init
# or: terraform init

# Preview changes
make plan
# or: terraform plan

# Deploy
make apply
# or: terraform apply
```

### With Custom Variables
```bash
# Deploy to different region with 3 AZs
terraform apply -var="aws_region=eu-west-1" -var="az_count=3"

# Deploy without VPC endpoints (cheaper)
terraform apply -var="enable_vpc_endpoints=false"
```

### Using Makefile Targets
```bash
make init        # terraform init
make fmt         # terraform fmt -recursive
make validate    # terraform validate
make plan        # terraform plan
make apply       # terraform apply
make destroy     # terraform destroy
make docs        # terraform-docs markdown table --output-file README.md
make lint        # tflint --recursive
make scan        # checkov -d .
make test        # go test -v ./test/...
```

---

## ✅ Verify Deployment

```bash
# Check VPC
aws ec2 describe-vpcs --vpc-ids $(terraform output -raw vpc_id)

# Check subnets per AZ
aws ec2 describe-subnets --filters "Name=vpc-id,Values=$(terraform output -raw vpc_id)" \
  --query 'Subnets[*].[SubnetId,AvailabilityZone,CidrBlock,MapPublicIpOnLaunch]' --output table

# Check NAT Gateways
aws ec2 describe-nat-gateways --filter "Name=vpc-id,Values=$(terraform output -raw vpc_id)" \
  --query 'NatGateways[*].[NatGatewayId,State,SubnetId]' --output table

# Check VPC Endpoints
aws ec2 describe-vpc-endpoints --filters "Name=vpc-id,Values=$(terraform output -raw vpc_id)" \
  --query 'VpcEndpoints[*].[VpcEndpointId,ServiceName,State]' --output table

# Check Flow Logs
aws ec2 describe-flow-logs --filter "Name=resource-id,Values=$(terraform output -raw vpc_id)" \
  --query 'FlowLogs[*].[FlowLogId,LogDestinationType,TrafficType]' --output table
```

### Test Connectivity (from EC2 in private subnet)
```bash
# Should work via NAT Gateway
curl -s https://checkip.amazonaws.com

# Should work via VPC Endpoints (no NAT needed)
aws s3 ls                    # S3 Gateway Endpoint
aws dynamodb list-tables     # DynamoDB Gateway Endpoint
aws ssm describe-instance-information  # SSM Interface Endpoint
```

---

## 💰 Cost Estimate (us-east-1, 2 AZs, running 24/7)

| Component | Monthly Cost | Notes |
|-----------|-------------|-------|
| NAT Gateway (2 × $0.045/hr) | **~$65** | **Biggest cost** — destroy after lab! |
| Elastic IPs (2 × $0.005/hr) | ~$7 | Only when attached to running NAT |
| VPC Flow Logs (10 GB/mo) | ~$0.50 | CloudWatch Logs ingestion |
| Interface Endpoints (7 × $0.01/hr) | ~$50 | Per AZ, per endpoint |
| Gateway Endpoints (S3, DDB) | **Free** | No hourly charge |
| **Total (24/7)** | **~$122/mo** | ⚠️ **Destroy when done!** |
| **Total (8 hrs/day, 20 days)** | **~$40/mo** | More realistic for learning |

> 💡 **Tip**: Set AWS Budget alert at $10. Use `make destroy` immediately after verifying.

---

## 🧹 Cleanup

```bash
# Destroy all resources
make destroy
# or: terraform destroy

# Verify nothing remains
aws ec2 describe-vpcs --filters "Name=tag:Lab,Values=basic-vpc"
```

---

## 🧪 Testing

### Static Analysis (no AWS needed)
```bash
make validate    # terraform validate
make lint        # tflint --recursive
make scan        # checkov -d .
```

### Integration Tests (requires AWS)
```bash
cd test
go test -v -timeout 30m -run TestVPC
```

**Test Coverage:**
- VPC exists with correct CIDR and DNS settings
- Subnets created in correct AZs with correct CIDRs
- NAT Gateways deployed (one per AZ)
- Route tables associated correctly
- VPC Endpoints created and attached
- Flow Logs delivered to CloudWatch
- Tags applied consistently

---

## 📚 Documentation

| File | Purpose |
|------|---------|
| `docs/architecture.md` | Detailed architecture diagram + component deep-dive |
| `docs/decisions.md` | ADR log: why /20 subnets, why one NAT per AZ, etc. |
| `docs/runbook.md` | Day-2 operations: scale AZs, rotate NAT IPs, debug flow logs |
| `variables.tf` | All inputs with validation rules |
| `outputs.tf` | All outputs for chaining with other labs |

---

## 🔗 Chaining with Other Labs

This VPC is designed to be **referenced by other labs** via data sources:

```hcl
# In another lab (e.g., 02-compute/ec2-basics)
data "terraform_remote_state" "vpc" {
  backend = "s3"
  config = {
    bucket = "edu-lab-tfstate-xxxxx"
    key    = "01-networking/basic-vpc/terraform.tfstate"
    region = "us-east-1"
  }
}

# Use outputs
resource "aws_instance" "app" {
  subnet_id              = data.terraform_remote_state.vpc.outputs.private_subnet_ids[0]
  vpc_security_group_ids = [aws_security_group.app.id]
}
```

Or via **Terraform Cloud/Enterprise** workspace outputs.

---

## 🛠 Customization

### Add More AZs
```bash
terraform apply -var="az_count=3"
```
Updates: +1 public, +1 private, +1 database subnet, +1 NAT Gateway, +1 private RT.

### Change CIDR
```bash
terraform apply -var="vpc_cidr=172.16.0.0/16"
```
Requires destroy + recreate (VPC CIDR immutable).

### Add Custom Tags
```bash
terraform apply -var='tags={"Team":"platform","Ticket":"INFRA-123"}'
```

### Disable VPC Endpoints (save ~$50/mo)
```bash
terraform apply -var="enable_vpc_endpoints=false"
```

---

## 🐛 Troubleshooting

| Issue | Cause | Fix |
|-------|-------|-----|
| `Error: InvalidSubnetRange` | CIDR too small for az_count | Use /16 VPC or reduce az_count |
| `NAT Gateway limit exceeded` | Default quota: 5 NAT GW/AZ | Request quota increase or reduce AZs |
| `Interface endpoint limit` | Default: 10 per VPC | Request quota increase |
| `Flow logs not appearing` | IAM role missing permissions | Check `aws_iam_role_policy_attachment.flow_logs` |
| `Terraform lock` | Previous apply crashed | `terraform force-unlock <LOCK_ID>` |

---

## 📖 Further Reading

- [AWS VPC User Guide](https://docs.aws.amazon.com/vpc/latest/userguide/)
- [VPC Design Best Practices](https://aws.amazon.com/blogs/networking-and-content-delivery/best-practices-for-designing-and-managing-amazon-vpc/)
- [NAT Gateway vs NAT Instance](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-gateway.html)
- [VPC Endpoints Deep Dive](https://aws.amazon.com/blogs/networking-and-content-delivery/aws-privatelink-and-vpc-endpoints/)
- [Terraform AWS Provider Docs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)

---

## 🎓 Next Labs

| Lab | Builds On | New Concepts |
|-----|-----------|--------------|
| `02-compute/ec2-basics` | This VPC | Launch Templates, User Data, SSM |
| `02-compute/auto-scaling-group` | This VPC | ASG, Target Tracking, Lifecycle Hooks |
| `03-serverless/lambda-basics` | This VPC | Lambda in VPC, VPC Endpoints for SDK |
| `04-containers/ecs-fargate-service` | This VPC | ECS Services, Service Discovery, ALB |
| `05-data/rds-postgres` | This VPC | DB Subnet Groups, Parameter Groups, Backups |

---

> **⭐ Found this useful?** Star the [main repo](https://github.com/edu/cloud-labs)!
> **🐛 Issue?** [Open one](https://github.com/edu/cloud-labs/issues/new) with lab name and error.
> **💡 Idea for improvement?** [Start a discussion](https://github.com/edu/cloud-labs/discussions/new).