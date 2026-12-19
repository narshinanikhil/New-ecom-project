output "cluster_name" { value = aws_eks_cluster.main.name }
output "ecr_url" { value = aws_ecr_repository.app.repository_url }
output "region" { value = var.region }
