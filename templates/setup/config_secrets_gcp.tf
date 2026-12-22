# This file should not be commited to repository.
# GCP uses the kubernetes.bootstrap provider.

locals {
  console_values = yamldecode(data.local_sensitive_file.console.content)
  runtime_values = yamldecode(data.local_sensitive_file.runtime.content)

  # Console rejects blank configuration values, and identity is optional.
  console_identity = try(trimspace(local.console_values.secrets.identity), "") != "" ? {
    identity = local.console_values.secrets.identity
  } : {}
}

resource "kubernetes_namespace" "infra" {
  provider = kubernetes.bootstrap

  metadata {
    name = "infra"
  }

  depends_on = [module.mgmt.cluster, module.mgmt.ready]
}

resource "kubernetes_secret" "console_config" {
  provider = kubernetes.bootstrap

  metadata {
    name      = "console-config"
    namespace = kubernetes_namespace.infra.metadata[0].name
  }

  type = "Opaque"

  data = merge({
    consoleDns = tostring(try(local.console_values.ingress.console_dns, ""))
    kasDns     = tostring(try(local.console_values.ingress.kas_dns, ""))

    clusterIssuer = "plural"

    provider = tostring(try(local.console_values.provider, ""))

    jwt                = tostring(try(local.console_values.secrets.jwt, ""))
    erlang             = tostring(try(local.console_values.secrets.erlang, ""))
    aesKey             = tostring(try(local.console_values.secrets.aes_key, ""))
    key                = tostring(try(local.console_values.secrets.key, ""))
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
  }, local.console_identity)

  depends_on = [kubernetes_namespace.infra, module.mgmt.cluster, module.mgmt.ready]
}

resource "kubernetes_secret" "runtime_config" {
  provider = kubernetes.bootstrap

  metadata {
    name      = "runtime-config"
    namespace = kubernetes_namespace.infra.metadata[0].name
  }

  type = "Opaque"

  data = {
    ownerEmail    = tostring(try(local.runtime_values.ownerEmail, ""))
    pluralToken   = tostring(try(local.runtime_values.pluralToken, ""))
    acmeEABKid    = tostring(try(local.runtime_values.acmeEAB.kid, ""))
    acmeEABSecret = tostring(try(local.runtime_values.acmeEAB.secret, ""))
  }

  depends_on = [kubernetes_namespace.infra, module.mgmt.cluster, module.mgmt.ready]
}
