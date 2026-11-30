variable "region" {
  description = "Vultr region ID."
  type        = string
}

variable "plan" {
  description = "Vultr shared-CPU plan ID. Flatcar PXE boot requires at least 3 GB RAM; choose an available plan with at least 4 GB."
  type        = string
}

variable "fqdn" {
  description = "Public DNS name for the CA endpoint."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9.-]+$", var.fqdn)) && can(regex("\\.", var.fqdn))
    error_message = "fqdn must be a DNS name containing only letters, digits, dots, and hyphens."
  }
}

variable "ssh_public_key" {
  description = "SSH public key authorized for the Flatcar core user."
  type        = string

  validation {
    condition     = length(trimspace(var.ssh_public_key)) > 0 && !strcontains(var.ssh_public_key, "\n")
    error_message = "ssh_public_key must contain one SSH public key on a single line."
  }
}

variable "ssh_allowed_ipv4_cidr" {
  description = "IPv4 CIDR range permitted to connect to SSH. Do not use 0.0.0.0/0."
  type        = string

  validation {
    condition     = can(cidrhost(var.ssh_allowed_ipv4_cidr, 0)) && can(cidrnetmask(var.ssh_allowed_ipv4_cidr)) && var.ssh_allowed_ipv4_cidr != "0.0.0.0/0"
    error_message = "ssh_allowed_ipv4_cidr must be a valid, restricted IPv4 CIDR range."
  }
}

variable "cloud_config_url" {
  description = "Public HTTPS URL for scripts/flatcar-cloud-config-bootstrap.sh (use an immutable commit URL)."
  type        = string

  validation {
    condition     = startswith(var.cloud_config_url, "https://")
    error_message = "cloud_config_url must use HTTPS."
  }
}
