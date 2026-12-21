terraform {
  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5"
    }
    ansible = {
      source  = "ansible/ansible"
      version = "~> 1"
    }
  }
}

resource "terraform_data" "galaxy" {
  triggers_replace = filesha256("${path.module}/../../../ansible/requirements.yml")

  provisioner "local-exec" {
    command = "ansible-galaxy install -r ${path.module}/../../../ansible/requirements.yml"
  }
}

resource "cloudflare_dns_record" "www" {
  zone_id = var.cloudflare_zone_id
  name    = var.domain
  ttl     = 3600
  type    = "A"
  content = var.ip
  proxied = false
}

resource "ansible_group" "local" {
  name      = "local"
  children  = []
  variables = {}
}

resource "ansible_group" "server" {
  name      = "server"
  children  = []
  variables = {}
}

resource "ansible_host" "local" {
  name   = "local"
  groups = [ansible_group.local.name]
}

resource "ansible_host" "server" {
  name   = "server"
  groups = [ansible_group.server.name]
}

resource "ansible_playbook" "local" {
  playbook   = "${path.module}/../../../ansible/playbooks/local.yml"
  name       = "localhost"
  groups     = ["local"]
  replayable = true
  check_mode = false
  verbosity  = 4
  extra_vars = {
    ansible_hostname   = "localhost"
    ansible_connection = "local"
  }
  var_files = [
    "${path.module}/../../../ansible/vars/env.yml",
    "${path.module}/../../../ansible/vars/files.yml",
  ]

  depends_on = [
    terraform_data.galaxy,
    cloudflare_dns_record.www,
    ansible_host.local,
    ansible_host.server
  ]
}

resource "ansible_playbook" "server" {
  playbook   = "${path.module}/../../../ansible/playbooks/server.yml"
  name       = var.ip
  groups     = ["server"]
  replayable = true
  check_mode = false
  verbosity  = 4
  extra_vars = {
    ansible_user                 = var.ssh_user
    ansible_ssh_private_key_file = var.ssh_private_key_path
    ansible_ssh_common_args      = "-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
  }
  var_files = [
    "${path.module}/../../../ansible/vars/env.yml",
    "${path.module}/../../../ansible/vars/files.yml",
  ]

  depends_on = [
    ansible_playbook.local
  ]
}
