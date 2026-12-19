# -*- coding: utf-8 -*-
"""Compare a terraform plan (JSON) with scripts/rule_matrix.json.

Acceptance evidence generated:
  - rule_matrix.csv / rule_matrix.md  (expected rules, human readable)
  - plan_rules.csv                    (rules as planned)
  - plan_compare.txt                  (row-by-row comparison, summary)

Exit code 0 only when every matrix row matches the plan exactly.
"""
import argparse
import csv
import json
import os
import sys

GROUP_PREFIX = "module.security_group.alicloud_security_group."
RULE_PREFIX = "module.security_group.alicloud_security_group_rule."


def short_name(address):
    """module.security_group.alicloud_security_group_rule.data_ingress_app_5432["1.2.3.0/24"] -> (data_ingress_app_5432, "1.2.3.0/24")"""
    addr = address
    idx = None
    if "[" in addr and addr.endswith("]"):
        addr, idx = addr[:-1].split("[", 1)
        idx = idx.strip('"')
    return addr.split(".")[-1], idx


def config_resources(plan):
    """Flatten configuration resources (module included) keyed by short resource address."""
    out = {}

    def walk(mod):
        for r in mod.get("resources") or []:
            out[r["address"]] = r
        for call in (mod.get("module_calls") or {}).values():
            sub = call.get("module") or {}
            walk(sub)

    walk(plan.get("configuration", {}).get("root_module", {}))
    return out


def refs_target(expr, key):
    refs = (expr or {}).get(key) or []
    for ref in refs.get("references", []):
        if ".alicloud_security_group." in ".security_group." + ref and ref.startswith("alicloud_security_group."):
            return ref.split(".")[1]
    return None


def plan_rules(plan):
    cfg = config_resources(plan)
    rules = []
    for rc in plan.get("resource_changes") or []:
        addr = rc.get("address", "")
        if not addr.startswith(RULE_PREFIX):
            continue
        after = (rc.get("change") or {}).get("after") or {}
        name, inst = short_name(addr)
        conf = cfg.get("alicloud_security_group_rule." + name) or {}
        exprs = conf.get("expressions") or {}
        dest = None
        refs_dest = (exprs.get("security_group_id") or {}).get("references") or []
        for ref in refs_dest:
            if ref.startswith("alicloud_security_group."):
                dest = ref.split(".")[1]
                break
        src_sg = None
        refs_src = (exprs.get("source_security_group_id") or {}).get("references") or []
        for ref in refs_src:
            if ref.startswith("alicloud_security_group."):
                src_sg = ref.split(".")[1]
                break
        cidr = after.get("cidr_ip")
        if cidr:
            source = "cidr:" + cidr
        elif src_sg:
            source = "sg:" + src_sg
        else:
            source = "?"
        rules.append({
            "address": addr,
            "rule": name,
            "instance": inst or "",
            "group": dest or "?",
            "direction": after.get("type"),
            "protocol": after.get("ip_protocol"),
            "port_range": after.get("port_range"),
            "source": source,
            "policy": after.get("policy") or "accept",
            "priority": after.get("priority"),
            "description": after.get("description") or "",
        })
    rules.sort(key=lambda r: (r["rule"], r["instance"]))
    return rules


def expected_instances(row, variables):
    """Expand a matrix row into concrete (instance, source, purpose) tuples for the example."""
    kind = row["source"]["kind"]
    if kind == "cidr_list":
        cidrs = variables[row["source"]["var"]]
        return [(c, "cidr:" + c, row["purpose"].format(cidr=c)) for c in cidrs]
    if kind == "cidr_var":
        c = variables[row["source"]["var"]]
        return [("", "cidr:" + c, row["purpose"])]
    if kind == "cidr_fixed":
        c = row["source"]["cidr"]
        return [("", "cidr:" + c, row["purpose"])]
    if kind == "sg":
        return [("", "sg:" + row["source"]["group"], row["purpose"])]
    raise ValueError("unknown source kind " + kind)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", default="plan.json")
    ap.add_argument("--matrix", default=os.path.join("..", "..", "scripts", "rule_matrix.json"))
    ap.add_argument("--examples", default=".", help="directory holding the plan (for output files)")
    args = ap.parse_args()

    plan = json.load(open(args.plan, encoding="utf-8"))
    matrix = json.load(open(args.matrix, encoding="utf-8"))
    variables = {k: v.get("value") for k, v in (plan.get("variables") or {}).items()}
    rules = plan_rules(plan)

    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(args.matrix)))
    outdir = os.path.join(repo_root, "evidence")
    os.makedirs(outdir, exist_ok=True)

    # plan_rules.csv
    with open(os.path.join(outdir, "plan_rules.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=["address", "group", "direction", "protocol", "port_range", "source", "policy", "priority", "description"]);
        w.writeheader()
        for r in rules:
            w.writerow({k: r[k] for k in w.fieldnames if k in r})

    # rule_matrix.md + rule_matrix.csv (expected)
    md = ["# Rule matrix (expected)", "",
          "| Rule | Group | Direction | Protocol | Port | Source | Policy | Priority | Purpose |",
          "|---|---|---|---|---|---|---|---|---|"]
    with open(os.path.join(outdir, "rule_matrix.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["rule", "group", "direction", "protocol", "port", "source", "policy", "priority", "purpose"])
        for row in matrix:
            src = row["source"]
            src_txt = {
                "cidr_list": "cidr(s) of var." + src.get("var", ""),
                "cidr_var": "var." + src.get("var", ""),
                "cidr_fixed": src.get("cidr", ""),
                "sg": "sg:" + src.get("group", ""),
            }[src["kind"]]
            w.writerow([row["rule"], row["group"], row["direction"], row["protocol"], row["port"], src_txt,
                        row.get("policy", "accept"), row.get("priority", 1), row["purpose"]])
            md.append("| {rule} | {group} | {direction} | {protocol} | {port} | {src} | {policy} | {priority} | {purpose} |".format(
                rule=row["rule"], group=row["group"], direction=row["direction"], protocol=row["protocol"],
                port=row["port"], src=src_txt, policy=row.get("policy", "accept"), priority=row.get("priority", 1),
                purpose=row["purpose"]))
    open(os.path.join(outdir, "rule_matrix.md"), "w", encoding="utf-8").write("\n".join(md) + "\n")

    # compare
    by_rule = {}
    for r in rules:
        by_rule.setdefault(r["rule"], []).append(r)

    lines = ["Rule matrix vs terraform plan", "=" * 72, ""]
    total = 0
    passed = 0
    ok = True
    matched_rules = set()
    for row in matrix:
        expected = expected_instances(row, variables)
        got = by_rule.get(row["rule"], [])
        matched_rules.add(row["rule"])
        if len(got) != len(expected):
            ok = False
            lines.append("FAIL {rule}: expected {e} instance(s), plan has {g}".format(rule=row["rule"], e=len(expected), g=len(got)))
        for inst, source, purpose in expected:
            total += 1
            match = [g for g in got if g["instance"] == inst or (inst == "" and g["instance"] == "")]
            if not match:
                ok = False
                lines.append("  FAIL {rule}[{inst}]: missing in plan".format(rule=row["rule"], inst=inst))
                continue
            g = match[0]
            checks = [
                ("group", g["group"], row["group"]),
                ("direction", g["direction"], row["direction"]),
                ("protocol", g["protocol"], row["protocol"]),
                ("port", g["port_range"], row["port"]),
                ("source", g["source"], source),
                ("policy", g["policy"], row.get("policy", "accept")),
                ("priority", g["priority"], row.get("priority", 1)),
                ("purpose", g["description"], purpose),
            ]
            bad = [c for c in checks if c[1] != c[2]]
            if bad:
                ok = False
                for name, gv, ev in bad:
                    lines.append("  FAIL {addr}: {name} is {gv!r}, expected {ev!r}".format(addr=g["address"], name=name, gv=gv, ev=ev))
            else:
                passed += 1
                lines.append("PASS {addr}: {d}/{p} {port} source={s} policy={pol} priority={pr}".format(
                    addr=g["address"], d=g["direction"], p=g["protocol"], port=g["port_range"], s=g["source"],
                    pol=g["policy"], pr=g["priority"]))

    extra = [r for r in rules if r["rule"] not in matched_rules]
    if extra:
        ok = False
        for r in extra:
            lines.append("FAIL unexpected rule in plan: " + r["address"])

    # AC3: sg_data must have no CIDR-sourced ingress rule.
    bad_data = [r for r in rules if r["group"] == "sg_data" and r["direction"] == "ingress" and r["source"].startswith("cidr:")]
    if bad_data:
        ok = False
        for r in bad_data:
            lines.append("FAIL AC3 sg_data ingress from CIDR: " + r["address"])
    else:
        lines.append("PASS AC3: sg_data ingress rules come only from security groups (no CIDR sources)")

    # Egress default-deny: every group has a drop 0.0.0.0/0 egress rule whose
    # priority number is larger than every accept egress rule of that group.
    groups = sorted({r["group"] for r in rules})
    for grp in groups:
        drops = [r for r in rules if r["group"] == grp and r["direction"] == "egress"
                 and r["policy"] == "drop" and r["source"] == "cidr:0.0.0.0/0"]
        accepts = [r for r in rules if r["group"] == grp and r["direction"] == "egress" and r["policy"] == "accept"]
        if len(drops) != 1:
            ok = False
            lines.append("FAIL default-deny {g}: expected exactly 1 egress drop 0.0.0.0/0 rule, found {n}".format(g=grp, n=len(drops)))
            continue
        drop_pr = drops[0]["priority"]
        higher = [r for r in accepts if r["priority"] is None or r["priority"] >= drop_pr]
        if higher:
            ok = False
            for r in higher:
                lines.append("FAIL default-deny {g}: accept rule {a} priority {p} not lower than drop priority {d}".format(
                    g=grp, a=r["address"], p=r["priority"], d=drop_pr))
        else:
            lines.append("PASS default-deny {g}: egress drop 0.0.0.0/0 at priority {d}; {n} accept rule(s) all at lower priority numbers".format(
                g=grp, d=drop_pr, n=len(accepts)))

    lines += ["", "Summary: {p}/{t} rule instances match; {status}".format(
        p=passed, t=total, status="ALL PASS" if ok else "FAILURES PRESENT")]
    report = "\n".join(lines) + "\n"
    open(os.path.join(outdir, "plan_compare.txt"), "w", encoding="utf-8").write(report)
    print(report)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
