resource "oci_core_vcn" "main" {
  compartment_id = var.compartment_ocid
  cidr_blocks    = ["10.0.0.0/16"]
  display_name   = "personal-cloud-vcn"
  dns_label      = "personalcloud"
}

resource "oci_core_internet_gateway" "igw" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.main.id
  display_name   = "personal-cloud-igw"
}

resource "oci_core_route_table" "public" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.main.id
  display_name   = "personal-cloud-public-rt"

  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_internet_gateway.igw.id
  }
}

resource "oci_core_subnet" "public" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.main.id
  cidr_block     = "10.0.0.0/24"
  route_table_id = oci_core_route_table.public.id
  # CRITICAL: attach OUR security list — the VCN default SL only opens port 22!
  security_list_ids = [oci_core_security_list.public.id]
  display_name      = "personal-cloud-public-subnet"
  dns_label         = "public"
}

resource "oci_core_security_list" "public" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.main.id
  display_name   = "personal-cloud-public-sl"

  # SSH from home IP only
  ingress_security_rules {
    protocol = "6" # TCP
    source   = var.home_ip_cidr
    tcp_options {
      min = 22
      max = 22
    }
  }
  # HTTP/HTTPS — Cloudflare-only origin allowlist.
  # All public traffic (browser, Coolify API, GitHub webhooks, Let's Encrypt)
  # arrives via Cloudflare's proxied DNS, so only CF edge ranges need access.
  # Direct-IP access is now blocked. Refresh list per cloudflare.auto.tfvars.
  dynamic "ingress_security_rules" {
    for_each = var.cloudflare_ipv4_cidrs
    content {
      protocol = "6"
      source   = ingress_security_rules.value
      tcp_options {
        min = 80
        max = 80
      }
    }
  }
  dynamic "ingress_security_rules" {
    for_each = var.cloudflare_ipv4_cidrs
    content {
      protocol = "6"
      source   = ingress_security_rules.value
      tcp_options {
        min = 443
        max = 443
      }
    }
  }
  # Outbound: everything (server-initiated)
  egress_security_rules {
    protocol    = "all"
    destination = "0.0.0.0/0"
  }
}
