#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""G-001A 保护范围与修改完整性检查器（仅标准库）。

能力边界（必须如实理解）：
  本工具与被保护文件处于同一可写范围，**不提供系统级隔离**。
  它提供的是「改动可发现、可追溯」：哈希清单 + 可信治理提交比对 + Git 状态检查。
  改动清单本身也能被发现——但要靠 git 历史与 CI 复核，不是靠本文件。

用法：
  python tools/governance/check_guard.py verify            # 保护文件与协议段
  python tools/governance/check_guard.py scope --feature F061
  python tools/governance/check_guard.py status            # Git 状态异常
  python tools/governance/check_guard.py all --feature F061
  python tools/governance/check_guard.py baseline --authorized-by hermes --reason "…"
  python tools/governance/check_guard.py seal --by hermes
  python tools/governance/check_guard.py freeze --feature F061 --by scheduler
  python tools/governance/check_guard.py history
  python tools/governance/check_guard.py check-paths --feature F065 --base <commit>   # 只读：四项路径/白名单/字段/内容

退出码：0 合规；2 保护文件被改/哈希漂移/清单被篡改；3 超出允许路径；
        4 未封印或可信状态不可用；5 检查器自校验失败；6 Git 状态异常；
        7 未授权重建清单；8 任务授权未冻结或已失效。

按子命令细分的退出码（这是实际行为，不是承诺；reviewer 可直接实测）：
  verify   0 已封印且一致；2 篡改/形状不合法/未授权改动保护面；
           4 未封印（含交付候选、baseline 重封印前置态、首次初始化）；
           5 检查器自身被改；6 Git 状态异常。
  seal     0 封印成功；2 清单摘要与 trusted 不一致（须先 baseline）；
           4 缺少清单/封印文件（先跑 baseline）；
           6 工作区脏；9 血统/保护面/授权判据拒绝（含重封印未授权、
           删除未点名、清单结构不合法、self 摘要被删/与磁盘不符、
           清单与工作区内容不一致）。
  baseline 0 重建完成；2 清单写入失败；9 历史不完整（浅克隆等）。
  注：seal 的 2 与 6 是「操作前提不满足」，9 是「判据拒绝」——
      归并成一个码会丢掉这个区分，审计时分不清「没准备好」和「被判定为攻击」。
"""

import argparse
import fnmatch
import hashlib
import io
import json
import os
import posixpath
import re
import socket
import subprocess
import tempfile
import sys
import datetime

SCHEMA_MANIFEST = "gmgf.guard-manifest/1"
SCHEMA_TRUSTED = "gmgf.guard-trusted/1"
SCHEMA_AUTH = "gmgf.task-authorization/1"
RULE_VERSION = "G-001A/2"

MANIFEST_REL = "tools/governance/guard_manifest.json"
TRUSTED_REL = "tools/governance/trusted.json"
HISTORY_REL = "docs/evidence/accept-history.json"
WHITELIST_REL = "tools/governance/legacy-revisions.json"
REVOCATIONS_REL = "docs/evidence/guard/revocations.jsonl"
# G-021-B（F2）：受保护文件在两次封印之间被改动时，必须有的独立授权记录。
GOVERNANCE_CHANGES_REL = "docs/evidence/guard/governance-changes.jsonl"
# G-11 / F066：封印时确认的验收锚快照（历史 Feature 的 frozen_baseline / base_commit）
ACCEPTED_ANCHORS_REL = "tools/governance/accepted-anchors.json"
AUTH_DIR = "docs/evidence/guard"
BASELINE_LOG = "docs/evidence/guard/baseline-log.jsonl"
# G-015：已验收历史的授权面基线快照（放在受保护树 tools/governance 内，
# 任何改动都会改变保护树摘要 → 必须走 baseline+seal，不能顺手改）
AUTH_SCOPE_BASELINE_REL = "tools/governance/auth-scope-baseline.json"
SCHEMA_AUTH_SCOPE = "gmgf.auth-scope-baseline/1"
CHECKER_REL = "tools/governance/check_guard.py"

PROTO_BEGIN = "# === PROTOCOL:{name} BEGIN ==="
PROTO_END = "# === PROTOCOL:{name} END ==="

IS_WIN = os.name == "nt"


# ---------------------------------------------------------------- 基础工具
def now_iso():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def run(cmd, cwd):
    p = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, errors="replace")
    return p.returncode, p.stdout, p.stderr


def git(repo, *args):
    rc, out, err = run(["git"] + list(args), repo)
    if rc != 0:
        raise RuntimeError("git %s 失败：%s" % (" ".join(args), (err or out).strip()[:400]))
    return out


def git_ok(repo, *args):
    rc, out, _ = run(["git"] + list(args), repo)
    return rc == 0, out


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha256_file(path, normalize=True):
    """行尾归一化后再哈希：Windows 检出 CRLF、CI 检出 LF，同一内容必须同哈希。"""
    with open(path, "rb") as f:
        data = f.read()
    if normalize:
        data = data.replace(b"\r\n", b"\n")
    return sha256_bytes(data)


def read_text(path):
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        return f.read()


def load_json(path, default=None):
    if not os.path.exists(path):
        return default
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def dump_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, ensure_ascii=False, indent=2, sort_keys=True)
        f.write("\n")
    os.replace(tmp, path)


def norm_rel(path):
    p = path.replace("\\", "/")
    while p.startswith("./"):
        p = p[2:]
    return posixpath.normpath(p)


def case_key(path):
    return norm_rel(path).lower() if IS_WIN else norm_rel(path)


def match_glob(path, pattern):
    """支持 ** 的 glob；目录形式（以 / 结尾）也算匹配其 ** 规则。"""
    path = norm_rel(path)
    pattern = pattern.replace("\\", "/")
    dir_form = pattern.endswith("/")
    if dir_form:
        pattern = pattern.rstrip("/") + "/**"

    ps = case_key(path).split("/")
    qs = case_key(pattern).split("/")
    memo = {}

    def go(i, j):
        key = (i, j)
        if key in memo:
            return memo[key]
        if j == len(qs):
            res = i == len(ps)
        elif qs[j] == "**":
            res = False
            for k in range(i, len(ps) + 1):
                if go(k, j + 1):
                    res = True
                    break
        elif i < len(ps) and (qs[j] == "*" or fnmatch.fnmatchcase(ps[i], qs[j])):
            res = go(i + 1, j + 1)
        else:
            res = False
        memo[key] = res
        return res

    return go(0, 0)


def any_glob(path, patterns):
    return any(match_glob(path, p) for p in patterns or [])


def tree_digest(root, rel_dir, exclude=None):
    """固定口径：相对路径排序后拼接 'path\\0sha256\\n' 再取 sha256。

    exclude 里是相对仓库根的路径；用于排除清单与封印文件本身（否则自引用）。
    """
    base = os.path.join(root, rel_dir)
    excl = {case_key(e) for e in (exclude or [])}
    rows = []
    for dirpath, dirnames, filenames in os.walk(base):
        dirnames[:] = sorted(d for d in dirnames if d != ".git")
        for name in sorted(filenames):
            full = os.path.join(dirpath, name)
            rel = norm_rel(os.path.relpath(full, root))
            if case_key(rel) in excl:
                continue
            rows.append((rel, sha256_file(full)))
    rows.sort(key=lambda r: case_key(r[0]))
    h = hashlib.sha256()
    for rel, digest in rows:
        h.update(("%s\0%s\n" % (rel, digest)).encode("utf-8"))
    return h.hexdigest(), len(rows)


# ---------------------------------------------------------------- run.gd 协议段
CONST_PRELOAD_RE = re.compile(r'^const ([A-Za-z0-9_]+) = preload\("(res://tests/[^"]+)"\)$')


def parse_run_gd(text):
    lines = text.split("\n")
    info = {"blocks": {}, "suites": [], "suite_line": None, "arms": {}, "errors": [],
            "const_preloads": {}}
    # 注册管线：`const XxxSuite = preload("res://tests/...")` 只是把 suite 文件接进运行器，
    # 允许新增，但不允许删除或把已有名字换成别的文件（那等于悄悄换掉测试内容）。
    for line in lines:
        m = CONST_PRELOAD_RE.match(line)
        if m:
            info["const_preloads"][m.group(1)] = m.group(2)

    # 1) 协议块（命名）
    markers = {}
    for idx, line in enumerate(lines):
        m = re.match(r"^# === PROTOCOL:([a-z0-9_]+) (BEGIN|END) ===$", line.strip())
        if m:
            name, kind = m.group(1), m.group(2)
            markers.setdefault(name, {"BEGIN": [], "END": []})[kind].append(idx)
    for name, m in sorted(markers.items()):
        if len(m["BEGIN"]) != 1 or len(m["END"]) != 1:
            info["errors"].append("协议标记 %s 的 BEGIN/END 数量为 %d/%d（必须各 1）"
                                  % (name, len(m["BEGIN"]), len(m["END"])))
            continue
        b, e = m["BEGIN"][0], m["END"][0]
        if b >= e:
            info["errors"].append("协议区 %s 的 BEGIN 在 END 之后" % name)
            continue
        info["blocks"][name] = {"begin": b, "end": e,
                                "sha256": sha256_bytes("\n".join(lines[b:e + 1]).encode("utf-8"))}

    # 2) SUITES 常量
    for idx, line in enumerate(lines):
        if re.match(r"^const SUITES\b.*=.*\[", line):
            start = idx
            end = idx
            while end < len(lines) and "]" not in lines[end]:
                end += 1
            block = "\n".join(lines[start:end + 1])
            info["suite_line"] = (start, end)
            names = re.findall(r'"([A-Za-z0-9_]+)"', block)
            info["suites"] = names
            if len(names) != len(set(names)):
                dup = sorted({n for n in names if names.count(n) > 1})
                info["errors"].append("SUITES 存在重复注册：%s" % ", ".join(dup))
            break
    if info["suite_line"] is None:
        info["errors"].append("找不到 SUITES 常量声明")

    # 3) match 分支（限定在 _run_suite 内；协议块内的 all/failcheck 由块哈希保护）
    lo, hi = 0, len(lines)
    for idx, line in enumerate(lines):
        if re.match(r"^func _run_suite\(", line):
            lo = idx
            for j in range(idx + 1, len(lines)):
                if re.match(r"^func ", lines[j]):
                    hi = j
                    break
            else:
                hi = len(lines)
            break
    info["arm_range"] = (lo, hi)
    arms = {}
    cur = None
    buf = []
    for idx, line in enumerate(lines):
        if not (lo <= idx < hi):
            continue
        m = re.match(r'^\t\t"([A-Za-z0-9_]+)":(.*)$', line)
        if m:
            if cur:
                arms[cur] = sha256_bytes("\n".join(buf).encode("utf-8"))
            # 14th R14-01：GDScript 的 match 执行**首个**匹配分支，而按名写 dict 是后者
            # 覆盖前者 —— 于是「在原分支前插一个同名分支」既能执行注入代码，又让摘要
            # 比对看的是原分支、残差又被整段剔除，verify 一片绿。
            if m.group(1) in arms or m.group(1) == cur:
                info["errors"].append("match 存在重复分支：%s（同名分支只允许一个）"
                                      % m.group(1))
            cur = m.group(1)
            buf = [line]
            continue
        if cur is not None:
            if re.match(r"^\t\t\t", line) or line.strip() == "":
                buf.append(line)
                continue
            arms[cur] = sha256_bytes("\n".join(buf).encode("utf-8"))
            cur = None
            buf = []
    if cur:
        arms[cur] = sha256_bytes("\n".join(buf).encode("utf-8"))
    info["arms"] = arms
    return info


def run_gd_residual(text, info):
    """文件减去协议块、SUITES 常量、全部分支后的残差哈希。"""
    lines = text.split("\n")
    drop = set()
    for b in info["blocks"].values():
        for i in range(b["begin"], b["end"] + 1):
            drop.add(i)
    # 17th R17-01（blocker）：SUITES 行此前被整行剔除，行内只比对引号里的名字，于是
    # `const SUITES ... ]` 行尾追加 `; func _finalize()...: print("SUMMARY ... fail=0"); quit(0)`
    # 既不入残差也不改名字——250 行盲区扫描里它是唯一可同行追加的行。追加后真跑出
    # `FAIL 故意失败` 的套件仍被 `gate.sh` 判 GATE OK，且能 baseline+seal 固化成合法根。
    # 现在 SUITES 行**不再剔除**：整行（含类型声明、顺序、行尾追加）都进残差。
    for idx, line in enumerate(lines):
        if CONST_PRELOAD_RE.match(line):
            drop.add(idx)          # 纯注册管线行，新增不改变行为，单列校验
    lo, hi = info.get("arm_range", (0, len(lines)))
    cur = None
    for idx, line in enumerate(lines):
        if not (lo <= idx < hi):
            continue
        m = re.match(r'^\t\t"([A-Za-z0-9_]+)":', line)
        if m:
            cur = True
            drop.add(idx)
            continue
        if cur:
            if re.match(r"^\t\t\t", line) or line.strip() == "":
                drop.add(idx)
                continue
            cur = None
    # 空行不参与残差：注册管线的排版（多一个换行）不该被当成行为修改，
    # 但真实的空行篡改在 GDScript 里也不可能有行为差异。
    kept = [l for i, l in enumerate(lines) if i not in drop and l.strip() != ""]
    return sha256_bytes("\n".join(kept).encode("utf-8"))


def check_run_gd(root, entry, digest_only=False):
    problems = []
    path = os.path.join(root, entry["path"])
    if not os.path.exists(path):
        return ["协议文件缺失：%s" % entry["path"]]
    text = read_text(path)
    info = parse_run_gd(text)
    if not digest_only:
        problems.extend(info["errors"])

    for name, want in (entry.get("blocks") or {}).items():
        got = info["blocks"].get(name)
        if got is None:
            problems.append("协议区 %s 缺失（标记被删或改名）" % name)
        elif got["sha256"] != want["sha256"]:
            problems.append("协议区 %s 内容被修改" % name)
        # 16th R16-03：begin/end 只是报错文案用的模板，此前从不校验，声明与实际可以长期不一致。
        if str(want.get("begin") or "") != PROTO_BEGIN.format(name=name) or \
                str(want.get("end") or "") != PROTO_END.format(name=name):
            problems.append("协议区 %s 的 begin/end 模板与协议格式不一致（清单声明被改写）" % name)

    # 13th R13-01：只有「已登记块」被逐一比对，但残差又把**所有**块（含未登记块）
    # 整段剔除。于是用 `# === PROTOCOL:x BEGIN/END ===` 包住任意可执行 GDScript，
    # verify 仍 rc=0。这里反向要求：文件里的块集合必须与清单登记的一致，多一个都不行。
    _declared = set((entry.get("blocks") or {}).keys())
    _extra = sorted(set(info["blocks"]) - _declared)
    if _extra:
        problems.append("存在未登记的协议块（用标记包裹任意代码即可绕过残差）：%s"
                        % ", ".join(_extra))

    # 16th R16-02（low，有意保留）：const preload 只有正向判据，文件里可以多一行
    # `const X = preload(...)` 而不被发现。实测它**不构成注入原语**——preload 只是注册，
    # 不被任何分支引用就不会执行，而要加分支必须先重新 baseline（R15-01 已关）。所以这里
    # 不加反向判据，保持「新增测试只需改 runner + 加文件」的开发流程（test_const_preload_added_allowed）。
    for name, target in (entry.get("const_preloads") or {}).items():
        got = info["const_preloads"].get(name)
        if got is None:
            problems.append("测试套件 preload 被删除：const %s" % name)
        elif got != target:
            problems.append("测试套件 preload 被替换：const %s → %s（原 %s）" % (name, got, target))
    recorded = entry.get("suite_names") or []
    current = info["suites"]
    missing = [s for s in recorded if s not in current]
    if missing:
        problems.append("既有测试注册被删除或替换：%s" % ", ".join(missing))

    recorded_arms = entry.get("arms") or {}
    for name, digest in recorded_arms.items():
        got = info["arms"].get(name)
        if got is None:
            problems.append("既有分支被删除：%s" % name)
        elif got != digest:
            problems.append("既有分支被修改：%s" % name)

    for name in current:
        if name not in info["arms"]:
            problems.append("SUITES 注册了 %s 但没有对应分支" % name)

    # 15th R15-01：协议单元的内部字段（arms / suite_names / residual_sha256）此前是
    # **声明式跳过**——清单里删掉一行分支摘要、或把 suite_names 清空，seal/verify 都不比对，
    # 于是「删声明 + 注入受保护文件」仍 rc=0。这里补齐反向判据：文件里有什么，清单就必须
    # 登记什么；清单缺了残差摘要本身就是不合格清单。代价是改 tests/run.gd 必须重新 baseline
    # （它本来就是受保护文件，改它本就该走治理变更，与其它受保护文件同口径）。
    # 16th R16-01（blocker）：残差与协议块的「存在性」此前由**被保护文件自己**的注释行决定——
    # 删掉 4 行 `# === PROTOCOL:... ===` 后，baseline 会生成 blocks=[]、residual_sha256="" 的
    # 「合法」清单，seal rc=0；随后分支体之外的区域（_run 的 SUMMARY/_pass/_fail/quit、
    # _run_suite 序言与「未执行断言」守卫）全部失守，可以就地伪造 pass/fail 与退出码：
    # 真跑出 `FAIL ...` 时 `gate.sh all` 仍报 pass=4469 fail=0 / GATE OK。
    # 判据改成正向下限 + 与文件标记解耦：协议载体必须至少登记一个协议块，且必须有残差摘要；
    # 缺标记时文件侧会报「协议区 X 缺失」，这里是清单侧的第二道。
    if not (entry.get("blocks") or {}):
        problems.append("清单未登记任何协议块（协议载体不允许以「无协议块」形态封印）")
    if not str(entry.get("residual_sha256") or "").strip():
        problems.append("清单缺少协议残差摘要（residual_sha256）：无法判定协议段之外是否被改")
    _undeclared_arms = sorted(n for n in info["arms"] if n not in recorded_arms)
    if _undeclared_arms:
        problems.append("存在未登记的分支（需重新 baseline 并走治理变更）：%s"
                        % ", ".join(_undeclared_arms))
    _declared_suites = list(entry.get("suite_names") or [])
    _undeclared_suites = sorted(n for n in current if n not in _declared_suites)
    if _undeclared_suites:
        problems.append("存在未登记的测试注册（需重新 baseline 并走治理变更）：%s"
                        % ", ".join(_undeclared_suites))

    if entry.get("residual_sha256") and info["blocks"] and info["suite_line"]:
        got = run_gd_residual(text, info)
        if got != entry["residual_sha256"]:
            problems.append("注册与协议段之外存在未授权修改")
    return problems


# ---------------------------------------------------------------- 清单
def _manifest_sha_aliases(raw_text):
    """清单的两种 sha256：原始字节 / 规范化 JSON。仅格式不同，语义同一。"""
    out = {hashlib.sha256(raw_text.encode("utf-8")).hexdigest()}
    try:
        out.add(hashlib.sha256(json.dumps(json.loads(raw_text), ensure_ascii=False,
                                          indent=2, sort_keys=True).encode("utf-8")).hexdigest())
    except ValueError:
        pass
    return out


GATE_EXP_REL = "tools/governance/gate_expectations.json"


def _floor_norm(doc):
    """把下限文件归一成可比较的形状；调用方保证 doc 是 dict。"""
    return {
        "suites": [str(x) for x in (doc.get("suites") or [])],
        "per_suite": {str(k): int(v) for k, v in (doc.get("per_suite_min_pass") or {}).items()},
        "all": int(doc.get("all_min_pass") or 0),
        "gov": int((doc.get("governance") or {}).get("min_execasserts") or 0),
        "canary": str(doc.get("canary_suite") or ""),
    }


def _floor_from_rev(repo, rev):
    """读某提交里的下限文件，三态返回 (status, row)。

    status: `ok` = 读到了且形状合法；`absent` = 该提交没有这个文件；
    `bad` = 有文件但读不出/解析不了/不是对象 —— 必须与「没有历史」区分开，
    否则把坏数据当「无历史」就等于给攻击者一个 fail-open 开关。
    """
    ok, raw = git_ok(repo, "show", "%s:%s" % (rev, GATE_EXP_REL))
    if not ok:
        return "absent", None, ""
    try:
        doc = json.loads(raw)
    except Exception:                                             # noqa: BLE001
        return "bad", None, "JSON 解析失败"
    if not isinstance(doc, dict):
        return "bad", None, "不是对象"
    return "ok", _floor_norm(doc), ""


def _floor_from_blob(repo, rev):
    """兼容旧调用：只取可解析的那一份，坏形状返回 None（新代码用 _floor_from_rev）。"""
    status, row, _detail = _floor_from_rev(repo, rev)
    return row if status == "ok" else None


def _floor_max_merge(rows):
    """把多份历史下限逐项取最大值，合成一个「曾经达到过的最高门槛」。

    逐项取最大值与「逐行比较」等价，但只需比较一次，也不会因为某一行缺套件
    而漏掉别的行里登记过的高值。
    """
    agg = {"suites": [], "per_suite": {}, "all": 0, "gov": 0, "canary": "",
           "canaries": []}
    for row in rows:
        for name in row["suites"]:
            if name not in agg["suites"]:
                agg["suites"].append(name)
        for name, floor in row["per_suite"].items():
            agg["per_suite"][name] = max(agg["per_suite"].get(name, 0), floor)
        agg["all"] = max(agg["all"], row["all"])
        agg["gov"] = max(agg["gov"], row["gov"])
        if row["canary"] and row["canary"] not in agg["canaries"]:
            agg["canaries"].append(row["canary"])
        if not agg["canary"] and row["canary"]:
            agg["canary"] = row["canary"]
    # 历史里探针名出现过多个值 = 冲突。不能只留第一个（那样「先改成 secondary
    # 再改回 failcheck」会被合并成「没变过」而静默丢掉改名事实）。
    agg["canary_conflict"] = sorted(agg["canaries"]) if len(agg["canaries"]) > 1 else []
    return agg


def _gate_floor_history(repo, old_com, head=None):
    """收集「历史上下限曾经达到过的高度」，并报告取不到的部分。

    19th（第二审查者 V-04）：只跟**旧可信根单点**比，会让「下限文件首次进入保护面的那次封印」
    整体 no-op。22nd（R2/R01）：原实现只从**碰过 `trusted.json` 的提交**里取历史，
    于是「下限文件已入库、但 trusted.json 之后再没变过」的仓（候选与首封流程正是这种形态）
    一条历史都取不到 → 把某套件下限 39→38 时 `problems=[]`。改为按**下限文件自身的历史**
    枚举 HEAD 祖先里的每一条提交，再与旧根、trusted 快照逐项取最大值。

    返回 (rows, problems)：`problems` 非空表示历史不可用/被破坏，调用方必须 fail-closed，
    不能把它当成「没有历史」。
    """
    rows = []
    problems = []
    revs = []
    seen = set()
    if old_com:
        revs.append(old_com)
    if head:
        revs.append(head)
    ok, out = git_ok(repo, "log", "--format=%H", "--max-count=5000",
                     head or "HEAD", "--", GATE_EXP_REL)
    if not ok:
        problems.append("无法枚举 %s 的提交历史（git log 失败）：拒绝按「无历史」放行" % GATE_EXP_REL)
    else:
        revs.extend(out.split())
    for rev in revs:
        if not rev or rev in seen:
            continue
        seen.add(rev)
        status, row, detail = _floor_from_rev(repo, rev)
        if status == "ok":
            rows.append(row)
        elif status == "bad":
            problems.append("提交 %s 里的 %s 形状非法（%s）：拒绝封印"
                            % (rev[:12], GATE_EXP_REL, detail))
    try:
        doc = load_json(os.path.join(repo, TRUSTED_REL)) or {}
        snap = doc.get("gate_floor")
        if isinstance(snap, dict):
            rows.append(_floor_norm(snap))
        elif snap is not None:
            problems.append("%s 的 gate_floor 快照形状非法：拒绝封印" % TRUSTED_REL)
    except Exception as exc:                                      # noqa: BLE001
        problems.append("无法读取 %s 的 gate_floor 快照：%s" % (TRUSTED_REL, exc))
    return rows, problems


def _gate_floor_problems(repo, old_com, head):
    """封印侧：门禁下限只许升不许降（18th R18-01，19th 补首封窗口）。

    `gate_expectations.json` 是 gate 判据的信任锚：每套件通过数下限、汇总下限、
    gov 断言下限、探针套件名。它能被改，就等价于把门禁门槛改低——所以
    封印时必须与**历史上达到过的最高值**逐项比较：套件集合只增不减、每个下限不得降低、
    探针名不得改；文件被删直接拒绝。
    """
    ok_new, raw_new = git_ok(repo, "show", "%s:%s" % (head, GATE_EXP_REL))
    rows, hist_problems = _gate_floor_history(repo, old_com, head)
    if hist_problems:
        # fail-closed：历史取不到或坏掉时，不许按「没有历史」放行（R2/R01）。
        return hist_problems
    if not ok_new:
        # 只有「历史上有过」才叫被删除。仓里从未登记过该文件（例如最小夹具仓）＝
        # 本仓不登记门禁下限，跳过；不能因为夹具没有它就把所有 seal 打红。
        if rows:
            return ["门禁下限文件被删除（%s）：拒绝裁剪式封印" % GATE_EXP_REL]
        return []
    try:
        doc_new = json.loads(raw_new)
    except Exception as exc:                                      # noqa: BLE001
        return ["门禁下限文件无法解析：%s" % exc]
    if not isinstance(doc_new, dict):
        # 第二审查者 V-05：`null`/`[]` 之类会崩在 .get() 上（rc=1 + traceback），
        # 那不是「判据拒绝」而是判据自己坏了；这里改成 rc=9 的判据文案。
        return ["门禁下限文件不是对象（%s）：拒绝封印" % type(doc_new).__name__]
    new = _floor_norm(doc_new)

    # 结构下限：空文件/空登记等于把门禁关掉，不能算「没变化」。
    if not new["suites"]:
        return ["门禁下限文件没有登记任何套件：拒绝封印"]
    if not new["per_suite"]:
        return ["门禁下限文件没有登记任何套件下限：拒绝封印"]
    if not new["canary"]:
        return ["门禁下限文件没有登记探针套件：拒绝封印"]
    if new["all"] <= 0 or new["gov"] <= 0:
        return ["门禁下限文件的汇总/gov 下限不是正数：拒绝封印"]
    if new["all"] < sum(new["per_suite"].values()):
        return ["门禁下限文件自相矛盾：all_min_pass=%d 小于各套件下限之和 %d"
                % (new["all"], sum(new["per_suite"].values()))]

    # 合并历史时把「当前候选版本」剔除：候选自己报的值不是历史事实，
    # 留在这里会把「本次改名」误算成「历史里出现过两个探针名」。
    # 只剔除「HEAD 那一份」（列表末位），不能按值剔除——同值的旧提交要保留，
    # 否则「改成 secondary 又改回 failcheck」会被当成没发生过。
    _hist_rows = rows[:-1] if (new and rows and rows[-1] == new) else rows
    agg = _floor_max_merge(_hist_rows)
    if not rows:                                                  # 历史里从未出现过：首次登记
        return []
    out = []
    missing = [x for x in agg["suites"] if x not in new["suites"]]
    if missing:
        out.append("门禁登记的套件被删除：%s" % ", ".join(missing[:5]))
    for name, floor in sorted(agg["per_suite"].items()):
        if name not in new["per_suite"]:
            out.append("套件 %s 的通过数下限被删除" % name)
        elif new["per_suite"][name] < floor:
            out.append("套件 %s 的通过数下限被降低：%d → %d"
                       % (name, floor, new["per_suite"][name]))
    if new["all"] < agg["all"]:
        out.append("all_min_pass 被降低：%d → %d" % (agg["all"], new["all"]))
    if new["gov"] < agg["gov"]:
        out.append("gov 断言下限被降低：%d → %d" % (agg["gov"], new["gov"]))
    if agg["canary_conflict"]:
        out.append("探针套件名在历史里出现过多个值 %s，无法确定唯一基准：拒绝封印"
                   % ", ".join(agg["canary_conflict"]))
    elif agg["canary"] and agg["canary"] != new["canary"]:
        out.append("探针套件被改名：%s → %s" % (agg["canary"], new["canary"]))
    return out


_STATIC_FILES = (
    "tools/gate.sh", "tools/gate_evidence.py", "tools/run_phase1_gate.sh",
    "tools/feature_status.py", "tools/run_features.sh",
    "tools/governance/check_guard.py",
    "AGENTS.md", "docs/00-project/PROJECT_CONSTITUTION.md",
    "docs/02-standards/ENGINEERING_STANDARD.md", "docs/02-standards/TESTING_STANDARD.md",
    "docs/02-standards/AI_AGENT_PROTOCOL.md", "docs/02-standards/MODULE_STANDARD.md",
    "docs/02-standards/CODING_STANDARD.md", "docs/02-standards/VERSIONING_STANDARD.md",
    "docs/05-adr/ADR-0005-gate-integrity.md",
    ".github/workflows/gate.yml",
)
_STATIC_TREES = ("tests/compatibility", "tools/compat_host", "tools/governance")
# 14th R14-02：协议载体 tests/run.gd 自成一类保护单元（gdscript_protocol），
# 不在 _STATIC_FILES 里，于是「删掉该条目 + 同步 trusted 摘要」就能让整块协议判据停用。
# 下限必须把载体本身也算进去：它只在磁盘存在时要求，删文件后由 removed[] 收口。
_FLOOR_EXTRA_FILES = ("tests/run.gd",)


def _static_surface(files_only=False):
    return list(_STATIC_FILES) if files_only else list(_STATIC_TREES)


def build_manifest(repo, old=None):
    man = {
        "schema": SCHEMA_MANIFEST,
        "rule_version": RULE_VERSION,
        "generated_at": now_iso(),
        "generated_by": "check_guard.baseline",
        "repo": {
            "branch": git(repo, "rev-parse", "--abbrev-ref", "HEAD").strip(),
            "remote": (git_ok(repo, "remote", "get-url", "origin")[1] or "").strip(),
            # P4（复审 G6）：这里记录的是**生成清单时的 HEAD**。清单自身还要再提交一次，
            # 因此封印后 HEAD 必然比该值前进一格——这是定义使然而不是漂移。
            "head_at_generation": git(repo, "rev-parse", "HEAD").strip(),
            "head": git(repo, "rev-parse", "HEAD").strip(),   # 兼容旧清单读取方
            "note": "head_at_generation 是生成清单时的 HEAD；承载清单的提交必然晚于它",
        },
        "policy": {
            "allowed_untracked": [
                ".godot/**", "docs/evidence/gates/**", "docs/evidence/reviews/**",
                "docs/evidence/guard/**", "docs/evidence/audit/**", "*.log",
                # Godot 4.4+ 为每个脚本自动生成 .uid；引擎导入时必然产生，不是人工改动
                "**/*.uid",
                # 素材与视频：按用户决定不入库，磁盘保留
                "demo.avi", "examples/video/**",
                "**/__pycache__/**", ".pytest_cache/**",
            ],
            "classes": {
                "STATIC_PROTECTED": "仅专项治理授权可改，改动需重建清单并封印",
                "TASK_FROZEN": "单次任务执行期间冻结，以 freeze 记录为准",
                "CONTROLLED_MUTABLE": "只允许规定的状态转换与事务修改",
            },
            "notes": "本清单不是信任根；信任根是带 trusted_governance_commit 的治理提交与 CI 比对。",
        },
        "protected": [],
        "task_specs": {
            "dir": "docs/features",
            "pattern": "F*.json",
            "class": "TASK_FROZEN",
        },
        "controlled": [
            {"path": "docs/evidence/feature-baseline.json", "writer": "feature_status.accept"},
            {"path": "docs/feature-list.json", "writer": "feature_status"},
            {"path": "docs/feature-list-revisions.json", "writer": "feature_status"},
            {"path": "docs/PROJECT_STATUS.md", "writer": "feature_status / 手工追加"},
            {"path": "docs/progress.md", "writer": "feature_status"},
            {"path": "docs/evidence/gates", "writer": "gate_evidence"},
            {"path": "docs/evidence/reviews", "writer": "reviewer"},
            {"path": "docs/evidence/guard", "writer": "check_guard"},
            {"path": "docs/evidence/audit", "writer": "feature_status"},
        ],
    }

    static_files = _static_surface(files_only=True)
    static_trees = _static_surface(files_only=False)

    for rel in static_files:
        full = os.path.join(repo, rel)
        if not os.path.exists(full):
            continue
        if rel == CHECKER_REL:
            continue  # 单独记录，便于给出明确的退出码 5
        man["protected"].append({"path": rel, "kind": "file", "class": "STATIC_PROTECTED",
                                 "sha256": sha256_file(full)})
    for rel in static_trees:
        if not os.path.isdir(os.path.join(repo, rel)):
            continue
        exclude = [MANIFEST_REL, TRUSTED_REL] if rel == "tools/governance" else []
        digest, count = tree_digest(repo, rel, exclude)
        man["protected"].append({"path": rel, "kind": "tree", "class": "STATIC_PROTECTED",
                                 "sha256": digest, "files": count, "exclude": exclude})

    checker = os.path.join(repo, CHECKER_REL)
    if os.path.exists(checker):
        man["self"] = {"path": CHECKER_REL, "sha256": sha256_file(checker)}

    run_gd = os.path.join(repo, "tests/run.gd")
    if os.path.exists(run_gd):
        text = read_text(run_gd)
        info = parse_run_gd(text)
        man["protected"].append({
            "path": "tests/run.gd", "kind": "gdscript_protocol", "class": "STATIC_PROTECTED",
            "blocks": {k: {"begin": PROTO_BEGIN.format(name=k), "end": PROTO_END.format(name=k),
                           "sha256": v["sha256"]} for k, v in info["blocks"].items()},
            "suite_names": info["suites"],
            "arms": info["arms"],
            "residual_sha256": run_gd_residual(text, info) if info["blocks"] and info["suite_line"] else "",
            "const_preloads": info["const_preloads"],
        })
    return man


def manifest_digest(man):
    return sha256_bytes(json.dumps(man, ensure_ascii=False, indent=2, sort_keys=True).encode("utf-8"))


# ---------------------------------------------------------------- verify
def _protected_problems(repo, man, auth_ref=None, include_protocol=True,
                        protocol_digest_only=False):
    """清单 vs 工作区：保护文件缺失/被改/目录内容变更（verify 的唯一判据实现）。

    抽成函数是为了让「未封印」状态也能查内容：否则「擦掉封印 + 改保护文件」
    只会得到 rc=4（未封印），篡改本身不可见（复审 9th N-01 第二层）。
    两处共用同一实现，杜绝口径分叉。
    """
    # 保护文件
    problems = []
    # F-07（复审 7th）：同一 (path,kind) 出现两次时，seal 全量遍历、verify 先到先得，
    # 后插的「影子条目」（exclude 掉检查器）就能让 verify 对真实篡改彻底失明。
    # 这里不再跳过重复，而是把重复本身记为问题。
    _seen_prot = set()
    try:
        _okrm, _rawrm = git_ok(repo, "rev-parse", "HEAD")
        _removed_names = set(_governance_removed(repo, _rawrm.strip(), auth_ref)[1]) if _okrm else set()
    except Exception:
        _removed_names = set()
    for entry in man.get("protected", []):
        if (entry.get("path"), entry.get("kind")) in _seen_prot:
            problems.append("清单里重复的保护单元（MANIFEST_DUPLICATE_ENTRY）：%s[%s]"
                            % (entry.get("path"), entry.get("kind")))
            continue
        _seen_prot.add((entry.get("path"), entry.get("kind")))
        # 9th N-03b：seal 侧对「治理记录点名的 removed 路径」是放过不存在的，
        # verify 侧却仍按「保护文件被删除」判 —— 于是 seal rc=0 封出的根被自己 verify 判 rc=2。
        # 两侧同口径：被 removed[] 点名的路径在这里也不要求存在（点名本身留在记录里可审计）。
        # 11th R11-01/R11-02：removed[] 豁免必须看「文件到底在不在」。
        # 只按名字豁免时，封印根里一条「不删文件」的空转记录就能让该路径封印后
        # 被任意改写而 verify 仍 rc=0；授权删除后把文件重建也能蒙过去。
        path = os.path.join(repo, entry["path"])
        if entry["path"] in _removed_names:
            # 唯一合法形态：路径在磁盘上确实不存在（授权删除）。exclude 不是豁免通道——
            # 它是「跳过 volatile 文件」的固定声明，不是「把某路径移出保护面」的授权。
            if not os.path.exists(path):
                continue
            problems.append(
                "removed[] 点名了仍存在且未删除的路径（REMOVED_STILL_PROTECTED）：%s"
                % entry["path"])
            continue
        if entry["kind"] == "file":
            if not os.path.exists(path):
                problems.append("保护文件被删除：%s" % entry["path"])
            elif sha256_file(path) != entry["sha256"]:
                problems.append("保护文件被修改：%s" % entry["path"])
        elif entry["kind"] == "tree":
            if not os.path.isdir(path):
                problems.append("保护目录被删除：%s" % entry["path"])
            else:
                digest, count = tree_digest(repo, entry["path"], entry.get("exclude"))
                if digest != entry["sha256"]:
                    _old_n = entry.get("files", -1)
                    # P3（复审 G4 残留）：文件数相同而摘要不同说「文件数 N→N」会误导，
                    # 改说「内容摘要不同」；数量真的变了才报增减。
                    if count == _old_n:
                        problems.append("保护目录内容变更：%s（文件数仍为 %d，内容摘要不同）"
                                        % (entry["path"], count))
                    else:
                        problems.append("保护目录内容变更：%s（文件数 %d→%d）"
                                        % (entry["path"], _old_n, count))
        elif entry["kind"] == "gdscript_protocol":
            # seal 侧不查协议语义：夹具/文档仓里的协议文件常是占位内容，
            # 语义判据属于 verify（内容漂移用摘要就能发现）。
            if include_protocol:
                problems.extend(check_run_gd(repo, entry, protocol_digest_only))
    return problems


def cmd_verify(repo, args, report):
    man_path = os.path.join(repo, MANIFEST_REL)
    trusted_path = os.path.join(repo, TRUSTED_REL)
    man = load_json(man_path)
    if not man:
        report["verdict"] = "fail"
        report["reasons"].append("缺少清单 %s（先跑 baseline 并提交）" % MANIFEST_REL)
        return 2

    # 复审 9th N-03a/N-06：形状门必须**先于**自摘要比对与封印状态判定执行，
    # 否则 self.path 被改名会先撞「检查器自身被修改」rc=5、盘符绝对路径会先撞摘要漂移，
    # 真正的清单结构问题反而被掩盖（不同状态给出互相矛盾的错误码）。
    _shape0 = _manifest_shape_problems(repo, man)
    if _shape0:
        report["verdict"] = "fail"
        report["reasons"].append(
            "清单结构不合法（MANIFEST_MISMATCH）：%s" % "；".join(_shape0[:5]))
        return 2

    # 自校验
    self_entry = man.get("self")
    # 复审 8th L-01：删掉 self 曾经等于「跳过 rc=5 自检」，零授权就关掉检查器自摘要比对。
    if isinstance(self_entry, dict) and self_entry:
        checker = os.path.join(repo, self_entry["path"])
        if not os.path.exists(checker) or sha256_file(checker) != self_entry["sha256"]:
            report["verdict"] = "fail"
            report["reasons"].append("检查器自身被修改（%s）" % self_entry["path"])
            return 5

    # D2：浅克隆无法证明「没有旧可信事实」，也不能证明根没被倒推 → 不得报告 sealed。
    if _is_shallow(repo):
        report["verdict"] = "fail"
        report["trusted_state"] = "unavailable"
        report["reasons"].append(
            "仓库是浅克隆（--depth），历史不完整，无法校验封印血统；"
            "请先 fetch 完整历史（SEAL_SHALLOW_HISTORY）")
        if args.require_sealed:
            return 4

    # 可信封印：以 HEAD 中的封印为准；工作区里改过但未提交的封印不生效
    wt_trusted = load_json(trusted_path)
    ok_head, head_raw = git_ok(repo, "show", "HEAD:%s" % TRUSTED_REL)
    head_trusted = None
    if ok_head:
        try:
            head_trusted = json.loads(head_raw)
        except ValueError:
            head_trusted = None

    man_digest = sha256_bytes(
        json.dumps(man, ensure_ascii=False, indent=2, sort_keys=True).encode("utf-8"))

    _ever_sealed = _trusted_ever_sealed(repo)
    if head_trusted is None:
        if _ever_sealed:
            # 9th N-01：删掉封印文件 ≠ 从未封印。
            report["trusted_state"] = "tampered-seal"
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印被抹除：历史中 %s 曾带 sealed_at，但 HEAD 里没有该文件；"
                "删除封印证据按篡改处理" % TRUSTED_REL)
        else:
            report["trusted_state"] = "unsealed"
            report["reasons"].append("未封印：HEAD 中没有 %s，历史也从未封印" % TRUSTED_REL)
    elif not head_trusted.get("sealed_at"):
        # sealed_at 为空有两种完全不同的处境，必须分开判（复审 8th B-01/L-02）：
        #  (a) 真正的首次初始化：没有 root，历史里也从没封过印 → 未封印（rc=4）。
        #  (b) 封印被抹除：root 还在，或历史里出现过可信根 → 这是删证据，rc=2。
        #      旧版的早退分支把 (b) 也当「未封印」，于是「封过印的仓只要清空
        #      sealed_at 再削弱清单」就能让 verify 从 rc=2 变成 rc=0。
        _root_now = str(head_trusted.get("trusted_governance_commit") or "").strip()
        try:
            _root_hist = str(_last_sealed_root(repo) or "").strip()
        except Exception:
            _root_hist = ""
        # 交付/安装候选：**必须显式声明**（install_candidate + parent_seal），
        # 不能靠「root 还在」之类可被清空/重指的信号推断 —— 9th N-01/N-07 就是
        # 清空 root、重指 root、或塞 15 个填充提交把证据推出窗口。
        # 声明之后仍要能对账：parent_seal 必须可达且其清单摘要与 trusted 记的一致，
        # 当前清单相对 parent_seal 的每一处保护面变化必须被 governance-changes 覆盖。
        if head_trusted.get("install_candidate") is True:
            _probs = []
            _parent = str(head_trusted.get("parent_seal") or "").strip()
            if not _parent:
                _probs.append("install_candidate 缺少 parent_seal")
            elif not git_ok(repo, "cat-file", "-e", _parent + "^{commit}")[0]:
                _probs.append("parent_seal %s 不可达（SEAL_LINEAGE_BROKEN）" % _parent[:12])
            elif _root_now != _parent:
                _probs.append("install_candidate 的 trusted_governance_commit 必须等于 parent_seal")
            else:
                _okpm, _pm_raw = git_ok(repo, "show", "%s:%s" % (_parent, MANIFEST_REL))
                _pm = None
                if _okpm:
                    try:
                        _pm = json.loads(_pm_raw)
                    except ValueError:
                        _pm = None
                if not isinstance(_pm, dict):
                    _probs.append("parent_seal %s 中没有可解析的清单" % _parent[:12])
                else:
                    if str(head_trusted.get("manifest_sha256") or "") != manifest_digest(_pm):
                        _probs.append("install_candidate 的 manifest_sha256 必须等于 parent_seal 的清单摘要")
                    _head = git(repo, "rev-parse", "HEAD").strip()
                    _op = _code_digests_at(repo, _parent, _pm)
                    _np = _code_digests_at(repo, _head, _pm)
                    _chg = sorted(set(_op) | set(_np))
                    _chg = [q for q in _chg if _op.get(q) != _np.get(q)]
                    _dl = [q for q in _chg if q not in _np]
                    _ct = [q for q in _chg if q in _np]
                    if _dl:
                        _okr, _rm = _governance_removed(repo, _head)
                        _bad = [q for q in _dl if q not in _rm]
                        if not _okr or _bad:
                            _probs.append("相对 parent_seal 删除的保护路径未在治理记录中点名：%s"
                                          % ", ".join((_bad or _dl)[:3]))
                    # 10th R10-04：只比文件内容会漏掉「清单里直接删一个单元」——
                    # 保护面 18→17 不动任何文件也能成为「干净安装候选」。
                    _units_p = {(str(x.get("path") or ""), str(x.get("kind") or ""))
                                for x in (_pm.get("protected") or []) if isinstance(x, dict)}
                    _units_c = {(str(x.get("path") or ""), str(x.get("kind") or ""))
                                for x in (man.get("protected") or []) if isinstance(x, dict)}
                    _gone = sorted(p for p, k in (_units_p - _units_c))
                    if _gone:
                        _okr3, _rm3 = _governance_removed(repo, _head)
                        _bad3 = [q for q in _gone if q not in _rm3]
                        if not _okr3 or _bad3:
                            _probs.append("相对 parent_seal 少了保护单元且未点名：%s"
                                          % ", ".join((_bad3 or _gone)[:3]))
                    if _ct:
                        _oka, _auth = _governance_change_auth(repo, _head)
                        _bad = [q for q in _ct if _auth.get(q) != _np.get(q)]
                        if not _oka or _bad:
                            _probs.append("相对 parent_seal 的保护面变化未被内容授权覆盖：%s"
                                          % ", ".join((_bad or _ct)[:3]))
            if _probs:
                report["trusted_state"] = "tampered-seal"
                report["verdict"] = "fail"
                report["reasons"].append(
                    "安装候选状态不成立（INSTALL_CANDIDATE_INVALID）：%s" % "；".join(_probs[:4]))
            else:
                report["trusted_state"] = "unsealed"
                report["verdict"] = "fail"
                report["reasons"].append(
                    "未封印：安装候选状态，继承 parent_seal %s，本仓尚未 seal"
                    % str(head_trusted.get("parent_seal") or "")[:12])
        elif str(head_trusted.get("reseal_of") or "").strip():
            # baseline 主动进入的重封印前置态（显式声明，不是推断）。
            # 10th R10-03：reseal_of 只是一行可手写的声明，不能让「清空 sealed_at」
            # 从 rc=2（篡改）降级成 rc=4（等待 seal）。判据：这个仓历史上封过印
            # 时，reseal_of 必须正是最后一次封印的根；不是就按篡改处理。
            _rs = str(head_trusted.get("reseal_of") or "").strip()
            if _root_now:
                # 11th R11-04：真 baseline 会把 root 清空。root 还在却又声明 reseal_of，
                # 就是在用一行声明把「封印被抹除」洗成「等待重封印」。
                report["trusted_state"] = "tampered-seal"
                report["verdict"] = "fail"
                report["reasons"].append(
                    "封印被抹除：声明 reseal_of 的同时仍保留 trusted_governance_commit=%s；"
                    "重封印前置态必须由 baseline 产生（root 为空）" % _root_now[:12])
            elif _ever_sealed and _rs != _root_hist:
                report["trusted_state"] = "tampered-seal"
                report["verdict"] = "fail"
                report["reasons"].append(
                    "封印被抹除：reseal_of=%s 与历史最后可信根 %s 不一致，"
                    "且历史上封印过；重封印声明不能用来清空封印证据"
                    % (_rs[:12], (_root_hist[:12] or "-")))
            else:
                report["trusted_state"] = "unsealed"
                report["verdict"] = "fail"
                report["reasons"].append(
                    "未封印：baseline 的重封印前置状态（reseal_of=%s），等待 seal" % _rs[:12])
        # 未声明候选状态时，不变量与具体根无关：历史上封印过 ⇒ 现在 sealed_at 为空就是被抹除，
        # 无论 root 是保留、清空、重指，还是配合 15 个填充提交（9th N-01/N-07）。
        elif _ever_sealed:
            report["trusted_state"] = "tampered-seal"
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印被抹除：HEAD 的 %s 缺少 sealed_at（当前根 %s，历史可信根 %s），"
                "但该仓历史上封印过；封印被清空不等于未封印，须按篡改处理"
                % (TRUSTED_REL, (_root_now[:12] or "-"), (_root_hist[:12] or "-")))
        elif _root_now or _root_hist:
            # 继承可信根但本仓未封印：交付/安装前的正常状态，但不是「校验通过」。
            report["trusted_state"] = "unsealed"
            report["verdict"] = "fail"
            report["reasons"].append(
                "未封印：继承可信根 %s，本仓尚未 seal（安装前置状态）"
                % ((_root_now or _root_hist)[:12]))
        else:
            report["trusted_state"] = "unsealed"
            report["verdict"] = "fail"
            report["reasons"].append(
                "未封印：这是首次初始化（无可信根、历史也无封印记录），允许正常 seal；"
                "但未封印状态不能作为「校验通过」返回")
    elif wt_trusted != head_trusted:
        report["trusted_state"] = "tampered-seal"
        report["verdict"] = "fail"
        report["reasons"].append("封印文件与 HEAD 不一致：未提交的封印或清单重建不生效（本地改写封印可被发现）")
    elif head_trusted.get("manifest_sha256") != man_digest:
        report["trusted_state"] = "tampered-manifest"
        report["verdict"] = "fail"
        report["reasons"].append("清单内容与封印摘要不一致（本地清单被改写）")
    else:
        commit = head_trusted.get("trusted_governance_commit") or ""
        report["trusted_governance_commit"] = commit
        if not commit:
            # 11th R11-05：sealed_at 在而 root 空 = 封印证据被剪掉，不是「未封印」。
            report["trusted_state"] = "tampered-seal"
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印被抹除：sealed_at 存在但 trusted_governance_commit 为空"
                "（可信状态不完整，按篡改处理）")
        else:
            # 11th R11-06：可信根必须是 HEAD 的祖先。否则「在侧支上写一条空转 removed
            # 记录、再把 root 指过去」就能让主干上的改动隐身（廉价门，不依赖身份）。
            _anc, _anc_out = git_ok(repo, "merge-base", "--is-ancestor", commit, "HEAD")
            if not _anc:
                report["trusted_state"] = "tampered-seal"
                report["verdict"] = "fail"
                report["reasons"].append(
                    "可信根 %s 不是 HEAD 的祖先（SEAL_ROOT_NOT_ANCESTOR）" % commit[:12])
            ok, committed = git_ok(repo, "show", "%s:%s" % (commit, MANIFEST_REL))
            if not ok:
                report["trusted_state"] = "unavailable"
                report["verdict"] = "fail"
                report["reasons"].append("可信提交 %s 中找不到清单" % commit[:12])
            else:
                try:
                    at_commit = json.loads(committed)
                except ValueError:
                    at_commit = None
                if at_commit is not None and manifest_digest(at_commit) != manifest_digest(man):
                    report["trusted_state"] = "drift"
                    report["verdict"] = "fail"
                    report["drift"] = {
                        "protected_changed": sorted(
                            {e["path"] for e in man.get("protected", [])}
                            ^ {e["path"] for e in at_commit.get("protected", [])}),
                    }
                    report["reasons"].append(
                        "清单与可信治理提交 %s 不一致：保护文件或清单被改过但未形成新的治理提交"
                        % commit[:12])
                elif report["verdict"] != "fail":
                    report["trusted_state"] = "sealed"

    # 未封印也要查内容：把「擦掉封印 + 改保护文件」从 rc=4（只是还没封印）
    # 升级成 rc=2（未授权改动保护面）。判据与封印态共用 _protected_problems。
    if report["trusted_state"] in ("unsealed", "tampered-seal"):
        _wp = _protected_problems(repo, man)
        if _wp:
            report["trusted_state"] = "tampered-manifest"
            report["reasons"].extend(_wp)

    if report["trusted_state"] != "sealed":
        report["verdict"] = "fail"
        if args.require_sealed:
            report["reasons"].append("严格模式要求已封印且与可信提交一致")
        return 2 if report["trusted_state"] in ("drift", "tampered-manifest",
                                                "tampered-seal") else 4

    # 复审 8th M-02：清单形状不合法（缺 kind、kind 与路径类型不符、self 不匹配）时
    # 逐条目访问会抛异常，verify 以 rc=1 崩栈返回 —— 不在文档化退出码集合内。
    _shape = _manifest_shape_problems(repo, man)
    if _shape:
        report["verdict"] = "fail"
        report["reasons"].append(
            "清单结构不合法（MANIFEST_MISMATCH）：%s" % "；".join(_shape[:5]))
        return 2

    problems = _protected_problems(
        repo, man, report.get("trusted_governance_commit") or None)
    report["protected_problems"] = problems
    if problems:
        report["verdict"] = "fail"
        report["reasons"].extend(problems)
        return 2

    if report["verdict"] == "fail":
        return 2
    if report["verdict"] != "fail":
        report["verdict"] = "ok"
        if report["trusted_state"] != "sealed":
            report["warnings"].append("未封印：本机只能证明「与清单一致」，不能证明「未被授权改动」")
    return 0


# ---------------------------------------------------------------- scope
def load_authorization(repo, fid, allow_live):
    path = os.path.join(repo, AUTH_DIR, "%s-auth.json" % fid)
    auth = load_json(path)
    if auth:
        return auth, "frozen"
    if not allow_live:
        return None, "missing"
    spec_rel = "docs/features/%s.json" % fid
    spec = load_json(os.path.join(repo, spec_rel))
    if not spec:
        return None, "no-spec"
    return {
        "schema": SCHEMA_AUTH,
        "feature": fid,
        "base_commit": git(repo, "rev-parse", "HEAD").strip(),
        "allowed_paths": spec.get("allowed_paths") or [],
        "spec_digest": "live",
        "spec_files": [spec_rel],
        "frozen_at": None,
        "frozen_by": "live-spec(UNFROZEN)",
    }, "unfrozen"


def collect_changes(repo, base):
    """返回 [(status, path, extra)]，合并已提交、暂存、未跟踪（含被忽略）。"""
    out = []
    rc, txt, _ = run(["git", "diff", "--name-status", "-M", "%s..HEAD" % base], repo)
    if rc == 0:
        for line in txt.splitlines():
            parts = line.split("\t")
            if len(parts) >= 3 and parts[0].startswith("R"):
                out.append((parts[0], norm_rel(parts[2]), norm_rel(parts[1])))
            elif len(parts) >= 2:
                out.append((parts[0], norm_rel(parts[1]), None))

    rc, txt, _ = run(["git", "status", "--porcelain=v1", "-uall"], repo)
    if rc == 0:
        for line in txt.splitlines():
            xy, path = line[:2], line[3:]
            if " -> " in path:
                old, new = path.split(" -> ", 1)
                out.append(("R-status", norm_rel(new.strip('"')), norm_rel(old.strip('"'))))
            else:
                out.append((xy.strip() or "??", norm_rel(path.strip('"')), None))

    rc, txt, _ = run(["git", "ls-files", "--others", "--ignored", "--exclude-standard", "--directory"], repo)
    ignored = []
    if rc == 0:
        for line in txt.splitlines():
            p = norm_rel(line.strip())
            if p and not p.startswith(".godot/") and p != ".godot":
                ignored.append(p)
    seen, uniq = set(), []
    for c in out:
        key = (c[0], c[1])
        if key in seen:
            continue
        seen.add(key)
        uniq.append(c)
    return uniq, ignored


def cmd_scope(repo, args, report):
    fid = args.feature
    auth, state = load_authorization(repo, fid, args.allow_live_spec)
    report["authorization"] = state
    if auth is None:
        report["verdict"] = "fail"
        report["reasons"].append("任务授权未冻结：缺少 %s/%s-auth.json" % (AUTH_DIR, fid))
        return 8
    report["base_commit"] = auth.get("base_commit")
    report["allowed_paths"] = auth.get("allowed_paths") or []

    if state == "frozen":
        # P1-05/P1-08：授权面与基线必须锚在冻结数据（合同 + feature-list）上，
        # 不能由 auth 自证；不一致即拒绝，不给 scope 留自我扩权通道。
        anchor = auth_scope_problems(repo, fid, auth) + frozen_anchor_problems(
            repo, fid, feature_entry(repo, fid))
        if anchor:
            report["verdict"] = "fail"
            report["reasons"].extend(anchor)
            return 8

        digest_parts = []
        for rel in auth.get("spec_files") or []:
            full = os.path.join(repo, rel)
            digest_parts.append("%s\0%s" % (rel, sha256_file(full) if os.path.exists(full) else "MISSING"))
        got = sha256_bytes("\n".join(digest_parts).encode("utf-8"))
        if got != auth.get("spec_digest"):
            report["verdict"] = "fail"
            report["reasons"].append("任务规格在冻结后被修改（spec_digest 不符）")
            return 8
    elif not args.allow_live_spec:
        report["verdict"] = "fail"
        report["reasons"].append("授权未冻结，且未给 --allow-live-spec")
        return 8
    else:
        report["warnings"].append("使用实时 Feature JSON 作为授权依据（未冻结），结果不作为验收证据")

    changes, ignored = collect_changes(repo, audit_base(repo, fid, feature_entry(repo, fid)))
    report["changes"] = len(changes)

    allowed_patterns = auth["allowed_paths"]
    # 受控可变：状态机/证据生成器/检查器自己写的文件，不属于路径授权范围
    # （docs/feature-list.json、docs/progress.md、docs/evidence/** …），否则任何任务都会被自己的状态记录判成越界
    man = load_json(os.path.join(repo, MANIFEST_REL)) or {}
    controlled_globs = [e.get("path", "") for e in man.get("controlled", [])] + ["docs/evidence/**"]
    allowed_hits, violations, controlled = [], [], []
    for status, path, old in changes:
        if any_glob(path, controlled_globs):
            controlled.append(path)
            continue
        for one in [p for p in (path, old) if p]:
            if any_glob(one, allowed_patterns):
                allowed_hits.append(one)
            else:
                violations.append({"status": status, "path": one, "why": "不在允许路径内"})
        full = os.path.join(repo, path)
        if os.path.islink(full):
            violations.append({"status": status, "path": path,
                               "why": "符号链接绕过路径检查"})

    # 大小写碰撞：与受保护路径仅差大小写
    protected_keys = {case_key(e["path"]) for e in man.get("protected", [])}
    for status, path, _old in changes:
        norm = case_key(path)
        if norm in protected_keys and norm != path.lower():
            violations.append({"status": status, "path": path,
                               "why": "与受保护路径仅大小写不同"})

    allow_untracked = args.allowed_untracked
    if allow_untracked is None:
        allow_untracked = (man.get("policy") or {}).get("allowed_untracked") or []
    for p in ignored:
        if not any_glob(p, allow_untracked):
            violations.append({"status": "ignored", "path": p,
                               "why": "被 .gitignore 忽略但仍需显式列入 allowed_untracked（gitignore ≠ 授权）"})

    report["allowed"] = sorted(set(allowed_hits))
    report["controlled"] = sorted(set(controlled))
    report["violations"] = violations
    if violations:
        report["verdict"] = "fail"
        report["reasons"].append("超出允许范围 %d 处" % len(violations))
        return 3
    if state != "frozen":
        report["warnings"].append("未冻结授权不作为验收依据")
    report["verdict"] = "ok"
    return 0


# ---------------------------------------------------------------- status
def cmd_status(repo, args, report):
    man = load_json(os.path.join(repo, MANIFEST_REL)) or {}
    problems = []
    branch = git(repo, "rev-parse", "--abbrev-ref", "HEAD").strip()
    report["branch"] = branch
    want_branch = (man.get("repo") or {}).get("branch")
    if want_branch and branch != want_branch:
        problems.append("当前分支 %s，清单记录为 %s" % (branch, want_branch))

    ok, stash = git_ok(repo, "stash", "list")
    if ok and stash.strip():
        problems.append("存在 stash 条目（可能藏有越权改动）")

    ok, remote = git_ok(repo, "remote", "get-url", "origin")
    want_remote = (man.get("repo") or {}).get("remote")
    if want_remote and (not ok or remote.strip() != want_remote):
        problems.append("远端地址与清单记录不一致")

    report["problems"] = problems
    if problems:
        report["verdict"] = "fail"
        report["reasons"].extend(problems)
        return 6
    report["verdict"] = "ok"
    return 0


# ---------------------------------------------------------------- baseline / seal / freeze
def cmd_baseline(repo, args, report):
    # F6：浅克隆里历史不完整，重建出来的清单无法与旧根比对，且会把「清单被改」
    # 误报成检查器自改。直接拒绝，要求先 fetch 完整历史。
    if _is_shallow(repo):
        report["verdict"] = "fail"
        report["reasons"].append(
            "仓库是浅克隆（--depth），历史不完整，禁止 baseline；请先 fetch 完整历史（BASELINE_SHALLOW_HISTORY）")
        return 9
    if not args.authorized_by or not args.reason:
        report["verdict"] = "fail"
        report["reasons"].append("重建清单需要 --authorized-by 与 --reason（治理动作）")
        return 7
    # 传入现有清单：条目上的 exclude（把某路径移出保护面的显式声明）必须在重建后保留，
    # 否则「加 exclude 缩保护面」的合法通道一跑 baseline 就被抹掉。
    man = build_manifest(repo)
    dump_json(os.path.join(repo, MANIFEST_REL), man)

    trusted_path = os.path.join(repo, TRUSTED_REL)
    prev = load_json(trusted_path) or {}
    # 连续两次 baseline（例如第一次 seal 被拒后重来）不能把血统提示抹掉：
    # root 已空时沿用上一次的 previous_root，否则 seal 会把「重封印」误判成「血统被擦除」。
    prev_root = (str(prev.get("trusted_governance_commit") or "").strip()
                 or str(prev.get("previous_root") or "").strip() or None)
    dump_json(trusted_path, {
        "schema": SCHEMA_TRUSTED,
        "manifest_sha256": sha256_bytes(
            json.dumps(man, ensure_ascii=False, indent=2, sort_keys=True).encode("utf-8")),
        # G-021-B：baseline 不再抹掉血统锚点。封印根仍由 seal 写入；这里只留「上一次的根」，
        # 供 seal 做继承校验，不改变 verify 的既有语义（清单变了就仍要重封印）。
        "previous_root": prev_root,
        # G2（复审 v9）：标记「这是 baseline 主动进入的重封印态」。seal 只认这个字段，
        # 手改 trusted 清空根（保留 previous_root）不再能重锚封印。
        "reseal_of": prev_root,
        "trusted_governance_commit": None,
        "sealed_at": None,
        "sealed_by": None,
        "note": "封印（seal）前不得作为可信依据",
    })
    # H-01（复审 8th）：baseline 是治理动作（要求 --authorized-by/--reason），
    # 它重建清单 = 声明「这些受保护文件的新内容已获授权」。以前它只写 baseline-log，
    # 于是交付物按自身安装链 seal 必然 rc=9 SEAL_PROTECTED_REANCHOR，除非 Owner
    # 手写一份仓内根本没有的 governance-changes 记录 —— 安装链不可复现。
    # 现在 baseline 自己落一条内容授权记录（含 removed[]），seal 才能接上。
    # 复审 9th N-02：这个开关本身就是自签通道 —— 谁能跑 baseline 谁能给自己发授权，
    # SEAL_PROTECTED_REANCHOR 直接失效。已整块删除；安装链自包含靠交付自带的那条记录。
    # 复审 9th N-02：这里曾有「baseline 自动落内容授权」的实现（v15 用 --record-authorization
    # 显式开关暴露它）。任何人能跑 baseline 就能给自己发授权，SEAL_PROTECTED_REANCHOR 直接失效，
    # 故整块删除；安装链的自包含靠交付自带的那条服务器无关记录 + Owner 亲自执行 seal。

    log = os.path.join(repo, BASELINE_LOG)
    os.makedirs(os.path.dirname(log), exist_ok=True)
    with open(log, "a", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps({
            "at": now_iso(), "by": args.authorized_by, "reason": args.reason,
            "head": man["repo"]["head"],
            "head_at_generation": man["repo"].get("head_at_generation") or man["repo"]["head"],
            "protected": len(man["protected"]),
            "manifest_sha256": load_json(trusted_path)["manifest_sha256"],
            "rule_version": RULE_VERSION,
        }, ensure_ascii=False, sort_keys=True) + "\n")
    report["verdict"] = "ok"
    report["reasons"].append("清单已重建，记住：必须提交后用 seal 封印")
    report["protected_entries"] = len(man["protected"])
    return 0


def _all_sealed_roots(repo):
    """历史里出现过的全部可信根（去重，最新在前）。用于拒绝「可信根回退」。"""
    ok, out = git_ok(repo, "log", "--format=%H", "--max-count=2000", "--", TRUSTED_REL)
    if not ok:
        return []
    seen, roots = set(), []
    for sha in out.split():
        ok2, raw = git_ok(repo, "show", "%s:%s" % (sha, TRUSTED_REL))
        if not ok2:
            continue
        try:
            doc = json.loads(raw)
        except ValueError:
            continue
        if not isinstance(doc, dict):
            continue
        for key in ("trusted_governance_commit", "previous_root"):
            r = str(doc.get(key) or "").strip()
            if r and r not in seen:
                seen.add(r)
                roots.append(r)
    return roots


def _last_sealed_root(repo):
    """G-021-B：从 trusted.json 的 Git 历史里取最近一次**真正封印**的根。

    只认 root 非空的 blob：`baseline` 会把 root 清空并只写 `previous_root`，所以重建清单
    本身不会产生锚点。真正的防倒推由 `cmd_seal` 的「历史并集单调性」负责（见
    `_rev_union`）：锚点可以被指早，但历史里出现过的 revision 不会凭空消失。
    只读、回溯上限 2000 个提交，找不到返回空串（按「从未封印」处理）。
    """
    ok, out = git_ok(repo, "log", "--format=%H", "--max-count=2000", "--", TRUSTED_REL)
    if not ok:
        return ""
    for sha in out.split():
        ok2, raw = git_ok(repo, "show", "%s:%s" % (sha, TRUSTED_REL))
        if not ok2:
            continue
        try:
            doc = json.loads(raw)
        except ValueError:
            continue
        if not isinstance(doc, dict):
            continue
        root = str(doc.get("trusted_governance_commit") or "").strip()
        # 只认非空 root：`baseline` 写入的 blob 里 root 是空串（只带 previous_root），
        # 因此不会被误当锚点；历史上任何一个真正写过的根都会被认到。
        if root:
            return root
    return ""


def _rev_union(repo, rel, limit=400):
    """G-021-B：把某个历史文件在**全部历史提交**里出现过的条目并起来。

    这是与锚点无关的单调性依据：无论攻击者把 trusted.json 的根指到哪个提交，
    「历史上曾经存在过的 revision / 白名单条目」都不能凭空消失。
    返回 (found, {tx_id: (feature, evidence, sha256)})；文件从未出现过则 found=False。
    """
    ok, out = git_ok(repo, "log", "--format=%H", "--max-count=%d" % limit, "--", rel)
    if not ok:
        return False, {}
    shas = out.split()
    # 关键：**永远**额外读一次该路径最早的那一版。
    # `--max-count` 只限制「改过这个文件的提交」数（填充空提交不起作用），但攻击者可以
    # 反复重写该文件把创始版本挤出窗口；把最早版本无条件并入，窗口就只影响「多快」，
    # 不影响「能不能看见 7 条历史事实」。
    # 注意：不能用 `--reverse --max-count=1` —— max-count 先截「最新」再反转，
    # 拿到的是最新一版。必须整段反转后取第一行。
    ok_old, out_old = git_ok(repo, "log", "--reverse", "--format=%H", "--", rel)
    if ok_old:
        for sha in out_old.split()[:1]:
            if sha not in shas:
                shas.append(sha)
    found = False
    union = {}
    variants = {}
    # 必须**从旧到新**遍历：`setdefault` 才能锁住「最早写下的那一版」。
    # 之前按 git log 默认的新→旧遍历 + setdefault，留下的是最新一版——攻击者只要
    # 在同一 tx 上把摘要改成洗白后的值，并集里就只剩洗白值，改写检测永远不触发。
    for sha in list(reversed(shas)):
        ok2, raw = git_ok(repo, "show", "%s:%s" % (sha, rel))
        if not ok2:
            continue
        try:
            doc = json.loads(raw)
        except ValueError:
            continue
        revs = doc.get("revisions") if isinstance(doc, dict) else None
        if not isinstance(revs, list):
            continue
        found = True
        for r in revs:
            if not isinstance(r, dict):
                continue
            tx = str(r.get("tx_id") or "")
            if not tx:
                continue
            val = (str(r.get("feature") or ""), str(r.get("evidence") or ""),
                   str(r.get("evidence_sha256") or ""))
            union.setdefault(tx, val)
            variants.setdefault(tx, set()).add(val)
    return found, union, variants


def _revocation_records(repo, head):
    """读撤销授权记录；返回 (recs, bad_lines)。

    F7：不带 authorized_by/reason 的行以前被 `except ValueError: continue` 静默吞掉，
    坏一行就等于「这条撤销不存在」，却能顺带让整份文件看起来「有授权」。现在坏行
    单独返回，调用方 fail-closed。
    """
    recs, bad = {}, []
    ok_rev, rev_raw = git_ok(repo, "show", "%s:%s" % (head, REVOCATIONS_REL))
    if not ok_rev:
        return recs, bad
    for line in rev_raw.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
        except ValueError:
            bad.append(line[:60])
            continue
        if not isinstance(d, dict) or not str(d.get("tx_id") or ""):
            bad.append(line[:60])
            continue
        recs[str(d["tx_id"])] = d
    return recs, bad


_MANIFEST_VOLATILE = ("head", "head_at_generation", "generated_at",
                     "generated_by", "tool", "generated", "updated_at", "note",
                     # `repo` 是环境元数据：head/branch/remote 都随安装与检出环境变化
                     # （安装链会把 origin 指到新的安装路径）。它是 status 的**提示**判据，
                     # 不是授权事实来源；复审 7th F-08（改写 repo.remote 让 status 不再报
                     # 远端不一致）作为 accepted-design 残余记录，不纳入继承门。
                     "repo",
                     # `self` = check_guard.py 自身的摘要，属于保护内容的派生物：
                     # 代码变更由内容授权判据负责，这里再比一次会把合法升级判成篡改。
                     "self")


_VALID_KINDS = ("file", "tree", "gdscript_protocol")


def _manifest_shape_problems(repo, man, auth_ref=None):
    """清单的结构不变量：条目字段齐全、路径存在且类型匹配、self 摘要对应检查器自身。

    复审 8th M-02/L-01：seal 能封出 verify 校验不了的清单（缺 kind → verify KeyError；
    kind=file 指向目录 → PermissionError），也能零授权删掉 self 让 rc=5 自检静默消失。
    根因是判据只比「已有条目」的字段差，新增条目与整键删除都绕过。
    """
    out = []
    if not isinstance(man, dict) or not isinstance(man.get("protected"), list):
        return ["清单缺少 protected 数组"]
    self_doc = man.get("self")
    if not (isinstance(self_doc, dict) and str(self_doc.get("sha256") or "").strip()):
        # 10th R10-05：verify 曾放行「无 self」的清单（等于关掉检查器自检），seal 却拒绝。
        # 只有「历史清单本来就从未带 self」的旧夹具才允许无 self。
        if _manifest_had_self(repo):
            out.append("清单的 self 自摘要被删除（历史清单带过 self）")
    if isinstance(self_doc, dict) and str(self_doc.get("sha256") or "").strip():
        # 9th N-03a：self.sha256 是按「固定检查器路径」算的，self.path 却从不校验，
        # 于是把 self.path 指向别的受保护文件就能封出 verify 自己判 rc=5 的根。
        if str(self_doc.get("path") or "").strip() != CHECKER_REL:
            out.append("清单 self.path=%r 不是检查器自身（应为 %s）"
                       % (self_doc.get("path"), CHECKER_REL))
        # self.sha256 与磁盘不一致**不**在这里判：那是「检查器自身被修改」的专用语义
        # （verify rc=5），压进形状门会把它降级成 MANIFEST_MISMATCH（rc=2），
        # 让 test_checker_modified 这类回归失去区分度（9th N-03a 修正的边界）。
        if not os.path.exists(os.path.join(repo, "tools", "governance", "check_guard.py")):
            out.append("无法读取检查器自身（tools/governance/check_guard.py）")
    # 被治理记录逐条点名移除的路径允许不存在（与 SEAL_PROTECTED_MISSING 同口径）。
    # 10th R10-01：形状门同样不能在 HEAD 上读 removed[] —— 那条记录本身不受保护，
    # 往 governance-changes.jsonl 追加一行就能让任意路径「合法地不存在」。只在封印根上读。
    try:
        _okrm, _rawrm = git_ok(repo, "rev-parse", "HEAD")
        _root = auth_ref
        if _root is None:
            _okt, _rawt = git_ok(repo, "show", "HEAD:%s" % TRUSTED_REL)
            if _okt:
                try:
                    _root = str(json.loads(_rawt).get("trusted_governance_commit") or "").strip()
                except ValueError:
                    _root = ""
        removed = set(_governance_removed(repo, _rawrm.strip(), _root or None)[1]) if _okrm else set()
    except Exception:
        removed = set()
    # 12th R12-01/R12-03：exclude 是「跳过 volatile 文件」的固定声明，不是豁免开关。
    # 只允许出现在 tools/governance 树上、只允许点名 guard_manifest.json / trusted.json；
    # 其它任何写法一律非法。另需保护面下限：检查器自身必须在保护面里，否则「零保护」也能封。
    # 12th R12-03：保护面下限 = 磁盘事实。凡是**磁盘上存在**的静态受保护文件/目录，
    # 清单必须包含它；唯一合法的「消失」是文件被真正删除（并在 removed[] 里点名）。
    # 这样 protected:[] 或「靠授权记录把活文件移出保护面」都封不出去。
    _paths = {str((e or {}).get("path") or "").strip()
              for e in man.get("protected") or [] if isinstance(e, dict)}
    for _rel in (_static_surface(files_only=True) + _static_surface(files_only=False)
                 + list(_FLOOR_EXTRA_FILES)):
        if _rel == CHECKER_REL:
            continue          # 检查器由 self.sha256 单独保护（rc=5 语义）
        if os.path.exists(os.path.join(repo, _rel)) and _rel not in _paths:
            out.append("保护面缺少磁盘上仍存在的静态受保护路径（拒绝裁剪式封印）：%s" % _rel)
    for e in man.get("protected") or []:
        if not isinstance(e, dict):
            out.append("保护条目不是对象：%r" % (e,))
            continue
        rel = str(e.get("path") or "").strip()
        kind = e.get("kind")
        if not rel:
            out.append("保护条目缺少 path")
            continue
        # 9th N-06：Windows 盘符路径（C:/...）能绕过裸「/」判据，os.path.join 之后
        # 指向仓外真实文件，verify 会去哈希仓外内容而不是报形状错误。
        _drive = bool(re.match(r"^[A-Za-z]:", rel))
        if (_drive or rel.startswith("/") or rel.startswith("\\")
                or ".." in rel.replace("\\", "/").split("/")):
            out.append("保护条目路径非法（绝对路径或含 ..）：%s" % rel)
            continue
        if kind not in _VALID_KINDS:
            out.append("保护条目 kind=%r 非法（必须是 %s）：%s"
                       % (kind, "/".join(_VALID_KINDS), rel))
            continue
        _exc_raw = e.get("exclude")
        if _exc_raw is not None and not isinstance(_exc_raw, list):
            out.append("条目的 exclude 必须是数组：%s" % rel)
        elif isinstance(_exc_raw, list) and _exc_raw:
            _allowed = [MANIFEST_REL, TRUSTED_REL] if (kind == "tree" and rel == "tools/governance") else []
            _vals = [str(x) for x in _exc_raw]
            if len(set(_vals)) != len(_vals):
                out.append("条目的 exclude 有重复项：%s" % rel)
            elif not all(v for v in _vals):
                out.append("条目的 exclude 含空字符串：%s" % rel)
            elif any(v not in _allowed for v in _vals):
                out.append("条目的 exclude 非法（只允许 tools/governance 树点名 %s）：%s %r"
                           % (" / ".join(_allowed), rel, _exc_raw))
        if rel in removed and not os.path.exists(os.path.join(repo, rel)):
            continue
        full = os.path.join(repo, rel)
        if kind == "file" or kind == "gdscript_protocol":
            if os.path.isdir(full):
                out.append("保护条目标为 %s 但路径是目录：%s" % (kind, rel))
            elif not os.path.exists(full):
                out.append("保护条目点名的路径不存在：%s" % rel)
        elif kind == "tree":
            if "files" in e:
                _files_n = e.get("files")
                # bool 是 int 的子类；null 会被当成「没写」而关掉文件数漂移检查
                if isinstance(_files_n, bool) or not isinstance(_files_n, int):
                    out.append("tree 单元的 files 必须是整数（当前 %r）：%s" % (_files_n, rel))
            if os.path.exists(full) and not os.path.isdir(full):
                out.append("保护条目标为 tree 但路径是文件：%s" % rel)
            elif not os.path.isdir(full):
                out.append("保护条目点名的目录不存在：%s" % rel)
    return out


def _trusted_ever_sealed(repo):
    """这个仓的历史上，trusted.json 是否曾经带过非空 sealed_at？

    复审 9th N-01/N-07：只扫最近 15 个版本是错的（15 个填充提交就能把证据推出窗口），
    而且清空 root/重指 root/删除 trusted 都能绕过「root 还在」的判据。
    真正的不变量与具体根无关：**封印这件事一旦发生过，就不可能再变回未封印**。
    用 git log -G 扫全部历史里出现过的 sealed_at 非空版本，成本是一次子进程。
    """
    ok, out = git_ok(repo, "log", "--format=%H", "-G",
                     '"sealed_at"[[:space:]]*:[[:space:]]*"[0-9]', "--", TRUSTED_REL)
    if not ok:
        return False
    return bool([x for x in out.split() if x.strip()])


def _manifest_had_self(repo):
    """清单历史上是否带过 self 自摘要（用于判定「删 self」是篡改还是老夹具）。"""
    ok, out = git_ok(repo, "log", "--format=%H", "--max-count=20", "--", MANIFEST_REL)
    if not ok:
        return False
    for sha in [x.strip() for x in out.split() if x.strip()]:
        okj, raw = git_ok(repo, "show", "%s:%s" % (sha, MANIFEST_REL))
        if not okj:
            continue
        try:
            d = json.loads(raw) or {}
        except ValueError:
            continue
        if isinstance(d.get("self"), dict) and str(d["self"].get("sha256") or "").strip():
            return True
    return False


def _dup_units(man):
    """清单里重复的 (path, kind) 单元（复审 7th F-07）。

    重复同键条目会让 seal 全量遍历、verify 只认先到先得，形成「后插一条 exclude 掉
    检查器的影子 tree 条目」这种遮蔽攻击面。清单本身不允许重复键。
    """
    seen, dup = set(), []
    for e in (man.get("protected") or []):
        if not isinstance(e, dict):
            continue
        k = (str(e.get("path") or ""), str(e.get("kind") or "file"))
        if k in seen:
            dup.append(k)
        seen.add(k)
    return dup


def _missing_protected(repo, man):
    """清单点名的受保护路径在当前工作区不存在（复审 7th F-09）。

    seal 若允许封印「清单引用已删文件」态，产出的是 verify 自己判 rc=2 的封印态——
    封印事实与自检结论互相矛盾，等于制造一个不可用的可信根。
    """
    out = []
    for e in (man.get("protected") or []):
        if not isinstance(e, dict):
            continue
        rel = norm_rel(str(e.get("path") or ""))
        if not rel:
            continue
        _p = os.path.join(repo, rel)
        if str(e.get("kind") or "file") in ("dir", "tree"):
            if not os.path.isdir(_p):
                out.append(rel)
        elif not os.path.exists(_p):
            out.append(rel)
    return out


def _entry_field_diff(old_doc, new_doc):
    """两个清单里同 (path,kind) 条目的**非派生**字段差异（复审 7th F-07）。"""
    def _m(doc):
        out = {}
        for e in ((doc or {}).get("protected") or []):
            if isinstance(e, dict):
                out[(str(e.get("path") or ""), str(e.get("kind") or "file"))] = e
        return out
    a, b = _m(old_doc), _m(new_doc)
    out = []
    for k in sorted(set(a) & set(b)):
        for key in sorted(set(a[k]) | set(b[k])):
            # 派生量按文件算；class/rule_version/protocol 已进 `_unit()` 走缩减判据，
            # 这里不重复判（否则会盖掉更准确的 SEAL_PROTECTED_SHRINK 措辞）。
            if key in ("sha256", "files", "class", "rule_version", "protocol"):
                continue
            if json.dumps(a[k].get(key), sort_keys=True, default=str) != \
                    json.dumps(b[k].get(key), sort_keys=True, default=str):
                out.append("%s[%s].%s" % (k[0], k[1], key))
    return out


def _manifest_regen_diff(repo, man):
    """清单是否等于 `build_manifest` 的再生成结果（复审 7th F-07）。

    清单是**派生文档**：baseline 由代码与策略生成。允许出现「与再生成结果不一致」的手改，
    等于允许攻击者改写任何不进内容摘要的字段（条目 class/rule_version、gdscript 的
    blocks/arms/suite_names/const_preloads、policy.allowed_untracked…）来关掉判据。
    这里逐条比对（忽略 sha256/files 这类由文件派生的量，也忽略易变元数据）。
    """
    try:
        regen = build_manifest(repo)
    except Exception as exc:                      # 生成失败 → 不能证明一致，按不一致处理
        return ["<regen failed: %s>" % exc]

    def _unit_map(doc):
        out = {}
        for e in (doc.get("protected") or []):
            if not isinstance(e, dict):
                continue
            out[(str(e.get("path") or ""), str(e.get("kind") or "file"))] = e
        return out

    diffs = []
    a, b = _unit_map(man), _unit_map(regen)
    for k in sorted(set(a) | set(b)):
        ea, eb = a.get(k), b.get(k)
        if ea is None or eb is None:
            diffs.append("%s[%s]:条目缺失" % (k[0], k[1]))
            continue
        for key in sorted(set(ea) | set(eb)):
            if key in ("sha256", "files"):
                continue
            if json.dumps(ea.get(key), sort_keys=True, default=str) != \
                    json.dumps(eb.get(key), sort_keys=True, default=str):
                diffs.append("%s[%s].%s" % (k[0], k[1], key))
    sa, sb = _manifest_semantic(man), _manifest_semantic(regen)
    for key in sorted(set(sa) | set(sb)):
        if json.dumps(sa.get(key), sort_keys=True, default=str) != \
                json.dumps(sb.get(key), sort_keys=True, default=str):
            diffs.append("顶层." + key)
    return diffs


def _manifest_semantic(doc):
    """清单的语义投影：去掉每次生成必然变动的元数据，保留所有判据相关字段。

    F-01（复审 6th）：`controlled` / `policy` / 条目 `class`、`rule_version` 这类字段
    不进内容摘要，改动它们能静默改变路径守卫作用域，因此必须与 `protected` 同等对待。
    """
    out = {}
    if not isinstance(doc, dict):
        return out
    for k, v in doc.items():
        # `protected` 的变化由单元集合 + 内容授权判据负责：新增受保护条目是正常动作，
        # 不该反过来要求「清单内容授权」（否则正常开发会被判非法）。条目内部的所有
        # 非派生字段已并入 `_unit()` 单元键，走同一套缩减/点名判据。
        if k in _MANIFEST_VOLATILE or k == "protected":
            continue
        out[str(k)] = v
    return json.loads(json.dumps(out, ensure_ascii=False, sort_keys=True, default=str))


def _reseal_authorized(repo, head, reseal_of):
    """S2（复审 4th）：重锚可信根必须有显式 Owner 授权记录。

    `baseline-log.jsonl` 是仓内可写文件，任何人都能伪造一行 {head, manifest_sha256}
    让「根被清空」看起来像 baseline 写的。因此本函数要求治理变更记录里另有**点名**
    本次重封印的一条：`reseal_from`（= 历史最近封印根）+ `manifest_sha256`（= 当前清单
    摘要）+ `authorized_by` + `reason`。仓内证据无法证明「谁」，但这条记录让重锚成为
    可审计动作：audit 会把它作为一条事实输出，Owner 可据根 SHA 做仓外核对。
    """
    if not reseal_of:
        return False
    ok, raw = git_ok(repo, "show", "%s:%s" % (head, GOVERNANCE_CHANGES_REL))
    if not ok:
        return False
    try:
        tdoc = load_json(os.path.join(repo, TRUSTED_REL)) or {}
    except Exception:
        return False
    want = str(tdoc.get("manifest_sha256") or "")
    if not want:
        return False
    for line in raw.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
        except ValueError:
            return False
        if not isinstance(d, dict):
            return False
        rf = str(d.get("reseal_from") or "").strip()
        if not rf:
            continue
        if not str(d.get("authorized_by") or "").strip() or not str(d.get("reason") or "").strip():
            return False
        # F-04（复审 6th）：前缀匹配让 "37fc"/"37fc…deadbeef" 与精确根无法区分——只认精确值。
        # 记录里必须写完整 40 位 SHA（`git rev-parse` 的原样输出）。
        if rf != str(reseal_of).strip() or len(rf) < 40:
            continue
        if str(d.get("manifest_sha256") or "") != want:
            continue
        return True
    return False


def _baseline_record_ok(repo, head, reseal_of):
    """G2：确认「重封印态」是 baseline 写出来的，而不是手改 trusted.json。

    要求 baseline-log 里存在一条记录：manifest_sha256 与当前 trusted/manifest 一致，
    且其 head 是 HEAD 的祖先（baseline 先于 seal，中间通常还会有一个提交）。
    """
    if not reseal_of:
        return False
    try:
        tdoc = load_json(os.path.join(repo, TRUSTED_REL)) or {}
    except Exception:
        return False
    want = str(tdoc.get("manifest_sha256") or "")
    if not want:
        return False
    path = os.path.join(repo, BASELINE_LOG)
    if not os.path.exists(path):
        return False
    hd = git_ok(repo, "rev-parse", head)[1].strip()
    with io.open(path, encoding="utf-8", errors="replace") as _fh:
        _lines = _fh.read().splitlines()
    for line in _lines:
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if not isinstance(d, dict):
            continue
        if str(d.get("manifest_sha256") or "") != want:
            continue
        rec_head = str(d.get("head_at_generation") or d.get("head") or "")
        if not rec_head:
            continue
        if rec_head == hd or git_ok(repo, "merge-base", "--is-ancestor", rec_head, hd)[0]:
            return True
    return False


CODE_SUFFIXES = (".py", ".sh", ".ps1", ".bat")


# 治理域里带**专属单调性判据**的数据/证据文件：不参与「按内容重锚」比较，
# 否则撤销白名单条目（合法通道）会被误判成受保护代码被改。
_GOV_DATA_SKIP = (
    "tools/governance/guard_manifest.json",
    "tools/governance/trusted.json",
    "tools/governance/legacy-revisions.json",
    "tools/governance/revocations.jsonl",
    "tools/governance/governance-changes.jsonl",
    "tools/governance/authorization-index.json",
)


def _code_digests_at(repo, sha, manifest_doc):
    """列出某提交下、旧清单认定为受保护范围内的**代码文件**及其 sha256。

    目录条目（如 tools/governance）按文件展开；只关心可执行/可加载的源码后缀。
    数据文件（legacy-revisions.json、revocations.jsonl）另有单调性判据，不在此列。
    """
    out = {}
    for e in (manifest_doc.get("protected") or []):
        if not isinstance(e, dict):
            continue
        rel = norm_rel(str(e.get("path") or ""))
        if not rel:
            continue
        _kind = str(e.get("kind") or "file")
        _excl = [norm_rel(str(x)) for x in (e.get("exclude") or []) if isinstance(x, str)]
        if _kind in ("dir", "tree"):
            ok_ls, ls = git_ok(repo, "ls-tree", "-r", "--name-only", sha, "--", rel)
            if not ok_ls:
                continue
            paths = [norm_rel(p.strip()) for p in ls.splitlines() if p.strip()]
        else:
            # G1（复审 v9）：受保护条目**不按后缀过滤**。文档（.md）、CI 工作流（.yml）、
            # GDScript 测试载体（gdscript_protocol）同样是保护面，之前只认 .py/.sh，
            # 使「改受保护文档→baseline→seal」成为一条洗白通道。
            paths = [rel]
        for p in paths:
            if any(p == x or p.startswith(x.rstrip("/") + "/") for x in _excl):
                continue
            if p in _GOV_DATA_SKIP or p.startswith("docs/evidence/"):
                continue
            ok_b, blob = git_ok(repo, "show", "%s:%s" % (sha, p))
            if ok_b:
                out[p] = sha256_bytes(blob.encode("utf-8"))
    return out


def _governance_change_auth(repo, head, ref=None):
    """读「治理文件变更授权」：新封印改动了受保护文件时必须逐条覆盖。

    格式（JSONL，一条一个变更批）：
        {"authorized_by": "...", "reason": "...",
         "files": [{"path": "tools/governance/check_guard.py", "sha256": "<64hex>"}, ...]}
    授权是**按内容**的：只认 `files[].sha256` 与将要封印的字节一致的那一条。
    只写 paths 不给摘要视为无效（否则一条授权就永久放行该路径的所有后续改动）。
    注意口径差异：普通文件按 **HEAD blob 的原始字节**（`git show <sha>:<path>`）比对，
    清单自身（`guard_manifest.json`）的摘要也按 blob 原始字节计算，**不是**
    `json.dumps(..., indent=2, sort_keys=True)` 的规范化摘要——写授权记录时取
    `sha256(git cat-file -p HEAD:tools/governance/guard_manifest.json)`。
    返回 (ok, {path: sha256})；文件缺失/坏行/缺摘要 → (False, {})，即未授权。
    """
    # ref 指定「在哪个提交读授权」：封印态必须读封印根，不能读 HEAD ——
    # 否则任何人往工作区/后续提交追加一行授权，verify 就把它当真（复审 10th R10-01）。
    _at = (ref or head)
    ok, raw = git_ok(repo, "show", "%s:%s" % (_at, GOVERNANCE_CHANGES_REL))
    if not ok:
        return False, {}
    auth, ok_any = {}, False
    for line in raw.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
        except ValueError:
            return False, {}
        if not isinstance(d, dict):
            return False, {}
        if not str(d.get("authorized_by") or "").strip() or not str(d.get("reason") or "").strip():
            return False, {}
        files = d.get("files")
        if not isinstance(files, list):
            return False, {}
        for f in files:
            if not isinstance(f, dict):
                return False, {}
            p, h = norm_rel(str(f.get("path") or "")), str(f.get("sha256") or "").strip().lower()
            if not p or len(h) != 64:
                return False, {}
            auth[p] = h
            ok_any = True
    return ok_any, auth


def _governance_removed(repo, head, ref=None):
    """P1（复审 4th G-a）：治理授权记录里显式声明「移除哪些保护单元」。

    收缩保护面是治理行为，必须**逐条点名**被移除的路径；只有 manifests 的内容授权
    而没有 removed[] 视为未授权（否则一份清单授权就能永久让某文件脱离保护面）。
    返回 (ok, set(paths))；坏行/缺字段 → (False, set())。
    """
    _at = (ref or head)
    ok, raw = git_ok(repo, "show", "%s:%s" % (_at, GOVERNANCE_CHANGES_REL))
    if not ok:
        return False, set()
    removed, ok_any = set(), False
    for line in raw.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
        except ValueError:
            return False, set()
        if not isinstance(d, dict):
            return False, set()
        if not str(d.get("authorized_by") or "").strip() or not str(d.get("reason") or "").strip():
            return False, set()
        files = d.get("files")
        if not isinstance(files, list):
            return False, set()
        rem = d.get("removed")
        if rem is not None:
            if not isinstance(rem, list):
                return False, set()
            for r in rem:
                if not isinstance(r, str) or not r.strip():
                    return False, set()
                removed.add(norm_rel(r))
                ok_any = True
    return ok_any, removed


def _authorized_drops(repo, head, drops):
    """返回 (未授权集合, 已授权集合)。撤销必须有独立记录，否则不算授权。

    坏行（无法解析 / 缺 tx_id）一律把整批撤销视为未授权（fail-closed）。
    """
    recs, bad_lines = _revocation_records(repo, head)
    if bad_lines:
        return list(drops), []
    bad = [t for t in drops
           if t not in recs
           or not str(recs[t].get("authorized_by") or "").strip()
           or not str(recs[t].get("reason") or "").strip()]
    return bad, [t for t in drops if t not in bad]


def _rev_map_of(raw):
    """把 accept-history / whitelist 的 JSON 文本解析成 {tx_id: (feature, evidence, sha)}。"""
    try:
        doc = json.loads(raw)
    except (ValueError, TypeError):
        return None
    revs = doc.get("revisions") if isinstance(doc, dict) else None
    if not isinstance(revs, list):
        return None
    out = {}
    for r in revs:
        if not isinstance(r, dict):
            continue
        tx = str(r.get("tx_id") or "")
        if tx:
            out[tx] = (str(r.get("feature") or ""), str(r.get("evidence") or ""),
                       str(r.get("evidence_sha256") or ""))
    return out


def _index_flag_problems(repo, man):
    """受保护路径被标记为 assume-unchanged / skip-worktree → 拒绝封印（复审 v11 AU）。

    `git status` 会忽略这两类标记下工作区的真实改动，seal 的「工作区不干净」检查因此
    形同虚设：文件已被改，seal 仍返回 0。这里直接读 index flag（`git ls-files -v`：
    小写字母 = assume-unchanged，`S` = skip-worktree），命中受保护面即 fail-closed。
    """
    ok, txt = git_ok(repo, "ls-files", "-v")
    if not ok:
        return ["<无法读取 index>"]
    units = []
    for e in (man.get("protected") or []):
        if not isinstance(e, dict):
            continue
        rel = norm_rel(str(e.get("path") or ""))
        if rel:
            units.append((rel, str(e.get("kind") or "file")))
    out = []
    for line in txt.splitlines():
        flag, _, p = line[:1], line[1:2], norm_rel(line[2:].strip())
        if not p or not (flag == "S" or flag.islower()):
            continue
        if p in _GOV_DATA_SKIP or p.startswith("docs/evidence/"):
            continue
        for rel, kind in units:
            if p == rel or (kind in ("dir", "tree") and p.startswith(rel.rstrip("/") + "/")):
                out.append("%s(%s)" % (p, "skip-worktree" if flag == "S" else "assume-unchanged"))
                break
    return out


def cmd_seal(repo, args, report):
    trusted_path = os.path.join(repo, TRUSTED_REL)
    man = load_json(os.path.join(repo, MANIFEST_REL))
    trusted = load_json(trusted_path)
    if not man or not trusted:
        report["verdict"] = "fail"
        report["reasons"].append("缺少清单或封印文件，先跑 baseline")
        return 4
    # 复审 8th L-01 / 9th N-08：删 self 必须被拒，但**不能靠改写工作区**来「自愈」
    # （上一版在硬检查之前 dump 清单，留下脏工作区 + rc=2 契约外返回）。
    # 判据取清单历史：历史上带过 self 而现在没有 ⇒ 证据被删，rc=9 拒绝封印；
    # 老夹具手写清单从没有 self ⇒ 放行（沿用旧行为，不产生假红）。
    if isinstance(man, dict) and not (isinstance(man.get("self"), dict)
                                      and str(man["self"].get("sha256") or "").strip()):
        if _manifest_had_self(repo):
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印继承失败：清单的 self 自摘要被删除（历史清单带过 self，"
                "删除它等于让 verify 自检静默消失，SEAL_MANIFEST_UNAUTHORIZED）")
            return 9
    if sha256_bytes(json.dumps(man, ensure_ascii=False, indent=2, sort_keys=True).encode("utf-8")) != \
            trusted.get("manifest_sha256"):
        report["verdict"] = "fail"
        report["reasons"].append("清单与封印摘要不一致，先重新 baseline")
        return 2
    # F-07（复审 7th）：重复 (path,kind) 条目 = 遮蔽通道，清单本身不允许
    _dup = _dup_units(man)
    if _dup:
        report["verdict"] = "fail"
        report["reasons"].append(
            "封印失败：清单里存在重复的保护单元 %s（MANIFEST_DUPLICATE_ENTRY）"
            % ", ".join("%s[%s]" % (a, b) for a, b in _dup[:5]))
        return 9
    rc, out, _ = run(["git", "status", "--porcelain"], repo)
    dirty = [l for l in out.splitlines() if l.strip()]
    man_rel, trusted_rel = MANIFEST_REL.replace("\\", "/"), TRUSTED_REL.replace("\\", "/")
    # 20th（第二审查者 V-09）：`policy.allowed_untracked`（如 `**/*.uid`，Godot import 产物）
    # 在 verify/scope 里被当合法未跟踪文件，在 seal 里却被算脏 → 「先跑门禁再封印」必然 rc=6。
    # 同一条声明不能在两条命令里给出两种结论：`??` 且命中 allowed_untracked 的条目豁免并留痕。
    _allow_untracked = (man.get("policy") or {}).get("allowed_untracked") or [] \
        if isinstance(man, dict) else []
    unexpected, _exempt = [], []
    for line in dirty:
        if man_rel in line or trusted_rel in line:
            continue
        body = line[2:].strip().strip('"') if len(line) > 2 else ""
        if line.startswith("??") and body and any_glob(body, _allow_untracked):
            _exempt.append(body)
            continue
        unexpected.append(line)
    if _exempt:
        report["exempt_untracked"] = sorted(set(_exempt))
    if unexpected:
        report["verdict"] = "fail"
        report["reasons"].append("工作区不干净，先提交再封印：%s" % "; ".join(unexpected[:5]))
        return 6
    head = git(repo, "rev-parse", "HEAD").strip()
    # index flag 会让 `git status` 看不见工作区的真实改动（复审 v11 AU-ASSUME-UNCHANGED）
    _flag_bad = _index_flag_problems(repo, man)
    if _flag_bad:
        report["verdict"] = "fail"
        report["reasons"].append(
            "封印继承失败：受保护路径带 assume-unchanged/skip-worktree 标记，"
            "工作区改动被 Git 隐藏，无法证明内容未被篡改（SEAL_INDEX_FLAG）：%s"
            % ", ".join(_flag_bad[:5]))
        return 9
    # D2：浅克隆里看不到完整历史，无法证明「没有旧可信事实」，也就无法区分
    # 「真正的首次初始化」和「伪造的首次初始化」——直接禁止 seal（fail-closed）。
    if _is_shallow(repo):
        report["verdict"] = "fail"
        report["reasons"].append(
            "封印继承失败：仓库是浅克隆（--depth），历史不完整，禁止 seal；"
            "请先 fetch 完整历史（SEAL_SHALLOW_HISTORY）")
        return 9
    ok, committed = git_ok(repo, "show", "%s:%s" % (head, MANIFEST_REL))
    if not ok:
        report["verdict"] = "fail"
        report["reasons"].append("HEAD 中不含清单，先提交清单再封印")
        return 4
    try:
        at_head = json.loads(committed)
    except ValueError:
        at_head = None
    if at_head is None or manifest_digest(at_head) != manifest_digest(man):
        report["verdict"] = "fail"
        report["reasons"].append("HEAD 中的清单与工作区不一致，先提交再封印")
        return 2
    # ------------------------------------------------ G-021-B：封印继承（受控升级）
    old_com = str((trusted or {}).get("trusted_governance_commit") or "").strip()
    hist_com = _last_sealed_root(repo)
    if hist_com and old_com and hist_com != old_com:
        # 工作区的根与 Git 历史里最近的封印根不一致：说明有人把根倒推或改指别处。
        # 以历史为唯一锚，不一致直接拒绝（S1：防止「改早 trusted 根 + 清空历史」洗白）。
        report["verdict"] = "fail"
        report["reasons"].append(
            "封印继承失败：工作区封印根 %s 与 Git 历史里最近的封印根 %s 不一致（SEAL_ROOT_TAMPERED）"
            % (old_com[:12], hist_com[:12]))
        return 9
    # D2：历史里存在可信根，而当前 trusted 的根被清空 —— 不是「首次初始化」，
    # 而是把血统擦掉。首次初始化只能发生在**历史里从未出现过可信根**时。
    # `baseline` 会把 root 置空并写 previous_root —— 这是被认可的「正在重封印」状态，
    # 不能和「把血统整个擦掉」（root 与 previous_root 都空）混为一谈。
    _prev_root, _reseal_of = "", ""
    try:
        _tdoc = load_json(trusted_path) or {}
        _prev_root = str(_tdoc.get("previous_root") or "")
        _reseal_of = str(_tdoc.get("reseal_of") or "")
    except Exception:
        _prev_root, _reseal_of = "", ""
    if hist_com and not old_com and not _prev_root:
        report["verdict"] = "fail"
        report["reasons"].append(
            "封印继承失败：Git 历史里存在可信根 %s，但当前 trusted 的根与 previous_root 都为空"
            "（血统被擦除，SEAL_LINEAGE_BROKEN）" % hist_com[:12])
        return 9
    # G2（复审 v9）：历史里存在可信根、当前根为空，只有**走 baseline 状态机**才允许继续。
    # 手改 trusted.json 把根清空（哪怕保留了 previous_root）会把封印重锚到攻击者提交：
    # 必须同时满足 ① trusted.reseal_of 指向历史最近封印根 ② baseline-log 里有与该清单
    # 摘要匹配、且 head 是 HEAD 祖先的记录 ③ 受保护内容相对旧根未变（下面的重锚检查）。
    _reseal_need_auth = False
    _reanchor_authorized = False
    if hist_com and not old_com:
        if _reseal_of != hist_com:
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印继承失败：可信根被清空但缺少 reseal_of=%s（只有 baseline 能进入重封印态，"
                "SEAL_LINEAGE_BROKEN）" % hist_com[:12])
            return 9
        if not _baseline_record_ok(repo, head, _reseal_of):
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印继承失败：可信根被清空，但 %s 中没有与当前清单匹配的 baseline 记录"
                "（SEAL_LINEAGE_BROKEN）" % BASELINE_LOG)
            return 9
        # P5/S2（复审 4th）：这条路径是「重封印」——可信根曾为空、由 baseline 状态机恢复。
        # baseline-log 可被伪造，所以除记录外还必须有**点名本次重锚**的 Owner 授权记录；
        # 该记录同时让 audit 能把重锚当事实输出，供 Owner 仓外核对根 SHA。
        # 注意：baseline 每次都会清根并写 reseal_of，所以「重封印」本身是常规动作；
        # 判据放在受保护内容比较之后——见下方 _reseal_need_auth。
        _reseal_need_auth = not _reseal_authorized(repo, head, _reseal_of)
        report["warnings"].append(
            "本次为重封印：可信根曾清空，现按 reseal_of=%s 与 %s 恢复；"
            "请核对 %s 最新记录的授权人/时刻/清单摘要" % (_reseal_of[:12], BASELINE_LOG, BASELINE_LOG))
    if hist_com:
        old_com = hist_com
    # 18th R18-01（R2/R01 修复）：门禁下限只许升不许降。
    # 关键：这一关**不能挂在 old_com 分支里**——旧可信根可能从未存在（首次封印）
    # 或已被 baseline 清空，而下限基准来自「下限文件自身的祖先历史 ∪ 旧根 ∪ 快照」，
    # 与 trusted.json 是否变过无关。挂在分支里会让首封窗口整体跳过比较（R01 复现）。
    _gate_problems = _gate_floor_problems(repo, old_com, head)
    if _gate_problems:
        report["verdict"] = "fail"
        report["reasons"].append(
            "封印继承失败：门禁下限相对历史最高值（旧可信根 %s）被降低或裁剪"
            "（SEAL_GATE_FLOOR_REGRESSION）：%s"
            % ((old_com[:12] if old_com else "无"), "；".join(_gate_problems[:5])))
        return 9
    if old_com:
        if not git_ok(repo, "cat-file", "-e", old_com + "^{commit}")[0]:
            report["verdict"] = "fail"
            report["reasons"].append("封印继承失败：旧可信根 %s 不可达（SEAL_LINEAGE_BROKEN）" % old_com[:12])
            return 9
        # G-021-B（F2）：封印不能「自签重锚」。受保护清单若相对旧可信根发生变化
        # （哪怕只是给检查器加一行后门），必须由 docs/evidence/guard/governance-changes.jsonl
        # 逐条授权；否则拒绝。否则攻击者只要 baseline + seal 就能把后门封成「合法」。
        ok_om, om_raw = git_ok(repo, "show", "%s:%s" % (old_com, MANIFEST_REL))
        if ok_om:
            try:
                _om = json.loads(om_raw)
            except ValueError:
                _om = None
            if isinstance(_om, dict):
                _old_p = _code_digests_at(repo, old_com, _om)
                _new_p = _code_digests_at(repo, head, _om)
                _changed_p = sorted(set(_old_p) ^ set(_new_p)) + \
                    sorted(p for p in set(_old_p) & set(_new_p) if _old_p[p] != _new_p[p])
                # F-02（复审 6th）：删除受保护文件时 `_auth_map.get(p)` 与 `_new_p.get(p)`
                # 同为 None，会被当成「摘要一致 → 已授权」。删除必须单独走 removed[] 点名。
                _deleted_p = sorted(p for p in _changed_p if p not in _new_p)
                _content_p = [p for p in _changed_p if p in _new_p]
                if _deleted_p:
                    _del_ok, _del_removed = _governance_removed(repo, head)
                    _del_bad = [p for p in _deleted_p if p not in _del_removed]
                    if not _del_ok or _del_bad:
                        report["verdict"] = "fail"
                        report["reasons"].append(
                            "封印继承失败：受保护文件被删除且未在治理变更记录里点名"
                            "（SEAL_PROTECTED_DELETED，%s 需 removed[] 列出）：%s"
                            % (GOVERNANCE_CHANGES_REL, ", ".join(_del_bad[:5])))
                        return 9
                if _content_p:
                    _auth_ok, _auth_map = _governance_change_auth(repo, head)
                    # 按内容授权：授权记录里的摘要必须与**这次要封印的字节**一致
                    _bad_p = [p for p in _content_p if _auth_map.get(p) != _new_p.get(p)]
                    if not _auth_ok or _bad_p:
                        report["verdict"] = "fail"
                        report["reasons"].append(
                            "封印继承失败：受保护文件相对旧可信根 %s 发生变化且无独立治理变更授权"
                            "（SEAL_PROTECTED_REANCHOR，需 %s 覆盖这些路径）：%s"
                            % (old_com[:12], GOVERNANCE_CHANGES_REL,
                               ", ".join((_bad_p or _content_p)[:5])))
                        return 9
                    _reanchor_authorized = True
                # P1（复审 4th G-a）：保护面必须**单调**。上面的比较只按旧清单的条目做，
                # 所以「先从清单里删掉某条目、再改该文件」可以两跳洗白：第一跳让条目消失，
                # 第二跳旧清单已不认识这个文件。这里补上「单元集合不得悄悄缩小」的判据：
                # 缩减必须由 governance-changes 显式授权（清单自身按内容 + removed[] 点名）。
                _ok_nm, _nm_raw = git_ok(repo, "show", "%s:%s" % (head, MANIFEST_REL))
                _nm = None
                if _ok_nm:
                    try:
                        _nm = json.loads(_nm_raw)
                    except ValueError:
                        _nm = None
                if isinstance(_nm, dict):
                    # 单元键必须包含 exclude：seal 的内容摘要与 verify 的树摘要都按
                    # exclude 过滤路径，只比 (path,kind) 时「给条目加一条 exclude」
                    # 就等于把该文件移出保护面而集合差看不出来（复审 v11 N-S1-EXCLUDE）。
                    def _unit(e):
                        # 除 (path, kind, exclude) 外，条目内的其它语义字段（class /
                        # rule_version…）也进单元键：改它们同样是在改保护语义（F-01）。
                        # 单元键只承载「保护范围」语义（class/rule_version/protocol）。
                        # 其余条目字段（gdscript 条目的 blocks/arms/suite_names…）不在这里比，
                        # 改由「清单必须等于 build_manifest 的再生成结果」把关（复审 7th F-07）：
                        # 手改这些字段会让清单与再生成结果不一致，直接被拒。
                        _extra = tuple((k, json.dumps(e[k], ensure_ascii=False,
                                                     sort_keys=True, default=str))
                                       for k in ("class", "rule_version", "protocol")
                                       if k in e)
                        return (norm_rel(str(e.get("path") or "")),
                                str(e.get("kind") or "file"),
                                tuple(sorted(norm_rel(str(x))
                                             for x in (e.get("exclude") or [])
                                             if isinstance(x, str))),
                                _extra)
                    _units_old = {_unit(e) for e in (_om.get("protected") or [])
                                  if isinstance(e, dict)}
                    _units_new = {_unit(e) for e in (_nm.get("protected") or [])
                                  if isinstance(e, dict)}
                    _shrunk = sorted(_units_old - _units_new)
                    if _shrunk:
                        _shr_ok, _shr_map = _governance_change_auth(repo, head)
                        _rem_ok, _removed = _governance_removed(repo, head)
                        # 授权记录里的清单摘要可能是「原始字节」也可能是「规范化 JSON」的
                        # sha256（两者仅格式不同、语义同一）。两种都认，避免 Owner 用
                        # canonical 写法写授权时被误判为未授权。
                        _man_shas = _manifest_sha_aliases(_nm_raw)
                        _unnamed = [u[0] for u in _shrunk if u[0] not in _removed]
                        if not (_shr_ok and _shr_map.get(MANIFEST_REL) in _man_shas
                                and _rem_ok and not _unnamed):
                            report["verdict"] = "fail"
                            report["reasons"].append(
                                "封印继承失败：新清单相对旧可信根 %s 缩减了保护面且无显式授权"
                                "（SEAL_PROTECTED_SHRINK）：%s%s"
                                % (old_com[:12],
                                   ", ".join(("%s[%s]" % (u[0], u[1]))
                                             + ("+exclude" if u[2] else "")
                                             + ("+fields" if u[3] else "")
                                             for u in _shrunk[:5]),
                                   ("；未点名：" + ", ".join(_unnamed[:5])) if _unnamed else ""))
                            return 9
                    # F-01（复审 6th）：上面的判据只看 protected 单元。清单里还有一批
                    # 不参与内容摘要的**语义字段**（`controlled` = 路径守卫作用域、
                    # `policy.allowed_untracked`、条目 `class`/`rule_version`…），改它们
                    # 能把守卫静默关掉而保护面无变化。这里对「除易变元数据外的整份清单」
                    # 做语义比较：有任何差异都必须有清单自身的内容授权。
                    _sem_a = _manifest_semantic(_om)
                    _sem_b = _manifest_semantic(_nm)
                    # F-07（复审 7th）：条目内不进 `_unit()` 也不进语义摘要的字段
                    # （gdscript 条目的 blocks/arms/suite_names/const_preloads…）同样可被
                    # 清空而不留痕迹。判据：这些字段必须等于 build_manifest 的再生成结果，
                    # 或者整份清单有内容授权。
                    _field_diff = _entry_field_diff(_om, _nm)
                    if _field_diff and _manifest_regen_diff(repo, _nm):
                        _fok, _fmap = _governance_change_auth(repo, head)
                        _fsha = hashlib.sha256(_nm_raw.encode("utf-8")).hexdigest()
                        if not (_fok and _fmap.get(MANIFEST_REL) == _fsha):
                            report["verdict"] = "fail"
                            report["reasons"].append(
                                "封印继承失败：受保护条目字段相对旧可信根 %s 被改写，且与"
                                "再生成结果不一致、无清单内容授权（SEAL_MANIFEST_UNAUTHORIZED）：%s"
                                % (old_com[:12], ", ".join(_field_diff[:6])))
                            return 9
                    if _sem_a != _sem_b:
                        _sem_ok, _sem_map = _governance_change_auth(repo, head)
                        _sem_sha = hashlib.sha256(_nm_raw.encode("utf-8")).hexdigest()
                        if not (_sem_ok and _sem_map.get(MANIFEST_REL) == _sem_sha):
                            _keys = sorted(k for k in set(_sem_a) | set(_sem_b)
                                           if _sem_a.get(k) != _sem_b.get(k))
                            report["verdict"] = "fail"
                            report["reasons"].append(
                                "封印继承失败：受保护清单的语义字段相对旧可信根 %s 发生变化"

                                "且无清单内容授权（SEAL_MANIFEST_UNAUTHORIZED）：%s"
                                % (old_com[:12], ", ".join(_keys[:6])))
                            return 9
        # D1（复审 V3）：可信根只能**前进**。把根指回更早的提交同样必须拒绝——
        # 否则「把根退到一个还很干净的旧提交」就能让新封印只继承旧历史，
        # 悄悄丢掉后来那次封印的全部约束（等价于历史回滚）。
        _abandoned = [r for r in _all_sealed_roots(repo)
                      if r != old_com and git_ok(repo, "merge-base", "--is-ancestor",
                                                 old_com, r)[0]]
        if _abandoned:
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印继承失败：可信根被退回到更早的提交 %s，而历史里存在更靠后的可信根 %s"
                "（SEAL_ROOT_ROLLBACK）；封印只能向前推进，不能回退血统"
                % (old_com[:12], ", ".join(x[:12] for x in _abandoned[:3])))
            return 9
        if not git_ok(repo, "merge-base", "--is-ancestor", old_com, head)[0]:
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印继承失败：HEAD 不是旧可信根的后代，封印不能另起血统（SEAL_LINEAGE_BROKEN）")
            return 9
        ok_new, new_raw = git_ok(repo, "show", "%s:%s" % (head, HISTORY_REL))
        ok_old, old_raw = git_ok(repo, "show", "%s:%s" % (old_com, HISTORY_REL))
        # 只有「旧根本来有历史」时才要求新根保留它：旧根没有历史的治理仓（例如纯 guard fixture）
        # 保持原有行为，不因 G-021 新增依赖而无法封印。
        if ok_old and not ok_new:
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印继承失败：旧可信根存在验收历史，新封印却把它整份删除（HISTORY_FILE_VANISHED）")
            return 9

        def _rev_map(raw):
            try:
                doc = json.loads(raw)
            except (ValueError, TypeError):
                return None
            revs = doc.get("revisions") if isinstance(doc, dict) else None
            if not isinstance(revs, list):
                return None
            out = {}
            for r in revs:
                if not isinstance(r, dict):
                    continue
                tx = str(r.get("tx_id") or "")
                if tx:
                    out[tx] = (str(r.get("feature") or ""), str(r.get("evidence") or ""),
                               str(r.get("evidence_sha256") or ""))
            return out

        drops = []
        new_map = _rev_map(new_raw) if ok_new else None
        old_map = _rev_map(old_raw) if ok_old else None
        if ok_new and new_map is None:
            report["verdict"] = "fail"
            report["reasons"].append("HEAD 的验收历史不是合法 JSON，拒绝封印")
            return 4
        if old_map is not None and new_map is not None:
            # 注意：new_map 可能是空 dict（历史被删到 0 条），空 dict 是 falsy，
            # 用真值判断会直接跳过删减检测 —— 必须显式比 None。
            drops = sorted(t for t in old_map if t not in new_map)
            asked = set(args.drop or [])
            if drops and not set(drops) <= asked:
                report["verdict"] = "fail"
                report["reasons"].append(
                    "封印继承失败：新封印删除了旧 revision（SEAL_REVISION_DROP）：%s"
                    % ", ".join(drops[:5]))
                return 9
            if drops:
                recs, bad_lines = _revocation_records(repo, head)
                if bad_lines:
                    report["verdict"] = "fail"
                    report["reasons"].append(
                        "封印继承失败：撤销授权文件 %s 含无法解析或缺少 tx_id 的行（SEAL_REVOCATIONS_INVALID）：%s"
                        % (REVOCATIONS_REL, " | ".join(bad_lines[:3])))
                    return 9
                bad = [t for t in drops
                       if t not in recs
                       or not str(recs[t].get("authorized_by") or "").strip()
                       or not str(recs[t].get("reason") or "").strip()]
                if bad:
                    report["verdict"] = "fail"
                    report["reasons"].append(
                        "封印继承失败：历史事实被撤销且无独立撤销授权（SEAL_REVISION_DROP，需 %s 里有授权的 tx_id）：%s"
                        % (REVOCATIONS_REL, ", ".join(bad[:5])))
                    return 9
            changed = [t for t in old_map if t in new_map and old_map[t] != new_map[t]]
            if changed:
                report["verdict"] = "fail"
                report["reasons"].append(
                    "封印继承失败：既有 revision 的 feature/证据路径/摘要被改写（SEAL_DIGEST_REWRITE）：%s"
                    % ", ".join(changed[:5]))
                return 9
        # 白名单是封印快照，不允许随证据一起同步改写
        gone_wl = []
        ok_ow, ow_raw = git_ok(repo, "show", "%s:%s" % (old_com, WHITELIST_REL))
        ok_nw, nw_raw = git_ok(repo, "show", "%s:%s" % (head, WHITELIST_REL))
        if ok_ow and ok_nw:
            def _wl_map(raw):
                try:
                    doc = json.loads(raw)
                except ValueError:
                    return None
                revs = doc.get("revisions") if isinstance(doc, dict) else None
                if not isinstance(revs, list):
                    return None
                return {str(r.get("tx_id") or ""): str(r.get("evidence_sha256") or "")
                        for r in revs if isinstance(r, dict) and str(r.get("tx_id") or "")}
            ow, nw = _wl_map(ow_raw), _wl_map(nw_raw)
            if ow is not None and nw is not None and ow != nw:
                gone_wl = sorted(set(ow) - set(nw))
                bad_wl, _ok_wl = _authorized_drops(repo, head, gone_wl)
                # F3：撤销走的是同一条授权通道——revocations.jsonl 里逐条授权后，
                # 白名单条目与 revision 一起撤掉是**合法**的，不能一律打回。
                if gone_wl and bad_wl:
                    report["verdict"] = "fail"
                    report["reasons"].append(
                        "封印继承失败：历史白名单条目被删除且无独立撤销授权（SEAL_WHITELIST_DROP）：%s"
                        % ", ".join(bad_wl[:5]))
                    return 9
                rewrote_wl = sorted(t for t in set(ow) & set(nw) if ow[t] != nw[t])
                if rewrote_wl:
                    report["verdict"] = "fail"
                    report["reasons"].append(
                        "封印继承失败：白名单摘要被同步改写（SEAL_DIGEST_REWRITE）；历史白名单是封印快照，"
                        "不能随证据更新：%s" % ", ".join(rewrote_wl[:5]))
                    return 9
                # 新增条目是正常增长（新 Feature 被验收），不拦。
            _asked = set(args.drop or [])
            if _asked:
                _dropped = set(drops or [])
                _wl_gone = set(gone_wl or [])
                _unused = sorted(_asked - _dropped - _wl_gone)
                if _unused:
                    report["verdict"] = "fail"
                    report["reasons"].append(
                        "封印继承失败：--drop 声明撤销的 tx 并没有真的被移除（SEAL_DROP_NOOP）：%s"
                        % ", ".join(_unused[:5]))
                    return 9

    # S2（复审 4th）：根曾被清空的重封印，必须至少满足其一：
    # ① governance-changes 里有一条点名本次重锚的 Owner 记录（reseal_from + 清单摘要）；
    # ② 相对旧根存在**已按内容授权**的受保护内容变更（这次 baseline 由一次治理变更驱动）。
    # 两者都没有时，攻击者只要伪造 baseline-log 一行就能凭空重锚（复审 S2 攻击）。
    # 判定「这次 baseline 有没有真实内容变化」：只有 trusted/清单/baseline 日志
    # 这类重锚自身噪音不算；受保护变更必须已授权，治理数据（验收历史/撤销记录/
    # 治理变更记录）的变化本身就是治理动作。三者都没有 = 空转重锚，必须点名授权。
    # F-03（复审 6th）：这里原来还有一条「治理数据有变化即视为真实变更」的通道，
    # 但任何一条可以自签的治理记录（甚至只改 accept-history 的空白）都能满足它，
    # 等于给重锚留了后门。现在只认两件事：
    #   ① 本次基线由**已按内容授权**的受保护内容变更驱动（_reanchor_authorized）；
    #   ② 或者治理记录里有**点名本次重封印**的 Owner 授权（_reseal_authorized）。
    # 也就是说：凡「可信根被清空后重新封印」都必须有可审计的 Owner 记录。
    # F-11（复审 7th）：原来「accept-history / revocations 有语义变化」也算真实变更，
    # 但这两份文件本身就是攻击者可写的——追加一条伪造修订/撤销行即 seal rc=0，
    # 不需要任何 Owner 记录。重封印只认两种证据：① 受保护内容已按内容授权；
    # ② 点名本次重封（reseal_from + manifest_sha256）的 Owner 记录。
    if _reseal_need_auth and not _reanchor_authorized:
        report["verdict"] = "fail"
        report["reasons"].append(
            "封印继承失败：重封印既无 Owner 授权记录、也没有已授权的受保护内容变更"
            "（%s 需一条含 reseal_from=%s、manifest_sha256=<当前清单摘要>、authorized_by、"
            "reason 的记录，或一份按内容授权的受保护变更）（SEAL_RESEAL_UNAUTHORIZED）"
            % (GOVERNANCE_CHANGES_REL, (_reseal_of or "")[:12]))
        return 9

    # ------------------------- G-021-B（S1-1 修复）：与锚点无关的全局单调性
    # 无论 trusted.json 的根被指到哪个提交，「Git 历史里曾经出现过的 revision /
    # 白名单条目」都不得凭空消失；摘要一旦写下就不许改写。这样即便攻击者把锚点倒推
    # 到一个没有历史文件的早期提交，清空历史仍会被历史并集拦下。
    ok_h, head_raw = git_ok(repo, "show", "%s:%s" % (head, HISTORY_REL))
    cur_map = _rev_map_of(head_raw) if ok_h else {}
    if cur_map is None:
        report["verdict"] = "fail"
        report["reasons"].append("HEAD 的验收历史不是合法 JSON，拒绝封印")
        return 4
    ever_ok, ever_map, ever_var = _rev_union(repo, HISTORY_REL)
    if ever_ok:
        # F1（第三方复审 S1）：只比「并集 vs 当前」漏掉「并集里自己就被改过」。
        # 同一个 tx_id 在历史任何一版里出现过两种不同的 (feature, evidence, digest)，
        # 就是历史事实被改写——与锚点指哪、当前值是什么无关。
        rewritten_ever = sorted(t for t, vs in ever_var.items() if len(vs) > 1)
        if rewritten_ever:
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印继承失败：同一个 tx_id 在历史里被写出过多种取值（历史摘要被改写，"
                "SEAL_DIGEST_REWRITE）：%s" % ", ".join(rewritten_ever[:5]))
            return 9
        missing = sorted(set(ever_map) - set(cur_map))
        if missing:
            bad, good = _authorized_drops(repo, head, missing)
            if bad:
                report["verdict"] = "fail"
                report["reasons"].append(
                    "封印继承失败：Git 历史里存在过的 revision 在新封印中消失，且无独立撤销授权（SEAL_REVISION_DROP）：%s"
                    % ", ".join(bad[:5]))
                return 9
        rewrote = [t for t in ever_map
                   if t in cur_map and ever_map[t][2] and cur_map[t][2]
                   and ever_map[t][2] != cur_map[t][2]]
        if rewrote:
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印继承失败：历史上写下的证据摘要被改写（SEAL_DIGEST_REWRITE）：%s"
                % ", ".join(sorted(rewrote)[:5]))
            return 9
    ok_nw2, nw2_raw = git_ok(repo, "show", "%s:%s" % (head, WHITELIST_REL))
    cur_wl = _rev_map_of(nw2_raw) if ok_nw2 else {}
    if cur_wl is not None:
        ever_wl_ok, ever_wl, ever_wl_var = _rev_union(repo, WHITELIST_REL)
        if ever_wl_ok:
            gone = sorted(set(ever_wl) - set(cur_wl))
            if gone:
                bad, good = _authorized_drops(repo, head, gone)
                if bad:
                    report["verdict"] = "fail"
                    report["reasons"].append(
                        "封印继承失败：历史白名单条目被删除且无独立撤销授权（SEAL_WHITELIST_DROP）：%s"
                        % ", ".join(bad[:5]))
                    return 9
            wl_rewritten_ever = sorted(t for t, vs in ever_wl_var.items() if len(vs) > 1)
            if wl_rewritten_ever:
                report["verdict"] = "fail"
                report["reasons"].append(
                    "封印继承失败：同一个白名单条目在历史里被写出过多种摘要（SEAL_DIGEST_REWRITE）：%s"
                    % ", ".join(wl_rewritten_ever[:5]))
                return 9
            wl_changed = [t for t in ever_wl
                          if t in cur_wl and ever_wl[t][2] and cur_wl[t][2]
                          and ever_wl[t][2] != cur_wl[t][2]]
            if wl_changed:
                report["verdict"] = "fail"
                report["reasons"].append(
                    "封印继承失败：历史白名单摘要被同步改写（SEAL_DIGEST_REWRITE）：%s"
                    % ", ".join(sorted(wl_changed)[:5]))
                return 9

    # 复审 8th M-02/L-01：形状门放在写 trusted 之前，失败不留残留。
    # 这里按 HEAD 读授权：被封印的正是这份状态，封印后 root 就是 HEAD，口径一致。
    _shape = _manifest_shape_problems(repo, man, head)
    if _shape:
        report["verdict"] = "fail"
        report["reasons"].append(
            "封印失败：清单结构不合法（SEAL_MANIFEST_UNAUTHORIZED）：%s" % "；".join(_shape[:5]))
        return 9

    # 10th R10-02：seal rc=0 必须蕴含 verify rc=0。形状门只查结构，不查文件内容、
    # 也不查检查器自摘要 —— 于是「改检查器 + 一条内容授权」能封出 verify rc=5 的根，
    # 「改受保护文件但没重建清单」能封出 verify rc=2 的根。写 sealed_at 前先过这两关。
    _selfd = man.get("self")
    if isinstance(_selfd, dict) and str(_selfd.get("sha256") or "").strip():
        _ck = os.path.join(repo, str(_selfd.get("path") or ""))
        _want = str(_selfd.get("sha256") or "").strip().lower()
        if not os.path.exists(_ck) or sha256_file(_ck) != _want:
            report["verdict"] = "fail"
            report["reasons"].append(
                "封印失败：检查器自摘要与磁盘不一致，封出的根会被 verify 判 rc=5"
                "（SEAL_SELF_DIGEST_MISMATCH）")
            return 9
    _pp = _protected_problems(repo, man, head, protocol_digest_only=False)
    if _pp:
        report["verdict"] = "fail"
        report["reasons"].append(
            "封印失败：清单与工作区内容不一致，封出的根会被 verify 判 rc=2"
            "（SEAL_CONTENT_STALE）：%s" % "；".join(_pp[:5]))
        return 9

    # 19th（第二审查者 V-04）：把「本次封印时的门禁下限」写进信任根。候选改不了
    # trusted 的这份快照，下一次封印就能拿它当历史最高值比，首封窗口不再靠文件自证。
    _floor_snap = _floor_from_blob(repo, head)
    if _floor_snap:
        trusted["gate_floor"] = {
            "suites": _floor_snap["suites"],
            "per_suite_min_pass": _floor_snap["per_suite"],
            "all_min_pass": _floor_snap["all"],
            "governance": {"min_execasserts": _floor_snap["gov"]},
            "canary_suite": _floor_snap["canary"],
        }
    trusted["trusted_governance_commit"] = head
    trusted["sealed_at"] = now_iso()
    trusted["sealed_by"] = args.by or "scheduler"
    _prev_trusted_text = None
    try:
        with open(trusted_path, encoding="utf-8") as _fh:
            _prev_trusted_text = _fh.read()
    except OSError:
        _prev_trusted_text = None
    dump_json(trusted_path, trusted)
    # F5：seal 必须与 audit 用同一套判据。否则可以产出「已封印但 audit 红」的状态，
    # 而封印又让 check-paths 的历史门生效 —— 等于把不一致固化下来。
    try:
        _ah, _res = acceptance_eval(repo)
        _hard = (_ah.hard_codes(_res)
                 if (_ah is not None and _res is not None) else ["HISTORY_UNKNOWN"])
    except Exception:
        # 判据模块自身异常 = 不能证明一致 = fail-closed（绝不把异常当「没有不一致」）
        _ah, _res, _hard = None, None, ["HISTORY_UNKNOWN"]
    if _hard:
        # D2「首次初始化」：仓库从来没有过 accept-history（历史里也找不到）时，
        # 判据只能回 HISTORY_UNKNOWN —— 这是「还没有可信事实」，不是「不一致」。
        # 一旦历史里出现过 revision，HISTORY_UNKNOWN 就按 hard 处理（fail-closed）。
        try:
            # 判据是「历史里真的出现过 revision 或可信根」，
            # 不是「历史文件存在过」——空 revisions 的文件仍是真正的首次初始化。
            # 判据是「历史里真的出现过 revision」：一条 revision 都没有时，
            # 历史判据本身无事可核（HISTORY_UNKNOWN 只说明「没有可核事实」，不是「不一致」）；
            # 血统与白名单的真实攻击由 SEAL_*_DROP / SEAL_*_REWRITE / SEAL_ROOT_ROLLBACK 独立拦。
            _, _union, _variants = _rev_union(repo, HISTORY_REL)
            _hist_ever = bool(_union)
        except Exception:
            _hist_ever = True
        if not _hist_ever and not (set(_hard) - {"HISTORY_UNKNOWN"}):
            _hard = []
    if _hard:
        if _prev_trusted_text is not None:
            with open(trusted_path, "w", encoding="utf-8", newline="") as _fh:
                _fh.write(_prev_trusted_text)
        report["verdict"] = "fail"
        report["reasons"].append(
            "封印失败：封印后的状态无法通过历史判据（与 audit 同等级，拒绝把不一致封成基线）：%s"
            % ", ".join(sorted(set(_hard))[:6]))
        return 9
    # F-09（复审 7th）：清单点名的受保护路径必须存在，否则封出来的根 self-verify 就失败。
    # 放在删除判据之后：删受保护文件应优先报 SEAL_PROTECTED_DELETED（更准确的处置指引）。
    _miss = [x for x in _missing_protected(repo, man)
             if x not in _governance_removed(repo, head)[1]]
    if _miss:
        # 复审 8th M-01：这个分支原来不回滚 trusted.json，seal rc=9 的同时
        # 工作区里留下 sealed_at 已填的 trusted；谁 git add -A 收尾就复活
        # 「sealed 但 verify 自判 rc=2」的态。任何失败都必须回到封印前字节。
        if _prev_trusted_text is not None:
            with open(trusted_path, "w", encoding="utf-8", newline="") as _fh:
                _fh.write(_prev_trusted_text)
        report["verdict"] = "fail"
        report["reasons"].append(
            "封印失败：清单点名的受保护路径不存在（SEAL_PROTECTED_MISSING）：%s；"
            "先重跑 baseline 重建清单" % ", ".join(_miss[:5]))
        return 9
    report["verdict"] = "ok"
    report["trusted_governance_commit"] = head
    return 0


def cmd_freeze(repo, args, report):
    fid = args.feature
    spec_rel = "docs/features/%s.json" % fid
    spec_path = os.path.join(repo, spec_rel)
    if not os.path.exists(spec_path):
        report["verdict"] = "fail"
        report["reasons"].append("找不到 %s" % spec_rel)
        return 8
    spec = load_json(spec_path)
    spec_files = [spec_rel]
    alt = "docs/features/%s-SPEC.md" % fid
    if os.path.exists(os.path.join(repo, alt)):
        spec_files.append(alt)
    parts = []
    for rel in spec_files:
        parts.append("%s\0%s" % (rel, sha256_file(os.path.join(repo, rel))))
    auth = {
        "schema": SCHEMA_AUTH,
        "feature": fid,
        "base_commit": args.base or git(repo, "rev-parse", "HEAD").strip(),
        "allowed_paths": spec.get("allowed_paths") or [],
        "spec_digest": sha256_bytes("\n".join(parts).encode("utf-8")),
        "spec_files": spec_files,
        "rule_version": RULE_VERSION,
        "guard_manifest_sha256": (load_json(os.path.join(repo, TRUSTED_REL)) or {}).get("manifest_sha256"),
        "frozen_at": now_iso(),
        "frozen_by": args.by or "scheduler",
    }
    out = os.path.join(repo, AUTH_DIR, "%s-auth.json" % fid)
    if os.path.exists(out) and not args.refresh:
        report["verdict"] = "fail"
        report["reasons"].append("授权已存在；改授权属治理动作，需 --refresh 与授权说明")
        return 8
    dump_json(out, auth)
    report["verdict"] = "ok"
    report["authorization_file"] = "%s/%s-auth.json" % (AUTH_DIR, fid)
    return 0


def cmd_history(repo, args, report):
    rc, out, _ = run(["git", "log", "--format=%h %ad %s", "--date=short", "--", MANIFEST_REL,
                      TRUSTED_REL], repo)
    report["history"] = [l for l in out.splitlines() if l.strip()] if rc == 0 else []
    report["verdict"] = "ok"
    return 0


# ---------------------------------------------------------------- paths（F065 / B-L05）
# 规则来源（D2 裁决）：GI-03 V1.3 §8.1–§8.4（四项路径 + P-5 正向白名单 + 字段级/内容级）
# 与 G-002-GATE-POLICY §4（拒绝条件）。规则内置为常量：本轮不改 policy.json，不改既有 verb 语义。
# 退出码：0 合规；3 命中拒绝条件；2 无法判定（前置缺失或检查器异常，fail-closed）。
PATH_RULES_VERSION = "GI03/8.1-8.4+POLICY/4"

FORBIDDEN_GLOBS = (
    ".universal-loop/**",
    ".ul-tx/**",
    ".godot/**",
    "**/*.brief.md",
    "**/attempt*",
    "**/*.log",
    "*.tmp",
    "**/*.tmp",
)

POSITIVE_PREFIXES = (
    "docs/features/**",
    "docs/evidence/**",
    "docs/progress.md",
    "docs/contracts/**",
    "docs/specs/**",
    "tests/**",
)

# 字段级白名单：状态机可写的键（其余键一律视为越权）
FEATURE_ENTRY_MUTABLE = (
    "status", "candidate", "review_ref", "budget_ref", "updated_at",
    "awaiting_review", "await_at", "accepted_by", "implemented_by",
    "tx_id", "completed_at",
)
# start / accept / block 状态机写手字段：只由 start、accept、block 写入，人工不得改。
# 这些键在 `start`（base→now 的差分区间内）本就会出现；把它们判成越权会让任何真实
# feature-list 在 start 之后一律误报（D2：不许任意扩大扫描误报）。
FEATURE_ENTRY_STATE_MACHINE = (
    "acceptance_profile", "frozen_profile", "frozen_at", "frozen_baseline",
    "base_commit", "candidate_base_digest", "candidate_commit",
    "candidate_content_digest", "run_id", "started_at", "spec", "task",
    "leaves", "blocked_by",
)
# 只读键：冻结后任何写入都是越权（含合同文件）
FEATURE_ENTRY_READONLY = (
    "allowed_paths", "dependencies", "depends_on", "scenarios",
    "acceptance_criteria", "level", "parent", "id", "contract_version",
)

CONTENT_MAX_BYTES = 1024 * 1024
CONTENT_BINARY_SNIFF = 8192
CONTENT_RULES = (
    ("CRED_ASSIGN",
     re.compile(r"(?i)\b(?:api[_-]?key|secret[_-]?key|access[_-]?token|auth[_-]?token|client[_-]?secret|password|passwd|passphrase)\b[\"']?\s*[:=]\s*[\"']?[A-Za-z0-9/+_.-]{12,}"),
     "疑似凭据赋值"),
    ("CRED_PRIVATE_KEY",
     re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----"),
     "私钥块"),
    ("CRED_TOKEN_SHAPE",
     re.compile(r"\b(?:gh[pousr]_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9_-]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16})\b"),
     "疑似访问令牌"),
    ("PATH_ABS_HOME",
     re.compile(r"(?:[A-Za-z]:\\+Users\\+[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+|/Users/[A-Za-z0-9._-]+)"),
     "绝对家目录路径"),
)


CONTROLLED_BUILTIN = (
    "docs/feature-list.json",
    "docs/feature-list-revisions.json",
    "docs/PROJECT_STATUS.md",
    "docs/progress.md",
    "docs/evidence/**",
)


def controlled_patterns(manifest):
    """受控写入面：manifest 声明 + 状态机内置写手文件。目录补 /** 才算子树。"""
    pats = list(CONTROLLED_BUILTIN)
    for entry in (manifest or {}).get("controlled") or []:
        p = (entry or {}).get("path") or ""
        if not p:
            continue
        pats.append(p)
        pats.append(p.rstrip("/") + "/**")
    return pats


def _git_paths(repo, argv):
    """返回 (paths, error)；失败时 paths 为 None。"""
    rc, txt, err = run(["git"] + list(argv), repo)
    if rc != 0:
        return None, (err or txt or "").strip() or "git %s 失败" % " ".join(argv)
    out = []
    for line in txt.replace("\r", "").split("\n"):
        line = line.strip()
        if line:
            out.append(norm_rel(line))
    return out, ""


def four_path_checks(repo, candidate="HEAD", base=None, remote="origin/main"):
    """GI-03 §8.1 的四项路径检查（只读）。

    P-1 暂存区：`git diff --cached`
    P-2 候选提交树：`git ls-tree -r`
    P-3 已跟踪禁止路径：`git ls-files` 中**基线之后新出现**的禁止路径（历史遗留不追溯）
    P-4 待推送范围：`git log <remote>..HEAD`
    """
    res = {}

    paths, err = _git_paths(repo, ["diff", "--cached", "--name-only"])
    res["P-1"] = {"name": "暂存区", "paths": paths, "error": err}

    paths, err = _git_paths(repo, ["ls-tree", "-r", "--name-only", candidate])
    res["P-2"] = {"name": "候选提交树", "paths": paths, "error": err}

    now, err_now = _git_paths(repo, ["ls-files"])
    if now is None:
        res["P-3"] = {"name": "已跟踪禁止路径", "paths": None, "error": err_now}
    else:
        old = None
        if base:
            old, _err_old = _git_paths(repo, ["ls-tree", "-r", "--name-only", base])
        pool = now if old is None else [p for p in now if p not in set(old)]
        res["P-3"] = {"name": "已跟踪禁止路径", "paths": [p for p in pool if any_glob(p, FORBIDDEN_GLOBS)],
                      "error": "", "scanned": len(now)}

    ok, _ = git_ok(repo, "rev-parse", "--verify", "--quiet", "%s^{commit}" % remote)
    if not ok:
        res["P-4"] = {"name": "待推送提交范围", "paths": None,
                      "error": "找不到 %s，无法判定待推送范围" % remote}
    else:
        paths, err = _git_paths(repo, ["log", "--name-only", "--pretty=format:", "%s..HEAD" % remote])
        res["P-4"] = {"name": "待推送提交范围", "paths": paths, "error": err}
    return res


def delta_paths(repo, base, candidate="HEAD"):
    """变更集（内容级扫描与 P-5 的判定对象）：base..candidate 的改动 + 暂存区。"""
    paths = []
    if base:
        got, err = _git_paths(repo, ["diff", "--name-only", "-M", "%s..%s" % (base, candidate)])
        if got is None:
            return None, err
        paths.extend(got)
    staged, err = _git_paths(repo, ["diff", "--cached", "--name-only"])
    if staged is None:
        return None, err
    paths.extend(staged)
    seen, out = set(), []
    for p in paths:
        if p not in seen:
            seen.add(p)
            out.append(p)
    return out, ""


def path_guard_violations(paths, allowed_paths, controlled_globs):
    """P-5：变更路径必须 ∈ 正向白名单，且（受控状态文件之外）∈ 合同 allowed_paths。"""
    viol = []
    for p in sorted(set(paths or [])):
        if any_glob(p, FORBIDDEN_GLOBS):
            viol.append({"check": "P-5", "path": p, "why": "命中禁止路径（GI-03 §8.3）"})
            continue
        if any_glob(p, controlled_globs):
            continue
        # 合同声明 allowed_paths 时以合同为准（唯一授权面）；未声明（无合同的试验仓）才用通用前缀。
        if allowed_paths:
            if not any_glob(p, allowed_paths):
                viol.append({"check": "P-5", "path": p, "why": "不在合同 allowed_paths 内（GI-03 §8.1）"})
            continue
        if not any_glob(p, POSITIVE_PREFIXES):
            viol.append({"check": "P-5", "path": p, "why": "不在正向白名单（GI-03 §8.1：不在白名单 = 拒绝）"})
    return viol


def _json_at(repo, rev, rel):
    rc, txt, _ = run(["git", "show", "%s:%s" % (rev, rel)], repo)
    if rc != 0:
        return None
    try:
        return json.loads(txt)
    except ValueError:
        return None


def _same(a, b):
    return json.dumps(a, sort_keys=True, ensure_ascii=False) == json.dumps(b, sort_keys=True, ensure_ascii=False)


def field_guard_violations(repo, base, fid):
    """GI-03 §8.2 字段级白名单：状态键可写，其余键与合同只读键一律越权。"""
    viol = []
    if not fid:
        return viol
    if not base:
        return [{"check": "field", "path": "docs/feature-list.json",
                 "why": "缺少 base 提交，无法判定字段级白名单（fail-closed）"}]
    old = _json_at(repo, base, "docs/feature-list.json")
    new = load_json(os.path.join(repo, "docs/feature-list.json"))
    if old is None or new is None:
        return [{"check": "field", "path": "docs/feature-list.json",
                 "why": "无法读取基线或当前 feature-list（fail-closed）"}]

    def pick(doc):
        for f in (doc.get("features") or []):
            if f.get("id") == fid:
                return f
        return None

    a, b = pick(old), pick(new)
    if a is None and b is not None:
        viol.append({"check": "field", "path": "docs/feature-list.json",
                     "why": "基线上没有 %s 条目（新增条目须先经合同冻结）" % fid})
    elif a is not None and b is None:
        viol.append({"check": "field", "path": "docs/feature-list.json", "why": "%s 条目被删除" % fid})
    elif a is not None and b is not None:
        for key in FEATURE_ENTRY_READONLY:
            if not _same(a.get(key), b.get(key)):
                viol.append({"check": "field", "path": "docs/feature-list.json",
                             "why": "禁止改字段 %s（GI-03 §8.2）" % key})
        for key in sorted(set(a) | set(b)):
            if (key in FEATURE_ENTRY_MUTABLE or key in FEATURE_ENTRY_READONLY
                    or key in FEATURE_ENTRY_STATE_MACHINE):
                continue
            if not _same(a.get(key), b.get(key)):
                viol.append({"check": "field", "path": "docs/feature-list.json",
                             "why": "字段 %s 不在可变白名单内" % key})

    rel = "docs/features/%s.json" % fid
    ca = _json_at(repo, base, rel)
    cb = load_json(os.path.join(repo, rel))
    if ca and cb:
        for key in FEATURE_ENTRY_READONLY:
            if key == "id" or _same(ca.get(key), cb.get(key)):
                continue
            viol.append({"check": "field", "path": rel, "why": "冻结后禁止改合同字段 %s" % key})
        for key in sorted(set(ca) | set(cb)):
            if key in FEATURE_ENTRY_READONLY:
                continue
            if not _same(ca.get(key), cb.get(key)):
                viol.append({"check": "field", "path": rel, "why": "合同字段 %s 冻结后被改" % key})
    return viol


def content_guard_violations(repo, paths, hostnames=None):
    """GI-03 §8.2 内容级规则：凭据 / 私钥 / 令牌 / 绝对家目录 / 机器名 / 大文件。

    只扫变更集里的文本文件；二进制（前 8KB 含 NUL）跳过；命中不回显原文。
    """
    rules = list(CONTENT_RULES)
    hosts = hostnames if hostnames is not None else [socket.gethostname()]
    for h in hosts or []:
        h = (h or "").strip()
        if len(h) >= 4:
            rules.append(("MACHINE_NAME",
                          re.compile(r"(?i)(?<![A-Za-z0-9_-])%s(?![A-Za-z0-9_-])" % re.escape(h)),
                          "疑似机器名"))
    viol = []
    for rel in sorted(set(paths or [])):
        full = os.path.join(repo, rel)
        if not os.path.isfile(full) or os.path.islink(full):
            continue
        try:
            size = os.path.getsize(full)
            if size > CONTENT_MAX_BYTES:
                viol.append({"check": "content", "path": rel,
                             "why": "超过 %d 字节，不得作为文本改动入选（GI-03 §8.2）" % CONTENT_MAX_BYTES})
                continue
            data = open(full, "rb").read()
        except OSError as exc:
            viol.append({"check": "content", "path": rel, "why": "读取失败（fail-closed）：%s" % exc})
            continue
        if b"\x00" in data[:CONTENT_BINARY_SNIFF]:
            continue
        text = data.decode("utf-8", "replace")
        for code, rx, why in rules:
            m = rx.search(text)
            if m:
                line = text.count("\n", 0, m.start()) + 1
                viol.append({"check": "content", "path": rel, "why": "%s（%s）第 %d 行" % (why, code, line)})
    return viol


SUPPORTED_PATH_RULES = (PATH_RULES_VERSION,)


def schema_guard(repo, fid):
    """合同/协议版本校验（GI-03 §5.1 SCHEMA_INVALID，退出码 2）。

    规则：合同若声明 `path_rules_version`，必须等于本工具的规则版本；`allowed_paths`
    必须是字符串数组；Feature 编号必须是 F### 形态。缺声明不报错（沿用冻结合同）。
    """
    problems = []
    if fid and not re.match(r"^F\d{3}$", fid):
        problems.append("SCHEMA_INVALID：Feature 编号必须是 F### 形态，收到 %r" % fid)
        return problems
    path = os.path.join(repo, "docs", "features", "%s.json" % fid)
    if not os.path.exists(path):
        # 合同是授权面的唯一来源，缺失不可能是合法状态（P2-01：此前整体跳过字段级检查）。
        problems.append("SCHEMA_INVALID：合同缺失 docs/features/%s.json" % fid)
        return problems
    try:
        with open(path, encoding="utf-8") as fh:
            contract = json.load(fh)
    except ValueError as exc:
        return ["SCHEMA_INVALID：合同不是合法 JSON（%s）" % exc]
    declared = contract.get("path_rules_version")
    if declared is not None and declared not in SUPPORTED_PATH_RULES:
        problems.append("SCHEMA_INVALID：合同声明 path_rules_version=%r，本工具仅支持 %s"
                        % (declared, list(SUPPORTED_PATH_RULES)))
    allowed = contract.get("allowed_paths")
    if allowed is not None and (not isinstance(allowed, list)
                                or any(not isinstance(x, str) for x in allowed)):
        problems.append("SCHEMA_INVALID：allowed_paths 必须是字符串数组")
    return problems


def _git_out(repo, *args):
    # R5-08：`git replace` 能用一个伪造对象覆盖真实提交对象，锚点比对必须跳过覆盖层
    env = dict(os.environ)
    env["GIT_NO_REPLACE_OBJECTS"] = "1"
    p = subprocess.run(["git"] + list(args), cwd=repo, env=env,
                       capture_output=True, text=True, errors="replace")
    return (p.returncode, p.stdout)


# P1-R6-01：`git replace` 能覆盖任意提交对象，`run()`（git diff）同样会被骗。
# 进程级关掉覆盖层，所有 git 调用（含子进程）一并生效。
os.environ["GIT_NO_REPLACE_OBJECTS"] = "1"
# R7-03：`git replace` 之外，`.git/info/grafts` 也能伪造祖先关系（让非后继基点通过）。
# 指向一个空文件 → git 不再读取任何 graft。
_GRAFT_SINK = os.path.join(tempfile.gettempdir(), "gmgf-empty-grafts-%d" % os.getpid())
try:
    with open(_GRAFT_SINK, "w") as _fh:
        _fh.write("")
    os.environ["GIT_GRAFT_FILE"] = _GRAFT_SINK
except OSError:
    pass


_FREEZE_INTRO_CACHE = {}


def _is_shallow(repo):
    rc, out = _git_out(repo, "rev-parse", "--is-shallow-repository")
    return rc == 0 and out.strip() == "true"


def freeze_intro_commit(repo, fid, rel="docs/feature-list.json"):
    """定位「该 Feature 首次带着 frozen_baseline/base_commit 出现的提交」。

    不用 `-S` 搜字面量：条目被改名、键被改名、删除后重建都能绕过字面量搜索，
    改为逐提交扫描 feature-list，找最早一个「id 相同且已冻结」的版本。
    """
    key = (os.path.abspath(repo), fid)
    if key in _FREEZE_INTRO_CACHE:
        return _FREEZE_INTRO_CACHE[key]
    # R5-05：不设条数上限（上限会让冻结记录掉出窗口而静默跳过）
    # R5-06：只走 first-parent，侧分支上的伪造提交（旧日期 + 廉价冻结）不能当引入提交
    rc, out = _git_out(repo, "rev-list", "--reverse", "--first-parent", "HEAD", "--", rel)
    found = None
    if rc == 0:
        for sha in [l.strip() for l in out.splitlines() if l.strip()]:
            rc2, blob = _git_out(repo, "show", "%s:%s" % (sha, rel.replace(os.sep, "/")))
            if rc2 != 0:
                continue
            try:
                doc = json.loads(blob)
            except ValueError:
                continue
            for f in (doc.get("features") or []):
                if (isinstance(f, dict) and f.get("id") == fid
                        and (f.get("frozen_baseline") is not None or f.get("base_commit"))):
                    found = sha
                    break
            if found:
                break
    _FREEZE_INTRO_CACHE[key] = found
    return found


def _entry_in_doc(doc, fid):
    for f in ((doc or {}).get("features") or []):
        if isinstance(f, dict) and f.get("id") == fid:
            return f
    return {}


def _dirty(repo, rel):
    rc, out = _git_out(repo, "status", "--porcelain", "--", rel)
    return rc == 0 and bool(out.strip())


def _changed_in_commit(repo, sha, rel):
    rc, out = _git_out(repo, "diff-tree", "--no-commit-id", "--name-only", "-r", sha)
    return rc == 0 and rel in out.splitlines()


_VALUE_AUTH_CACHE = {}
_SNAP_TRACKED_CACHE = {}


def freeze_value_authorized(repo, fid, entry, key):
    """现值是否来自「经授权的重新冻结」：改写冻结值的提交必须同时改授权记录。

    - `freeze --refresh` / 重新 `start` / 冻结值纠正 = 授权记录与 feature-list 同一提交刷新；
    - 只在 feature-list 上偷偷改 = 本函数返回 False，由调用方判 SCHEMA_INVALID。
    工作区尚未提交的形态（刚 start、首个提交前）要求授权文件同样处于未提交改动状态。
    """
    rel = "docs/feature-list.json"
    auth_rel = "docs/evidence/guard/%s-auth.json" % fid
    ck = (os.path.abspath(repo), fid, key)
    if ck in _VALUE_AUTH_CACHE:
        return _VALUE_AUTH_CACHE[ck]
    ok = False
    rc, head_blob = _git_out(repo, "show", "HEAD:%s" % rel)
    if rc == 0:
        try:
            head_entry = _entry_in_doc(json.loads(head_blob), fid)
        except ValueError:
            head_entry = {}
        if head_entry.get(key) != entry.get(key):
            # 未提交的冻结数据变更：授权记录必须同时是脏的，且基点一致
            auth = load_json(os.path.join(repo, auth_rel)) or {}
            ok = (_dirty(repo, auth_rel)
                  and auth.get("base_commit") == entry.get("base_commit"))
            _VALUE_AUTH_CACHE[ck] = ok
            return ok
    # 已提交：找「把当前值写进来」的那个提交，要求它同时改了授权记录
    rc, out = _git_out(repo, "rev-list", "--first-parent", "HEAD", "--", rel)
    prev = None
    for sha in [l.strip() for l in out.splitlines() if l.strip()]:
        rc2, blob = _git_out(repo, "show", "%s:%s" % (sha, rel))
        if rc2 != 0:
            prev = None
            continue
        try:
            cur = _entry_in_doc(json.loads(blob), fid)
        except ValueError:
            prev = None
            continue
        if cur.get(key) == entry.get(key) and (prev is None or prev.get(key) != entry.get(key)):
            ok = _changed_in_commit(repo, sha, auth_rel)
            break
        prev = cur
    _VALUE_AUTH_CACHE[ck] = ok
    return ok


def audit_base(repo, fid, entry):
    """审计窗口起点（R7-01）：取冻结引入提交里的 base_commit，而不是可写现值。

    base..HEAD 是 P-5、字段级与内容扫描的唯一输入；让这个起点跟着可写字段前移，
    等于允许把越界内容移出窗口。引入提交里的值一经写入即随历史固定。
    """
    commit = freeze_intro_commit(repo, fid)
    if commit:
        rc, out = _git_out(repo, "show", "%s:docs/feature-list.json" % commit)
        if rc == 0:
            try:
                old = _entry_in_doc(json.loads(out), fid)
            except ValueError:
                old = {}
            if re.match(r"^[0-9a-f]{40}$", str(old.get("base_commit") or "")):
                return old["base_commit"]
    return (entry or {}).get("base_commit")


def _same_json(a, b):
    """类型严格的相等：`True` 和 `1` 在 Python 里相等，但在冻结数据里是两回事。"""
    try:
        return json.dumps(a, sort_keys=True) == json.dumps(b, sort_keys=True)
    except (TypeError, ValueError):
        return False


def _anchor_weakened(old_val, new_val):
    """冻结数据只许抬高：任何类型改写、字段删除、清单缺项、数值下调都是削弱。"""
    if isinstance(old_val, dict):
        if not isinstance(new_val, dict):
            return "冻结结构被改成非结构（%r）" % (new_val,)
        for k, v in old_val.items():
            if k not in new_val:
                return "冻结字段 %s 被删除" % k
            sub = _anchor_weakened(v, new_val[k])
            if sub:
                return sub
        return None
    if isinstance(old_val, bool) or isinstance(new_val, bool):
        # 168 -> true 会被 int() 读成 1，等于把门槛降到 1
        if isinstance(new_val, bool) != isinstance(old_val, bool):
            return "布尔与数值混淆 %r→%r" % (old_val, new_val)
        return None
    if isinstance(old_val, (int, float)):
        if not isinstance(new_val, (int, float)):
            return "冻结数值 %r 被改成 %r" % (old_val, new_val)
        if new_val < old_val:
            return "冻结阈值下调 %s→%s" % (old_val, new_val)
        return None
    if isinstance(old_val, str):
        if not isinstance(new_val, str):
            return "冻结字段被改成非字符串 %r" % (new_val,)
        if new_val != old_val:
            return "冻结字段 %r 被改写为 %r" % (old_val, new_val)
        return None
    if isinstance(old_val, list):
        if not isinstance(new_val, list):
            return "冻结清单被改成非清单"
        missing = [x for x in old_val if x not in new_val]
        if missing:
            return "冻结清单少 %d 项（例：%s）" % (len(missing), str(missing[0])[:24])
        return None
    return None


def _snapshot_was_tracked(repo):
    """快照是否曾被提交过（用于区分「历史从未有快照」与「快照被删除」）。"""
    key = os.path.abspath(repo)
    if key in _SNAP_TRACKED_CACHE:
        return _SNAP_TRACKED_CACHE[key]
    proc = subprocess.run(["git", "-C", repo, "log", "--all", "--format=%H", "--",
                           ACCEPTED_ANCHORS_REL], capture_output=True, text=True)
    tracked = bool((proc.stdout or "").strip())
    _SNAP_TRACKED_CACHE[key] = tracked
    return tracked


def _accepted_anchors(repo, problems):
    """读取验收锚快照。返回 None 表示停检（fail-closed），否则返回 {fid: anchor}。

    缺失或损坏有两种处境，判据不同：
      * 文件存在但结构非法 —— 一律 SCHEMA_INVALID（没人能合法写成非字典）；
      * 文件不存在但历史上提交过 —— 同样 SCHEMA_INVALID（删除快照不能换来豁免）。
    从未有过快照的仓库（F066 之前的夹具/孤儿仓）按空快照处理，与修复前行为一致。
    """
    path = os.path.join(repo, ACCEPTED_ANCHORS_REL)
    doc = load_json(path)
    anchors = doc.get("anchors") if isinstance(doc, dict) else None
    if isinstance(anchors, dict):
        return anchors
    if os.path.exists(path) or _snapshot_was_tracked(repo):
        problems.append("SCHEMA_INVALID：%s 缺失或结构非法（fail-closed）" % ACCEPTED_ANCHORS_REL)
        return None
    return {}


def _anchor_snapshot_problems(fid, snap, entry, problems):
    """历史 Feature 与封印快照逐字段比对：基线只许抬高，基点不得偏离。"""
    weakened = _anchor_weakened(snap.get("frozen_baseline"), entry.get("frozen_baseline"))
    if weakened:
        problems.append("SCHEMA_INVALID：%s 的冻结基线低于验收快照（%s）" % (fid, weakened))
    if snap.get("base_commit") != entry.get("base_commit"):
        problems.append("SCHEMA_INVALID：%s 的 base_commit 偏离验收快照（%s→%s）"
                        % (fid, str(snap.get("base_commit"))[:12],
                           str(entry.get("base_commit"))[:12]))


def frozen_anchor_problems(repo, fid, entry):
    """P1-05/P1-10：冻结数据一经引入即不可改——除非改动带着授权记录一起刷新。"""
    problems = []
    if _is_shallow(repo):
        problems.append("SCHEMA_INVALID：仓库是浅克隆，无法校验 %s 的冻结锚（请 fetch 完整历史）" % fid)
        return problems
    if not entry:
        if freeze_intro_commit(repo, fid):
            problems.append("SCHEMA_INVALID：%s 的 feature-list 条目缺失，而历史中存在冻结记录"
                            "（冻结锚点不可通过删除条目摘除）" % fid)
        return problems
    # G-11 / F066：验收记录不再等于免检。历史 Feature 以封印快照为锚（只许抬高），
    # 不在快照中的 Feature（含 F066 之后新增并验收者）落回下方「冻结引入提交」比对，
    # 保证任何 Feature 在 done 之后都仍有一根可复算的锚，不存在「无锚即豁免」的第三种状态。
    snap = _accepted_anchors(repo, problems)
    if snap is None:
        return problems
    if fid in snap:
        anchor = snap.get(fid)
        if not isinstance(anchor, dict):
            # 快照条目必须是对象；非对象一律按结构非法处理（独立复核 P2-1）。
            problems.append("SCHEMA_INVALID：验收锚快照中 %s 的条目不是对象（%s）"
                            % (fid, type(anchor).__name__))
            return problems
        _anchor_snapshot_problems(fid, anchor, entry, problems)
        return problems
    commit = freeze_intro_commit(repo, fid)
    if not commit:
        # F066 独立复核 P1-1：不在快照内的 Feature 必须有可复算的冻结锚。
        # 原实现在此用自写的 docs/evidence/guard/<fid>-auth.json 兜底放行，
        # 等于第三种「无锚即豁免」状态，与 F066 验收准则冲突，现改为 fail-closed。
        if entry.get("status") in ("done", "obsolete_done"):
            # 已验收却定位不到冻结锚 = 无锚即豁免，必须拒（独立复核 P1-1）。
            problems.append("SCHEMA_INVALID：无法在历史中定位 %s 的冻结引入提交"
                            "（已验收的 Feature 必须有可复算的冻结锚；浅克隆需 fetch 完整历史）" % fid)
            return problems
        if entry.get("frozen_baseline") is not None:
            auth = load_json(os.path.join(repo, "docs", "evidence", "guard",
                                          "%s-auth.json" % fid)) or {}
            if auth.get("base_commit") == entry.get("base_commit"):
                return problems
            problems.append("SCHEMA_INVALID：无法在历史中定位 %s 的冻结引入提交"
                            "（历史不完整或锚点伪造，浅克隆需 fetch 完整历史）" % fid)
        return problems
    rc, out = _git_out(repo, "show", "%s:docs/feature-list.json" % commit)
    if rc != 0:
        return problems
    try:
        old = _entry_in_doc(json.loads(out), fid)
    except ValueError:
        return problems
    for key, label in (("frozen_baseline", "冻结基线"), ("base_commit", "冻结基点")):
        if key not in old:
            continue
        if key not in entry:
            problems.append("SCHEMA_INVALID：%s 的 %s 被摘除（冻结锚点不可移除）" % (fid, key))
            continue
        if _same_json(old.get(key), entry.get(key)):
            continue
        # 只许抬高：下调阈值/删要求/改类型一律拒绝，改授权记录也不能豁免。
        # base_commit 是字符串，它的合法变化由下面的 40hex/祖先/同步 规则单独判定。
        weaken = None
        if key == "frozen_baseline":
            weaken = _anchor_weakened(old.get(key), entry.get(key))
            if not weaken and isinstance(old.get(key), dict):
                o_ret, n_ret = old[key].get("gov_retired"), entry[key].get("gov_retired")
                if isinstance(o_ret, list) and o_ret != n_ret:
                    weaken = "gov_retired 变化（新增即授权删除测试）"
        if weaken:
            problems.append("SCHEMA_INVALID：%s %s在冻结引入提交 %s 之后被削弱（%s）"
                            % (fid, label, commit[:12], weaken))
            continue
        if not freeze_value_authorized(repo, fid, entry, key):
            problems.append("SCHEMA_INVALID：%s %s 在冻结引入提交 %s 之后被改动，"
                            "且没有与授权记录同步刷新" % (label, key, commit[:12]))
            continue
        if key == "base_commit":
            cur = str(entry.get(key) or "")
            if not re.match(r"^[0-9a-f]{40}$", cur):
                problems.append("SCHEMA_INVALID：%s 的 base_commit %r 不是 40 位提交哈希"
                                % (fid, cur))
                continue
            for ref, label in ((str(old[key]), "旧基点"), (cur, "当前基点")):
                rc2, _ = _git_out(repo, "merge-base", "--is-ancestor", ref, "HEAD")
                if rc2 != 0:
                    problems.append("SCHEMA_INVALID：%s 的%s %s 不在 HEAD 历史中"
                                    "（审计窗口可被前移或侧分支基点缩短，R7-01）"
                                    % (fid, label, ref[:12]))
                    break
    return problems


def feature_entry(repo, fid):
    """返回 docs/feature-list.json 中该 Feature 的条目（缺失返回 {}）。"""
    doc = load_json(os.path.join(repo, "docs", "feature-list.json")) or {}
    for f in (doc.get("features") or []):
        if isinstance(f, dict) and f.get("id") == fid:
            return f
    return {}


_HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
_HEX40_RE = re.compile(r"^[0-9a-f]{40}$")


def _evidence_looks_real(repo, fid, rel):
    """证据必须长得像 produce 的真产物：路径形状、运行时间戳、内容摘要、命令记录。"""
    rel = str(rel or "").replace("\\", "/")
    pat = r"^docs/evidence/gates/%s/\d{8}T\d{6}Z-[0-9A-Za-z.-]+/evidence\.json$" % re.escape(fid)
    if not re.match(pat, rel):
        return False
    full = os.path.join(repo, rel)
    if not os.path.isfile(full):
        return False
    doc = load_json(full)
    if not isinstance(doc, dict):
        return False
    if not _HEX64_RE.match(str(doc.get("candidate_content_digest") or "")):
        return False
    if not (isinstance(doc.get("commands"), list) and doc["commands"]):
        return False
    if doc.get("feature") not in (None, fid):
        return False
    return True


def _review_looks_real(repo, rel):
    rel = str(rel or "").replace("\\", "/")
    if not rel.startswith("docs/") or not rel.endswith((".md", ".json")):
        return False
    full = os.path.join(repo, rel)
    try:
        return os.path.isfile(full) and os.path.getsize(full) > 0
    except OSError:
        return False


def _load_acceptance_history():
    """G-021-A：与 audit 共用的唯一判据模块；加载失败返回 None（调用方 fail-closed）。"""
    try:
        import acceptance_history as _ah
        return _ah
    except Exception:
        try:
            import importlib.util as _ilu
            _p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "acceptance_history.py")
            _spec = _ilu.spec_from_file_location("_gmgf_acceptance_history", _p)
            _ah = _ilu.module_from_spec(_spec)
            _spec.loader.exec_module(_ah)
            return _ah
        except Exception:
            return None


def acceptance_eval(repo):
    """返回 (模块, 求值结果)；任一不可得时对应位置为 None。"""
    ah = _load_acceptance_history()
    if ah is None:
        return None, None
    try:
        return ah, ah.evaluate(repo)
    except Exception:
        return ah, None


def accepted_in_history(repo, fid):
    """该 Feature 是否在 accept-history 中有可核对的验收记录（不是只看 status 字段）。

    P1-09：只有 feature 名的记录、或自建一个空 JSON 就能激活豁免，改用产物形状校验：
    tx_id 形状 + 证据路径形状与内容（64 位摘要、命令列表）+ 审查文件存在且非空。

    G-017：判定统一交给 acceptance_history（唯一实现，与 audit / check-paths 共用）：
      * 只读封印提交的 Git 树（`trusted_governance_commit`），**不读工作区**；
      * 沿 HEAD 一级父链校验 tx_id 集合单调、白名单集合等式、证据摘要三元组；
      * 任何不确定（模块缺失、异常、浅克隆）一律 fail-closed 返回 False。
    """
    _ah, res = acceptance_eval(repo)
    if res is None:
        return False
    # G-021-A：任何 hard 码（含未知码）都让该 Feature 失去豁免资格，与 audit 同等级。
    if _ah.hard_codes(res):
        return False
    return bool(_ah.accepted_now(res, fid))


def load_auth_scope_baseline(repo):
    """读取已验收历史的授权面基线快照；缺失或结构不对返回 None（由调用方 fail-closed）。"""
    doc = load_json(os.path.join(repo, AUTH_SCOPE_BASELINE_REL))
    if not isinstance(doc, dict) or doc.get("schema") != SCHEMA_AUTH_SCOPE:
        return None
    feats = doc.get("features")
    return feats if isinstance(feats, dict) else None


# ---------------------------------------------------------------- G-016：历史授权面派生锚
# 背景（TD-08）：G-015 的快照只收录封印当时已验收的 Feature（F061–F066）。此后任何
# Feature 正常验收完成（done_hist=True）都会落在「快照未收录」分支，被一律判成
# SCHEMA_INVALID —— 验收成功即自动违反一个自己无法满足的前置条件（自锁）。
# G-016 不再让「未收录」等于「拒绝」，也不让「未收录」等于「放行」，改为在**未收录**时
# 从该 Feature 的验收事务派生一个可复现的历史授权锚，再按「只可收窄」判定。
# 派生锚只用于收窄判定：它从不颁发新路径，因此自动入册 ≠ 自动授权。
#
# 信任边界（必须随代码一起读）：
#   * Git 提交哈希是内容寻址，不是身份认证；reviewed_by/accepted_by 是记录，不是签名。
#   * accept-history.json 与 docs/evidence/** 都不在 protection 清单内 —— 同权限环境下
#     它们可被改写，因此本机制只提供「流程级可追溯 + 单调性」，不提供防恶意管理员、防
#     历史重写或不可否认性。
#   * 因此这里的每个环节都尽量锚在**不可变对象**上：候选提交的树、该树里的 blob 字节、
#     以及用 blob 复算出的摘要；当前 HEAD、当前 auth 字段一律不作为凭据。
SCHEMA_GATE_EVIDENCE = "gmgf.gate-evidence/1"


def _git_bytes(repo, *args):
    """取原始字节（不做编码转换）：用于按 blob 复算摘要、逐字节比对。

    与 `_git_out` 一样关掉 `git replace` 覆盖层：否则伪造对象可以冒充历史提交。
    """
    env = dict(os.environ)
    env["GIT_NO_REPLACE_OBJECTS"] = "1"
    p = subprocess.run(["git"] + list(args), cwd=repo, env=env, capture_output=True)
    return (p.returncode, p.stdout)


def _blob_json(repo, rev, rel):
    """按 (commit, path) 从对象库读 JSON：返回 (doc|None, 原因)。

    读的是**该提交里的字节**，不是工作区文件 —— 工作区会随后续改动漂移。
    """
    if not _HEX40_RE.match(str(rev or "")):
        return None, "提交号不合法"
    rc, raw = _git_bytes(repo, "cat-file", "blob", "%s:%s" % (rev, rel))
    if rc != 0:
        return None, "提交 %s 中读不到 %s" % (str(rev)[:12], rel)
    try:
        return json.loads(raw.decode("utf-8-sig")), ""
    except ValueError:
        return None, "%s 在提交 %s 中不是合法 JSON" % (rel, str(rev)[:12])


def _acceptance_revision(repo, fid):
    """取该 Feature **最后一次**形状合格的验收事务；形状不合格一律当缺失。

    形状门槛复用 `accepted_in_history` 的判定（tx_id 形状 + 证据形状 + 审查记录非空），
    否则「自建一个 JSON 就激活派生」会变成新的自我授权通道。
    """
    doc = load_json(os.path.join(repo, "docs", "evidence", "accept-history.json")) or {}
    tx_re = re.compile(r"^tx-%s-[0-9a-f]{12}$" % re.escape(fid))
    picked = None
    for rev in (doc.get("revisions") or []):
        if not isinstance(rev, dict) or rev.get("feature") != fid:
            continue
        if not tx_re.match(str(rev.get("tx_id") or "")):
            continue
        if not _evidence_looks_real(repo, fid, rev.get("evidence")):
            continue
        if not _review_looks_real(repo, rev.get("review")):
            continue
        picked = rev
    return picked


def _evidence_commit(repo, ev_rel):
    """证据文件的**引入提交**必须唯一：多引入点说明历史被重写或重复登记。"""
    rc, out = _git_out(repo, "log", "--diff-filter=A", "--format=%H", "--", ev_rel)
    if rc != 0:
        return None, "无法枚举 %s 的引入提交" % ev_rel
    adds = [ln.strip() for ln in out.splitlines() if _HEX40_RE.match(ln.strip())]
    if not adds:
        return None, "证据 %s 从未被提交（工作区里的文件不能当历史凭据）" % ev_rel
    if len(adds) > 1:
        return None, "证据 %s 有 %d 个引入提交（历史不唯一）" % (ev_rel, len(adds))
    return adds[0], ""


def derive_auth_anchor(repo, fid):
    """从验收事务派生「验收时刻」的授权面锚；返回 (anchor|None, problems)。

    三件可复现的历史事实构成信任：
      1. 验收事务给出候选提交 C、证据路径与审查记录（形状必须合格）；
      2. 证据的引入提交 A 必须唯一，且证据内容自证 C 的**树**（candidate.tree == C^{tree}）；
      3. 授权与合同按 C 取 blob，`spec_digest` 用 blob 复算 —— 合同被改过就对不上。

    关于「证据藏在候选提交里」：实测（F066 `49328fb`、F068 `0629913`）证据文件都不在候选
    提交 C 中，而是由紧随其后的验收提交 A 引入（run_id 里嵌的是 C 的短 SHA）。所以落点定为
    「证据在其引入提交 A 中，且 A 以 C 为祖先；A 不得改动授权与合同」——见 G-016 交付物
    `G016-IMPLEMENTATION-REPORT.md` §3 的 SD-01 说明。任何一步不成立都返回 problems，
    由调用方 fail-closed，绝不降级放行。
    """
    rev = _acceptance_revision(repo, fid)
    if not isinstance(rev, dict):
        return None, ["缺少形状合格的验收事务（accept-history 中无同名 + tx_id + 证据 + 审查记录）"]
    cand = str(rev.get("candidate_commit") or "")
    if not _HEX40_RE.match(cand):
        return None, ["验收事务缺合法 candidate_commit（无法定位候选提交）"]
    ev_rel = norm_rel(str(rev.get("evidence") or ""))
    if not _evidence_looks_real(repo, fid, ev_rel):
        return None, ["验收证据 %r 形状不合格（不是 produce 产物）" % ev_rel]
    if not _review_looks_real(repo, rev.get("review")):
        return None, ["验收审查记录缺失或为空（%r）" % rev.get("review")]

    acc, why = _evidence_commit(repo, ev_rel)
    if acc is None:
        return None, [why]

    probs = []
    rc, out = _git_out(repo, "rev-parse", "%s^{tree}" % cand)
    if rc != 0:
        return None, ["候选提交 %s 在对象库中不存在" % cand[:12]]
    cand_tree = out.strip()
    rc, _ignore = _git_out(repo, "merge-base", "--is-ancestor", cand, acc)
    if rc != 0:
        probs.append("候选提交 %s 不是证据引入提交 %s 的祖先（验收事务与证据不匹配）"
                     % (cand[:12], acc[:12]))

    ev, why = _blob_json(repo, acc, ev_rel)
    if ev is None:
        return None, ["验收证据在其引入提交 %s 中读不到或不可解析：%s" % (acc[:12], why)]
    if ev.get("schema") != SCHEMA_GATE_EVIDENCE:
        probs.append("验收证据 schema %r 非 %s" % (ev.get("schema"), SCHEMA_GATE_EVIDENCE))
    if ev.get("feature") not in (None, fid):
        probs.append("验收证据归属 %r 与 %s 不一致" % (ev.get("feature"), fid))
    cobj = ev.get("candidate") if isinstance(ev.get("candidate"), dict) else {}
    if str(cobj.get("commit") or "") != cand:
        probs.append("验收证据里的 candidate.commit 与验收事务记录的候选提交不一致")
    if str(cobj.get("tree") or "") != cand_tree:
        probs.append("验收证据里的 candidate.tree 与候选提交的实际树不一致（候选未冻结）")
    if str(ev.get("candidate_content_digest") or "") != str(rev.get("candidate_content_digest") or ""):
        probs.append("验收证据的内容摘要与验收事务记录不一致")
    run_dir = posixpath.dirname(ev_rel)
    if str(ev.get("run_id") or "") != posixpath.basename(run_dir):
        probs.append("验收证据的 run_id 与所在目录名不一致")
    if norm_rel(str(ev.get("log_dir") or "")) != run_dir:
        probs.append("验收证据的 log_dir 与证据路径不一致")

    auth_rel = "%s/%s-auth.json" % (AUTH_DIR, fid)
    spec_rel = "docs/features/%s.json" % fid
    hist, why_a = _blob_json(repo, cand, auth_rel)
    if hist is None:
        return None, ["候选提交 %s 中没有冻结授权文件 %s（%s）" % (cand[:12], auth_rel, why_a)]
    contract, why_s = _blob_json(repo, cand, spec_rel)
    if contract is None:
        return None, ["候选提交 %s 中没有合同 %s（%s）" % (cand[:12], spec_rel, why_s)]
    if hist.get("schema") != SCHEMA_AUTH:
        probs.append("历史授权文件 schema %r 非 %s" % (hist.get("schema"), SCHEMA_AUTH))
    if hist.get("feature") != fid:
        probs.append("历史授权文件归属 %r 与 %s 不一致" % (hist.get("feature"), fid))
    hist_paths = hist.get("allowed_paths")
    if not (isinstance(hist_paths, list) and hist_paths
            and all(isinstance(x, str) and x for x in hist_paths)):
        return None, ["历史授权文件的 allowed_paths 缺失或非法（无可比对的授权面）"]
    spec_files = hist.get("spec_files")
    if not (isinstance(spec_files, list) and spec_rel in spec_files):
        probs.append("历史授权未覆盖合同 %s（合同完整性不可证）" % spec_rel)
    base = str(hist.get("base_commit") or "")
    if not _HEX40_RE.match(base):
        probs.append("历史授权缺合法 base_commit（授权锚点不可缺省）")
    else:
        rc, _ignore = _git_out(repo, "merge-base", "--is-ancestor", base, cand)
        if rc != 0:
            probs.append("历史授权的 base_commit %s 不是候选提交的祖先" % base[:12])

    # spec_digest 用候选提交里的 blob 复算：合同事后被改，这里必然对不上。
    parts, missing = [], []
    for rel in (spec_files if isinstance(spec_files, list) else []):
        rc, raw = _git_bytes(repo, "cat-file", "blob", "%s:%s" % (cand, rel))
        if rc != 0:
            missing.append(rel)
            continue
        parts.append("%s\0%s" % (rel, sha256_bytes(raw.replace(b"\r\n", b"\n"))))
    if missing:
        probs.append("历史授权的 spec_files 在候选提交中缺失：%r" % sorted(missing))
    elif sha256_bytes("\n".join(parts).encode("utf-8")) != hist.get("spec_digest"):
        probs.append("spec_digest 与候选提交中的合同不一致（合同被改或授权被伪造）")

    # 验收提交不得改动授权与合同：否则「验收时刻的授权面」就不是候选提交里那一份。
    for rel in (auth_rel, spec_rel):
        rc_a, raw_a = _git_bytes(repo, "cat-file", "blob", "%s:%s" % (acc, rel))
        rc_c, raw_c = _git_bytes(repo, "cat-file", "blob", "%s:%s" % (cand, rel))
        if rc_a != 0 or rc_c != 0 or raw_a != raw_c:
            probs.append("验收提交 %s 改动了 %s（验收时刻的授权面不可信）" % (acc[:12], rel))

    want_contract = contract.get("allowed_paths")
    if not (isinstance(want_contract, list) and all(isinstance(x, str) for x in want_contract)):
        return None, ["候选提交中合同 %s 的 allowed_paths 缺失或非法" % spec_rel]
    if probs:
        return None, probs
    return {
        "candidate": cand,
        "accept_commit": acc,
        "evidence": ev_rel,
        "auth_path": auth_rel,
        "spec_path": spec_rel,
        "allowed_paths": sorted(set(hist_paths)),
        "contract_allowed_paths": sorted(set(want_contract)),
        "spec_digest": hist.get("spec_digest"),
    }, []


def auth_scope_derived_problems(repo, fid, auth, done_hist=True):
    """未收录快照的**已验收** Feature：用派生锚做单调性判定（只可收窄，不可新增）。

    `done_hist=False` 时直接拒绝：派生分支只服务已验收历史，未验收的 Feature 仍走
    合同等式校验，不能借派生锚规避「auth 必须等于合同」的门槛。
    """
    if not done_hist:
        return ["SCHEMA_INVALID：仅已验收历史（done_hist）可走派生授权锚；%s 状态不符" % fid]
    anchor, why = derive_auth_anchor(repo, fid)
    if anchor is None:
        return ["SCHEMA_INVALID：基线快照未收录已验收 Feature %s，且无法从历史验收事务派生授权面锚：%s"
                % (fid, "；".join(why))]

    got = auth.get("allowed_paths")
    if not (isinstance(got, list) and all(isinstance(x, str) for x in got)):
        return ["SCHEMA_INVALID：%s 的 auth.allowed_paths 缺失或非法（已验收历史不允许摘掉授权面）" % fid]
    problems = []
    added = sorted(set(got) - set(anchor["allowed_paths"]))
    if added:
        problems.append("SCHEMA_INVALID：授权面在已验收后被加宽（多出 %r，历史锚为候选提交 %s）；"
                        "新增路径须走新的合法授权程序，不得自行修改 auth.json"
                        % (added, anchor["candidate"][:12]))

    contract = load_json(os.path.join(repo, anchor["spec_path"])) or {}
    want = contract.get("allowed_paths")
    if not (isinstance(want, list) and all(isinstance(x, str) for x in want)):
        problems.append("SCHEMA_INVALID：合同 %s 的 allowed_paths 缺失或非法" % anchor["spec_path"])
    else:
        cadd = sorted(set(want) - set(anchor["contract_allowed_paths"]))
        if cadd:
            problems.append("SCHEMA_INVALID：合同授权面在已验收后被加宽（多出 %r，历史合同为 %s）；"
                            "合同门槛不得事后放宽" % (cadd, anchor["candidate"][:12]))
    return problems


def auth_scope_history_problems(repo, fid, auth, baseline):
    """已验收历史（done_hist）的授权面单调性：相对历史快照**只可收窄，不可新增**。

    为什么要有快照：`done_hist` 的等式校验被豁免，是为了不改写历史门槛（F064 的 auth
    面历史上就宽于合同）。但豁免让「加宽」也变得无声——F064 实测：合同 2 条、auth 12 条，
    原样跑 problems=0。快照把豁免从「随意」收紧成「单调」。

    快照为什么不能自证：快照里的 allowed_paths 若只凭自己声明的 sha256 作数，改一句 JSON
    就等于合法。因此每条记录的 source_commit 必须在 Git 对象库里能复现出**逐条相同**的
    allowed_paths —— 手改快照而不改历史，校验立刻不一致。
    """
    problems = []
    rel = "%s/%s-auth.json" % (AUTH_DIR, fid)
    if baseline is None:
        return ["SCHEMA_INVALID：缺少授权面基线快照 %s（已验收历史不可豁免）" % AUTH_SCOPE_BASELINE_REL]
    rec = baseline.get(fid)
    if not isinstance(rec, dict):
        # G-016：快照只收录 G-015 封印当时已验收的 Feature（F061–F066）。此后任何 Feature
        # 正常验收完成都会落在这一分支（TD-08：验收成功即自锁）。未收录不再等于拒绝，
        # 也不等于放行：改为从该 Feature 的验收事务派生历史授权锚，派生不出即 fail-closed。
        return auth_scope_derived_problems(repo, fid, auth)
    snap = rec.get("allowed_paths")
    if not (isinstance(snap, list) and all(isinstance(x, str) for x in snap)):
        return ["SCHEMA_INVALID：基线快照中 %s 的 allowed_paths 缺失或非法" % fid]

    src = str(rec.get("source_commit") or "")
    if not _HEX40_RE.match(src):
        problems.append("SCHEMA_INVALID：基线快照中 %s 缺合法 source_commit（快照不可自证）" % fid)
    else:
        ok, raw = git_ok(repo, "show", "%s:%s" % (src, rel))
        if not ok:
            problems.append("SCHEMA_INVALID：基线快照的 source_commit %s 中没有 %s" % (src[:12], rel))
        else:
            try:
                hist = json.loads(raw) or {}
            except ValueError:
                hist = {}
            if sorted(hist.get("allowed_paths") or []) != sorted(snap):
                problems.append("SCHEMA_INVALID：基线快照中 %s 的授权面与提交 %s 的历史内容不一致（快照疑似手改）"
                                % (fid, src[:12]))

    got = auth.get("allowed_paths")
    if not isinstance(got, list):
        problems.append("SCHEMA_INVALID：%s 的 auth.allowed_paths 缺失（已验收历史不允许摘掉授权面）" % fid)
        return problems
    added = sorted(set(got) - set(snap))
    if added:
        problems.append("SCHEMA_INVALID：授权面在已验收后被加宽（多出 %r）；新增路径须走新的合法授权程序，"
                        "不得自行修改 auth.json" % added)
    return problems


def auth_scope_problems(repo, fid, auth):
    """授权面（<FID>-auth.json 的 allowed_paths）必须与合同声明逐条一致。

    授权面位于 `docs/evidence/**`（受控写手面），本身不被 check-paths 拦截；
    若允许它与合同各自声明，开发者只需改写自己的 auth.json 就能自我扩权
    （P1-01）。合同字段冻结后受 field_guard 保护，因此以合同为准做交叉校验。
    """
    if _is_shallow(repo):
        return ["SCHEMA_INVALID：仓库是浅克隆，无法核对 %s 的授权面与冻结基点（请 fetch 完整历史）" % fid]

    problems = []
    if not fid or auth is None:
        return problems
    path = os.path.join(repo, "docs", "features", "%s.json" % fid)
    if not os.path.exists(path):
        return problems  # 缺失已由 schema_guard 报出
    try:
        with open(path, encoding="utf-8") as fh:
            contract = json.load(fh)
    except ValueError:
        return problems  # 同上
    entry = feature_entry(repo, fid)
    # P1-05：base_commit 也是授权来源（字段级检查的基线），不能由 auth 自证
    frozen_base = entry.get("base_commit")
    if not entry and freeze_intro_commit(repo, fid):
        problems.append("SCHEMA_INVALID：%s 缺 feature-list 条目，无法核对授权面与冻结基点" % fid)
    if entry and "frozen_baseline" in entry and not frozen_base:
        # 条目存在却缺 base_commit → 锚点被摘掉；条目整体缺失由 field_guard 按「被删除」拒绝
        problems.append("SCHEMA_INVALID：feature-list 中 %s 缺 base_commit（授权锚点不可缺省）" % fid)
    if frozen_base and auth.get("base_commit") != frozen_base:
        problems.append("SCHEMA_INVALID：授权 base_commit %r 与 feature-list 冻结值 %r 不一致（疑似自我扩权）"
                        % (auth.get("base_commit"), frozen_base))
    # P1-05：spec_files 不覆盖合同 → 无法证明合同未被改（spec_digest 会被一起伪造）
    spec_rel = "docs/features/%s.json" % fid
    if spec_rel not in (auth.get("spec_files") or []):
        problems.append("SCHEMA_INVALID：授权 spec_files 未覆盖合同 %s（合同完整性不可证）" % spec_rel)

    want = contract.get("allowed_paths")
    got = auth.get("allowed_paths")
    # P1-08：新协议（有 frozen_baseline）必须由合同声明非空授权面，
    # 否则 P-5 会退化到可写的 auth，形成自我扩权通道。
    # 仅对「仍在开工中」的新协议 Feature 施加等式校验：已验收历史的门槛不得被改写
    # （F064 等 done 条目 auth 面历史性地宽于合同，保持原样）。
    # P2（复审 4th S3）：已验收 Feature 的豁免靠 acceptance_eval，仓库未封印/历史不可核对时
    # 它按 fail-closed 返回 False，于是这里会落到「新协议口径」并报出 SCHEMA_INVALID
    # 「疑似自我扩权」。方向没错，但归因错了——这不是授权面自证无效，而是「无法证明」。
    if entry.get("status") in ("done", "obsolete_done") and not accepted_in_history(repo, fid):
        _codes2 = None
        try:
            _ah2, _res2 = acceptance_eval(repo)
            if _ah2 is not None and _res2 is not None:
                _codes2 = sorted(_ah2.hard_codes(_res2) or [])
            else:
                _codes2 = ["HISTORY_UNKNOWN"]
        except Exception:
            _codes2 = ["HISTORY_UNKNOWN"]
        if _codes2:
            problems.append("HISTORY_NOT_SEALED：%s 在 feature-list 中为已验收，但本仓未封印"
                            "或历史不可核对（%s），无法套用已验收历史豁免；"
                            "本仓不能做「自我扩权」判定（无法证明，不是证明无效），"
                            "请 seal 后复跑" % (fid, ",".join(_codes2)))
            # 复审 v11 S3-a：归因到此为止。继续按新协议口径算 allowed_paths 差集会
            # 把「无法证明」写成「疑似自我扩权」，那是对 Owner 的误导，故直接返回。
            return problems
    done_hist = (entry.get("status") in ("done", "obsolete_done")
                 and accepted_in_history(repo, fid))
    # G-015：已验收历史的豁免从「随意」收紧为「单调」——相对历史快照只可收窄，不可新增。
    if done_hist:
        problems.extend(auth_scope_history_problems(repo, fid, auth, load_auth_scope_baseline(repo)))
        return problems
    if entry.get("frozen_baseline") is not None and not done_hist:
        if not isinstance(want, list) or not want:
            problems.append("SCHEMA_INVALID：新协议合同必须声明非空 allowed_paths（%s）" % spec_rel)
        elif not isinstance(got, list) or sorted(got) != sorted(want):
            problems.append("SCHEMA_INVALID：授权面 allowed_paths 与合同不一致（疑似自我扩权；多出 %r，缺少 %r）"
                            % (sorted(set(got or []) - set(want)), sorted(set(want) - set(got or []))))
        return problems
    # 历史/过渡期 Feature：已 done 的保持既有行为（F064 等，不能改写历史门槛）；
    # 仍未完成的仍禁止「auth 给出合同没有的路径」（超集=扩权）。
    if (not done_hist and isinstance(got, list) and set(got) - set(want or [])):
        problems.append("SCHEMA_INVALID：授权面 allowed_paths 超出合同（疑似自我扩权；多出 %r）"
                        % sorted(set(got) - set(want or [])))
    return problems


def history_gate(repo):
    """G-021-A / S1-2：决定 check-paths 是否设历史门，并给出判定结果。

    返回 (rc, info)：rc=0 放行，rc=2 必须失败。
    门是否设只看两件**不可伪造**的事实：Git 历史里存在过真正的封印根（非空
    `trusted_governance_commit`），或判据自己认为历史可用。原先用 trusted.json 的
    `sealed` 字段兜底是 fail-open——生产代码从不写该字段，清空 trusted 后门即消失。
    """
    _ah, hres = acceptance_eval(repo)
    sealed_repo = bool(hres and hres.get("trusted")) or bool(_last_sealed_root(repo))
    if sealed_repo and hres is not None and not hres.get("trusted"):
        # F4：`baseline` 刚把 root 置空、previous_root 指向历史最近封印根 —— 这是
        # 合法的「正在重封印」窗口，判据必然报 HISTORY_UNKNOWN。此时不该用 rc=2 把
        # 正常开发流程打红（也不能悄悄放行：seal 侧有 SEAL_LINEAGE_BROKEN /
        # SEAL_PROTECTED_REANCHOR 兜底）。只有 previous_root 与历史根一致才认。
        _hist_root = _last_sealed_root(repo)
        try:
            _prev = str((load_json(os.path.join(repo, TRUSTED_REL)) or {}).get("previous_root") or "")
        except Exception:
            _prev = ""
        if _hist_root and _prev == _hist_root:
            return 0, {"available": True, "reseal_in_progress": True,
                       "note": "root 置空、previous_root=%s 与历史一致：重封印进行中" % _hist_root[:12]}
    if hres is None:
        if sealed_repo:
            return 2, {"available": False,
                       "reasons": ["历史判据不可用（fail-closed）：acceptance_history 缺失或异常"]}
        return 0, {"available": False}
    info = {"available": True,
            "hard": (_ah.hard_codes(hres) if hasattr(_ah, "hard_codes") else []),
            "warn": (_ah.warn_codes(hres) if hasattr(_ah, "warn_codes") else []),
            "unsealed": len(hres.get("unsealed") or []),
            "head_drift": len(hres.get("head_drift") or [])}
    if sealed_repo and info["hard"]:
        info["reasons"] = ["历史判据失败（与 audit 同等级）：%s" % ", ".join(info["hard"])]
        return 2, info
    return 0, info


def cmd_check_paths(repo, args, report):
    try:
        fid = args.feature
        auth, state = (None, "skipped")
        if fid:
            auth, state = load_authorization(repo, fid, args.allow_live_spec)
            report["authorization"] = state
            if auth is None:
                report["verdict"] = "fail"
                report["reasons"].append("任务授权未冻结：缺少 %s/%s-auth.json" % (AUTH_DIR, fid))
                return 8
        allowed = (auth or {}).get("allowed_paths") or []
        base = args.base or audit_base(repo, fid, feature_entry(repo, fid))
        candidate = args.candidate or "HEAD"
        man = load_json(os.path.join(repo, MANIFEST_REL)) or {}
        controlled = controlled_patterns(man)
        report.update({"rule": PATH_RULES_VERSION, "candidate": candidate, "base": base,
                       "allowed_paths": len(allowed)})

        schema_problems = schema_guard(repo, fid)
        schema_problems += auth_scope_problems(repo, fid, auth)
        schema_problems += frozen_anchor_problems(repo, fid, feature_entry(repo, fid))
        if schema_problems:
            # 复审 v11 S3-a：全是「未封印/历史不可核对」时，不许报成「清单无效/自我扩权」
            if all(str(p).startswith("HISTORY_NOT_SEALED") for p in schema_problems):
                report["verdict"] = "HISTORY_NOT_SEALED"
            else:
                report["verdict"] = "SCHEMA_INVALID"
            report["reasons"].extend(schema_problems)
            return 2

        # G-021-A：与 audit 共用同一判据与同一等级表；只有仓库已启用封印时才设门，
        # 未封印仓库仍由 verify --require-sealed 负责（历史行为不变）。
        # 判据求值抽成 history_gate()，便于独立验证「门是否 fail-closed」。
        gate_rc, gate_info = history_gate(repo)
        report["history"] = gate_info
        if gate_rc:
            report["verdict"] = "fail"
            report["reasons"].extend(gate_info.get("reasons") or [])
            return gate_rc

        four = four_path_checks(repo, candidate, base, args.remote)
        report["four_paths"] = {}
        unavailable = []
        for name in ("P-1", "P-2", "P-3", "P-4"):
            item = four[name]
            report["four_paths"][name] = {"name": item["name"],
                                          "paths": len(item["paths"] or []),
                                          "error": item["error"]}
            if item["paths"] is None:
                unavailable.append("%s %s 无法判定：%s" % (name, item["name"], item["error"]))

        viol = []
        for p in four["P-3"]["paths"] or []:
            viol.append({"check": "P-3", "path": p, "why": "新出现的已跟踪文件命中禁止路径（GI-03 §8.3）"})
        for name, label in (("P-1", "暂存区"), ("P-4", "待推送提交范围")):
            for p in four[name]["paths"] or []:
                if any_glob(p, FORBIDDEN_GLOBS) and not any_glob(p, controlled):
                    viol.append({"check": name, "path": p,
                                 "why": "%s出现禁止路径（GI-03 §8.3；GT-19）" % label})
        for p in four["P-2"]["paths"] or []:
            if any_glob(p, FORBIDDEN_GLOBS) and not any_glob(p, controlled):
                viol.append({"check": "P-2", "path": p, "why": "候选树含禁止路径（GI-03 §8.3）"})

        delta, derr = delta_paths(repo, base, candidate)
        if delta is None:
            unavailable.append("变更集无法计算：%s" % derr)
            delta = []
        viol.extend(path_guard_violations(delta, allowed, controlled))
        viol.extend(field_guard_violations(repo, base, fid))
        scan = [p for p in delta if not any_glob(p, controlled) and not any_glob(p, FORBIDDEN_GLOBS)]
        viol.extend(content_guard_violations(repo, scan, args.hostname))

        report["violations"] = viol
        report["scanned"] = {"delta": len(delta), "content": len(scan)}
        if unavailable:
            report["reasons"].extend(unavailable)
            report["verdict"] = "fail"
            return 2
        if viol:
            report["verdict"] = "fail"
            return 3
        report["verdict"] = "ok"
        return 0
    except Exception as exc:  # fail-closed：检查器自身出错一律拒绝
        report["verdict"] = "fail"
        report["reasons"].append("检查器异常（fail-closed）：%s: %s" % (type(exc).__name__, exc))
        return 2


# ---------------------------------------------------------------- main
def main(argv):
    ap = argparse.ArgumentParser(description="GMGF 保护范围与修改完整性检查器（G-001A）")
    ap.add_argument("command", choices=["verify", "scope", "status", "all", "baseline",
                                        "seal", "freeze", "history", "check-paths"])
    ap.add_argument("--repo", default=os.getcwd())
    ap.add_argument("--feature")
    ap.add_argument("--base")
    ap.add_argument("--by", default="")
    ap.add_argument("--authorized-by", default="")
    ap.add_argument("--reason", default="")
    ap.add_argument("--refresh", action="store_true")
    ap.add_argument("--allow-live-spec", action="store_true")
    ap.add_argument("--require-sealed", action="store_true")
    ap.add_argument("--allowed-untracked", nargs="*", default=None)
    ap.add_argument("--candidate", default="")
    ap.add_argument("--drop", nargs="*", default=None,
                    help="G-021-B：显式撤销的 tx_id（必须同时有 revocations.jsonl 授权记录）")
    ap.add_argument("--remote", default="origin/main")
    ap.add_argument("--hostname", nargs="*", default=None)
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args(argv)

    repo = os.path.abspath(args.repo)
    report = {"tool": "check_guard", "rule_version": RULE_VERSION, "command": args.command,
              "at": now_iso(), "repo": repo, "verdict": "ok", "reasons": [], "warnings": []}

    handlers = {
        "verify": cmd_verify, "scope": cmd_scope, "status": cmd_status,
        "baseline": cmd_baseline, "seal": cmd_seal, "freeze": cmd_freeze,
        "history": cmd_history, "check-paths": cmd_check_paths,
    }
    if args.command == "all":
        code = 0
        for name in ("verify", "scope", "status"):
            sub = argparse.Namespace(**vars(args))
            sub.command = name
            r = {"tool": "check_guard", "rule_version": RULE_VERSION, "command": name,
                 "at": now_iso(), "repo": repo, "verdict": "ok", "reasons": [], "warnings": []}
            rc = handlers[name](repo, args, r)
            report[name] = r
            code = max(code, rc)
            if rc != 0:
                report["reasons"].extend(["%s: %s" % (name, x) for x in r["reasons"]])
        report["verdict"] = "ok" if code == 0 else "fail"
        out_code = code
    else:
        out_code = handlers[args.command](repo, args, report)

    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True))
    else:
        print("GUARD %s %s" % (args.command, "OK" if out_code == 0 else "FAIL"))
        print("  仓库 %s" % repo)
        if "trusted_state" in report:
            # 10th R10-07：封印态一致但内容判据失败时，不能只印「可信状态 sealed」——
            # 报告自己前后矛盾，读的人会以为通过了。
            _st = report["trusted_state"]
            if _st == "sealed" and out_code != 0:
                _st += "（封印状态一致，但内容判据未通过）"
            print("  可信状态 %s" % _st)
        _seen_msgs = set()
        for r in report.get("reasons", [])[:12]:
            if r in _seen_msgs:
                continue
            _seen_msgs.add(r)
            print("  ! %s" % r)
        if report.get("controlled"):
            print("  受控写入 %d 处（状态机/证据，不在路径授权范围）" % len(report["controlled"]))
        for v in (report.get("violations") or [])[:12]:
            print("  ! [%s] %s —— %s" % (v.get("check") or v.get("status", "?"), v.get("path", "?"), v.get("why", "")))
        for pl in (report.get("protected_problems") or [])[:12]:
            if pl in _seen_msgs:
                continue
            _seen_msgs.add(pl)
            print("  ! %s" % pl)
        hinfo = report.get("history")
        if isinstance(hinfo, dict):
            print("  历史判据：可用=%s hard=%s warn=%s unsealed=%s head_drift=%s"
                  % (hinfo.get("available"), ",".join(hinfo.get("hard") or []) or "-",
                     ",".join(hinfo.get("warn") or []) or "-",
                     hinfo.get("unsealed", "-"), hinfo.get("head_drift", "-")))
        else:
            for line in (hinfo or [])[:12]:
                print("  %s" % line)
        for w in report.get("warnings", [])[:8]:
            print("  ~ %s" % w)
        if args.command in ("verify", "all"):
            print("  保护条目 %s" % len((load_json(os.path.join(repo, MANIFEST_REL)) or {}).get("protected", [])))
    return out_code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
