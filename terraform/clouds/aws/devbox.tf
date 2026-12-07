# Plural devboxes: the bucket Substrate keeps actor snapshots in, and the EKS Pod Identity roles ate-api-server and
# atelet reach it with. Devbox homes are EBS volumes from the EBS CSI driver, snapshotted through the
# snapshot-controller add-on (runtime.tf). Karpenter (karpenter.tf) runs the devbox NodePool; the NodePool and
# EC2NodeClass are in services/devbox.
#
# Karpenter rather than a managed node group: a node group spanning zones is one Auto Scaling group whose zone the
# cluster autoscaler can't choose, while Karpenter launches each node in the zone its pending worker needs. It also
# turns on nested virtualization, which EKS drops from managed node groups' launch templates and microvm sandboxes
# need.

variable "devbox_enabled" {
  type    = bool
  default = true
}

locals {
  devbox       = var.devbox_enabled ? 1 : 0
  devbox_roles = var.devbox_enabled ? toset(["ate-api-server", "atelet"]) : toset([])
}

resource "aws_s3_bucket" "devbox" {
  count         = local.devbox
  bucket_prefix = substr("${var.cluster_name}-ate-", 0, 37)
  # snapshots only outlive their devboxes, which go with the cluster
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "devbox" {
  count                   = local.devbox
  bucket                  = aws_s3_bucket.devbox[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_iam_policy_document" "devbox_assume" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "devbox_bucket" {
  count = local.devbox

  statement {
    actions   = ["s3:ListBucket", "s3:GetBucketLocation", "s3:ListBucketMultipartUploads"]
    resources = [aws_s3_bucket.devbox[0].arn]
  }

  statement {
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:AbortMultipartUpload",
      "s3:ListMultipartUploadParts",
    ]
    resources = ["${aws_s3_bucket.devbox[0].arn}/*"]
  }
}

resource "aws_iam_role" "devbox" {
  for_each           = local.devbox_roles
  name               = substr("${var.cluster_name}-${each.key}", 0, 64)
  assume_role_policy = data.aws_iam_policy_document.devbox_assume.json
}

resource "aws_iam_role_policy" "devbox" {
  for_each = local.devbox_roles
  name     = "substrate-snapshots"
  role     = aws_iam_role.devbox[each.key].id
  policy   = data.aws_iam_policy_document.devbox_bucket[0].json
}

resource "aws_eks_pod_identity_association" "devbox" {
  for_each        = local.devbox_roles
  cluster_name    = module.eks.cluster_name
  namespace       = "ate-system"
  service_account = each.key
  role_arn        = aws_iam_role.devbox[each.key].arn
}

output "devbox_snapshot_location" {
  value = try("s3://${aws_s3_bucket.devbox[0].id}/substrate/", "")
}
