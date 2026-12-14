#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""G-015 回归：已验收历史（done_hist）授权面单调性。

被测对象：`check_guard.auth_scope_problems` / `auth_scope_history_problems`。
口径：每条用例都在临时 Git 仓库里跑**真实 git**，不 mock；快照的 source_commit
必须由真实提交复现，否则「自证」就没有意义。

运行：python tests/governance/test_auth_scope_monotonic.py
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

CONTRACT = ["addons/gmgf/core/a/**", "docs/features/F001.json"]
AUTH_WIDE = CONTRACT + ["tools/gate.sh", "addons/gmgf/core/b/**"]  # 历史授权面宽于合同


def _git(repo, *args):
    return subprocess.run(["git"] + list(args), cwd=str(repo), capture_output=True, text=True,
                          check=True).stdout.strip()


def _write(path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        if isinstance(payload, str):
            fh.write(payload)
        else:
            json.dump(payload, fh, ensure_ascii=False, indent=2)
            fh.write("\n")


def _sha256_file(path):
    import hashlib
    with open(str(path), "rb") as fh:
        return hashlib.sha256(fh.read().replace(b"\r\n", b"\n")).hexdigest()


def _init(repo):
    _git(repo, "init", "-q")
    _git(repo, "config", "user.email", "g015@example.invalid")
    _git(repo, "config", "user.name", "G-015 fixture")
    _git(repo, "config", "commit.gpgsign", "false")


class Fixture(object):
    """最小仓库：合同 2 条、auth 4 条（历史更宽）、快照取自真实提交。"""

    def __init__(self, status="done", frozen_baseline=None, snapshot=True, auth_extra=(), accepted=True):
        self.dir = tempfile.mkdtemp(prefix="g015-")
        self.repo = Path(self.dir)
        _init(self.repo)
        entry = {"id": "F001", "title": "fixture", "status": status,
                 "allowed_paths": list(CONTRACT)}
        if frozen_baseline is not None:
            entry["frozen_baseline"] = frozen_baseline
        _write(self.repo / "docs" / "feature-list.json", {"features": [entry]})
        _write(self.repo / "docs" / "features" / "F001.json",
               {"id": "F001", "title": "fixture", "allowed_paths": list(CONTRACT)})
        _write(self.repo / "docs" / "evidence" / "guard" / "F001-auth.json",
               {"feature": "F001", "allowed_paths": sorted(AUTH_WIDE + list(auth_extra)),
                "spec_files": ["docs/features/F001.json"]})
        if accepted:
            # 真实验收产物形状：accept-history + gates 证据（64 位摘要、命令列表）+ 审查文件
            # 只有形状合格才算 done_hist —— 这正是豁免的门槛，不能靠自建空 JSON 激活。
            ev_rel = "docs/evidence/gates/F001/20260101T000000Z-fixture/evidence.json"
            _write(self.repo / ev_rel,
                   {"feature": "F001", "candidate_content_digest": "a" * 64, "commands": ["fixture"]})
            _write(self.repo / "docs" / "evidence" / "reviews" / "F001-review.md", "# fixture review\n")
            _write(self.repo / "docs" / "evidence" / "accept-history.json",
                   {"revisions": [{"feature": "F001", "tx_id": "tx-F001-0123456789ab",
                                   "evidence": ev_rel,
                                   "review": "docs/evidence/reviews/F001-review.md"}]})
            # G-017：历史记录没有内容摘要，必须由白名单（随同一提交进树）担保
            _write(self.repo / "tools" / "governance" / "legacy-revisions.json",
                   {"schema": "gmgf/legacy-revisions/1",
                    "revisions": [{"tx_id": "tx-F001-0123456789ab", "feature": "F001",
                                   "evidence_sha256": _sha256_file(self.repo / ev_rel)}]})
        _write(self.repo / "README.md", "fixture\n")
        _git(self.repo, "add", "-A")
        _git(self.repo, "commit", "-q", "-m", "fixture: 初始合同与历史授权面")
        self.source_commit = _git(self.repo, "rev-parse", "HEAD")
        if accepted:
            # G-017：可信根封印（判定只读该提交的树，不读工作区）
            _write(self.repo / "tools" / "governance" / "trusted.json",
                   {"sealed": True, "trusted_governance_commit": self.source_commit})
            _git(self.repo, "add", "-A")
            _git(self.repo, "commit", "-q", "-m", "fixture: 封印可信根")
        if snapshot:
            self.write_snapshot()

    def write_snapshot(self, paths=None, source=None, drop=None, extra_feature=None):
        feats = {"F001": {"status": "done", "allowed_paths": sorted(paths or AUTH_WIDE),
                          "contract_allowed_paths": list(CONTRACT),
                          "source_commit": source or self.source_commit}}
        if extra_feature:
            feats.update(extra_feature)
        if drop:
            feats.pop(drop, None)
        _write(self.repo / cg.AUTH_SCOPE_BASELINE_REL,
               {"schema": cg.SCHEMA_AUTH_SCOPE, "generated_by": "G-015-test",
                "policy": {"rule": "只可收窄"}, "features": feats})

    @property
    def auth_path(self):
        return self.repo / "docs" / "evidence" / "guard" / "F001-auth.json"

    def auth(self):
        with open(self.auth_path, encoding="utf-8") as fh:
            return json.load(fh)

    def set_auth_paths(self, paths, spec_files=("docs/features/F001.json",)):
        doc = self.auth()
        doc["allowed_paths"] = sorted(paths)
        doc["spec_files"] = list(spec_files)
        _write(self.auth_path, doc)

    def problems(self, fid="F001"):
        return cg.auth_scope_problems(str(self.repo), fid, self.auth())

    def cleanup(self):
        try:
            for root, dirs, files in os.walk(self.dir, topdown=False):
                for name in files:
                    os.chmod(os.path.join(root, name), 0o666)
                for name in dirs:
                    os.chmod(os.path.join(root, name), 0o777)
            os.chmod(self.dir, 0o777)
            import shutil
            shutil.rmtree(self.dir, ignore_errors=True)
        except OSError:
            pass


class AuthScopeMonotonicTest(unittest.TestCase):
    def setUp(self):
        self.fx = []

    def tearDown(self):
        for f in self.fx:
            f.cleanup()

    def make(self, **kw):
        f = Fixture(**kw)
        self.fx.append(f)
        return f

    # —— 1 兼容：历史原样（auth 宽于合同）必须仍然通过 ——
    def test_original_state_compatible(self):
        f = self.make()
        self.assertEqual(f.problems(), [], "历史授权面宽于合同的既有状态必须零告警")

    # —— 2 已验收后新增路径 → 拒绝 ——
    def test_widen_rejected(self):
        f = self.make()
        f.set_auth_paths(AUTH_WIDE + ["README.md"])
        probs = f.problems()
        self.assertTrue(any("加宽" in p for p in probs), probs)
        self.assertTrue(any("README.md" in p for p in probs), probs)

    # —— 3 收窄 → 允许（且不改写合同）——
    def test_narrow_allowed(self):
        f = self.make()
        f.set_auth_paths([p for p in AUTH_WIDE if p != "tools/gate.sh"])
        self.assertEqual(f.problems(), [])

    # —— 4 快照缺失 → fail-closed ——
    def test_snapshot_missing_fail_closed(self):
        f = self.make(snapshot=False)
        probs = f.problems()
        self.assertTrue(any("缺少授权面基线快照" in p for p in probs), probs)

    # —— 5 快照被手改（加一条历史没有的路径）→ 快照不可自证 ——
    def test_snapshot_tampered_rejected(self):
        f = self.make()
        f.write_snapshot(paths=AUTH_WIDE + ["README.md"])
        probs = f.problems()
        self.assertTrue(any("快照疑似手改" in p for p in probs), probs)

    # —— 6 快照漏收录已验收 Feature → 拒绝（不能靠「漏掉」规避）——
    def test_snapshot_missing_feature_rejected(self):
        f = self.make()
        f.write_snapshot(drop="F001")
        probs = f.problems()
        self.assertTrue(any("未收录" in p for p in probs), probs)

    # —— 7 快照 source_commit 伪造 → 拒绝 ——
    def test_snapshot_bogus_source_rejected(self):
        f = self.make()
        f.write_snapshot(source="0" * 40)
        probs = f.problems()
        self.assertTrue(any("没有" in p for p in probs), probs)

    # —— 8 非 done_hist Feature 的检查语义不退化（仍禁止超出合同）——
    def test_non_done_feature_unchanged(self):
        f = self.make(status="todo", accepted=False, frozen_baseline={"by": "x", "at": "2026-01-01T00:00:00Z"})
        probs = f.problems()
        self.assertTrue(any("与合同不一致" in p or "超出合同" in p for p in probs), probs)

    # —— 9 非 done_hist 不因缺快照被误伤 ——
    def test_non_done_not_affected_by_missing_snapshot(self):
        f = self.make(status="todo", accepted=False, snapshot=False)
        f.set_auth_paths(CONTRACT)  # 与合同逐条一致
        self.assertEqual(f.problems(), [])

    # —— 10 spec_files 覆盖检查不退化 ——
    def test_spec_files_regression_kept(self):
        f = self.make()
        f.set_auth_paths(AUTH_WIDE, spec_files=())
        probs = f.problems()
        self.assertTrue(any("未覆盖合同" in p for p in probs), probs)

    # —— 11 真实仓：F064 原样必须零告警（历史门槛未被改写）——
    def test_real_repo_f064_still_clean(self):
        repo = str(_pick_real_repo(REPO))
        if cg._is_shallow(repo):
            self.skipTest("浅克隆")
        if not _sealed(repo):
            self.skipTest("没有可用于快照断言的同源封印仓")
        auth, _state = cg.load_authorization(repo, "F064", False)
        self.assertIsNotNone(auth)
        self.assertEqual(cg.auth_scope_problems(repo, "F064", auth), [])

    # —— 12 真实仓：快照覆盖全部 done_hist，且不多收录非 done_hist ——
    def test_real_repo_snapshot_covers_exactly_done_hist(self):
        repo = str(_pick_real_repo(REPO))
        if cg._is_shallow(repo):
            self.skipTest("浅克隆")
        if not _sealed(repo):
            self.skipTest("没有可用于快照断言的同源封印仓")
        doc = cg.load_json(os.path.join(repo, "docs", "feature-list.json")) or {}
        done = set()
        for f in doc.get("features") or []:
            fid = f.get("id")
            if f.get("status") in ("done", "obsolete_done") and cg.accepted_in_history(repo, fid):
                done.add(fid)
        baseline = cg.load_auth_scope_baseline(repo)
        self.assertIsNotNone(baseline, "缺少 %s" % cg.AUTH_SCOPE_BASELINE_REL)
        self.assertEqual(set(baseline), done)
        for fid, rec in baseline.items():
            rc, raw = cg.git_ok(repo, "show", "%s:%s/%s-auth.json" % (rec["source_commit"], cg.AUTH_DIR, fid))
            self.assertTrue(rc, "source_commit 读不到 %s" % fid)
            hist = json.loads(raw)
            self.assertEqual(sorted(hist.get("allowed_paths") or []), sorted(rec["allowed_paths"]), fid)


if __name__ == "__main__":
    unittest.main(verbosity=2)
