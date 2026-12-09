#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""F066 / G11-L01：验收锚保护 22 例（历史快照 + 新 Feature 原锚 + fail-closed）。

运行：python -m unittest tests.governance.test_g11_anchors
每个用例都在临时 Git 仓库里跑真实 git 命令，不 mock 冻结历史。

保护的两条不变量（对应负责人裁决 §三）：
  1. 已在 accepted-anchors.json 快照内的 Feature（F001～F065）：以快照为锚，只许抬高；
  2. 不在快照内的 Feature（F066 之后新增并验收者）：仍由 freeze_intro_commit() 提供锚，
     不存在「无锚即豁免」的第三种状态。
任何一条被下调、删除、类型改写，或快照本身缺失/损坏，都必须判 SCHEMA_INVALID。
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
CHECKER = REPO / "tools" / "governance" / "check_guard.py"

sys.path.insert(0, str(REPO / "tools" / "governance"))
import check_guard as cg  # noqa: E402

ALLOWED = ["tools/governance/check_guard.py", "docs/features/F001.json"]
BASE_BL = {"gov": 259, "all": 4301, "compat": 10, "gov_asserts": 1135}


def _fl(features):
    return {"schema": "gmgf.feature-list/1", "features": features,
            "meta": {"total_features": len(features)}}


def _feat(fid="F001", **kw):
    d = {"id": fid, "title": "fixture", "status": "in_progress",
         "depends_on": [], "allowed_paths": ALLOWED}
    d.update(kw)
    return d


class Repo(object):
    """临时治理仓：先建未冻结条目，再提交一次「冻结」提交，得到可复算的原锚。"""

    def __init__(self, features=None, snapshot=None, manifest=False,
                 history=None, base_bl=None, freeze=True):
        self.root = Path(tempfile.mkdtemp(prefix="gmgf-g11-"))
        (self.root / "tools" / "governance").mkdir(parents=True)
        shutil.copy2(CHECKER, self.root / "tools" / "governance" / "check_guard.py")
        self.write("tools/gate.sh", "#!/usr/bin/env bash\necho gate\n")
        self.write(".gitignore", ".godot/\n*.tmp\n")
        self.write("docs/feature-list.json", json.dumps(_fl(features or [_feat()]),
                                                        ensure_ascii=False, indent=2) + "\n")
        self.git("init", "-q", "-b", "main")
        self.git("config", "core.autocrlf", "false")
        self.git("config", "user.name", "fixture")
        self.git("config", "user.email", "fixture@local")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "init")
        self.base = self.head()
        self.git("update-ref", "refs/remotes/origin/main", self.base)
        if not freeze:
            self.freeze_commit = self.base
            return
        # 冻结提交：写入 base_commit + frozen_baseline（= 修复前现状）
        frozen = []
        for f in (features or [_feat()]):
            g = dict(f)
            g.setdefault("base_commit", self.base)
            g.setdefault("frozen_baseline", dict(base_bl or BASE_BL))
            frozen.append(g)
        doc = _fl(frozen)
        if snapshot is not None:
            doc["_"] = None
        self.write("docs/feature-list.json", json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
        if snapshot is not None:
            self.write("tools/governance/accepted-anchors.json", json.dumps(
                {"schema": "gmgf.accepted-anchors/1", "at": "2026-12-09T15:30:00Z",
                 "anchors": snapshot}, ensure_ascii=False, indent=2) + "\n")
        if history is not None:
            self.write("docs/evidence/accept-history.json", json.dumps(
                {"revisions": history}, ensure_ascii=False, indent=2) + "\n")
        if manifest:
            self.write("tools/governance/guard_manifest.json",
                       json.dumps({"schema": "gmgf.guard-manifest/1", "protected": []}) + "\n")
        self.freeze_commit = self.commit("freeze")

    # --- 基础操作 -------------------------------------------------------
    def write(self, rel, text):
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        with open(p, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(text)

    def git(self, *args):
        return subprocess.run(["git"] + list(args), cwd=str(self.root),
                              capture_output=True, text=True)

    def head(self):
        return self.git("rev-parse", "HEAD").stdout.strip()

    def commit(self, msg):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", msg)
        return self.head()

    def doc(self):
        with open(self.root / "docs" / "feature-list.json", encoding="utf-8") as fh:
            return json.load(fh)

    def entry(self, fid="F001"):
        for f in self.doc()["features"]:
            if f["id"] == fid:
                return f
        return {}

    def set_entry(self, fid, **kw):
        doc = self.doc()
        for f in doc["features"]:
            if f["id"] == fid:
                f.update(kw)
        self.write("docs/feature-list.json", json.dumps(doc, ensure_ascii=False, indent=2) + "\n")

    def add_entry(self, feat):
        doc = self.doc()
        doc["features"].append(feat)
        doc["meta"]["total_features"] = len(doc["features"])
        self.write("docs/feature-list.json", json.dumps(doc, ensure_ascii=False, indent=2) + "\n")

    def problems(self, fid="F001"):
        cg._FREEZE_INTRO_CACHE.clear()
        cg._VALUE_AUTH_CACHE.clear()
        cg._SNAP_TRACKED_CACHE.clear()
        return cg.frozen_anchor_problems(str(self.root), fid, self.entry(fid))

    def cleanup(self):
        shutil.rmtree(str(self.root), ignore_errors=True)


SNAP = {"F001": {"frozen_baseline": dict(BASE_BL), "base_commit": "PLACEHOLDER"}}


class G11AnchorBase(unittest.TestCase):
    def make(self, **kw):
        snap = kw.pop("snapshot", "default")
        r = Repo(**kw)
        if snap == "default":
            s = {"F001": {"frozen_baseline": dict(BASE_BL),
                          "base_commit": r.entry("F001").get("base_commit")}}
            r.write("tools/governance/accepted-anchors.json", json.dumps(
                {"schema": "gmgf.accepted-anchors/1", "anchors": s},
                ensure_ascii=False, indent=2) + "\n")
            r.freeze_commit = r.commit("snapshot")
        self.addCleanup(r.cleanup)
        return r


# ---------------------------------------------------------------- A 组：历史锚
class TestHistoryAnchor(G11AnchorBase):
    def test_a01_snapshot_match_is_clean(self):
        r = self.make()
        self.assertEqual(r.problems(), [])

    def test_a02_raise_is_allowed(self):
        r = self.make()
        r.set_entry("F001", frozen_baseline=dict(BASE_BL, all=4501))
        self.assertEqual(r.problems(), [])

    def test_a03_lower_is_rejected(self):
        r = self.make()
        r.set_entry("F001", frozen_baseline=dict(BASE_BL, all=1))
        p = r.problems()
        self.assertTrue(p)
        self.assertIn("低于验收快照", p[0])
        self.assertIn("4301→1", p[0])

    def test_a04_base_commit_drift_rejected(self):
        r = self.make()
        r.set_entry("F001", base_commit=r.freeze_commit)
        p = r.problems()
        self.assertTrue(p)
        self.assertIn("base_commit 偏离验收快照", p[0])

    def test_a05_obsolete_done_same_branch(self):
        r = self.make()
        r.set_entry("F001", status="obsolete_done", frozen_baseline=dict(BASE_BL, gov=1))
        p = r.problems()
        self.assertTrue(p)
        self.assertIn("低于验收快照", p[0])


# ---------------------------------------------------------------- B 组：新锚
class TestNewFeatureAnchor(G11AnchorBase):
    def _new(self, status="in_progress", history=None):
        r = self.make(features=[_feat()], snapshot="default")
        r.add_entry(_feat("F900", status=status, base_commit=r.base,
                          frozen_baseline=dict(BASE_BL)))
        r.freeze_commit = r.commit("F900 freeze")
        if history is not None:
            r.write("docs/evidence/accept-history.json",
                    json.dumps({"revisions": history}, ensure_ascii=False, indent=2) + "\n")
        return r

    def test_b06_new_feature_clean(self):
        r = self._new()
        self.assertEqual(r.problems("F900"), [])

    def test_b07_new_feature_lower_rejected(self):
        r = self._new()
        r.set_entry("F900", frozen_baseline=dict(BASE_BL, all=1))
        p = r.problems("F900")
        self.assertTrue(p)
        self.assertIn("之后被削弱", p[0])
        self.assertIn("4301→1", p[0])

    def test_b08_forged_history_does_not_exempt(self):
        fake = [{"feature": "F900", "tx_id": "tx-F900-0a1b2c3d4e5f",
                 "candidate_content_digest": "0" * 64, "evidence": ""}]
        r = self._new(history=fake)
        r.set_entry("F900", frozen_baseline=dict(BASE_BL, all=1))
        p = r.problems("F900")
        self.assertTrue(p, "伪造验收条目不得让其豁免冻结锚检查")
        self.assertIn("SCHEMA_INVALID", p[0])

    def test_b09_done_plus_forged_tx_still_rejected(self):
        fake = [{"feature": "F900", "tx_id": "tx-F900-0a1b2c3d4e5f",
                 "candidate_content_digest": "0" * 64, "evidence": ""}]
        r = self._new(status="done", history=fake)
        r.set_entry("F900", frozen_baseline=dict(BASE_BL, all=1))
        p = r.problems("F900")
        self.assertTrue(p)
        self.assertIn("之后被削弱", p[0])

    def test_b10_base_commit_change_rejected(self):
        r = self._new()
        r.set_entry("F900", base_commit=r.freeze_commit)
        p = r.problems("F900")
        self.assertTrue(p)
        self.assertIn("SCHEMA_INVALID", p[0])

    def test_b11_first_value_low_not_blocked_here(self):
        # 首次取值写得小不归本函数管（由 accept 的实测 before/after 兜底），
        # 本函数只保证「已存在的锚不得下降」——此例锁定该边界，防止误报。
        r = self.make(features=[_feat()], snapshot="default")
        r.add_entry(_feat("F901", base_commit=r.base,
                          frozen_baseline={"gov": 1, "all": 1, "compat": 0}))
        r.commit("F901 low first value")
        self.assertEqual(r.problems("F901"), [])

    def test_b12_no_snapshot_dir_still_uses_freeze_anchor(self):
        r = Repo(features=[_feat()], snapshot=None)
        self.addCleanup(r.cleanup)
        r.set_entry("F001", frozen_baseline=dict(BASE_BL, all=1))
        p = r.problems("F001")
        self.assertTrue(p)
        self.assertIn("之后被削弱", p[0])


# ---------------------------------------------------------------- C 组：fail-closed
class TestSnapshotFailClosed(G11AnchorBase):
    def test_c13_deleted_snapshot_official_repo_fails_closed(self):
        # 先有快照（提交过），再删除：删除不能换来豁免。
        r = self.make(manifest=True)
        r.commit("manifest + snapshot")
        (r.root / "tools" / "governance" / "accepted-anchors.json").unlink()
        r.commit("delete snapshot")
        p = r.problems()
        self.assertTrue(p)
        self.assertIn("fail-closed", p[0])

    def test_c14_snapshot_without_anchors_fails_closed(self):
        r = self.make(snapshot=None, manifest=True)
        r.write("tools/governance/accepted-anchors.json",
                json.dumps({"schema": "gmgf.accepted-anchors/1"}) + "\n")
        r.commit("bad snapshot")
        p = r.problems()
        self.assertTrue(p)
        self.assertIn("fail-closed", p[0])

    def test_c15_anchors_not_mapping_fails_closed(self):
        r = self.make(snapshot=None, manifest=True)
        r.write("tools/governance/accepted-anchors.json",
                json.dumps({"schema": "gmgf.accepted-anchors/1", "anchors": ["F001"]}) + "\n")
        r.commit("bad snapshot list")
        p = r.problems()
        self.assertTrue(p)
        self.assertIn("fail-closed", p[0])

    def test_c16_fixture_without_manifest_not_affected(self):
        r = self.make(snapshot=None)
        self.assertEqual(r.problems(), [])

    def test_c17_real_snapshot_matches_current_state(self):
        snap_path = REPO / "tools" / "governance" / "accepted-anchors.json"
        if not snap_path.exists():
            self.fail("正式仓缺少 accepted-anchors.json（F066 必须交付该快照）")
        anchors = json.loads(snap_path.read_text(encoding="utf-8")).get("anchors") or {}
        cur = {f["id"]: f for f in json.loads(
            (REPO / "docs" / "feature-list.json").read_text(encoding="utf-8"))["features"]}
        self.assertTrue(anchors, "快照为空")
        bad = []
        for fid, a in anchors.items():
            e = cur.get(fid) or {}
            if json.dumps(a.get("frozen_baseline"), sort_keys=True) != json.dumps(
                    e.get("frozen_baseline"), sort_keys=True):
                bad.append(fid + ":frozen_baseline")
            if a.get("base_commit") != e.get("base_commit"):
                bad.append(fid + ":base_commit")
        self.assertEqual(bad, [], "快照与现状不一致：%s" % bad[:5])


# ---------------------------------------------------------------- D 组：边界与端到端
class TestEdgeAndEndToEnd(G11AnchorBase):
    def test_d18_stripping_anchor_rejected_not_exempt(self):
        # 摘除冻结字段不是「没有锚」而是「删除锚点」，必须被拒——否则删除即可豁免。
        r = self.make(features=[_feat()], snapshot=None)
        doc = r.doc()
        for f in doc["features"]:
            f.pop("frozen_baseline", None)
            f.pop("base_commit", None)
        r.write("docs/feature-list.json", json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
        r.commit("strip frozen")
        p = r.problems()
        self.assertEqual(len(p), 2, p)
        self.assertIn("frozen_baseline 被摘除", p[0])
        self.assertIn("base_commit 被摘除", p[1])

    def test_c23_unlocatable_freeze_commit_not_exempted_by_auth(self):
        """独立复核 P1-1：已验收、不在快照内、又定位不到冻结引入提交时，自写 auth 不得兜底放行。"""
        r = self.make(features=[_feat(status="done")], snapshot=None, freeze=False)
        r.set_entry("F001", frozen_baseline=dict(BASE_BL), base_commit=r.base)
        r.write("docs/evidence/guard/F001-auth.json",
                json.dumps({"feature": "F001", "base_commit": r.base}, ensure_ascii=False) + "\n")
        p = r.problems()
        self.assertTrue(p, "自写 auth 不得让无锚的已验收 Feature 通过")
        self.assertTrue(any("无法在历史中定位" in x for x in p), p)

    def test_c24_non_dict_anchor_entry_is_schema_invalid(self):
        """独立复核 P2-1：快照条目本身不是对象时必须报 SCHEMA_INVALID，而不是抛异常。"""
        for bad in (5, "x", [], None):
            r = self.make(features=[_feat(status="done")])
            r.write("tools/governance/accepted-anchors.json", json.dumps(
                {"schema": "gmgf.accepted-anchors/1", "anchors": {"F001": bad}},
                ensure_ascii=False, indent=2) + "\n")
            r.commit("bad snapshot entry")
            p = r.problems()
            self.assertTrue(p, bad)
            self.assertTrue(any("条目不是对象" in x for x in p), (bad, p))
            self.assertFalse(any("检查器异常" in x or "AttributeError" in x for x in p), (bad, p))

    def test_d19_non_dict_snapshot_value_does_not_crash(self):
        r = self.make()
        r.write("tools/governance/accepted-anchors.json", json.dumps(
            {"schema": "gmgf.accepted-anchors/1",
             "anchors": {"F001": {"frozen_baseline": 4301,
                                  "base_commit": r.entry()["base_commit"]}}}) + "\n")
        r.commit("weird snapshot")
        p = r.problems()
        self.assertTrue(p)
        self.assertIn("SCHEMA_INVALID", p[0])

    def test_d20_type_change_rejected(self):
        r = self.make()
        r.set_entry("F001", frozen_baseline="4301")
        p = r.problems()
        self.assertTrue(p)
        self.assertIn("非结构", p[0])

    def test_d21_anchor_weakened_unit(self):
        self.assertTrue(cg._anchor_weakened({"a": 5}, {"a": 15}) is None)
        self.assertIn("下调", cg._anchor_weakened({"a": 5}, {"a": 1}))
        self.assertIn("删除", cg._anchor_weakened({"a": 5, "b": 1}, {"a": 5}))
        self.assertIn("非结构", cg._anchor_weakened({"a": 5}, None))

    def test_d22_check_paths_rc_nonzero_on_forged_done(self):
        fake = [{"feature": "F001", "tx_id": "tx-F001-0a1b2c3d4e5f",
                 "candidate_content_digest": "0" * 64, "evidence": ""}]
        r = self.make(snapshot=None, history=fake)
        r.set_entry("F001", status="done", frozen_baseline=dict(BASE_BL, all=1),
                    completed_at="2026-12-09T00:00:00Z")
        r.write("docs/features/F001.json", json.dumps(
            {"id": "F001", "allowed_paths": ALLOWED,
             "acceptance_criteria": ["fixture"]}) + "\n")
        r.commit("forge done")
        subprocess.run([sys.executable, "-B",
                        str(r.root / "tools" / "governance" / "check_guard.py"),
                        "freeze", "--feature", "F001", "--by", "fixture"],
                       cwd=str(r.root), capture_output=True, text=True)
        p = subprocess.run([sys.executable, "-B",
                            str(r.root / "tools" / "governance" / "check_guard.py"),
                            "check-paths", "--feature", "F001"],
                           cwd=str(r.root), capture_output=True, text=True)
        out = (p.stdout or "") + (p.stderr or "")
        self.assertNotEqual(p.returncode, 0, out[-400:])
        self.assertIn("SCHEMA_INVALID", out)


if __name__ == "__main__":
    unittest.main()
