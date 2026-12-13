variable "vpc_id" {
  type        = string
  description = "ID of the VPC the three security groups belong to."

  validation {
    condition     = can(regex("^vpc-", var.vpc_id))
    error_message = "vpc_id must be a VPC ID starting with \"vpc-\"."
  }
}

variable "vpc_cidr" {
  type        = string
  description = "VPC CIDR block. Egress rules for all three groups default to this range only."

  validation {
    condition     = var.vpc_cidr != "0.0.0.0/0" && var.vpc_cidr != "::/0"
    error_message = "vpc_cidr must be an internal range, not 0.0.0.0/0 or ::/0."
  }
}

variable "lb_cidrs" {
  type        = list(string)
  description = "CIDR blocks of the load balancers allowed to reach port 8000 on sg_app. Must not contain 0.0.0.0/0."

  validation {
    condition     = length(var.lb_cidrs) > 0 && alltrue([for c in var.lb_cidrs : c != "0.0.0.0/0" && c != "::/0"])
    error_message = "lb_cidrs must list the load balancer CIDRs explicitly and must not contain 0.0.0.0/0 or ::/0."
  }
}

variable "admin_cidrs" {
  type        = list(string)
  description = "CIDR blocks of the administration network allowed to reach ports 22 and 443 on sg_bastion. Must not contain 0.0.0.0/0."

  validation {
    condition     = length(var.admin_cidrs) > 0 && alltrue([for c in var.admin_cidrs : c != "0.0.0.0/0" && c != "::/0"])
    error_message = "admin_cidrs must list the administration CIDRs explicitly and must not contain 0.0.0.0/0 or ::/0."
  }
}
