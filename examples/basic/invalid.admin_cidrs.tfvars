# Deliberately invalid values used to prove the validation guard.
# `terraform plan -var-file=invalid.admin_cidrs.tfvars` must fail with the custom
# admin_cidrs error message before any API call.
admin_cidrs = ["0.0.0.0/0"]
