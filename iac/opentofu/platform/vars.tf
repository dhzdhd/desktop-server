variable "bucket_name" {
  description = "Globally unique B2 bucket name"
  type        = string
  default     = "dhzdhd-server-backups"
}

variable "domain" {
  description = "Base domain for all services"
  type        = string
  default     = "dhzdhd.dev"
}
