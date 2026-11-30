locals {
  ingress_rules = {
    ssh = {
      port        = "22"
      subnet      = split("/", var.ssh_allowed_ipv4_cidr)[0]
      subnet_size = tonumber(split("/", var.ssh_allowed_ipv4_cidr)[1])
    }
    http = {
      port        = "80"
      subnet      = "0.0.0.0"
      subnet_size = 0
    }
    https = {
      port        = "443"
      subnet      = "0.0.0.0"
      subnet_size = 0
    }
  }

  ipxe_script = templatefile("${path.module}/templates/flatcar.ipxe.tftpl", {
    cloud_config_url = var.cloud_config_url
    fqdn              = var.fqdn
    ssh_public_key_b64 = base64encode(trimspace(var.ssh_public_key))
  })
}

resource "vultr_firewall_group" "ca" {
  description = "step-ca (${var.fqdn})"
}

resource "vultr_firewall_rule" "ingress" {
  for_each = local.ingress_rules

  firewall_group_id = vultr_firewall_group.ca.id
  protocol          = "tcp"
  ip_type           = "v4"
  subnet            = each.value.subnet
  subnet_size       = each.value.subnet_size
  port              = each.value.port
  notes             = "${upper(each.key)} for ${var.fqdn}"
}

resource "vultr_startup_script" "flatcar" {
  name   = "step-ca-${replace(var.fqdn, ".", "-")}-flatcar"
  type   = "pxe"
  script = base64encode(local.ipxe_script)
}

resource "vultr_instance" "ca" {
  plan              = var.plan
  region            = var.region
  os_id             = 159
  script_id         = vultr_startup_script.flatcar.id
  firewall_group_id = vultr_firewall_group.ca.id
  hostname          = var.fqdn
  label             = "step-ca-${var.fqdn}"
  activation_email  = false
}
