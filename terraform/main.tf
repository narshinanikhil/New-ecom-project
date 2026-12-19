data "aws_availability_zones" "available" {
  state = "available"
}
 
data "aws_caller_identity" "current" {}
 
# VPC
resource "aws_vpc" "main" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_hostnames = true
 
  tags = {
    Name = var.project
  }
}
 
# Internet Gateway
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
}
 
# Public Subnets
resource "aws_subnet" "public" {
  count = 2
 
  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(aws_vpc.main.cidr_block, 8, count.index)
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = true
 
  tags = {
    Name                     = "${var.project}-public-${count.index}"
    "kubernetes.io/role/elb" = "1"
  }
}
 
# Public Route Table
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
 
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
}
 
# Route Table Associations
resource "aws_route_table_association" "public" {
  count = 2
 
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}
 
# EKS Cluster IAM Role
resource "aws_iam_role" "cluster" {
  name = "${var.project}-cluster"
 
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
 
    Statement = [
      {
        Effect = "Allow"
 
        Principal = {
          Service = "eks.amazonaws.com"
        }
 
        Action = "sts:AssumeRole"
      }
    ]
  })
}
 
# EKS Cluster IAM Policy
resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}
 
# EKS Cluster
resource "aws_eks_cluster" "main" {
  name     = var.project
  role_arn = aws_iam_role.cluster.arn
  version  = var.cluster_version
 
  access_config {
    authentication_mode = "API_AND_CONFIG_MAP"
  }
 
  vpc_config {
    subnet_ids              = aws_subnet.public[*].id
    endpoint_public_access  = true
    endpoint_private_access = false
  }
 
  depends_on = [
    aws_iam_role_policy_attachment.cluster
  ]
}
 
# EKS Admin Access Entry
resource "aws_eks_access_entry" "admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = var.admin_principal_arn
  type          = "STANDARD"
}
 
# EKS Admin Access Policy
resource "aws_eks_access_policy_association" "admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = var.admin_principal_arn
 
  policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
 
  access_scope {
    type = "cluster"
  }
 
  depends_on = [
    aws_eks_access_entry.admin
  ]
}
 
# Worker Node IAM Role
resource "aws_iam_role" "nodes" {
  name = "${var.project}-nodes"
 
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
}
 
# Worker Node Policy
resource "aws_iam_role_policy_attachment" "worker" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}
 
# VPC CNI Policy
resource "aws_iam_role_policy_attachment" "cni" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}
 
# ECR Pull Policy
resource "aws_iam_role_policy_attachment" "ecr" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPullOnly"
}
 
# EKS Managed Node Group
resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "workers"
  node_role_arn   = aws_iam_role.nodes.arn
 
  subnet_ids     = aws_subnet.public[*].id
  instance_types = ["t3.medium"]
 
  scaling_config {
    desired_size = 2
    min_size     = 1
    max_size     = 3
  }
 
  depends_on = [
    aws_iam_role_policy_attachment.worker,
    aws_iam_role_policy_attachment.cni,
    aws_iam_role_policy_attachment.ecr,
    aws_route_table_association.public
  ]
}
 
# ECR Repository
resource "aws_ecr_repository" "app" {
  name = var.project
 
  image_scanning_configuration {
    scan_on_push = true
  }
 
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true
}
Required Variables (variables.tf)


variable "project" {
  description = "Project name"
  type        = string
}
 
variable "cluster_version" {
  description = "EKS Kubernetes version"
  type        = string
}
 
variable "admin_principal_arn" {
  description = "IAM role or user ARN for EKS administrator"
  type        = string
}
Example (terraform.tfvars)


project             = "my-eks-cluster"
cluster_version     = "1.34"
admin_principal_arn = "arn:aws:iam::123456789012:role/EKSAdminRole"
