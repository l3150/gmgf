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
"""

import argparse
import fnmatch
import hashlib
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
    if info["suite_line"]:
        for i in range(info["suite_line"][0], info["suite_line"][1] + 1):
            drop.add(i)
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


def check_run_gd(root, entry):
    problems = []
    path = os.path.join(root, entry["path"])
    if not os.path.exists(path):
        return ["协议文件缺失：%s" % entry["path"]]
    text = read_text(path)
    info = parse_run_gd(text)
    problems.extend(info["errors"])

    for name, want in (entry.get("blocks") or {}).items():
        got = info["blocks"].get(name)
        if got is None:
            problems.append("协议区 %s 缺失（标记被删或改名）" % name)
        elif got["sha256"] != want["sha256"]:
            problems.append("协议区 %s 内容被修改" % name)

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

    if entry.get("residual_sha256") and info["blocks"] and info["suite_line"]:
        got = run_gd_residual(text, info)
        if got != entry["residual_sha256"]:
            problems.append("注册与协议段之外存在未授权修改")
    return problems


# ---------------------------------------------------------------- 清单
def build_manifest(repo, old=None):
    man = {
        "schema": SCHEMA_MANIFEST,
        "rule_version": RULE_VERSION,
        "generated_at": now_iso(),
        "generated_by": "check_guard.baseline",
        "repo": {
            "branch": git(repo, "rev-parse", "--abbrev-ref", "HEAD").strip(),
            "remote": (git_ok(repo, "remote", "get-url", "origin")[1] or "").strip(),
            "head": git(repo, "rev-parse", "HEAD").strip(),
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

    static_files = [
        "tools/gate.sh", "tools/gate_evidence.py", "tools/run_phase1_gate.sh",
        "tools/feature_status.py", "tools/run_features.sh",
        "tools/governance/check_guard.py",
        "AGENTS.md", "docs/00-project/PROJECT_CONSTITUTION.md",
        "docs/02-standards/ENGINEERING_STANDARD.md", "docs/02-standards/TESTING_STANDARD.md",
        "docs/02-standards/AI_AGENT_PROTOCOL.md", "docs/02-standards/MODULE_STANDARD.md",
        "docs/02-standards/CODING_STANDARD.md", "docs/02-standards/VERSIONING_STANDARD.md",
        "docs/05-adr/ADR-0005-gate-integrity.md",
        ".github/workflows/gate.yml",
    ]
    static_trees = ["tests/compatibility", "tools/compat_host", "tools/governance"]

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
def cmd_verify(repo, args, report):
    man_path = os.path.join(repo, MANIFEST_REL)
    trusted_path = os.path.join(repo, TRUSTED_REL)
    man = load_json(man_path)
    if not man:
        report["verdict"] = "fail"
        report["reasons"].append("缺少清单 %s（先跑 baseline 并提交）" % MANIFEST_REL)
        return 2

    # 自校验
    self_entry = man.get("self") or {}
    if self_entry:
        checker = os.path.join(repo, self_entry["path"])
        if not os.path.exists(checker) or sha256_file(checker) != self_entry["sha256"]:
            report["verdict"] = "fail"
            report["reasons"].append("检查器自身被修改（%s）" % self_entry["path"])
            return 5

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

    if head_trusted is None:
        report["trusted_state"] = "unsealed"
        report["reasons"].append("未封印：HEAD 中没有 %s" % TRUSTED_REL)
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
            report["trusted_state"] = "unsealed"
            report["reasons"].append("封印缺少 trusted_governance_commit")
        else:
            ok, committed = git_ok(repo, "show", "%s:%s" % (commit, MANIFEST_REL))
            if not ok:
                report["trusted_state"] = "unavailable"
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

    if args.require_sealed and report["trusted_state"] != "sealed":
        report["verdict"] = "fail"
        report["reasons"].append("严格模式要求已封印且与可信提交一致")
        return 2 if report["trusted_state"] in ("drift", "tampered-manifest") else 4

    # 保护文件
    problems = []
    for entry in man.get("protected", []):
        path = os.path.join(repo, entry["path"])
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
                    problems.append("保护目录内容变更：%s（文件数 %d→%d）"
                                    % (entry["path"], entry.get("files", -1), count))
        elif entry["kind"] == "gdscript_protocol":
            problems.extend(check_run_gd(repo, entry))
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
    if not args.authorized_by or not args.reason:
        report["verdict"] = "fail"
        report["reasons"].append("重建清单需要 --authorized-by 与 --reason（治理动作）")
        return 7
    man = build_manifest(repo)
    dump_json(os.path.join(repo, MANIFEST_REL), man)

    trusted_path = os.path.join(repo, TRUSTED_REL)
    dump_json(trusted_path, {
        "schema": SCHEMA_TRUSTED,
        "manifest_sha256": sha256_bytes(
            json.dumps(man, ensure_ascii=False, indent=2, sort_keys=True).encode("utf-8")),
        "trusted_governance_commit": None,
        "sealed_at": None,
        "sealed_by": None,
        "note": "封印（seal）前不得作为可信依据",
    })
    log = os.path.join(repo, BASELINE_LOG)
    os.makedirs(os.path.dirname(log), exist_ok=True)
    with open(log, "a", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps({
            "at": now_iso(), "by": args.authorized_by, "reason": args.reason,
            "head": man["repo"]["head"], "protected": len(man["protected"]),
            "manifest_sha256": load_json(trusted_path)["manifest_sha256"],
            "rule_version": RULE_VERSION,
        }, ensure_ascii=False, sort_keys=True) + "\n")
    report["verdict"] = "ok"
    report["reasons"].append("清单已重建，记住：必须提交后用 seal 封印")
    report["protected_entries"] = len(man["protected"])
    return 0


def cmd_seal(repo, args, report):
    trusted_path = os.path.join(repo, TRUSTED_REL)
    man = load_json(os.path.join(repo, MANIFEST_REL))
    trusted = load_json(trusted_path)
    if not man or not trusted:
        report["verdict"] = "fail"
        report["reasons"].append("缺少清单或封印文件，先跑 baseline")
        return 4
    if sha256_bytes(json.dumps(man, ensure_ascii=False, indent=2, sort_keys=True).encode("utf-8")) != \
            trusted.get("manifest_sha256"):
        report["verdict"] = "fail"
        report["reasons"].append("清单与封印摘要不一致，先重新 baseline")
        return 2
    rc, out, _ = run(["git", "status", "--porcelain"], repo)
    dirty = [l for l in out.splitlines() if l.strip()]
    man_rel, trusted_rel = MANIFEST_REL.replace("\\", "/"), TRUSTED_REL.replace("\\", "/")
    unexpected = [l for l in dirty if man_rel not in l and trusted_rel not in l]
    if unexpected:
        report["verdict"] = "fail"
        report["reasons"].append("工作区不干净，先提交再封印：%s" % "; ".join(unexpected[:5]))
        return 6
    head = git(repo, "rev-parse", "HEAD").strip()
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
    trusted["trusted_governance_commit"] = head
    trusted["sealed_at"] = now_iso()
    trusted["sealed_by"] = args.by or "scheduler"
    dump_json(trusted_path, trusted)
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


def accepted_in_history(repo, fid):
    """该 Feature 是否在 accept-history 中有可核对的验收记录（不是只看 status 字段）。

    P1-09：只有 feature 名的记录、或自建一个空 JSON 就能激活豁免，改用产物形状校验：
    tx_id 形状 + 证据路径形状与内容（64 位摘要、命令列表）+ 审查文件存在且非空。

    G-017：判定统一交给 acceptance_history（唯一实现，与 audit / check-paths 共用）：
      * 只读封印提交的 Git 树（`trusted_governance_commit`），**不读工作区**；
      * 沿 HEAD 一级父链校验 tx_id 集合单调、白名单集合等式、证据摘要三元组；
      * 任何不确定（模块缺失、异常、浅克隆）一律 fail-closed 返回 False。
    """
    try:
        import acceptance_history as _ah
    except Exception:
        # 本模块可能被以文件路径方式加载（测试里用 importlib.spec_from_file_location），
        # 此时 sys.path 不含 tools/governance。按同目录文件加载同一实现，不要在这里降级。
        try:
            import importlib.util as _ilu
            _p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "acceptance_history.py")
            _spec = _ilu.spec_from_file_location("_gmgf_acceptance_history", _p)
            _ah = _ilu.module_from_spec(_spec)
            _spec.loader.exec_module(_ah)
        except Exception:
            return False
    try:
        res = _ah.evaluate(repo)
    except Exception:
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
            report["verdict"] = "SCHEMA_INVALID"
            report["reasons"].extend(schema_problems)
            return 2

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
            print("  可信状态 %s" % report["trusted_state"])
        for r in report.get("reasons", [])[:12]:
            print("  ! %s" % r)
        if report.get("controlled"):
            print("  受控写入 %d 处（状态机/证据，不在路径授权范围）" % len(report["controlled"]))
        for v in (report.get("violations") or [])[:12]:
            print("  ! [%s] %s —— %s" % (v.get("check") or v.get("status", "?"), v.get("path", "?"), v.get("why", "")))
        for pl in (report.get("protected_problems") or [])[:12]:
            print("  ! %s" % pl)
        for line in (report.get("history") or [])[:12]:
            print("  %s" % line)
        for w in report.get("warnings", [])[:8]:
            print("  ~ %s" % w)
        if args.command in ("verify", "all"):
            print("  保护条目 %s" % len((load_json(os.path.join(repo, MANIFEST_REL)) or {}).get("protected", [])))
    return out_code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
