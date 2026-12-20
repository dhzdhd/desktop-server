variable "ip" {
  type = string
}

variable "ssh_user" {
  type = string
}

variable "ssh_private_key_path" {
  type = string
}

variable "domain" {
  type    = string
  default = "dhzdhd.dev"
}

variable "cloudflare_zone_id" {
  type    = string
  default = "137d6017a29b7feb91abcc9840b375b3"
}
