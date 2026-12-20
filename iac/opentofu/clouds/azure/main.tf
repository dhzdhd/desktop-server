terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">=4.39"
    }
  }
}

provider "azurerm" {
  features {}

  resource_provider_registrations = "none"
  disable_correlation_request_id  = true
  disable_terraform_partner_id    = true
}

module "vm" {
  source = "../../modules/azure-vm"

  prefix        = var.prefix
  location      = var.location
  zone          = var.zone
  size          = var.size
  pub_key_path  = var.pub_key_path
  priv_key_path = var.priv_key_path
  user          = var.user
}

module "bootstrap" {
  source = "../../modules/server-bootstrap"

  ip                   = module.vm.public_ip
  ssh_user             = module.vm.ssh_user
  ssh_private_key_path = module.vm.ssh_private_key_path

  depends_on = [module.vm]
}
