# Security Group Module (Terraform · alicloud)

一个可独立评审、可单条回滚的阿里云安全组模块：创建 `sg_app`（应用）、`sg_data`（数据库与缓存）、`sg_bastion`（堡垒机）三个安全组，每条规则都是独立的 `alicloud_security_group_rule` 资源并带 `description`，变量校验拦截 `0.0.0.0/0` 入站。

- 模块路径：`modules/security_group`
- 示例：`examples/basic`（虚构 VPC/网段，可直接 `plan`）
- 证据：`evidence/`（validate、tflint、plan 对照、拦截截图）

## 目录结构

```
.
├── modules/security_group/
│   ├── versions.tf        # Terraform >= 1.5；aliyun/alicloud >= 1.230, < 2.0
│   ├── variables.tf       # vpc_id / vpc_cidr / lb_cidrs / admin_cidrs（含 validation）
│   ├── main.tf            # 3 个安全组 + 14 条独立规则（均带 description）
│   └── outputs.tf         # sg_app_id / sg_data_id / sg_bastion_id
├── examples/basic/
│   ├── main.tf            # 虚构示例：module 调用 + provider
│   └── invalid.admin_cidrs.tfvars  # 负例：admin_cidrs 含 0.0.0.0/0
├── scripts/
│   ├── rule_matrix.json   # 规则矩阵（期望值，机器可读）
│   ├── check_plan.py      # 校验 plan JSON 与矩阵逐条一致 + AC3 断言
│   ├── run_validation_block.cmd      # 复现拦截截图所用的命令窗口
│   └── screenshot_validation.ps1     # 抓取真实终端窗口截图
└── evidence/
    ├── terraform_validate.txt        # terraform validate 通过（附命令/版本/退出码）
    ├── tflint.txt                    # tflint 通过（recommended ruleset）
    ├── validation_block.txt          # 0.0.0.0/0 拦截的完整输出（exit 1）
    ├── validation_block.png          # 同上，真实终端窗口截图
    ├── plan.json                     # terraform show -json tfplan.bin
    ├── plan_rules.csv                # 从 plan 提取的规则清单
    ├── rule_matrix.csv / .md         # 期望的规则矩阵表
    └── plan_compare.txt              # 矩阵 vs plan 逐条对照（14/14 PASS）
```

## 变量

| 变量 | 类型 | 说明 |
|---|---|---|
| `vpc_id` | string | 必填，形如 `vpc-...` |
| `vpc_cidr` | string | 必填，VPC 网段；三组出站默认只放行它 |
| `lb_cidrs` | list(string) | 负载均衡网段，允许入 8000；不得含 `0.0.0.0/0` |
| `admin_cidrs` | list(string) | 管理网段，允许入 22/443（堡垒机）；不得含 `0.0.0.0/0` |

变量校验（不满足即 plan 失败并输出自定义错误）：

- `admin_cidrs` / `lb_cidrs` 非空，且任一元素为 `0.0.0.0/0` 或 `::/0` 时直接拒绝；
- `vpc_id` 必须匹配 `vpc-` 前缀；`vpc_cidr` 不得为 `0.0.0.0/0`。

## 规则矩阵（与 plan 输出逐条一致，见 evidence/plan_compare.txt）

| 规则资源 | 安全组 | 方向 | 协议 | 端口 | 来源 | 用途 |
|---|---|---|---|---|---|---|
| app_ingress_lb_8000 | sg_app | ingress | tcp | 8000/8000 | 每个 `lb_cidrs` 一条 | 负载均衡入站 |
| app_ingress_bastion_22 | sg_app | ingress | tcp | 22/22 | sg_bastion | 堡垒机运维 |
| data_ingress_app_5432 | sg_data | ingress | tcp | 5432/5432 | sg_app | PostgreSQL |
| data_ingress_app_6379 | sg_data | ingress | tcp | 6379/6379 | sg_app | Redis |
| data_ingress_bastion_5432 | sg_data | ingress | tcp | 5432/5432 | sg_bastion | DBA 运维 |
| bastion_ingress_admin_22 | sg_bastion | ingress | tcp | 22/22 | 每个 `admin_cidrs` 一条 | 堡垒机 SSH |
| bastion_ingress_admin_443 | sg_bastion | ingress | tcp | 443/443 | 每个 `admin_cidrs` 一条 | 堡垒机 HTTPS |
| app_egress_vpc | sg_app | egress | all | -1/-1 | `vpc_cidr` | 仅 VPC 内 |
| app_egress_https | sg_app | egress | tcp | 443/443 | 0.0.0.0/0 | 拉镜像、调国内第三方接口 |
| data_egress_vpc | sg_data | egress | all | -1/-1 | `vpc_cidr` | 仅 VPC 内 |
| bastion_egress_vpc | sg_bastion | egress | all | -1/-1 | `vpc_cidr` | 仅 VPC 内 |

规则全部为独立资源：任一规则可单独 `plan/apply` 回退，互不影响。

## 使用与复现

```bash
# 环境：Terraform >= 1.5，提供 aliyun/alicloud provider（示例无需真实 AK，plan 不调用 API）
cd examples/basic
terraform init
terraform validate                # 期望：Success
tflint --init && tflint --recursive   # 期望：无告警，exit 0

# 正常 plan（虚构值，仅生成计划）
terraform plan -input=false -out=tfplan.bin

# 生成规则对照证据
terraform show -json tfplan.bin > plan.json
py ../../scripts/check_plan.py --plan plan.json --matrix ../../scripts/rule_matrix.json
# 期望：14/14 rule instances match; ALL PASS（同时断言 AC3 与出站 default-deny）

# 负例：admin_cidrs 含 0.0.0.0/0，期望 exit 1 并输出自定义错误
terraform plan -input=false -var-file=invalid.admin_cidrs.tfvars
```

国内网络下载 provider 时可使用镜像（可选，不改交付内容）：

```hcl
# terraformrc
provider_installation {
  network_mirror {
    url     = "https://mirrors.aliyun.com/terraform/"
    include = ["registry.terraform.io/aliyun/alicloud"]
  }
  direct {
    exclude = ["registry.terraform.io/aliyun/alicloud"]
  }
}
```

## 验收对照

| 验收项 | 做法 | 证据 |
|---|---|---|
| 1. admin_cidrs 含 0.0.0.0/0 时 plan 失败并输出自定义错误 | `variables.tf` validation：`admin_cidrs must list the administration CIDRs explicitly and must not contain 0.0.0.0/0 or ::/0.` | `evidence/validation_block.txt`（exit 1）、`evidence/validation_block.png`（真实终端截图） |
| 2. 规则矩阵表与 plan 输出逐条一致（附对照表） | `scripts/rule_matrix.json` 为期望；`check_plan.py` 从 plan JSON 逐条比对 group/方向/协议/端口/来源/描述/policy/priority | `evidence/rule_matrix.md`、`evidence/plan_rules.csv`、`evidence/plan_compare.txt`（14/14 PASS） |
| 3. sg_data 无任何公网来源入站 | 三条 sg_data 入站全部使用 `source_security_group_id`（无 CIDR 来源）；脚本断言 | `evidence/plan_compare.txt` 末尾 `PASS AC3` |
| 4. terraform validate 与 tflint 通过（附输出） | 命令与版本写在证据文件头部，附退出码 | `evidence/terraform_validate.txt`、`evidence/tflint.txt` |

## 回滚与「临时放通—到期恢复」

- 单条规则回退：每条规则独立，`terraform plan -target=module.security_group.alicloud_security_group_rule.<rule>` 可只回退一条；或删除对应资源块后 `plan/apply`。
- 临时放通记录模板（README 建议随运维流程使用）：

| 操作人 | 原因 | 放通规则（组/端口/来源） | 生效时间 | 到期时间 | 恢复人 | 恢复时间 | 双方确认 |
|---|---|---|---|---|---|---|---|
|  |  |  |  |  |  |  |  |

到期未恢复的规则由值班人按「到期时间」逐条核对，恢复动作也走单条规则回退流程。

## 实现说明与边界

- **出站 default-deny**：阿里云普通安全组自带一条不可见、不可删除的「允许所有出站」默认规则（《安全组规则》文档），因此本模块为三组各加一条 `policy = "drop"`、`priority = 100`、授权对象 `0.0.0.0/0` 的独立 egress 规则（`app_egress_default_drop` / `data_egress_default_drop` / `bastion_egress_default_drop`，均带 description）。放行规则优先级为 1，先于 drop 命中，最终出站策略为：三组只放行 VPC 内网段，sg_app 额外放行 443 出网。企业级安全组不支持以安全组为来源的规则，故 sg_data 入站维持安全组来源 + 出站 drop 的组合，不使用企业级安全组。无需任何 apply 后手工步骤。
- **无真实凭据**：示例使用虚构 VPC/网段与假 AK，`plan` 不调用云 API；`apply` 需真实账号环境。
- **无客户信息**：仓库内不包含任何客户名称、真实 IP、真实个人信息；示例网段使用 RFC 5737 文档网段与私有网段。
- **对接点**：模块不依赖其他工单；如后续与其他模块集成，直接引用 `sg_app_id / sg_data_id / sg_bastion_id` 三个输出即可。
