# Self-managed k3s on EC2. Unlike the managed modules there is no cloud API
# that hands back credentials, so kubeconfig_cmd fetches /etc/rancher/k3s/k3s.yaml
# over SSH and rewrites the server address to the node's public IP.

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "random_password" "k3s_token" {
  length  = 32
  special = false
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name                    = "${var.cluster_name}-vpc"
  cidr                    = var.vpc_cidr
  azs                     = var.azs
  public_subnets          = var.public_subnets
  map_public_ip_on_launch = true
  enable_nat_gateway      = false
  tags                    = var.tags
}

resource "aws_key_pair" "e2e" {
  key_name   = "${var.cluster_name}-key"
  public_key = file(pathexpand(var.ssh_public_key_path))
  tags       = var.tags
}

resource "aws_security_group" "e2e" {
  name        = "${var.cluster_name}-sg"
  description = "k3s e2e cluster ${var.cluster_name}"
  vpc_id      = module.vpc.vpc_id
  tags        = var.tags

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = var.ssh_allowed_cidrs
  }

  ingress {
    description = "Kubernetes API"
    from_port   = 6443
    to_port     = 6443
    protocol    = "tcp"
    cidr_blocks = var.api_allowed_cidrs
  }

  ingress {
    description = "Node to node, all ports"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    self        = true
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

locals {
  disable_flags = join(" ", [for c in var.k3s_disable : "--disable ${c}"])

  # The server needs its own public IP in the API certificate SANs, but that IP
  # is not known until the instance is running - so it self-discovers through
  # IMDSv2 at boot rather than being interpolated in.
  server_user_data = <<-SCRIPT
    #!/bin/bash
    set -euxo pipefail
    IMDS_TOKEN=$(curl -sX PUT "http://169.254.169.254/latest/api/token" \
      -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
    PUBLIC_IP=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" \
      http://169.254.169.254/latest/meta-data/public-ipv4)

    curl -sfL https://get.k3s.io | \
      INSTALL_K3S_VERSION="${var.k3s_version}" \
      K3S_TOKEN="${random_password.k3s_token.result}" \
      sh -s - server \
        --tls-san "$PUBLIC_IP" \
        --write-kubeconfig-mode 644 \
        --node-label "e2e-cluster=${var.cluster_name}" \
        ${local.disable_flags}
  SCRIPT

  agent_user_data = <<-SCRIPT
    #!/bin/bash
    set -euxo pipefail
    curl -sfL https://get.k3s.io | \
      INSTALL_K3S_VERSION="${var.k3s_version}" \
      K3S_URL="https://${aws_instance.server.private_ip}:6443" \
      K3S_TOKEN="${random_password.k3s_token.result}" \
      sh -s - agent \
        --node-label "e2e-cluster=${var.cluster_name}"
  SCRIPT
}

resource "aws_instance" "server" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.server_instance_type
  subnet_id                   = module.vpc.public_subnets[0]
  vpc_security_group_ids      = [aws_security_group.e2e.id]
  key_name                    = aws_key_pair.e2e.key_name
  associate_public_ip_address = true
  user_data                   = local.server_user_data

  # Always on-demand. A Spot reclaim of the control plane takes the cluster
  # with it, which would turn a cost optimisation into a flaky test suite.

  root_block_device {
    volume_size = var.root_volume_size
    volume_type = "gp3"
  }

  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  tags = merge(var.tags, {
    Name = "${var.cluster_name}-server"
    Role = "k3s-server"
  })
}

resource "aws_instance" "agent" {
  count = var.agent_count

  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.agent_instance_type
  subnet_id                   = module.vpc.public_subnets[count.index % length(module.vpc.public_subnets)]
  vpc_security_group_ids      = [aws_security_group.e2e.id]
  key_name                    = aws_key_pair.e2e.key_name
  associate_public_ip_address = true
  user_data                   = local.agent_user_data

  dynamic "instance_market_options" {
    for_each = var.use_spot_agents ? [1] : []
    content {
      market_type = "spot"
      spot_options {
        spot_instance_type             = "one-time"
        instance_interruption_behavior = "terminate"
      }
    }
  }

  root_block_device {
    volume_size = var.root_volume_size
    volume_type = "gp3"
  }

  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  tags = merge(var.tags, {
    Name = "${var.cluster_name}-agent-${count.index}"
    Role = "k3s-agent"
  })
}
