# Makefile for Basic VPC Lab
# Usage: make <target>
# Run 'make help' to see all targets

.PHONY: help init fmt validate plan apply destroy docs lint scan test clean upgrade providers

# Default target
help:
	@echo "Basic VPC Lab — Available Targets:"
	@echo ""
	@echo "  Core Terraform:"
	@echo "    make init        - Initialize Terraform (download providers, configure backend)"
	@echo "    make fmt         - Format Terraform files (terraform fmt -recursive)"
	@echo "    make validate    - Validate Terraform syntax (terraform validate)"
	@echo "    make plan        - Show execution plan (terraform plan)"
	@echo "    make apply       - Apply changes (terraform apply)"
	@echo "    make destroy     - Destroy all resources (terraform destroy)"
	@echo ""
	@echo "  Documentation:"
	@echo "    make docs        - Generate README tables from variables/outputs (terraform-docs)"
	@echo ""
	@echo "  Quality Gates (run in CI):"
	@echo "    make lint        - Lint with tflint (requires .tflint.hcl)"
	@echo "    make scan        - Security scan with checkov (requires .checkov.yaml)"
	@echo "    make test        - Run integration tests (Terratest, requires AWS creds)"
	@echo ""
	@echo "  Maintenance:"
	@echo "    make upgrade     - Upgrade providers (terraform init -upgrade)"
	@echo "    make providers   - Show provider versions (terraform providers)"
	@echo "    make clean       - Clean .terraform directory"
	@echo ""
	@echo "  Variables (override on command line):"
	@echo "    make plan AWS_REGION=eu-west-1 AZ_COUNT=3"
	@echo "    make apply ENABLE_VPC_ENDPOINTS=false"
	@echo ""
	@echo "  Examples:"
	@echo "    make init && make plan && make apply"
	@echo "    make destroy  # Clean up after lab"

# Terraform variables (can be overridden)
AWS_REGION ?= us-east-1
PROJECT_NAME ?= edu-lab
ENVIRONMENT ?= lab
VPC_CIDR ?= 10.0.0.0/16
AZ_COUNT ?= 2
ENABLE_VPC_ENDPOINTS ?= true
FLOW_LOGS_RETENTION_DAYS ?= 30

# Terraform command with variables
TF_VAR_ARGS = -var="aws_region=$(AWS_REGION)" \
              -var="project_name=$(PROJECT_NAME)" \
              -var="environment=$(ENVIRONMENT)" \
              -var="vpc_cidr=$(VPC_CIDR)" \
              -var="az_count=$(AZ_COUNT)" \
              -var="enable_vpc_endpoints=$(ENABLE_VPC_ENDPOINTS)" \
              -var="flow_logs_retention_days=$(FLOW_LOGS_RETENTION_DAYS)"

# ============================================================
# CORE TERRAFORM
# ============================================================

init:
	@echo "🔧 Initializing Terraform..."
	@if [ -f backend.hcl ]; then \
		terraform init -backend-config=backend.hcl; \
	else \
		echo "⚠️  No backend.hcl found. Initialize with:"; \
		echo "   terraform init -backend-config=backend.hcl"; \
		echo "   (See README.md for backend.hcl.example)"; \
		terraform init; \
	fi

fmt:
	@echo "✨ Formatting Terraform files..."
	terraform fmt -recursive -diff

validate: fmt
	@echo "✅ Validating Terraform syntax..."
	terraform validate

plan: validate
	@echo "📋 Planning changes..."
	terraform plan $(TF_VAR_ARGS) -out=tfplan

apply: plan
	@echo "🚀 Applying changes..."
	terraform apply tfplan

destroy:
	@echo "💥 Destroying all resources..."
	@read -p "Are you sure? Type 'yes' to confirm: " confirm && [ "$$confirm" = "yes" ] || exit 1
	terraform destroy $(TF_VAR_ARGS)

# ============================================================
# DOCUMENTATION
# ============================================================

docs:
	@echo "📚 Generating documentation..."
	@which terraform-docs > /dev/null || (echo "❌ terraform-docs not installed. Install: https://terraform-docs.io" && exit 1)
	terraform-docs markdown table --output-file README.md --output-mode inject .

# ============================================================
# QUALITY GATES
# ============================================================

lint:
	@echo "🔍 Linting with tflint..."
	@which tflint > /dev/null || (echo "❌ tflint not installed. Install: https://github.com/terraform-linters/tflint" && exit 1)
	tflint --init
	tflint --recursive --config .tflint.hcl

scan:
	@echo "🛡️  Security scanning with checkov..."
	@which checkov > /dev/null || (echo "❌ checkov not installed. Install: pip install checkov" && exit 1)
	checkov -d . --config-file .checkov.yaml --quiet --compact

test:
	@echo "🧪 Running integration tests (Terratest)..."
	@which go > /dev/null || (echo "❌ Go not installed. Install: https://golang.org/dl/" && exit 1)
	@if [ -d "test" ]; then \
		cd test && go test -v -timeout 30m; \
	else \
		echo "⚠️  No test directory found. Create test/*_test.go for Terratest."; \
	fi

# ============================================================
# MAINTENANCE
# ============================================================

upgrade:
	@echo "⬆️  Upgrading providers..."
	terraform init -upgrade

providers:
	@echo "📦 Provider versions:"
	terraform providers

clean:
	@echo "🧹 Cleaning .terraform directory..."
	rm -rf .terraform
	rm -f .terraform.lock.hcl tfplan

# ============================================================
# CONVENIENCE ALIASES
# ============================================================

i: init
f: fmt
v: validate
p: plan
a: apply
d: destroy
dc: docs
l: lint
s: scan
t: test
u: upgrade
c: clean