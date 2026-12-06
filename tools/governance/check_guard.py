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
import subprocess
import sys
import datetime

SCHEMA_MANIFEST = "gmgf.guard-manifest/1"
SCHEMA_TRUSTED = "gmgf.guard-trusted/1"
SCHEMA_AUTH = "gmgf.task-authorization/1"
RULE_VERSION = "G-001A/2"

MANIFEST_REL = "tools/governance/guard_manifest.json"
TRUSTED_REL = "tools/governance/trusted.json"
AUTH_DIR = "docs/evidence/guard"
BASELINE_LOG = "docs/evidence/guard/baseline-log.jsonl"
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

    changes, ignored = collect_changes(repo, auth["base_commit"])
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


# ---------------------------------------------------------------- main
def main(argv):
    ap = argparse.ArgumentParser(description="GMGF 保护范围与修改完整性检查器（G-001A）")
    ap.add_argument("command", choices=["verify", "scope", "status", "all", "baseline",
                                        "seal", "freeze", "history"])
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
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args(argv)

    repo = os.path.abspath(args.repo)
    report = {"tool": "check_guard", "rule_version": RULE_VERSION, "command": args.command,
              "at": now_iso(), "repo": repo, "verdict": "ok", "reasons": [], "warnings": []}

    handlers = {
        "verify": cmd_verify, "scope": cmd_scope, "status": cmd_status,
        "baseline": cmd_baseline, "seal": cmd_seal, "freeze": cmd_freeze,
        "history": cmd_history,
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
            print("  ! [%s] %s —— %s" % (v.get("status", "?"), v.get("path", "?"), v.get("why", "")))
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
