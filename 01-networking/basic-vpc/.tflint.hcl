# tflint configuration for Basic VPC Lab
# Install: https://github.com/terraform-linters/tflint
# Run: tflint --init && tflint --recursive --config .tflint.hcl

# ============================================================
# PLUGINS
# ============================================================
plugin "aws" {
  enabled = true
  version = "0.20.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}

plugin "terraform" {
  enabled = true
  version = "0.11.0"
  source  = "github.com/terraform-linters/tflint-ruleset-terraform"
}

# ============================================================
# RULES: AWS Best Practices
# ============================================================
# Security
rule "aws_security_group_no_ingress_from_internet_to_port_22" { enabled = true }
rule "aws_security_group_no_ingress_from_internet_to_port_3389" { enabled = true }
rule "aws_security_group_no_egress_cidr_open" { enabled = true }
rule "aws_vpc_default_security_group_closed" { enabled = true }
rule "aws_s3_bucket_public_read_prohibited" { enabled = true }
rule "aws_s3_bucket_public_write_prohibited" { enabled = true }
rule "aws_ebs_volume_encrypted" { enabled = true }
rule "aws_rds_instance_encrypted" { enabled = true }
rule "aws_rds_cluster_encrypted" { enabled = true }
rule "aws_sns_topic_encrypted" { enabled = true }
rule "aws_sqs_queue_encrypted" { enabled = true }
rule "aws_dynamodb_table_encrypted" { enabled = true }
rule "aws_kms_key_rotation_enabled" { enabled = true }
rule "aws_iam_policy_no_admin_privileges" { enabled = true }
rule "aws_iam_role_no_inline_policy" { enabled = true }
rule "aws_iam_user_no_inline_policy" { enabled = true }

# Networking
rule "aws_vpc_flow_logs_enabled" { enabled = true }
rule "aws_vpc_endpoint_enabled" { enabled = true }
rule "aws_subnet_map_public_ip_on_launch_disabled" { enabled = false }  # We enable intentionally for public subnets
rule "aws_nat_gateway_single_az" { enabled = true }  # Warn if only 1 NAT GW

# Cost Optimization
rule "aws_ec2_instance_no_unused_eip" { enabled = true }
rule "aws_ebs_snapshot_old" { enabled = true }
rule "aws_rds_instance_deletion_protection" { enabled = true }

# Reliability
rule "aws_autoscaling_group_health_check" { enabled = true }
rule "aws_elb_deletion_protection" { enabled = true }
rule "aws_rds_instance_backup_retention" { enabled = true }
rule "aws_rds_instance_multi_az" { enabled = true }

# ============================================================
# RULES: Terraform Best Practices
# ============================================================
rule "terraform_deprecated_syntax" { enabled = true }
rule "terraform_unused_declarations" { enabled = true }
rule "terraform_documented_variables" { enabled = true }
rule "terraform_documented_outputs" { enabled = true }
rule "terraform_naming_convention" { enabled = true }
rule "terraform_module_pinned_source" { enabled = true }
rule "terraform_provider_version_pinned" { enabled = true }

# ============================================================
# CUSTOM RULES (Project-specific)
# ============================================================
# Ensure all resources have required tags
rule "terraform_tagging" {
  enabled = true
  required_tags = ["Project", "Environment", "ManagedBy", "Owner", "CostCenter"]
}

# Ensure variables have descriptions and types
rule "terraform_variable_description" { enabled = true }
rule "terraform_variable_type" { enabled = true }
rule "terraform_variable_validation" { enabled = false }  # Optional

# Ensure outputs have descriptions
rule "terraform_output_description" { enabled = true }

# ============================================================
# EXCLUSIONS
# ============================================================
# Exclude generated files, test fixtures, etc.
exclude_paths = [
  ".terraform/**",
  "**/vendor/**",
  "**/test/fixtures/**",
  "**/examples/**/main.tf",  # Example files may not follow all rules
]

# ============================================================
# FORMATTING
# ============================================================
# tflint respects terraform fmt, but we can enforce specific patterns
# For custom naming conventions, add regex rules here if needed