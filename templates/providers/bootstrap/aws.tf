terraform {
  required_version = ">= 1.0"

  backend "s3" {
    bucket = "{{ .Bucket }}"
    key    = "{{ .Cluster }}/bootstrap/terraform.tfstate"
    region = "{{ .Region }}"
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "< 6.0.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.10"
    }
    random = {
      source  = "hashicorp/random"
      version = "3.6.0"
    }
    null = {
      source  = "hashicorp/null"
      version = ">= 3.2.1"
    }
    helm = {
      source  = "hashicorp/helm"
      version = ">= 3.0.0, < 4.0.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "2.5.2"
    }
    plural = {
      source  = "pluralsh/plural"
      version = ">= 0.2.26"
    }
  }
}

provider "aws" {
  region = "{{ .Region }}"
}

data "aws_eks_cluster" "cluster" {
  name = module.mgmt.cluster.cluster_name

  # Keep depends_on: cluster_name is known at plan time, so without this a fresh
  # bootstrap fails with "reading EKS Cluster: couldn't find resource".
  # (Do not wrap in BEGIN REMOVE — plural strips that and breaks first apply.)
  depends_on = [module.mgmt.cluster]
}

data "aws_eks_cluster_auth" "cluster" {
  name = module.mgmt.cluster.cluster_name

  depends_on = [module.mgmt.cluster]
}

provider "kubernetes" {
  host                   = module.mgmt.cluster_endpoint
  cluster_ca_certificate = base64decode(module.mgmt.cluster_certificate_authority_data)
  token                  = data.aws_eks_cluster_auth.cluster.token
}

provider "helm" {
  kubernetes = {
    host                   = module.mgmt.cluster.cluster_endpoint
    cluster_ca_certificate = base64decode(module.mgmt.cluster.cluster_certificate_authority_data)
    token                  = data.aws_eks_cluster_auth.cluster.token
  }
}

provider "plural" {
  use_cli = var.use_cli # If you want to have a Plural stack manage your console, comment this out and use the `actor` field

  kubeconfig = {
    host                   = module.mgmt.cluster_endpoint
    cluster_ca_certificate = base64decode(module.mgmt.cluster_certificate_authority_data)
    token                  = data.aws_eks_cluster_auth.cluster.token
  }
}

## useful outputs dumped here, can be moved to a separate file post-generate
output "cloudwatch_iam_arn" {
  value = module.mgmt.cloudwatch_iam_arn
}

output "vpc_id" {
  value = module.mgmt.vpc.vpc_id
}

variable "use_cli" {
  type    = bool
  default = true
}
