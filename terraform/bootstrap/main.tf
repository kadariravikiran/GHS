
# --------------------------------------------------
# Terraform Bootstrap - GHS AWS Project
# Creates and manages the S3 bucket for Terraform state
# --------------------------------------------------

terraform {
  required_version = ">= 1.10.0"

  # Remote Terraform state configuration
  backend "s3" {
    bucket       = "ghs-terraform-state-979613956080-ap-south-1"
    key          = "bootstrap/terraform.tfstate"
    region       = "ap-south-1"
    profile      = "ghs-aws-new"
    encrypt      = true
    use_lockfile = true
  }

  # AWS provider requirement
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# --------------------------------------------------
# AWS Provider Configuration
# --------------------------------------------------

provider "aws" {
  region  = "ap-south-1"
  profile = "ghs-aws-new"
}

# --------------------------------------------------
# Get AWS Account Identity
# --------------------------------------------------

data "aws_caller_identity" "current" {}

# --------------------------------------------------
# S3 Bucket for Terraform State
# --------------------------------------------------

resource "aws_s3_bucket" "terraform_state" {
  bucket = "ghs-terraform-state-${data.aws_caller_identity.current.account_id}-ap-south-1"

  tags = {
    Name        = "GHS Terraform State"
    Environment = "bootstrap"
    Project     = "GHS"
    ManagedBy   = "Terraform"
  }
}

# --------------------------------------------------
# Enable S3 Bucket Versioning
# --------------------------------------------------

resource "aws_s3_bucket_versioning" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  versioning_configuration {
    status = "Enabled"
  }
}

# --------------------------------------------------
# Enable Server-Side Encryption
# --------------------------------------------------

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# --------------------------------------------------
# Block Public Access
# --------------------------------------------------

resource "aws_s3_bucket_public_access_block" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# --------------------------------------------------
# Enforce Bucket Ownership
# --------------------------------------------------

resource "aws_s3_bucket_ownership_controls" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

