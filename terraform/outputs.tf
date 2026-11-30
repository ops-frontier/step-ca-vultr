output "ipv4_address" {
  description = "Assign this address to the A record for fqdn."
  value       = vultr_instance.ca.main_ip
}

output "fqdn" {
  description = "Public DNS name configured for the CA."
  value       = var.fqdn
}
