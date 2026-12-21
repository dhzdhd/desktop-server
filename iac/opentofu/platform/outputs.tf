output "bucket_name" {
  value = b2_bucket.backups.bucket_name
}

output "env_file" {
  value = abspath(local.env_path)
}

output "immich_oidc_secret" {
  value     = random_password.secret["immich_oidc"].result
  sensitive = true
}
