
# --------------------------------------------------
# GHS Development Environment - AWS Terraform
# --------------------------------------------------

terraform {
  required_version = ">= 1.10.0"

  backend "s3" {
    bucket       = "ghs-terraform-state-979613956080-ap-south-1"
    key          = "environments/dev/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# --------------------------------------------------
# AWS PROVIDER
# --------------------------------------------------

provider "aws" {
  region = "ap-south-1"
}

# --------------------------------------------------
# DATA SOURCES
# --------------------------------------------------

# Existing default VPC
data "aws_vpc" "default" {
  default = true
}

# Existing subnets
data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# Selected subnet in ap-south-1a
data "aws_subnet" "selected" {
  id = "subnet-0d279f98545ba63fb"
}

# Latest Ubuntu 24.04 LTS AMI from Canonical
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }

  filter {
    name   = "root-device-type"
    values = ["ebs"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# --------------------------------------------------
# IAM ROLE FOR EC2 SYSTEMS MANAGER
# --------------------------------------------------

# Trust policy: allow EC2 to assume this IAM role
resource "aws_iam_role" "ec2_ssm_role" {
  name = "ghs-dev-ec2-ssm-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Name      = "ghs-dev-ec2-ssm-role"
    Project   = "GHS"
    ManagedBy = "Terraform"
  }
}

# Attach AWS-managed SSM permissions to the role
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ec2_ssm_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# EC2 instance profile makes the IAM role available to EC2
resource "aws_iam_instance_profile" "ec2_profile" {
  name = "ghs-dev-ec2-instance-profile"
  role = aws_iam_role.ec2_ssm_role.name
}

# --------------------------------------------------
# SECURITY GROUP
# --------------------------------------------------

resource "aws_security_group" "ghs_ec2_sg" {
  name        = "ghs-dev-ec2-sg"
  description = "Security group for GHS development EC2"
  vpc_id      = data.aws_vpc.default.id

  # HTTP traffic through Nginx
  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # HTTPS traffic through Nginx
  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Outbound connectivity for updates, ECR and SSM
  egress {
    description = "Outbound IPv4 traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name      = "ghs-dev-ec2-sg"
    Project   = "GHS"
    ManagedBy = "Terraform"
  }
}

# --------------------------------------------------
# GHS DEVELOPMENT EC2 INSTANCE
# --------------------------------------------------

resource "aws_instance" "ghs_server" {
  ami                    = "ami-07a348a62693d5f3f"
  instance_type          = "m7i-flex.large"
  subnet_id              = data.aws_subnet.selected.id
  vpc_security_group_ids = [aws_security_group.ghs_ec2_sg.id]

  # Attach IAM role for AWS Systems Manager
  iam_instance_profile = aws_iam_instance_profile.ec2_profile.name

  # Assign a public IP for internet and SSM connectivity
  associate_public_ip_address = true

  # Root EBS storage
  root_block_device {
    volume_size           = 40
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true

    tags = {
      Name    = "ghs-dev-root-volume"
      Project = "GHS"
    }
  }

  # Require IMDSv2 for instance metadata access
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  # Ensure the SSM policy is attached before launching EC2
  depends_on = [
    aws_iam_role_policy_attachment.ssm_core
  ]

  tags = {
    Name        = "ghs-dev-server"
    Environment = "dev"
    Project     = "GHS"
    ManagedBy   = "Terraform"
  }
}

# --------------------------------------------------
# EC2 OUTPUTS
# --------------------------------------------------

output "ghs_instance_id" {
  description = "GHS EC2 instance ID"
  value       = aws_instance.ghs_server.id
}

output "ghs_public_ip" {
  description = "GHS EC2 public IPv4 address"
  value       = aws_instance.ghs_server.public_ip
}

output "ghs_instance_type" {
  description = "GHS EC2 instance type"
  value       = aws_instance.ghs_server.instance_type
}

# --------------------------------------------------
# AMAZON ECR - GHS APPLICATION IMAGES
# --------------------------------------------------

locals {
  ghs_ecr_repositories = toset([
    "ghs-frontend",
    "ghs-auth-service",
    "ghs-student-service",
    "ghs-teacher-service",
    "ghs-attendance-service",
    "ghs-exam-service",
    "ghs-fee-service",
    "ghs-gallery-service",
    "ghs-announcement-service",
    "ghs-homework-service",
    "ghs-notification-service"
  ])
}

resource "aws_ecr_repository" "ghs" {
  for_each = local.ghs_ecr_repositories

  name                 = each.value
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = {
    Project     = "GHS"
    Environment = "dev"
    ManagedBy   = "Terraform"
  }
}

# Allow EC2 to authenticate and pull images from ECR
resource "aws_iam_role_policy_attachment" "ec2_ecr_read_only" {
  role       = aws_iam_role.ec2_ssm_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

# Display ECR repository URLs
output "ghs_ecr_repository_urls" {
  description = "ECR repository URLs for GHS services"
  value = {
    for name, repository in aws_ecr_repository.ghs :
    name => repository.repository_url
  }
}

