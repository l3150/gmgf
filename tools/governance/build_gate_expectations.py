#!/usr/bin/env python3
"""从一次完整的 `all` + `gov` 运行日志生成/抬高门禁下限（18th R18-01）。

`tools/governance/gate_expectations.json` 是 gate 判据的信任锚：
  * `suites`                  登记套件集合（gate 要求实跑集合与之完全一致）
  * `per_suite_min_pass`      每套件通过数下限（gate 要求 >= 该值）
  * `all_min_pass`            汇总通过数下限
  * `governance.min_execasserts`  gov 执行断言数下限
  * `canary_suite`            必须判红的探针套件

规则：**只升不降**。默认只允许把下限抬高；确需降低必须显式 `--allow-decrease`
（正式仓里这属于 Owner 授权动作，封印侧另有 `SEAL_GATE_FLOOR_REGRESSION` 判据兜底）。

用法：
  python3 tools/governance/build_gate_expectations.py \
      --all-log <all.log> --gov-log <gov.log> [--allow-decrease]
"""

import argparse
import json
import os
import re
import sys

SUITE_LINE_RE = re.compile(r"^\[suite\] (\S+) pass=(\d+) fail=(\d+)\s*$")
SUMMARY_RE = re.compile(r"^(?:\[gov\] )?SUMMARY suite=(\S+) pass=(\d+) fail=(\d+) skip=(\d+)\s*$")
GOV_EXEC_RE = re.compile(r"^\[gov\] EXECASSERTS (\d+)\s*$")

DEFAULT_REL = os.path.join("tools", "governance", "gate_expectations.json")


def parse_all(path):
    per_suite = {}
    total_pass = None
    total_fail = None
    with open(path, "r", encoding="utf-8", errors="replace", newline=None) as fh:
        for line in fh.read().split("\n"):
            m = SUITE_LINE_RE.match(line)
            if m:
                name, p, f = m.group(1), int(m.group(2)), int(m.group(3))
                if name in per_suite:
                    raise SystemExit("重复的套件明细行：%s（日志不可用）" % name)
                per_suite[name] = (p, f)
                continue
            m = SUMMARY_RE.match(line)
            if m and not line.startswith("[gov]"):
                total_pass, total_fail = int(m.group(2)), int(m.group(3))
    if not per_suite:
        raise SystemExit("日志里没有 [suite] 明细行：先确认 tests/run.gd 已升级")
    if total_pass is None:
        raise SystemExit("日志里没有 all 的 SUMMARY")
    if total_fail:
        raise SystemExit("all 运行有失败（fail=%d），拒绝据此抬高下限" % total_fail)
    if sum(p for p, _ in per_suite.values()) != total_pass:
        raise SystemExit("各套件 pass 之和与 SUMMARY 不一致，日志不可信")
    return per_suite, total_pass


def parse_gov(path):
    exec_asserts = None
    pass_n = fail_n = None
    with open(path, "r", encoding="utf-8", errors="replace", newline=None) as fh:
        for line in fh.read().split("\n"):
            m = GOV_EXEC_RE.match(line)
            if m:
                exec_asserts = int(m.group(1))
            m = SUMMARY_RE.match(line)
            if m and line.startswith("[gov]"):
                pass_n, fail_n = int(m.group(2)), int(m.group(3))
    if exec_asserts is None:
        raise SystemExit("gov 日志缺少 EXECASSERTS")
    if fail_n:
        raise SystemExit("gov 运行有失败（fail=%s）" % fail_n)
    return exec_asserts


def load_old(path):
    if not os.path.exists(path):
        return None
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--all-log", required=True)
    ap.add_argument("--gov-log", required=True)
    ap.add_argument("--out", default=DEFAULT_REL)
    ap.add_argument("--canary", default="failcheck")
    ap.add_argument("--allow-decrease", action="store_true")
    args = ap.parse_args(argv)

    per_suite, total_pass = parse_all(args.all_log)
    exec_asserts = parse_gov(args.gov_log)
    old = load_old(args.out) or {}

    old_floor = {str(k): int(v) for k, v in (old.get("per_suite_min_pass") or {}).items()}
    old_suites = [str(x) for x in (old.get("suites") or [])]
    old_all = old.get("all_min_pass")
    old_gov = (old.get("governance") or {}).get("min_execasserts")

    payload = {
        "schema": 1,
        "canary_suite": args.canary,
        "suites": sorted(per_suite),
        "per_suite_min_pass": {k: v[0] for k, v in sorted(per_suite.items())},
        "all_min_pass": total_pass,
        "governance": {"min_execasserts": exec_asserts},
    }

    regressions = []
    for name, floor in old_floor.items():
        if name not in payload["per_suite_min_pass"]:
            regressions.append("套件 %s 消失" % name)
        elif payload["per_suite_min_pass"][name] < floor:
            regressions.append("%s %d<%d" % (name, payload["per_suite_min_pass"][name], floor))
    if old_all is not None and total_pass < int(old_all):
        regressions.append("all_min_pass %d<%d" % (total_pass, int(old_all)))
    if old_gov is not None and exec_asserts < int(old_gov):
        regressions.append("min_execasserts %d<%d" % (exec_asserts, int(old_gov)))
    for name in old_suites:
        if name not in payload["per_suite_min_pass"]:
            regressions.append("登记套件 %s 消失" % name)
    if regressions and not args.allow_decrease:
        print("拒绝写入门禁下限（只许升不许降）：", file=sys.stderr)
        for r in regressions:
            print("  ! %s" % r, file=sys.stderr)
        return 1

    with open(args.out, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(payload, fh, ensure_ascii=False, indent=2, sort_keys=True)
        fh.write("\n")
    print("写出 %s：套件 %d / all_min_pass %d / min_execasserts %d%s"
          % (args.out, len(payload["suites"]), total_pass, exec_asserts,
             "（含降低，已显式允许）" if regressions else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())
