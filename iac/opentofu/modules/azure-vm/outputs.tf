output "public_ip" {
  value = azurerm_public_ip.public_ip.ip_address
}

output "ssh_user" {
  value = var.user
}

output "ssh_private_key_path" {
  value = var.priv_key_path
}
