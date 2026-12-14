#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""G-017：验收历史的单调性与白名单判据（唯一实现，audit 与 check-paths 共用）。

设计要点（对应 Project Owner 裁决 D1–D6 与 N-1～N-3）：
  * 判定只读**封印提交的 Git 树**（`trusted_governance_commit`），不读工作区；
    因此篡改工作区不会改变任何判定，也不会误报白名单漂移。
  * 可信历史 = trusted + HEAD 的**一级父链**（不用 `git log --all`：侧枝上的伪造记录
    不是历史事实）；tx_id 集合沿链只增不减，缩减即 HISTORY_REGRESSION。
  * 白名单 `tools/governance/legacy-revisions.json` 固定 7 条 legacy：
    tx_id + feature + 封印时点的 evidence 摘要；白名单集合必须与「封印历史里缺
    evidence_sha256 的可用 revision 集合」**逐条相等**，否则 LEGACY_WHITELIST_DRIFT。
  * 新 revision 必须自带 `evidence_sha256`（forward-only）；缺摘要且不在白名单 →
    EVIDENCE_DIGEST_MISSING，一律 fail-closed（不允许通过删字段退回遗留路径）。

本模块不写任何文件，只做只读求值；不宣称身份认证或不可否认性。
"""

import json
import os
import re
import subprocess

SCHEMA = "gmgf/legacy-revisions/1"
HISTORY_REL = "docs/evidence/accept-history.json"
WHITELIST_REL = "tools/governance/legacy-revisions.json"
TRUSTED_REL = "tools/governance/trusted.json"
MANIFEST_REL = "tools/governance/guard_manifest.json"

HISTORY_REGRESSION = "HISTORY_REGRESSION"
HISTORY_UNKNOWN = "HISTORY_UNKNOWN"
EVIDENCE_DIGEST_MISMATCH = "EVIDENCE_DIGEST_MISMATCH"
EVIDENCE_DIGEST_MISSING = "EVIDENCE_DIGEST_MISSING"
LEGACY_WHITELIST_DRIFT = "LEGACY_WHITELIST_DRIFT"
CANDIDATE_UNREACHABLE = "CANDIDATE_UNREACHABLE"
DUPLICATE_REVISION = "DUPLICATE_REVISION"
# G-021 新增：历史完整性（C）与封印继承（B）
HISTORY_FILE_VANISHED = "HISTORY_FILE_VANISHED"
EVIDENCE_HEAD_DRIFT = "EVIDENCE_HEAD_DRIFT"
SEAL_LINEAGE_BROKEN = "SEAL_LINEAGE_BROKEN"
SEAL_REVISION_DROP = "SEAL_REVISION_DROP"
SEAL_DIGEST_REWRITE = "SEAL_DIGEST_REWRITE"
UNSEALED_REVISION = "UNSEALED_REVISION"
# G-021（v6，独立审查 S1-1 修复）：封印根被倒推 / 白名单条目被删的专用码
SEAL_ROOT_TAMPERED = "SEAL_ROOT_TAMPERED"
SEAL_WHITELIST_DROP = "SEAL_WHITELIST_DROP"
SEAL_SHALLOW_HISTORY = "SEAL_SHALLOW_HISTORY"
SEAL_PROTECTED_REANCHOR = "SEAL_PROTECTED_REANCHOR"   # 受保护文件变化但无治理变更授权
SEAL_REVOCATIONS_INVALID = "SEAL_REVOCATIONS_INVALID"  # 撤销授权文件含坏行
SEAL_ROOT_ROLLBACK = "SEAL_ROOT_ROLLBACK"              # 可信根被退回更早提交
SEAL_PROTECTED_SHRINK = "SEAL_PROTECTED_SHRINK"        # 新清单缩减保护面且无显式授权（P1）
SEAL_RESEAL_UNAUTHORIZED = "SEAL_RESEAL_UNAUTHORIZED"  # 重封印缺少 Owner 授权记录（S2）
SEAL_INDEX_FLAG = "SEAL_INDEX_FLAG"                    # 受保护路径带 assume-unchanged/skip-worktree
SEAL_PROTECTED_DELETED = "SEAL_PROTECTED_DELETED"      # 受保护文件被删除且未按 removed[] 点名（F-02）
SEAL_MANIFEST_UNAUTHORIZED = "SEAL_MANIFEST_UNAUTHORIZED"  # 清单语义字段变更无内容授权（F-01）
MANIFEST_DUPLICATE_ENTRY = "MANIFEST_DUPLICATE_ENTRY"      # 清单重复 (path,kind) 单元（F-07）
SEAL_PROTECTED_MISSING = "SEAL_PROTECTED_MISSING"          # 清单点名路径不存在（F-09）
BASELINE_SHALLOW_HISTORY = "BASELINE_SHALLOW_HISTORY"  # 浅克隆禁止重建清单
# G-021（v10，复审 G3/F8）：封印后 HEAD 侧的白名单/清单漂移必须让 audit 也变红
WHITELIST_HEAD_DRIFT = "WHITELIST_HEAD_DRIFT"
MANIFEST_MISMATCH = "MANIFEST_MISMATCH"

CODES = (HISTORY_REGRESSION, HISTORY_UNKNOWN, EVIDENCE_DIGEST_MISMATCH,
         EVIDENCE_DIGEST_MISSING, LEGACY_WHITELIST_DRIFT, CANDIDATE_UNREACHABLE,
         DUPLICATE_REVISION, HISTORY_FILE_VANISHED, EVIDENCE_HEAD_DRIFT,
         SEAL_LINEAGE_BROKEN, SEAL_REVISION_DROP, SEAL_DIGEST_REWRITE,
         SEAL_ROOT_TAMPERED, SEAL_WHITELIST_DROP, SEAL_SHALLOW_HISTORY,
         SEAL_PROTECTED_REANCHOR, SEAL_REVOCATIONS_INVALID, BASELINE_SHALLOW_HISTORY,
         SEAL_ROOT_ROLLBACK, WHITELIST_HEAD_DRIFT, MANIFEST_MISMATCH,
         SEAL_PROTECTED_SHRINK, SEAL_RESEAL_UNAUTHORIZED, SEAL_INDEX_FLAG,
                             SEAL_PROTECTED_DELETED, SEAL_MANIFEST_UNAUTHORIZED,
                             MANIFEST_DUPLICATE_ENTRY, SEAL_PROTECTED_MISSING,
                             "SEAL_DROP_NOOP",
         UNSEALED_REVISION)

# G-021-A：错误等级表。**未列出的新码一律按 hard 处理**——不得静默忽略。
HARD = frozenset([HISTORY_REGRESSION, HISTORY_UNKNOWN, EVIDENCE_DIGEST_MISMATCH,
                  EVIDENCE_DIGEST_MISSING, LEGACY_WHITELIST_DRIFT,
                  CANDIDATE_UNREACHABLE, DUPLICATE_REVISION,
                  HISTORY_FILE_VANISHED, EVIDENCE_HEAD_DRIFT,
                  SEAL_LINEAGE_BROKEN, SEAL_REVISION_DROP, SEAL_DIGEST_REWRITE,
                  SEAL_ROOT_TAMPERED, SEAL_WHITELIST_DROP, SEAL_SHALLOW_HISTORY,
                  SEAL_PROTECTED_REANCHOR, SEAL_REVOCATIONS_INVALID, BASELINE_SHALLOW_HISTORY,
                  SEAL_ROOT_ROLLBACK, WHITELIST_HEAD_DRIFT, MANIFEST_MISMATCH,
                  SEAL_PROTECTED_SHRINK, SEAL_RESEAL_UNAUTHORIZED, SEAL_INDEX_FLAG,
                            SEAL_PROTECTED_DELETED, SEAL_MANIFEST_UNAUTHORIZED,
                            MANIFEST_DUPLICATE_ENTRY, SEAL_PROTECTED_MISSING, "SEAL_DROP_NOOP"])
WARN = frozenset([UNSEALED_REVISION])


def classify(code):
    """返回 'hard' / 'warn'；未知码按 hard（fail-closed，不静默）。"""
    code = str(code or "")
    if code in HARD:
        return "hard"
    if code in WARN:
        return "warn"
    return "hard"


def hard_codes(res):
    return sorted(set(c for c in ((res or {}).get("codes") or {}).values()
                      if classify(c) == "hard"))


def warn_codes(res):
    return sorted(set(c for c in ((res or {}).get("codes") or {}).values()
                      if classify(c) == "warn"))

_HEX64 = re.compile(r"^[0-9a-f]{64}$")
_TX_FMT = r"^tx-%s-[0-9a-f]{12}$"
EVIDENCE_PAT = r"^docs/evidence/gates/%s/\d{8}T\d{6}Z-[0-9A-Za-z.-]+/evidence\.json$"

_CACHE = {}


# --------------------------------------------------------------------------- git
def _git(repo, *args):
    """返回 bytes；失败返回 None（不抛异常，由调用方 fail-closed）。"""
    try:
        p = subprocess.run(["git", "-C", str(repo)] + list(args),
                           capture_output=True)
    except OSError:
        return None
    if p.returncode != 0:
        return None
    return p.stdout


def _head(repo, head):
    if head and head != "HEAD":
        return head
    out = _git(repo, "rev-parse", "HEAD")
    return out.decode("utf-8", "replace").strip() if out else None


def blob_bytes(repo, commit, rel):
    return _git(repo, "show", "%s:%s" % (commit, rel))


def blob_text(repo, commit, rel):
    raw = blob_bytes(repo, commit, rel)
    if raw is None:
        return None
    return raw.decode("utf-8", "replace")


def norm_bytes(raw):
    return (raw or b"").replace(b"\r\n", b"\n")


def blob_sha256(repo, commit, rel):
    raw = blob_bytes(repo, commit, rel)
    if raw is None:
        return None
    import hashlib
    return hashlib.sha256(norm_bytes(raw)).hexdigest()


def blob_nonempty(repo, commit, rel):
    raw = blob_bytes(repo, commit, rel)
    return bool(raw)


# ------------------------------------------------------------------------ shapes
def evidence_shape_ok(fid, rel):
    """证据路径形状（D2：正则不允许改动；F067 历史问题归 G-020-B，不在此放宽）。"""
    rel = str(rel or "").replace("\\", "/")
    return bool(re.match(EVIDENCE_PAT % re.escape(fid), rel))


def _tx_ok(fid, tx):
    return bool(re.match(_TX_FMT % re.escape(fid), str(tx or "")))


def _evidence_doc_ok(doc, fid):
    """证据文档本身的形状（与 check_guard._evidence_looks_real 同一组判据）。"""
    if not isinstance(doc, dict):
        return False
    if not _HEX64.match(str(doc.get("candidate_content_digest") or "")):
        return False
    if not (isinstance(doc.get("commands"), list) and doc["commands"]):
        return False
    if doc.get("feature") not in (None, fid):
        return False
    return True


def load_trusted(repo, commit=None):
    """读取 trusted.json；commit 给定时读该提交的版本（否则读工作区）。"""
    text = blob_text(repo, commit, TRUSTED_REL) if commit else None
    if text is None:
        full = os.path.join(str(repo), TRUSTED_REL)
        try:
            with open(full, "r", encoding="utf-8") as fh:
                text = fh.read()
        except OSError:
            return None
    try:
        doc = json.loads(text)
    except ValueError:
        return None
    return doc if isinstance(doc, dict) else None


def sealed_commit(repo, trusted=None):
    doc = trusted if isinstance(trusted, dict) else load_trusted(repo)
    if not doc:
        return None
    commit = str(doc.get("trusted_governance_commit") or "").strip()
    return commit or None


def chain(repo, trusted_commit, head=None):
    """返回 (提交列表 oldest→newest, 错误码)。列表首元素是 trusted 本身。"""
    if not trusted_commit:
        return None, HISTORY_UNKNOWN
    head = _head(repo, head)
    if not head:
        return None, HISTORY_UNKNOWN
    if _git(repo, "cat-file", "-e", trusted_commit + "^{commit}") is None:
        return None, HISTORY_UNKNOWN
    if _git(repo, "merge-base", "--is-ancestor", trusted_commit, head) is None:
        return None, HISTORY_UNKNOWN
    out = _git(repo, "rev-list", "--first-parent", "--reverse",
               "%s..%s" % (trusted_commit, head))
    if out is None:
        return None, HISTORY_UNKNOWN
    rest = [x for x in out.decode("utf-8", "replace").split() if x]
    return [trusted_commit] + rest, None


def load_whitelist(repo, trusted_commit):
    """白名单只从封印提交的树读取；返回 (entries, sha256, present)。"""
    if not trusted_commit:
        return [], None, False
    raw = blob_bytes(repo, trusted_commit, WHITELIST_REL)
    if raw is None:
        return [], None, False
    import hashlib
    digest = hashlib.sha256(norm_bytes(raw)).hexdigest()
    try:
        doc = json.loads(raw.decode("utf-8", "replace"))
    except ValueError:
        return [], digest, True
    revs = doc.get("revisions") if isinstance(doc, dict) else None
    if not isinstance(revs, list):
        return [], digest, True
    out = []
    for r in revs:
        if not isinstance(r, dict):
            continue
        out.append({"tx_id": str(r.get("tx_id") or ""),
                    "feature": str(r.get("feature") or ""),
                    "evidence_sha256": str(r.get("evidence_sha256") or "")})
    return out, digest, True


def _history_at(repo, commit):
    text = blob_text(repo, commit, HISTORY_REL)
    if text is None:
        return None
    try:
        doc = json.loads(text)
    except ValueError:
        return None
    revs = doc.get("revisions") if isinstance(doc, dict) else None
    return revs if isinstance(revs, list) else None


# ---------------------------------------------------------------------- evaluate
def evaluate(repo, head="HEAD", trusted=None, use_cache=True):
    """只读求值。返回 dict：见模块文档；任何不确定都落到 fail-closed 的码上。"""
    repo = str(repo)
    hd = _head(repo, head)
    tdoc = trusted if isinstance(trusted, dict) else load_trusted(repo)
    tcom = sealed_commit(repo, tdoc)
    key = (repo, hd, tcom)
    if use_cache and key in _CACHE:
        return _CACHE[key]

    res = {"trusted": tcom, "head": hd, "chain": 0, "codes": {},
           "whitelist_present": False, "whitelist_sha256": None,
           "whitelist": [], "features": {},
           "sealed_revisions": 0, "legacy_without_digest": 0}
    commits, err = chain(repo, tcom, hd)
    if err:
        res["codes"]["trusted"] = err
        res["hard_codes"] = hard_codes(res)
        res["warn_codes"] = warn_codes(res)
        if use_cache:
            _CACHE[key] = res
        return res
    res["chain"] = len(commits)

    # 1) 历史沿一级父链单调（tx 集合只增不减，且 feature/证据路径不可改写）
    prev = {}
    first_seen = {}
    regression = False
    for com in commits:
        revs = _history_at(repo, com)
        if revs is None:
            if com == commits[0]:
                res["codes"]["trusted"] = HISTORY_UNKNOWN
                res["hard_codes"] = hard_codes(res)
                res["warn_codes"] = warn_codes(res)
                if use_cache:
                    _CACHE[key] = res
                return res
            # G-021-C：中间提交把历史文件整份删掉/写坏，此前是静默 continue，
            # 只有删单条才报 HISTORY_REGRESSION。整份消失必须同档报错。
            res["codes"].setdefault("history_file", HISTORY_FILE_VANISHED)
            regression = True
            continue
        cur = {}
        for r in revs:
            if not isinstance(r, dict):
                continue
            tx = str(r.get("tx_id") or "")
            if not tx:
                continue
            cur[tx] = (str(r.get("feature") or ""), str(r.get("evidence") or ""))
            first_seen.setdefault(tx, com)
        for tx, meta in prev.items():
            if tx not in cur:
                regression = True
            elif cur[tx] != meta:
                regression = True
        prev = cur
    if regression:
        res["codes"]["history"] = HISTORY_REGRESSION

    sealed = _history_at(repo, commits[0]) or []
    res["sealed_revisions"] = len(sealed)

    # 2) 白名单：只读封印树
    wl, wl_sha, wl_present = load_whitelist(repo, commits[0])
    res["whitelist"], res["whitelist_sha256"], res["whitelist_present"] = wl, wl_sha, wl_present
    wl_map = {}
    for w in wl:
        wl_map.setdefault(w["tx_id"], w)

    # 3) 逐条判定（判定集合＝封印快照；后续提交只用于「首次出现位置」）
    seen = {}
    usable = []
    per_feat = {}
    for r in sealed:
        if not isinstance(r, dict):
            continue
        fid = str(r.get("feature") or "")
        tx = str(r.get("tx_id") or "")
        ev = str(r.get("evidence") or "")
        if fid not in per_feat:
            per_feat[fid] = {"accepted_now": False, "ever_accepted": False,
                             "revisions": 0, "why": "no-revision"}
        if not tx:
            continue
        if tx in seen:
            res["codes"]["duplicate"] = DUPLICATE_REVISION
            continue
        seen[tx] = True
        per_feat[fid]["revisions"] += 1
        if not _tx_ok(fid, tx):
            per_feat[fid]["why"] = "tx-shape"
            continue
        if not evidence_shape_ok(fid, ev):
            # D2：形状问题不新增违规码，保持 F067 的违规集合不变（G-020-B 登记）
            per_feat[fid]["why"] = "evidence-shape"
            continue
        usable.append((r, fid, tx, ev))

    # 白名单覆盖的是「封印历史里缺 evidence_sha256 的全部 revision」——包括形状不合格
    # 的历史记录（F067 属 G-020-B：登记在案、不可用，但白名单条目必须与之一致）。
    legacy_expected = set()
    for r in sealed:
        if not isinstance(r, dict):
            continue
        tx = str(r.get("tx_id") or "")
        if not tx or str(r.get("evidence_sha256") or ""):
            continue
        legacy_expected.add(tx)
    res["legacy_without_digest"] = len(legacy_expected)
    if wl_present:
        if set(wl_map) != legacy_expected:
            res["codes"]["whitelist"] = LEGACY_WHITELIST_DRIFT
    else:
        if legacy_expected:
            res["codes"]["whitelist"] = LEGACY_WHITELIST_DRIFT

    for r, fid, tx, ev in usable:
        rec = per_feat[fid]
        where = first_seen.get(tx) or commits[0]
        claimed = str(r.get("evidence_sha256") or "")
        actual = blob_sha256(repo, where, ev)
        if claimed:
            if not _HEX64.match(claimed):
                res["codes"].setdefault("digest", EVIDENCE_DIGEST_MISMATCH)
                rec["why"] = "digest-format"
                continue
            if actual is None:
                res["codes"].setdefault("digest", EVIDENCE_DIGEST_MISSING)
                rec["why"] = "evidence-absent"
                continue
            if actual != claimed:
                res["codes"].setdefault("digest", EVIDENCE_DIGEST_MISMATCH)
                rec["why"] = "digest-mismatch"
                continue
        else:
            w = wl_map.get(tx)
            if not w:
                res["codes"].setdefault("digest_%s" % fid, EVIDENCE_DIGEST_MISSING)
                rec["why"] = "legacy-not-whitelisted"
                continue
            if w["feature"] != fid:
                res["codes"].setdefault("whitelist", LEGACY_WHITELIST_DRIFT)
                rec["why"] = "whitelist-feature"
                continue
            if actual is None:
                res["codes"].setdefault("digest_%s" % fid, EVIDENCE_DIGEST_MISSING)
                rec["why"] = "evidence-absent"
                continue
            if actual != w["evidence_sha256"]:
                res["codes"].setdefault("digest_%s" % fid, EVIDENCE_DIGEST_MISMATCH)
                rec["why"] = "legacy-digest-mismatch"
                continue
        if not blob_nonempty(repo, where, str(r.get("review") or "")):
            rec["why"] = "review-absent"
            continue
        if not _evidence_doc_ok(_json_or_none(blob_text(repo, where, ev)), fid):
            rec["why"] = "evidence-shape"
            continue
        rec["accepted_now"] = True
        rec["ever_accepted"] = True
        rec["why"] = "ok"

    # G-021-C：封印后证据内容漂移——HEAD 树里的同一份证据必须仍与摘要一致
    drifts = []
    for r, fid, tx, ev in usable:
        where = first_seen.get(tx) or commits[0]
        claimed = str(r.get("evidence_sha256") or "")
        if not claimed:
            w = wl_map.get(tx) or {}
            claimed = str(w.get("evidence_sha256") or "")
        head_sha = blob_sha256(repo, hd, ev)
        if claimed and head_sha is not None and head_sha != claimed:
            drifts.append({"tx_id": tx, "feature": fid, "evidence": ev, "where": where})
    if drifts:
        res["codes"].setdefault("head_drift", EVIDENCE_HEAD_DRIFT)
    res["head_drift"] = drifts

    # G-021（v10，复审 G3/F8）：audit 过去只读封印快照，把「HEAD 侧删白名单条目」「清单与
    # trusted 不一致」都当绿。这两类漂移在正常开发中不会发生（白名单只在撤销通道下降，
    # 清单只在 baseline 时重建），因此判为 hard。
    if tcom:
        _head_wl = blob_bytes(repo, hd, WHITELIST_REL)
        if _head_wl is not None and wl_sha:
            import hashlib as _hashlib
            if _hashlib.sha256(norm_bytes(_head_wl)).hexdigest() != wl_sha:
                res["codes"].setdefault("whitelist_head", WHITELIST_HEAD_DRIFT)
        _tdoc = _json_or_none(blob_text(repo, hd, TRUSTED_REL))
        _man_raw = blob_bytes(repo, hd, MANIFEST_REL)
        if isinstance(_tdoc, dict) and _man_raw is not None:
            import hashlib as _hashlib
            _want = str(_tdoc.get("manifest_sha256") or "")
            # 清单摘要按 baseline 的**规范化**口径（ensure_ascii=False/indent=2/sort_keys）
            # 重算后比对：git blob 的行尾与磁盘可能不同，不能拿原始字节直接比。
            try:
                _man_doc = json.loads(_man_raw.decode("utf-8", "replace"))
                _canon = json.dumps(_man_doc, ensure_ascii=False, indent=2, sort_keys=True)
                _man_sha = _hashlib.sha256(_canon.encode("utf-8")).hexdigest()
            except ValueError:
                _man_sha = ""
            if _want and _want != _man_sha:
                res["codes"].setdefault("manifest", MANIFEST_MISMATCH)

    # G-021-C：封印后新增的 revision 不参与判定（快照固定），但必须可见、可解释
    head_revs = _history_at(repo, hd) or []
    head_tx = set()
    for r in head_revs:
        if isinstance(r, dict):
            tx = str(r.get("tx_id") or "")
            if tx:
                head_tx.add(tx)
    unsealed = sorted(t for t in head_tx - set(seen) if t)
    if unsealed:
        res["codes"].setdefault("unsealed", UNSEALED_REVISION)
    res["unsealed"] = unsealed

    res["hard_codes"] = hard_codes(res)
    res["warn_codes"] = warn_codes(res)
    res["features"] = per_feat
    if use_cache:
        _CACHE[key] = res
    return res


def _json_or_none(text):
    if text is None:
        return None
    try:
        return json.loads(text)
    except ValueError:
        return None


def clear_cache():
    _CACHE.clear()


def accepted_now(res, fid):
    return bool((res.get("features") or {}).get(fid, {}).get("accepted_now"))


def candidate_unreachable(repo, candidate, head="HEAD"):
    """accept 前置：候选提交必须可达，否则无法把验收事实钉在历史里。"""
    if not candidate:
        return CANDIDATE_UNREACHABLE
    hd = _head(repo, head)
    if not hd:
        return CANDIDATE_UNREACHABLE
    if _git(repo, "cat-file", "-e", str(candidate) + "^{commit}") is None:
        return CANDIDATE_UNREACHABLE
    if _git(repo, "merge-base", "--is-ancestor", str(candidate), hd) is None:
        return CANDIDATE_UNREACHABLE
    return None
