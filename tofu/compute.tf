data "oci_identity_availability_domains" "ads" {
  compartment_id = var.compartment_ocid
}

# Latest Canonical Ubuntu 24.04 ARM image for the A1 shape in this region
data "oci_core_images" "ubuntu_arm" {
  compartment_id           = var.compartment_ocid
  operating_system         = "Canonical Ubuntu"
  operating_system_version = "24.04"
  shape                    = "VM.Standard.A1.Flex"
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

resource "oci_core_instance" "personal_cloud" {
  compartment_id      = var.compartment_ocid
  availability_domain = data.oci_identity_availability_domains.ads.availability_domains[0].name
  shape               = "VM.Standard.A1.Flex"
  display_name        = "personal-cloud"

  shape_config {
    ocpus         = 2
    memory_in_gbs = 12
  }

  source_details {
    source_type             = "image"
    source_id               = data.oci_core_images.ubuntu_arm.images[0].id
    boot_volume_size_in_gbs = 50
  }

  create_vnic_details {
    subnet_id        = oci_core_subnet.public.id
    assign_public_ip = false # public IP comes from the reserved IP below (one public IP per private IP in OCI)
    hostname_label   = "personal-cloud"
  }

  metadata = {
    ssh_authorized_keys = file(var.ssh_public_key_path)
  }

  lifecycle {
    prevent_destroy = true
  }
}

data "oci_core_vnic_attachments" "instance_vnics" {
  compartment_id = var.compartment_ocid
  instance_id    = oci_core_instance.personal_cloud.id
}

data "oci_core_private_ips" "instance_private_ips" {
  vnic_id = data.oci_core_vnic_attachments.instance_vnics.vnic_attachments[0].vnic_id
}

resource "oci_core_public_ip" "reserved" {
  compartment_id = var.compartment_ocid
  lifetime       = "RESERVED"
  display_name   = "personal-cloud-reserved-ip"
  private_ip_id  = data.oci_core_private_ips.instance_private_ips.private_ips[0].id
}

resource "oci_core_volume" "data" {
  compartment_id      = var.compartment_ocid
  availability_domain = data.oci_identity_availability_domains.ads.availability_domains[0].name
  size_in_gbs         = 150
  display_name        = "personal-cloud-data"

  lifecycle {
    prevent_destroy = true
  }
}

resource "oci_core_volume_attachment" "data_attach" {
  instance_id     = oci_core_instance.personal_cloud.id
  volume_id       = oci_core_volume.data.id
  attachment_type = "paravirtualized" # no iscsi initiator needed
}
