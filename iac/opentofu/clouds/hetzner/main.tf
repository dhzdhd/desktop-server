terraform {
  backend "s3" {
    key                         = "clouds/hetzner/terraform.tfstate"
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_metadata_api_check     = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true
  }

  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "~> 1.50"
    }
  }
}

provider "hcloud" {}

module "vm" {
  source = "../../modules/hetzner-vm"

  prefix        = var.prefix
  location      = var.location
  server_type   = var.server_type
  user          = var.user
  pub_key_path  = var.pub_key_path
  priv_key_path = var.priv_key_path
}

module "bootstrap" {
  source = "../../modules/server-bootstrap"

  ip                   = module.vm.public_ip
  ssh_user             = module.vm.ssh_user
  ssh_private_key_path = module.vm.ssh_private_key_path

  depends_on = [module.vm]
}
