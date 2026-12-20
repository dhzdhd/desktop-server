output "vm_public_ip" {
  value = module.vm.public_ip
}

output "ssh_command" {
  value = "ssh -i ${module.vm.ssh_private_key_path} ${module.vm.ssh_user}@${module.vm.public_ip}"
}
