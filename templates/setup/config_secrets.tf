# This file should not be committed to the repository.
# GCP uses the kubernetes.bootstrap provider.
# Bootstrap-only (use_cli=true). Stacks set use_cli=false and skip these.

locals {
  # try() avoids [0] errors when use_cli=false (count=0) and keeps types consistent.
  console_values = yamldecode(try(data.local_sensitive_file.console[0].content, "{}"))
  runtime_values = yamldecode(try(data.local_sensitive_file.runtime[0].content, "{}"))
}

resource "kubernetes_namespace" "infra" {
  count = var.use_cli ? 1 : 0

  metadata {
    name = "infra"
  }

  depends_on = [module.mgmt.cluster, module.mgmt.ready]
}

resource "kubernetes_secret" "console_config" {
  count = var.use_cli ? 1 : 0

  metadata {
    name      = "console-config"
    namespace = kubernetes_namespace.infra[0].metadata[0].name
  }

  type = "Opaque"

  data = {
    consoleDns = tostring(try(local.console_values.ingress.console_dns, ""))
    kasDns     = tostring(try(local.console_values.ingress.kas_dns, ""))

    clusterIssuer = "plural"

    provider = tostring(try(local.console_values.provider, ""))

    jwt                = tostring(try(local.console_values.secrets.jwt, ""))
    erlang             = tostring(try(local.console_values.secrets.erlang, ""))
    aesKey             = tostring(try(local.console_values.secrets.aes_key, ""))
    key                = tostring(try(local.console_values.secrets.key, ""))
    identity           = tostring(try(local.console_values.secrets.identity, ""))
    pluralClientId     = tostring(try(local.console_values.secrets.plural_client_id, ""))
    pluralClientSecret = tostring(try(local.console_values.secrets.plural_client_secret, ""))
    adminName          = tostring(try(local.console_values.secrets.admin_name, ""))
    adminEmail         = tostring(try(local.console_values.secrets.admin_email, ""))
    adminPassword      = tostring(try(local.console_values.secrets.admin_password, ""))
    clusterName        = tostring(try(local.console_values.secrets.cluster_name, ""))

    pluralToken   = tostring(try(local.console_values.extraSecretEnv.PLURAL_TOKEN, ""))
    kasApi        = tostring(try(local.console_values.extraSecretEnv.KAS_API_SECRET, ""))
    kasPrivateApi = tostring(try(local.console_values.extraSecretEnv.KAS_PRIVATE_API_SECRET, ""))
    kasRedis      = tostring(try(local.console_values.extraSecretEnv.KAS_REDIS_SECRET, ""))
    postgresUrl   = tostring(try(local.console_values.extraSecretEnv.POSTGRES_URL, ""))
  }

  depends_on = [kubernetes_namespace.infra, module.mgmt.cluster, module.mgmt.ready]
}

resource "kubernetes_secret" "runtime_config" {
  count = var.use_cli ? 1 : 0

  metadata {
    name      = "runtime-config"
    namespace = kubernetes_namespace.infra[0].metadata[0].name
  }

  type = "Opaque"

  data = {
    ownerEmail    = tostring(try(local.runtime_values.ownerEmail, ""))
    pluralToken   = tostring(try(local.runtime_values.pluralToken, ""))
    acmeEABKid    = tostring(try(local.runtime_values.acmeEAB.kid, ""))
    acmeEABSecret = tostring(try(local.runtime_values.acmeEAB.secret, ""))
{{- if eq .Provider "aws" }}
    vpcCidr       = module.mgmt.vpc.vpc_cidr_block
{{- end }}
  }

  depends_on = [kubernetes_namespace.infra, module.mgmt.cluster, module.mgmt.ready]
}
