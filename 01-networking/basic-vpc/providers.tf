# Provider configuration for Basic VPC Lab

# Primary AWS provider (configured in main.tf with default tags)
# This file is for additional provider configurations if needed

# Example: Second provider for multi-region resources
# provider "aws" {
#   alias  = "us_west_2"
#   region = "us-west-2"
#
#   default_tags {
#     tags = local.common_tags
#   }
# }

# Example: Provider for different account (cross-account roles)
# provider "aws" {
#   alias = "management"
#
#   assume_role {
#     role_arn = "arn:aws:iam::123456789012:role/TerraformExecutionRole"
#   }
#
#   default_tags {
#     tags = local.common_tags
#   }
# }