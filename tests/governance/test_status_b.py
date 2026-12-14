#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""G-001B 反向/正向测试：状态机、证据与验收事务。

运行：python tests/governance/test_status_b.py
全部在临时 Git 仓库里跑真实子进程，不 mock 状态机。
注意：B 阶段用 fixture 证据验证接口，**不代表真实证据链已完成**（那属 G-001C）。
"""

import importlib.util
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
CHECKER = REPO / "tools" / "governance" / "check_guard.py"
STATUS = REPO / "tools" / "feature_status.py"
HISTORY = REPO / "tools" / "governance" / "acceptance_history.py"
POLICY = REPO / "tools" / "governance" / "policy.json"

RUN_GD = """extends SceneTree

const SUITES: Array[String] = ["alpha"]


# === PROTOCOL:run BEGIN ===
func _initialize() -> void:
	print("SUMMARY suite=all pass=40 fail=0 skip=0")
	quit(0)
# === PROTOCOL:run END ===


func _run_suite(suite: String) -> void:
	match suite:
		"alpha": pass
		_:
			pass


func _record(condition: bool, observation: String) -> void:
	pass
# === PROTOCOL:record BEGIN ===
# === PROTOCOL:record END ===
"""

FEATURE = {
    "id": "F001",
    "title": "fixture one",
    "acceptance_criteria": ["A1", "A2"],
    "allowed_paths": ["addons/gmgf/core/**", "docs/features/F001.json"],
}
FEATURE2 = {
    "id": "F002",
    "title": "fixture two",
    "acceptance_criteria": ["B1"],
    "allowed_paths": ["addons/gmgf/core/**", "docs/features/F002.json"],
}


class StatusFixture(object):
    def __init__(self):
        self.root = Path(tempfile.mkdtemp(prefix="gmgf-status-"))
        (self.root / "tools" / "governance").mkdir(parents=True)
        (self.root / "docs" / "features").mkdir(parents=True)
        (self.root / "docs" / "evidence").mkdir(parents=True)
        shutil.copy2(CHECKER, self.root / "tools/governance/check_guard.py")
        shutil.copy2(STATUS, self.root / "tools/feature_status.py")
        shutil.copy2(POLICY, self.root / "tools/governance/policy.json")
        # G-021-A：audit 的判据模块缺失即 fail-closed，fixture 必须与真实仓库同形装配
        shutil.copy2(HISTORY, self.root / "tools/governance/acceptance_history.py")

        self.write("tests/run.gd", RUN_GD)
        self.write("tools/gate.sh", "#!/usr/bin/env bash\necho gate\n")
        self.write("tests/compatibility/compat_suite.gd", "extends RefCounted\n")
        self.write("addons/gmgf/core/thing.gd", "extends RefCounted\n")
        self.write("docs/features/F001.json", json.dumps(FEATURE, ensure_ascii=False, indent=2))
        self.write("docs/features/F002.json", json.dumps(FEATURE2, ensure_ascii=False, indent=2))
        self.write("docs/evidence/accept-history.json",
                   json.dumps({"meta": {}, "revisions": []}, ensure_ascii=False, indent=2))
        self.write("docs/evidence/feature-baseline.json",
                   json.dumps({"all": 10, "compat": 10}, ensure_ascii=False, indent=2))
        self.write("docs/progress.md", "# progress\n")
        self.write(".gitignore", ".godot/\n*.log\n")
        self.write_index()

        self.git("init", "-q", "-b", "main")
        self.git("config", "core.autocrlf", "false")
        self.git("config", "user.name", "fixture")
        self.git("config", "user.email", "fixture@local")
        self.commit("init")
        rc, out = self.checker("baseline", "--authorized-by", "fixture", "--reason", "init")
        assert rc == 0, out
        self.commit("governance: manifest")
        rc, out = self.checker("seal", "--by", "fixture")
        assert rc == 0, out
        self.commit("governance: seal")

    # --- 基础
    def write_index(self):
        self.write("docs/feature-list.json", json.dumps({
            "meta": {"total_features": 2},
            "features": [
                {"id": "F001", "title": "fixture one", "status": "pending",
                 "depends_on": [], "completed_at": None},
                {"id": "F002", "title": "fixture two", "status": "pending",
                 "depends_on": ["F001"], "completed_at": None},
            ],
        }, ensure_ascii=False, indent=2))

    def write(self, rel, text):
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8", newline="\n")

    def read_json(self, rel):
        return json.loads((self.root / rel).read_text(encoding="utf-8"))

    def git(self, *args):
        p = subprocess.run(["git"] + list(args), cwd=str(self.root),
                           capture_output=True, text=True)
        assert p.returncode == 0, p.stderr
        return p.stdout

    def commit(self, msg):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", msg)

    def status(self, *args):
        p = subprocess.run([sys.executable, str(self.root / "tools/feature_status.py")] + list(args),
                           cwd=str(self.root), capture_output=True, text=True)
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def checker(self, *args):
        p = subprocess.run([sys.executable, str(self.root / "tools/governance/check_guard.py"),
                            args[0], "--repo", str(self.root)] + list(args[1:]),
                           cwd=str(self.root), capture_output=True, text=True)
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def digest(self):
        spec = importlib.util.spec_from_file_location(
            "fsmod", str(self.root / "tools/feature_status.py"))
        mod = importlib.util.module_from_spec(spec)
        assert spec.loader is not None
        spec.loader.exec_module(mod)
        return mod.content_digest()[0]

    def policy(self):
        return self.read_json("tools/governance/policy.json")

    def trusted_manifest(self):
        return self.read_json("tools/governance/trusted.json").get("manifest_sha256")

    # --- 场景
    def make_evidence(self, fid="F001", run_id="r1", all_pass=40, compat_pass=10,
                      digest=None, runner="independent", summary_all=None,
                      skip_all=0, policy_version=None):
        ev = {
            "schema": "gmgf.gate-evidence/1",
            "feature": fid,
            "run_id": run_id,
            "import_exit": 0, "all_exit": 0, "compat_exit": 0,
            "summary_lines": {
                "all": summary_all if summary_all is not None else
                       ["SUMMARY suite=all pass=%d fail=0 skip=%d" % (all_pass, skip_all)],
                "compat": ["SUMMARY suite=compat pass=%d fail=0 skip=0" % compat_pass],
            },
            "runner": runner,
            "candidate_content_digest": digest if digest is not None else self.digest(),
            "policy_version": policy_version or self.policy()["rule_version"],
            "checker_version": "G-001A/2",
            "engine": "4.5.stable.official.876b29033",
            "commands": ["bash tools/gate.sh all compat"],
            "log_paths": [],
            "guard": {"verdict": "ok", "manifest_sha256": self.trusted_manifest()},
        }
        self.write("docs/evidence/gates/%s/%s/evidence.json" % (fid, run_id),
                   json.dumps(ev, ensure_ascii=False, indent=2))
        return ev

    def make_review(self, fid="F001", run_id="r1", digest=None, verdict="pass",
                    reviewed_by="reviewer"):
        rv = {
            "schema": "gmgf.review/1",
            "feature": fid, "run_id": run_id,
            "verdict": verdict, "reviewed_by": reviewed_by,
            "candidate_content_digest": digest if digest is not None else self.digest(),
            "at": "2026-12-06T00:00:00Z",
        }
        self.write("docs/evidence/reviews/%s-%s.json" % (fid, run_id),
                   json.dumps(rv, ensure_ascii=False, indent=2))

    def ready(self, fid="F001", run_id="r1", **kw):
        rc, out = self.status("start", fid, "--by", "scheduler")
        assert rc == 0, out
        self.commit("chore: start %s" % fid)
        rc, out = self.status("await", fid, "--by", "scheduler", "--run-id", run_id)
        assert rc == 0, out
        self.commit("chore: await %s" % fid)
        self.make_evidence(fid, run_id, **kw)
        self.make_review(fid, run_id)

    def cleanup(self):
        shutil.rmtree(str(self.root), ignore_errors=True)


class StateMachineTest(unittest.TestCase):
    def setUp(self):
        self.f = StatusFixture()

    def tearDown(self):
        self.f.cleanup()

    def test_next_returns_first_ready(self):
        rc, out = self.f.status("next")
        self.assertEqual(rc, 0, out)
        self.assertEqual(out.strip(), "F001")

    def test_start_freezes_authorization(self):
        rc, out = self.f.status("start", "F001", "--by", "scheduler")
        self.assertEqual(rc, 0, out)
        self.assertTrue((self.f.root / "docs/evidence/guard/F001-auth.json").exists())
        idx = self.f.read_json("docs/feature-list.json")
        self.assertEqual(idx["features"][0]["status"], "in_progress")
        self.assertTrue(idx["features"][0]["base_commit"])

    def test_start_twice_rejected(self):
        self.f.status("start", "F001", "--by", "scheduler")
        rc, out = self.f.status("start", "F001", "--by", "scheduler")
        self.assertEqual(rc, 10, out)

    def test_start_blocked_by_dependency(self):
        rc, out = self.f.status("start", "F002", "--by", "scheduler")
        self.assertEqual(rc, 10, out)
        self.assertIn("依赖未完成", out)

    def test_await_without_start_rejected(self):
        rc, out = self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.assertEqual(rc, 10, out)

    def test_start_rejects_missing_allowed_paths(self):
        """没 allowed_paths 的任务定义不许冻结：否则实现者跑完一轮才发现什么都没授权。"""
        spec_p = self.f.root / "docs/features/F001.json"
        spec = json.loads(spec_p.read_text(encoding="utf-8"))
        spec.pop("allowed_paths", None)
        spec_p.write_text(json.dumps(spec, ensure_ascii=False, indent=2), encoding="utf-8")
        rc, out = self.f.status("start", "F001", "--by", "scheduler")
        self.assertEqual(rc, 10, out)
        self.assertIn("allowed_paths", out)

    def test_await_requires_run_id(self):
        self.f.status("start", "F001", "--by", "scheduler")
        rc, out = self.f.status("await", "F001", "--by", "scheduler")
        self.assertEqual(rc, 11, out)

    def test_await_rejects_uncommitted_candidate(self):
        self.f.status("start", "F001", "--by", "scheduler")
        self.f.write("addons/gmgf/core/thing.gd", "extends RefCounted\nvar x = 1\n")
        rc, out = self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.assertEqual(rc, 10, out)
        self.assertIn("候选未冻结", out)


class AcceptGuardTest(unittest.TestCase):
    """accept 不得自己宣布通过。"""

    def setUp(self):
        self.f = StatusFixture()
        self.f.status("start", "F001", "--by", "scheduler")
        self.f.commit("chore: start")

    def tearDown(self):
        self.f.cleanup()

    def test_accept_without_await_rejected(self):
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 10, out)
        self.assertIn("未经 await", out)

    def test_accept_without_evidence_rejected(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 11, out)
        self.assertIn("找不到证据", out)

    def test_accept_without_review_rejected(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        self.f.make_evidence()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 13, out)
        self.assertIn("独立审查记录", out)

    def test_accept_with_self_review_rejected(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        self.f.make_evidence()
        self.f.make_review(reviewed_by="codex")
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 13, out)
        self.assertIn("审查者不能是实现者", out)

    def test_implementer_cannot_accept(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        self.f.make_evidence()
        self.f.make_review()
        rc, out = self.f.status("accept", "F001", "--by", "codex",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 13, out)
        self.assertIn("实现者不能自己验收", out)

    def test_evidence_from_another_candidate_rejected(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        self.f.make_evidence(digest="0" * 64)
        self.f.make_review(digest="0" * 64)
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 11, out)
        self.assertIn("另一个候选", out)

    def test_evidence_not_independent_rejected(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        self.f.make_evidence(runner="implementer")
        self.f.make_review()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 11, out)
        self.assertIn("独立运行", out)

    def test_duplicate_summary_rejected(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        self.f.make_evidence(summary_all=["SUMMARY suite=all pass=40 fail=0 skip=0",
                                          "SUMMARY suite=all pass=41 fail=0 skip=0"])
        self.f.make_review()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 11, out)
        self.assertIn("行数为 2", out)

    def test_truncated_summary_rejected(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        self.f.make_evidence(summary_all=["SUMMARY suite=all pass=40 …"])
        self.f.make_review()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 11, out)

    def test_skip_policy_violation_rejected(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        self.f.make_evidence(skip_all=1)
        self.f.make_review()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 11, out)
        self.assertIn("skip", out)

    def test_policy_version_mismatch_rejected(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        self.f.make_evidence(policy_version="OLD/0")
        self.f.make_review()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 11, out)

    def test_below_baseline_delta_rejected_and_state_unchanged(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        self.f.make_evidence(all_pass=25)
        self.f.make_review()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 12, out)
        self.assertIn("未达 baseline", out)
        idx = self.f.read_json("docs/feature-list.json")
        self.assertEqual(idx["features"][0]["status"], "in_progress")
        self.assertEqual(self.f.read_json("docs/evidence/feature-baseline.json")["all"], 10)
        self.assertEqual(len(self.f.read_json("docs/evidence/accept-history.json")["revisions"]), 0)
        fails = list((self.f.root / "docs/evidence/audit").glob("F001-fail-*.json"))
        self.assertTrue(fails, "应写失败诊断日志")

    def test_content_drift_after_await_rejected(self):
        self.f.status("await", "F001", "--by", "scheduler", "--run-id", "r1")
        self.f.commit("chore: await")
        self.f.write("addons/gmgf/core/thing.gd", "extends RefCounted\nvar changed = true\n")
        self.f.commit("chore: sneaky change")
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 14, out)
        self.assertIn("旧证据失效", out)


class TransactionTest(unittest.TestCase):
    def setUp(self):
        self.f = StatusFixture()

    def tearDown(self):
        self.f.cleanup()

    def test_accept_success_writes_history(self):
        self.f.ready()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 0, out)
        idx = self.f.read_json("docs/feature-list.json")
        rec = idx["features"][0]
        self.assertEqual(rec["status"], "done")
        self.assertTrue(rec["tx_id"].startswith("tx-F001-"))
        base = self.f.read_json("docs/evidence/feature-baseline.json")
        self.assertEqual(base["all"], 40)
        self.assertEqual(base["compat"], 10)
        self.assertTrue(base["tx_id"])
        rev = self.f.read_json("docs/evidence/accept-history.json")["revisions"]
        self.assertEqual(len(rev), 1)
        self.assertEqual(rev[0]["tx_id"], rec["tx_id"])
        self.assertEqual(rev[0]["after"]["all"], 40)
        self.assertTrue(rev[0]["candidate_content_digest"])
        self.assertIn("identity_note", rev[0])
        self.assertFalse((self.f.root / "docs/evidence/audit/intent.json").exists())
        self.assertIn("验收通过", self.f.git("log", "--oneline", "-1"))

    def test_concurrent_accept_paused(self):
        self.f.ready()
        self.f.write("docs/evidence/audit/intent.json",
                     json.dumps({"tx_id": "tx-x", "feature": "F001", "phase": "prepared"}))
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 9, out)

    def test_no_commit_then_resume(self):
        self.f.ready()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1", "--no-commit")
        self.assertEqual(rc, 0, out)
        self.assertTrue((self.f.root / "docs/evidence/audit/intent.json").exists())
        rc, out = self.f.status("next")
        self.assertEqual(rc, 9, out)
        rc, out = self.f.status("recover", "--resume")
        self.assertEqual(rc, 0, out)
        self.assertFalse((self.f.root / "docs/evidence/audit/intent.json").exists())
        rc, out = self.f.status("recover", "--resume")
        self.assertEqual(rc, 0, out)
        self.assertIn("noop", out)

    def test_commit_failure_recoverable(self):
        self.f.ready()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1",
                                "--commit-cmd", "exit 1")
        self.assertEqual(rc, 15, out)
        intent = self.f.read_json("docs/evidence/audit/intent.json")
        self.assertEqual(intent["phase"], "commit_failed")
        rc, out = self.f.status("recover", "--resume")
        self.assertEqual(rc, 0, out)
        self.assertFalse((self.f.root / "docs/evidence/audit/intent.json").exists())

    def test_rollback_restores_everything_and_is_idempotent(self):
        self.f.ready()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1", "--no-commit")
        self.assertEqual(rc, 0, out)
        rc, out = self.f.status("recover", "--rollback")
        self.assertEqual(rc, 0, out)
        idx = self.f.read_json("docs/feature-list.json")
        self.assertEqual(idx["features"][0]["status"], "in_progress")
        self.assertTrue(idx["features"][0]["awaiting_review"])
        self.assertNotIn("tx_id", idx["features"][0])
        self.assertEqual(self.f.read_json("docs/evidence/feature-baseline.json")["all"], 10)
        self.assertEqual(len(self.f.read_json("docs/evidence/accept-history.json")["revisions"]), 0)
        rc, out = self.f.status("recover", "--rollback")
        self.assertEqual(rc, 0, out)
        self.assertIn("noop", out)

    def test_audit_ok_and_pause(self):
        rc, out = self.f.status("audit")
        self.assertEqual(rc, 0, out)
        self.assertIn("AUDIT OK", out)
        self.f.write("docs/evidence/audit/intent.json",
                     json.dumps({"tx_id": "tx-y", "feature": "F001", "phase": "written"}))
        rc, out = self.f.status("audit")
        self.assertEqual(rc, 9, out)

    def test_history_not_invalidated_by_later_changes(self):
        self.f.ready()
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "r1")
        self.assertEqual(rc, 0, out)
        self.f.write("addons/gmgf/core/thing.gd", "extends RefCounted\nvar later = 1\n")
        self.f.commit("feat: 后续 Feature 正常修改代码")
        rc, out = self.f.status("audit")
        self.assertEqual(rc, 0, out)
        rev = self.f.read_json("docs/evidence/accept-history.json")["revisions"]
        self.assertEqual(len(rev), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
