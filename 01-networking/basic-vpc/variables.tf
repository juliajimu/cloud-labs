# Variables for Basic VPC Lab

variable "aws_region" {
  description = "AWS region to deploy resources"
  type        = string
  default     = "us-east-1"
  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]$", var.aws_region))
    error_message = "Must be a valid AWS region (e.g., us-east-1, eu-west-1)."
  }
}

variable "project_name" {
  description = "Project name used for naming resources"
  type        = string
  default     = "edu-lab"
  validation {
    condition     = length(var.project_name) <= 16
    error_message = "Project name must be 16 characters or less."
  }
}

variable "environment" {
  description = "Environment name (dev, staging, prod, lab)"
  type        = string
  default     = "lab"
  validation {
    condition     = contains(["dev", "staging", "prod", "lab", "test"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod, lab, test."
  }
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC (must be /16 to /20)"
  type        = string
  default     = "10.0.0.0/16"
  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "Must be a valid CIDR block."
  }
}

variable "az_count" {
  description = "Number of Availability Zones to use (1-3)"
  type        = number
  default     = 2
  validation {
    condition     = var.az_count >= 1 && var.az_count <= 3
    error_message = "AZ count must be between 1 and 3."
  }
}

variable "enable_vpc_endpoints" {
  description = "Enable VPC Gateway and Interface endpoints for private AWS service access"
  type        = bool
  default     = true
}

variable "interface_endpoint_services" {
  description = "List of AWS service names for Interface VPC Endpoints"
  type        = list(string)
  default     = [
    "com.amazonaws.${var.aws_region}.ec2",
    "com.amazonaws.${var.aws_region}.ecr.api",
    "com.amazonaws.${var.aws_region}.ecr.dkr",
    "com.amazonaws.${var.aws_region}.logs",
    "com.amazonaws.${var.aws_region}.secretsmanager",
    "com.amazonaws.${var.aws_region}.ssm",
    "com.amazonaws.${var.aws_region}.ssmmessages"
  ]
}

variable "flow_logs_retention_days" {
  description = "CloudWatch Logs retention for VPC Flow Logs"
  type        = number
  default     = 30
  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653], var.flow_logs_retention_days)
    error_message = "Retention must be a valid CloudWatch Logs retention period."
  }
}

variable "tags" {
  description = "Additional tags to merge with common tags"
  type        = map(string)
  default     = {}
}