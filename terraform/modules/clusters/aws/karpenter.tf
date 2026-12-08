data "aws_partition" "current" {}

# Karpenter IAM / Pod Identity / interruption queue / node role. Helm and the default NodePool are applied by
# GlobalServices (setup/globalservices/karpenter*.yaml) using plural_cluster metadata below.
#
# Private subnets come from a shared VPC service context, so EC2NodeClasses select them by id from metadata instead of
# a karpenter.sh/discovery tag (which would collide across clusters in the same VPC).
module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "~> 20.37"

  cluster_name          = module.eks.cluster_name
  enable_v1_permissions = true

  namespace                       = "karpenter"
  service_account                 = "karpenter"
  create_pod_identity_association = true

  queue_name = substr("${var.cluster}-karpenter", 0, 80)

  node_iam_role_name            = substr("${var.cluster}-karpenter", 0, 64)
  node_iam_role_use_name_prefix = false
  create_access_entry           = true
  node_iam_role_additional_policies = {
    AmazonSSMManagedInstanceCore = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }
}

resource "aws_ec2_tag" "karpenter_node_sg" {
  resource_id = module.eks.node_security_group_id
  key         = "karpenter.sh/discovery"
  value       = module.eks.cluster_name
}

# Karpenter EC2 is outside TF state. depends_on eks/karpenter so this resource is destroyed first and the
# provisioner clears those instances before the node security group / VPC tear down.
resource "null_resource" "karpenter_destroy_cleanup" {
  triggers = {
    cluster_name = var.cluster
    region       = var.region
  }

  depends_on = [module.eks, module.karpenter]

  provisioner "local-exec" {
    when        = destroy
    # /bin/sh is dash on Debian/Ubuntu and rejects `set -o pipefail`
    interpreter = ["/bin/bash", "-c"]

    command = <<-EOT
      set -euo pipefail

      cluster_name="${self.triggers.cluster_name}"
      region="${self.triggers.region}"
      instance_ids="$(aws ec2 describe-instances \
        --region "$region" \
        --filters "Name=tag:kubernetes.io/cluster/$cluster_name,Values=owned" "Name=tag-key,Values=karpenter.sh/nodepool" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
        --query 'Reservations[].Instances[].InstanceId' \
        --output text)"

      if [ -z "$instance_ids" ] || [ "$instance_ids" = "None" ]; then
        exit 0
      fi

      aws ec2 terminate-instances --region "$region" --instance-ids $instance_ids >/dev/null
      aws ec2 wait instance-terminated --region "$region" --instance-ids $instance_ids
    EOT
  }
}
