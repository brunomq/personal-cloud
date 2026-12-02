output "public_ip" {
  description = "Reserved public IP of the instance"
  value       = oci_core_public_ip.reserved.ip_address
}

output "instance_id" {
  description = "OCID of the instance"
  value       = oci_core_instance.personal_cloud.id
}

output "boot_volume_id" {
  description = "OCID of the instance boot volume"
  value       = oci_core_instance.personal_cloud.boot_volume_id
}

output "data_volume_id" {
  description = "OCID of the 150GB data volume"
  value       = oci_core_volume.data.id
}
