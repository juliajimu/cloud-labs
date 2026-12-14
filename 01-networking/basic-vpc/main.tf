# Basic VPC Lab — Multi-AZ VPC with Public/Private Subnets
#
# Purpose: Foundation networking pattern for all AWS workloads
# Services: VPC, Subnets, IGW, NAT Gateway, Route Tables, Flow Logs
# Estimated Cost: ~$15/mo (NAT Gateway ~$45/mo if 24/7 — destroy after lab)

terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }

  backend "s3" {
    # Configure via backend.hcl or environment variables
    # bucket         = "edu-lab-tfstate-xxxxx"
    # key            = "01-networking/basic-vpc/terraform.tfstate"
    # region         = "us-east-1"
    # dynamodb_table = "terraform-locks"
    # encrypt        = true
  }
}

# ============================================================
# PROVIDERS
# ============================================================
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }
}

# ============================================================
# LOCALS
# ============================================================
locals {
  name_prefix = "${var.project_name}-${var.environment}"

  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
    Lab         = "basic-vpc"
    Owner       = "edu"
    CostCenter  = "learning"
  }

  # CIDR calculations (using cidrsubnet for predictable subnets)
  vpc_cidr           = var.vpc_cidr
  public_subnet_cidrs  = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, i)]
  private_subnet_cidrs = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, i + 16)]
  database_subnet_cidrs = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, i + 32)]

  availability_zones = slice(data.aws_availability_zones.available.names, 0, var.az_count)
}

# ============================================================
# DATA SOURCES
# ============================================================
data "aws_availability_zones" "available" {
  state = "available"
}

# ============================================================
# RESOURCES: VPC
# ============================================================
resource "aws_vpc" "main" {
  cidr_block           = local.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true
  instance_tenancy     = "default"

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-vpc" })
}

# ============================================================
# RESOURCES: INTERNET GATEWAY
# ============================================================
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-igw" })
}

# ============================================================
# RESOURCES: PUBLIC SUBNETS
# ============================================================
resource "aws_subnet" "public" {
  count                   = var.az_count
  vpc_id                  = aws_vpc.main.id
  cidr_block              = local.public_subnet_cidrs[count.index]
  availability_zone       = local.availability_zones[count.index]
  map_public_ip_on_launch = true

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-public-${local.availability_zones[count.index]}"
    Type = "public"
    "kubernetes.io/role/elb" = "1"
  })
}

# ============================================================
# RESOURCES: PRIVATE SUBNETS (Application)
# ============================================================
resource "aws_subnet" "private" {
  count             = var.az_count
  vpc_id            = aws_vpc.main.id
  cidr_block        = local.private_subnet_cidrs[count.index]
  availability_zone = local.availability_zones[count.index]

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-private-${local.availability_zones[count.index]}"
    Type = "private"
    "kubernetes.io/role/internal-elb" = "1"
  })
}

# ============================================================
# RESOURCES: DATABASE SUBNETS (Optional, for RDS)
# ============================================================
resource "aws_subnet" "database" {
  count             = var.az_count
  vpc_id            = aws_vpc.main.id
  cidr_block        = local.database_subnet_cidrs[count.index]
  availability_zone = local.availability_zones[count.index]

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-database-${local.availability_zones[count.index]}"
    Type = "database"
  })
}

# ============================================================
# RESOURCES: NAT GATEWAY (One per AZ for HA)
# ============================================================
resource "aws_eip" "nat" {
  count  = var.az_count
  domain = "vpc"

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-nat-eip-${count.index}" })
}

resource "aws_nat_gateway" "main" {
  count         = var.az_count
  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-nat-${count.index}" })

  depends_on = [aws_internet_gateway.main]
}

# ============================================================
# RESOURCES: ROUTE TABLES
# ============================================================
# Public Route Table
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-public-rt" })
}

resource "aws_route_table_association" "public" {
  count          = var.az_count
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# Private Route Tables (one per AZ for NAT HA)
resource "aws_route_table" "private" {
  count  = var.az_count
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main[count.index].id
  }

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-private-rt-${count.index}" })
}

resource "aws_route_table_association" "private" {
  count          = var.az_count
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private[count.index].id
}

# Database Route Table (no internet access)
resource "aws_route_table" "database" {
  vpc_id = aws_vpc.main.id

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-database-rt" })
}

resource "aws_route_table_association" "database" {
  count          = var.az_count
  subnet_id      = aws_subnet.database[count.index].id
  route_table_id = aws_route_table.database.id
}

# ============================================================
# RESOURCES: VPC FLOW LOGS (Security/Compliance)
# ============================================================
resource "aws_cloudwatch_log_group" "flow_logs" {
  name              = "/aws/vpc/flowlogs/${local.name_prefix}"
  retention_in_days = 30

  tags = local.common_tags
}

resource "aws_iam_role" "flow_logs" {
  name = "${local.name_prefix}-flow-logs-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = { Service = "vpc-flow-logs.amazonaws.com" }
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_policy" "flow_logs" {
  name = "${local.name_prefix}-flow-logs-policy"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:DescribeLogGroups",
        "logs:DescribeLogStreams"
      ]
      Effect   = "Allow"
      Resource = "*"
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "flow_logs" {
  role       = aws_iam_role.flow_logs.name
  policy_arn = aws_iam_policy.flow_logs.arn
}

resource "aws_vpc_flow_log" "main" {
  log_destination_arn = aws_cloudwatch_log_group.flow_logs.arn
  traffic_type        = "ALL"
  vpc_id              = aws_vpc.main.id
  iam_role_arn        = aws_iam_role.flow_logs.arn

  tags = local.common_tags
}

# ============================================================
# RESOURCES: VPC ENDPOINTS (Optional - for private access to AWS services)
# ============================================================
resource "aws_vpc_endpoint" "s3" {
  count  = var.enable_vpc_endpoints ? 1 : 0
  vpc_id            = aws_vpc.main.id
  service_name      = "com.amazonaws.${var.aws_region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.public.id] + aws_route_table.private[*].id + [aws_route_table.database.id]

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-s3-gateway-endpoint" })
}

resource "aws_vpc_endpoint" "dynamodb" {
  count  = var.enable_vpc_endpoints ? 1 : 0
  vpc_id            = aws_vpc.main.id
  service_name      = "com.amazonaws.${var.aws_region}.dynamodb"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.public.id] + aws_route_table.private[*].id + [aws_route_table.database.id]

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-dynamodb-gateway-endpoint" })
}

# Interface endpoints (for private services access)
resource "aws_security_group" "vpc_endpoints" {
  count  = var.enable_vpc_endpoints ? 1 : 0
  name        = "${local.name_prefix}-vpc-endpoints-sg"
  description = "Allow HTTPS from private subnets to VPC endpoints"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [local.vpc_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-vpc-endpoints-sg" })
}

resource "aws_vpc_endpoint" "interface" {
  count  = var.enable_vpc_endpoints ? length(var.interface_endpoint_services) : 0
  vpc_id              = aws_vpc.main.id
  service_name        = var.interface_endpoint_services[count.index]
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpc_endpoints[0].id]
  private_dns_enabled = true

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-${split(".", var.interface_endpoint_services[count.index])[3]}-interface-endpoint" })
}