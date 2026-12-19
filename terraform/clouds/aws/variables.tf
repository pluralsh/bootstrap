variable "cluster_name" {
  type    = string
  default = "plural"
}

variable "db_name" {
  type    = string
  default = ""
}

variable "db_storage" {
  type    = number
  default = 20
}

variable "postgres_vsn" {
  type    = string
  default = "14"
}

variable "create_db" {
  type    = bool
  default = true
}

variable "kubernetes_version" {
  type    = string
  default = "1.37"
}

variable "next_kubernetes_version" {
  type    = string
  default = "1.37"
}


variable "managed_node_groups" {
  type = any
  # Bootstrap plane only: Karpenter and other CriticalAddonsOnly pods. General capacity is Karpenter NodePools.
  default = {
    system = {
      use_name_prefix = true
      desired_size    = 2
      min_size        = 2
      max_size        = 3
      labels = {
        "plural.sh/node-pool" = "system"
      }
      # No CriticalAddonsOnly: plural up installs cert-manager/flux/console via Helm before GitOps
      # Karpenter exists, so a taint here leaves those pods Pending and fails the bootstrap apply.
    }
  }
}

variable "admin_arn" {
  type    = string
  default = ""
}

variable "public" {
  type    = bool
  default = true
}

variable "vpc_name" {
  type    = string
  default = ""
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "private_subnets" {
  type    = list(string)
  default = ["10.0.16.0/20", "10.0.32.0/20", "10.0.48.0/20"]
}

variable "public_subnets" {
  type    = list(string)
  default = ["10.0.101.0/24", "10.0.102.0/24", "10.0.103.0/24"]
}

variable "deletion_protection" {
  type    = bool
  default = true
}

variable "backup_retention_period" {
  type    = number
  default = 7
}

variable "db_instance_class" {
  default = "db.t4g.large"
}

variable "node_group_defaults" {
  type = any
  default = {
    instance_types = ["t3.xlarge", "t3a.xlarge"]
    block_device_mappings = [
      {
        device_name = "/dev/xvda"
        ebs = {
          volume_size           = 50
          volume_type           = "gp3"
          delete_on_termination = true
          encrypted             = true
        }
      }
    ]
    disk_size = 50
  }
}

variable "create_cloudwatch_log_group" {
  type    = bool
  default = false
}

variable "monitoring_role" {
  type    = string
  default = ""
}

variable "additional_kms_administrators" {
  type    = list(string)
  default = []
}
