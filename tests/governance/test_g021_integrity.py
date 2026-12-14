#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""G-021 回归用例：A（audit fail-closed）/ B（封印继承）/ C（历史完整性）/ D（P1-09 保护力）。

设计原则：
  * 每个用例都在临时 git 仓里构造真实封印态（真 init/commit/seal），不 mock 判据；
  * 负向用例必须「因为目标判据」失败——不是靠别的检查顺带拦住；
  * 不修改生产判据来迁就测试：所有断言都打在既有判据的对外行为上。
"""

import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import types
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
GOV = os.path.join(REPO, "tools", "governance")
CHECKER = os.path.join(GOV, "check_guard.py")
if GOV not in sys.path:
    sys.path.insert(0, GOV)

EVID = "docs/evidence/gates/%s/20260101T000000Z-%s-abcdef0/evidence.json"
TX = "tx-%s-aaaaaaaaaaaa"


def sha256_lf(path):
    import hashlib
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read().replace(b"\r\n", b"\n")).hexdigest()


class Base(unittest.TestCase):
    """封印态基座：一个已验收的 F001（带内容摘要 + 审查记录 + 白名单为空）。"""

    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="gmgf-g021-")
        self.addCleanup(shutil.rmtree, self.tmp, True)
        spec = importlib.util.spec_from_file_location("cg_g021", CHECKER)
        self.cg = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.cg)
        self.ah = self.cg._load_acceptance_history()
        os.makedirs(os.path.join(self.tmp, "docs", "features"))
        self.write("docs/features/F001.json", {"id": "F001", "allowed_paths": ["tools/**"],
                                               "acceptance_criteria": ["gate.sh all 通过"]})
        self.write("docs/feature-list.json", {"meta": {"total_features": 1}, "features": [{
            "id": "F001", "status": "done", "base_commit": "a" * 40,
            "depends_on": [], "completed_at": "2026-01-01T00:00:00Z",
            "frozen_baseline": {"gov": 1}}]})
        self.write("docs/progress.md", "# progress\n")
        self.evidence({"feature": "F001", "candidate_content_digest": "d" * 64,
                       "commands": [{"cmd": "gate.sh all", "rc": 0}]})
        self.write("docs/evidence/reviews/F001.json", {"verdict": "pass"})
        self.write_whitelist({})
        self.history([self.revision("F001")])
        self.git("init", "-q")
        self.git("config", "user.email", "g021@example.invalid")
        self.git("config", "user.name", "G-021 fixture")
        self.commit("fixture: 验收历史")
        self.baseline()
        self.seal_to(self.rev("HEAD"), "fixture: 封印")

    # ------------------------------------------------------------------ helpers
    def write(self, rel, obj):
        full = os.path.join(self.tmp, rel)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8", newline="") as fh:
            json.dump(obj, fh, ensure_ascii=False, indent=2, sort_keys=True)
            fh.write("\n")

    def read(self, rel):
        with open(os.path.join(self.tmp, rel), "r", encoding="utf-8") as fh:
            return json.load(fh)

    def git(self, *args, **kw):
        return subprocess.run(["git"] + list(args), cwd=self.tmp, capture_output=True,
                              text=True, check=kw.get("check", True))

    def rev(self, ref):
        return self.git("rev-parse", ref).stdout.strip()

    def commit(self, msg):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", msg)
        return self.rev("HEAD")

    def evidence(self, doc, fid="F001"):
        self.write(EVID % (fid, fid.lower()), doc)
        return EVID % (fid, fid.lower())

    def write_whitelist(self, entries):
        self.write("tools/governance/legacy-revisions.json",
                   {"schema": "gmgf/legacy-revisions/1", "revisions": entries})

    def revision(self, fid="F001", with_digest=True, evidence=None):
        ev = evidence or (EVID % (fid, fid.lower()))
        rel = {"feature": fid, "tx_id": TX % fid, "evidence": ev,
               "review": "docs/evidence/reviews/%s.json" % fid,
               "candidate_content_digest": "d" * 64}
        if with_digest:
            rel["evidence_sha256"] = sha256_lf(os.path.join(self.tmp, ev))
        return rel

    def history(self, revisions):
        self.write("docs/evidence/accept-history.json", {"schema": "gmgf/accept-history/1",
                                                         "revisions": revisions})

    def baseline(self, by="g021-fixture", reason="fixture baseline", grant_reseal=True):
        """重跑 baseline。

        v13 起「清根重封印」一律需要点名本次重锚的 Owner 记录，因此 fixture 默认在
        baseline 之后补一条（grant_reseal=False 用于专门测「缺授权」的用例）。
        """
        root = None
        try:
            _t0 = self.read("tools/governance/trusted.json")
            root = _t0.get("trusted_governance_commit") or _t0.get("reseal_of")
        except (IOError, OSError, ValueError):
            root = None
        args = types.SimpleNamespace(authorized_by=by, reason=reason)
        rep = {"verdict": "ok", "reasons": [], "warnings": []}
        rc = self.cg.cmd_baseline(self.tmp, args, rep)
        self.assertEqual(rc, 0, rep)
        if grant_reseal and root:
            t = self.read("tools/governance/trusted.json")
            doc = {"authorized_by": "Project Owner", "reason": "fixture: 重封印授权",
                   "files": [], "reseal_from": root,
                   "manifest_sha256": t.get("manifest_sha256")}
            with open(os.path.join(self.tmp, "docs/evidence/guard/governance-changes.jsonl"),
                      "a", encoding="utf-8", newline="") as fh:
                fh.write(json.dumps(doc, ensure_ascii=False) + "\n")
        return self.commit("baseline：重建受保护清单")

    def retrust(self, msg="重新封印（测试直写 trusted）"):
        c = self.commit(msg)
        self.write("tools/governance/trusted.json",
                   {"sealed": True, "trusted_governance_commit": c})
        return self.commit(msg + " → trusted")

    def seal_to(self, commit, msg):
        t = self.read("tools/governance/trusted.json")
        t["sealed"] = True
        t["trusted_governance_commit"] = commit
        self.write("tools/governance/trusted.json", t)
        return self.commit(msg)

    def reseal(self, msg="fixture: 重新封印"):
        c = self.commit(msg)
        return self.seal_to(c, msg + "（trusted）")

    def seal(self, drop=None, by="g021-test"):
        args = types.SimpleNamespace(by=by, drop=drop)
        report = {"verdict": "ok", "reasons": [], "warnings": []}
        rc = self.cg.cmd_seal(self.tmp, args, report)
        return rc, report

    def evaluate(self):
        self.ah.clear_cache()
        return self.ah.evaluate(self.tmp, use_cache=False)

    # ------------------------------------------------------------------ audit
    def audit(self, install=True):
        """在临时仓里跑真实 audit（工具复制进 tmp，判据与正式仓同一份源码）。"""
        if install:
            tg = os.path.join(self.tmp, "tools", "governance")
            os.makedirs(tg, exist_ok=True)
            for name in ("acceptance_history.py", "check_guard.py", "policy.json"):
                src = os.path.join(GOV, name)
                if os.path.exists(src):
                    shutil.copy2(src, os.path.join(tg, name))
            shutil.copy2(os.path.join(REPO, "tools", "feature_status.py"),
                         os.path.join(self.tmp, "tools", "feature_status.py"))
        env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
        p = subprocess.run([sys.executable, "-B",
                            os.path.join(self.tmp, "tools", "feature_status.py"), "audit"],
                           capture_output=True, text=True, env=env)
        return p.returncode, (p.stdout + p.stderr)


class AuditFailClosedTest(Base):
    """G-021-A：判据缺失/报码时 audit 必须失败（不得只打印一行再 AUDIT OK）。"""

    def test_baseline_audit_ok(self):
        rc, out = self.audit()
        self.assertEqual(rc, 0, out)
        self.assertIn("AUDIT OK", out)

    def test_audit_fails_when_module_missing(self):
        self.audit()  # 先装工具
        os.remove(os.path.join(self.tmp, "tools", "governance", "acceptance_history.py"))
        rc, out = self.audit(install=False)
        self.assertNotEqual(rc, 0, out)
        self.assertIn("fail-closed", out)

    def test_unknown_code_is_hard(self):
        self.assertEqual(self.ah.classify("SOME_FUTURE_CODE"), "hard")
        self.assertEqual(self.ah.classify(self.ah.HISTORY_UNKNOWN), "hard")
        self.assertEqual(self.ah.classify(self.ah.UNSEALED_REVISION), "warn")

    def test_audit_fails_on_head_evidence_drift(self):
        doc = self.read(EVID % ("F001", "f001"))
        doc["tampered"] = True
        self.write(EVID % ("F001", "f001"), doc)   # 工作区改内容并提交 → HEAD 漂移
        self.commit("tamper evidence")
        res = self.evaluate()
        self.assertIn(self.ah.EVIDENCE_HEAD_DRIFT, set(res["codes"].values()))
        rc, out = self.audit()
        self.assertNotEqual(rc, 0, out)


class SealLineageTest(Base):
    """G-021-B：新封印必须继承旧可信根，不得删 revision、不得同步改写摘要。"""

    def test_orphan_history_cannot_be_sealed(self):
        # 另起一条无父提交的血统（模拟「换一个起点重新封印」）
        self.git("checkout", "-q", "--orphan", "side")
        self.commit("side: 孤儿提交")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_LINEAGE_BROKEN", " ".join(rep["reasons"]))

    def test_drop_without_flag_rejected(self):
        self.history([])
        self.commit("删除 revision")
        self.baseline()
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        _why = " ".join(rep["reasons"])
        self.assertTrue(any(c in _why for c in ("SEAL_REVISION_DROP", "SEAL_LINEAGE_BROKEN",
                                                "SEAL_WHITELIST_DROP")), rep)

    def test_drop_without_revocation_record_rejected(self):
        self.history([])
        self.commit("删除 revision（声称已授权）")
        self.baseline()
        rc, rep = self.seal(drop=[TX % "F001"])
        self.assertEqual(rc, 9, rep)
        joined = " ".join(rep["reasons"])
        self.assertIn("SEAL_REVISION_DROP", joined)
        self.assertIn("无独立撤销授权", joined)

    def test_drop_with_authorized_record_allowed(self):
        self.history([])
        os.makedirs(os.path.join(self.tmp, "docs", "evidence", "guard"), exist_ok=True)
        with open(os.path.join(self.tmp, "docs", "evidence", "guard", "revocations.jsonl"),
                  "w", encoding="utf-8", newline="") as fh:
            fh.write(json.dumps({"tx_id": TX % "F001", "authorized_by": "Project Owner",
                                 "reason": "G-021 测试：独立授权撤销"}, ensure_ascii=False) + "\n")
        self.commit("删除 revision + 授权记录")
        self.baseline()
        rc, rep = self.seal(drop=[TX % "F001"])
        self.assertEqual(rc, 0, rep)

    def test_laundering_evidence_and_whitelist_rejected(self):
        """核心攻击：改证据内容 + 同步改白名单摘要 + baseline + seal。"""
        doc = self.read(EVID % ("F001", "f001"))
        doc["all_exit"] = 0
        doc["tampered_marker"] = "launder"
        self.write(EVID % ("F001", "f001"), doc)
        new_sha = sha256_lf(os.path.join(self.tmp, EVID % ("F001", "f001")))
        rev = self.revision("F001", with_digest=True)
        rev["evidence_sha256"] = new_sha
        self.history([rev])
        self.write_whitelist({"revisions": [{"tx_id": TX % "F001", "feature": "F001",
                                             "evidence_sha256": new_sha}]}["revisions"])
        self.commit("篡改证据 + 同步摘要")
        self.baseline(by="attacker", reason="resync")
        rc, rep2 = self.seal()
        self.assertEqual(rc, 9, rep2)
        self.assertIn("SEAL_DIGEST_REWRITE", " ".join(rep2["reasons"]))

    def test_legitimate_new_revision_allowed(self):
        self.write("docs/features/F002.json", {"id": "F002", "allowed_paths": ["tools/**"]})
        self.evidence({"feature": "F002", "candidate_content_digest": "e" * 64,
                       "commands": [{"cmd": "gate.sh all", "rc": 0}]}, fid="F002")
        self.write("docs/evidence/reviews/F002.json", {"verdict": "pass"})
        rev2 = self.revision("F002")
        self.history([self.revision("F001"), rev2])
        self.commit("新增 F002 revision")
        self.baseline(by="g021", reason="新增验收")
        rc, rep2 = self.seal()
        self.assertEqual(rc, 0, rep2)
        self.assertIn("F002", self.evaluate()["features"])


class HistoryIntegrityTest(Base):
    """G-021-C：删整份历史、封印后新增、封印后改证据、缺文件，都不得静默成功。"""

    def test_whole_history_deleted_is_detected(self):
        os.remove(os.path.join(self.tmp, "docs", "evidence", "accept-history.json"))
        self.commit("删除整份 accept-history.json")
        res = self.evaluate()
        self.assertIn(self.ah.HISTORY_FILE_VANISHED, set(res["codes"].values()))
        self.assertIn(self.ah.HISTORY_FILE_VANISHED, res["hard_codes"])

    def test_unsealed_revision_is_visible_but_not_effective(self):
        self.write("docs/features/F002.json", {"id": "F002", "allowed_paths": ["tools/**"]})
        self.evidence({"feature": "F002", "candidate_content_digest": "e" * 64,
                       "commands": [{"cmd": "gate.sh all", "rc": 0}]}, fid="F002")
        self.write("docs/evidence/reviews/F002.json", {"verdict": "pass"})
        self.history([self.revision("F001"), self.revision("F002")])
        self.commit("新增 revision 但未重封印")
        res = self.evaluate()
        self.assertIn(TX % "F002", res["unsealed"])
        self.assertIn(self.ah.UNSEALED_REVISION, res["warn_codes"])
        self.assertFalse(self.ah.accepted_now(res, "F002"))
        self.assertTrue(self.ah.accepted_now(res, "F001"))

    def test_head_evidence_drift_detected(self):
        doc = self.read(EVID % ("F001", "f001"))
        doc["commands"] = [{"cmd": "gate.sh all", "rc": 0}, {"cmd": "extra", "rc": 0}]
        self.write(EVID % ("F001", "f001"), doc)
        self.commit("改证据内容但不改摘要")
        res = self.evaluate()
        self.assertIn(self.ah.EVIDENCE_HEAD_DRIFT, res["hard_codes"])

    def test_missing_trusted_is_not_success(self):
        os.remove(os.path.join(self.tmp, "tools", "governance", "trusted.json"))
        res = self.evaluate()
        self.assertIn(self.ah.HISTORY_UNKNOWN, res["hard_codes"])
        rc, out = self.audit()
        self.assertNotEqual(rc, 0, out)

    def test_legacy_without_digest_still_accepted(self):
        rev = self.revision("F001", with_digest=False)
        self.history([rev])
        self.write_whitelist([{"tx_id": TX % "F001", "feature": "F001",
                               "evidence_sha256": sha256_lf(os.path.join(self.tmp, EVID % ("F001", "f001")))}])
        self.commit("legacy 记录（无摘要）+ 白名单")
        self.seal_to(self.rev("HEAD"), "重新封印 legacy")
        res = self.evaluate()
        self.assertTrue(self.ah.accepted_now(res, "F001"), res["codes"])
        self.assertEqual(res["hard_codes"], [])


class ShapeGateLoadBearingTest(Base):
    """G-021-D：证据形状判据必须是负向用例真正拒绝的原因（把判据换成恒 True 会翻转结论）。"""

    def test_fake_path_rejected_by_shape_gate(self):
        self.write("docs/evidence/fake.json", {"feature": "F001", "candidate_content_digest": "d" * 64,
                                               "commands": [{"cmd": "x", "rc": 0}]})
        self.history([self.revision("F001", evidence="docs/evidence/fake.json")])
        self.retrust("形状不合格的证据路径")
        res = self.evaluate()
        self.assertFalse(self.ah.accepted_now(res, "F001"))

    def test_shape_gate_mutation_flips_verdict(self):
        self.write("docs/evidence/fake.json", {"feature": "F001", "candidate_content_digest": "d" * 64,
                                               "commands": [{"cmd": "x", "rc": 0}]})
        self.history([self.revision("F001", evidence="docs/evidence/fake.json")])
        self.retrust("形状不合格的证据路径")
        self.assertFalse(self.ah.accepted_now(self.evaluate(), "F001"))
        original = self.ah.evidence_shape_ok
        try:
            self.ah.evidence_shape_ok = lambda fid, rel: True
            self.ah.clear_cache()
            flipped = self.ah.accepted_now(self.ah.evaluate(self.tmp, use_cache=False), "F001")
        finally:
            self.ah.evidence_shape_ok = original
            self.ah.clear_cache()
        # 恒 True 后，本来被形状拦住的记录会「通过」——证明形状判据是唯一的拦截点。
        self.assertTrue(flipped, "形状判据不是拦截点：换成恒 True 后结论没翻转，说明拦住它的是别的判据")

    def test_valid_path_passes(self):
        self.assertTrue(self.ah.accepted_now(self.evaluate(), "F001"))


if __name__ == "__main__":
    unittest.main(verbosity=2)

class ReviewerS1RegressionTest(Base):
    """独立审查 S1 的回归：锚点倒推 + 清空历史、以及 check-paths 的 fail-open 门。"""

    def test_anchor_rewind_and_history_wipe_rejected(self):
        """S1-1：把 trusted 的根倒推到一个早期提交，再清空历史，seal 必须拒绝。

        这条攻击的要点是「锚点本身不可信」：只比对锚点范围的历史等于让攻击者选考卷。
        生产代码改为与锚点无关的**历史并集**单调性（`_rev_union`）后，无论根被指到
        哪个提交，历史里出现过的 revision 都不能凭空消失。
        """
        early = self.git("rev-list", "--max-parents=0", "HEAD").stdout.split()[0]
        doc = self.read("tools/governance/trusted.json")
        doc["trusted_governance_commit"] = early     # 倒推锚点
        doc.pop("sealed_at", None)                   # 且不带 sealed_at
        self.write("tools/governance/trusted.json", doc)
        self.history([])                             # 清空全部 revision
        self.commit("倒推锚点 + 清空历史")
        self.baseline()
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        _why = " ".join(rep["reasons"])
        self.assertTrue("SEAL_REVISION_DROP" in _why or "SEAL_ROOT_ROLLBACK" in _why
                        or "SEAL_LINEAGE_BROKEN" in _why, rep)

    def test_check_paths_gate_fails_closed_without_history(self):
        """S1-2：已封印仓库在判据模块不可用时，历史门必须失败而不是放行。

        原实现用 `trusted.json["sealed"]` 兜底，而生产代码从不写该字段——等于一个只有
        测试夹具使用的开关；清空 trusted 后门就消失。这里把判据求值模拟成「不可用」，
        门必须仍然设着（`history_gate` 是 check-paths 实际调用的那个函数）。
        """
        rc_ok, info_ok = self.cg.history_gate(self.tmp)
        self.assertEqual(rc_ok, 0, info_ok)
        orig = self.cg.acceptance_eval
        self.cg.acceptance_eval = lambda repo: (None, None)
        try:
            rc_bad, info_bad = self.cg.history_gate(self.tmp)
        finally:
            self.cg.acceptance_eval = orig
        self.assertEqual(rc_bad, 2, info_bad)
        joined = " ".join(info_bad.get("reasons") or [])
        self.assertIn("fail-closed", joined)
        self.assertIn("acceptance_history", joined)

    def test_union_window_cannot_drop_founding_revisions(self):
        """窗口不是防线：把窗口压到 1，创始人版本仍必须被读到。

        `--max-count` 只数「改过该文件的提交」，攻击者可以反复重写这个文件把创始版本
        挤出窗口。并集里无条件并入「最早那一版」后，窗口只影响速度，不影响可见性。
        """
        for i in range(3):
            self.write("docs/evidence/accept-history.json",
                       {"schema": "gmgf/accept-history/1", "revisions": [],
                        "note": "rewrite-%d" % i})
            self.commit("rewrite-%d" % i)
        found, union, _variants = self.cg._rev_union(
            self.tmp, "docs/evidence/accept-history.json", limit=1)
        self.assertTrue(found)
        self.assertIn(self.revision("F001")["tx_id"], union)   # setUp 里那条 revision 仍可见

    def test_work_root_out_of_history_rejected(self):
        """S1-1 附加面：工作区 trusted 的根若不在历史里（手写假根），必须拒绝。"""
        fake = self.git("rev-list", "--max-parents=0", "HEAD").stdout.split()[0]
        doc = self.read("tools/governance/trusted.json")
        doc["trusted_governance_commit"] = fake
        self.write("tools/governance/trusted.json", doc)
        # 故意不提交：历史里最近的封印根仍是原根，工作区却被改成假根 → 两者不一致
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_ROOT_TAMPERED", " ".join(rep["reasons"]))

    def test_whitelist_entry_drop_needs_authorization(self):
        """白名单条目被删：无撤销记录 → 9；有独立授权（revision 与白名单同步撤）→ 0。"""
        legacy = dict(self.revision("F001"))
        legacy["tx_id"] = "tx-legacy-1"
        legacy.pop("evidence_sha256", None)
        self.write_whitelist([{"tx_id": "tx-legacy-1", "feature": "F001",
                               "evidence": legacy["evidence"]}])
        self.history([self.revision("F001"), legacy])
        self.commit("seed legacy without digest")
        self.baseline()
        rc0, rep0 = self.seal()
        self.assertEqual(rc0, 0, rep0)

        # 1) 只删白名单条目、不动 revision → 无授权 → 必须拦
        self.write_whitelist([])
        self.commit("drop whitelist entry only")
        self.baseline()
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)

        # 2) 走授权通道：revision 与白名单条目一起撤，revocations.jsonl 逐条授权 → 允许
        self.write_whitelist([])
        self.history([self.revision("F001")])
        _rev = os.path.join(self.tmp, "docs/evidence/guard/revocations.jsonl")
        os.makedirs(os.path.dirname(_rev), exist_ok=True)
        with open(_rev, "w", encoding="utf-8", newline="") as _fh:
            _fh.write(json.dumps({"tx_id": "tx-legacy-1",
                                  "authorized_by": "Project Owner",
                                  "reason": "EL-013 授权撤销"}, ensure_ascii=False) + "\n")
        self.commit("authorized revocation")
        self.baseline()
        rc2, rep2 = self.seal(drop=["tx-legacy-1"])
        self.assertEqual(rc2, 0, rep2)


class D2InitializationTest(Base):
    """EL-013 D2：首次初始化 vs 伪造首次初始化，一律按 Git 历史判定。"""

    def _blank_repo(self):
        """复制当前夹具的**文件**，但丢掉全部 Git 历史与可信封印 → 真正的首次初始化。"""
        dst = tempfile.mkdtemp(prefix="gmgf-d2-first-")
        self.addCleanup(shutil.rmtree, dst, True)
        for name in os.listdir(self.tmp):
            if name == ".git":
                continue
            src = os.path.join(self.tmp, name)
            tgt = os.path.join(dst, name)
            if os.path.isdir(src):
                shutil.copytree(src, tgt)
            else:
                shutil.copy2(src, tgt)
        for rel in ("tools/governance/trusted.json",):
            p = os.path.join(dst, rel.replace("/", os.sep))
            if os.path.exists(p):
                os.remove(p)
        self._git_in(dst, "init", "-q")
        self._git_in(dst, "config", "user.email", "d2@example.invalid")
        self._git_in(dst, "config", "user.name", "D2 fixture")
        self._git_in(dst, "add", "-A")
        self._git_in(dst, "commit", "-q", "-m", "first")
        return dst

    def _git_in(self, repo, *args, **kw):
        return subprocess.run(["git"] + list(args), cwd=repo, capture_output=True,
                              text=True, check=kw.get("check", True))

    def _seal_in(self, repo, drop=None):
        args = types.SimpleNamespace(by="d2", drop=drop)
        rep = {"verdict": "ok", "reasons": [], "warnings": []}
        rc = self.cg.cmd_seal(repo, args, rep)
        return rc, rep

    def _baseline_in(self, repo):
        args = types.SimpleNamespace(authorized_by="d2", reason="d2 baseline")
        rep = {"verdict": "ok", "reasons": [], "warnings": []}
        rc = self.cg.cmd_baseline(repo, args, rep)
        self.assertEqual(rc, 0, rep)
        self._git_in(repo, "add", "-A")
        self._git_in(repo, "commit", "-q", "-m", "baseline")

    # 1. 真正空白仓库首次 seal 必须成功
    def test_true_first_init_seal_succeeds(self):
        repo = self._blank_repo()
        self._baseline_in(repo)
        rc, rep = self._seal_in(repo)
        self.assertEqual(rc, 0, rep)

    # 2. 已有 revision 后删除历史再 seal → 必须失败
    def test_history_wiped_after_revisions_rejected(self):
        self.history([])
        self.commit("wipe history")
        self.baseline()
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_REVISION_DROP", " ".join(rep["reasons"]))

    # 3. 已有可信根后清空 trusted 再 seal → 必须失败
    def test_trusted_root_cleared_after_seal_rejected(self):
        doc = self.read("tools/governance/trusted.json")
        doc["trusted_governance_commit"] = ""
        doc.pop("previous_root", None)
        self.write("tools/governance/trusted.json", doc)
        self.commit("clear root")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_LINEAGE_BROKEN", " ".join(rep["reasons"]))

    # 4. 改 trusted 指向早期提交 + 清空历史 → 必须失败
    def test_root_rewound_with_history_wiped_rejected(self):
        first = self.git("rev-list", "--max-parents=0", "HEAD").stdout.split()[0]
        doc = self.read("tools/governance/trusted.json")
        doc["trusted_governance_commit"] = first
        doc.pop("sealed_at", None)
        self.write("tools/governance/trusted.json", doc)
        self.history([])
        self.commit("rewind + wipe")
        self.baseline()
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)

    def _shallow(self, src=None):
        src = src or self.tmp
        dst = tempfile.mkdtemp(prefix="gmgf-d2-shallow-")
        self.addCleanup(shutil.rmtree, dst, True)
        os.rmdir(dst)
        self.git("clone", "-q", "--depth=1", "--no-local", src, dst)
        return dst

    # 5. 浅克隆中 seal 必须失败
    def test_shallow_clone_seal_rejected(self):
        repo = self._shallow()
        ok, _ = self.cg._is_shallow(repo), None
        self.assertTrue(ok)
        rc, rep = self._seal_in(repo)
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_SHALLOW_HISTORY", " ".join(rep["reasons"]))

    # 6. 浅克隆中 verify 不得报告 sealed
    def test_shallow_clone_verify_not_sealed(self):
        repo = self._shallow()
        args = types.SimpleNamespace(require_sealed=True, json=True, allow_live_spec=False)
        rep = {"verdict": "ok", "reasons": [], "warnings": []}
        rc = self.cg.cmd_verify(repo, args, rep)
        self.assertNotEqual(rc, 0, rep)
        self.assertNotEqual(rep.get("trusted_state"), "sealed", rep)

    # 7. 正常升级并重新 seal 必须成功
    def test_legit_upgrade_reseal_succeeds(self):
        hist = self.read("docs/evidence/accept-history.json")
        extra = dict(hist["revisions"][0])
        extra["tx_id"] = "tx-F001-bbbbbbbbbbbb"
        extra["candidate_content_digest"] = "e" * 64
        hist["revisions"] = hist["revisions"] + [extra]
        self.history(hist["revisions"])
        self.commit("legit new revision")
        self.baseline()
        rc, rep = self.seal()
        self.assertEqual(rc, 0, rep)


class ReviewerRound2RegressionTest(Base):
    """EL-013 独立复审（第二轮，对象 `80d2d7f`）9 条 finding 的回归。"""

    def _raw(self, rel, text):
        full = os.path.join(self.tmp, rel)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8", newline="") as fh:
            fh.write(text)

    # F1：同一个 tx 在历史里被写出过两种摘要（无论当前值是什么、锚点指哪）→ 必须拒绝
    def test_digest_laundering_across_history_rejected(self):
        rev = dict(self.revision("F001"))
        rev["evidence_sha256"] = "1" * 64
        self.history([rev])
        self.commit("original digest")
        laundered = dict(rev)
        laundered["evidence_sha256"] = "a" * 64
        self.history([laundered])
        self.commit("laundered digest")
        self.baseline()
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_DIGEST_REWRITE", " ".join(rep["reasons"]))

    # F2：受保护代码被改后 baseline+seal 不能自签洗白；必须有独立治理变更授权
    def test_protected_code_change_needs_authorization(self):
        target = "tools/governance/acceptance_history.py"
        with open(os.path.join(self.tmp, target), "a", encoding="utf-8", newline="") as fh:
            fh.write("\n# backdoor marker\n")
        self.commit("inject backdoor")
        self.baseline()
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_PROTECTED_REANCHOR", " ".join(rep["reasons"]))
        # 补齐授权后允许（授权是 Owner 的动作，不是实现者的）
        import hashlib
        blob = subprocess.run(["git", "show", "HEAD:%s" % target], cwd=self.tmp,
                              capture_output=True)
        self._raw("docs/evidence/guard/governance-changes.jsonl",
                  json.dumps({"authorized_by": "Project Owner",
                              "reason": "目标 Feature 变更",
                              "files": [{"path": target,
                                         "sha256": hashlib.sha256(blob.stdout).hexdigest()}]},
                             ensure_ascii=False) + "\n")
        self.commit("authorize governance change")
        self.baseline()
        rc2, rep2 = self.seal()
        self.assertEqual(rc2, 0, rep2)

    # F5：seal 与 audit 不能各说各话——封印后 audit 会红的状态不许 seal
    def test_seal_refuses_state_that_audit_would_fail(self):
        rev = dict(self.revision("F001"))
        rev["tx_id"] = "tx-F001-cccccccccccc"
        rev["evidence"] = "docs/evidence/gates/F001/20260101T000000Z-x/evidence.json"
        self.history([self.revision("F001"), rev])
        self.commit("digest without evidence file")
        self.baseline()
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        _why = " ".join(rep["reasons"])
        self.assertTrue("EVIDENCE_DIGEST_MISSING" in _why or "EVIDENCE_DIGEST_MISMATCH" in _why, rep)

    # F7：撤销文件坏行必须 fail-closed，不能被静默吞掉
    def test_revocations_bad_line_fails_closed(self):
        legacy = dict(self.revision("F001"))
        legacy["tx_id"] = "tx-legacy-2"
        legacy.pop("evidence_sha256", None)
        self.write_whitelist([{"tx_id": "tx-legacy-2", "feature": "F001",
                               "evidence": legacy["evidence"]}])
        self.history([self.revision("F001"), legacy])
        self.commit("seed legacy")
        self.baseline()
        rc0, rep0 = self.seal()
        self.assertEqual(rc0, 0, rep0)
        self.write_whitelist([])
        self.history([self.revision("F001")])
        self._raw("docs/evidence/guard/revocations.jsonl",
                  "not-a-json-line\n" + json.dumps(
                      {"tx_id": "tx-legacy-2", "authorized_by": "Project Owner",
                       "reason": "授权撤销"}, ensure_ascii=False) + "\n")
        self.commit("bad revocations line")
        self.baseline()
        rc, rep = self.seal(drop=["tx-legacy-2"])
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_REVOCATIONS_INVALID", " ".join(rep["reasons"]))

    # F4：baseline 之后的「重封印窗口」不应把 check-paths 打成 rc=2
    def test_reseal_window_does_not_break_check_paths(self):
        self.baseline()
        rc, info = self.cg.history_gate(self.tmp)
        self.assertEqual(rc, 0, info)
        self.assertTrue(info.get("reseal_in_progress"), info)

    # 复审 V3：把可信根退回更早提交（历史与证据都不动）也必须拒绝——封印只能前进
    def test_root_rollback_to_earlier_commit_rejected(self):
        import subprocess as _sp
        first = _sp.run(["git", "rev-list", "--max-parents=0", "HEAD"], cwd=self.tmp,
                        capture_output=True, text=True).stdout.split()[0]
        td = os.path.join(self.tmp, "tools/governance/trusted.json")
        doc = json.load(open(td, encoding="utf-8"))
        doc["trusted_governance_commit"] = first
        doc["previous_root"] = ""
        json.dump(doc, open(td, "w", encoding="utf-8", newline=""), ensure_ascii=False,
                  indent=2, sort_keys=True)
        self.commit("rewind trusted root")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_ROOT_ROLLBACK", " ".join(rep["reasons"]))


class ReviewerRound3RegressionTest(Base):
    """独立复审 v9 的回归：G1 保护面全类型、G2 重封印态来源、G3 audit HEAD 侧硬码、G5 drop 空转。

    复审实测：受保护文档（.md）、CI 工作流（.yml）、GDScript 测试载体（gdscript_protocol）
    改动后可 baseline+seal 洗白；手改 trusted 清空根（保留 previous_root）可把封印重锚到
    攻击者提交；audit 对 HEAD 侧删白名单条目、清单/trusted 不一致返回 0；`--drop` 无实际
    移除时仍 rc=0。四条都必须闭环，且负向失败只能由目标判据造成。
    """

    PROT_DOC = "docs/02-standards/ENGINEERING_STANDARD.md"
    PROT_WF = ".github/workflows/gate.yml"
    PROT_GD = "tests/compatibility/compat_runner.gd"

    def setUp(self):
        super().setUp()
        self._text(self.PROT_DOC, "# 工程标准\n\n基线正文。\n")
        self._text(self.PROT_WF, "name: gate\non: [push]\njobs: {}\n")
        self._text(self.PROT_GD, "extends Node\n")
        # 先重建清单再封印：protected 只登记「清单生成时存在」的文件，
        # 否则这三条根本不在保护面内，用例会测不到目标判据。
        self.commit("fixture: 新增受保护文档/工作流/GD")
        self.baseline()
        self.seal_to(self.rev("HEAD"), "fixture: 受保护文档/工作流/GD 基线")

    # ------------------------------------------------------------- helpers
    def _text(self, rel, body):
        p = os.path.join(self.tmp, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w", encoding="utf-8", newline="") as fh:
            fh.write(body)

    def _append(self, rel, extra):
        with open(os.path.join(self.tmp, rel), "a", encoding="utf-8", newline="") as fh:
            fh.write(extra)

    def _authorize(self, files, by="Project Owner", reason="治理文档同步修订"):
        doc = {"authorized_by": by, "reason": reason,
               "files": [{"path": r, "sha256": sha256_lf(os.path.join(self.tmp, r))}
                         for r in files]}
        p = os.path.join(self.tmp, "docs/evidence/guard/governance-changes.jsonl")
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "a", encoding="utf-8", newline="") as fh:
            fh.write(json.dumps(doc, ensure_ascii=False) + "\n")

    def _authorize_reseal(self, root):
        doc = {"authorized_by": "Project Owner", "reason": "probe: 重封印",
               "files": [], "reseal_from": root,
               "manifest_sha256":
                   self.read("tools/governance/trusted.json")["manifest_sha256"]}
        p = os.path.join(self.tmp, "docs/evidence/guard/governance-changes.jsonl")
        with open(p, "a", encoding="utf-8", newline="") as fh:
            fh.write(json.dumps(doc, ensure_ascii=False) + "\n")

    # ------------------------------------------------------------- G1
    def test_protected_document_change_needs_authorization(self):
        """G1：受保护 .md 被改后 baseline+seal 必须被拒；按内容授权后才允许。"""
        self._append(self.PROT_DOC, "attacker: weaken the standard\n")
        self.commit("weaken protected doc")
        self.baseline()
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_PROTECTED_REANCHOR", " ".join(rep["reasons"]))

        self._authorize([self.PROT_DOC])
        self.commit("治理变更授权（按内容）")
        self.baseline()
        rc2, rep2 = self.seal()
        self.assertEqual(rc2, 0, rep2)
        rc_a, _ = self.audit()
        self.assertEqual(rc_a, 0)

    def test_protected_workflow_and_gdscript_change_rejected(self):
        """G1：CI 工作流与 gdscript_protocol 条目同样在保护面内。"""
        for rel in (self.PROT_WF, self.PROT_GD):
            self._append(rel, "# attacker edit\n")
            self.commit("edit %s" % rel)
            self.baseline()
            rc, rep = self.seal()
            self.assertEqual(rc, 9, (rel, rep))
            self.assertIn("SEAL_PROTECTED_REANCHOR", " ".join(rep["reasons"]))

    # ------------------------------------------------------------- G2
    def test_hand_cleared_root_rejected(self):
        """G2：手改 trusted 清空封印根（保留 previous_root）→ 9，不得重锚到攻击者提交。"""
        doc = self.read("tools/governance/trusted.json")
        doc["trusted_governance_commit"] = ""
        doc.pop("reseal_of", None)          # 手改：没有 baseline 状态机写下的重封印标记
        self.write("tools/governance/trusted.json", doc)
        self.commit("清空封印根（手改）")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_LINEAGE_BROKEN", " ".join(rep["reasons"]))
        self.assertNotIn("GUARD seal OK", " ".join(rep["reasons"]))

    # ------------------------------------------------------------- G3
    def test_audit_red_on_head_whitelist_drop(self):
        """G3/F8：HEAD 侧删白名单条目 → audit 必须非零（不再只由 seal/verify 兜）。"""
        legacy = dict(self.revision("F001"))
        legacy["tx_id"] = "tx-legacy-1"
        legacy.pop("evidence_sha256", None)
        self.write_whitelist([{"tx_id": "tx-legacy-1", "feature": "F001",
                               "evidence": legacy["evidence"]}])
        self.history([self.revision("F001"), legacy])
        self.commit("seed legacy whitelist")
        self.baseline()
        rc0, rep0 = self.seal()
        self.assertEqual(rc0, 0, rep0)

        self.write_whitelist([])
        self.commit("drop whitelist entry at HEAD")
        rc, out = self.audit()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("WHITELIST_HEAD_DRIFT", out)

    def test_audit_red_on_manifest_mismatch(self):
        """G3：清单被改而 trusted.manifest_sha256 未同步 → audit 必须非零。"""
        man = self.read("tools/governance/guard_manifest.json")
        man["rule_version"] = "9.9.9-attacker"
        self.write("tools/governance/guard_manifest.json", man)
        self.commit("tamper manifest")
        rc, out = self.audit()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("MANIFEST_MISMATCH", out)

    # ------------------------------------------------------------- G5
    def test_drop_without_effect_rejected(self):
        """G5：`--drop` 声明撤销但实际没移除任何东西 → 9，不得只改署名。"""
        rc, rep = self.seal(drop=["tx-does-not-exist"])
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_DROP_NOOP", " ".join(rep["reasons"]))


class ReviewerRound4RegressionTest(ReviewerRound3RegressionTest):
    """第四轮独立复审回归：保护面单调、归因、措辞、重封印提示。

    复审实测（对象 e614bef）：seal 只用**旧清单**的条目比对内容，从不校验新清单是否
    缩减了保护面。两跳零授权即可洗白：① 从 protected 删掉某条目并同步
    trusted.manifest_sha256 → seal 0；② 再改该文件 → baseline+seal 0，后门被清单收录。
    另外：未封印仓把「无法核对历史」误报成「授权面自我扩权」；「文件数 4→4」措辞仍在；
    重封印路径没有任何提示。
    """

    TRUSTED = "tools/governance/trusted.json"
    MANIFEST = "tools/governance/guard_manifest.json"

    # ------------------------------------------------------------- helpers
    def _man(self):
        return self.read(self.MANIFEST)

    def _write_man(self, doc):
        self.write(self.MANIFEST, doc)

    def _canon_sha(self, doc):
        import hashlib
        return hashlib.sha256(json.dumps(doc, ensure_ascii=False, indent=2,
                                         sort_keys=True).encode("utf-8")).hexdigest()

    def _sync_trusted(self):
        t = self.read(self.TRUSTED)
        t["manifest_sha256"] = self._canon_sha(self._man())
        self.write(self.TRUSTED, t)

    def _shrink(self, path):
        man = self._man()
        man["protected"] = [e for e in man["protected"] if e.get("path") != path]
        self._write_man(man)
        self._sync_trusted()

    def _authorize_shrink(self, removed, manifest_content=True):
        doc = {"authorized_by": "Project Owner", "reason": "probe: 收缩保护面",
               "files": ([{"path": self.MANIFEST,
                           "sha256": sha256_lf(os.path.join(self.tmp, self.MANIFEST))}]
                         if manifest_content else []),
               "removed": removed}
        p = os.path.join(self.tmp, "docs/evidence/guard/governance-changes.jsonl")
        with open(p, "a", encoding="utf-8", newline="") as fh:
            fh.write(json.dumps(doc, ensure_ascii=False) + "\n")

    # ------------------------------------------------------------- S1 保护面单调
    def test_protected_surface_shrink_rejected(self):
        """从清单里抹掉受保护条目（哪怕同步 trusted 摘要）不得 seal 通过。"""
        self._shrink(self.PROT_WF)
        self.commit("attacker: 缩减保护面")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_PROTECTED_SHRINK", " ".join(rep["reasons"]))
        self.assertIn(self.PROT_WF, " ".join(rep["reasons"]))

    def test_shrink_without_naming_removed_still_rejected(self):
        """只给清单内容授权、不点名 removed[] → 仍必须拒绝。"""
        self._shrink(self.PROT_WF)
        self._authorize_shrink([], manifest_content=True)
        self.commit("attacker: 清单授权但未点名")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_PROTECTED_SHRINK", " ".join(rep["reasons"]))

    def test_shrink_without_manifest_authorization_rejected(self):
        """只点名 removed[]、不给清单内容授权 → 仍必须拒绝。"""
        self._shrink(self.PROT_WF)
        self._authorize_shrink([self.PROT_WF], manifest_content=False)
        self.commit("attacker: 点名但无内容授权")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_PROTECTED_SHRINK", " ".join(rep["reasons"]))

    def test_shrink_with_full_authorization_rejected(self):
        """收缩保护面不再有「授权即可」的通道：文件仍在磁盘 → seal 9。

        13th R13-02：保护面下限只覆盖目录时，一次删掉 14 个文件条目 + 自述
        removed[] + 同步 trusted 摘要，就能把 18 条裁到 4 条，随后篡改
        tools/gate.sh 仍 verify rc=0。因此下限改为**文件与目录都按磁盘事实**，
        收缩唯一合法路径 = 真删文件（并在 removed[] 里逐个点名文件）。
        """
        self._shrink(self.PROT_WF)
        self._authorize_shrink([self.PROT_WF])
        self.commit("attacker: 声明式收缩保护面")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertRegex(" ".join(rep["reasons"]), "保护面|裁剪|缺少")

    # ------------------------------------------------------------- S3 归因
    def test_unsealed_repo_reports_history_not_sealed(self):
        """未封印仓对已验收 Feature 必须报「无法核对历史」，而不是「自我扩权」。"""
        t = self.read(self.TRUSTED)
        t["trusted_governance_commit"] = None
        self.write(self.TRUSTED, t)
        auth = {"allowed_paths": ["tools/**"], "spec_files": ["docs/features/F001.json"],
                "base_commit": "a" * 40}
        probs = self.cg.auth_scope_problems(self.tmp, "F001", auth)
        self.assertTrue(any(p.startswith("HISTORY_NOT_SEALED") for p in probs), probs)

    # ------------------------------------------------------------- S3 措辞
    def test_dir_change_message_not_misleading(self):
        """文件数不变而内容变了，不得再说「文件数 N→N」。"""
        man = self._man()
        tree = [e for e in man["protected"]
                if e.get("kind") == "tree" and not e.get("path", "").startswith("docs/")]
        self.assertTrue(tree, man)
        entry = tree[0]
        rel = entry["path"]
        target = None
        for root, _d, files in os.walk(os.path.join(self.tmp, rel)):
            for fn in files:
                full = os.path.join(root, fn)
                relf = os.path.relpath(full, self.tmp).replace(os.sep, "/")
                if not relf.startswith("tools/governance/"):
                    target = relf
                    break
            if target:
                break
        self.assertTrue(target, "找不到可用于改内容的树内文件")
        with open(os.path.join(self.tmp, target), "a", encoding="utf-8", newline="") as fh:
            fh.write("\n# attacker\n")
        rep = {"verdict": "ok", "reasons": [], "warnings": []}
        rc = self.cg.cmd_verify(self.tmp, types.SimpleNamespace(require_sealed=False), rep)
        self.assertEqual(rc, 2, rep)
        joined = " ".join(rep["reasons"])
        self.assertIn(rel, joined)
        self.assertIn("内容摘要不同", joined)
        self.assertNotIn("文件数 %d→%d" % (entry.get("files"), entry.get("files")), joined)

    # ------------------------------------------------------------- S2 重封印提示
    def _clear_root_and_baseline(self):
        root = self.read(self.TRUSTED)["trusted_governance_commit"]
        t = self.read(self.TRUSTED)
        t["trusted_governance_commit"] = None
        t["reseal_of"] = root
        t["previous_root"] = root
        self.write(self.TRUSTED, t)
        self.commit("simulate cleared root")
        self.baseline(grant_reseal=False)
        return root

    def _authorize_reseal(self, root):
        doc = {"authorized_by": "Project Owner", "reason": "probe: 重封印",
               "files": [], "reseal_from": root,
               "manifest_sha256":
                   self.read("tools/governance/trusted.json")["manifest_sha256"]}
        p = os.path.join(self.tmp, "docs/evidence/guard/governance-changes.jsonl")
        with open(p, "a", encoding="utf-8", newline="") as fh:
            fh.write(json.dumps(doc, ensure_ascii=False) + "\n")

    def test_reseal_without_authorization_rejected(self):
        """伪造 baseline-log 记录但无 Owner 授权 → 必须拒绝重锚。"""
        self._clear_root_and_baseline()
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_RESEAL_UNAUTHORIZED", " ".join(rep["reasons"]))

    def test_reseal_emits_owner_warning(self):
        """重封印（根曾清空、按 baseline 状态机恢复）必须给 Owner 一条提示。"""
        root = self._clear_root_and_baseline()
        self._authorize_reseal(root)
        self.commit("owner: 授权重封印")
        rc, rep = self.seal()
        self.assertEqual(rc, 0, rep)
        self.assertTrue(any("重封印" in w for w in rep.get("warnings", [])), rep)


class ReviewerRound5RegressionTest(ReviewerRound4RegressionTest):
    """第五轮独立复审回归：exclude 洗白通道、assume-unchanged、未封印归因口径。"""

    # --------------------------------------------- 复审第 5 轮（v11 → v12）回归
    def _prot_entry(self, suffix):
        for e in (self._man().get("protected") or []):
            if str(e.get("path") or "").endswith(suffix):
                return e.get("path")
        return None

    def _add_exclude(self, path, exclude, authorized=False):
        man = self._man()
        for e in man.get("protected") or []:
            if e.get("path") == path:
                e["exclude"] = list(exclude)
                break
        self._write_man(man)
        self.commit("exclude: %s" % path)
        _root = self.read(self.TRUSTED)["trusted_governance_commit"]
        self.baseline()
        if authorized:
            self._authorize_reseal(_root)
            doc = {"authorized_by": "Project Owner", "reason": "probe: 缩减保护面",
                   "files": [{"path": self.MANIFEST,
                              "sha256": self._canon_sha(self.read(self.MANIFEST))}],
                   "removed": [path]}
            p = os.path.join(self.tmp, "docs/evidence/guard/governance-changes.jsonl")
            with open(p, "a", encoding="utf-8", newline="") as fh:
                fh.write(json.dumps(doc, ensure_ascii=False) + "\n")
            self.commit("owner: 缩减授权")

    def test_exclude_added_rejected(self):
        """给受保护条目加 exclude = 把文件移出保护面，必须与删条目同等看待。"""
        tgt = self.PROT_WF
        self.assertIsNotNone(self._prot_entry(tgt))
        man = self._man()
        for e in man.get("protected") or []:
            if e.get("path") == tgt:
                e["exclude"] = [tgt]
        self._write_man(man)
        self._sync_trusted()
        self.commit("attacker: exclude 缩小保护面")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_PROTECTED_SHRINK", " ".join(rep["reasons"]))

    def test_exclude_added_with_authorization_rejected(self):
        """exclude 不是豁免通道：即使有内容授权 + removed[] 点名，把活文件写进 exclude 也必须拒。

        12th R12-01：exclude 在 file/gdscript 条目上不参与任何摘要，等于一个把豁免打开的
        裸标志位；在 tree 条目上「自排除整棵树」也能让封印后任意改写与注入都 rc=0。
        因此 exclude 只允许 tools/governance 树点名 guard_manifest.json / trusted.json，
        其余写法一律非法。退出保护面只有一条路：真删文件并在 removed[] 里点名。
        """
        tgt = self.PROT_WF
        self.assertIsNotNone(self._prot_entry(tgt))
        self._add_exclude(tgt, [tgt], authorized=True)
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertRegex(" ".join(rep["reasons"]), "exclude|REMOVED_STILL_PROTECTED")

    def test_assume_unchanged_rejected(self):
        """受保护文件被 assume-unchanged 时，工作区改动被 git status 隐藏，seal 必须拒绝。"""
        tgt = self.PROT_WF
        self.assertIsNotNone(self._prot_entry(tgt))
        self.git("update-index", "--assume-unchanged", "--", tgt)
        with open(os.path.join(self.tmp, tgt), "a", encoding="utf-8", newline="") as fh:
            fh.write("\n# tampered\n")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_INDEX_FLAG", " ".join(rep["reasons"]))

    def test_unsealed_scope_problems_not_self_expansion(self):
        """未封印仓：auth_scope_problems 只报 HISTORY_NOT_SEALED，不报「自我扩权」。"""
        t = self.read(self.TRUSTED)
        t["trusted_governance_commit"] = None
        self.write(self.TRUSTED, t)
        auth = {"feature": "F001", "base_commit": "a" * 40,
                "allowed_paths": ["tools/**", "extra/**"]}
        probs = self.cg.auth_scope_problems(self.tmp, "F001", auth)
        self.assertTrue(probs, "未封印仓应当报出问题（fail-closed）")
        self.assertTrue(any(str(p).startswith("HISTORY_NOT_SEALED") for p in probs), probs)
        self.assertNotIn("疑似自我扩权", " ".join(str(p) for p in probs))
        self.assertNotIn("多出", " ".join(str(p) for p in probs if "F001" in str(p)))


class ReviewerRound6RegressionTest(ReviewerRound5RegressionTest):
    """第六轮独立复审回归：清单语义字段、删除路径、重封印空白/前缀绕过。"""

    # --------------------------------------------- 复审第 6 轮（v12 → v13）回归
    def _manip_man(self, fn):
        man = self._man()
        fn(man)
        self._write_man(man)
        self._sync_trusted()
        self.commit("attacker: 改清单语义字段")

    def test_manifest_controlled_change_needs_authorization(self):
        """F-01：`controlled` 是路径守卫作用域，改它等于静默关守卫，必须要求清单内容授权。"""
        self._manip_man(lambda m: m.__setitem__("controlled", [{"path": "**"}]))
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_MANIFEST_UNAUTHORIZED", " ".join(rep["reasons"]))

    def test_manifest_policy_change_needs_authorization(self):
        """F-01 另一形态：`policy.allowed_untracked` 同样是语义字段。"""
        def _f(m):
            pol = dict(m.get("policy") or {})
            pol["allowed_untracked"] = ["**"]
            m["policy"] = pol
        self._manip_man(_f)
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_MANIFEST_UNAUTHORIZED", " ".join(rep["reasons"]))

    def test_protected_entry_class_change_rejected(self):
        """F-01 条目内字段：把 class 改掉同样是缩减保护语义。"""
        def _f(m):
            for e in m.get("protected") or []:
                if str(e.get("path") or "") == self.PROT_WF:
                    e["class"] = "ADVISORY"
                    break
        self._manip_man(_f)
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_PROTECTED_SHRINK", " ".join(rep["reasons"]))

    def _existing_prot_file(self):
        for e in (self._man().get("protected") or []):
            rel = str(e.get("path") or "")
            if rel and os.path.isfile(os.path.join(self.tmp, rel)):
                return rel
        return None

    def test_protected_file_deleted_requires_naming(self):
        """F-02：删除受保护文件不能被当成「摘要一致 → 已授权」。"""
        tgt = self._existing_prot_file()
        self.assertIsNotNone(tgt)
        os.remove(os.path.join(self.tmp, tgt))
        self.commit("attacker: 删受保护文件")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_PROTECTED_DELETED", " ".join(rep["reasons"]))

    def test_protected_file_deleted_with_naming_allowed(self):
        """F-02 合法通道：治理记录用 removed[] 点名后允许删除。"""
        tgt = self._existing_prot_file()
        self.assertIsNotNone(tgt)
        os.remove(os.path.join(self.tmp, tgt))
        doc = {"authorized_by": "Project Owner", "reason": "probe: 删除受保护文档",
               "files": [], "removed": [tgt]}
        p = os.path.join(self.tmp, "docs/evidence/guard/governance-changes.jsonl")
        with open(p, "a", encoding="utf-8", newline="") as fh:
            fh.write(json.dumps(doc, ensure_ascii=False) + "\n")
        self.commit("owner: 点名删除")
        rc, rep = self.seal()
        self.assertEqual(rc, 0, rep)

    def test_reseal_blank_line_does_not_authorize(self):
        """F-03：往 accept-history.json 追加空行不得再旁路重封印门。"""
        self._clear_root_and_baseline()
        p = os.path.join(self.tmp, self.cg.HISTORY_REL)
        with open(p, "a", encoding="utf-8", newline="") as fh:
            fh.write("\n\n")
        self.commit("attacker: 空白行")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_RESEAL_UNAUTHORIZED", " ".join(rep["reasons"]))

    def test_reseal_from_prefix_rejected(self):
        """F-04：reseal_from 只认完整 40 位根，不接受短前缀。"""
        root = self._clear_root_and_baseline()
        self._authorize_reseal(root[:12])
        self.commit("owner: 前缀授权（应被拒）")
        rc, rep = self.seal()
        self.assertEqual(rc, 9, rep)
        self.assertIn("SEAL_RESEAL_UNAUTHORIZED", " ".join(rep["reasons"]))
        self._authorize_reseal(root)
        self.commit("owner: 精确授权")
        rc2, rep2 = self.seal()
        self.assertEqual(rc2, 0, rep2)
