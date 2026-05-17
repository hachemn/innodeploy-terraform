provider "aws" {
  region = "us-east-1"
}

# VPC
resource "aws_vpc" "innodeploy_vpc" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name    = "innodeploy-vpc"
    Project = "innodeploy"
  }
}

# Public Subnet 1 — us-east-1a
resource "aws_subnet" "public_1" {
  vpc_id                  = aws_vpc.innodeploy_vpc.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = "us-east-1a"
  map_public_ip_on_launch = true

  tags = {
    Name                        = "innodeploy-public-1"
    Project                     = "innodeploy"
    "kubernetes.io/role/elb"    = "1"
  }
}

# Public Subnet 2 — us-east-1b
resource "aws_subnet" "public_2" {
  vpc_id                  = aws_vpc.innodeploy_vpc.id
  cidr_block              = "10.0.2.0/24"
  availability_zone       = "us-east-1b"
  map_public_ip_on_launch = true

  tags = {
    Name                        = "innodeploy-public-2"
    Project                     = "innodeploy"
    "kubernetes.io/role/elb"    = "1"
  }
}

# Private Subnet 1 — us-east-1a
resource "aws_subnet" "private_1" {
  vpc_id            = aws_vpc.innodeploy_vpc.id
  cidr_block        = "10.0.3.0/24"
  availability_zone = "us-east-1a"

  tags = {
    Name                              = "innodeploy-private-1"
    Project                           = "innodeploy"
    "kubernetes.io/role/internal-elb" = "1"
  }
}

# Private Subnet 2 — us-east-1b
resource "aws_subnet" "private_2" {
  vpc_id            = aws_vpc.innodeploy_vpc.id
  cidr_block        = "10.0.4.0/24"
  availability_zone = "us-east-1b"

  tags = {
    Name                              = "innodeploy-private-2"
    Project                           = "innodeploy"
    "kubernetes.io/role/internal-elb" = "1"
  }
}

# Internet Gateway
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.innodeploy_vpc.id

  tags = {
    Name    = "innodeploy-igw"
    Project = "innodeploy"
  }
}

# Route Table — public
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.innodeploy_vpc.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name    = "innodeploy-public-rt"
    Project = "innodeploy"
  }
}

# Associate route table with public subnets
resource "aws_route_table_association" "public_1" {
  subnet_id      = aws_subnet.public_1.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public_2" {
  subnet_id      = aws_subnet.public_2.id
  route_table_id = aws_route_table.public.id
}

# IAM Role for EKS cluster
resource "aws_iam_role" "eks_cluster_role" {
  name = "innodeploy-eks-cluster-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "eks.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "eks_cluster_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
  role       = aws_iam_role.eks_cluster_role.name
}

# IAM Role for EKS Node Group
resource "aws_iam_role" "eks_node_role" {
  name = "innodeploy-eks-node-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "eks_worker_node_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
  role       = aws_iam_role.eks_node_role.name
}

resource "aws_iam_role_policy_attachment" "eks_cni_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
  role       = aws_iam_role.eks_node_role.name
}

resource "aws_iam_role_policy_attachment" "eks_container_registry" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
  role       = aws_iam_role.eks_node_role.name
}

# EKS Cluster
resource "aws_eks_cluster" "innodeploy" {
  name     = "innodeploy-cluster"
  role_arn = aws_iam_role.eks_cluster_role.arn
  version  = "1.30"

  vpc_config {
    subnet_ids = [
      aws_subnet.public_1.id,
      aws_subnet.public_2.id,
      aws_subnet.private_1.id,
      aws_subnet.private_2.id
    ]
  }

  depends_on = [
    aws_iam_role_policy_attachment.eks_cluster_policy
  ]

  tags = {
    Name    = "innodeploy-cluster"
    Project = "innodeploy"
  }
}

# EKS Node Group — the worker machines
resource "aws_eks_node_group" "innodeploy_nodes" {
  cluster_name    = aws_eks_cluster.innodeploy.name
  node_group_name = "innodeploy-nodes"
  node_role_arn   = aws_iam_role.eks_node_role.arn

  subnet_ids = [
    aws_subnet.public_1.id,
    aws_subnet.public_2.id
  ]

  instance_types  = ["t3.small"]
  ami_type        = "AL2_x86_64"
  release_version = "1.30.14-20251209"

  scaling_config {
    desired_size = 2
    min_size     = 1
    max_size     = 3
  }

  depends_on = [
    aws_iam_role_policy_attachment.eks_worker_node_policy,
    aws_iam_role_policy_attachment.eks_cni_policy,
    aws_iam_role_policy_attachment.eks_container_registry
  ]

  tags = {
    Name    = "innodeploy-nodes"
    Project = "innodeploy"
  }
}

# Output cluster details
output "cluster_name" {
  value = aws_eks_cluster.innodeploy.name
}

output "cluster_endpoint" {
  value = aws_eks_cluster.innodeploy.endpoint
}

# NodePort access for EKS nodes
resource "aws_security_group_rule" "eks_nodeport" {
  type              = "ingress"
  from_port         = 30000
  to_port           = 32767
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = "sg-042241b420dd7784a"
}
