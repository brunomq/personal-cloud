variable "region" {
  description = "OCI region (must match backend region)"
  type        = string
}

variable "compartment_ocid" {
  description = "Compartment to provision into (root compartment OCID)"
  type        = string
}

variable "home_ip_cidr" {
  description = "Your public IP as CIDR for SSH access"
  type        = string
}

variable "ssh_public_key_path" {
  description = "Path to the VM SSH public key"
  type        = string
}

variable "app_domain" {
  description = "Base domain for Coolify apps (Cloudflare-managed)"
  type        = string
  default     = ""
}

variable "cloudflare_ipv4_cidrs" {
  description = "Cloudflare edge IPv4 ranges allowed to reach HTTP/HTTPS (origin allowlist). Refresh from https://www.cloudflare.com/ips-v4 (see cloudflare.auto.tfvars)"
  type        = list(string)
  default     = []
}
