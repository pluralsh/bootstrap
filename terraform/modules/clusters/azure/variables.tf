variable "cluster" {
  type    = string
  default = "plural"
}

variable "fleet" {
  type = string
}

variable "tier" {
  type = string
}

variable "kubernetes_version" {
  type     = string
  default  = "1.36"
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

variable "resource_group_name" {
  type    = string
  default = "plural"
}

variable "region" {
  description = "Fallback for older network contexts without a VNet location."
  type        = string
  default     = null
}

variable "workload_identity_enabled" {
  type    = bool
  default = true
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
    plural = {
      vm_size             = "Standard_D2s_v3"
      node_count          = 3
      min_count           = 1
      max_count           = 20
      enable_auto_scaling = true
    }
  }
}
