@echo off
title ClawHunt-3122-validation
cd /d "%~dp0..\examples\basic"
set TF_CLI_CONFIG_FILE=D:\Tools\terraform\terraformrc
set PATH=D:\Tools\terraform;%PATH%
set ALICLOUD_ACCESS_KEY=AKIDexample000000000
set ALICLOUD_SECRET_KEY=exampledummysecret
set ALICLOUD_REGION=cn-hangzhou
echo $ terraform plan -input=false -var-file=invalid.admin_cidrs.tfvars
terraform plan -input=false -no-color -var-file=invalid.admin_cidrs.tfvars
echo.
echo exit code: %errorlevel%
