# Security groups: sg_app (application), sg_data (database/cache), sg_bastion (bastion host).
# Every rule is an independent alicloud_security_group_rule resource so a single rule
# can be changed or rolled back without touching the others.

resource "alicloud_security_group" "sg_app" {
  security_group_name = "sg_app"
  description         = "Application nodes"
  vpc_id              = var.vpc_id
}

resource "alicloud_security_group" "sg_data" {
  security_group_name = "sg_data"
  description         = "Database and cache nodes"
  vpc_id              = var.vpc_id
}

resource "alicloud_security_group" "sg_bastion" {
  security_group_name = "sg_bastion"
  description         = "Bastion host"
  vpc_id              = var.vpc_id
}

# ---------------------------------------------------------------------------
# sg_app ingress
# ---------------------------------------------------------------------------

# 8000/tcp from each load balancer CIDR (one rule per CIDR, individually revertible).
resource "alicloud_security_group_rule" "app_ingress_lb_8000" {
  for_each = toset(var.lb_cidrs)

  type              = "ingress"
  ip_protocol       = "tcp"
  port_range        = "8000/8000"
  security_group_id = alicloud_security_group.sg_app.id
  cidr_ip           = each.value
  priority          = 1
  description       = "app: 8000 from load balancer ${each.value}"
}

# 22/tcp from the bastion security group.
resource "alicloud_security_group_rule" "app_ingress_bastion_22" {
  type                     = "ingress"
  ip_protocol              = "tcp"
  port_range               = "22/22"
  security_group_id        = alicloud_security_group.sg_app.id
  source_security_group_id = alicloud_security_group.sg_bastion.id
  priority                 = 1
  description              = "app: 22 from sg_bastion"
}

# ---------------------------------------------------------------------------
# sg_data ingress — only from other security groups, never from public CIDRs
# ---------------------------------------------------------------------------

resource "alicloud_security_group_rule" "data_ingress_app_5432" {
  type                     = "ingress"
  ip_protocol              = "tcp"
  port_range               = "5432/5432"
  security_group_id        = alicloud_security_group.sg_data.id
  source_security_group_id = alicloud_security_group.sg_app.id
  priority                 = 1
  description              = "data: 5432 PostgreSQL from sg_app"
}

resource "alicloud_security_group_rule" "data_ingress_app_6379" {
  type                     = "ingress"
  ip_protocol              = "tcp"
  port_range               = "6379/6379"
  security_group_id        = alicloud_security_group.sg_data.id
  source_security_group_id = alicloud_security_group.sg_app.id
  priority                 = 1
  description              = "data: 6379 Redis from sg_app"
}

resource "alicloud_security_group_rule" "data_ingress_bastion_5432" {
  type                     = "ingress"
  ip_protocol              = "tcp"
  port_range               = "5432/5432"
  security_group_id        = alicloud_security_group.sg_data.id
  source_security_group_id = alicloud_security_group.sg_bastion.id
  priority                 = 1
  description              = "data: 5432 PostgreSQL ops from sg_bastion"
}

# ---------------------------------------------------------------------------
# sg_bastion ingress — admin CIDRs only
# ---------------------------------------------------------------------------

resource "alicloud_security_group_rule" "bastion_ingress_admin_22" {
  for_each = toset(var.admin_cidrs)

  type              = "ingress"
  ip_protocol       = "tcp"
  port_range        = "22/22"
  security_group_id = alicloud_security_group.sg_bastion.id
  cidr_ip           = each.value
  priority          = 1
  description       = "bastion: 22 from admin ${each.value}"
}

resource "alicloud_security_group_rule" "bastion_ingress_admin_443" {
  for_each = toset(var.admin_cidrs)

  type              = "ingress"
  ip_protocol       = "tcp"
  port_range        = "443/443"
  security_group_id = alicloud_security_group.sg_bastion.id
  cidr_ip           = each.value
  priority          = 1
  description       = "bastion: 443 from admin ${each.value}"
}

# ---------------------------------------------------------------------------
# Egress — all three groups default to the VPC CIDR only
# ---------------------------------------------------------------------------

resource "alicloud_security_group_rule" "app_egress_vpc" {
  type              = "egress"
  ip_protocol       = "all"
  port_range        = "-1/-1"
  security_group_id = alicloud_security_group.sg_app.id
  cidr_ip           = var.vpc_cidr
  priority          = 1
  description       = "app: egress inside VPC only"
}

resource "alicloud_security_group_rule" "app_egress_https" {
  type              = "egress"
  ip_protocol       = "tcp"
  port_range        = "443/443"
  security_group_id = alicloud_security_group.sg_app.id
  cidr_ip           = "0.0.0.0/0"
  priority          = 1
  description       = "app: egress 443 for image pulls and domestic third-party APIs"
}

resource "alicloud_security_group_rule" "data_egress_vpc" {
  type              = "egress"
  ip_protocol       = "all"
  port_range        = "-1/-1"
  security_group_id = alicloud_security_group.sg_data.id
  cidr_ip           = var.vpc_cidr
  priority          = 1
  description       = "data: egress inside VPC only"
}

resource "alicloud_security_group_rule" "bastion_egress_vpc" {
  type              = "egress"
  ip_protocol       = "all"
  port_range        = "-1/-1"
  security_group_id = alicloud_security_group.sg_bastion.id
  cidr_ip           = var.vpc_cidr
  priority          = 1
  description       = "bastion: egress inside VPC only"
}

# ---------------------------------------------------------------------------
# Egress default-deny: normal (non-enterprise) security groups ship with an
# invisible allow-all egress default that cannot be revoked, so each group
# gets an explicit drop rule at priority 100 for 0.0.0.0/0. The allow rules
# above (priority 1) match first, leaving VPC-internal traffic — plus 443
# out for sg_app — as the only permitted egress.
# ---------------------------------------------------------------------------

resource "alicloud_security_group_rule" "app_egress_default_drop" {
  type              = "egress"
  ip_protocol       = "all"
  port_range        = "-1/-1"
  security_group_id = alicloud_security_group.sg_app.id
  cidr_ip           = "0.0.0.0/0"
  policy            = "drop"
  priority          = 100
  description       = "app: default-deny all other egress (allows above match first)"
}

resource "alicloud_security_group_rule" "data_egress_default_drop" {
  type              = "egress"
  ip_protocol       = "all"
  port_range        = "-1/-1"
  security_group_id = alicloud_security_group.sg_data.id
  cidr_ip           = "0.0.0.0/0"
  policy            = "drop"
  priority          = 100
  description       = "data: default-deny all other egress (VPC allow matches first)"
}

resource "alicloud_security_group_rule" "bastion_egress_default_drop" {
  type              = "egress"
  ip_protocol       = "all"
  port_range        = "-1/-1"
  security_group_id = alicloud_security_group.sg_bastion.id
  cidr_ip           = "0.0.0.0/0"
  policy            = "drop"
  priority          = 100
  description       = "bastion: default-deny all other egress (VPC allow matches first)"
}
