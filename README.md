# E-commerce AWS EKS GitOps DevOps Lab

## Scope
A Node.js API with product listing and simulated checkout, Docker, Terraform-managed AWS VPC/EKS/ECR, Jenkins CI, Helm, and Argo CD CD. This is a learning lab, not a production storefront. No database, real payments, or persistent orders.

## Architecture
Git push -> Jenkins (test -> Docker build -> ECR push -> Helm values commit) -> Git repository -> Argo CD -> Helm -> EKS Deployment -> LoadBalancer Service.

## Prerequisites
AWS account with sufficient IAM permissions and budget; AWS CLI v2, Terraform, kubectl, Helm, Git, Docker, Node.js 22/npm. Jenkins agent with Docker daemon access, AWS CLI, Python 3, Git, Node.js/npm, SSH Agent plugin and access to a Git repository. Jenkins must have an AWS IAM role or securely managed credentials allowing ECR login/push and STS GetCallerIdentity. Prefer role-based credentials. For this lab, run Jenkins separately on a VM or existing Jenkins server; Terraform does not install Jenkins. Public EKS endpoints and public worker nodes are intentionally simplified for the lab. Protect access with appropriate network controls.

## Step 1: Create repository
Copy all project files into a new GitHub repository, e.g. `https://github.com/YOUR_USER/ecom-devops`, and push to `main`:

```bash
git init
git add .
git commit -m 'Initial ecom GitOps lab'
git branch -M main
git remote add origin git@github.com:YOUR_USER/ecom-devops.git
git push -u origin main
```

## Step 2: Provision AWS
Check EKS Kubernetes version support in your region before applying. Default version in variables.tf is a lab example, not guaranteed to remain supported. Terraform provisions 2 public subnets in 2 AZs, EKS, 2 t3.medium nodes, ECR and IAM roles. The IAM principal ARN must refer to the identity you use to administer Kubernetes (an IAM user or role ARN, not an STS assumed-role session ARN). Run:

```bash
aws sts get-caller-identity
cd terraform
terraform init
terraform fmt -recursive
terraform validate
terraform plan -var='admin_principal_arn=arn:aws:iam::ACCOUNT_ID:role/YOUR_ADMIN_ROLE'
terraform apply -var='admin_principal_arn=arn:aws:iam::ACCOUNT_ID:role/YOUR_ADMIN_ROLE'
terraform output
aws eks update-kubeconfig --region ap-south-1 --name ecom-demo
kubectl get nodes
cd ..
```

**Cost warning:** EKS control plane, EC2 worker nodes, load balancers, storage, and traffic incur charges. Do not leave the lab running when unused. Terraform state is local in this demo; for teams use an S3 backend with locking, encryption, and controlled access.

## Step 3: Local application test

```bash
cd app
npm install
npm test
npm start
# in another terminal:
curl http://localhost:3000/api/products
curl -X POST http://localhost:3000/api/checkout -H 'Content-Type: application/json' -d '{"items":[{"id":1,"quantity":1}]}'
cd ..
```

Commit generated `app/package-lock.json` so CI can use reproducible `npm ci`.

## Step 4: Bootstrap image in ECR
Argo CD must not be started with the placeholder image. Push an initial image and set the Helm values first:

```bash
export AWS_REGION=ap-south-1
export ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export ECR_URL="$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/ecom-demo"
aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"
docker build -t "$ECR_URL:bootstrap" app
docker push "$ECR_URL:bootstrap"
python3 scripts/update_values.py helm/ecom/values.yaml "$ECR_URL" bootstrap
git add helm/ecom/values.yaml
git commit -m 'Bootstrap ECR image'
git push
```

## Step 5: Install Argo CD
Use the current installation instructions from https://argo-cd.readthedocs.io/en/stable/getting_started/ and pin a reviewed release for real deployments. Example:

```bash
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl rollout status deployment/argocd-server -n argocd --timeout=300s
```

Edit `argocd/application.yaml`: replace `REPLACE_WITH_GIT_REPO_URL` with your **HTTPS** repository URL. If the repository is private, configure Argo CD repository credentials first. Then:

```bash
kubectl apply -f argocd/application.yaml
kubectl get applications -n argocd
kubectl get pods,svc -n ecom
kubectl port-forward svc/argocd-server -n argocd 8080:443
```

Open `https://localhost:8080`. Retrieve the initial admin password using:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
```

Change the initial password, configure SSO/RBAC for ongoing use, and do not expose the Argo CD UI publicly without protection.

## Step 6: Configure Jenkins
1. Run Jenkins on an existing managed agent/server with Docker, Node.js, Git, AWS CLI, Python3, and SSH Agent plugin installed.
2. Give its AWS identity permission for `sts:GetCallerIdentity`, `ecr:GetAuthorizationToken`, and ECR image push actions to the `ecom-demo` repository. Use a scoped IAM role where possible.
3. Add an **SSH Username with private key** credential with ID `gitops-ssh`, authorized to push to your Git repository. Configure GitHub host key verification on the agent.
4. Create a Pipeline job using **Pipeline script from SCM** and Git repository SSH URL. Set branch `*/main` and script path `jenkins/Jenkinsfile`.
5. Configure a GitHub webhook to trigger the job on push, or use SCM polling.
6. Make a code change, commit, and push. Jenkins tests, builds, pushes the commit-tagged image, and updates `helm/ecom/values.yaml`.
7. Argo CD watches the Git repo and reconciles the new Helm release.

**Pipeline notes:** Jenkins job checkout must use the `main` branch and be allowed to push. Branch protection may require using a pull request rather than a direct push. The commit message contains `[skip ci]`, but not every Jenkins trigger automatically respects it; configure webhook filtering to prevent unnecessary runs. The provided pipeline is a lab starting point. Its `npm ci || npm install` fallback should be replaced by `npm ci` once the lockfile is committed.

## Step 7: Verify application

```bash
kubectl -n ecom rollout status deployment/ecom
kubectl -n ecom get pods -o wide
kubectl -n ecom get svc ecom
kubectl -n argocd get application ecom
```

Wait for the Service EXTERNAL-IP/hostname to appear. Then:

```bash
export LB_HOST=$(kubectl -n ecom get svc ecom -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
curl "http://$LB_HOST/api/products"
curl -X POST "http://$LB_HOST/api/checkout" -H 'Content-Type: application/json' -d '{"items":[{"id":2,"quantity":2}]}'
```

Expected checkout total: INR 5000 with `status: simulated`.

## Step 8: Rollback
For GitOps, revert the Helm values commit and push:

```bash
git log --oneline -5
git revert <DEPLOYMENT_COMMIT_SHA>
git push origin main
```

Argo CD reconciles to the earlier image tag, provided the ECR image still exists.

## Step 9: Cleanup
First remove the Argo CD Application and wait for its managed Kubernetes resources, especially the LoadBalancer Service, to be deleted. Then destroy Terraform resources:

```bash
kubectl delete -f argocd/application.yaml
kubectl -n ecom delete svc ecom --ignore-not-found
kubectl -n ecom delete deployment ecom --ignore-not-found
cd terraform
terraform destroy -var='admin_principal_arn=arn:aws:iam::ACCOUNT_ID:role/YOUR_ADMIN_ROLE'
```

Verify the AWS console for remaining load balancers, EBS volumes, and resources. Do not delete shared infrastructure. ECR is configured with force_delete for lab cleanup.

## Production improvements
Use private subnets and controlled egress/VPC endpoints; limit EKS endpoint access; separate Jenkins from cluster workloads; use IRSA/EKS Pod Identity for AWS workload access; least-privilege IAM; TLS with AWS Load Balancer Controller/ACM; a persistent database such as RDS; AWS Secrets Manager and External Secrets; monitoring with CloudWatch/Prometheus/Grafana; Trivy image scanning, SBOM/signing, policy enforcement, network policies, HPA, and multiple environments with promotion gates. Add Terraform remote state and locking, pin exact dependencies and action/tool versions, and use protected PR-based GitOps updates.

## File map
- `app/`: Node.js demo application, test, Dockerfile
- `terraform/`: VPC, EKS, ECR, IAM, outputs
- `helm/ecom/`: Kubernetes deployment and service Helm chart
- `argocd/application.yaml`: Argo CD GitOps application
- `jenkins/Jenkinsfile`: Jenkins CI and GitOps update pipeline
- `scripts/update_values.py`: Helm image update utility
