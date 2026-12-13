terraform {
  required_version = ">= 1.5.0"

  required_providers {
    alicloud = {
      source  = "aliyun/alicloud"
      version = ">= 1.230.0, < 2.0.0"
    }
  }
}

variable "region" {
  type        = string
  description = "Alibaba Cloud region used for the example plan."
  default     = "cn-hangzhou"
}

variable "vpc_id" {
  type        = string
  description = "Fictional VPC ID for the example."
  default     = "vpc-bp1example0000000000"
}

variable "vpc_cidr" {
  type        = string
  description = "VPC CIDR block."
  default     = "172.16.0.0/16"
}

variable "lb_cidrs" {
  type        = list(string)
  description = "Load balancer CIDRs reaching 8000/tcp."
  default     = ["172.16.1.0/24"]
}

variable "admin_cidrs" {
  type        = list(string)
  description = "Administration CIDRs reaching the bastion on 22 and 443."
  default     = ["198.51.100.0/24"]
}

provider "alicloud" {
  region = var.region
}

module "security_group" {
  source = "../../modules/security_group"

  vpc_id      = var.vpc_id
  vpc_cidr    = var.vpc_cidr
  lb_cidrs    = var.lb_cidrs
  admin_cidrs = var.admin_cidrs
}

output "sg_app_id" {
  value = module.security_group.sg_app_id
}

output "sg_data_id" {
  value = module.security_group.sg_data_id
}

output "sg_bastion_id" {
  value = module.security_group.sg_bastion_id
}
