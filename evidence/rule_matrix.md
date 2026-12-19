# Rule matrix (expected)

| Rule | Group | Direction | Protocol | Port | Source | Policy | Priority | Purpose |
|---|---|---|---|---|---|---|---|---|
| app_ingress_lb_8000 | sg_app | ingress | tcp | 8000/8000 | cidr(s) of var.lb_cidrs | accept | 1 | app: 8000 from load balancer {cidr} |
| app_ingress_bastion_22 | sg_app | ingress | tcp | 22/22 | sg:sg_bastion | accept | 1 | app: 22 from sg_bastion |
| data_ingress_app_5432 | sg_data | ingress | tcp | 5432/5432 | sg:sg_app | accept | 1 | data: 5432 PostgreSQL from sg_app |
| data_ingress_app_6379 | sg_data | ingress | tcp | 6379/6379 | sg:sg_app | accept | 1 | data: 6379 Redis from sg_app |
| data_ingress_bastion_5432 | sg_data | ingress | tcp | 5432/5432 | sg:sg_bastion | accept | 1 | data: 5432 PostgreSQL ops from sg_bastion |
| bastion_ingress_admin_22 | sg_bastion | ingress | tcp | 22/22 | cidr(s) of var.admin_cidrs | accept | 1 | bastion: 22 from admin {cidr} |
| bastion_ingress_admin_443 | sg_bastion | ingress | tcp | 443/443 | cidr(s) of var.admin_cidrs | accept | 1 | bastion: 443 from admin {cidr} |
| app_egress_vpc | sg_app | egress | all | -1/-1 | var.vpc_cidr | accept | 1 | app: egress inside VPC only |
| app_egress_https | sg_app | egress | tcp | 443/443 | 0.0.0.0/0 | accept | 1 | app: egress 443 for image pulls and domestic third-party APIs |
| data_egress_vpc | sg_data | egress | all | -1/-1 | var.vpc_cidr | accept | 1 | data: egress inside VPC only |
| bastion_egress_vpc | sg_bastion | egress | all | -1/-1 | var.vpc_cidr | accept | 1 | bastion: egress inside VPC only |
| app_egress_default_drop | sg_app | egress | all | -1/-1 | 0.0.0.0/0 | drop | 100 | app: default-deny all other egress (allows above match first) |
| data_egress_default_drop | sg_data | egress | all | -1/-1 | 0.0.0.0/0 | drop | 100 | data: default-deny all other egress (VPC allow matches first) |
| bastion_egress_default_drop | sg_bastion | egress | all | -1/-1 | 0.0.0.0/0 | drop | 100 | bastion: default-deny all other egress (VPC allow matches first) |
