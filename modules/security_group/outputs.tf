output "sg_app_id" {
  description = "ID of sg_app (application nodes)."
  value       = alicloud_security_group.sg_app.id
}

output "sg_data_id" {
  description = "ID of sg_data (database and cache nodes)."
  value       = alicloud_security_group.sg_data.id
}

output "sg_bastion_id" {
  description = "ID of sg_bastion (bastion host)."
  value       = alicloud_security_group.sg_bastion.id
}
