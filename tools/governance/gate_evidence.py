#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""G-001C：独立门禁运行 → 证据生成器。

做什么
  produce  跑一次可信门禁（调用现有 tools/gate.sh），把三段原始日志归档，记录运行前后的
           实际验收输入指纹（双快照的 content 部分），产出 evidence.json。
  compare  比较两份证据（本地 vs CI）：内容指纹、策略版本、检查器版本、引擎、命令、结果。

硬规则
  * 每次运行唯一 run_id；同一 run_id 不允许覆盖（除非显式 --force）。
  * 测试期间候选内容变化 → 证据标记 content_changed，退出 3，禁止验收。
  * 证据落盘失败 → 退出 4（「测试通过但没证据」不算通过）。
  * 证据里不写结论性数字，pass/fail/skip 由消费方从 SUMMARY 原文解析。

用法
  python tools/governance/gate_evidence.py produce --feature F061 --runner-id reviewer
  python tools/governance/gate_evidence.py compare --local <a.json> --ci <b.json>
"""

import argparse
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import datetime

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GATES = os.path.join(ROOT, "docs", "evidence", "gates")
POLICY = os.path.join(ROOT, "tools", "governance", "policy.json")
CHECKER = os.path.join(ROOT, "tools", "governance", "check_guard.py")
GATE = os.path.join(ROOT, "tools", "gate.sh")
TRUSTED = os.path.join(ROOT, "tools", "governance", "trusted.json")

SCHEMA = "gmgf.gate-evidence/1"

E_OK, E_USAGE, E_DUP, E_DRIFT, E_WRITE, E_GATE, E_GUARD = 0, 2, 5, 3, 4, 6, 7


def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def load(path, default=None):
    if not os.path.exists(path):
        return default
    with io.open(path, encoding="utf-8") as f:
        return json.load(f)


def save_atomic(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with io.open(tmp, "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, ensure_ascii=False, indent=2, sort_keys=True)
        f.write("\n")
    os.replace(tmp, path)


def git(*args, check=True):
    p = subprocess.run(["git"] + list(args), cwd=ROOT, capture_output=True, text=True)
    if check and p.returncode != 0:
        raise RuntimeError("git %s: %s" % (" ".join(args), (p.stderr or p.stdout).strip()[:200]))
    return p.returncode, p.stdout.strip()


def _glob(path, pattern):
    import fnmatch
    ps, qs = path.replace("\\", "/").split("/"), pattern.replace("\\", "/").split("/")
    memo = {}

    def go(i, j):
        if (i, j) in memo:
            return memo[(i, j)]
        if j == len(qs):
            r = i == len(ps)
        elif qs[j] == "**":
            r = any(go(k, j + 1) for k in range(i, len(ps) + 1))
        elif i < len(ps) and fnmatch.fnmatchcase(ps[i], qs[j]):
            r = go(i + 1, j + 1)
        else:
            r = False
        memo[(i, j)] = r
        return r

    return go(0, 0)


def policy():
    p = load(POLICY)
    if not p:
        sys.stderr.write("FAIL 缺 tools/governance/policy.json\n")
        sys.exit(E_USAGE)
    return p


def content_digest():
    """与 feature_status.content_digest 同一算法；共享口径避免两份真相。"""
    excl = list((policy().get("evidence") or {}).get("exclude_content_digest") or [])
    rc, out = git("ls-files", "-z")
    rows = []
    for rel in [p for p in out.split("\0") if p]:
        if any(_glob(rel, e) for e in excl):
            continue
        full = os.path.join(ROOT, rel)
        if not os.path.exists(full):
            rows.append((rel, "MISSING"))
            continue
        with open(full, "rb") as f:
            data = f.read().replace(b"\r\n", b"\n")
        rows.append((rel, hashlib.sha256(data).hexdigest()))
    rows.sort(key=lambda r: r[0])
    h = hashlib.sha256()
    for rel, d in rows:
        h.update(("%s\0%s\n" % (rel, d)).encode("utf-8"))
    return h.hexdigest()


def engine_version():
    """记录引擎**版本号**（不是二进制文件名）：本地 Windows 与 CI Linux 才能比对。"""
    candidates = [os.environ.get("GODOT_BIN"),
                  "C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe",
                  os.path.join(ROOT, "godot")]
    for cand in candidates:
        if not cand or not os.path.exists(cand):
            continue
        try:
            p = subprocess.run([cand, "--version"], capture_output=True, text=True, timeout=30)
            line = (p.stdout or p.stderr).strip().splitlines()
            if line:
                return line[0].strip()
        except (OSError, subprocess.SubprocessError):
            continue
    return "unknown"


def run_gate(log_dir):
    """调用现有 tools/gate.sh（保持原有调用方式），原始输出整段落盘。"""
    os.makedirs(log_dir, exist_ok=True)
    combined = os.path.join(log_dir, "gate.log")
    env = dict(os.environ)
    with open(combined, "wb") as fh:
        p = subprocess.run(["bash", GATE], cwd=ROOT, stdout=fh, stderr=subprocess.STDOUT, env=env)
    with open(combined, "rb") as fh:
        text = fh.read().decode("utf-8", "replace")
    return p.returncode, text, combined


def split_logs(text, log_dir):
    """把 SUMMARY / 退出码按 suite 拆成可读日志，原文同时保留在 gate.log。"""
    lines = text.splitlines()
    out = {}
    for suite in ("import", "all", "compat"):
        picked = [l for l in lines if ("[%s]" % suite) in l or ("suite=%s" % suite) in l]
        path = os.path.join(log_dir, "%s.log" % suite)
        with io.open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(picked) + "\n")
        out[suite] = path
    return out


def summaries(text, suite):
    """从门禁输出里抽出 SUMMARY 原文（允许 "[all] exit=0 " 前缀），不做任何改写。"""
    tag = "SUMMARY suite=%s" % suite
    out = []
    for line in text.splitlines():
        i = line.find(tag)
        if i >= 0:
            out.append(line[i:].strip())
    return out


def step_exit(text, suite):
    for l in text.splitlines():
        if l.strip().startswith("[%s] exit=" % suite):
            try:
                return int(l.strip().split("exit=")[1].split()[0])
            except (IndexError, ValueError):
                return None
    return None


def guard_state():
    p = subprocess.run([sys.executable, CHECKER, "verify", "--require-sealed", "--repo", ROOT],
                       cwd=ROOT, capture_output=True, text=True)
    trusted = load(TRUSTED) or {}
    return {"verdict": "ok" if p.returncode == 0 else "fail",
            "exit": p.returncode,
            "manifest_sha256": trusted.get("manifest_sha256"),
            "detail": (p.stdout or p.stderr).strip()[:400]}


def cmd_produce(args):
    pol = policy()
    run_id = args.run_id
    out_dir = os.path.join(GATES, args.feature, run_id)
    ev_path = os.path.join(out_dir, "evidence.json")
    if os.path.exists(ev_path) and not args.force:
        sys.stderr.write("FAIL run_id 已存在证据：%s（不同运行必须用不同 run_id）\n" % ev_path)
        sys.exit(E_DUP)

    before = content_digest()
    g = guard_state()
    try:
        rc, text, combined = run_gate(out_dir)
        after = content_digest()
        split_logs(text, out_dir)
    except OSError as exc:
        sys.stderr.write("FAIL 证据目录不可写，无法保存原始日志与证据：%s\n" % exc)
        sys.exit(E_WRITE)

    ev = {
        "schema": SCHEMA,
        "feature": args.feature,
        "run_id": run_id,
        "runner": "independent",
        "runner_id": args.runner_id,
        "at": now(),
        "content_digest_before": before,
        "content_digest_after": after,
        "candidate_content_digest": before,
        "content_changed_during_run": before != after,
        "gate_exit": rc,
        "import_exit": step_exit(text, "import"),
        "all_exit": step_exit(text, "all"),
        "compat_exit": step_exit(text, "compat"),
        "summary_lines": {"all": summaries(text, "all"), "compat": summaries(text, "compat")},
        "policy_version": pol.get("rule_version"),
        "checker_version": "G-001C/1",
        "engine": engine_version(),
        "commands": ["bash tools/gate.sh"],
        "log_dir": os.path.relpath(out_dir, ROOT).replace("\\", "/"),
        "log_paths": [os.path.relpath(p, ROOT).replace("\\", "/")
                      for p in (combined, os.path.join(out_dir, "import.log"),
                                os.path.join(out_dir, "all.log"), os.path.join(out_dir, "compat.log"))],
        "guard": g,
        "task_auth": _task_auth(args.feature),
    }

    # 证据必须真的写下去，否则不算通过
    try:
        save_atomic(ev_path, ev)
        assert os.path.exists(ev_path) and os.path.getsize(ev_path) > 0
    except Exception as exc:  # noqa: BLE001 - 落盘失败一律禁止验收
        sys.stderr.write("FAIL 证据落盘失败：%s\n" % exc)
        sys.exit(E_WRITE)

    if ev["content_changed_during_run"]:
        sys.stderr.write("FAIL 测试期间候选内容发生变化，证据无效（%s → %s）\n" % (before[:12], after[:12]))
        sys.exit(E_DRIFT)
    if g["verdict"] != "ok":
        sys.stderr.write("FAIL guard 未通过，证据不可用于验收：%s\n" % g["detail"])
        sys.exit(E_GUARD)
    if rc != 0:
        sys.stderr.write("FAIL 门禁退出码 %d，证据已记录但不构成通过\n" % rc)
        sys.exit(E_GATE)

    print("EVIDENCE %s" % os.path.relpath(ev_path, ROOT).replace("\\", "/"))
    for suite in ("all", "compat"):
        for s in ev["summary_lines"][suite]:
            print(s)
    return E_OK


def _task_auth(feature):
    p = os.path.join(ROOT, "docs", "evidence", "guard", "%s-auth.json" % feature)
    d = load(p) or {}
    return {"path": os.path.relpath(p, ROOT).replace("\\", "/") if os.path.exists(p) else None,
            "base_commit": d.get("base_commit"),
            "spec_digest": d.get("spec_digest"),
            "guard_manifest_sha256": d.get("guard_manifest_sha256")}


def cmd_compare(args):
    a = load(args.local)
    b = load(args.ci)
    if not a or not b:
        sys.stderr.write("FAIL 读不到证据文件\n")
        return E_USAGE
    keys = ["candidate_content_digest", "content_digest_before", "content_digest_after",
            "policy_version", "checker_version", "engine", "gate_exit",
            "import_exit", "all_exit", "compat_exit"]
    diffs = []
    for k in keys:
        if a.get(k) != b.get(k):
            diffs.append("%s: local=%r ci=%r" % (k, a.get(k), b.get(k)))
    for suite in ("all", "compat"):
        if a.get("summary_lines", {}).get(suite) != b.get("summary_lines", {}).get(suite):
            diffs.append("%s SUMMARY: local=%r ci=%r"
                         % (suite, a.get("summary_lines", {}).get(suite),
                            b.get("summary_lines", {}).get(suite)))
    if a.get("commands") != b.get("commands"):
        diffs.append("commands: local=%r ci=%r" % (a.get("commands"), b.get("commands")))
    if diffs:
        print("COMPARE DIFF（%d 处）" % len(diffs))
        print("\n".join("  - " + d for d in diffs))
        return 1
    print("COMPARE OK（内容/策略/检查器/引擎/命令/结果一致）")
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("produce")
    p.add_argument("--feature", required=True)
    p.add_argument("--runner-id", default="hermes")
    p.add_argument("--run-id")
    p.add_argument("--force", action="store_true")

    c = sub.add_parser("compare")
    c.add_argument("--local", required=True)
    c.add_argument("--ci", required=True)

    a = ap.parse_args()
    if a.cmd == "produce":
        if not a.run_id:
            short = git("rev-parse", "--short", "HEAD")[1]
            a.run_id = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ") \
                + "-" + a.feature.lower() + "-" + short
        sys.exit(cmd_produce(a))
    sys.exit(cmd_compare(a))


if __name__ == "__main__":
    main()
