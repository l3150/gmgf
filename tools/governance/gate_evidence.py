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


def candidate_state(feature):
    """候选绑定：commit + tree + 合同版本；顺带记录未提交改动（允许未跟踪项除外）。"""
    st = head_state()
    task = load(_task_path(feature)) or {}
    allow = _allowed_untracked()
    dirty = []
    rc, out = git("status", "--porcelain", "-uall", check=False)
    for line in out.splitlines():
        if len(line) < 4:
            continue
        path = line[2:].strip().strip('"')
        if " -> " in path:
            path = path.split(" -> ", 1)[1].strip().strip('"')
        if any(_glob(path, pat) for pat in allow):
            continue
        dirty.append(path)
    return {"commit": st["commit"], "tree": st["tree"],
            "contract_version": task.get("contract_version"),
            "contract_source": os.path.relpath(_task_path(feature), ROOT).replace("\\", "/"),
            "dirty": dirty}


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

    q = sub.add_parser("query")
    q.add_argument("--feature", required=True)
    q.add_argument("--run-id")

    c = sub.add_parser("compare")
    c.add_argument("--local", required=True)
    c.add_argument("--ci", required=True)

    k = sub.add_parser("check")
    k.add_argument("--evidence", required=True)

    a = ap.parse_args()
    if a.cmd == "produce":
        if not a.run_id:
            short = git("rev-parse", "--short", "HEAD")[1]
            a.run_id = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ") \
                + "-" + a.feature.lower() + "-" + short
        sys.exit(cmd_produce(a))
    if a.cmd == "check":
        sys.exit(cmd_check(a))
    if a.cmd == "query":
        sys.exit(cmd_query(a))
    sys.exit(cmd_compare(a))


if __name__ == "__main__":
    main()
