data "aws_eks_cluster_auth" "cluster" {
  name = module.eks.cluster_name

  depends_on = [module.eks]
}

resource "plural_cluster" "this" {
  provider = plural.cluster

  handle = var.cluster
  name   = var.cluster
  tags = {
    fleet = var.fleet
    tier  = var.tier
    role  = "workload"
  }

  metadata = jsonencode({
    tier     = var.tier
    dns_zone = try(local.vpc.ingress_dns_zone, "example.com")
    iam = {
      load_balancer = module.addons.gitops_metadata.aws_load_balancer_controller_iam_role_arn
      external_dns  = module.externaldns_irsa_role.iam_role_arn
      cert_manager  = module.externaldns_irsa_role.iam_role_arn
    }
    karpenter = {
      queue                  = module.karpenter.queue_name
      node_role              = module.karpenter.node_iam_role_name
      node_security_group_id = module.eks.node_security_group_id
    }
    cluster_endpoint = module.eks.cluster_endpoint
    cluster_name     = module.eks.cluster_name

    vpc_id = local.vpc.vpc_id
    region = var.region

    network = {
      private_subnets = local.vpc.private_subnets
      public_subnets  = local.vpc.public_subnets
    }
  })

  depends_on = [
    module.addons,
    module.karpenter,
    module.ebs_csi_irsa_role,
    module.vpc_cni_irsa_role,
    module.externaldns_irsa_role
  ]
}
