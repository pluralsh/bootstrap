# Karpenter for general mgmt capacity and (when enabled) the devbox NodePool. IAM, Pod Identity, the interruption
# queue and the shared node role live here; Helm is setup/karpenter.yaml, the default NodePool is
# services/karpenter/default.yaml.liquid, and the devbox pool stays in services/devbox.
#
# A small system managed node group (eks.tf) runs Karpenter and other CriticalAddonsOnly workloads. Everything else
# schedules onto Karpenter NodePools, which also removes the blue/green managed node group dance for upgrades.

module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "~> 20.37"

  cluster_name          = module.eks.cluster_name
  enable_v1_permissions = true

  namespace                       = "karpenter"
  service_account                 = "karpenter"
  create_pod_identity_association = true

  queue_name = substr("${var.cluster_name}-karpenter", 0, 80)

  # Name kept as *-devbox so existing installs that already created this role keep the same IAM principal; both the
  # default and devbox EC2NodeClasses use it.
  node_iam_role_name            = substr("${var.cluster_name}-devbox", 0, 64)
  node_iam_role_use_name_prefix = false
  # Karpenter's nodes authenticate their kubelet through this access entry; without it they launch but never register.
  create_access_entry = true
  node_iam_role_additional_policies = {
    AmazonSSMManagedInstanceCore = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }
}

# Preserve state from when Karpenter was devbox-only (module.devbox_karpenter[0]).
moved {
  from = module.devbox_karpenter[0]
  to   = module.karpenter
}

output "karpenter_queue" {
  value = module.karpenter.queue_name
}

output "karpenter_node_role" {
  value = module.karpenter.node_iam_role_name
}

output "karpenter_subnet_ids" {
  value = join(",", module.vpc.private_subnets)
}

output "karpenter_node_security_group_id" {
  value = module.eks.node_security_group_id
}

# Aliases kept for devbox liquid templates and existing stack output imports.
output "devbox_karpenter_queue" {
  value = module.karpenter.queue_name
}

output "devbox_node_role" {
  value = module.karpenter.node_iam_role_name
}

output "devbox_subnet_ids" {
  value = join(",", module.vpc.private_subnets)
}

output "devbox_node_security_group_id" {
  value = module.eks.node_security_group_id
}
