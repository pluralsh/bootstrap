module "eks_blueprints_addons" {
  source  = "aws-ia/eks-blueprints-addons/aws"
  version = "~> 1.21" #ensure to update this to the latest/desired version

  cluster_name      = module.eks.cluster_name
  cluster_endpoint  = module.eks.cluster_endpoint
  cluster_version   = module.eks.cluster_version
  oidc_provider_arn = module.eks.oidc_provider_arn

  eks_addons = {
    aws-ebs-csi-driver = {
      most_recent              = true
      service_account_role_arn = module.ebs_csi_irsa_role.iam_role_arn
      configuration_values = jsonencode({
        defaultStorageClass = {
          enabled = true
        }
        # the node plugin mounts devbox homes on the devbox pool, whose nodes carry sandbox and disk-prep taints
        node = {
          tolerateAllTaints = true
        }
      })
    }
    coredns = {
      most_recent = true
    }
    vpc-cni = {
      most_recent              = true
      service_account_role_arn = module.vpc_cni_irsa_role.iam_role_arn
    }
    kube-proxy = {
      most_recent = true
    }
    eks-pod-identity-agent = {
      most_recent = true
    }
    # serves the VolumeSnapshot API devbox homes, EBS volumes, are seeded and moved between zones through
    snapshot-controller = {
      most_recent = true
    }
    # EKS addon instead of blueprints helm_release (same non-idempotent Create / plural-up retry issue as ALB).
    metrics-server = {
      most_recent = true
    }
  }

  # IAM for the LB controller only. Helm is installed idempotently below (same pattern as workload
  # clusters' create_kubernetes_resources=false + GitOps). Capacity is Karpenter (karpenter.tf), not CAS.
  enable_aws_load_balancer_controller = true
  enable_cluster_autoscaler           = false
  enable_metrics_server               = false
  create_kubernetes_resources         = false

  depends_on = [
    module.eks,
  ]
}

# Day-0 ALB controller for mgmt (console/traefik LoadBalancers). helm upgrade --install survives
# plural-cli's terraform apply retry; terraform helm_release Create does not.
resource "null_resource" "aws_load_balancer_controller" {
  triggers = {
    cluster_name  = module.eks.cluster_name
    region        = data.aws_region.current.name
    role_arn      = module.eks_blueprints_addons.aws_load_balancer_controller.iam_role_arn
    chart_version = "1.7.1"
  }

  depends_on = [
    module.eks,
    module.eks_blueprints_addons,
  ]

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-ce"]
    command     = <<-EOT
      set -euo pipefail
      cluster_name="${self.triggers.cluster_name}"
      region="${self.triggers.region}"
      role_arn="${self.triggers.role_arn}"
      chart_version="${self.triggers.chart_version}"
      kubeconfig="$(mktemp)"
      trap 'rm -f "$kubeconfig"' EXIT
      aws eks update-kubeconfig --name "$cluster_name" --region "$region" --kubeconfig "$kubeconfig" >/dev/null
      export KUBECONFIG="$kubeconfig"
      helm repo add eks https://aws.github.io/eks-charts >/dev/null 2>&1 || true
      helm repo update eks >/dev/null
      helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
        --namespace kube-system \
        --version "$chart_version" \
        --set clusterName="$cluster_name" \
        --set serviceAccount.create=true \
        --set serviceAccount.name=aws-load-balancer-controller-sa \
        --set "serviceAccount.annotations.eks\.amazonaws\.com/role-arn=$role_arn" \
        --wait --timeout 10m
    EOT
  }
}

module "vpc_cni_irsa_role" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.55"

  role_name             = "${module.eks.cluster_name}-vpc-cni"
  attach_vpc_cni_policy = true
  vpc_cni_enable_ipv4   = true
  vpc_cni_enable_ipv6   = true

  role_policy_arns = {
    vpc_cni_policy = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
  }

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:aws-node"]
    }
  }
}

module "ebs_csi_irsa_role" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.55"

  role_name             = "${module.eks.cluster_name}-ebs-csi"
  attach_ebs_csi_policy = true

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:ebs-csi-controller-sa"]
    }
  }
}
