variable "region" {
  description = "AWS region for deploying resources"
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Project name"
  type        = string
  default     = "ecom-demo"
}

variable "cluster_version" {
  description = "Kubernetes version for the EKS cluster"
  type        = string
  default     = "1.33"
}

variable "admin_principal_arn" {
  description = "IAM principal ARN for EKS administrator access"
  type        = string
}
