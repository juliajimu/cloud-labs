# Computed values and naming conventions for Basic VPC Lab

locals {
  # Name prefix for all resources
  name_prefix = "${var.project_name}-${var.environment}"

  # Common tags applied to all resources
  common_tags = merge({
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
    Lab         = "basic-vpc"
    Owner       = "edu"
    CostCenter  = "learning"
    Repository  = "github.com/edu/cloud-labs"
  }, var.tags)

  # Availability zones (limited by az_count)
  availability_zones = slice(data.aws_availability_zones.available.names, 0, var.az_count)

  # CIDR calculations using cidrsubnet for predictable, non-overlapping subnets
  # VPC CIDR: 10.0.0.0/16
  # Public subnets:  10.0.0.0/20, 10.0.16.0/20, 10.0.32.0/20 (bits 16-19)
  # Private subnets: 10.0.128.0/20, 10.0.144.0/20, 10.0.160.0/20 (bits 16-19 + 128)
  # Database subnets: 10.0.256.0/20... wait, that's invalid for /16
  # Better approach: use 4 bits for subnet type, 4 bits for AZ index

  vpc_cidr = var.vpc_cidr

  # Using 4 bits for subnet type (0=public, 1=private, 2=database) and 4 bits for AZ
  # This gives us /20 subnets within a /16 VPC
  public_subnet_cidrs  = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, i)]
  private_subnet_cidrs = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, i + 4)]
  database_subnet_cidrs = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, i + 8)]

  # Validation: ensure we don't exceed CIDR space
  # For /16 VPC with 4-bit subnetting: max 16 /20 subnets
  # We use 3 * az_count subnets (max 9 for 3 AZs) — well within limits

  # NAT Gateway configuration
  nat_gateway_count = var.az_count

  # VPC Endpoint services (gateway + interface)
  gateway_endpoint_services = var.enable_vpc_endpoints ? [
    "com.amazonaws.${var.aws_region}.s3",
    "com.amazonaws.${var.aws_region}.dynamodb"
  ] : []

  interface_endpoint_services = var.enable_vpc_endpoints ? var.interface_endpoint_services : []

  # Flow logs configuration
  flow_logs_retention_days = var.flow_logs_retention_days
  flow_logs_traffic_type   = "ALL"

  # Kubernetes tags for EKS compatibility (even if not using EKS yet)
  kubernetes_tags = {
    "kubernetes.io/cluster/${local.name_prefix}" = "shared"
  }
}