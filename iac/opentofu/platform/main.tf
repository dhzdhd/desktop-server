terraform {
  backend "s3" {
    key                         = "platform/terraform.tfstate"
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_metadata_api_check     = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true
  }

  required_providers {
    b2 = {
      source = "Backblaze/b2"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
    external = {
      source  = "hashicorp/external"
      version = "~> 2"
    }
  }
}

provider "b2" {}

resource "b2_bucket" "backups" {
  bucket_name = var.bucket_name
  bucket_type = "allPrivate"
}

resource "b2_application_key" "backrest" {
  key_name     = "${var.bucket_name}-backrest"
  capabilities = ["listBuckets", "listFiles", "readFiles", "writeFiles", "deleteFiles"]
  bucket_ids   = [b2_bucket.backups.bucket_id]
}

resource "random_password" "secret" {
  for_each = toset([
    "postgres",
    "authelia_db",
    "kutt_db",
    "immich_db",
    "miniflux_db",
    "authelia_reset_jwt",
    "authelia_session",
    "authelia_storage",
    "authelia_hmac",
    "kutt_jwt",
    "papra_auth",
    "vaultwarden_admin",
    "restic",
    "vaultwarden_oidc",
    "kutt_oidc",
    "immich_oidc",
    "grafana_oidc",
    "papra_oidc",
    "tome_oidc",
    "karakeep_oidc",
    "karakeep_nextauth",
    "karakeep_meili",
    "miniflux_oidc",
    "stump_oidc",
    "stump_db",
    "olivetin_oidc",
  ])

  length  = 48
  special = false
}

data "external" "digest" {
  for_each = toset(local.clients)

  program = ["python3", "${path.module}/scripts/pbkdf2_digest.py"]
  query = {
    password  = random_password.secret["${each.key}_oidc"].result
    cache_dir = local.digest_dir
  }
}

locals {
  env_path   = "${path.module}/../../../.env"
  digest_dir = "${path.module}/digests"

  clients   = ["vaultwarden", "kutt", "immich", "grafana", "papra", "tome", "karakeep", "miniflux", "stump", "olivetin"]
  user_keys = ["AUTHELIA_NOTIFIER_SMTP_USERNAME", "AUTHELIA_NOTIFIER_SMTP_PASSWORD", "CF_DNS_API_TOKEN", "EMAIL"]

  existing_lines   = fileexists(local.env_path) ? split("\n", file(local.env_path)) : []
  assignment_lines = [for l in local.existing_lines : l if can(regex("^[A-Za-z_][A-Za-z0-9_]*=", l))]
  parsed = [for l in local.assignment_lines : {
    key   = regex("^[A-Za-z_][A-Za-z0-9_]*", l)
    value = join("=", slice(split("=", l), 1, length(split("=", l))))
  }]
  existing = { for p in local.parsed : p.key => p.value }

  user_missing = [for k in local.user_keys : k if lookup(local.existing, k, "") == ""]

  generated = {
    DOMAIN                                                 = var.domain
    POSTGRES_USER                                          = "postgres"
    POSTGRES_PASSWORD                                      = random_password.secret["postgres"].result
    POSTGRES_DB                                            = "postgres"
    POSTGRES_MULTIPLE_DATABASES                            = "authelia,kutt,immich,miniflux,stump"
    POSTGRES_MULTIPLE_PASSWORDS                            = join(",", [random_password.secret["authelia_db"].result, random_password.secret["kutt_db"].result, random_password.secret["immich_db"].result, random_password.secret["miniflux_db"].result, random_password.secret["stump_db"].result])
    AUTHELIA_IDENTITY_VALIDATION_RESET_PASSWORD_JWT_SECRET = random_password.secret["authelia_reset_jwt"].result
    AUTHELIA_SESSION_SECRET                                = random_password.secret["authelia_session"].result
    AUTHELIA_STORAGE_ENCRYPTION_KEY                        = random_password.secret["authelia_storage"].result
    AUTHELIA_IDENTITY_PROVIDERS_OIDC_HMAC_SECRET           = random_password.secret["authelia_hmac"].result
    AUTHELIA_STORAGE_POSTGRES_USERNAME                     = "authelia"
    AUTHELIA_STORAGE_POSTGRES_PASSWORD                     = random_password.secret["authelia_db"].result
    X_AUTHELIA_CONFIG_FILTERS                              = "template"

    VAULTWARDEN_DOMAIN           = "https://vault.${var.domain}"
    VAULTWARDEN_ROCKET_PORT      = "80"
    VAULTWARDEN_SIGNUPS_ALLOWED  = "false"
    VAULTWARDEN_ADMIN_TOKEN      = random_password.secret["vaultwarden_admin"].result
    VAULTWARDEN_SSO_ENABLED      = "true"
    VAULTWARDEN_SSO_ONLY         = "true"
    VAULTWARDEN_SSO_CLIENT_ID    = "vaultwarden"
    VAULTWARDEN_SSO_CLIENT_DIGEST = replace(data.external.digest["vaultwarden"].result.digest, "$", "$$")
    VAULTWARDEN_SSO_CLIENT_SECRET = random_password.secret["vaultwarden_oidc"].result
    VAULTWARDEN_SSO_AUTHORITY    = "https://auth.${var.domain}"
    VAULTWARDEN_SSO_SCOPES       = "openid profile email offline_access"
    VAULTWARDEN_SSO_SIGNUPS_MATCH_EMAIL = "true"

    KUTT_JWT_SECRET         = random_password.secret["kutt_jwt"].result
    KUTT_DB_PASSWORD        = random_password.secret["kutt_db"].result
    KUTT_DB_NAME            = "kutt"
    KUTT_DB_USER            = "kutt"
    KUTT_OIDC_CLIENT_ID     = "kutt"
    KUTT_OIDC_CLIENT_DIGEST = replace(data.external.digest["kutt"].result.digest, "$", "$$")
    KUTT_OIDC_CLIENT_SECRET = random_password.secret["kutt_oidc"].result
    KUTT_OIDC_SCOPE         = "openid profile email"
    KUTT_OIDC_ENABLED       = "true"
    KUTT_OIDC_ISSUER        = "https://auth.${var.domain}"

    DUFS_SERVE_PATH        = "/data"
    HOMEPAGE_ALLOWED_HOSTS = "home.${var.domain}"

    IMMICH_DB_PASSWORD        = random_password.secret["immich_db"].result
    IMMICH_DB_USERNAME        = "immich"
    IMMICH_DB_DATABASE_NAME   = "immich"
    IMMICH_DB_HOSTNAME        = "db_postgres"
    IMMICH_OIDC_CLIENT_ID     = "immich"
    IMMICH_OIDC_CLIENT_DIGEST = replace(data.external.digest["immich"].result.digest, "$", "$$")
    IMMICH_CONFIG_OAUTH_CLIENT_SECRET = random_password.secret["immich_oidc"].result

    GF_PLUGINS_PREINSTALL                 = "grafana-clock-panel"
    GF_SERVER_ROOT_URL                    = "https://grafana.${var.domain}"
    GF_AUTH_GENERIC_OAUTH_ENABLED         = "true"
    GF_AUTH_DISABLE_LOGIN_FORM            = "true"
    GF_AUTH_GENERIC_OAUTH_NAME            = "Authelia"
    GF_AUTH_GENERIC_OAUTH_ICON            = "signin"
    GF_AUTH_GENERIC_OAUTH_CLIENT_ID       = "grafana"
    GF_AUTH_GENERIC_OAUTH_CLIENT_DIGEST   = replace(data.external.digest["grafana"].result.digest, "$", "$$")
    GF_AUTH_GENERIC_OAUTH_CLIENT_SECRET   = random_password.secret["grafana_oidc"].result
    GF_AUTH_GENERIC_OAUTH_SCOPES          = "openid profile email groups"
    GF_AUTH_GENERIC_OAUTH_EMPTY_SCOPES    = "false"
    GF_AUTH_GENERIC_OAUTH_AUTH_URL        = "https://auth.${var.domain}/api/oidc/authorization"
    GF_AUTH_GENERIC_OAUTH_TOKEN_URL       = "https://auth.${var.domain}/api/oidc/token"
    GF_AUTH_GENERIC_OAUTH_API_URL         = "https://auth.${var.domain}/api/oidc/userinfo"
    GF_AUTH_GENERIC_OAUTH_LOGIN_ATTRIBUTE_PATH = "preferred_username"
    GF_AUTH_GENERIC_OAUTH_GROUPS_ATTRIBUTE_PATH = "groups"
    GF_AUTH_GENERIC_OAUTH_NAME_ATTRIBUTE_PATH   = "name"
    GF_AUTH_GENERIC_OAUTH_USE_PKCE        = "true"
    GF_AUTH_GENERIC_OAUTH_ROLE_ATTRIBUTE_PATH = "\"contains(groups[*], 'admins') && 'Admin' || contains(groups[*], 'users') && 'User'\""
    GF_AUTH_GENERIC_OAUTH_AUTH_STYLE      = "InHeader"

    PAPRA_AUTH_SECRET         = random_password.secret["papra_auth"].result
    PAPRA_APP_BASE_URL        = "https://doc.${var.domain}"
    PAPRA_AUTH_PROVIDERS_CUSTOMS = "'${jsonencode([{
      providerId      = "authelia"
      providerName    = "Authelia"
      providerIconUrl = "https://www.authelia.com/images/branding/logo-cropped.png"
      clientId        = "papra"
      clientSecret    = random_password.secret["papra_oidc"].result
      type            = "oidc"
      discoveryUrl    = "https://auth.${var.domain}/.well-known/openid-configuration"
      scopes          = ["openid", "profile", "email"]
    }])}'"
    PAPRA_AUTH_OIDC_CLIENT_ID     = "papra"
    PAPRA_AUTH_OIDC_CLIENT_DIGEST = replace(data.external.digest["papra"].result.digest, "$", "$$")
    PAPRA_AUTH_OIDC_CLIENT_SECRET = random_password.secret["papra_oidc"].result

    TOME_OIDC_CLIENT_ID     = "tome"
    TOME_OIDC_CLIENT_DIGEST = replace(data.external.digest["tome"].result.digest, "$", "$$")
    TOME_OIDC_CLIENT_SECRET = random_password.secret["tome_oidc"].result

    KARAKEEP_OIDC_CLIENT_ID     = "karakeep"
    KARAKEEP_OIDC_CLIENT_DIGEST = replace(data.external.digest["karakeep"].result.digest, "$", "$$")
    KARAKEEP_OIDC_CLIENT_SECRET = random_password.secret["karakeep_oidc"].result
    KARAKEEP_NEXTAUTH_SECRET    = random_password.secret["karakeep_nextauth"].result
    KARAKEEP_MEILI_MASTER_KEY   = random_password.secret["karakeep_meili"].result

    MINIFLUX_OIDC_CLIENT_ID     = "miniflux"
    MINIFLUX_OIDC_CLIENT_DIGEST = replace(data.external.digest["miniflux"].result.digest, "$", "$$")
    MINIFLUX_OIDC_CLIENT_SECRET = random_password.secret["miniflux_oidc"].result
    MINIFLUX_DB_PASSWORD        = random_password.secret["miniflux_db"].result
    MINIFLUX_DATABASE_URL       = "postgres://miniflux:${random_password.secret["miniflux_db"].result}@db_postgres:5432/miniflux?sslmode=disable"

    STUMP_OIDC_CLIENT_ID     = "stump"
    STUMP_OIDC_CLIENT_DIGEST = replace(data.external.digest["stump"].result.digest, "$", "$$")
    STUMP_OIDC_CLIENT_SECRET = random_password.secret["stump_oidc"].result
    STUMP_DB_PASSWORD        = random_password.secret["stump_db"].result
    STUMP_DB_URL             = "postgres://stump:${random_password.secret["stump_db"].result}@db_postgres:5432/stump?sslmode=disable"

    OLIVETIN_OIDC_CLIENT_ID     = "olivetin"
    OLIVETIN_OIDC_CLIENT_DIGEST = replace(data.external.digest["olivetin"].result.digest, "$", "$$")
    OLIVETIN_OIDC_CLIENT_SECRET = random_password.secret["olivetin_oidc"].result

    BACKREST_B2_BUCKET   = b2_bucket.backups.bucket_name
    BACKREST_B2_KEY_ID   = b2_application_key.backrest.application_key_id
    BACKREST_B2_KEY      = b2_application_key.backrest.application_key
    BACKREST_REPO_PASSWORD = random_password.secret["restic"].result
  }

  generated_keys  = sort(keys(local.generated))
  generated_lines = [for k in local.generated_keys : "${k}=${local.generated[k]}"]

  kept_lines = [for l in local.existing_lines : l if trimspace(l) != "" && !contains(local.generated_keys, try(regex("^[A-Za-z_][A-Za-z0-9_]*", l), ""))]
}

resource "local_sensitive_file" "env" {
  filename        = local.env_path
  file_permission = "0600"
  content         = "${join("\n", concat(local.kept_lines, local.generated_lines))}\n"

  lifecycle {
    precondition {
      condition     = length(local.user_missing) == 0
      error_message = "Add these values to ${local.env_path} before applying: ${join(", ", local.user_missing)}"
    }
  }
}
