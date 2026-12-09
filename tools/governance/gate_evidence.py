#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""G-001C：独立门禁运行 → 证据生成器。

做什么
  produce  跑一次可信门禁（调用现有 tools/gate.sh），把三段原始日志归档，记录运行前后的
           实际验收输入指纹（双快照的 content 部分），产出 evidence.json。
  compare  比较两份证据（本地 vs CI）：内容指纹、策略版本、检查器版本、引擎、命令、结果。
  check    校验证据的候选绑定字段（candidate.commit / candidate.tree /
           candidate.contract_version）。缺任一即证据无效；F001–F063 的历史证据没有这些
           字段，按 historical_legacy 标记，禁止回填伪造。
           （B-L01 起 --help 由 produce/compare 变为 produce/compare/check，本合同授权改动。）

硬规则
  * 每次运行唯一 run_id；同一 run_id 不允许覆盖（除非显式 --force）。
  * 测试期间候选内容变化 → 证据标记 content_changed，退出 3，禁止验收。
  * 证据落盘失败 → 退出 4（「测试通过但没证据」不算通过）。
  * 证据里不写结论性数字，pass/fail/skip 由消费方从 SUMMARY 原文解析。
  * 证据必须绑定已提交候选：HEAD 与 tree 写入 candidate；未提交改动如实登记在
    candidate.dirty 里（produce 不阻断，check 判无效——脏树时证据所绑提交≠被测内容）。
  * 迁移口径：F001–F063 的 task JSON 未登记 contract_version，直接 produce 会判 2；
    正确做法是给该 Feature 的 task JSON 补 contract_version，不是放宽本条。
  * guard.manifest_sha256 要与当前封印一致：每次重封印都会让旧证据判无效，
    这是「受保护树一动证据即失效」排期约束的直接后果，不是回归缺陷。
  * suites[] 记录每个套件的名/版本/结果/断言数与测试标识集合（B-L02）。标识来自门禁
    输出里的 `TESTID <id>` 行；当前 runner 不产出标识，故 ids_sha256 诚实地写 null 并标
    ids_unavailable=true（合同 §9），不伪造哈希。断言数与标识数分列，不得混算。
  * 同一 `run_id` 重放是幂等的：既有证据先自证通过，再原样返回既有记录（IDEMPOTENT），
    不重跑门禁、不重写证据；既有证据坏掉或 run_id/feature 不符时既不覆盖也不放行。
  * `--force` 一律 `DENIED(FORCE_DENIED)`（子码，不新增逻辑码）：运维通道待 OI-31 裁决，
    未获独立授权前不得覆盖既有证据。
  * `query` 是只读面：只打印证据里已记录的事实，不建目录、不写文件、不跑门禁；判定仍归 `check`。
  * test_ids_delta 只回答「相对基线的标识增删」，**不是门禁输入**（PF-01：父级 +20 仍是
    通过断言数）。基线没有 test_ids 集合时 status=baseline_unknown；本次没产标识时
    status=ids_unavailable；两种情况 added/removed 一律 null、drift_reconcile=paused，
    因为「无法归属」不等于「无漂移」（NT-09）。多父归属延期，未归属标识只计数并标
    attribution=unattributable。
  * task_auth 为空对象表示该 Feature 未登记授权记录（fixture 场景）。「未授权不得产证据」
    属 B-L05/L06 的白名单与交付证据判据，本叶不据此判无效。

用法
  python tools/governance/gate_evidence.py produce --feature F061 --runner-id reviewer
  python tools/governance/gate_evidence.py compare --local <a.json> --ci <b.json>
  produce --scope ci --runner-id github-actions
           产出 CI 证据：只绑定提交/运行号/引擎/测试结果，落 docs/evidence/ci/<run_id>/；
           与 Feature 证据互不混用（check 一律拒收，不得作为 accept 依据）。
"""

import argparse
import hashlib
import io
import json
import os
import re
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
CI_SCHEMA = "gmgf.gate-evidence-ci/1"     # CI 运行证据：只绑提交/运行/引擎，不属于任何 Feature
CI_DIR = os.path.join(ROOT, "docs", "evidence", "ci")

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


def run_gate(log_dir, suites=("all", "compat")):
    """调用现有 tools/gate.sh，原始输出整段落盘。套件清单按 Feature 分类载体决定。"""
    os.makedirs(log_dir, exist_ok=True)
    combined = os.path.join(log_dir, "gate.log")
    env = dict(os.environ)
    with open(combined, "wb") as fh:
        p = subprocess.run(["bash", GATE] + list(suites), cwd=ROOT, stdout=fh,
                           stderr=subprocess.STDOUT, env=env)
    with open(combined, "rb") as fh:
        text = fh.read().decode("utf-8", "replace")
    return p.returncode, text, combined


def split_logs(text, log_dir):
    """把 SUMMARY / 退出码按 suite 拆成可读日志，原文同时保留在 gate.log。"""
    lines = text.splitlines()
    out = {}
    for suite in ("import", "all", "compat", "gov"):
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


def _parse_counts(line):
    """从 SUMMARY 原文取 pass/fail/skip；取不到返回 None（不猜）。"""
    out = {}
    for key in ("pass", "fail", "skip"):
        m = re.search(r"\b%s=(\d+)" % key, line)
        out[key] = int(m.group(1)) if m else None
    return out


def ids_sha256(ids):
    """测试标识集合指纹：排序去重后按行拼接再哈希（与断言数无关）。"""
    clean = sorted({str(i).strip() for i in ids if str(i).strip()})
    return hashlib.sha256("\n".join(clean).encode("utf-8")).hexdigest()


SUITE_DEF = {
    "all": "tests/run.gd",
    "compat": "tests/run.gd",
    "gov": "tools/governance/run_gov.py",
}


def _def_path(suite):
    rel_def = SUITE_DEF.get(suite)
    if not rel_def:
        return None
    return os.path.join(ROOT, rel_def.replace("/", os.sep))


def _def_digest(suite):
    """套件的定义文件指纹（按行归一）：每个载体认自己的定义文件，不共用 run.gd。"""
    path = _def_path(suite)
    if not path or not os.path.exists(path):
        return None
    return sha256_normalized(path)


def _def_version(suite):
    path, digest = _def_path(suite), _def_digest(suite)
    if not path or not digest:
        return None
    return "%s@%s" % (os.path.basename(path), digest[:12])


def suite_records(text, need=("all", "compat")):
    """suites[]：名/版本/结果/断言数 + 测试标识集合。

    测试标识来源是门禁输出里的 `TESTID <id>` 行。当前 runner 不产出标识，
    因此诚实写 null 并标 ids_unavailable（合同 §9），不伪造哈希。
    """
    # 标识归属：只认 `[suite] TESTID <id>`；没有套件前缀的标识不猜归属，单独计数。
    attributed = {}
    unattributed = 0
    for line in text.splitlines():
        m = re.match(r"^\s*\[([A-Za-z0-9_]+)\]\s*TESTID\s+(\S+)", line)
        if m:
            if m.group(1) in SUITE_NAMES:
                attributed.setdefault(m.group(1), []).append(m.group(2))
            else:
                unattributed += 1          # 未登记套件名不猜归属
            continue
        if re.match(r"^\s*TESTID\s+(\S+)", line):
            unattributed += 1

    want = ["all", "compat"] + [x for x in ("gov",) if x in need]
    records = []
    for suite in want:
        definition = _def_digest(suite)
        counts = {"pass": None, "fail": None, "skip": None}
        for line in summaries(text, suite):
            parsed = _parse_counts(line)
            if parsed["pass"] is not None:
                counts = parsed
        exit_code = step_exit(text, suite)
        assertions = None
        if counts["pass"] is not None and counts["fail"] is not None:
            assertions = counts["pass"] + counts["fail"]      # 断言数，与标识数分列
        ids = attributed.get(suite, [])
        rec = {
            "name": suite,
            "version": _def_version(suite),
            "definition_sha256": definition,
            "result": "pass" if (exit_code == 0 and counts["fail"] == 0) else "fail",
            "assertions": assertions,
            "pass": counts["pass"],
            "fail": counts["fail"],
            "skip": counts["skip"],
            "test_ids": sorted(set(ids)) or None,
            "ids_count": len(set(ids)) if ids else None,
            "ids_sha256": ids_sha256(ids) if ids else None,
            "ids_unavailable": not ids,
        }
        records.append(rec)
    return records


def unattributed_count(text):
    """没有套件前缀、或前缀是未登记套件名的标识数：只计数，不猜归属。"""
    n = 0
    for line in text.splitlines():
        m = re.match(r"^\s*\[([A-Za-z0-9_]+)\]\s*TESTID\s+(\S+)", line)
        if m:
            if m.group(1) not in SUITE_NAMES:
                n += 1
            continue
        if re.match(r"^\s*TESTID\s+(\S+)", line):
            n += 1
    return n


def gates_record(records, unattributed=0):
    """门禁摘要：整套标识指纹 + 最小 compat 通过数；缺标识时显式 null。"""
    all_ids = []
    for rec in records:
        all_ids.extend(rec.get("test_ids") or [])

    compat = [r for r in records if str(r.get("name", "")).startswith("compat")]
    min_compat = None
    if compat and all(isinstance(r.get("pass"), int) for r in compat):
        min_compat = min(r["pass"] for r in compat)
    return {
        "ids_sha256": ids_sha256(all_ids) if all_ids else None,
        "ids_unavailable": not all_ids,
        "min_compat": min_compat,
        "unattributed_ids": unattributed,
        "suites": [r.get("name") for r in records],
    }


SUITE_KEYS = ("name", "version", "definition_sha256", "result", "assertions",
              "pass", "fail", "skip", "test_ids", "ids_count", "ids_sha256", "ids_unavailable")
GATES_KEYS = ("ids_sha256", "ids_unavailable", "min_compat", "unattributed_ids", "suites")
EMPTY_SHA256 = hashlib.sha256(b"").hexdigest()
SUITE_NAMES = ("all", "compat", "gov")


def sha256_normalized(path):
    """按行归一（CRLF→LF）后哈希：与 content_digest 同一口径，跨检出稳定。"""
    with open(path, "rb") as fh:
        raw = fh.read()
    return hashlib.sha256(raw.replace(b"\r\n", b"\n")).hexdigest()


def suite_problems(suites):
    problems = []
    for i, rec in enumerate(suites):
        tag = "suites[%d]" % i
        if not isinstance(rec, dict):
            problems.append("%s 不是对象" % tag)
            continue
        for key in SUITE_KEYS:
            if key not in rec:
                problems.append("%s 缺键 %s（缺值必须显式写 null，不许省略）" % (tag, key))

        name = rec.get("name")
        if not isinstance(name, str) or not name:
            problems.append("%s.name 缺失" % tag)
        elif name not in SUITE_NAMES:
            problems.append("%s.name=%r 不是已登记套件名" % (tag, name))

        if rec.get("result") not in ("pass", "fail"):
            problems.append("%s.result=%r 不是 pass/fail" % (tag, rec.get("result")))

        for key in ("assertions", "pass", "fail", "skip"):
            val = rec.get(key)
            if not isinstance(val, int) or isinstance(val, bool) or val < 0:
                problems.append("%s.%s 必须是非负整数：%r" % (tag, key, val))
        p_, f_, a_ = rec.get("pass"), rec.get("fail"), rec.get("assertions")
        if all(isinstance(v, int) and not isinstance(v, bool) for v in (p_, f_, a_)) and a_ != p_ + f_:
            problems.append("%s.assertions=%r 不等于 pass+fail=%r（断言数必须来自 SUMMARY，"
                            "不是别的口径）" % (tag, a_, p_ + f_))

        definition = rec.get("definition_sha256")
        if not (isinstance(definition, str) and _HEX64.match(definition)):
            problems.append("%s.definition_sha256 不是 64 位十六进制串：%r" % (tag, definition))
        else:
            want_def = _def_digest(name) if isinstance(name, str) else None
            if want_def is None:
                problems.append("%s.name=%r 没有可核验的套件定义文件（查 tools/governance/policy.json 的分类载体）"
                                % (tag, name))
            elif definition != want_def:
                problems.append("%s.definition_sha256 与按归一化复算的 %s 不一致"
                                % (tag, SUITE_DEF.get(name, "?")))

        version = rec.get("version")
        if not isinstance(version, str) or not version:
            problems.append("%s.version 缺失" % tag)
        elif isinstance(definition, str) and definition:
            want_ver = "%s@%s" % (os.path.basename(_def_path(name) or "?"), definition[:12])
            if version != want_ver:
                problems.append("%s.version=%r 与 definition_sha256 不自洽（应为 %s）"
                                % (tag, version, want_ver))

        got = rec.get("ids_sha256")
        ids = rec.get("test_ids")
        if got is None:
            if rec.get("ids_unavailable") is not True:
                problems.append("%s 无 ids_sha256 时必须标 ids_unavailable=true" % tag)
            if ids is not None:
                problems.append("%s 无 ids_sha256 时 test_ids 必须显式 null" % tag)
            if rec.get("ids_count") is not None:
                problems.append("%s 无 ids_sha256 时 ids_count 必须显式 null" % tag)
            continue
        if not (isinstance(got, str) and _HEX64.match(got)):
            problems.append("%s.ids_sha256 不是 64 位十六进制串：%r" % (tag, got))
            continue
        if got == EMPTY_SHA256:
            problems.append("%s.ids_sha256 是空集指纹 %s：空集必须写 null + ids_unavailable"
                            "（合同 §9 不许伪造哈希）" % (tag, got[:12]))
        if rec.get("ids_unavailable") is not False:
            problems.append("%s 有 ids_sha256 却标 ids_unavailable" % tag)
        if not isinstance(ids, list) or not ids or not all(isinstance(x, str) and x for x in ids):
            problems.append("%s 有 ids_sha256 但 test_ids 不是非空字符串数组" % tag)
            continue
        if len(set(ids)) != len(ids):
            problems.append("%s.test_ids 有重复项（指纹按集合算，记录也必须去重）" % tag)
        if ids_sha256(ids) != got:
            problems.append("%s.ids_sha256 与 test_ids 复算不一致" % tag)
        if rec.get("ids_count") != len(set(ids)):
            problems.append("%s.ids_count 与 test_ids 个数不一致" % tag)
    return problems


def gates_problems(gates, suites):
    problems = []
    for key in GATES_KEYS:
        if key not in gates:
            problems.append("gates 缺键 %s（缺值必须显式写 null）" % key)

    flat = []
    has_ids = False
    for rec in suites:
        if isinstance(rec, dict) and rec.get("ids_sha256") is not None:
            has_ids = True
            flat.extend(rec.get("test_ids") or [])

    gid = gates.get("ids_sha256")
    if gid is None:
        if gates.get("ids_unavailable") is not True:
            problems.append("gates 无 ids_sha256 时必须标 ids_unavailable=true")
        if has_ids:
            problems.append("套件已产标识但 gates.ids_sha256 为 null（下游漂移对账会静默失效）")
    elif not (isinstance(gid, str) and _HEX64.match(gid)):
        problems.append("gates.ids_sha256 不是 64 位十六进制串：%r" % (gid,))
    else:
        if gid == EMPTY_SHA256:
            problems.append("gates.ids_sha256 是空集指纹：空集必须写 null + ids_unavailable")
        if gates.get("ids_unavailable") is not False:
            problems.append("gates 有 ids_sha256 却标 ids_unavailable")
        if not has_ids:
            problems.append("gates.ids_sha256 非空但没有任何套件产出标识")
        elif ids_sha256(flat) != gid:
            problems.append("gates.ids_sha256 与各套件标识复算不一致")

    mc = gates.get("min_compat")
    if not (mc is None or (isinstance(mc, int) and not isinstance(mc, bool) and mc >= 0)):
        problems.append("gates.min_compat 必须是整数或 null：%r" % (mc,))
    else:
        compat = [r for r in suites if isinstance(r, dict)
                  and str(r.get("name", "")).startswith("compat")
                  and isinstance(r.get("pass"), int)]
        if compat and mc != min(r["pass"] for r in compat):
            problems.append("gates.min_compat=%r 与 compat 套件 pass 最小值不一致" % (mc,))

    ua = gates.get("unattributed_ids")
    if not isinstance(ua, int) or isinstance(ua, bool) or ua < 0:
        problems.append("gates.unattributed_ids 必须是非负整数（未归属标识要明写，不许静默丢弃）")

    names = gates.get("suites")
    if not isinstance(names, list) or not names:
        problems.append("gates.suites 必须是非空套件名数组")
    else:
        want = [r.get("name") for r in suites if isinstance(r, dict)]
        if sorted(map(str, names)) != sorted(map(str, want)):
            problems.append("gates.suites=%r 与 suites[].name=%r 不一致" % (names, want))
    return problems


BASELINE = os.path.join(ROOT, "docs", "evidence", "feature-baseline.json")
DELTA_KEYS = ("status", "baseline", "current", "added", "removed",
              "added_count", "removed_count", "attribution",
              "unattributable_ids", "drift_reconcile")
DELTA_STATUS = ("available", "baseline_unknown", "ids_unavailable")


def _id_set(ids):
    """标识集合归一：去空白、去空串、去重、字典序（delta 必须可逐位复算）。"""
    if not isinstance(ids, list):
        return []
    return sorted({str(i).strip() for i in ids if str(i).strip()})


def baseline_record():
    """基线标识来源：feature-baseline.json 的 test_ids（可枚举，能算增删）。

    只有 ids_sha256、没有 test_ids 时无法枚举增删项，按「基线标识不可知」处理，
    不拿指纹相等去冒充「无漂移」。
    """
    rel = os.path.relpath(BASELINE, ROOT).replace("\\", "/")
    d = load(BASELINE, {}) or {}
    ids = _id_set(d.get("test_ids"))
    if ids:
        return {"path": rel, "test_ids": ids, "ids_sha256": ids_sha256(ids), "ids_count": len(ids)}
    fp = d.get("ids_sha256")
    return {"path": rel if os.path.exists(BASELINE) else None,
            "test_ids": None,
            "ids_sha256": fp if isinstance(fp, str) and _HEX64.match(fp) else None,
            "ids_count": None}


def delta_record(suites, gates, base):
    """test_ids_delta：当前标识集合相对基线的增删（合同 §1/§5/§9）。

    只用于外部漂移归属，**不是门禁输入**（PF-01：父级 +20 仍是「通过断言数」）。
    status=available 才给 added/removed；其余一律 null + drift_reconcile=paused，
    因为「无法归属」不等于「无漂移」（NT-09）。
    """
    flat = _id_set([i for r in suites if isinstance(r, dict) for i in (r.get("test_ids") or [])])
    ua = gates.get("unattributed_ids")
    ua = ua if isinstance(ua, int) and not isinstance(ua, bool) and ua > 0 else 0
    rec = {
        "status": "baseline_unknown",
        "baseline": base,
        "current": {"ids_sha256": gates.get("ids_sha256"), "ids_count": len(flat) or None},
        "added": None,
        "removed": None,
        "added_count": None,
        "removed_count": None,
        "attribution": "unattributable" if ua else "suite_tagged",
        "unattributable_ids": ua,
        "drift_reconcile": "paused",
    }
    if not base.get("test_ids"):
        return rec
    if not flat:
        rec["status"] = "ids_unavailable"
        return rec
    base_ids = base["test_ids"]
    added = sorted(set(flat) - set(base_ids))
    removed = sorted(set(base_ids) - set(flat))
    rec.update(status="available", added=added, removed=removed,
               added_count=len(added), removed_count=len(removed))
    if rec["attribution"] == "suite_tagged":
        rec["drift_reconcile"] = "ready"
    return rec


def delta_problems(delta, suites, gates):
    """test_ids_delta 的形状 + 与 suites/gates 的交叉复算。"""
    problems = []
    if not isinstance(delta, dict):
        return ["test_ids_delta 不是对象"]
    for key in DELTA_KEYS:
        if key not in delta:
            problems.append("test_ids_delta 缺键 %s（缺值必须显式写 null）" % key)

    flat = _id_set([i for r in suites if isinstance(r, dict) for i in (r.get("test_ids") or [])])

    status = delta.get("status")
    if status not in DELTA_STATUS:
        problems.append("test_ids_delta.status=%r 不在 %s 内" % (status, "/".join(DELTA_STATUS)))

    cur = delta.get("current")
    if not isinstance(cur, dict):
        problems.append("test_ids_delta.current 不是对象")
    else:
        for key in ("ids_sha256", "ids_count"):
            if key not in cur:
                problems.append("test_ids_delta.current 缺键 %s" % key)
        if cur.get("ids_sha256") != gates.get("ids_sha256"):
            problems.append("test_ids_delta.current.ids_sha256=%r 与 gates.ids_sha256=%r 不一致"
                            % (cur.get("ids_sha256"), gates.get("ids_sha256")))
        if cur.get("ids_sha256") == EMPTY_SHA256:
            problems.append("test_ids_delta.current.ids_sha256 是空集指纹（空集必须写 null）")
        if cur.get("ids_count") != (len(flat) or None):
            problems.append("test_ids_delta.current.ids_count=%r 与当前套件标识数 %r 不一致"
                            % (cur.get("ids_count"), len(flat) or None))

    base = delta.get("baseline")
    bids = None
    if not isinstance(base, dict):
        problems.append("test_ids_delta.baseline 不是对象")
    else:
        for key in ("path", "test_ids", "ids_sha256", "ids_count"):
            if key not in base:
                problems.append("test_ids_delta.baseline 缺键 %s" % key)
        bids = base.get("test_ids")
        if bids is not None:
            if not (isinstance(bids, list) and bids and all(isinstance(x, str) and x for x in bids)):
                problems.append("test_ids_delta.baseline.test_ids 必须是非空字符串数组或 null")
                bids = None
            else:
                if sorted(set(bids)) != bids:
                    problems.append("baseline.test_ids 未按字典序去重（增删必须可复算）")
                if base.get("ids_sha256") != ids_sha256(bids):
                    problems.append("baseline.ids_sha256 与 baseline.test_ids 复算不一致")
                if base.get("ids_count") != len(set(bids)):
                    problems.append("baseline.ids_count 与 baseline.test_ids 个数不一致")
        if base.get("ids_sha256") == EMPTY_SHA256:
            problems.append("baseline.ids_sha256 是空集指纹（不许用稳定空集冒充「无基线」）")

    added, removed = delta.get("added"), delta.get("removed")
    if status == "available":
        if not bids:
            problems.append("status=available 但 baseline.test_ids 为空：没有基线集合就算不出增删")
        if not flat:
            problems.append("status=available 但本次没有任何套件标识：零标识必须 "
                            "status=ids_unavailable + drift_reconcile=paused，"
                            "不得声称「可算且无漂移」（合同 §10 可复算 / §8 NT-09）")
        for name, val, other in (("added", added, removed), ("removed", removed, added)):
            if not isinstance(val, list) or not all(isinstance(x, str) and x for x in val):
                problems.append("status=available 时 %s 必须是字符串数组（无变化写 []，不是 null）" % name)
                continue
            if sorted(set(val)) != val:
                problems.append("%s 未按字典序去重（delta 必须可复算）" % name)
            if isinstance(other, list) and set(val) & set(other):
                problems.append("added 与 removed 有交集：同一标识不能既新增又删除")
        for name, val in (("added", added), ("removed", removed)):
            if isinstance(val, list) and delta.get(name + "_count") != len(set(val)):
                problems.append("%s_count=%r 与 %s 个数不一致"
                                % (name, delta.get(name + "_count"), name))
        if bids and isinstance(added, list) and isinstance(removed, list):
            if added != sorted(set(flat) - set(bids)):
                problems.append("added=%r 与「当前标识 − 基线标识」复算不一致" % (added,))
            if removed != sorted(set(bids) - set(flat)):
                problems.append("removed=%r 与「基线标识 − 当前标识」复算不一致" % (removed,))
    else:
        for name in ("added", "removed", "added_count", "removed_count"):
            if delta.get(name) is not None:
                problems.append("status=%r 时 %s 必须显式 null（不许用空数组冒充「无漂移」）"
                                % (status, name))

    attr = delta.get("attribution")
    if attr not in ("suite_tagged", "unattributable"):
        problems.append("test_ids_delta.attribution=%r 不是 suite_tagged/unattributable" % (attr,))
    ua = gates.get("unattributed_ids")
    if isinstance(ua, int) and not isinstance(ua, bool):
        if ua > 0 and attr != "unattributable":
            problems.append("gates.unattributed_ids=%d > 0 时 attribution 必须是 unattributable"
                            "（多父归属延期，不许猜）" % ua)
        if delta.get("unattributable_ids") != ua:
            problems.append("test_ids_delta.unattributable_ids=%r 与 gates.unattributed_ids=%r 不一致"
                            % (delta.get("unattributable_ids"), ua))

    dr = delta.get("drift_reconcile")
    if dr not in ("ready", "paused"):
        problems.append("test_ids_delta.drift_reconcile=%r 不是 ready/paused" % (dr,))
    elif status == "available" and attr == "suite_tagged":
        if dr != "ready":
            problems.append("可算且归属完整时 drift_reconcile 必须是 ready")
    elif dr != "paused":
        problems.append("status=%r / attribution=%r 时 drift_reconcile 必须是 paused"
                        "（无法归属 ≠ 无漂移，NT-09）" % (status, attr))
    return problems


def guard_state():
    p = subprocess.run([sys.executable, CHECKER, "verify", "--require-sealed", "--repo", ROOT],
                       cwd=ROOT, capture_output=True, text=True)
    trusted = load(TRUSTED) or {}
    return {"verdict": "ok" if p.returncode == 0 else "fail",
            "exit": p.returncode,
            "manifest_sha256": trusted.get("manifest_sha256"),
            "detail": (p.stdout or p.stderr).strip()[:400]}


def head_state():
    return {"commit": git("rev-parse", "HEAD")[1],
            "tree": git("rev-parse", "HEAD^{tree}")[1]}


def _task_path(feature):
    idx = load(os.path.join(ROOT, "docs", "feature-list.json")) or {}
    for f in idx.get("features") or []:
        if f.get("id") == feature and f.get("task"):
            rel = f["task"]
            return rel if os.path.isabs(rel) else os.path.join(ROOT, rel)
    return os.path.join(ROOT, "docs", "features", "%s.json" % feature)


def _allowed_untracked():
    man = load(os.path.join(ROOT, "tools", "governance", "guard_manifest.json")) or {}
    return (man.get("policy") or {}).get("allowed_untracked") or []


# CI 证据目录里的东西与 Feature 候选「被测内容」无关：本地跑过 `produce --scope ci` 之后，
# 未跟踪的 CI 产物不得把 Feature 候选判脏（否则 CI 证据会反过来阻断 Feature 证据生成）。
_CI_DIRTY_ALLOW = ("docs/evidence/ci", "docs/evidence/ci/**")


def _dirty_paths(extra_allow=(), tracked_only=False):
    """工作区里不被策略允许的改动（Feature 候选默认连未跟踪项一起算）。

    `tracked_only=True` 只算已跟踪文件的改动：CI 检出的是某个提交，引擎二进制与导入缓存
    必然以未跟踪形式存在，把它们算进脏名单会让 CI 证据永远产不出来。
    """
    allow = list(_allowed_untracked()) + list(extra_allow)
    dirty = []
    rc, out = git("status", "--porcelain", *(("-uno",) if tracked_only else ("-uall",)), check=False)
    for line in out.splitlines():
        if len(line) < 4:
            continue
        path = line[2:].strip().strip('"')
        if " -> " in path:
            path = path.split(" -> ", 1)[1].strip().strip('"')
        if any(_glob(path, pat) for pat in allow):
            continue
        dirty.append(path)
    return dirty


def candidate_state(feature):
    """候选绑定：commit + tree + 合同版本；顺带记录未提交改动（允许未跟踪项除外）。"""
    st = head_state()
    task = load(_task_path(feature)) or {}
    return {"commit": st["commit"], "tree": st["tree"],
            "contract_version": task.get("contract_version"),
            "contract_source": os.path.relpath(_task_path(feature), ROOT).replace("\\", "/"),
            "dirty": _dirty_paths(_CI_DIRTY_ALLOW)}


def candidate_problems(cand):
    problems = []
    for key in ("commit", "tree", "contract_version"):
        if not (cand or {}).get(key):
            problems.append("candidate.%s 缺失" % key)
    if "dirty" not in (cand or {}):
        problems.append("candidate.dirty 缺失（脏树状态必须自证，不许省略）")
    elif not isinstance(cand.get("dirty"), list):
        problems.append("candidate.dirty 不是数组：%r" % (cand.get("dirty"),))
    return problems


CHECKER_VERSION = "G-001C/5"
_HEX40 = re.compile(r"^[0-9a-f]{40}$")
_HEX64 = re.compile(r"^[0-9a-f]{64}$")
_FEATURE_ID = re.compile(r"^F[0-9]{3}$")
_RUN_ID = re.compile(r"^[A-Za-z0-9._-]+$")
_AT_UTC = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")
_ENGINE = re.compile(r"^[0-9]+\.[0-9]+")


def evidence_shape_problems(ev, evidence_path):
    """形状与可交叉校验项：每一项都要能对上权威来源，缺一项即无效。"""
    problems = []
    run_dir = os.path.basename(os.path.dirname(os.path.abspath(evidence_path)))
    gates_dir = os.path.basename(os.path.dirname(os.path.dirname(os.path.abspath(evidence_path))))

    feature = ev.get("feature")
    if not isinstance(feature, str) or not _FEATURE_ID.match(feature):
        problems.append("feature 不是 F000 形态的编号：%r" % (feature,))
    elif gates_dir != feature:
        problems.append("feature=%r 与证据所在目录 %r 不一致" % (feature, gates_dir))

    run_id = ev.get("run_id")
    if not isinstance(run_id, str) or not _RUN_ID.match(run_id) or run_id in (".", ".."):
        problems.append("run_id 非法：%r" % (run_id,))
    elif run_dir != run_id:
        problems.append("run_id=%r 与所在目录 %r 不一致" % (run_id, run_dir))

    for key in ("content_digest_before", "content_digest_after"):
        if key in ev and not (isinstance(ev[key], str) and _HEX64.match(ev[key])):
            problems.append("%s 不是 64 位小写十六进制串：%r" % (key, ev[key]))

    at = ev.get("at")
    if not isinstance(at, str) or not _AT_UTC.match(at):
        problems.append("at 不是 UTC 秒级时刻（YYYY-MM-DDTHH:MM:SSZ）：%r" % (at,))

    eng = ev.get("engine")
    if not isinstance(eng, str) or not _ENGINE.match(eng):
        problems.append("engine 不是版本串：%r" % (eng,))

    want_policy = (policy() or {}).get("rule_version")
    if ev.get("policy_version") != want_policy:
        problems.append("policy_version=%r 与当前 policy.rule_version=%r 不一致"
                        % (ev.get("policy_version"), want_policy))
    if ev.get("checker_version") != CHECKER_VERSION:
        problems.append("checker_version=%r 不是 %s" % (ev.get("checker_version"), CHECKER_VERSION))

    auth = ev.get("task_auth")
    if not isinstance(auth, dict):
        problems.append("task_auth 不是对象")
    elif auth.get("path"):          # path=None = 未登记授权（fixture 场景），见模块说明

        if not (isinstance(auth.get("base_commit"), str) and _HEX40.match(auth["base_commit"])):
            problems.append("task_auth.base_commit 不是 40 位提交号：%r" % (auth.get("base_commit"),))
        if not (isinstance(auth.get("guard_manifest_sha256"), str)
                and _HEX64.match(auth["guard_manifest_sha256"])):
            problems.append("task_auth.guard_manifest_sha256 不是 64 位十六进制串")
        if not (isinstance(auth.get("path"), str) and auth["path"]):
            problems.append("task_auth.path 缺失")

    guard = ev.get("guard")
    if isinstance(guard, dict):
        if guard.get("exit") != 0:
            problems.append("guard.exit=%r 非零" % (guard.get("exit"),))
        if guard.get("verdict") != "ok":
            problems.append("guard.verdict=%r 不是 ok" % (guard.get("verdict"),))
        got = guard.get("manifest_sha256")
        if not (isinstance(got, str) and _HEX64.match(got)):
            problems.append("guard.manifest_sha256 缺失或非 64 位十六进制串：%r" % (got,))
        else:
            cur = (load(TRUSTED, {}) or {}).get("manifest_sha256")
            if cur and got != cur:
                problems.append("guard.manifest_sha256 与当前封印不一致（证据来自别的封印）")

    suites = ev.get("suites")
    if not isinstance(suites, list) or not suites:
        problems.append("suites 必须是非空数组（跑了哪些套件必须自证）")
        suites = []
    else:
        problems.extend(suite_problems(suites))

    names = [r.get("name") for r in suites if isinstance(r, dict)]
    need = carriers_for(feature) if (isinstance(feature, str) and os.path.exists(_task_path(feature))) \
        else ["all", "compat"]
    if "gov" in need and "gov" not in names:
        problems.append("本 Feature 的验收载体含 gov，证据里却没有 gov 套件（载体不得缺跑）")
    if "gov" in names:
        gx = ev.get("gov_exit")
        if not isinstance(gx, int) or isinstance(gx, bool):
            problems.append("gov_exit 必须是整数：%r" % (gx,))
        elif gx != 0:
            problems.append("gov_exit=%r 非零" % (gx,))
        for rec in [r for r in suites if isinstance(r, dict) and r.get("name") == "gov"]:
            if rec.get("ids_unavailable") is not False or not rec.get("test_ids"):
                problems.append("gov 套件必须带测试标识（治理载体按标识集判定，不许 ids_unavailable）")
            if rec.get("skip") != 0:
                problems.append("gov 套件 skip=%r 必须为 0（跳过项排除）" % (rec.get("skip"),))
        cm = ev.get("carrier_metrics")
        if not isinstance(cm, dict) or not isinstance(cm.get("gov"), dict):
            problems.append("含 gov 载体时必须写 carrier_metrics.gov")
        else:
            for key in ("assert_ops", "exec_assert_ops", "cases", "modules"):
                val = cm["gov"].get(key)
                if not isinstance(val, int) or isinstance(val, bool) or val < 0:
                    problems.append("carrier_metrics.gov.%s 必须是非负整数：%r" % (key, val))

    gates = ev.get("gates")
    if not isinstance(gates, dict):
        problems.append("gates 必须是对象")
        gates = {}
    else:
        problems.extend(gates_problems(gates, suites))

    if "test_ids_delta" in ev:
        problems.extend(delta_problems(ev["test_ids_delta"], suites, gates))

    cand = ev.get("candidate") or {}
    for key in ("commit", "tree"):
        if not (isinstance(cand.get(key), str) and _HEX40.match(cand[key])):
            problems.append("candidate.%s 不是 40 位提交/树对象号：%r" % (key, cand.get(key)))
    return problems


REQUIRED_EVIDENCE_KEYS = (
    "schema", "feature", "run_id", "candidate", "guard", "task_auth",
    "import_exit", "all_exit", "compat_exit", "gate_exit", "content_changed_during_run",
    "content_digest_before", "content_digest_after", "summary_lines",
    "at", "engine", "policy_version", "checker_version", "suites", "gates",
        "test_ids_delta",
    )
EXPECTED_SCHEMA = "gmgf.gate-evidence/1"


def cmd_check(args):
    """校验证据与候选绑定。

    旧格式只认「完全没有 candidate 键」；其余一律按「必须自证」处理：
    必填键缺失 = 无效（不许缺键即跳过校验的 fail-open），字段类型/取值也要对。
    """
    if not os.path.exists(args.evidence):
        print("FAIL 证据文件不存在：%s" % args.evidence)
        return E_USAGE
    try:
        ev = load(args.evidence)
    except OSError as exc:
        print("FAIL 证据读取失败（I/O）：%s" % exc)
        return E_USAGE
    except Exception as exc:                      # noqa: BLE001 - 内容坏了就是坏证据
        print("FAIL 证据不是合法 JSON：%s" % exc)
        return E_USAGE
    if not isinstance(ev, dict):
        print("FAIL 证据不是 JSON 对象")
        return E_USAGE
    if ev.get("scope") == "ci" or ev.get("schema") == CI_SCHEMA:
        print("FAIL CI 证据不得用于 Feature 验收（scope=ci，只作 CI 运行证据）：%s" % args.evidence)
        return E_USAGE
    if "candidate" not in ev:
        print("LEGACY %s：无 candidate 字段（历史证据，按 historical_legacy 处理，不回填）"
              % args.evidence)
        return E_OK

    cand = ev.get("candidate")
    if not isinstance(cand, dict) or not cand:
        print("FAIL candidate 键存在但为空或不是对象（不是旧格式，禁止回落豁免）")
        return E_USAGE

    problems = []
    missing = [k for k in REQUIRED_EVIDENCE_KEYS if k not in ev]
    if missing:
        problems.append("证据缺少必填字段（缺键不等于免检）：%s" % ", ".join(missing))
    if "schema" in ev and ev["schema"] != EXPECTED_SCHEMA:
        problems.append("schema=%r 不是 %s" % (ev["schema"], EXPECTED_SCHEMA))

    problems.extend(candidate_problems(cand))
    if git("cat-file", "-e", str(cand.get("commit")) + "^{commit}", check=False)[0] != 0:
        problems.append("candidate.commit 不在本仓库历史里：%s" % cand.get("commit"))
    else:
        real_tree = git("rev-parse", str(cand["commit"]) + "^{tree}")[1]
        if real_tree != cand.get("tree"):
            problems.append("candidate.tree 与该提交的实际树不一致：%s ≠ %s"
                            % (cand.get("tree"), real_tree))
        if git("merge-base", "--is-ancestor", str(cand["commit"]), "HEAD", check=False)[0] != 0:
            problems.append("candidate.commit 不是当前 HEAD 的祖先：%s" % cand["commit"])

    feature = ev.get("feature")
    if isinstance(feature, str) and _FEATURE_ID.match(feature):
        task_path = _task_path(feature)
        if not os.path.exists(task_path):
            problems.append("feature 的任务文件不存在：%s（不存在的 Feature 不得跳过校验）"
                            % os.path.relpath(task_path, ROOT).replace("\\", "/"))
        else:
            want = (load(task_path) or {}).get("contract_version")
            if not want:
                problems.append("任务文件未登记 contract_version：%s"
                                % os.path.relpath(task_path, ROOT).replace("\\", "/"))
            elif cand.get("contract_version") != want:
                problems.append("candidate.contract_version=%s 与合同 %s 不一致"
                                % (cand.get("contract_version"), want))

    problems.extend(evidence_shape_problems(ev, args.evidence))

    if "content_changed_during_run" in ev and ev["content_changed_during_run"] is not False:
        problems.append("运行期间内容指纹发生变化（content_changed_during_run=%r）"
                        % (ev["content_changed_during_run"],))
    for key in ("import_exit", "all_exit", "compat_exit", "gate_exit"):
        if key in ev:
            val = ev[key]
            if isinstance(val, bool) or not isinstance(val, int) or val != 0:
                problems.append("%s=%r 非零或非整数" % (key, val))
    if ("content_digest_before" in ev and "content_digest_after" in ev
            and ev["content_digest_before"] != ev["content_digest_after"]):
        problems.append("content_digest_before ≠ content_digest_after")
    if "guard" in ev:
        guard = ev["guard"]
        if not isinstance(guard, dict):
            problems.append("guard 不是对象")
        else:
            if guard.get("exit") != 0:
                problems.append("guard.exit=%r 非零" % (guard.get("exit"),))
            if guard.get("verdict") != "ok":
                problems.append("guard.verdict=%r 不是 ok" % (guard.get("verdict"),))
    if "summary_lines" in ev:
        sl = ev["summary_lines"]
        ok = isinstance(sl, dict) and all(
            isinstance(sl.get(suite), list) and sl.get(suite)
            and all(isinstance(x, str) for x in sl.get(suite))
            for suite in ("all", "compat"))
        if not ok:
            problems.append("summary_lines 必须是 {all:[…], compat:[…]} 且两套均非空")
    if cand.get("dirty"):
        problems.append("候选有未提交改动 %d 项，证据所绑提交不等于被测内容：%s"
                        % (len(cand["dirty"]), ", ".join(cand["dirty"][:5])))

    if problems:
        print("FAIL %s" % "；".join(problems))
        return E_USAGE
    print("OK candidate=%s tree=%s contract=%s"
          % (cand["commit"][:12], cand["tree"][:12], cand["contract_version"]))
    return E_OK


def carriers_for(feature):
    """按 policy 的分类载体决定要跑哪些套件；未声明 acceptance_profile 的按 game_framework。"""
    pol = policy()
    profs = (pol.get("feature_gate") or {}).get("profiles") or {}
    base = profs.get("game_framework") or {}
    carriers = list(base.get("carriers") or ["all"])
    path = _task_path(feature) if isinstance(feature, str) else None
    if path and os.path.exists(path):
        task = load(path)
        name = (task or {}).get("acceptance_profile") if isinstance(task, dict) else None
        if name:
            chosen = profs.get(name)
            if isinstance(chosen, dict):
                carriers = list(chosen.get("carriers") or carriers)
    out = ["all", "compat"]
    for c in carriers:
        if c not in out:
            out.append(c)
    return out


def gov_metric(text, key):
    """读 run_gov.py 的 `[gov] <KEY> <n>` 单值行；读不到返回 None（不猜）。"""
    tag = "[gov] %s " % key.upper()
    val = None
    for line in text.splitlines():
        i = line.find(tag)
        if i >= 0:
            try:
                val = int(line[i + len(tag):].split()[0])
            except (IndexError, ValueError):
                val = None
    return val


def carrier_metrics(text):
    """载体指标：gov 的用例数/断言操作数/模块数。用例数是增长指标，断言数只用于防拆分。"""
    return {"gov": {
        "cases": gov_metric(text, "cases"),
        "assert_ops": gov_metric(text, "asserts"),
        "exec_assert_ops": gov_metric(text, "execasserts"),
        "modules": len([l for l in text.splitlines() if l.strip().startswith("[gov] MODULE ")]),
    }}


def cmd_produce(args):
    """产出证据。feature/run_id 先过格式关：拼路径之前就要保证落在 docs/evidence/gates 下。"""
    if getattr(args, "scope", "feature") == "ci":
        return produce_ci(args)
    feature = args.feature
    if not isinstance(feature, str) or not _FEATURE_ID.match(feature):
        sys.stderr.write("FAIL feature 必须是 F### 形态的编号：%r\n" % (feature,))
        return E_USAGE
    if not os.path.exists(_task_path(feature)):
        sys.stderr.write("FAIL feature 的任务文件不存在，不得为不存在的 Feature 产证据：%s\n"
                         % os.path.relpath(_task_path(feature), ROOT).replace("\\", "/"))
        return E_USAGE
    if not isinstance(args.run_id, str) or not _RUN_ID.match(args.run_id) \
            or args.run_id in (".", ".."):
        sys.stderr.write("FAIL run_id 只允许字母数字与 ._- ：%r\n" % (args.run_id,))
        return E_USAGE

    pol = policy()
    run_id = args.run_id
    out_dir = os.path.join(GATES, feature, run_id)
    ev_path = os.path.join(out_dir, "evidence.json")
    rel_ev = os.path.relpath(ev_path, ROOT).replace("\\", "/")

    # 合同 §5/§10：无授权的 --force 一律拒绝（DENIED(FORCE_DENIED) 是子码，不加第 20 个逻辑码）。
    # 运维通道是否开放由 OI-31 裁决；未裁决前不得用 --force 覆盖既有证据。
    if args.force:
        sys.stderr.write("DENIED(FORCE_DENIED) 禁止用 --force 覆盖既有证据：%s"
                         "（运维通道 OI-31 未裁决，未获独立授权前不得启用）\n" % rel_ev)
        return E_DUP

    # 合同 §1/§9：同一 run_id 重放幂等——返回既有记录，不重跑门禁、不重写证据。
    # 既有证据必须先自证通过（复用 check 的同一套判据），否则既不覆盖也不放行。
    if os.path.exists(ev_path):
        try:
            old = load(ev_path)
        except Exception as exc:                  # noqa: BLE001 - 读不动就是坏证据
            sys.stderr.write("FAIL 既有证据不可读，不得静默覆盖：%s（%s）\n" % (rel_ev, exc))
            return E_USAGE
        if not isinstance(old, dict) or old.get("run_id") != run_id or old.get("feature") != feature:
            sys.stderr.write("FAIL 既有证据的 run_id/feature 与请求不符，不得静默覆盖：%s\n" % rel_ev)
            return E_USAGE
        gate_rc = cmd_check(argparse.Namespace(evidence=ev_path))
        if gate_rc != E_OK:
            sys.stderr.write("FAIL 既有证据未通过校验，重放不覆盖也不放行：%s\n" % rel_ev)
            return E_USAGE
        print("IDEMPOTENT %s" % rel_ev)
        for suite in ("all", "compat", "gov"):
            for line in (old.get("summary_lines") or {}).get(suite) or []:
                print(line)
        return E_OK

    cand = candidate_state(feature)
    bad = candidate_problems(cand)
    if bad:
        sys.stderr.write("FAIL 候选字段不可用，证据无法为候选作证：%s\n" % "；".join(bad))
        return E_USAGE
    before = content_digest()
    g = guard_state()
    need = carriers_for(feature)
    try:
        rc, text, combined = run_gate(out_dir, need)
        suites = suite_records(text, need)
        gates = gates_record(suites, unattributed_count(text))
        delta = delta_record(suites, gates, baseline_record())
        after = content_digest()
        split_logs(text, out_dir)
    except OSError as exc:
        sys.stderr.write("FAIL 证据目录不可写，无法保存原始日志与证据：%s\n" % exc)
        sys.exit(E_WRITE)

    ev = {
        "schema": SCHEMA,
        "feature": feature,
        "run_id": run_id,
        "runner": "independent",
        "runner_id": args.runner_id,
        "at": now(),
        "candidate": cand,
        "content_digest_before": before,
        "content_digest_after": after,
        "candidate_content_digest": before,
        "content_changed_during_run": before != after,
        "gate_exit": rc,
        "import_exit": step_exit(text, "import"),
        "all_exit": step_exit(text, "all"),
        "compat_exit": step_exit(text, "compat"),
        "gov_exit": step_exit(text, "gov") if "gov" in need else None,
        "summary_lines": {k: summaries(text, k) for k in need},
        "carrier_metrics": carrier_metrics(text) if "gov" in need else None,
        "suites": suites,
        "gates": gates,
        "test_ids_delta": delta,
        "policy_version": pol.get("rule_version"),
        "checker_version": CHECKER_VERSION,
        "engine": engine_version(),
        "commands": ["bash tools/gate.sh " + " ".join(need)],
        "log_dir": os.path.relpath(out_dir, ROOT).replace("\\", "/"),
        "log_paths": [os.path.relpath(p, ROOT).replace("\\", "/")
                      for p in ([combined] + [os.path.join(out_dir, "%s.log" % k)
                                              for k in ("import",) + tuple(need)])],
        "guard": g,
        "task_auth": _task_auth(feature),
    }

    # 证据必须真的写下去，否则不算通过
    try:
        save_atomic(ev_path, ev)
        assert os.path.exists(ev_path) and os.path.getsize(ev_path) > 0
    except Exception as exc:  # noqa: BLE001 - 落盘失败一律禁止验收
        sys.stderr.write("FAIL 证据落盘失败：%s\n" % exc)
        sys.exit(E_WRITE)

    if head_state()["commit"] != cand["commit"] or head_state()["tree"] != cand["tree"]:
        sys.stderr.write("FAIL 运行期间 HEAD 发生变化，证据绑定的候选已不是当前候选\n")
        sys.exit(E_DRIFT)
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


# --- CI 证据域（produce --scope ci）----------------------------------------------------
# 为什么单独一个域：CI 跑在任意提交上，没有 Feature 任务合同、没有候选绑定、也不该参与
# baseline 漂移判定；把 CI 结果硬塞进 Feature 证据只会让两套语义互相污染。因此这里只绑定
# 「提交 + 运行号 + 引擎 + 测试结果」，落在 docs/evidence/ci/<run_id>/ 下，且 check 一律拒收
# （见 cmd_check），确保它不可能被 Feature 状态机当作正式 accept 依据。


def _ci_target(args):
    """CI 证据的绑定目标：提交（--commit > GITHUB_SHA > HEAD）与运行号（--run-id > GITHUB_RUN_ID）。"""
    raw = getattr(args, "commit", None) or os.environ.get("GITHUB_SHA") or git("rev-parse", "HEAD")[1]
    if not (isinstance(raw, str) and _HEX40.match(raw)):
        return None, None, "commit 必须是 40 位提交号（--commit / GITHUB_SHA / HEAD）：%r" % (raw,)
    if git("cat-file", "-e", raw + "^{commit}", check=False)[0] != 0:
        return None, None, "commit 不在本仓库历史里：%s" % raw
    run_id = getattr(args, "run_id", None)
    if not run_id:
        # 只有从环境推断时才拼 attempt，避免 --run-id 里已经带了 attempt 又被追加一次
        run_id = os.environ.get("GITHUB_RUN_ID")
        attempt = os.environ.get("GITHUB_RUN_ATTEMPT")
        if run_id and attempt:
            run_id = "%s-%s" % (run_id, attempt)
    if not run_id:
        run_id = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    if not (isinstance(run_id, str) and _RUN_ID.match(run_id)) or run_id in (".", ".."):
        return None, None, "run_id 只允许字母数字与 ._- ：%r" % (run_id,)
    return raw, run_id, None


def _ci_workflow(commit=None):
    """CI 运行身份快照（GitHub Actions 环境变量的只读副本）。

    `sha` 优先取 GITHUB_SHA；没有时退回被绑定的 commit（两者必须一致，见 ci_shape_problems）。
    其余字段缺失则 produce_ci 直接拒绝——CI 证据必须能自证来自哪一次运行。
    """
    env = os.environ
    return {"repository": env.get("GITHUB_REPOSITORY"), "workflow": env.get("GITHUB_WORKFLOW"),
            "run_id": env.get("GITHUB_RUN_ID"), "run_attempt": env.get("GITHUB_RUN_ATTEMPT"),
            "job": env.get("GITHUB_JOB"), "ref": env.get("GITHUB_REF"),
            "sha": env.get("GITHUB_SHA") or commit}


def produce_ci(args):
    """产出 CI 证据：复用同一套门禁执行与日志归档，但不写 candidate/task_auth/基线漂移。"""
    if getattr(args, "feature", None):
        sys.stderr.write("FAIL --scope ci 不接受 --feature：CI 证据不属于任何 Feature（%r）\n"
                         % (args.feature,))
        return E_USAGE
    if getattr(args, "force", False):
        sys.stderr.write("DENIED(FORCE_DENIED) 禁止用 --force 覆盖既有 CI 证据（运维通道 OI-31 未裁决）\n")
        return E_DUP
    commit, run_id, err = _ci_target(args)
    if err:
        sys.stderr.write("FAIL %s\n" % err)
        return E_USAGE

    out_dir = os.path.join(CI_DIR, run_id)
    ev_path = os.path.join(out_dir, "evidence.json")
    rel_ev = os.path.relpath(ev_path, ROOT).replace("\\", "/")

    if os.path.exists(ev_path):
        # 幂等早退在这里是漏洞：CI 在 produce 之前就跑测试，任何能写仓的步骤都可以先塞一份
        # 自洽证据进来，produce 直接打印 IDEMPOTENT 而不跑门禁 → 门禁一次没跑，CI 也是绿的。
        # run_id 里已含 attempt，正常 CI 不会重复；要重跑就换新的 run_id。
        sys.stderr.write("FAIL 该 run_id 已有 CI 证据，拒绝重放（重放不跑门禁，会让空转也判绿）：%s\n"
                         % rel_ev)
        return E_DUP

    wf = _ci_workflow(commit)
    missing = [k for k in ("repository", "workflow", "run_id", "run_attempt", "sha") if not wf.get(k)]
    if missing:
        sys.stderr.write("FAIL CI 证据必须来自 CI 运行环境，缺 GITHUB_%s：本地产物不得冒充 CI 证据\n"
                         % "/".join(k.upper() for k in missing))
        return E_USAGE

    pol = policy()
    tree = git("rev-parse", commit + "^{tree}")[1]
    before = content_digest()
    dirty_before = _dirty_paths(_CI_DIRTY_ALLOW, tracked_only=True)
    g = guard_state()
    need = ("all", "compat")
    try:
        rc, text, combined = run_gate(out_dir, need)
        suites = suite_records(text, need)
        gates = gates_record(suites, unattributed_count(text))
        after = content_digest()
        split_logs(text, out_dir)
    except OSError as exc:
        sys.stderr.write("FAIL 证据目录不可写，无法保存原始日志与证据：%s\n" % exc)
        sys.exit(E_WRITE)

    head = head_state()
    dirty_after = _dirty_paths(_CI_DIRTY_ALLOW, tracked_only=True)

    # 判定在前、落盘在后：任何一项不过，证据都要显式带 ok=false，避免「跑失败但留下自洽证据」
    # 被 check-ci 当成通过凭据（证据可以留作诊断，但不得自证为通过）。
    failures = []
    if not (isinstance(wf.get("sha"), str) and _HEX40.match(wf.get("sha") or "")) or wf.get("sha") != commit:
        # 运行身份自证：GITHUB_SHA 与 --commit 不一致时，这次运行描述的不是这个提交。
        # 不提前 return——要留 ok=false 的诊断证据，但绝不允许它被当成通过凭据。
        failures.append(("WORKFLOW", "workflow.sha 与提交不符（%r ≠ %s）：证据不能自证来自这次运行"
                         % (wf.get("sha"), commit)))
    if head["commit"] != commit:
        failures.append(("HEAD", "绑定的提交不是当前 HEAD（%s ≠ %s）" % (commit[:12], head["commit"][:12])))
    if before != after:
        failures.append(("CONTENT", "测试期间内容发生变化（%s → %s）" % (before[:12], after[:12])))
    if dirty_before or dirty_after:
        both = list(dict.fromkeys(dirty_before + dirty_after))
        failures.append(("DIRTY", "工作区有未提交改动（%d 个），证据所绑提交不是被测内容：%s"
                         % (len(both), ", ".join(both[:5]))))
    if g["verdict"] != "ok":
        failures.append(("GUARD", "guard 未通过：%s" % g["detail"]))
    if rc != 0:
        failures.append(("GATE", "门禁退出码 %d" % rc))

    ev = {
        "schema": CI_SCHEMA,
        "scope": "ci",
        "commit": commit,
        "tree": tree,
        "run_id": run_id,
        "runner": "ci",
        "runner_id": args.runner_id,
        "at": now(),
        "workflow": wf,
        "head": {"commit": head["commit"], "tree": head["tree"]},
        "worktree_dirty": {"before": dirty_before, "after": dirty_after},
        "ok": not failures,
        "failures": [{"code": c, "detail": d} for c, d in failures],
        "gate_exit": rc,
        "import_exit": step_exit(text, "import"),
        "all_exit": step_exit(text, "all"),
        "compat_exit": step_exit(text, "compat"),
        "summary_lines": {k: summaries(text, k) for k in need},
        "suites": suites,
        "gates": gates,
        "content_digest_before": before,
        "content_digest_after": after,
        "content_changed_during_run": before != after,
        "policy_version": pol.get("rule_version"),
        "checker_version": CHECKER_VERSION,
        "engine": engine_version(),
        "commands": ["bash tools/gate.sh " + " ".join(need)],
        "log_dir": os.path.relpath(out_dir, ROOT).replace("\\", "/"),
        "log_paths": [os.path.relpath(x, ROOT).replace("\\", "/")
                      for x in [combined] + [os.path.join(out_dir, "%s.log" % k) for k in need]],
        "guard": g,
    }
    try:
        save_atomic(ev_path, ev)
        assert os.path.exists(ev_path) and os.path.getsize(ev_path) > 0
    except Exception as exc:                      # noqa: BLE001 - 落盘失败一律不算通过
        sys.stderr.write("FAIL CI 证据落盘失败：%s\n" % exc)
        sys.exit(E_WRITE)

    if failures:
        for _code, detail in failures:
            sys.stderr.write("FAIL %s（证据已落盘并标 ok=false，只作诊断，不构成通过）\n" % detail)
        return {"HEAD": E_DRIFT, "CONTENT": E_DRIFT, "DIRTY": E_DRIFT, "WORKFLOW": E_DRIFT,
                "GUARD": E_GUARD, "GATE": E_GATE}[failures[0][0]]

    print("CI-EVIDENCE %s" % rel_ev)
    for suite in need:
        for line in ev["summary_lines"][suite]:
            print(line)
    return E_OK


def ci_shape_problems(ev, evidence_path):
    """CI 证据形状判据：与 Feature 证据同源同构，但不含任何 Feature 绑定项。"""
    problems = []
    abs_p = os.path.abspath(evidence_path)
    ci_root = os.path.abspath(CI_DIR)
    if not abs_p.startswith(ci_root + os.sep):
        problems.append("CI 证据必须落在 docs/evidence/ci 下：%s" % evidence_path)
    run_dir = os.path.basename(os.path.dirname(abs_p))
    for key in ("feature", "candidate", "task_auth", "test_ids_delta"):
        if key in ev:
            problems.append("CI 证据不得携带 %s（只能绑定提交/运行，不得绑定 Feature 候选）" % key)
    if ev.get("schema") != CI_SCHEMA:
        problems.append("schema=%r 不是 %s" % (ev.get("schema"), CI_SCHEMA))
    if ev.get("scope") != "ci":
        problems.append("scope=%r 不是 ci" % (ev.get("scope"),))
    commit = ev.get("commit")
    if not (isinstance(commit, str) and _HEX40.match(commit)):
        problems.append("commit 不是 40 位提交号：%r" % (commit,))
    elif git("cat-file", "-e", commit + "^{commit}", check=False)[0] != 0:
        problems.append("commit 不在本仓库历史里：%s" % commit)
    else:
        real = git("rev-parse", commit + "^{tree}")[1]
        if ev.get("tree") != real:
            problems.append("tree 与该提交的实际树不一致：%s ≠ %s" % (ev.get("tree"), real))
    run_id = ev.get("run_id")
    if not (isinstance(run_id, str) and _RUN_ID.match(run_id)) or run_id in (".", ".."):
        problems.append("run_id 非法：%r" % (run_id,))
    elif run_dir != run_id:
        problems.append("run_id=%r 与所在目录 %r 不一致" % (run_id, run_dir))
    at = ev.get("at")
    if not (isinstance(at, str) and _AT_UTC.match(at)):
        problems.append("at 不是 UTC 秒级时刻：%r" % (at,))
    eng = ev.get("engine")
    if not (isinstance(eng, str) and _ENGINE.match(eng)):
        problems.append("engine 不是版本串：%r" % (eng,))
    if ev.get("policy_version") != (policy() or {}).get("rule_version"):
        problems.append("policy_version=%r 与当前 policy 不一致" % (ev.get("policy_version"),))
    if ev.get("checker_version") != CHECKER_VERSION:
        problems.append("checker_version=%r 不是 %s" % (ev.get("checker_version"), CHECKER_VERSION))
    for key in ("content_digest_before", "content_digest_after"):
        if not (isinstance(ev.get(key), str) and _HEX64.match(ev[key])):
            problems.append("%s 不是 64 位小写十六进制串：%r" % (key, ev.get(key)))
    if ev.get("content_digest_before") != ev.get("content_digest_after"):
        problems.append("content_digest_before ≠ content_digest_after")
    if ev.get("content_changed_during_run") is not False:
        problems.append("content_changed_during_run=%r 必须为 false"
                        % (ev.get("content_changed_during_run"),))
    for key in ("import_exit", "all_exit", "compat_exit", "gate_exit"):
        val = ev.get(key)
        if isinstance(val, bool) or not isinstance(val, int) or val != 0:
            problems.append("%s=%r 非零或非整数" % (key, val))
    suites = ev.get("suites")
    if not isinstance(suites, list) or not suites:
        problems.append("suites 必须是非空数组")
        suites = []
    else:
        problems.extend(suite_problems(suites))
    names = [r.get("name") for r in suites if isinstance(r, dict)]
    for need_name in ("all", "compat"):
        if need_name not in names:
            problems.append("CI 证据缺 %s 套件（CI 必跑 all + compat）" % need_name)
    gates = ev.get("gates")
    if not isinstance(gates, dict):
        problems.append("gates 必须是对象")
    else:
        problems.extend(gates_problems(gates, suites))
    guard = ev.get("guard")
    if not isinstance(guard, dict):
        problems.append("guard 不是对象")
    else:
        if guard.get("exit") != 0:
            problems.append("guard.exit=%r 非零" % (guard.get("exit"),))
        if guard.get("verdict") != "ok":
            problems.append("guard.verdict=%r 不是 ok" % (guard.get("verdict"),))
        got = guard.get("manifest_sha256")
        if not (isinstance(got, str) and _HEX64.match(got)):
            problems.append("guard.manifest_sha256 缺失或非 64 位十六进制串")
        else:
            cur = (load(TRUSTED, {}) or {}).get("manifest_sha256")
            if cur and got != cur:
                problems.append("guard.manifest_sha256 与当前封印不一致（证据来自别的封印）")
    if ev.get("ok") is not True:
        problems.append("ok=%r 不是 true（该次运行未通过，证据只作诊断，不得作为通过凭据）" % (ev.get("ok"),))
    if ev.get("failures") != []:
        problems.append("failures 必须为空数组：%r" % (ev.get("failures"),))
    head = ev.get("head")
    if not isinstance(head, dict) or head.get("commit") != commit:
        problems.append("head.commit 与 commit 不一致或缺失：%r"
                        % ((head or {}).get("commit") if isinstance(head, dict) else head,))
    if not isinstance(head, dict) or head.get("tree") != ev.get("tree"):
        problems.append("head.tree 与 tree 不一致或缺失：%r ≠ %r"
                        % ((head or {}).get("tree") if isinstance(head, dict) else head, ev.get("tree")))
    wd = ev.get("worktree_dirty")
    if not isinstance(wd, dict) or wd.get("before") != [] or wd.get("after") != []:
        problems.append("worktree_dirty 必须 {before:[], after:[]}（脏工作区的结果不得记在某提交名下）：%r" % (wd,))
    wf = ev.get("workflow")
    if not isinstance(wf, dict):
        problems.append("workflow 必须是对象（CI 证据必须自证来自哪次运行）")
    else:
        for key in ("repository", "workflow", "run_id", "run_attempt", "sha"):
            if not (isinstance(wf.get(key), str) and wf.get(key)):
                problems.append("workflow.%s 缺失（CI 证据必须绑定真实运行）" % key)
        sha = wf.get("sha")
        if not (isinstance(sha, str) and _HEX40.match(sha)):
            problems.append("workflow.sha 不是 40 位提交号：%r（缺这一项校验就等于没有绑定来源）" % (sha,))
        elif sha != commit:
            problems.append("workflow.sha 与 commit 不一致：%s ≠ %s" % (sha, commit))
    log_dir = ev.get("log_dir")
    want_dir = "docs/evidence/ci/%s" % run_dir
    if log_dir != want_dir:
        problems.append("log_dir=%r 与证据所在目录 %r 不一致" % (log_dir, want_dir))
    lp = ev.get("log_paths")
    if not isinstance(lp, list) or not lp:
        problems.append("log_paths 必须是非空数组")
    else:
        for item in lp:
            if not isinstance(item, str) or ".." in item.split("/") or not item.startswith(want_dir + "/"):
                problems.append("log_path 越出本次运行目录：%r" % (item,))
            elif not os.path.exists(os.path.join(ROOT, item)):
                problems.append("log_path 指向的文件不存在：%r" % (item,))
    floors = (policy() or {}).get("governance_gate") or {}
    for name in ("all", "compat"):
        rec = next((r for r in suites if isinstance(r, dict) and r.get("name") == name), None)
        if rec is not None and rec.get("result") != "pass":
            problems.append("%s 套件 result=%r 不是 pass" % (name, rec.get("result")))
        sl_map = ev.get("summary_lines")
        line = ((sl_map if isinstance(sl_map, dict) else {}).get(name) or [""])[0]
        m = re.search(r"pass=(\d+) fail=(\d+) skip=(\d+)", line or "")
        if not m:
            problems.append("%s SUMMARY 行无法解析：%r" % (name, line))
            continue
        p_cnt, f_cnt, s_cnt = (int(x) for x in m.groups())
        if f_cnt or s_cnt:
            problems.append("%s SUMMARY 有失败或跳过：fail=%d skip=%d" % (name, f_cnt, s_cnt))
        if rec is not None and isinstance(rec.get("assertions"), int) and p_cnt != rec["assertions"]:
            problems.append("%s SUMMARY 通过数 %d 与套件断言数 %d 不符（摘要与明细必须自洽）"
                            % (name, p_cnt, rec["assertions"]))
        floor = floors.get("min_%s" % name)
        if isinstance(floor, int) and p_cnt < floor:
            problems.append("%s 通过数 %d 低于 policy 下限 %d（测试不得静默缩水）" % (name, p_cnt, floor))
    sl = ev.get("summary_lines")
    ok = isinstance(sl, dict) and all(
        isinstance(sl.get(k), list) and sl.get(k) for k in ("all", "compat"))
    if not ok:
        problems.append("summary_lines 必须是 {all:[…], compat:[…]} 且两套均非空")
    return problems


def cmd_check_ci(args):
    """校验 CI 证据：只认 CI 域；任何 Feature 绑定字段出现即无效。"""
    if not os.path.exists(args.evidence):
        print("FAIL 证据文件不存在：%s" % args.evidence)
        return E_USAGE
    try:
        ev = load(args.evidence)
    except Exception as exc:                      # noqa: BLE001 - 坏内容就是坏证据
        print("FAIL 证据不是合法 JSON：%s" % exc)
        return E_USAGE
    if not isinstance(ev, dict):
        print("FAIL 证据不是 JSON 对象")
        return E_USAGE
    problems = ci_shape_problems(ev, args.evidence)
    if problems:
        print("FAIL %s" % "；".join(problems))
        return E_USAGE
    print("OK ci commit=%s run=%s engine=%s" % (ev["commit"][:12], ev["run_id"], ev["engine"]))
    return E_OK


def _task_auth(feature):
    p = os.path.join(ROOT, "docs", "evidence", "guard", "%s-auth.json" % feature)
    d = load(p) or {}
    return {"path": os.path.relpath(p, ROOT).replace("\\", "/") if os.path.exists(p) else None,
            "base_commit": d.get("base_commit"),
            "spec_digest": d.get("spec_digest"),
            "guard_manifest_sha256": d.get("guard_manifest_sha256")}


def _query_summary(ev, rel_path):
    """只读摘要：只取证据里已记录的事实，不做判定、不写文件。"""
    delta = ev.get("test_ids_delta") or {}
    return {
        "feature": ev.get("feature"),
        "run_id": ev.get("run_id"),
        "evidence": rel_path,
        "candidate": ev.get("candidate"),
        "gate_exit": ev.get("gate_exit"),
        "all_exit": ev.get("all_exit"),
        "compat_exit": ev.get("compat_exit"),
        "summary_lines": ev.get("summary_lines"),
        "suites": [{"name": s.get("name"), "result": s.get("result"),
                    "assertions": s.get("assertions"), "ids_count": s.get("ids_count")}
                   for s in (ev.get("suites") or []) if isinstance(s, dict)],
        "test_ids_delta": {"status": delta.get("status"),
                           "drift_reconcile": delta.get("drift_reconcile")},
    }


def cmd_query(args):
    """只读查询（合同 §1/§6/§7）：只读 evidence.json 并打印摘要，绝不建目录、不写文件、不跑门禁。

    校验不是本接口的职责（那是 `check`）。查询只说「记录里写了什么」。
    """
    feature = args.feature
    if not isinstance(feature, str) or not _FEATURE_ID.match(feature):
        sys.stderr.write("FAIL feature 必须是 F### 形态的编号：%r\n" % (feature,))
        return E_USAGE
    if args.run_id is not None:
        if (not isinstance(args.run_id, str) or not _RUN_ID.match(args.run_id)
                or args.run_id in (".", "..")):
            sys.stderr.write("FAIL run_id 只允许字母数字与 ._- ：%r\n" % (args.run_id,))
            return E_USAGE

    base = os.path.join(GATES, feature)
    if args.run_id:
        paths = [os.path.join(base, args.run_id, "evidence.json")]
    else:
        paths = []
        if os.path.isdir(base):
            for name in sorted(os.listdir(base)):
                p = os.path.join(base, name, "evidence.json")
                if os.path.exists(p):
                    paths.append(p)
    paths = [p for p in paths if os.path.exists(p)]
    if not paths:
        sys.stderr.write("FAIL 没有可查的 run：feature=%s run_id=%r\n"
                         % (feature, args.run_id))
        return E_USAGE

    out = []
    for p in paths:
        try:
            ev = load(p)
        except Exception as exc:                  # noqa: BLE001 - 坏证据照实报
            sys.stderr.write("FAIL 证据不可读：%s（%s）\n"
                             % (os.path.relpath(p, ROOT).replace("\\", "/"), exc))
            return E_USAGE
        if not isinstance(ev, dict):
            sys.stderr.write("FAIL 证据不是 JSON 对象：%s\n"
                             % os.path.relpath(p, ROOT).replace("\\", "/"))
            return E_USAGE
        out.append(_query_summary(ev, os.path.relpath(p, ROOT).replace("\\", "/")))

    print(json.dumps(out[0] if args.run_id else out, ensure_ascii=False, indent=2, sort_keys=True))
    return E_OK


def cmd_compare(args):
    a = load(args.local)
    b = load(args.ci)
    if not a or not b:
        sys.stderr.write("FAIL 读不到证据文件\n")
        return E_USAGE
    a_ci, b_ci = a.get("scope") == "ci", b.get("scope") == "ci"
    if a_ci != b_ci:
        print("FAIL CI 证据与 Feature 证据不可比（两个域，字段结构不同：%s vs %s）"
              % ("ci" if a_ci else "feature", "ci" if b_ci else "feature"))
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


# ---------------------------------------------------------------- B-L06 预算链与 journal_sha256
# 来源：GI-04 V1.3 §4.1/§4.2（journal_sha256 定义与 verified 重算）、§7.2 D8、§8.3（事件模型
# 与成对校验）、NT-33。断链/重算不一致一律 DRIFT（E_DRIFT），只读校验、不自动修复。
BUDGETS_REL = os.path.join("docs", "evidence", "budgets")
TX_REL = os.path.join("docs", "evidence", "audit", "tx")
EVENT_TYPES = (
    "claim_issued", "claim_void", "execution_started", "execution_reverted",
    "failure_effective", "failure_env", "blocked", "released", "absorbed",
)
REVERT_IDEMPOTENCY = ("env", "env:unreported")


def genesis_hash():
    return "sha256:" + ("0" * 64)


def canonical_json(obj):
    """规范序列化：按键排序、UTF-8、无多余空白（§4.1）。"""
    return json.dumps(obj, sort_keys=True, ensure_ascii=False, separators=(",", ":"))


def _hex_digest(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def event_payload(ev):
    return dict((k, v) for k, v in ev.items() if k != "hash")


def event_hash(ev):
    return "sha256:" + _hex_digest(canonical_json(event_payload(ev)))


def prepared_entry_hash(entry):
    """journal_sha256：对 prepared 首条记录（tx_id/intent/before/plan）规范化后取 sha256。

    只覆盖这四个键，因此后续 staged/committing/verified/finalized 的追加不会改变该值。
    """
    payload = dict((k, (entry or {}).get(k)) for k in ("tx_id", "intent", "before", "plan"))
    return _hex_digest(canonical_json(payload))


def budget_path(account):
    return os.path.join(BUDGETS_REL, "%s.jsonl" % account)


def load_budget(account):
    path = budget_path(account)
    events, problems = [], []
    if not os.path.exists(path):
        return events, problems
    with io.open(path, encoding="utf-8") as fh:
        for lineno, line in enumerate(fh, 1):
            line = line.strip()
            if not line:
                continue
            try:
                ev = json.loads(line)
            except ValueError:
                problems.append("第 %d 行不是合法 JSON（预算流被截断或损坏）" % lineno)
                continue
            if not isinstance(ev, dict):
                problems.append("第 %d 行不是对象" % lineno)
                continue
            events.append(ev)
    return events, problems


def verify_budget_chain(events):
    """链自校验：seq 连续、prev_hash 衔接、hash 重算一致；再做成对校验（§8.3）。"""
    problems = []
    prev = genesis_hash()
    for idx, ev in enumerate(events):
        seq = ev.get("seq")
        if seq != idx + 1:
            problems.append("第 %d 条 seq=%r，应为 %d（序列断裂）" % (idx + 1, seq, idx + 1))
        if ev.get("type") not in EVENT_TYPES:
            problems.append("seq=%r 的 type=%r 不在事件闭集内" % (seq, ev.get("type")))
        if ev.get("prev_hash") != prev:
            problems.append("seq=%r 的 prev_hash 与上一条 hash 不衔接（断链）" % (seq,))
        want = event_hash(ev)
        if ev.get("hash") != want:
            problems.append("seq=%r 的 hash 重算不一致（内容被改）" % (seq,))
        prev = ev.get("hash")
    problems.extend(verify_pairs(events))
    head = events[-1].get("hash") if events else genesis_hash()
    return problems, head


def verify_pairs(events):
    """成对校验：每个 execution_started(claim, attempt) 至多一条冲正，冲正不得无源。"""
    problems = []
    started, reverted = {}, {}
    for ev in events:
        key = (ev.get("claim_id"), ev.get("attempt_no"))
        if ev.get("type") == "execution_started":
            started[key] = started.get(key, 0) + 1
        elif ev.get("type") == "execution_reverted":
            kind = ev.get("idempotency") or ev.get("reason") or ""
            if kind not in REVERT_IDEMPOTENCY:
                problems.append("seq=%r 的冲正幂等键 %r 不在允许闭集 %s 内"
                                % (ev.get("seq"), kind, list(REVERT_IDEMPOTENCY)))
            reverted[key] = reverted.get(key, 0) + 1
    for key, n in sorted(reverted.items(), key=lambda kv: str(kv[0])):
        if n > 1:
            problems.append("claim=%r attempt=%r 出现 %d 次冲正（同一 attempt 至多一条）" % (key[0], key[1], n))
        if key not in started:
            problems.append("claim=%r attempt=%r 的冲正没有对应的 execution_started" % key)
    return problems


def budget_append(account, etype, claim_id=None, attempt_no=None, run_id="", executor="",
                  idempotency=None, at=None):
    if etype not in EVENT_TYPES:
        raise ValueError("type 必须是 %s 之一" % (EVENT_TYPES,))
    events, problems = load_budget(account)
    if problems:
        raise ValueError("预算流已损坏，拒绝追加：" + "；".join(problems))
    prev_problems, prev_head = verify_budget_chain(events)
    if prev_problems:
        raise ValueError("预算流自校验失败（DRIFT），拒绝追加：" + "；".join(prev_problems))
    ev = {"seq": len(events) + 1, "type": etype,
          "at": at or datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
          "attempt_id": ("at-%s-%s" % (claim_id, attempt_no)) if claim_id else None,
          "claim_id": claim_id, "attempt_no": attempt_no,
          "run_id": run_id, "executor": executor,
          "prev_hash": prev_head}
    if idempotency:
        ev["idempotency"] = idempotency
    ev["hash"] = event_hash(ev)
    os.makedirs(BUDGETS_REL, exist_ok=True)
    with io.open(budget_path(account), "a", encoding="utf-8", newline="\n") as fh:
        fh.write(canonical_json(ev) + "\n")
    return ev


def load_tx(tx_id):
    return load(os.path.join(TX_REL, "%s.json" % tx_id), None)


def local_journal_prepared(tx_id):
    """本地 L-a（.ul-tx/<tx_id>.jsonl）首条 prepared 记录；缺失返回 None。"""
    path = os.path.join(".ul-tx", "%s.jsonl" % tx_id)
    if not os.path.exists(path):
        return None
    with io.open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            try:
                doc = json.loads(line)
            except ValueError:
                return None
            if (doc.get("phase") or doc.get("stage")) == "prepared":
                return doc
    return None


def verify_tx(tx_id):
    """verified 重算：prepared 条目哈希 == L-b 的 journal_sha256（§4.2，NT-33）。"""
    report = {"tx_id": tx_id, "ok": False, "problems": [], "journal_sha256": None,
              "recomputed": None, "source": None}
    doc = load_tx(tx_id)
    if not doc:
        report["problems"].append("找不到 L-b 记录 %s/%s.json" % (TX_REL, tx_id))
        return report
    recorded = doc.get("journal_sha256")
    report["journal_sha256"] = recorded
    if not (isinstance(recorded, str) and _HEX64.match(recorded)):
        report["problems"].append("L-b 的 journal_sha256 不是 64 位十六进制串")
    prepared = local_journal_prepared(tx_id)
    if prepared is None and (doc or {}).get("journal_source") == "L-a":
        report["problems"].append("L-a 在核验前缺失：L-b 记录 source=L-a（NT-12 判 DRIFT）")
    if prepared is not None:
        recomputed = prepared_entry_hash(prepared)
        report["source"] = "L-a"
    else:
        recomputed = prepared_entry_hash(doc)
        report["source"] = "L-b"
    report["recomputed"] = recomputed
    if recorded != recomputed:
        report["problems"].append("重算的 prepared 条目哈希与 L-b 记录不一致（DRIFT）")
    report["chained_at"] = doc.get("chained_at")
    report["ok"] = not report["problems"]
    return report


def cmd_budget(args):
    account = args.account
    if args.append:
        try:
            ev = budget_append(account, args.append, claim_id=args.claim, attempt_no=args.attempt,
                               run_id=args.run_id or "", executor=args.executor or "",
                               idempotency=args.idempotency)
        except ValueError as exc:
            print("BUDGET append 拒绝：%s" % exc)
            return E_DRIFT
        print("BUDGET append OK seq=%s hash=%s" % (ev["seq"], ev["hash"]))
        return E_OK
    events, problems = load_budget(account)
    chain, head = verify_budget_chain(events)
    problems.extend(chain)
    if args.expect_head and args.expect_head != head:
        problems.append("head 与登记值不一致：登记 %s，实测 %s（本地日志被替换或截断）"
                        % (args.expect_head, head))
    if args.json:
        print(json.dumps({"account": account, "events": len(events), "head": head,
                          "problems": problems, "ok": not problems},
                         ensure_ascii=False, indent=2, sort_keys=True))
    else:
        print("BUDGET verify %s" % ("OK" if not problems else "FAIL"))
        print("  账户 %s" % account)
        print("  事件 %d 条，head=%s" % (len(events), head))
        for p in problems[:12]:
            print("  ! %s" % p)
    return E_OK if not problems else E_DRIFT


def cmd_tx(args):
    report = verify_tx(args.verify)
    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True))
    else:
        print("TX verify %s" % ("OK" if report["ok"] else "FAIL"))
        print("  tx %s" % report["tx_id"])
        print("  记录 %s / 重算 %s（来源 %s）"
              % (report["journal_sha256"], report["recomputed"], report["source"]))
        for p in report["problems"][:12]:
            print("  ! %s" % p)
    return E_OK if report["ok"] else E_DRIFT


# ---------------------------------------------------------------- B-L07 delivery_status
# 来源：GI-04 V1.3 §7.1 E1–E7、§7.2 D1–D9 与 P1/P2、§7.3 历史兼容（FIX-03）、§7.4 依赖释放；
# GI-03 §4.14。只读谓词求值：缺记录 → 该谓词 false（不推断）；历史条目 → not_applicable，
# 且 not_applicable 永不计为成立（NT-35/D7）。本 verb 不写任何文件。
DELIVERY_IDS = ("D1", "D2", "D3", "D4", "D5", "D6", "D7", "D8", "D9")
NA = "not_applicable"


def _ok(*args):
    """git 只问成功与否（不抛异常）。"""
    rc, _txt = git(*args, check=False)
    return rc == 0, _txt


def _pred(value, why, basis="observed"):
    return {"value": value, "why": why, "basis": basis}


def delivery_protocol_basis(entry, tx_doc):
    """protocol_basis 三分支（只读派生，不新增节点）。"""
    declared = (entry or {}).get("protocol_basis")
    if declared in ("new_protocol", "transitional", "historical_legacy"):
        return declared
    if (entry or {}).get("tx_id"):
        return "new_protocol" if tx_doc else "transitional"
    if (entry or {}).get("status") in ("done", "obsolete_done"):
        return "historical_legacy"
    return "new_protocol"


def _subject_of(commit):
    if not commit:
        return ""
    rc, txt = git("log", "-1", "--format=%s", commit, check=False)
    return (txt or "").strip() if rc == 0 else ""


def find_delivery_commit(tx_id):
    """在历史里找 tx_id 对应的正式交付提交（主题含 tx_id，且不是 candidate(...) 提交）。"""
    if not tx_id:
        return None
    rc, txt = git("log", "--format=%H%x09%s", check=False)
    if rc != 0:
        return None
    for line in (txt or "").splitlines():
        commit, _, subject = line.partition("\t")
        if tx_id in subject and not subject.startswith("candidate("):
            return commit.strip()
    return None


def git_fact_bundle(commit, path):
    """交付提交的存在性/祖先关系/树干净/是否含指定文件。"""
    facts = {"commit": commit, "exists": False, "is_ancestor": False,
             "contains_lb": False, "subject": _subject_of(commit)}
    if not commit:
        return facts
    ok, _ = _ok("rev-parse", "--verify", "--quiet", "%s^{commit}" % commit)
    facts["exists"] = ok
    if not ok:
        return facts
    anc, _ = _ok("merge-base", "--is-ancestor", commit, "HEAD")
    facts["is_ancestor"] = anc
    if path:
        rc, txt = git("ls-tree", "-r", "--name-only", commit, check=False)
        facts["contains_lb"] = rc == 0 and path.replace("\\", "/") in (txt or "").replace("\r", "").split("\n")
    head_c, _ = _ok("rev-parse", "--verify", "--quiet", "HEAD^{commit}")
    facts["head"] = head_c
    return facts


def _impl(entry):
    v = (entry or {}).get("implemented_by")
    if isinstance(v, str):
        return [v]
    return list(v or [])


INDEPENDENT_TRUE = ("true", "yes", "y", "1", "independent", "独立", "独立审查", "独立审查方")


def _is_true_flag(v):
    """显式真值判定：字符串 'false'/'no'/'self'/'0'/'' 与 0/None 均为假（P1-04）。"""
    if isinstance(v, bool):
        return v
    if isinstance(v, (int, float)):
        return v == 1
    if isinstance(v, str):
        return v.strip().lower() in INDEPENDENT_TRUE
    return False


def _independent(review, entry):
    rv = review or {}
    who = rv.get("reviewed_by") or ""
    low = who.strip().lower()
    own = {x.strip().lower() for x in _impl(entry)}
    if "independence" in rv:
        # P1-07：显式字段优先，'false'/'no'/False 不得被 runner 或名字前缀翻成独立
        runner_ok = _is_true_flag(rv.get("independence"))
    else:
        runner_ok = (rv.get("runner") == "independent" or low.startswith("independent"))
    self_declared = low in ("self", "implementer", "author") or "implementer" in low
    return bool(runner_ok and rv.get("verdict") == "pass"
                and who and who not in (entry or {}).get("implemented_by", [])
                and low not in own and not self_declared)


def _evidence_ok(ev, profile=None):
    """证据有效：门禁/导入/两套件退出码全为 0，且无 content_changed_during_run。

    gov 载体（`acceptance_profile == "gov_tooling"`）额外要求 `gov_exit == 0`；
    缺该键即判不成立（P1-03：此前 gov 门槛失败仍能算出成立）。
    """
    if not (ev and ev.get("schema")):
        return False, "无 evidence.json"
    exits = {"gate_exit": ev.get("gate_exit"), "import_exit": ev.get("import_exit"),
             "all_exit": ev.get("all_exit"), "compat_exit": ev.get("compat_exit")}
    # P1-06：载体由 profile 决定，不看「键是否存在」（真实产物里 gov_exit 键恒在，
    # 非 gov 载体为 None，按键存在判定会误杀）
    if (profile or ev.get("acceptance_profile")) == "gov_tooling":
        exits["gov_exit"] = ev.get("gov_exit")
    ok = all(v == 0 for v in exits.values())
    if ev.get("content_changed_during_run"):
        return False, "运行期间内容变化"
    return ok, "退出码 %s" % json.dumps(exits, sort_keys=True)


def evaluate_delivery(entry, contract, rec, ev, review, tx_doc, l_a, git_facts, children=None,
                      dirty=False, remote_receipt=None, digest_now=None):
    """D1–D9 + P1/P2 求值（纯函数）。三分支按 GI-04 §7.2（新协议）与 §7.3（过渡期/历史）求值。"""
    entry = entry or {}
    basis = delivery_protocol_basis(entry, tx_doc)
    legacy = basis == "historical_legacy"
    transitional = basis == "transitional"
    tx_id = entry.get("tx_id") or (rec or {}).get("tx_id")
    facts = git_facts or {}
    commit = facts.get("commit")
    g_exists = bool(commit) and bool(facts.get("exists")) and bool(facts.get("is_ancestor"))
    rec_ok = bool(rec)
    profile = ((contract or {}).get("acceptance_profile")
               or entry.get("acceptance_profile") or (rec or {}).get("acceptance_profile"))

    out = {"feature": entry.get("id"), "protocol_basis": basis, "predicates": {},
           "missing": [], "basis_flags": {"authorization": "frozen" if basis != "unknown" else "observed"}}

    def put(pid, pred):
        out["predicates"][pid] = pred
        if pred["value"] is False:
            out["missing"].append(pid)

    done = entry.get("status") in ("done", "obsolete_done")
    put("D1", _pred(done, "status=%r" % entry.get("status")))

    if legacy:
        for pid, why in (("D2", "历史条目无授权凭证"), ("D3", "历史条目无合同绑定"),
                         ("D4", "历史条目无证据链"), ("D5", "历史条目无独立审核"),
                         ("D6", "历史条目无正式交付提交记录"), ("D7", "历史条目无 L-b"),
                         ("D8", "历史条目无事务记录"), ("D9", "历史条目无 push 策略记录")):
            put(pid, _pred(NA, why + "（GI-04 §7.3：D2–D9 记 not_applicable，不得声称成立）", "legacy"))
    elif transitional:
        # §7.3 过渡期判法：accept-history 的 evidence/review/policy_version 即凭证
        put("D2", _pred(bool((rec or {}).get("policy_version")),
                        "policy_version=%r（验收时点快照）" % (rec or {}).get("policy_version"), "frozen"))
        put("D3", _pred(rec_ok and bool((rec or {}).get("evidence")),
                        "合同以 accept-history 的 evidence 记录为凭证", "frozen"))
        put("D4", _pred(rec_ok and bool((rec or {}).get("evidence")) and os.path.exists((rec or {}).get("evidence", "")),
                        "evidence=%r 存在=%r" % ((rec or {}).get("evidence"),
                                                   os.path.exists((rec or {}).get("evidence", ""))), "frozen"))
        put("D5", _pred(rec_ok and bool((rec or {}).get("review")) and os.path.exists((rec or {}).get("review", ""))
                        and (review or {}).get("verdict") == "pass",
                        "review=%r verdict=%r" % ((rec or {}).get("review"), (review or {}).get("verdict")), "frozen"))
        put("D6", _pred(g_exists, "交付提交 %s 存在=%r 是祖先=%r（按 feat(...): 验收通过主题判定，不用候选提交）"
                        % (str(commit)[:10] or "无", facts.get("exists"), facts.get("is_ancestor"))))
        put("D7", _pred(NA, "有 tx_id 无 L-b（§7.3 明确不成立，不得声称成立）", "legacy"))
        no_tx_dir = not os.path.isdir(TX_REL)
        intent_left = os.path.exists(os.path.join("docs", "evidence", "audit", "intent.json"))
        put("D8", _pred((not intent_left) and (no_tx_dir or bool(tx_doc)) and g_exists,
                        "无残留 intent=%r，历史 tx 目录不存在=%r" % (not intent_left, no_tx_dir)))
        policy = entry.get("push_policy") or (rec or {}).get("push_policy") or "local_only"
        put("D9", _pred(policy == "local_only" or bool(remote_receipt),
                        "push_policy=%r" % policy))
    else:
        snap = (ev or {}).get("task_auth") or {}
        put("D2", _pred(bool(rec and ((rec or {}).get("policy_version") or snap)),
                        "验收时点授权快照（policy_version=%r，task_auth=%r）"
                        % ((rec or {}).get("policy_version"), bool(snap)), "frozen"))
        cand = (ev or {}).get("candidate") or {}
        want = (contract or {}).get("contract_version") or (rec or {}).get("contract_version")
        got = cand.get("contract_version") or (rec or {}).get("contract")
        put("D3", _pred(bool(want) and want == got, "候选合同 %r vs 交付合同 %r" % (got, want)))
        ev_ok, why4 = _evidence_ok(ev, profile)
        bound = bool(cand.get("commit")) and cand.get("commit") == (rec or {}).get("candidate_commit")
        # P1-02/P1-06：摘要必须存在并与「现在的仓库内容摘要」重算一致。
        # 生产端真正写出的是 evidence 顶层 candidate_content_digest
        # （candidate.content_digest 从不产出），故以它为绑定并在验收时现场重算。
        want_digest = (ev or {}).get("candidate_content_digest")
        now_digest = content_digest() if digest_now is None else digest_now
        digest_ok = bool(want_digest) and want_digest == now_digest
        put("D4", _pred(ev_ok and bound and digest_ok,
                        "%s；候选绑定=%r（%r vs %r）；内容摘要一致=%r"
                        % (why4, bound, cand.get("commit"), (rec or {}).get("candidate_commit"),
                           digest_ok)))
        put("D5", _pred(_independent(review, entry),
                        "verdict=%r reviewed_by=%r implemented_by=%r"
                        % ((review or {}).get("verdict"), (review or {}).get("reviewed_by"),
                           _impl(entry))))
        put("D6", _pred(g_exists and not dirty,
                        "交付提交 %s 存在=%r 是祖先=%r，树干净=%r"
                        % (str(commit)[:10] or "无", facts.get("exists"), facts.get("is_ancestor"),
                           not dirty)))
        if not tx_doc:
            put("D7", _pred(False, "新协议缺 L-b 记录"))
        else:
            same = bool(tx_id) and tx_id in (facts.get("subject") or "")
            put("D7", _pred(bool(facts.get("contains_lb")) and same,
                            "提交含 L-b=%r，tx_id 与提交主题一致=%r"
                            % (facts.get("contains_lb"), same)))
        intent_left = os.path.exists(os.path.join("docs", "evidence", "audit", "intent.json"))
        chain_ok = True
        why8 = "无残留 intent=%r" % (not intent_left)
        if l_a is not None:
            chain_ok = prepared_entry_hash(l_a) == (tx_doc or {}).get("journal_sha256")
            why8 += "，L-a prepared 哈希与 L-b 一致=%r" % chain_ok
        elif tx_doc:
            why8 += "，本地无 L-a，以 L-b 为准"
        put("D8", _pred((not intent_left) and chain_ok and bool(tx_doc) and g_exists, why8))
        # P1-11：没有 push_policy 记录时不得默认成 local_only（那会让 D9 恒真）。
        # 无记录 = not_applicable，永不计成立；显式 local_only 或非本地策略+回执才成立。
        policy = entry.get("push_policy") or (rec or {}).get("push_policy")
        if not policy:
            put("D9", {"value": None, "state": NA, "basis": NA,
                       "why": "无 push_policy 记录（not_applicable，不推断）"})
        else:
            put("D9", _pred(policy == "local_only" or bool(remote_receipt), "push_policy=%r" % policy))

    values = [p["value"] for p in out["predicates"].values()]
    out["confirmed"] = all(v is True for v in values)
    out["dependency_eligible"] = out["confirmed"] or (legacy and out["predicates"]["D1"]["value"] is True)

    kids = children or []
    if kids:
        all_ok = all(k.get("dependency_eligible") for k in kids)
        out["predicates"]["P1"] = _pred(all_ok, "子 Feature %d 个，全部可依赖=%r" % (len(kids), all_ok))
        p2 = all(((k.get("evidence") or {}).get("gate_exit") == 0) for k in kids)
        out["predicates"]["P2"] = _pred(p2, "父集成门禁（子证据 gate_exit 全 0）")
        if not all_ok:
            out["missing"].append("P1")
        if not p2:
            out["missing"].append("P2")
    else:
        out["predicates"]["P1"] = _pred(NA, "无子 Feature（非父级节点）")
        out["predicates"]["P2"] = _pred(NA, "无子 Feature（非父级节点）")
    return out


def _load_optional(path):
    if path and os.path.exists(path):
        try:
            return load(path, None)
        except Exception:
            return None
    return None


def gather_delivery(fid):
    flist = load(os.path.join("docs", "feature-list.json"), {"features": []})
    features = flist.get("features") or []
    entry = None
    for f in features:
        if f.get("id") == fid:
            entry = f
            break
    if entry is None:
        return {"feature": fid, "error": "feature-list 里没有 %s" % fid, "predicates": {},
                "confirmed": False, "dependency_eligible": False, "missing": []}
    contract = _load_optional(os.path.join("docs", "features", "%s.json" % fid))
    hist = load(os.path.join("docs", "evidence", "accept-history.json"), {}) or {}
    rec = None
    for item in reversed(hist.get("revisions") or []):
        if item.get("feature") == fid:
            rec = item
            break
    ev = _load_optional((rec or {}).get("evidence"))
    review = _load_optional((rec or {}).get("review"))
    tx_id = entry.get("tx_id") or (rec or {}).get("tx_id")
    tx_doc = _load_optional(os.path.join(TX_REL, "%s.json" % tx_id)) if tx_id else None
    l_a = local_journal_prepared(tx_id) if tx_id else None
    commit = None
    if tx_doc is not None:
        commit = (tx_doc or {}).get("delivery_commit")
    if not commit:
        commit = find_delivery_commit(tx_id) or (rec or {}).get("delivery_commit")
    facts = git_fact_bundle(commit, os.path.join(TX_REL, "%s.json" % tx_id) if tx_doc else None)
    try:
        dirty = bool(_dirty_paths(tracked_only=True))
    except Exception:
        dirty = True
    kids = []
    for f in features:
        if f.get("parent") == fid and f.get("id") != fid:
            kids.append(gather_delivery_light(f))
    return evaluate_delivery(entry, contract, rec, ev, review, tx_doc, l_a, facts,
                             children=kids, dirty=dirty,
                             remote_receipt=entry.get("remote_receipt") or (rec or {}).get("remote_receipt"))


def gather_delivery_light(entry):
    """子 Feature 的轻量求值：只取依赖判定需要的 D1/confirmed（不做递归）。"""
    fid = entry.get("id")
    hist = load(os.path.join("docs", "evidence", "accept-history.json"), {}) or {}
    rec = None
    for item in reversed(hist.get("revisions") or []):
        if item.get("feature") == fid:
            rec = item
            break
    tx_id = entry.get("tx_id") or (rec or {}).get("tx_id")
    tx_doc = _load_optional(os.path.join(TX_REL, "%s.json" % tx_id)) if tx_id else None
    out = {"id": fid, "evidence": _load_optional((rec or {}).get("evidence")),
           "protocol_basis": delivery_protocol_basis(entry, tx_doc)}
    out["delivery_confirmed"] = bool((entry.get("status") in ("done", "obsolete_done"))
                                     and out["protocol_basis"] == "new_protocol"
                                     and (out["evidence"] or {}).get("ok") is True)
    out["dependency_eligible"] = out["delivery_confirmed"] or (
        entry.get("status") in ("done", "obsolete_done")
        and out["protocol_basis"] == "historical_legacy")
    return out


def cmd_delivery(args):
    report = gather_delivery(args.feature)
    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True))
    else:
        if report.get("error"):
            print("DELIVERY %s" % report["error"])
            return E_USAGE
        print("DELIVERY %s  basis=%s  confirmed=%r  dependency_eligible=%r"
              % (report["feature"], report["protocol_basis"], report["confirmed"],
                 report["dependency_eligible"]))
        for pid in DELIVERY_IDS + ("P1", "P2"):
            p = report["predicates"].get(pid)
            if not p:
                continue
            val = p["value"]
            mark = {True: "ok  ", False: "FAIL", NA: "n/a "}.get(val, str(val))
            print("  [%s] %-3s %s —— %s" % (mark, pid, p["basis"], p["why"]))
        if report["missing"]:
            print("  缺失/不成立：%s" % ", ".join(report["missing"]))
    return E_OK if report.get("dependency_eligible") else E_DRIFT


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("produce")
    p.add_argument("--scope", choices=("feature", "ci"), default="feature")
    p.add_argument("--feature")
    p.add_argument("--runner-id", default="hermes")
    p.add_argument("--run-id")
    p.add_argument("--commit")
    p.add_argument("--force", action="store_true")

    q = sub.add_parser("query")
    q.add_argument("--feature", required=True)
    q.add_argument("--run-id")

    c = sub.add_parser("compare")
    c.add_argument("--local", required=True)
    c.add_argument("--ci", required=True)

    k = sub.add_parser("check")
    k.add_argument("--evidence", required=True)

    kc = sub.add_parser("check-ci")
    kc.add_argument("--evidence", required=True)

    b = sub.add_parser("budget")
    b.add_argument("--account", required=True)
    b.add_argument("--append", choices=EVENT_TYPES)
    b.add_argument("--claim")
    b.add_argument("--attempt", type=int)
    b.add_argument("--run-id")
    b.add_argument("--executor")
    b.add_argument("--idempotency")
    b.add_argument("--expect-head")
    b.add_argument("--json", action="store_true")

    dv = sub.add_parser("delivery")
    dv.add_argument("--feature", required=True)
    dv.add_argument("--json", action="store_true")

    tx = sub.add_parser("tx")
    tx.add_argument("--verify", required=True)
    tx.add_argument("--json", action="store_true")

    a = ap.parse_args()
    if a.cmd == "produce":
        if a.scope == "feature" and not a.run_id and isinstance(a.feature, str):
            short = git("rev-parse", "--short", "HEAD")[1]
            a.run_id = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ") \
                + "-" + a.feature.lower() + "-" + short
        sys.exit(cmd_produce(a))
    if a.cmd == "check":
        sys.exit(cmd_check(a))
    if a.cmd == "check-ci":
        sys.exit(cmd_check_ci(a))
    if a.cmd == "budget":
        sys.exit(cmd_budget(a))
    if a.cmd == "tx":
        sys.exit(cmd_tx(a))
    if a.cmd == "delivery":
        sys.exit(cmd_delivery(a))
    if a.cmd == "query":
        sys.exit(cmd_query(a))
    sys.exit(cmd_compare(a))


if __name__ == "__main__":
    main()
