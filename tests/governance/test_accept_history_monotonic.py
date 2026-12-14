#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""G-017：验收历史单调性 / 白名单集合等式 / 证据摘要 的负向与正向用例（N1–N13）。

判据来源：`tools/governance/acceptance_history.py`（audit 与 check-paths 共用的唯一实现）。
每个用例都在**独立的一次性仓库**里跑真实 `check_guard.py baseline/seal/verify`，
不修改正式仓、不依赖网络。

约定：
  * 判定只读封印提交的 Git 树，所以「工作是脏的」不影响判定 → N12b 钉住这一点；
  * 篡改发生在封印**之前**时，攻击者可以把白名单一起封进去 → 靠集合等式与摘要比对拦住（N11）；
  * 篡改发生在封印**之后**（工作区或新提交）→ verify 变红，判定仍用旧白名单（N12a）。
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.realpath(__file__))))
assert os.path.isdir(REPO), REPO
GOV = os.path.join(REPO, "tools", "governance")
if GOV not in sys.path:
    sys.path.insert(0, GOV)
import acceptance_history as AH                                     # noqa: E402

BASE = None          # 已封印的基准仓（模块级只建一次）
_BASE_TMP = None

HIST = "docs/evidence/accept-history.json"
WL = "tools/governance/legacy-revisions.json"
PY = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")


def _env():
    e = dict(os.environ)
    e["PYTHONDONTWRITEBYTECODE"] = "1"
    return e


def git(root, *args, check=True):
    p = subprocess.run(["git", "-C", str(root)] + list(args),
                       capture_output=True, text=True, env=_env())
    if check and p.returncode != 0:
        raise AssertionError("git %s failed: %s" % (" ".join(args), p.stderr[-400:]))
    return p


def gov(root, script, *args):
    rel = script if "/" in script else os.path.join("tools", "governance", script)
    p = subprocess.run([sys.executable, "-B", os.path.join(str(root), rel)]
                       + list(args), cwd=str(root), capture_output=True, text=True, env=_env())
    return p


def read_json(root, rel):
    with open(os.path.join(str(root), rel), "r", encoding="utf-8") as fh:
        return json.load(fh)


def write_json(root, rel, doc):
    full = os.path.join(str(root), rel)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    with open(full, "w", encoding="utf-8", newline="") as fh:
        json.dump(doc, fh, ensure_ascii=False, indent=2, sort_keys=True)
        fh.write("\n")


def commit(root, msg="fixture"):
    git(root, "add", "-A")
    if git(root, "status", "--porcelain").stdout.strip():
        git(root, "commit", "-q", "-m", msg)
    else:
        # G-017 入库后，克隆里这些文件已与 HEAD 相同；用空提交保持同样的提交链形状，
        # 而不是让 git commit 失败（异常检查仍然开在 git() 里）。
        git(root, "commit", "-q", "--allow-empty", "-m", msg)


def build_base():
    """克隆正式仓，装入 G-017 的新文件，走一次真实的 baseline + seal。"""
    tmp = tempfile.mkdtemp(prefix="g017-base-")
    dst = os.path.join(tmp, "repo")
    git(REPO, "clone", "-q", "--no-hardlinks", REPO, dst)
    for rel in ("tools/governance/acceptance_history.py",
                "tools/governance/legacy-revisions.json",
                "tools/governance/check_guard.py",
                "tools/governance/run_gov.py",
                "tools/feature_status.py"):
        src = os.path.join(REPO, rel)
        if os.path.exists(src):
            shutil.copyfile(src, os.path.join(dst, rel))
    commit(dst, "A: G-017 代码与白名单")
    # G-021：受保护代码相对旧可信根发生了变化，必须有独立的治理变更授权记录
    # （生产里这份记录由 Owner 出具；这里由 fixture 代表 Owner 出具）。
    gchg = os.path.join(dst, "docs/evidence/guard/governance-changes.jsonl")
    os.makedirs(os.path.dirname(gchg), exist_ok=True)
    with open(gchg, "w", encoding="utf-8", newline="") as fh:
        import hashlib
        _files = []
        # 授权面要覆盖「相对正式仓 4b8f42c 发生变化的**全部**受保护文件」，
        # 否则候选每新增一个受保护文件（如 run_gov.py 加固）夹具就整类 fail。
        # 清单里被点名的受保护 file 条目就是这条边界。
        _rels = ["tools/governance/acceptance_history.py",
                 "tools/governance/check_guard.py",
                 "tools/governance/build_auth_index.py",
                 "tools/governance/run_gov.py",
                 "tools/feature_status.py",
                 "tests/run.gd"]   # 协议载体：受保护面下限里的 extra file
        try:
            _man = read_json(REPO, "tools/governance/guard_manifest.json")
        except Exception:
            _man = {}
        for _e in (_man.get("protected") or []):
            _p = str(_e.get("path") or "")
            _kind = str(_e.get("kind") or "file")
            if _kind == "file" and _p and _p not in _rels:
                _rels.append(_p)
            elif _kind == "tree" and _p:
                # 18th R18-01：受保护**树**里的每个文件都要进授权面（新增受保护文件
                # 同样属于「相对旧可信根发生变化」），否则夹具每加一个判据文件就整类 fail。
                _root = os.path.join(dst, _p)
                for _d, _dn, _fn in os.walk(_root):
                    for _n in sorted(_fn):
                        _rel = os.path.relpath(os.path.join(_d, _n), dst).replace(os.sep, "/")
                        if _rel not in _rels:
                            _rels.append(_rel)
        for _rel in _rels:
            _p = os.path.join(dst, _rel)
            if not os.path.isfile(_p):
                continue
            # 与 check_guard 的 blob() 同口径：CRLF→LF 后再摘要（受保护树里含图片等
            # 二进制文件，不能走文本解码）。
            _raw = open(_p, "rb").read().replace(b"\r\n", b"\n")
            _files.append({"path": _rel, "sha256": hashlib.sha256(_raw).hexdigest()})
        fh.write(json.dumps({"authorized_by": "Project Owner (fixture)",
                             "reason": "G-021 治理修复：检查器与判据文件变更",
                             "files": _files},
                            ensure_ascii=False) + "\n")
    commit(dst, "A2: 治理变更授权")
    p = gov(dst, "check_guard.py", "baseline", "--authorized-by", "fixture",
            "--reason", "G-017 test base")
    assert p.returncode == 0, p.stdout + p.stderr
    # 复审 8th L-03：宿仓已封印时，克隆里文件内容没变 → baseline 不会写内容授权，
    # seal 会以 SEAL_RESEAL_UNAUTHORIZED 拒绝，整套治理测试在「已封印仓」上自毁。
    # 夹具既扮演 Owner，就补一条点名本次 reseal_from 的重封印授权。
    _t = read_json(dst, "tools/governance/trusted.json") or {}
    if _t.get("reseal_of"):
        import json as _json
        _gchg = os.path.join(dst, "docs/evidence/guard/governance-changes.jsonl")
        os.makedirs(os.path.dirname(_gchg), exist_ok=True)
        with open(_gchg, "a", encoding="utf-8", newline="") as _fh:
            _fh.write(_json.dumps({"authorized_by": "Project Owner (fixture)",
                                   "reason": "fixture 基准仓重封印",
                                   "files": [], "reseal_from": _t.get("reseal_of"),
                                   "manifest_sha256": _t.get("manifest_sha256")},
                                  ensure_ascii=False) + "\n")
        commit(dst, "B2: 重封印授权")
    commit(dst, "B: 清单")
    p = gov(dst, "check_guard.py", "seal", "--by", "fixture")
    assert p.returncode == 0, p.stdout + p.stderr
    commit(dst, "C: 封印")
    return dst


class Base(unittest.TestCase):
    _base = None

    @classmethod
    def setUpClass(cls):
        # 基准仓每个类只建一次；用类属性而不是模块全局，避免被外部注入覆盖
        if Base._base is None:
            Base._base = build_base()

    def setUp(self):
        # 注意：run_gov 逐个 test(result) 执行、不经过 TestSuite，setUpClass 不会被调用，
        # 所以基准仓必须在 setUp 里惰性构建一次（类属性缓存，只建一次）。
        self.tmp = tempfile.mkdtemp(prefix="g017-case-")
        self.root = os.path.join(self.tmp, "repo")
        if Base._base is None:
            Base._base = build_base()
        src = Base._base
        assert isinstance(src, str) and os.path.isdir(src), src
        shutil.copytree(src, self.root, symlinks=True)

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    # ------------------------------------------------------------------ helpers
    def ev(self, feature, ts="20260101T000000Z", tag="a"):
        return "docs/evidence/gates/%s/%s-%s/evidence.json" % (feature, ts, tag)

    def add_evidence(self, feature, rel, digest="c" * 64, extra=None):
        doc = {"feature": feature, "candidate_content_digest": digest,
               "commands": [["py", "-B", "x.py"]], "summary": "fixture"}
        doc.update(extra or {})
        write_json(self.root, rel, doc)
        return doc

    def _grant_reseal(self, root, msg):
        """v14：清根重封印必须有点名本次重锚的 Owner 记录（fixture 里 Owner 就是夹具）。"""
        t = read_json(self.root, "tools/governance/trusted.json")
        rec = {"authorized_by": "Project Owner", "reason": "fixture 重封印：" + msg,
               "files": [], "reseal_from": root,
               "manifest_sha256": t.get("manifest_sha256")}
        path = os.path.join(self.root, "docs/evidence/guard/governance-changes.jsonl")
        with open(path, "a", encoding="utf-8", newline="") as fh:
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")

    def _root_before_baseline(self):
        t = read_json(self.root, "tools/governance/trusted.json")
        return t.get("trusted_governance_commit") or t.get("reseal_of")

    def try_reseal(self, msg="mutation"):
        """同 reseal，但不要求 seal 成功：返回 seal 的 CompletedProcess。"""
        commit(self.root, msg)
        root = self._root_before_baseline()
        p = gov(self.root, "check_guard.py", "baseline", "--authorized-by", "fixture",
                "--reason", msg)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        if root:
            self._grant_reseal(root, msg)
        commit(self.root, "B': " + msg)
        return gov(self.root, "check_guard.py", "seal", "--by", "fixture")

    def reseal(self, msg="mutation"):
        commit(self.root, msg)
        root = self._root_before_baseline()
        p = gov(self.root, "check_guard.py", "baseline", "--authorized-by", "fixture",
                "--reason", msg)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        if root:
            self._grant_reseal(root, msg)
        commit(self.root, "B': " + msg)
        p = gov(self.root, "check_guard.py", "seal", "--by", "fixture")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        commit(self.root, "C': " + msg)

    def force_seal(self, msg="mutation"):
        """G-021：模拟「同时拥有 seal 权限的攻击者」绕过封印继承校验。

        `seal` 现在会拒绝「删除/改写历史再重封印」，所以篡改型负向用例不能用
        `reseal()` 建态。这里直接复刻攻击者的完整动作：改完证据/白名单 → `baseline`
        重算清单 → 手写 `trusted.json` 指向当前 HEAD → 提交。篡改因此进入封印态，
        由 N2/N3/N4/N8/N11 的判据（摘要不匹配 / 集合等式 / 白名单漂移）负责发现。
        这正是 EL-012 §三 G-021-B 声明的边界：不宣称防御持有封印权限的管理员（R-1）。
        """
        commit(self.root, msg)
        p = gov(self.root, "check_guard.py", "baseline", "--authorized-by", "attacker",
                "--reason", msg)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        commit(self.root, "B': " + msg)
        head = git(self.root, "rev-parse", "HEAD").stdout.strip()
        t = read_json(self.root, "tools/governance/trusted.json")
        t["sealed"] = True
        t["trusted_governance_commit"] = head
        write_json(self.root, "tools/governance/trusted.json", t)
        commit(self.root, "C': force seal " + msg)

    def evaluate(self):
        AH.clear_cache()
        return AH.evaluate(self.root)

    def codes(self):
        return sorted(set((self.evaluate().get("codes") or {}).values()))

    def accepted(self, res, fid):
        return bool((res.get("features") or {}).get(fid, {}).get("accepted_now"))

    def add_new_revision(self, digest=True, tx="tx-F069-001122334455", fid="F069"):
        hist = read_json(self.root, HIST)
        rel = self.ev(fid)
        self.add_evidence(fid, rel)
        write_json(self.root, "docs/evidence/reviews/G-017-fixture.json",
                   {"reviewer": "fixture", "verdict": "pass", "rounds": 1})
        doc = {"tx_id": tx, "feature": fid, "evidence": rel,
               "review": "docs/evidence/reviews/G-017-fixture.json",
               "accepted_by": "fixture", "implemented_by": "fixture"}
        if digest:
            import hashlib
            with open(os.path.join(self.root, rel), "rb") as fh:
                doc["evidence_sha256"] = hashlib.sha256(
                    fh.read().replace(b"\r\n", b"\n")).hexdigest()
        hist["revisions"].append(doc)
        write_json(self.root, HIST, hist)
        return doc

    # ------------------------------------------------------------------ N1–N10
    def test_n1_new_revision_without_digest_is_fail_closed(self):
        """N1 删掉新 revision 的 evidence_sha256（不在白名单）→ 必须拦。"""
        self.add_new_revision(digest=False)
        p = self.try_reseal("N1 drop digest")
        # F5：seal 与 audit 同等级——这种状态不允许被封成基线
        self.assertEqual(p.returncode, 9, p.stdout + p.stderr)
        self.assertIn("EVIDENCE_DIGEST_MISSING", p.stdout + p.stderr)
        self.force_seal("N1 drop digest (attacker)")
        res = self.evaluate()
        self.assertIn(AH.EVIDENCE_DIGEST_MISSING, set(res["codes"].values()))
        self.assertFalse(self.accepted(res, "F069"))
        self.assertTrue(self.accepted(res, "F061"), "legacy 不能被连坐")

    def test_n2_new_revision_disguised_as_legacy(self):
        """N2 新 revision 无 digest 且白名单里塞一条不匹配的摘要 → 必须拦。"""
        self.add_new_revision(digest=False)
        wl = read_json(self.root, WL)
        wl["revisions"].append({"tx_id": "tx-F069-001122334455", "feature": "F069",
                                "evidence_sha256": "0" * 64})
        write_json(self.root, WL, wl)
        self.force_seal("N2 disguised legacy")
        res = self.evaluate()
        self.assertIn(AH.EVIDENCE_DIGEST_MISMATCH, set(res["codes"].values()))
        self.assertFalse(self.accepted(res, "F069"))

    def test_n3_whitelist_tx_id_rewritten(self):
        """N3 改白名单里的 revision ID → 集合等式破裂。"""
        wl = read_json(self.root, WL)
        wl["revisions"][0]["tx_id"] = "tx-F061-ffffffffffff"
        write_json(self.root, WL, wl)
        self.force_seal("N3 rewrite tx id")
        res = self.evaluate()
        self.assertIn(AH.LEGACY_WHITELIST_DRIFT, set(res["codes"].values()))
        self.assertFalse(self.accepted(res, "F061"))

    def test_n4_whitelist_extra_entry(self):
        """N4 白名单多一条未批准记录 → 漂移。"""
        wl = read_json(self.root, WL)
        wl["revisions"].append({"tx_id": "tx-F070-aaaabbbbcccc", "feature": "F070",
                                "evidence_sha256": "1" * 64})
        write_json(self.root, WL, wl)
        self.force_seal("N4 extra whitelist entry")
        self.assertIn(AH.LEGACY_WHITELIST_DRIFT, self.codes())

    def test_n5_mixed_new_and_legacy_accepted(self):
        """N5 新旧混合（新记录带正确摘要）→ 都能正常认定，无码。"""
        self.add_new_revision(digest=True)
        self.reseal("N5 mixed")
        res = self.evaluate()
        self.assertEqual(res["codes"], {})
        self.assertTrue(self.accepted(res, "F069"))
        self.assertTrue(self.accepted(res, "F061"))
        self.assertFalse(self.accepted(res, "F067"), "F067 形状不合格，不得被放行")

    def test_n6_history_shrinks_after_seal(self):
        """N6 封印后删掉一条 revision → HISTORY_REGRESSION。"""
        hist = read_json(self.root, HIST)
        hist["revisions"] = [r for r in hist["revisions"] if r["feature"] != "F063"]
        write_json(self.root, HIST, hist)
        commit(self.root, "N6 shrink history")
        res = self.evaluate()
        self.assertIn(AH.HISTORY_REGRESSION, set(res["codes"].values()))
        self.assertTrue(self.accepted(res, "F063"), "判定仍用封印快照（fail-closed 在处罚上）")

    def test_n7_evidence_digest_tampered(self):
        """N7 摘要值被改 → EVIDENCE_DIGEST_MISMATCH。"""
        self.add_new_revision(digest=True)
        hist = read_json(self.root, HIST)
        hist["revisions"][-1]["evidence_sha256"] = "d" * 64
        write_json(self.root, HIST, hist)
        p = self.try_reseal("N7 tamper digest")
        # 无损检测：改写单个 revision 的摘要 → seal 必须拒（历史摘要被改写）
        self.assertEqual(p.returncode, 9, p.stdout + p.stderr)
        self.force_seal("N7 tamper digest (attacker)")
        res = self.evaluate()
        self.assertIn(AH.EVIDENCE_DIGEST_MISMATCH, set(res["codes"].values()))
        self.assertFalse(self.accepted(res, "F069"))

    def test_n8_whitelist_missing_entry(self):
        """N8 白名单少一条 → 漂移。"""
        wl = read_json(self.root, WL)
        wl["revisions"] = [r for r in wl["revisions"] if r["feature"] != "F065"]
        write_json(self.root, WL, wl)
        self.force_seal("N8 drop whitelist entry")
        res = self.evaluate()
        self.assertIn(AH.LEGACY_WHITELIST_DRIFT, set(res["codes"].values()))
        self.assertFalse(self.accepted(res, "F065"))

    def test_n9_trusted_unreachable_is_unknown(self):
        """N9 可信根不可达（伪造提交）→ HISTORY_UNKNOWN，不得放行任何人。"""
        t = read_json(self.root, "tools/governance/trusted.json")
        t["trusted_governance_commit"] = "0" * 40
        write_json(self.root, "tools/governance/trusted.json", t)
        res = self.evaluate()
        self.assertEqual(res["codes"].get("trusted"), AH.HISTORY_UNKNOWN)
        self.assertEqual(res["features"], {})

    def test_n10_duplicate_tx_id(self):
        """N10 同一 tx_id 出现两次 → DUPLICATE_REVISION。"""
        hist = read_json(self.root, HIST)
        hist["revisions"].append(dict(hist["revisions"][0]))
        write_json(self.root, HIST, hist)
        p = self.try_reseal("N10 duplicate tx")
        self.assertEqual(p.returncode, 9, p.stdout + p.stderr)
        self.assertIn("DUPLICATE_REVISION", p.stdout + p.stderr)
        self.force_seal("N10 duplicate tx (attacker)")
        self.assertIn(AH.DUPLICATE_REVISION, self.codes())

    # ------------------------------------------------------------------ N11–N13
    def test_n11_sealed_whitelist_drift(self):
        """N11 封印树内的白名单条目被改（并重新封印）→ LEGACY_WHITELIST_DRIFT。"""
        wl = read_json(self.root, WL)
        for r in wl["revisions"]:
            if r["feature"] == "F062":
                r["tx_id"] = "tx-F062-FORGED0000"
        write_json(self.root, WL, wl)
        self.force_seal("N11 sealed whitelist drift")
        res = self.evaluate()
        self.assertEqual(res["codes"].get("whitelist"), AH.LEGACY_WHITELIST_DRIFT)
        self.assertFalse(self.accepted(res, "F062"))

    def test_n12a_committed_whitelist_without_reseal(self):
        """N12a 改白名单并提交但不重封印 → verify 变红，判定仍用旧封印树。"""
        before = self.evaluate()
        wl = read_json(self.root, WL)
        for r in wl["revisions"]:
            if r["feature"] == "F062":
                r["tx_id"] = "tx-F062-FORGED0000"
        write_json(self.root, WL, wl)
        commit(self.root, "N12a tamper without reseal")
        p = gov(self.root, "check_guard.py", "verify", "--require-sealed")
        self.assertEqual(p.returncode, 2, p.stdout + p.stderr)
        self.assertIn("保护目录内容变更", p.stdout + p.stderr)
        after = self.evaluate()
        self.assertEqual(sorted(before["features"]), sorted(after["features"]))
        self.assertEqual([v["accepted_now"] for v in before["features"].values()],
                         [v["accepted_now"] for v in after["features"].values()])
        self.assertEqual(before["whitelist_sha256"], after["whitelist_sha256"])
        self.assertNotIn(AH.LEGACY_WHITELIST_DRIFT, set(after["codes"].values()))

    def test_n12b_workspace_only_change_is_byte_identical(self):
        """N12b 只改工作区、不跑 verify → 输出逐字节不变，且不报漂移。"""
        before = json.dumps(self.evaluate(), ensure_ascii=False, sort_keys=True, default=str)
        wl = read_json(self.root, WL)
        for r in wl["revisions"]:
            if r["feature"] == "F062":
                r["tx_id"] = "tx-F062-FORGED0000"
        write_json(self.root, WL, wl)
        after = json.dumps(self.evaluate(), ensure_ascii=False, sort_keys=True, default=str)
        self.assertEqual(before, after)
        self.assertNotIn(AH.LEGACY_WHITELIST_DRIFT, self.codes())
        self.assertTrue(self.accepted(self.evaluate(), "F062"))

    def test_n13_fresh_repo_is_clean_and_audit_reports_history(self):
        """N13 正向：封印态下 7 条 legacy 全部有据，audit 输出 HISTORY 行。"""
        res = self.evaluate()
        self.assertEqual(res["codes"], {})
        self.assertEqual(res["whitelist_present"], True)
        self.assertEqual(res["sealed_revisions"], 7)
        self.assertEqual(res["legacy_without_digest"], 7)
        accepted = [k for k, v in res["features"].items() if v["accepted_now"]]
        self.assertEqual(accepted, ["F061", "F062", "F063", "F064", "F065", "F066"])
        p = gov(self.root, "tools/feature_status.py", "audit")
        out = p.stdout + p.stderr
        self.assertEqual(p.returncode, 0, out[-600:])
        self.assertIn("AUDIT OK", out)
        self.assertIn("HISTORY accepted_now=6", out)
        self.assertIn("legacy_without_digest=7", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
