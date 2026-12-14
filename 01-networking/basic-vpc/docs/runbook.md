# Runbook — Basic VPC Lab (Day-2 Operations)

> **Audience**: Engineer operating this VPC
> **Frequency**: As needed (scaling, debugging, rotation, updates)
> **Prerequisites**: AWS CLI, Terraform, access to state backend

---

## 📋 Quick Reference

| Task | Command | Downtime |
|------|---------|----------|
| Add AZ | `terraform apply -var="az_count=3"` | None |
| Rotate NAT EIPs | `terraform apply -replace="aws_eip.nat[0]"` | ~30 sec per NAT |
| Update Flow Logs Retention | `terraform apply -var="flow_logs_retention_days=90"` | None |
| Enable/Disable VPC Endpoints | `terraform apply -var="enable_vpc_endpoints=false"` | ~2 min |
| View Flow Logs | `aws logs filter-log-events --log-group-name $(terraform output -raw flow_logs_group_name)` | N/A |
| Check NAT Health | `aws ec2 describe-nat-gateways --nat-gateway-ids $(terraform output -raw nat_gateway_ids)` | N/A |

---

## 🔧 Common Operations

### 1. Scale: Add/Remove Availability Zones

**Add AZ (2 → 3):**
```bash
# 1. Plan to verify
terraform plan -var="az_count=3"

# 2. Apply (creates: 3 subnets, 1 NAT GW, 1 RT, 1 RT association)
terraform apply -var="az_count=3"

# 3. Verify
aws ec2 describe-subnets --filters "Name=vpc-id,Values=$(terraform output -raw vpc_id)" \
  --query 'Subnets[*].[AvailabilityZone,CidrBlock]' --output table
```

**Remove AZ (3 → 2):**
```bash
# ⚠️ DESTROYS resources in removed AZ — ensure no workloads running there!
terraform plan -var="az_count=2"
terraform apply -var="az_count=2"
```

**Notes:**
- Subnet CIDRs recalculated automatically via `cidrsubnet()`
- New AZ gets next CIDR block in sequence
- NAT Gateway in new AZ provisions ~5 min
- **No downtime** for existing AZs

---

### 2. Rotate NAT Gateway Elastic IPs

**Why**: Security (exposed IP), compliance (IP rotation policy), troubleshooting.

```bash
# Rotate NAT in AZ 0 (us-east-1a)
terraform apply -replace="aws_eip.nat[0]"

# Rotate all NATs (one at a time to maintain HA)
for i in 0 1 2; do
  terraform apply -replace="aws_eip.nat[$i]" -auto-approve
  sleep 60  # Wait for NAT to stabilize
done
```

**What happens:**
1. New EIP allocated
2. NAT Gateway recreated with new EIP (~2-3 min)
3. Route table association preserved (same NAT GW ID changes, but RT points to new one)
4. **Brief interruption** (~30 sec) for connections through that NAT

**Verify:**
```bash
aws ec2 describe-nat-gateways --nat-gateway-ids $(terraform output -raw nat_gateway_ids) \
  --query 'NatGateways[*].[NatGatewayId,State,NetworkInterfaceId]' --output table
```

---

### 3. Update VPC Flow Logs Retention

```bash
# Change retention to 90 days
terraform apply -var="flow_logs_retention_days=90"
```

**Notes:**
- Only affects **new** log events
- Existing logs retain original retention
- Cost increases linearly with retention days

---

### 4. Enable/Disable VPC Endpoints

**Disable (save ~$100/mo):**
```bash
terraform apply -var="enable_vpc_endpoints=false"
```

**Enable (add custom endpoints):**
```bash
terraform apply \
  -var="enable_vpc_endpoints=true" \
  -var='interface_endpoint_services=["com.amazonaws.us-east-1.ec2","com.amazonaws.us-east-1.ecr.api","com.amazonaws.us-east-1.kms"]'
```

**Verify endpoints:**
```bash
aws ec2 describe-vpc-endpoints --filters "Name=vpc-id,Values=$(terraform output -raw vpc_id)" \
  --query 'VpcEndpoints[*].[VpcEndpointId,ServiceName,State,VpcEndpointType]' --output table
```

---

### 5. Add Custom Tags

```bash
terraform apply -var='tags={"Team":"platform","Ticket":"INFRA-123","Owner":"edu"}'
```

**Verify:**
```bash
aws ec2 describe-vpcs --vpc-ids $(terraform output -raw vpc_id) \
  --query 'Vpcs[0].Tags' --output table
```

---

## 🔍 Debugging & Troubleshooting

### Flow Logs Analysis (CloudWatch Logs Insights)

**Top 20 Rejected Connections (Security Groups/NACLs):**
```sql
fields @timestamp, srcaddr, dstaddr, srcport, dstport, action, protocol
| filter action = "REJECT"
| stats count() by srcaddr, dstaddr, dstport
| sort count desc
| limit 20
```

**Traffic to Specific Port (e.g., 22/SSH):**
```sql
fields @timestamp, srcaddr, dstaddr, action
| filter dstport = 22
| stats count() by action, srcaddr
| sort @timestamp desc
| limit 100
```

**Data Transfer by ENI (Cost Attribution):**
```sql
fields @timestamp, interface_id, bytes
| stats sum(bytes) as total_bytes by interface_id
| sort total_bytes desc
| limit 20
```

**Run via CLI:**
```bash
aws logs start-query \
  --log-group-name $(terraform output -raw flow_logs_group_name) \
  --start-time $(date -d '1 hour ago' +%s) \
  --end-time $(date +%s) \
  --query-string 'fields @timestamp, srcaddr, dstaddr, action | filter action = "REJECT" | stats count() by srcaddr, dstaddr | sort count desc | limit 20'
```

---

### NAT Gateway Issues

**Check NAT Gateway State:**
```bash
aws ec2 describe-nat-gateways --nat-gateway-ids $(terraform output -raw nat_gateway_ids) \
  --query 'NatGateways[*].[NatGatewayId,State,FailureCode,FailureMessage,CreateTime]' --output table
```

**Common Failure Codes:**
| Code | Meaning | Action |
|------|---------|--------|
| `InsufficientFreeAddressesInSubnet` | Public subnet out of IPs | Increase subnet size or cleanup ENIs |
| `NatGatewayNotFound` | NAT deleted externally | `terraform apply` to recreate |
| `DependencyViolation` | ENI still attached | Wait or force detach |

**Test NAT Connectivity (from private instance):**
```bash
# Via SSM Session Manager (no SSH key needed)
aws ssm start-session --target i-xxxxxxxxxxxxxxxxx

# Then inside session:
curl -s https://checkip.amazonaws.com
curl -s https://api.ipify.org
```

---

### VPC Endpoint Issues

**Check Endpoint State:**
```bash
aws ec2 describe-vpc-endpoints --filters "Name=vpc-id,Values=$(terraform output -raw vpc_id)" \
  --query 'VpcEndpoints[*].[VpcEndpointId,ServiceName,State,CreationTimestamp]' --output table
```

**Test Private Access (from private instance):**
```bash
# S3 via Gateway Endpoint
aws s3 ls --region us-east-1

# Secrets Manager via Interface Endpoint
aws secretsmanager list-secrets --region us-east-1 --max-items 5

# SSM via Interface Endpoint
aws ssm describe-instance-information --region us-east-1
```

**DNS Resolution Check:**
```bash
# Should resolve to private IP (10.x.x.x)
dig +short s3.us-east-1.amazonaws.com
dig +short secretsmanager.us-east-1.amazonaws.com
```

---

### Subnet Capacity Monitoring

**Check Available IPs per Subnet:**
```bash
aws ec2 describe-subnets --filters "Name=vpc-id,Values=$(terraform output -raw vpc_id)" \
  --query 'Subnets[*].[SubnetId,AvailabilityZone,CidrBlock,AvailableIpAddressCount]' --output table
```

**Alert Threshold**: < 10% available IPs → investigate (stuck ENIs, scaling event)

---

## 🔄 Maintenance Windows

### Monthly (Automated via EventBridge + Lambda)
- [ ] Rotate NAT Gateway EIPs (if policy requires)
- [ ] Review Flow Logs for anomalies
- [ ] Check subnet IP utilization
- [ ] Verify VPC Endpoint health
- [ ] Update Terraform providers (`terraform init -upgrade`)

### Quarterly
- [ ] Review and update CIDR allocation (plan for growth)
- [ ] Audit Security Groups and NACLs
- [ ] Test disaster recovery: destroy + recreate in new account
- [ ] Update documentation (this runbook, architecture.md)

### On Demand
- [ ] Add AZ for capacity
- [ ] Add VPC Endpoint for new service
- [ ] Change Flow Logs retention
- [ ] Migrate to Transit Gateway (see `01-networking/transit-gateway` lab)

---

## 🚨 Incident Response

### Scenario: Private Workloads Cannot Reach Internet

**Symptoms**: `curl https://checkip.amazonaws.com` times out from private instance

**Diagnosis:**
```bash
# 1. Check NAT Gateway state
aws ec2 describe-nat-gateways --nat-gateway-ids $(terraform output -raw nat_gateway_ids)

# 2. Check route table association
aws ec2 describe-route-tables --filters "Name=vpc-id,Values=$(terraform output -raw vpc_id)" \
  --query 'RouteTables[*].[RouteTableId,Routes[*].[DestinationCidrBlock,NatGatewayId,State]]'

# 3. Check Security Group on private instance (allows outbound 443?)
# 4. Check NACL on private subnet (allows ephemeral ports 1024-65535?)
```

**Resolution:**
- NAT Gateway failed → `terraform apply` recreates
- Route table missing → `terraform apply` reassociates
- SG/NACL blocking → Update rules

---

### Scenario: VPC Flow Logs Not Appearing

**Diagnosis:**
```bash
# 1. Check Flow Log status
aws ec2 describe-flow-logs --filter "Name=resource-id,Values=$(terraform output -raw vpc_id)"

# 2. Check IAM role permissions
aws iam get-role-policy --role-name $(terraform output -raw vpc_id)-flow-logs-role --policy-name flow-logs-policy

# 3. Check CloudWatch Log Group exists
aws logs describe-log-groups --log-group-name-prefix "/aws/vpc/flowlogs/"
```

**Resolution:**
- IAM role missing → `terraform apply` recreates role + attachment
- Log group deleted → `terraform apply` recreates
- Permission denied → Check policy has `logs:PutLogEvents` on log group ARN

---

### Scenario: Subnet IP Exhaustion

**Symptoms**: `InsufficientFreeAddressesInSubnet` when launching ENIs

**Diagnosis:**
```bash
aws ec2 describe-network-interfaces --filters "Name=subnet-id,Values=subnet-xxxxx" \
  --query 'NetworkInterfaces[*].[NetworkInterfaceId,Description,Status,PrivateIpAddress]' --output table
```

**Resolution:**
- Delete unused ENIs (old Lambda, old ALB, failed deployments)
- Increase subnet size (requires VPC recreate — plan ahead)
- Add new subnet in same AZ (new CIDR block)

---

## 📦 Backup & Disaster Recovery

### State Backup
- **Primary**: S3 backend with versioning enabled
- **Locking**: DynamoDB table (`terraform-locks`)
- **DR**: Cross-region replication on S3 bucket

### Configuration Backup
```bash
# Export current state as JSON (for audit)
terraform show -json > vpc-state-$(date +%Y%m%d).json

# Backup all .tf files (in git already)
git add . && git commit -m "Pre-change backup $(date)"
```

### Full VPC Recreate (DR Test)
```bash
# 1. In new account/region, configure backend
# 2. Deploy from scratch
terraform init -backend-config=backend.hcl
terraform apply

# 3. Verify all outputs match
# 4. Document RTO/RPO
```

---

## 🔐 Security Hardening Checklist

- [ ] Flow Logs enabled (ALL traffic)
- [ ] Database subnets have NO internet route
- [ ] VPC Endpoints used for AWS services (no NAT traversal)
- [ ] Interface Endpoint SG: only VPC CIDR on 443
- [ ] NACLs: default allow (stateless) — consider explicit deny for known bad
- [ ] No public IPs on private/database resources (enforced by subnet config)
- [ ] Tags for CostCenter, Owner, Environment on ALL resources
- [ ] GuardDuty enabled in account (separate lab)
- [ ] Config Rules for VPC compliance (separate lab)

---

## 📞 Escalation Contacts

| Role | Contact | When |
|------|---------|------|
| **Owner** | Edu (Slack/Email) | All changes, incidents |
| **AWS Support** | Business/Enterprise plan | Service limits, billing, outages |
| **Platform Team** | #platform-ops | Cross-account networking, TGW |

---

## 📚 Related Documentation

| Doc | Purpose |
|-----|---------|
| `README.md` | Deploy, verify, cleanup |
| `docs/architecture.md` | Component deep-dive, data flows |
| `docs/decisions.md` | ADR log (why we chose X) |
| `variables.tf` | All configurable inputs |
| `outputs.tf` | All outputs for downstream labs |
| `../transit-gateway/README.md` | Next step: multi-VPC connectivity |

---

## 🎯 Quick Commands Cheat Sheet

```bash
# === DEPLOY ===
make init && make plan && make apply

# === VERIFY ===
aws ec2 describe-vpcs --vpc-ids $(terraform output -raw vpc_id)
aws ec2 describe-subnets --filters "Name=vpc-id,Values=$(terraform output -raw vpc_id)"
aws ec2 describe-nat-gateways --filter "Name=vpc-id,Values=$(terraform output -raw vpc_id)"

# === DEBUG ===
# Flow logs query (last hour, rejected)
aws logs start-query --log-group-name $(terraform output -raw flow_logs_group_name) \
  --start-time $(date -d '1 hour ago' +%s) --end-time $(date +%s) \
  --query-string 'fields @timestamp, srcaddr, dstaddr, action | filter action = "REJECT" | stats count() by srcaddr'

# === SCALE ===
terraform apply -var="az_count=3"

# === ROTATE ===
terraform apply -replace="aws_eip.nat[0]"

# === CLEANUP ===
make destroy
```

---

> **Last Updated**: 2024-01-15
> **Owner**: Edu
> **Next Review**: Quarterly or after major change