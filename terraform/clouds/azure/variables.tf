variable "cluster_name" {
  type    = string
  default = "plural"
}

variable "db_name_prefix" {
  type    = string
  default = "plural"
}

variable "create_db" {
  type    = bool
  default = true
}

variable "kubernetes_version" {
  type     = string
  default  = "1.37"
  nullable = false

  validation {
    condition     = can(regex("^[0-9]+[.][0-9]+([.][0-9]+)?$", var.kubernetes_version))
    error_message = "Use an AKS version in major.minor or major.minor.patch format."
  }
}

variable "next_kubernetes_version" {
  type        = string
  default     = ""
  nullable    = false
  description = "Leave the AKS control plane target empty to match kubernetes_version."

  validation {
    condition     = var.next_kubernetes_version == "" || can(regex("^[0-9]+[.][0-9]+([.][0-9]+)?$", var.next_kubernetes_version))
    error_message = "Provide a major.minor or major.minor.patch target, or leave it empty."
  }
}

variable "create_resource_group" {
  type    = bool
  default = false
}

variable "resource_group_name" {
  type    = string
  default = "plural"
}

variable "location" {
  type    = string
  default = "centralus"
}

variable "network_name" {
  type    = string
  default = ""
}

variable "network_cidrs" {
  type    = list(string)
  default = ["10.52.0.0/16"]
}

variable "subnet_cidrs" {
  type    = list(string)
  default = ["10.52.0.0/20"]
}

variable "postgres_cidrs" {
  type    = list(string)
  default = ["10.52.16.0/24"]
}

variable "postgres_disk" {
  type    = number
  default = 32768
}

variable "postgres_sku" {
  type    = string
  default = "GP_Standard_D4s_v3"
}

variable "workload_identity_enabled" {
  type    = bool
  default = true
}

variable "postgres_dns_zone" {
  default = "plrl.postgres.database.azure.com"
}

variable "network_link_name" {
  default = "plrl.postgres.com"
}

variable "mysql_dns_zone" {
  default = "plrl.mysql.database.azure.com"
}

variable "mysql_network_link_name" {
  default = "plrl.mysql.com"
}

variable "custom_ca_trust_certificates" {
  description = "Base64-encoded public CA certificates trusted on every node. Changing this list can reimage nodes."
  type        = list(string)
  default     = null
}

variable "container_insights_mode" {
  description = "Use preserve for a 9.x migration, managed for bootstrap's rule, external_rule for an existing rule or disabled to turn monitoring off."
  type        = string
  default     = "managed"
}

variable "node_resource_group" {
  description = "Optional node resource group name for new clusters. Existing clusters keep their live group."
  type        = string
  default     = null
}

variable "system_pool_vm_size" {
  description = "New clusters default to Standard_D4s_v3. Leave unset to preserve the existing system pool size on upgrades."
  type        = string
  default     = null
}

variable "node_pools" {
  # Pool options can differ between entries. map(any) coerces them to one shape.
  type     = any
  nullable = false

  validation {
    condition     = can(keys(var.node_pools))
    error_message = "Provide node_pools as a map keyed by pool name."
  }

  default = {
    blue = {
      vm_size             = "Standard_D4s_v3"
      node_count          = 3
      min_count           = 1
      max_count           = 20
      enable_auto_scaling = true
    }
    green = {
      vm_size             = "Standard_D4s_v3"
      node_count          = 3
      min_count           = 1
      max_count           = 20
      enable_auto_scaling = true
    }
  }
}
