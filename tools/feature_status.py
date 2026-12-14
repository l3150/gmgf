#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Feature 状态机 + 验收事务（G-001B）。

与旧版的区别（G-001B）：
  * `accept` 不能自己宣布通过：必须先 `await`，必须有独立审查记录与独立运行产生的证据；
  * 门禁数字只从证据 SUMMARY 解析，门槛只从 tools/governance/policy.json 读；
  * 验收是事务：先写 intent，再改进度/基线/历史，最后正式提交；任一步失败可 recover；
  * 有未完成 intent 时整个队列暂停（`next` 与 `audit` 都返回 9）。

用法：
  python tools/feature_status.py next
  python tools/feature_status.py start F061 --by scheduler
  python tools/feature_status.py await F061 --by scheduler --run-id <id>
  python tools/feature_status.py accept F061 --by reviewer --implemented-by codex --run-id <id>
  python tools/feature_status.py reject F061 --reason "..."
  python tools/feature_status.py recover --resume | --rollback
  python tools/feature_status.py audit
  python tools/feature_status.py show F061

退出码：0 成功；9 队列暂停/并发；10 状态不允许；11 证据不合格；
        12 未达门禁；13 身份关系不合格；14 候选内容变化；15 正式提交失败。
"""

import argparse
import hashlib
import io
import json
import os
import subprocess
import sys
import datetime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GOV = os.path.join(ROOT, "tools", "governance")
if GOV not in sys.path:
    sys.path.insert(0, GOV)
try:
    import acceptance_history as AH          # G-017：与 check-paths 共用的唯一判据
except Exception:                             # 缺模块 → 相关判据一律 fail-closed
    AH = None
DOCS = os.path.join(ROOT, "docs")
IDX = os.path.join(DOCS, "feature-list.json")
REV = os.path.join(DOCS, "evidence", "accept-history.json")
FEAT = os.path.join(DOCS, "features")
PROG = os.path.join(DOCS, "progress.md")
BASE = os.path.join(DOCS, "evidence", "feature-baseline.json")
AUDIT_DIR = os.path.join(DOCS, "evidence", "audit")
INTENT = os.path.join(AUDIT_DIR, "intent.json")
REVIEW_DIR = os.path.join(DOCS, "evidence", "reviews")
GATES_DIR = os.path.join(DOCS, "evidence", "gates")
POLICY = os.path.join(ROOT, "tools", "governance", "policy.json")
CHECKER = os.path.join(ROOT, "tools", "governance", "check_guard.py")

SCHEMA_EVIDENCE = "gmgf.gate-evidence/1"
SCHEMA_REVIEW = "gmgf.review/1"

E_PAUSED, E_STATE, E_EVIDENCE, E_GATE, E_IDENTITY, E_DRIFT, E_COMMIT = 9, 10, 11, 12, 13, 14, 15


def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def load(path, default=None):
    if not os.path.exists(path):
        return default
    with io.open(path, encoding="utf-8") as f:
        return json.load(f)


def save(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with io.open(tmp, "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, ensure_ascii=False, indent=2, sort_keys=True)
        f.write("\n")
    os.replace(tmp, path)


def die(code, msg):
    sys.stderr.write("FAIL %s\n" % msg)
    sys.exit(code)


def git(*args, check=True):
    p = subprocess.run(["git"] + list(args), cwd=ROOT, capture_output=True, text=True)
    if check and p.returncode != 0:
        raise RuntimeError("git %s: %s" % (" ".join(args), (p.stderr or p.stdout).strip()[:300]))
    return p.returncode, p.stdout.strip()


def policy():
    p = load(POLICY)
    if not p:
        die(E_STATE, "缺少 tools/governance/policy.json（门禁策略唯一来源）")
    return p


def feature_gate_cfg():
    return policy().get("feature_gate") or {}


def profile_table():
    return feature_gate_cfg().get("profiles") or {}


def resolve_profile(task):
    """按 Feature 的分类决定验收载体；未声明=game_framework；未建载体一律 fail-closed。"""
    name = (task or {}).get("acceptance_profile") or "game_framework"
    prof = profile_table().get(name)
    if not isinstance(prof, dict):
        die(E_STATE, "acceptance_profile=%r 未在 policy.feature_gate.profiles 登记"
                     "（未登记的类型不得立项或验收）" % (name,))
    if not prof.get("carrier_available", False):
        die(E_STATE, "acceptance_profile=%r 的断言载体尚未建成（carrier_available=false），"
                     "拒绝立项/验收" % (name,))
    carriers = [c for c in (prof.get("carriers") or []) if isinstance(c, str) and c]
    if not carriers:
        die(E_STATE, "acceptance_profile=%r 没有声明任何断言载体" % (name,))
    return name, carriers, prof


def min_delta_for(carrier, prof):
    """all 载体沿用 min_delta_all；其余载体用 profile.min_delta（同为 20，分列不混算）。"""
    if carrier == "all":
        return int(feature_gate_cfg().get("min_delta_all") or 0)
    return int((prof or {}).get("min_delta") or 0)


def frozen_of(f):
    fr = (f or {}).get("frozen_baseline")
    return fr if isinstance(fr, dict) else {}


def _gov_lines(text, tag):
    out = []
    for line in text.splitlines():
        i = line.find(tag)
        if i >= 0:
            out.append(line[i + len(tag):].strip())
    return out


def measure_gov():
    """父开启时冻结 gov 基线：真跑一遍治理套件。基线不全绿就不许立项。"""
    p = subprocess.run(["bash", os.path.join(ROOT, "tools", "gate.sh"), "gov"],
                       cwd=ROOT, capture_output=True, text=True)
    text = (p.stdout or "") + (p.stderr or "")
    rx = summary_regex()
    hit = None
    for line in text.splitlines():
        i = line.find("SUMMARY suite=gov")
        if i >= 0:
            m = rx.match(line[i:].strip())
            if m:
                hit = m
    if p.returncode != 0 or not hit:
        die(E_GATE, "冻结 gov 基线时治理套件未通过（exit=%s）：%s"
                     % (p.returncode, text.strip()[-400:]))
    fails, skips = int(hit.group(3)), int(hit.group(4))
    ids = sorted({x for x in _gov_lines(text, "[gov] TESTID") if x})
    ops = None
    # 优先"实际执行"的断言数：AST 断言数能被死代码刷高，执行数不能。
    for tag in ("[gov] EXECASSERTS", "[gov] ASSERTS"):
        for raw in _gov_lines(text, tag):
            try:
                ops = int(raw.split()[0])
            except (IndexError, ValueError):
                ops = None
        if ops is not None:
            break
    if fails or skips or not ids or ops is None:
        die(E_GATE, "冻结 gov 基线失败：fail=%d skip=%d ids=%d asserts=%r"
                     "（基线必须全绿、带标识、带断言计数）" % (fails, skips, len(ids), ops))
    return {"gov": int(hit.group(2)), "gov_ids": ids, "gov_asserts": ops}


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


def _evidence_digest(rel):
    """证据文件内容摘要（LF 归一）。G-017 的 forward-only evidence_sha256 用它。"""
    try:
        with open(os.path.join(ROOT, rel), "rb") as fh:
            return hashlib.sha256(fh.read().replace(b"\r\n", b"\n")).hexdigest()
    except OSError:
        return ""


def content_digest():
    """实际验收输入的内容指纹（G-001C 双快照的 content 部分）。

    覆盖所有 Git 跟踪文件；仅排除明确批准的治理输出（policy.evidence.exclude_content_digest）。
    """
    excl = list((policy().get("evidence") or {}).get("exclude_content_digest") or [])
    rc, out = git("ls-files", "-z")
    paths = [p for p in out.split("\0") if p]
    rows = []
    for rel in paths:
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
    for rel, digest in rows:
        h.update(("%s\0%s\n" % (rel, digest)).encode("utf-8"))
    return h.hexdigest(), len(rows)


def idx():
    d = load(IDX)
    if d is None:
        die(E_STATE, "缺 docs/feature-list.json")
    return d


def find(d, fid):
    for f in d["features"]:
        if f["id"] == fid:
            return f
    die(E_STATE, "没有 %s" % fid)


def detail(fid):
    return load(os.path.join(FEAT, fid + ".json"))


def append_progress(text):
    os.makedirs(os.path.dirname(PROG), exist_ok=True)
    with io.open(PROG, "a", encoding="utf-8", newline="\n") as f:
        f.write(text)


def load_intent():
    return load(INTENT)


def in_progress_features(d):
    return [f for f in d["features"] if f["status"] == "in_progress"]


def eligible(d):
    done = {f["id"] for f in d["features"] if f["status"] in ("done", "obsolete_done")}
    for f in d["features"]:
        if f["status"] == "pending" and all(x in done for x in f["depends_on"]):
            return f
    return None


def summary_regex():
    import re
    return re.compile((policy().get("evidence") or {}).get("summary_regex")
                      or r"^SUMMARY suite=([a-z0-9_]+) pass=(\d+) fail=(\d+) skip=(\d+)$")


def _write_failure(fid, run_id, kind, problems):
    os.makedirs(AUDIT_DIR, exist_ok=True)
    save(os.path.join(AUDIT_DIR, "%s-fail-%s.json" % (fid, run_id or "unknown")), {
        "feature": fid, "run_id": run_id, "kind": kind, "at": now(),
        "problems": problems, "note": "失败诊断日志：不推进状态、基线或验收历史",
    })


def load_evidence(fid, run_id):
    path = os.path.join(GATES_DIR, fid, run_id, "evidence.json")
    if not os.path.exists(path):
        die(E_EVIDENCE, "找不到证据 %s（正式验收不允许没有证据的通过）" % path)
    ev = load(path) or {}
    if ev.get("schema") != SCHEMA_EVIDENCE:
        die(E_EVIDENCE, "证据 schema 不是 %s" % SCHEMA_EVIDENCE)
    if ev.get("feature") != fid:
        die(E_EVIDENCE, "证据 feature=%s 与 %s 不符" % (ev.get("feature"), fid))
    if ev.get("run_id") != run_id:
        die(E_EVIDENCE, "证据 run_id 与请求不符（可能来自另一次运行）")
    return path, ev


def check_evidence(fid, run_id, expect_digest, carriers=("all", "compat")):
    path, ev = load_evidence(fid, run_id)
    pol = policy()
    problems = []
    rx = summary_regex()

    steps = ("import", "all", "compat") + (("gov",) if "gov" in carriers else ())
    suites = ("all", "compat") + (("gov",) if "gov" in carriers else ())
    for step in steps:
        if ev.get("%s_exit" % step) != 0:
            problems.append("%s 退出码为 %s" % (step, ev.get("%s_exit" % step)))

    summaries = ev.get("summary_lines") or {}
    parsed = {}
    for suite in suites:
        lines = [l for l in (summaries.get(suite) or []) if str(l).strip()]
        if len(lines) != 1:
            problems.append("%s 的 SUMMARY 行数为 %d（必须恰好 1）" % (suite, len(lines)))
            continue
        m = rx.match(str(lines[0]).strip())
        if not m:
            problems.append("%s 的 SUMMARY 无法按正式格式解析：%s" % (suite, str(lines[0])[:80]))
            continue
        if m.group(1) != suite:
            problems.append("%s 证据里写着 suite=%s" % (suite, m.group(1)))
            continue
        parsed[suite] = {"pass": int(m.group(2)), "fail": int(m.group(3)), "skip": int(m.group(4))}
        if int(m.group(3)) != 0:
            problems.append("%s 有 %d 条失败" % (suite, int(m.group(3))))
        if int(m.group(4)) != 0 and "0" in str((pol.get("feature_gate") or {}).get("skip_policy", "")):
            problems.append("%s skip=%d 违反当前 skip 策略" % (suite, int(m.group(4))))

    if ev.get("candidate_content_digest") != expect_digest:
        problems.append("证据绑定的候选内容与当前候选不一致（证据可能来自另一个候选）")
    if ev.get("policy_version") != pol.get("rule_version"):
        problems.append("证据的策略版本 %s 与当前 %s 不符"
                        % (ev.get("policy_version"), pol.get("rule_version")))
    guard = ev.get("guard") or {}
    if guard.get("verdict") != "ok":
        problems.append("证据中的 guard 结论不是 ok")
    trusted = load(os.path.join(ROOT, "tools/governance/trusted.json")) or {}
    if trusted.get("manifest_sha256") and guard.get("manifest_sha256") != trusted.get("manifest_sha256"):
        problems.append("证据的 guard 清单版本与当前封印不符")
    if ev.get("runner") != "independent":
        problems.append("证据不是独立运行产生的（runner=%s）" % ev.get("runner"))
    for key in ("all_pass", "compat_pass"):
        if ev.get(key) is not None:
            problems.append("证据里不许自带结论字段 %s（数字只能从 SUMMARY 解析）" % key)

    for suite in suites:
        if suite not in parsed:
            problems.append("缺少 %s 的可解析 SUMMARY，无法取得该载体的门禁数字" % suite)

    if problems:
        _write_failure(fid, run_id, "evidence", problems)
        die(E_EVIDENCE, "证据不合格：\n  - " + "\n  - ".join(problems))
    return path, ev, parsed


def load_review(fid, run_id, digest):
    path = os.path.join(REVIEW_DIR, "%s-%s.json" % (fid, run_id))
    if not os.path.exists(path):
        die(E_IDENTITY, "缺少独立审查记录 %s" % path)
    rv = load(path) or {}
    if rv.get("schema") != SCHEMA_REVIEW:
        die(E_IDENTITY, "审查记录 schema 不符")
    if rv.get("run_id") != run_id:
        die(E_IDENTITY, "审查记录的 run_id 与验收运行不符")
    if rv.get("verdict") != "pass":
        die(E_IDENTITY, "审查结论不是通过：%s" % rv.get("verdict"))
    if digest and rv.get("candidate_content_digest") != digest:
        die(E_IDENTITY, "审查记录对应的候选内容与本次验收不一致")
    if not rv.get("reviewed_by"):
        die(E_IDENTITY, "审查记录缺少 reviewed_by")
    return path, rv


def cmd_next(d):
    if load_intent():
        sys.stderr.write("PAUSED 存在未完成验收事务，队列暂停；先 recover --resume 或 --rollback\n")
        sys.exit(E_PAUSED)
    wip = [f for f in in_progress_features(d) if not f.get("awaiting_review")]
    if wip:
        print(wip[0]["id"])
        return
    f = eligible(d)
    print(f["id"] if f else "NONE")


def cmd_start(d, fid, args):
    if load_intent():
        die(E_PAUSED, "存在未完成验收事务，暂停整个队列")
    f = find(d, fid)
    if f["status"] not in ("pending", "blocked"):
        die(E_STATE, "%s 状态是 %s，不能开始" % (fid, f["status"]))
    done = {x["id"] for x in d["features"] if x["status"] == "done"}
    miss = [x for x in f["depends_on"] if x not in done]
    if miss:
        die(E_STATE, "%s 依赖未完成：%s" % (fid, miss))

    # 冻结前先校验任务定义可执行：没有 allowed_paths 的授权等于什么都没授权，
    # 让实现者跑一轮才发现，代价是一次实现会话。
    task_rel = f.get("task") or os.path.join(d.get("meta", {}).get("details_dir", "docs/features/"), fid + ".json")
    task_path = task_rel if os.path.isabs(task_rel) else os.path.join(ROOT, task_rel)
    if not os.path.exists(task_path):
        die(E_STATE, "%s 的任务定义不存在：%s" % (fid, task_rel))
    with io.open(task_path, encoding="utf-8") as fh:
        task = json.load(fh)
    paths = task.get("allowed_paths") or []
    if not paths:
        die(E_STATE, "%s 的任务定义缺少 allowed_paths，拒绝冻结空授权（%s）" % (fid, task_rel))
    bad = [p for p in paths if not isinstance(p, str) or not p.strip()]
    if bad:
        die(E_STATE, "%s 的 allowed_paths 含非法条目：%s" % (fid, bad))

    # 分类载体与冻结基线：start 时一次定死，accept 只与冻结值比，不再跟滚动基线漂。
    pname, carriers, prof = resolve_profile(task)
    cur = load(BASE) or {}
    frozen = {"profile": pname,
              "all": int(cur.get("all") or 0),
              "compat": int(cur.get("compat") or 0)}
    retired = [x for x in (task.get("gov_retired_ids") or []) if isinstance(x, str) and x]
    if "gov" in carriers:
        g = measure_gov()
        frozen["gov"] = g["gov"]
        frozen["gov_asserts"] = g["gov_asserts"]
        frozen["gov_ids"] = g["gov_ids"]
        unknown = [x for x in retired if x not in set(g["gov_ids"])]
        if unknown:
            die(E_STATE, "gov_retired_ids 含基线里不存在的标识（不许凭空申报退役）：%s"
                         % (unknown[:5],))
        frozen["gov_retired"] = sorted(set(retired))
    elif retired:
        die(E_STATE, "%s 的载体不含 gov，不得声明 gov_retired_ids" % fid)

    p = subprocess.run([sys.executable, CHECKER, "freeze", "--feature", fid,
                        "--by", args.by or "scheduler", "--repo", ROOT],
                       cwd=ROOT, capture_output=True, text=True)
    if p.returncode != 0:
        die(E_STATE, "任务授权冻结失败：%s" % (p.stdout + p.stderr).strip()[:300])

    dg, _files = content_digest()
    f["status"] = "in_progress"
    f.pop("awaiting_review", None)
    f["started_at"] = now()
    f["base_commit"] = git("rev-parse", "HEAD")[1]
    f["candidate_base_digest"] = dg
    f["acceptance_profile"] = pname
    f["frozen_profile"] = pname
    f["frozen_baseline"] = frozen
    f["frozen_at"] = now()
    save(IDX, d)
    append_progress("\n### %s - %s 开始（授权已冻结，base %s，profile=%s，冻结基线 %s）\n"
                    % (now(), fid, f["base_commit"][:12], pname,
                       ", ".join("%s=%s" % (k, frozen[k]) for k in ("all", "compat", "gov") if k in frozen)))


def cmd_await(d, fid, args):
    if load_intent():
        die(E_PAUSED, "存在未完成验收事务，暂停整个队列")
    f = find(d, fid)
    if f["status"] != "in_progress":
        die(E_STATE, "%s 不是 in_progress" % fid)
    if not args.run_id:
        die(E_EVIDENCE, "await 需要 --run-id：没有独立运行就没有可验收证据")
    # 候选必须先冻结成提交：未跟踪/未提交的改动不在内容指纹里
    rc, dirty = git("status", "--porcelain", "-uall", check=False)
    stray = []
    for line in dirty.splitlines():
        rel = line[3:].strip().strip('"')
        if _glob(rel, "docs/evidence/**") or _glob(rel, "docs/progress.md") \
                or _glob(rel, "docs/feature-list.json") or _glob(rel, "docs/feature-list-revisions.json"):
            continue
        stray.append(rel)
    if stray:
        die(E_STATE, "候选未冻结：先提交候选变更再 await（未提交：%s）" % ", ".join(stray[:5]))
    dg, _files = content_digest()
    f["awaiting_review"] = True
    f["await_at"] = now()
    f["run_id"] = args.run_id
    f["candidate_content_digest"] = dg
    f["candidate_commit"] = git("rev-parse", "HEAD")[1]
    save(IDX, d)
    append_progress("\n### %s - %s 交付候选，等待独立复核（run_id=%s）\n" % (now(), fid, args.run_id))


def cmd_reject(d, fid, args):
    f = find(d, fid)
    if f["status"] != "in_progress":
        die(E_STATE, "%s 不是 in_progress" % fid)
    f["status"] = "pending"
    for k in ("awaiting_review", "gate", "run_id", "candidate_content_digest", "candidate_commit"):
        f.pop(k, None)
    save(IDX, d)
    append_progress("\n### %s - %s 被打回\n\n原因：%s\n" % (now(), fid, args.reason or ""))


def cmd_accept(d, fid, args):
    if load_intent():
        die(E_PAUSED, "已存在未完成事务，accept 串行执行")
    f = find(d, fid)
    if f["status"] != "in_progress" or not f.get("awaiting_review"):
        die(E_STATE, "%s 未经 await，不能验收（await 由调度侧在候选冻结后执行）" % fid)
    run_id = args.run_id or f.get("run_id")
    if not run_id:
        die(E_EVIDENCE, "缺少 run_id")

    pol = policy()
    task = detail(fid) or {}
    pname, carriers, prof = resolve_profile(task)
    frozen = frozen_of(f)
    if frozen and frozen.get("profile") and frozen["profile"] != pname:
        _write_failure(fid, run_id, "profile-drift",
                       ["start 时冻结的 profile=%s，现为 %s" % (frozen["profile"], pname)])
        die(E_GATE, "acceptance_profile 在 start 之后被改（frozen=%s，now=%s）："
                    "分类载体不得事后漂移" % (frozen["profile"], pname))
    base = load(BASE) or {}
    if not frozen:
        if "gov" in carriers:
            # gov 载体没有冻结记录 = 门槛无从判定；不许退化成「基线 0」蒙过 +20。
            _write_failure(fid, run_id, "no-frozen", ["profile=%s 缺少 start 冻结的 gov 基线" % pname])
            die(E_GATE, "%s 属 %s，但没有 start 时冻结的基线记录：必须先 start 冻结基线，"
                        "或按 D2 一次性历史迁移单独获批" % (fid, pname))
        # 兼容 start 之前就立项的在途 Feature：退回滚动基线，并在进度里留痕（不静默）。
        frozen = {"all": int(base.get("all") or 0), "compat": int(base.get("compat") or 0)}
        append_progress("\n### %s 验收使用滚动基线（无 start 冻结记录）：%s\n"
                        % (now(), json.dumps(frozen, ensure_ascii=False, sort_keys=True)))

    dg, _files = content_digest()
    if f.get("candidate_content_digest") != dg:
        _write_failure(fid, run_id, "content-drift", ["await 之后候选内容发生变化"])
        die(E_DRIFT, "候选内容在 await 之后变化，旧证据失效：重新跑门禁并再次 await")
    # G-017：候选提交必须可达 HEAD，否则验收事实钉不进历史（CANDIDATE_UNREACHABLE）
    if AH is not None:
        bad = AH.candidate_unreachable(ROOT, f.get("candidate_commit"))
        if bad:
            _write_failure(fid, run_id, "candidate-unreachable", [str(bad)])
            die(E_DRIFT, "%s：候选提交 %r 不在 HEAD 历史内，无法把验收事实钉进历史"
                         % (bad, f.get("candidate_commit")))

    ev_path, ev, parsed = check_evidence(fid, run_id, dg, carriers)
    rv_path, rv = load_review(fid, run_id, dg)

    implemented_by = args.implemented_by or f.get("implemented_by") or ""
    accepted_by = args.by or ""
    if not accepted_by:
        die(E_IDENTITY, "accept 需要 --by：谁验收必须写清楚")
    if implemented_by and accepted_by == implemented_by:
        die(E_IDENTITY, "实现者不能自己验收（implemented_by == accepted_by == %s）" % accepted_by)
    # 审查者与验收者可以是同一人（单人多角色），但实现者绝不能替自己审查或验收
    if implemented_by and rv.get("reviewed_by") == implemented_by:
        die(E_IDENTITY, "审查者不能是实现者（reviewed_by == implemented_by == %s）" % implemented_by)

    gate_nums = {}
    for carrier in carriers:
        got = parsed[carrier]["pass"]
        b = int(frozen.get(carrier) or 0)
        need = b + min_delta_for(carrier, prof)
        gate_nums[carrier] = {"pass": got, "baseline": b, "min": need, "delta": got - b}
        if got < need:
            _write_failure(fid, run_id, "gate",
                           ["%s=%d 未达冻结基线(%d)+%d" % (carrier, got, b, need)])
            die(E_GATE, "%s=%d 未达 baseline(%d)+%d（冻结基线，profile=%s）"
                        % (carrier, got, b, need, pname))

    # 非载体套件只许不回归：分类不得用「回归既有载体」换「增长自己的载体」。
    for carrier in ("all", "compat"):
        if carrier in carriers:
            continue
        got = parsed[carrier]["pass"]
        b = int(frozen.get(carrier) or 0)
        if got < b:
            _write_failure(fid, run_id, "regress",
                           ["%s=%d 低于冻结基线 %d" % (carrier, got, b)])
            die(E_GATE, "%s=%d 低于冻结基线 %d（profile=%s 该载体只要求不回归）"
                        % (carrier, got, b, pname))

    if "gov" in carriers:
        rec = next((r for r in (ev.get("suites") or []) if r.get("name") == "gov"), {}) or {}
        cur_ids = set(rec.get("test_ids") or [])
        fz_ids = set(frozen.get("gov_ids") or [])
        retired = set(frozen.get("gov_retired") or [])
        gone = sorted(fz_ids - cur_ids)
        undeclared = [x for x in gone if x not in retired]
        if undeclared:
            _write_failure(fid, run_id, "ids", ["gov 标识消失未申报：%s" % undeclared[:5]])
            die(E_GATE, "gov 用例标识有 %d 条消失且未申报退役（测试标识必须稳定）：%s"
                        % (len(undeclared), undeclared[:3]))
        cm = (ev.get("carrier_metrics") or {}).get("gov") or {}
        ops_now = cm.get("exec_assert_ops")
        if ops_now is None:
            ops_now = cm.get("assert_ops")
        ops_base = frozen.get("gov_asserts")
        cases_delta = parsed["gov"]["pass"] - int(frozen.get("gov") or 0)
        if not (isinstance(ops_now, int) and isinstance(ops_base, int)):
            _write_failure(fid, run_id, "ids", ["缺 gov 断言操作数，无法判拆分"])
            die(E_GATE, "缺少可比的 gov 断言操作数（carrier_metrics.gov.exec_assert_ops（回退 assert_ops）"
                        " / frozen_baseline.gov_asserts）")
        if ops_now - ops_base < cases_delta:
            _write_failure(fid, run_id, "gate",
                           ["gov 断言增长 %d < 用例增长 %d" % (ops_now - ops_base, cases_delta)])
            die(E_GATE, "gov 断言增长 %d 少于用例增长 %d：疑似把旧用例拆成多条刷量"
                        % (ops_now - ops_base, cases_delta))
        gate_nums["gov"]["ids"] = len(cur_ids)
        gate_nums["gov"]["assert_ops"] = ops_now

    tx_id = "tx-%s-%s" % (fid, hashlib.sha256((run_id + now()).encode()).hexdigest()[:12])
    rev = load(REV) or {"meta": {}, "revisions": []}
    revs = rev.get("revisions") or []
    intent = {
        "schema": "gmgf.accept-intent/1",
        "tx_id": tx_id, "feature": fid, "run_id": run_id,
        "phase": "prepared", "started_at": now(),
        "before": {
            "status": f["status"],
            "baseline": base,
            "revisions_len": len(revs),
            "completed_at": f.get("completed_at"),
            "awaiting_review": bool(f.get("awaiting_review")),
            "progress_size": os.path.getsize(PROG) if os.path.exists(PROG) else 0,
        },
        "candidate_content_digest": dg,
        "candidate_commit": f.get("candidate_commit"),
        "evidence": os.path.relpath(ev_path, ROOT).replace("\\", "/"),
        "review": os.path.relpath(rv_path, ROOT).replace("\\", "/"),
        "accepted_by": accepted_by, "implemented_by": implemented_by,
        "reviewed_by": rv.get("reviewed_by"),
        "gate": gate_nums,
        "acceptance_profile": pname,
        "frozen_baseline": frozen,
    }
    save(INTENT, intent)

    f["status"] = "done"
    f.pop("awaiting_review", None)
    f["completed_at"] = now()
    f["accepted_by"] = accepted_by
    f["implemented_by"] = implemented_by
    f["tx_id"] = tx_id
    save(IDX, d)

    revs.append({
        "tx_id": tx_id, "feature": fid, "at": now(),
        "acceptance_profile": pname,
        "before": {k: int(frozen.get(k) or 0) for k in ("all", "compat", "gov") if k in frozen},
        "after": {k: parsed[k]["pass"] for k in ("all", "compat", "gov") if k in parsed},
        "evidence": intent["evidence"], "review": intent["review"],
        "evidence_sha256": _evidence_digest(intent["evidence"]),
        "candidate_commit": intent["candidate_commit"],
        "candidate_content_digest": dg,
        "policy_version": pol.get("rule_version"),
        "checker_version": "G-001A/2",
        "implemented_by": implemented_by, "reviewed_by": rv.get("reviewed_by"),
        "accepted_by": accepted_by,
        "identity_note": "记录不同不等于身份认证；同权限环境下只提供流程级可追溯性",
    })
    rev["revisions"] = revs
    rev.setdefault("meta", {})
    rev["meta"]["last_tx_id"] = tx_id
    save(REV, rev)

    new_base = {"all": parsed["all"]["pass"], "compat": parsed["compat"]["pass"],
                "at": now(), "feature": fid, "tx_id": tx_id,
                "acceptance_profile": pname}
    if "gov" in parsed:
        rec = next((r for r in (ev.get("suites") or []) if r.get("name") == "gov"), {}) or {}
        new_base["gov"] = parsed["gov"]["pass"]
        new_base["gov_ids_sha256"] = rec.get("ids_sha256")
        new_base["gov_asserts"] = gate_nums["gov"]["assert_ops"]
    save(BASE, new_base)
    append_progress("\n### %s - %s 验收通过（%s，tx %s）\n" % (now(), fid, accepted_by, tx_id))

    intent["phase"] = "written"
    save(INTENT, intent)

    _finish_commit(intent, args)


def _finish_commit(intent, args):
    if getattr(args, "no_commit", False):
        return
    g = intent["gate"]
    nums = "，".join("%s %d" % (k, (g[k]["pass"] if isinstance(g.get(k), dict) else g[k]))
                    for k in ("all", "compat", "gov") if k in g)
    msg = "feat(%s): 验收通过（%s，tx %s）" % (intent["feature"], nums, intent["tx_id"])
    if getattr(args, "commit_cmd", None):
        rc = subprocess.run(args.commit_cmd, shell=True, cwd=ROOT).returncode
        if rc != 0:
            intent["phase"] = "commit_failed"
            intent["commit_error"] = "commit_cmd exit %d" % rc
            save(INTENT, intent)
            die(E_COMMIT, "正式提交失败：事务停在 commit_failed，用 recover --resume 重试")
    else:
        git("add", "-A", check=False)
        p = subprocess.run(["git", "-c", "user.name=hermes", "-c", "user.email=hermes@local",
                            "commit", "-q", "-m", msg], cwd=ROOT, capture_output=True, text=True)
        if p.returncode != 0:
            intent["phase"] = "commit_failed"
            intent["commit_error"] = (p.stderr or p.stdout).strip()[:300]
            save(INTENT, intent)
            die(E_COMMIT, "正式提交失败：%s" % intent["commit_error"])
    intent["phase"] = "committed"
    intent["committed_at"] = now()
    intent["commit"] = git("rev-parse", "HEAD")[1]
    save(INTENT, intent)
    os.remove(INTENT)


def cmd_recover(args):
    intent = load_intent()
    if not intent:
        print("RECOVER noop（没有未完成事务）")
        return 0
    if args.rollback:
        before = intent["before"]
        d = idx()
        f = find(d, intent["feature"])
        f["status"] = before["status"]
        if before.get("completed_at"):
            f["completed_at"] = before["completed_at"]
        else:
            f.pop("completed_at", None)
        if before.get("awaiting_review"):
            f["awaiting_review"] = True
        else:
            f.pop("awaiting_review", None)
        for k in ("tx_id", "accepted_by"):
            f.pop(k, None)
        save(IDX, d)
        if before.get("baseline") is not None:
            save(BASE, before["baseline"])
        rev = load(REV) or {"meta": {}, "revisions": []}
        revs = rev.get("revisions") or []
        keep = int(before.get("revisions_len") or 0)
        if len(revs) > keep:
            rev["revisions"] = revs[:keep]
            save(REV, rev)
        if os.path.exists(PROG) and before.get("progress_size"):
            with open(PROG, "rb+") as fh:
                fh.truncate(int(before["progress_size"]))
        os.remove(INTENT)
        append_progress("\n### %s - %s 事务回滚（tx %s）\n" % (now(), intent["feature"], intent["tx_id"]))
        print("RECOVER rolled-back %s" % intent["tx_id"])
        return 0

    fid, run_id = intent["feature"], intent["run_id"]
    dg, _files = content_digest()
    if dg != intent["candidate_content_digest"]:
        die(E_DRIFT, "恢复失败：候选内容与事务记录不一致，需人工确认后 --rollback")
    if intent.get("phase") == "committed":
        os.remove(INTENT)
        print("RECOVER noop（事务已提交）")
        return 0
    if intent.get("phase") in ("written", "commit_failed"):
        _finish_commit(intent, argparse.Namespace(no_commit=False, commit_cmd=None))
        print("RECOVER resumed %s" % intent["tx_id"])
        return 0
    args2 = argparse.Namespace(by=intent["accepted_by"], implemented_by=intent["implemented_by"],
                              run_id=run_id, no_commit=False, commit_cmd=None)
    cmd_accept(idx(), fid, args2)
    return 0


def cmd_show(d, fid):
    f = find(d, fid)
    print(json.dumps({**f, "detail": detail(fid)}, ensure_ascii=False, indent=2))


def cmd_audit(d):
    intent = load_intent()
    if intent:
        sys.stderr.write("PAUSED 存在未完成事务 %s（%s，phase=%s）\n"
                         % (intent.get("tx_id"), intent.get("feature"), intent.get("phase")))
        return E_PAUSED

    problems = []
    ids = [f["id"] for f in d["features"]]
    if len(ids) != len(set(ids)):
        problems.append("索引里有重复 id")
    if d["meta"]["total_features"] != len(ids):
        problems.append("total_features=%s 与实际 %d 不符" % (d["meta"]["total_features"], len(ids)))
    for f in d["features"]:
        p = os.path.join(FEAT, f["id"] + ".json")
        if not os.path.exists(p):
            problems.append("%s 缺详情文件" % f["id"])
            continue
        dd = load(p) or {}
        if dd.get("id") != f["id"]:
            problems.append("%s 详情 id 不匹配" % f["id"])
        if not dd.get("acceptance_criteria"):
            problems.append("%s 无验收标准" % f["id"])
        for dep in f["depends_on"]:
            if dep not in ids:
                problems.append("%s 依赖不存在的 %s" % (f["id"], dep))
    for f in d["features"]:
        if f["status"] == "done" and not f["completed_at"]:
            problems.append("%s done 但无 completed_at" % f["id"])
        if f.get("awaiting_review") and f["status"] != "in_progress":
            problems.append("%s awaiting_review 但状态是 %s" % (f["id"], f["status"]))

    # 历史完整性：唯一 tx、证据存在、指纹存在；不与当前 HEAD 比较
    rev = load(REV) or {"revisions": []}
    txs = [r.get("tx_id") for r in rev["revisions"]]
    if len(txs) != len(set(txs)):
        problems.append("验收历史里有重复 tx_id")
    for r in rev["revisions"]:
        ev = r.get("evidence")
        if ev and not os.path.exists(os.path.join(ROOT, ev)):
            problems.append("%s 的证据文件缺失：%s" % (r.get("feature"), ev))
        if not r.get("candidate_content_digest"):
            problems.append("%s 的历史记录缺内容指纹" % r.get("feature"))

    # G-017：历史判据（与 check-paths 共用 acceptance_history，只读封印树）
    hist = None
    if AH is not None:
        try:
            hist = AH.evaluate(ROOT)
        except Exception as exc:
            hist = None
            problems.append("HISTORY 判据异常（fail-closed）：%s: %s"
                            % (type(exc).__name__, exc))
    if hist is None:
        # G-021-A：判据不可用必须让 audit 失败，不能只打印一行再报 AUDIT OK。
        problems.append("HISTORY 判据不可用（acceptance_history 缺失/加载失败）：fail-closed")
        print("HISTORY UNKNOWN（acceptance_history 不可用：判据 fail-closed）")
    else:
        known = hist.get("codes") or {}
        acc = sorted([k for k, v in (hist.get("features") or {}).items()
                      if v.get("accepted_now")])
        print("HISTORY accepted_now=%d (%s) ever_accepted=%d legacy_without_digest=%d "
              "revisions=%d codes=%s"
              % (len(acc), ",".join(acc) or "-",
                 len([k for k, v in (hist.get("features") or {}).items()
                      if v.get("ever_accepted")]),
                 hist.get("legacy_without_digest") or 0,
                 hist.get("sealed_revisions") or 0,
                 ",".join(sorted(set(known.values()))) or "-"))
        # G-021-A：按等级表处理全部码；未知码按 hard（不得静默忽略）
        for k in sorted(known):
            code = known[k]
            level = "hard"
            if AH is not None and hasattr(AH, "classify"):
                level = AH.classify(code)
            elif AH is not None and code in getattr(AH, "WARN", ()):
                level = "warn"
            if level == "warn":
                print("HISTORY WARN %s：%s" % (k, code))
            else:
                problems.append("%s：%s" % (k, code))
        for c in (hist.get("hard_codes") or []):
            msg = "HISTORY 判据失败：%s" % c
            if msg not in problems:
                problems.append(msg)

    print("\n".join(problems) if problems
          else "AUDIT OK (%d features, %d revisions)" % (len(ids), len(txs)))
    return 1 if problems else 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd")
    ap.add_argument("fid", nargs="?")
    ap.add_argument("--all", type=int)
    ap.add_argument("--compat", type=int)
    ap.add_argument("--note")
    ap.add_argument("--by", default="")
    ap.add_argument("--reason")
    ap.add_argument("--run-id")
    ap.add_argument("--implemented-by")
    ap.add_argument("--no-commit", action="store_true")
    ap.add_argument("--commit-cmd")
    ap.add_argument("--resume", action="store_true")
    ap.add_argument("--rollback", action="store_true")
    a = ap.parse_args()

    if a.cmd == "recover":
        sys.exit(cmd_recover(a))
    d = idx()
    if a.cmd == "next":
        cmd_next(d)
    elif a.cmd == "start":
        cmd_start(d, a.fid, a)
    elif a.cmd == "await":
        cmd_await(d, a.fid, a)
    elif a.cmd == "accept":
        cmd_accept(d, a.fid, a)
    elif a.cmd == "reject":
        cmd_reject(d, a.fid, a)
    elif a.cmd == "show":
        cmd_show(d, a.fid)
    elif a.cmd == "audit":
        sys.exit(cmd_audit(d))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
