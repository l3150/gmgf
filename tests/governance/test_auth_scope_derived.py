#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""G-016 回归：未收录快照的新验收 Feature —— 从验收事务派生历史授权锚。

被测对象：`check_guard.auth_scope_derived_problems` / `derive_auth_anchor`，以及
`auth_scope_problems` 在「快照未收录」分支上的端到端行为。

口径：
  * 每条用例都在临时 Git 仓库里跑**真实 git**，不 mock —— 派生锚的全部意义在于
    「能从历史对象库里复现」，mock 掉就等于把要验证的东西假设成成立；
  * 夹具按**真实验收流程的形状**搭：base 提交 → 候选提交 C（含冻结授权）→ 验收提交 A
    （引入证据、审查记录、accept-history）→ 快照；
  * 证据放在候选提交里是**做不到**的（实测 F066/F068 都不在），所以这里按实况搭：
    证据由紧随其后的验收提交 A 引入，A 以 C 为祖先且不得改动授权与合同。

运行：python tests/governance/test_auth_scope_derived.py
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]

def _sealed(p):
    """「已封印」= 有封印标记 + 有根；只有根（承接正式仓血统但未 seal 的候选仓）
    不能当作封印快照，否则真实仓断言的 done_hist 集合会退化成空集。"""
    _d = cg.load_json(os.path.join(str(p), cg.TRUSTED_REL)) or {}
    return bool(str(_d.get("trusted_governance_commit") or "").strip()) and bool(_d.get("sealed_at"))


def _pick_real_repo(self_dir):
    """真实仓断言需要**封印快照**。

    候选工作区按定义未封印（baseline 把 root 置空，等 Owner seal），
    因此这里按优先级挑一个已封印的同源仓：显式环境变量 → 兄弟正式仓。
    找不到时退回本仓，由调用方按未封印处理（skip），绝不假装通过。
    """
    if _sealed(self_dir):
        return self_dir
    for cand in (os.environ.get("GMGF_SEALED_REPO"), r"C:/dsh/gmgf"):
        if cand and os.path.isdir(cand) and _sealed(cand):
            return Path(cand)
    return self_dir
sys.path.insert(0, str(REPO / "tools" / "governance"))
sys.dont_write_bytecode = True
import check_guard as cg  # noqa: E402

FID = "F900"
CONTRACT = ["tests/run.gd", "docs/features/%s.json" % FID]
AUTH_WIDE = CONTRACT + ["tools/gate.sh"]  # 历史授权面宽于合同（F064 型）
RUN = "20260101T000000Z-fixture"
EV_REL = "docs/evidence/gates/%s/%s/evidence.json" % (FID, RUN)
REV_REL = "docs/evidence/reviews/%s-review.md" % FID
DIGEST = "a" * 64


def _sha256_file(path):
    import hashlib
    with open(str(path), "rb") as fh:
        return hashlib.sha256(fh.read().replace(b"\r\n", b"\n")).hexdigest()


def _git(repo, *args):
    return subprocess.run(["git"] + list(args), cwd=str(repo), capture_output=True, text=True,
                          check=True).stdout.strip()


def _write(path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        if isinstance(payload, str):
            fh.write(payload)
        else:
            json.dump(payload, fh, ensure_ascii=False, indent=2, sort_keys=True)
            fh.write("\n")


def _spec_digest(repo, spec_files):
    """与 cmd_freeze 完全同口径：`<相对路径>\\0<行尾归一化 sha256>` 用 \\n 连接后取 sha256。"""
    parts = []
    for rel in spec_files:
        with open(os.path.join(str(repo), rel), "rb") as fh:
            data = fh.read().replace(b"\r\n", b"\n")
        parts.append("%s\0%s" % (rel, cg.sha256_bytes(data)))
    return cg.sha256_bytes("\n".join(parts).encode("utf-8"))


class Fixture(object):
    """按真实验收流程搭的最小仓库。

    三件事可复现：候选提交 C（授权 + 合同）、验收提交 A（证据 + 审查 + 事务）、快照。
    """

    def __init__(self, auth_extra=(), accepted=True, status_done=True, snapshot="empty",
                 ev_candidate=None, ev_tree=None, spec_digest=None, auth_at="candidate",
                 snapshot_source=None):
        self.dir = tempfile.mkdtemp(prefix="g016-")
        self.repo = Path(self.dir)
        _git(self.repo, "init", "-q")
        _git(self.repo, "config", "user.email", "g016@example.invalid")
        _git(self.repo, "config", "user.name", "G-016 fixture")
        _git(self.repo, "config", "commit.gpgsign", "false")

        # —— base 提交：合同 + feature-list（开工中），并放一个空快照 ——
        _write(self.repo / "docs" / "features" / ("%s.json" % FID),
               {"id": FID, "title": "fixture", "allowed_paths": list(CONTRACT)})
        _write(self.repo / cg.AUTH_SCOPE_BASELINE_REL,
               {"schema": cg.SCHEMA_AUTH_SCOPE, "generated_by": "G-016-test",
                "policy": {"rule": "只可收窄"}, "features": {}})
        _write(self.repo / "README.md", "fixture\n")
        self.write_feature_list("in_progress", base_commit=None)
        _git(self.repo, "add", "-A")
        _git(self.repo, "commit", "-q", "-m", "fixture: base（合同 + 空快照）")
        self.base = _git(self.repo, "rev-parse", "HEAD")

        # —— 候选提交 C：冻结授权 + feature-list 转 done ——
        auth_doc = {
            "schema": cg.SCHEMA_AUTH,
            "feature": FID,
            "base_commit": self.base,
            "allowed_paths": sorted(AUTH_WIDE + list(auth_extra)),
            "spec_digest": spec_digest or _spec_digest(self.repo, ["docs/features/%s.json" % FID]),
            "spec_files": ["docs/features/%s.json" % FID],
            "rule_version": cg.RULE_VERSION,
            "frozen_at": "2026-01-01T00:00:00Z",
            "frozen_by": "G-016 fixture",
        }
        if auth_at == "base":
            pass  # 授权留在 base 之前的形态：候选提交里没有它（负例 7）
        else:
            _write(self.repo / "docs" / "evidence" / "guard" / ("%s-auth.json" % FID), auth_doc)
        self.write_feature_list("done" if status_done else "in_progress", base_commit=self.base)
        _git(self.repo, "add", "-A")
        _git(self.repo, "commit", "-q", "-m", "fixture: 候选提交（冻结授权）")
        self.candidate = _git(self.repo, "rev-parse", "HEAD")
        self.candidate_tree = _git(self.repo, "rev-parse", "HEAD^{tree}")

        # —— 验收提交 A：证据 + 审查 + accept-history ——
        _write(self.repo / EV_REL, {
            "schema": cg.SCHEMA_GATE_EVIDENCE,
            "feature": FID,
            "run_id": RUN,
            "log_dir": "docs/evidence/gates/%s/%s" % (FID, RUN),
            "candidate": {
                "commit": ev_candidate or self.candidate,
                "tree": ev_tree or self.candidate_tree,
                "contract_source": "docs/features/%s.json" % FID,
                "dirty": [],
            },
            "candidate_content_digest": DIGEST,
            "commands": ["fixture gate"],
            "at": "2026-01-01T00:00:00Z",
        })
        _write(self.repo / REV_REL, "# fixture review\n")
        if accepted:
            _write(self.repo / "docs" / "evidence" / "accept-history.json", {"revisions": [{
                "feature": FID,
                "tx_id": "tx-%s-0123456789ab" % FID,
                "candidate_commit": self.candidate if auth_at != "base" else self.base,
                "candidate_content_digest": DIGEST,
                "evidence": EV_REL,
                "review": REV_REL,
                "at": "2026-01-01T00:00:00Z",
            }]})
            # G-017：历史记录缺内容摘要 → 由白名单（同一提交进树）担保
            _write(self.repo / "tools" / "governance" / "legacy-revisions.json",
                   {"schema": "gmgf/legacy-revisions/1",
                    "revisions": [{"tx_id": "tx-%s-0123456789ab" % FID, "feature": FID,
                                   "evidence_sha256": _sha256_file(self.repo / EV_REL)}]})
        if snapshot == "feature":
            self.write_snapshot(source=snapshot_source or self.candidate)
        _git(self.repo, "add", "-A")
        _git(self.repo, "commit", "-q", "-m", "fixture: 验收提交（证据 + 事务）")
        self.accept_commit = _git(self.repo, "rev-parse", "HEAD")
        if accepted:
            # G-017：封印可信根（判定只读该提交的树）
            _write(self.repo / "tools" / "governance" / "trusted.json",
                   {"sealed": True, "trusted_governance_commit": self.accept_commit})
            _git(self.repo, "add", "-A")
            _git(self.repo, "commit", "-q", "-m", "fixture: 封印可信根")

    def write_feature_list(self, status, base_commit):
        entry = {"id": FID, "title": "fixture", "status": status,
                 "allowed_paths": list(CONTRACT),
                 "frozen_baseline": {"by": "G-016 fixture", "at": "2026-01-01T00:00:00Z"}}
        if base_commit:
            entry["base_commit"] = base_commit
        _write(self.repo / "docs" / "feature-list.json", {"features": [entry]})

    def write_snapshot(self, source):
        _write(self.repo / cg.AUTH_SCOPE_BASELINE_REL,
               {"schema": cg.SCHEMA_AUTH_SCOPE, "generated_by": "G-016-test",
                "policy": {"rule": "只可收窄"},
                "features": {FID: {"status": "done", "allowed_paths": sorted(AUTH_WIDE),
                                   "contract_allowed_paths": list(CONTRACT),
                                   "source_commit": source}}})

    @property
    def auth_path(self):
        return self.repo / "docs" / "evidence" / "guard" / ("%s-auth.json" % FID)

    def auth(self):
        with open(self.auth_path, encoding="utf-8-sig") as fh:
            return json.load(fh)

    def set_auth_paths(self, paths):
        doc = self.auth()
        doc["allowed_paths"] = sorted(paths)
        _write(self.auth_path, doc)

    def set_contract_paths(self, paths):
        _write(self.repo / "docs" / "features" / ("%s.json" % FID),
               {"id": FID, "title": "fixture", "allowed_paths": sorted(paths)})

    def problems(self):
        return cg.auth_scope_problems(str(self.repo), FID, self.auth())

    def cleanup(self):
        try:
            import shutil
            for root, dirs, files in os.walk(self.dir, topdown=False):
                for name in files:
                    os.chmod(os.path.join(root, name), 0o666)
                for name in dirs:
                    os.chmod(os.path.join(root, name), 0o777)
            os.chmod(self.dir, 0o777)
            shutil.rmtree(self.dir, ignore_errors=True)
        except OSError:
            pass


class DerivedAnchorTest(unittest.TestCase):
    def setUp(self):
        self.fx = []

    def tearDown(self):
        for f in self.fx:
            f.cleanup()

    def make(self, **kw):
        f = Fixture(**kw)
        self.fx.append(f)
        return f

    # ================= 正向 =================
    # —— P1 快照已收录的历史 Feature 语义不变：F061–F066 原样零告警 ——
    def test_p1_snapshot_members_unchanged(self):
        repo = str(_pick_real_repo(REPO))
        if cg._is_shallow(repo):
            self.skipTest("浅克隆")
        if not _sealed(repo):
            self.skipTest("没有可用于快照断言的同源封印仓")
        checked = []
        for fid in ("F061", "F062", "F063", "F064", "F065", "F066"):
            auth, _state = cg.load_authorization(repo, fid, False)
            self.assertIsNotNone(auth, fid)
            problems = cg.auth_scope_problems(repo, fid, auth)
            self.assertEqual(problems, [], "%s 必须沿用 G-015 快照语义：%r" % (fid, problems))
            self.assertFalse(any("派生" in p for p in problems), fid)
            checked.append(fid)
        self.assertEqual(len(checked), 6)

    # —— P2 新验收 Feature（快照未收录）历史完整 → 派生检查通过 ——
    def test_p2_derived_passes_after_real_accept(self):
        f = self.make()
        self.assertEqual(f.problems(), [], "快照未收录但历史完整时必须放行")
        anchor, why = cg.derive_auth_anchor(str(f.repo), FID)
        self.assertEqual(why, [])
        self.assertEqual(anchor["candidate"], f.candidate)
        self.assertEqual(anchor["accept_commit"], f.accept_commit)
        self.assertEqual(sorted(anchor["allowed_paths"]), sorted(AUTH_WIDE))

    # —— P3 新 Feature 收窄授权面 → 仍通过 ——
    def test_p3_narrow_allowed(self):
        f = self.make()
        f.set_auth_paths([p for p in AUTH_WIDE if p != "tools/gate.sh"])
        self.assertEqual(f.problems(), [])

    # —— P4 验收前的正常流程不受影响：未验收 Feature 仍按合同等式校验 ——
    def test_p4_pre_accept_flow_unchanged(self):
        f = self.make(status_done=False, accepted=False)
        f.set_auth_paths(CONTRACT)
        self.assertEqual(f.problems(), [])
        f2 = self.make(status_done=False, accepted=False)
        f2.set_auth_paths(AUTH_WIDE)
        self.assertTrue(any("与合同不一致" in p or "超出合同" in p for p in f2.problems()))

    # —— P5 职责边界不变：快照成员永不进派生分支；F067 仍按原判定 ——
    def test_p5_branch_boundary_kept(self):
        f = self.make(snapshot="feature", snapshot_source=None)  # source 见下
        f.write_snapshot(source="0" * 40)
        problems = cg.auth_scope_problems(str(f.repo), FID, f.auth())
        self.assertTrue(any("没有" in p for p in problems), problems)
        self.assertFalse(any("派生" in p for p in problems), problems)
        auth67, _s = cg.load_authorization(str(REPO), "F067", False)
        self.assertIsNotNone(auth67)
        p67 = cg.auth_scope_problems(str(REPO), "F067", auth67)
        self.assertFalse(any("派生" in p for p in p67), p67)

    # ================= 负向（10 例，全部必须明确拒绝） =================
    # —— N1 当前 auth 授权面被加宽 ——
    def test_n1_auth_widened_rejected(self):
        f = self.make()
        f.set_auth_paths(AUTH_WIDE + ["README.md"])
        problems = f.problems()
        self.assertTrue(any("加宽" in p for p in problems), problems)
        self.assertTrue(any("README.md" in p for p in problems), problems)

    # —— N2 当前合同授权面被加宽 ——
    def test_n2_contract_widened_rejected(self):
        f = self.make()
        f.set_auth_paths(AUTH_WIDE + ["README.md"])
        f.set_contract_paths(CONTRACT + ["README.md"])
        problems = f.problems()
        self.assertTrue(any("合同授权面在已验收后被加宽" in p for p in problems), problems)

    # —— N3 证据里的 candidate.commit 被改 ——
    def test_n3_evidence_candidate_commit_tampered(self):
        f = self.make(ev_candidate=None)
        f2 = self.make(ev_candidate="0" * 40)
        self.assertEqual(f.problems(), [])
        problems = f2.problems()
        self.assertTrue(any("candidate.commit" in p for p in problems), problems)

    # —— N4 spec_digest 与历史合同不一致 ——
    def test_n4_spec_digest_mismatch_rejected(self):
        f = self.make(spec_digest="f" * 64)
        problems = f.problems()
        self.assertTrue(any("spec_digest" in p for p in problems), problems)

    # —— N5 验收 revision 缺失 ——
    def test_n5_missing_acceptance_revision_rejected(self):
        f = self.make(accepted=False)
        problems = cg.auth_scope_derived_problems(str(f.repo), FID, f.auth())
        self.assertTrue(any(p.startswith("SCHEMA_INVALID") for p in problems), problems)
        self.assertTrue(any("验收事务" in p for p in problems), problems)

    # —— N6 候选 Git 提交不存在 ——
    def test_n6_missing_candidate_commit_rejected(self):
        f = self.make()
        doc = json.loads((f.repo / "docs" / "evidence" / "accept-history.json").read_text(encoding="utf-8"))
        doc["revisions"][0]["candidate_commit"] = "ab" * 20
        _write(f.repo / "docs" / "evidence" / "accept-history.json", doc)
        problems = f.problems()
        self.assertTrue(any("不存在" in p or "读不到" in p for p in problems), problems)

    # —— N7 候选提交内授权文件缺失 ——
    def test_n7_missing_auth_in_candidate_rejected(self):
        f = self.make(auth_at="base")
        problems = cg.auth_scope_derived_problems(str(f.repo), FID, {
            "allowed_paths": sorted(AUTH_WIDE), "base_commit": f.base})
        self.assertTrue(any("没有冻结授权文件" in p for p in problems), problems)

    # —— N8 验收记录与候选提交不匹配（证据里的树不是候选提交的树）——
    def test_n8_acceptance_record_mismatch_rejected(self):
        f = self.make(ev_tree="0" * 40)
        problems = f.problems()
        self.assertTrue(any("candidate.tree" in p for p in problems), problems)

    # —— N9 快照已收录的历史 Feature 被加宽 → 仍由快照判定（语义不变）——
    def test_n9_snapshot_member_widened_rejected(self):
        f = self.make(snapshot="feature")
        f.set_auth_paths(AUTH_WIDE + ["README.md"])
        problems = f.problems()
        self.assertTrue(any("加宽" in p for p in problems), problems)
        self.assertFalse(any("派生" in p for p in problems), problems)

    # —— N10 非 done_hist Feature 试图进入派生分支 ——
    def test_n10_non_done_hist_cannot_use_derived(self):
        f = self.make()
        problems = cg.auth_scope_derived_problems(str(f.repo), FID, f.auth(), done_hist=False)
        self.assertTrue(any("仅已验收历史" in p for p in problems), problems)


if __name__ == "__main__":
    unittest.main(verbosity=2)
