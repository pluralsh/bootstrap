data "aws_caller_identity" "current" {}

data "aws_iam_session_context" "current" {
  # This data source provides information on the IAM source role of an STS assumed role
  # For non-role ARNs, this data source simply passes the ARN through issuer ARN
  # Ref https://github.com/terraform-aws-modules/terraform-aws-eks/issues/2327#issuecomment-1355581682
  # Ref https://github.com/hashicorp/terraform-provider-aws/issues/28381
  arn = data.aws_caller_identity.current.arn
}

data "aws_partition" "current" {}

locals {
  cluster_admin_policy = "arn:${data.aws_partition.current.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  stacks_arn           = "arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:role/${var.cluster_name}-plrl-stacks"
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.0"

  cluster_name    = var.cluster_name
  cluster_version = var.next_kubernetes_version

  cluster_endpoint_public_access = var.public

  vpc_id                   = module.vpc.vpc_id
  subnet_ids               = module.vpc.private_subnets
  control_plane_subnet_ids = module.vpc.public_subnets

  create_kms_key = true

  # Access entries only, no aws-auth ConfigMap. EKS creates the managed node groups' entries; Karpenter's node role
  # gets one from its module (karpenter.tf).
  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = false

  access_entries = {
    admin = {
      principal_arn = var.admin_arn
      type          = "STANDARD"
      policy_associations = {
        admin = {
          policy_arn = "arn:${data.aws_partition.current.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = {
            type = "cluster"
          }
        }
      }
    }
    stacks = {
      principal_arn = local.stacks_arn
      type          = "STANDARD"
      policy_associations = {
        admin = {
          policy_arn = local.cluster_admin_policy
          access_scope = {
            type = "cluster"
          }
        }
      }
    }
  }

  kms_key_administrators = concat([
    data.aws_iam_session_context.current.issuer_arn
  ], var.additional_kms_administrators)

  # the module only opens DNS and ephemeral ports between nodes; Agent Substrate's workers reach ate-api-server,
  # atenet-router and atenet-egress on 443 on other nodes
  node_security_group_additional_rules = {
    ingress_self_https = {
      description = "Node to node HTTPS"
      protocol    = "tcp"
      from_port   = 443
      to_port     = 443
      type        = "ingress"
      self        = true
    }
    # EKS metrics-server addon listens on 10251; without this, apiserver cannot
    # reach the extension API and Traefik HPAs stay Failed (memory <unknown>).
    ingress_cluster_metrics_server = {
      description                   = "Cluster API to metrics-server"
      protocol                      = "tcp"
      from_port                     = 10251
      to_port                       = 10251
      type                          = "ingress"
      source_cluster_security_group = true
    }
  }

  node_security_group_tags = {
    "karpenter.sh/discovery" = var.cluster_name
  }

  # Small system MNG for Karpenter and other CriticalAddonsOnly workloads; general capacity is Karpenter NodePools.
  eks_managed_node_group_defaults = merge(var.node_group_defaults, {
    cluster_version = var.next_kubernetes_version
  })
  eks_managed_node_groups = var.managed_node_groups

  create_cloudwatch_log_group = var.create_cloudwatch_log_group

  depends_on = [module.vpc.nat_ids] # This ensures that the VPC NAT gateways are created before the EKS cluster
}
