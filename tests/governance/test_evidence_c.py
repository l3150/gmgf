#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""G-001C 测试：独立门禁证据生成、run_id 绑定、内容漂移、落盘失败、CI/本地比对。

运行：python tests/governance/test_evidence_c.py
fixture 里的 tools/gate.sh 是**明确标注的假门禁**（只用于验证证据管线），
不代表真实证据链；真实链路在仓库上用 `python tools/governance/gate_evidence.py produce` 验证。
"""

import hashlib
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
EVIDENCE = REPO / "tools" / "governance" / "gate_evidence.py"
POLICY = REPO / "tools" / "governance" / "policy.json"
STATUS = REPO / "tools" / "feature_status.py"
# G-021-A：audit 的判据模块必须与真实仓库同形装配，否则 fixture 会让 audit 因「判据缺失」fail-closed
HISTORY = REPO / "tools" / "governance" / "acceptance_history.py"

STUB_GATE = r"""#!/usr/bin/env bash
set -u
MODE=ok
[ -f docs/gate_mode ] && MODE=$(cat docs/gate_mode)
echo "[import] exit=0"
if [ "$MODE" = "modify" ]; then
  printf 'extends RefCounted\nvar mutated = 1\n' > addons/gmgf/core/thing.gd
fi
if [ "$MODE" = "ids" ] || [ "$MODE" = "ids_unattributed" ]; then
  echo "[all] exit=0 SUMMARY suite=all pass=42 fail=0 skip=0"
  echo "[all] TESTID NT-01"
  echo "[all] TESTID NT-02"
  echo "[all] TESTID NT-03"
  if [ "$MODE" = "ids_unattributed" ]; then echo "TESTID NT-99"; fi
  echo "[compat] exit=0 SUMMARY suite=compat pass=10 fail=0 skip=0"
  echo "[compat] TESTID CT-01"
  echo "GATE OK"
  exit 0
fi
if [ "$MODE" = "fail" ]; then
  echo "[all] exit=1 SUMMARY suite=all pass=39 fail=1 skip=0"
  echo "[compat] exit=0 SUMMARY suite=compat pass=10 fail=0 skip=0"
  echo "FAIL"
  exit 1
fi
if [ "$MODE" = "dup" ]; then
  echo "[all] exit=0 SUMMARY suite=all pass=40 fail=0 skip=0"
  echo "[all] exit=0 SUMMARY suite=all pass=40 fail=0 skip=0"
else
  echo "[all] exit=0 SUMMARY suite=all pass=40 fail=0 skip=0"
fi
echo "[compat] exit=0 SUMMARY suite=compat pass=10 fail=0 skip=0"
echo "GATE OK"
exit 0
"""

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


# === PROTOCOL:record BEGIN ===
func _record(condition: bool, observation: String) -> void:
	pass
# === PROTOCOL:record END ===
"""


# 测试专用引擎替身：证据管线必须与宿主机 Godot 解耦（CI 上没有本机 Windows 固定路径）。
# 版本串刻意取宿主不会输出的 4.5.999.0-fixture，用于断言"确实命中替身"而非静默回落。
# 替身只存在于仓外临时目录，绝不进入 fixture 仓、docs/evidence 或正式证据链；
# 真实门禁仍使用真实引擎与真实版本号。
STUB_ENGINE_VERSION = "4.5.999.0-fixture"
STUB_ENGINE_POSIX = "#!/bin/sh\nprintf '%s\\n' " + STUB_ENGINE_VERSION + "\n"
STUB_ENGINE_NT = "@echo off\r\necho " + STUB_ENGINE_VERSION + "\r\n"


class Fixture(object):
    def __init__(self):
        # 引擎替身：Linux 用带执行位的 LF shell 脚本，Windows 用 .cmd 包装器（均已实测可直接执行）。
        self.engine_dir = Path(tempfile.mkdtemp(prefix="gmgf-engine-stub-"))
        stub = self.engine_dir / ("fake_godot.cmd" if os.name == "nt" else "fake_godot.sh")
        stub.write_text(STUB_ENGINE_NT if os.name == "nt" else STUB_ENGINE_POSIX,
                        encoding="utf-8", newline="")
        if os.name != "nt":
            os.chmod(str(stub), 0o755)
        # 独立环境字典注入，不污染全局 os.environ
        # 必须剔除父环境里的 GITHUB_*：CI 上 GITHUB_SHA 恒存在，继承下来会让 _ci_workflow 取到
        # 真实提交号而不是夹具提交号 → 在 Actions 里 5 个用例红、本地却全绿（预演曾因此漏检）。
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GITHUB_")}
        self.env.update(GODOT_BIN=str(stub),
                        # CI 证据必须绑定真实运行，测试里注入同形变量（GITHUB_SHA 留给 _ci_workflow 退回 commit）
                        GITHUB_REPOSITORY="fixture/gmgf", GITHUB_WORKFLOW="gate",
                        GITHUB_RUN_ID="100001", GITHUB_RUN_ATTEMPT="1",
                        GITHUB_JOB="gate", GITHUB_REF="refs/heads/main")
        self.root = Path(tempfile.mkdtemp(prefix="gmgf-evidence-"))
        for rel in ("tools/governance", "docs/features", "docs/evidence", "addons/gmgf/core",
                    "tests/compatibility"):
            (self.root / rel).mkdir(parents=True, exist_ok=True)
        for src, dst in ((CHECKER, "tools/governance/check_guard.py"),
                         (EVIDENCE, "tools/governance/gate_evidence.py"),
                         (POLICY, "tools/governance/policy.json"),
                         (HISTORY, "tools/governance/acceptance_history.py"),
                         (STATUS, "tools/feature_status.py")):
            shutil.copy2(src, self.root / dst)
        # 替身门禁只跑 all=40 / compat=10 条：把 policy 的下限按同一量级缩放，
        # 否则「通过数低于 policy 下限」这条 CI 校验会把所有合法用例判红。
        pol_path = self.root / "tools/governance/policy.json"
        pol = json.loads(pol_path.read_text(encoding="utf-8"))
        pol["governance_gate"] = {"min_all": 40, "min_compat": 10,
                                  "notes": "fixture：替身门禁量级"}
        pol_path.write_text(json.dumps(pol, ensure_ascii=False, indent=2), encoding="utf-8")

        self.write("tools/gate.sh", STUB_GATE)
        self.write("tests/run.gd", RUN_GD)
        self.write("tests/compatibility/compat_suite.gd", "extends RefCounted\n")
        self.write("addons/gmgf/core/thing.gd", "extends RefCounted\n")
        self.write("docs/features/F001.json", json.dumps({
            "id": "F001", "title": "fixture", "acceptance_criteria": ["A1"],
            "contract_version": "PLAN-1.1",
            "allowed_paths": ["addons/gmgf/core/**", "docs/features/F001.json"],
        }, ensure_ascii=False, indent=2))
        self.write("docs/feature-list.json", json.dumps({
            "meta": {"total_features": 1},
            "features": [{"id": "F001", "title": "fixture", "status": "pending",
                          "depends_on": [], "completed_at": None}],
        }, ensure_ascii=False, indent=2))
        self.write("docs/evidence/accept-history.json",
                   json.dumps({"meta": {}, "revisions": []}, indent=2))
        self.write("docs/evidence/feature-baseline.json",
                   json.dumps({"all": 10, "compat": 10}, indent=2))
        self.write("docs/progress.md", "# p\n")
        self.write(".gitignore", ".godot/\n*.log\n")

        self.git("init", "-q", "-b", "main")
        self.git("config", "core.autocrlf", "false")
        self.git("config", "user.name", "fixture")
        self.git("config", "user.email", "fixture@local")
        self.commit("init")
        self.checker("baseline", "--authorized-by", "fixture", "--reason", "init")
        self.commit("manifest")
        self.checker("seal", "--by", "fixture")
        self.commit("seal")

    def write(self, rel, text):
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8", newline="\n")

    def git(self, *args):
        p = subprocess.run(["git"] + list(args), cwd=str(self.root), capture_output=True, text=True)
        assert p.returncode == 0, p.stderr
        return p.stdout

    def commit(self, msg):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", msg)

    def checker(self, *args):
        p = subprocess.run([sys.executable, str(self.root / "tools/governance/check_guard.py"),
                            args[0], "--repo", str(self.root)] + list(args[1:]),
                           cwd=str(self.root), capture_output=True, text=True, env=self.env)
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def produce(self, *args, env=None):
        p = subprocess.run([sys.executable, str(self.root / "tools/governance/gate_evidence.py"),
                            "produce"] + list(args),
                           cwd=str(self.root), capture_output=True, text=True,
                           env=dict(self.env, **(env or {})))
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def check(self, evidence_path):
        p = subprocess.run([sys.executable, str(self.root / "tools/governance/gate_evidence.py"),
                            "check", "--evidence", str(evidence_path)],
                           cwd=str(self.root), capture_output=True, text=True, env=self.env)
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def query(self, *args):
        p = subprocess.run([sys.executable, str(self.root / "tools/governance/gate_evidence.py"),
                            "query"] + list(args),
                           cwd=str(self.root), capture_output=True, text=True, env=self.env)
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def tree_snapshot(self):
        """docs/evidence 下每个文件的 (sha256, mtime_ns)：证明只读接口一个字节都没写。"""
        base = self.root / "docs/evidence"
        out = {}
        for p in sorted(base.rglob("*")):
            if p.is_file():
                out[str(p.relative_to(self.root)).replace("\\", "/")] = (
                    hashlib.sha256(p.read_bytes()).hexdigest(), p.stat().st_mtime_ns)
        return out

    def status(self, *args):
        p = subprocess.run([sys.executable, str(self.root / "tools/feature_status.py")] + list(args),
                           cwd=str(self.root), capture_output=True, text=True, env=self.env)
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def evidence(self, feature, run_id):
        p = self.root / "docs/evidence/gates" / feature / run_id / "evidence.json"
        return json.loads(p.read_text(encoding="utf-8"))

    def ci_evidence_path(self, run_id):
        return self.root / "docs/evidence/ci" / run_id / "evidence.json"

    def check_ci(self, evidence_path):
        p = subprocess.run([sys.executable, str(self.root / "tools/governance/gate_evidence.py"),
                            "check-ci", "--evidence", str(evidence_path)],
                           cwd=str(self.root), capture_output=True, text=True, env=self.env)
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def compare(self, local, ci):
        p = subprocess.run([sys.executable, str(self.root / "tools/governance/gate_evidence.py"),
                            "compare", "--local", str(local), "--ci", str(ci)],
                           cwd=str(self.root), capture_output=True, text=True, env=self.env)
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def cleanup(self):
        shutil.rmtree(str(self.root), ignore_errors=True)
        shutil.rmtree(str(self.engine_dir), ignore_errors=True)


class EvidenceTest(unittest.TestCase):
    def setUp(self):
        self.f = Fixture()

    def tearDown(self):
        self.f.cleanup()

    def test_produce_success_records_binding(self):
        rc, out = self.f.produce("--feature", "F001", "--run-id", "r1", "--runner-id", "reviewer")
        self.assertEqual(rc, 0, out)
        ev = self.f.evidence("F001", "r1")
        self.assertEqual(ev["schema"], "gmgf.gate-evidence/1")
        self.assertEqual(ev["run_id"], "r1")
        self.assertEqual(ev["runner"], "independent")
        self.assertEqual(ev["runner_id"], "reviewer")
        self.assertEqual(ev["content_digest_before"], ev["content_digest_after"])
        self.assertFalse(ev["content_changed_during_run"])
        self.assertEqual(ev["all_exit"], 0)
        self.assertEqual(ev["compat_exit"], 0)
        self.assertEqual(ev["summary_lines"]["all"],
                         ["SUMMARY suite=all pass=40 fail=0 skip=0"])
        self.assertEqual(ev["policy_version"], "G-001B/2")
        self.assertEqual(ev["guard"]["verdict"], "ok")
        self.assertTrue(ev["guard"]["manifest_sha256"])
        self.assertIn("task_auth", ev)
        for rel in ev["log_paths"]:
            p = self.f.root / rel
            self.assertTrue(p.exists() and p.stat().st_size > 0, rel)

    def test_candidate_binding_recorded(self):
        rc, out = self.f.produce("--feature", "F001", "--run-id", "c1")
        self.assertEqual(rc, 0, out)
        ev = self.f.evidence("F001", "c1")
        cand = ev["candidate"]
        head = self.f.git("rev-parse", "HEAD").strip()
        tree = self.f.git("rev-parse", "HEAD^{tree}").strip()
        self.assertEqual(cand["commit"], head)
        self.assertEqual(cand["tree"], tree)
        self.assertEqual(cand["contract_version"], "PLAN-1.1")
        self.assertEqual(cand["dirty"], [])
        rc, out = self.f.check(self.f.root / "docs/evidence/gates/F001/c1/evidence.json")
        self.assertEqual(rc, 0, out)
        self.assertIn("OK candidate=", out)

    def test_missing_contract_version_rejected(self):
        self.f.write("docs/features/F001.json", json.dumps({
            "id": "F001", "title": "fixture", "acceptance_criteria": ["A1"],
            "allowed_paths": ["addons/gmgf/core/**"],
        }, ensure_ascii=False, indent=2))
        self.f.commit("drop contract_version")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "c2")
        self.assertEqual(rc, 2, out)
        self.assertIn("candidate.contract_version 缺失", out)
        self.assertFalse((self.f.root / "docs/evidence/gates/F001/c2/evidence.json").exists())

    def test_dirty_candidate_recorded_not_hidden(self):
        self.f.write("addons/gmgf/core/thing.gd", "extends RefCounted\nvar uncommitted = 1\n")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "c3")
        self.assertEqual(rc, 0, out)
        ev = self.f.evidence("F001", "c3")
        self.assertIn("addons/gmgf/core/thing.gd", ev["candidate"]["dirty"])
        rc, out = self.f.check(self.f.root / "docs/evidence/gates/F001/c3/evidence.json")
        self.assertEqual(rc, 2, out)
        self.assertIn("未提交改动", out)

    def _rewrite(self, run_id, mutator):
        path = self.f.root / ("docs/evidence/gates/F001/%s/evidence.json" % run_id)
        ev = json.loads(path.read_text(encoding="utf-8"))
        mutator(ev)
        path.write_text(json.dumps(ev, ensure_ascii=False, indent=2), encoding="utf-8")
        return path

    def test_empty_candidate_container_is_invalid_not_legacy(self):
        self.f.produce("--feature", "F001", "--run-id", "e1")
        path = self._rewrite("e1", lambda ev: ev.__setitem__("candidate", {}))
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("禁止回落豁免", out)

    def test_null_candidate_is_invalid_not_legacy(self):
        self.f.produce("--feature", "F001", "--run-id", "e2")
        path = self._rewrite("e2", lambda ev: ev.__setitem__("candidate", None))
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)

    def test_missing_evidence_file_fails(self):
        rc, out = self.f.check(self.f.root / "docs/evidence/gates/F001/none/evidence.json")
        self.assertEqual(rc, 2, out)
        self.assertIn("不存在", out)

    def test_nonzero_suite_exit_invalidates(self):
        self.f.produce("--feature", "F001", "--run-id", "e3")
        path = self._rewrite("e3", lambda ev: ev.__setitem__("all_exit", 1))
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("all_exit=1", out)

    def test_content_changed_during_run_invalidates(self):
        self.f.produce("--feature", "F001", "--run-id", "e4")
        path = self._rewrite("e4", lambda ev: ev.__setitem__("content_changed_during_run", True))
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("content_changed_during_run", out)

    def test_contract_version_mismatch_invalidates(self):
        self.f.produce("--feature", "F001", "--run-id", "e5")
        path = self._rewrite("e5", lambda ev: ev["candidate"].__setitem__("contract_version", "PLAN-0.9"))
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("PLAN-0.9", out)

    def test_commit_outside_history_invalidates(self):
        self.f.produce("--feature", "F001", "--run-id", "e6")
        tree = self.f.git("rev-parse", "HEAD^{tree}").strip()
        dangling = self.f.git("-c", "user.name=t", "-c", "user.email=t@t",
                             "commit-tree", tree, "-m", "dangling").strip()
        def mut(ev):
            ev["candidate"]["commit"] = dangling
        path = self._rewrite("e6", mut)
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("不是当前 HEAD 的祖先", out)

    def test_missing_required_keys_are_not_exempt(self):
        for i, key in enumerate(("feature", "all_exit", "content_changed_during_run",
                                 "content_digest_before", "guard", "schema")):
            run_id = "m%d" % i
            self.f.produce("--feature", "F001", "--run-id", run_id)
            path = self._rewrite(run_id, lambda ev, k=key: ev.pop(k, None))
            rc, out = self.f.check(path)
            self.assertEqual(rc, 2, "%s 缺键被放行：%s" % (key, out))
            self.assertIn("缺少必填字段", out)

    def test_type_confusion_is_rejected(self):
        cases = [("all_exit", "1"), ("all_exit", True), ("content_changed_during_run", "false"),
                 ("schema", "gmgf.gate-evidence/0"), ("guard", {"exit": 1, "verdict": "ok"}),
                 ("guard", {"exit": 0, "verdict": "fail"}), ("summary_lines", [])]
        for i, (key, value) in enumerate(cases):
            run_id = "t%d" % i
            self.f.produce("--feature", "F001", "--run-id", run_id)
            path = self._rewrite(run_id, lambda ev, k=key, v=value: ev.__setitem__(k, v))
            rc, out = self.f.check(path)
            self.assertEqual(rc, 2, "%s=%r 被放行：%s" % (key, value, out))

    def test_digest_mismatch_is_rejected(self):
        self.f.produce("--feature", "F001", "--run-id", "d1")
        path = self._rewrite("d1", lambda ev: ev.__setitem__("content_digest_after", "0" * 64))
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("≠", out)

    def test_value_level_fail_open_closed(self):
        cases = [("feature", None), ("feature", ""), ("feature", "F999"), ("feature", ["F064"]),
                 ("gate_exit", 9)]
        for i, (key, value) in enumerate(cases):
            run_id = "v%d" % i
            self.f.produce("--feature", "F001", "--run-id", run_id)
            path = self._rewrite(run_id, lambda ev, k=key, v=value: ev.__setitem__(k, v))
            rc, out = self.f.check(path)
            self.assertEqual(rc, 2, "%s=%r 被放行：%s" % (key, value, out))

    def test_unknown_feature_cannot_skip_contract_check(self):
        self.f.produce("--feature", "F001", "--run-id", "u1")
        def mut(ev):
            ev["feature"] = "F999"
            ev["candidate"]["contract_version"] = "BOGUS-9.9"
        path = self._rewrite("u1", mut)
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("任务文件不存在", out)

    def test_missing_dirty_key_is_rejected(self):
        self.f.produce("--feature", "F001", "--run-id", "k1")
        path = self._rewrite("k1", lambda ev: ev["candidate"].pop("dirty", None))
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("dirty 缺失", out)

    def test_non_hex_digest_is_rejected(self):
        self.f.produce("--feature", "F001", "--run-id", "h1")
        path = self._rewrite("h1", lambda ev: ev.__setitem__("content_digest_before", "z" * 64))
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("十六进制", out)

    def test_run_id_must_match_directory(self):
        self.f.produce("--feature", "F001", "--run-id", "r1")
        path = self._rewrite("r1", lambda ev: ev.__setitem__("run_id", "other"))
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("不一致", out)

    def test_short_and_symbolic_commit_forms_rejected(self):
        for i, value in enumerate(("0e05ca0", "HEAD", "HEAD~1")):
            run_id = "s%d" % i
            self.f.produce("--feature", "F001", "--run-id", run_id)
            path = self._rewrite(run_id, lambda ev, v=value: ev["candidate"].__setitem__("commit", v))
            rc, out = self.f.check(path)
            self.assertEqual(rc, 2, "%r 被放行：%s" % (value, out))

    def test_guard_manifest_must_match_current_seal(self):
        self.f.produce("--feature", "F001", "--run-id", "g1")
        path = self._rewrite("g1", lambda ev: ev["guard"].__setitem__("manifest_sha256", "a" * 64))
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("封印", out)

    def test_shape_fields_checked(self):
        cases = [("at", "2026-12-07 15:04:31"), ("policy_version", "G-999/9"),
                 ("checker_version", "G-000A/1"), ("engine", ""), ("engine", 4.5)]
        for i, (key, value) in enumerate(cases):
            run_id = "p%d" % i
            self.f.produce("--feature", "F001", "--run-id", run_id)
            path = self._rewrite(run_id, lambda ev, k=key, v=value: ev.__setitem__(k, v))
            rc, out = self.f.check(path)
            self.assertEqual(rc, 2, "%s=%r 被放行：%s" % (key, value, out))

    def test_produce_rejects_feature_outside_naming_scheme(self):
        for feature in ("../../tmp/x", "C:/dsh/gmgf/docs/features/F001", "\\\\srv\\share\\x",
                        "F001/../F002", ""):
            rc, out = self.f.produce("--feature", feature, "--run-id", "bad1")
            self.assertEqual(rc, 2, "%r 被放行：%s" % (feature, out))
        self.assertFalse((self.f.root / "docs/evidence/gates").joinpath("..").resolve()
                         .joinpath("tmp").exists())

    def test_produce_rejects_run_id_with_path_parts(self):
        for run_id in ("../escape", "a/b", "..", "."):
            rc, out = self.f.produce("--feature", "F001", "--run-id", run_id)
            self.assertEqual(rc, 2, "%r 被放行：%s" % (run_id, out))

    def test_produce_rejects_unknown_feature(self):
        rc, out = self.f.produce("--feature", "F999", "--run-id", "n1")
        self.assertEqual(rc, 2, out)
        self.assertIn("任务文件不存在", out)

    # --- B-L02: suites[] 与 gates.ids_sha256 ---

    def test_suites_recorded_with_counts_and_definition_digest(self):
        import hashlib
        rc, out = self.f.produce("--feature", "F001", "--run-id", "su1")
        self.assertEqual(rc, 0, out)
        ev = json.loads((self.f.root / "docs/evidence/gates/F001/su1/evidence.json")
                        .read_text(encoding="utf-8"))
        suites = ev["suites"]
        self.assertEqual([s["name"] for s in suites], ["all", "compat"])
        self.assertEqual([s["assertions"] for s in suites], [40, 10])
        self.assertEqual([s["result"] for s in suites], ["pass", "pass"])
        want = hashlib.sha256((self.f.root / "tests/run.gd").read_bytes()).hexdigest()
        for rec in suites:
            self.assertEqual(rec["definition_sha256"], want)
            self.assertTrue(rec["version"].startswith("run.gd@"))
            self.assertIsNone(rec["ids_sha256"])
            self.assertTrue(rec["ids_unavailable"])
        self.assertIsNone(ev["gates"]["ids_sha256"])
        self.assertTrue(ev["gates"]["ids_unavailable"])
        self.assertEqual(ev["gates"]["min_compat"], 10)
        self.assertEqual(ev["gates"]["suites"], ["all", "compat"])

    def test_ids_digest_from_testid_lines_is_sorted_and_deduped(self):
        sys.path.insert(0, str(REPO / "tools" / "governance"))
        import gate_evidence as ge
        text = ("[all] exit=0 SUMMARY suite=all pass=3 fail=0 skip=0\n"
                "[all] TESTID NT-34\n[all] TESTID NT-33\n[all] TESTID NT-33\n"
                "TESTID NT-99\n"
                "[compat] exit=0 SUMMARY suite=compat pass=10 fail=0 skip=0\n")
        suites = ge.suite_records(text)
        want = ge.ids_sha256(["NT-33", "NT-34"])
        self.assertEqual(suites[0]["ids_sha256"], want)
        self.assertEqual(suites[0]["ids_count"], 2)
        self.assertEqual(suites[0]["assertions"], 3)          # 断言数独立于标识数
        self.assertFalse(suites[0]["ids_unavailable"])
        self.assertTrue(suites[1]["ids_unavailable"])
        g = ge.gates_record(suites, ge.unattributed_count(text))
        self.assertEqual(g["ids_sha256"], want)
        self.assertEqual(g["unattributed_ids"], 1)        # 无套件前缀的标识只计数，不猜归属

    def test_check_rejects_fake_or_inconsistent_ids_digest(self):
        self.f.produce("--feature", "F001", "--run-id", "su2")
        bad = [
            lambda ev: ev["suites"][0].__setitem__("ids_sha256", "a" * 64),
            lambda ev: ev["suites"][0].update({"ids_sha256": None, "ids_unavailable": False}),
            lambda ev: (ev["suites"][0].update({"ids_sha256": "b" * 64, "ids_unavailable": False,
                                                "test_ids": ["NT-1"], "ids_count": 1,
                                                "assertions": 1})),
        ]
        for i, mut in enumerate(bad):
            run_id = "bad%d" % i
            self.f.produce("--feature", "F001", "--run-id", run_id)
            path = self._rewrite(run_id, mut)
            rc, out = self.f.check(path)
            self.assertEqual(rc, 2, "%d 号变形被放行：%s" % (i, out))

    def test_definition_digest_is_line_ending_stable(self):
        sys.path.insert(0, str(REPO / "tools" / "governance"))
        import gate_evidence as ge
        tmp = Path(self.f.root) / "digest-probe"
        tmp.mkdir()
        lf = tmp / "lf.gd"
        crlf = tmp / "crlf.gd"
        lf.write_bytes(b"a\nb\nc\n")
        crlf.write_bytes(b"a\r\nb\r\nc\r\n")
        self.assertEqual(ge.sha256_normalized(lf), ge.sha256_normalized(crlf))

    def test_check_rejects_null_gates_ids_when_suite_has_ids(self):
        self.f.produce("--feature", "F001", "--run-id", "g2")
        digest = "c" * 64

        def mut(ev):
            rec = ev["suites"][0]
            rec.update({"test_ids": ["NT-1"], "ids_count": 1,
                        "ids_sha256": __import__("hashlib").sha256(b"NT-1").hexdigest(),
                        "ids_unavailable": False})
        path = self._rewrite("g2", mut)
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("gates.ids_sha256", out)

    def test_check_rejects_empty_set_fingerprint(self):
        self.f.produce("--feature", "F001", "--run-id", "e3")
        empty = __import__("hashlib").sha256(b"").hexdigest()
        for i, mut in enumerate((
                lambda ev: ev["gates"].update({"ids_sha256": empty, "ids_unavailable": False}),
                lambda ev: ev["suites"][0].update({"ids_sha256": empty, "ids_unavailable": False,
                                                   "test_ids": [], "ids_count": 0}))):
            run_id = "emp%d" % i
            self.f.produce("--feature", "F001", "--run-id", run_id)
            path = self._rewrite(run_id, mut)
            rc, out = self.f.check(path)
            self.assertEqual(rc, 2, "%d 号空集指纹被放行：%s" % (i, out))

    def test_check_rejects_omitted_or_inconsistent_suite_keys(self):
        cases = [
            lambda ev: ev["suites"][0].pop("ids_sha256"),
            lambda ev: ev["suites"][0].__setitem__("version", "run.gd@deadbeef0000"),
            lambda ev: ev["suites"][0].__setitem__("assertions", 41),
            lambda ev: ev["suites"][0].__setitem__("pass", "40"),
            lambda ev: ev["suites"][0].__setitem__("definition_sha256", "0" * 64),
            lambda ev: ev["gates"].__setitem__("min_compat", 11),
            lambda ev: ev["gates"].__setitem__("suites", ["all"]),
            lambda ev: ev["gates"].pop("unattributed_ids"),
        ]
        for i, mut in enumerate(cases):
            run_id = "sk%d" % i
            self.f.produce("--feature", "F001", "--run-id", run_id)
            path = self._rewrite(run_id, mut)
            rc, out = self.f.check(path)
            self.assertEqual(rc, 2, "%d 号变形被放行：%s" % (i, out))

    def test_unattributed_ids_not_silently_dropped(self):
        sys.path.insert(0, str(REPO / "tools" / "governance"))
        import gate_evidence as ge
        text = ("[all] exit=0 SUMMARY suite=all pass=1 fail=0 skip=0\n"
                "[probe] TESTID NT-77\nTESTID NT-88\n")
        suites = ge.suite_records(text)
        self.assertEqual(ge.unattributed_count(text), 2)
        self.assertTrue(suites[0]["ids_unavailable"])

    def test_check_requires_suites_and_gates(self):
        for i, key in enumerate(("suites", "gates")):
            run_id = "miss%d" % i
            self.f.produce("--feature", "F001", "--run-id", run_id)
            path = self._rewrite(run_id, lambda ev, k=key: ev.pop(k))
            rc, out = self.f.check(path)
            self.assertEqual(rc, 2, "%s 缺键被放行" % key)
        self.f.produce("--feature", "F001", "--run-id", "empty")
        path = self._rewrite("empty", lambda ev: ev.__setitem__("suites", []))
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)

    def test_legacy_evidence_without_candidate_is_marked_not_backfilled(self):
        legacy = self.f.root / "docs/evidence/gates/F001/old/evidence.json"
        legacy.parent.mkdir(parents=True, exist_ok=True)
        legacy.write_text(json.dumps({"schema": "gmgf.gate-evidence/1", "feature": "F001",
                                      "run_id": "old"}), encoding="utf-8")
        rc, out = self.f.check(legacy)
        self.assertEqual(rc, 0, out)
        self.assertIn("LEGACY", out)
        self.assertIn("historical_legacy", out)

    def test_check_detects_tampered_tree(self):
        self.f.produce("--feature", "F001", "--run-id", "c4")
        path = self.f.root / "docs/evidence/gates/F001/c4/evidence.json"
        ev = json.loads(path.read_text(encoding="utf-8"))
        ev["candidate"]["tree"] = "0" * 40
        path.write_text(json.dumps(ev, ensure_ascii=False, indent=2), encoding="utf-8")
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("actual tree", out.replace("实际树", "actual tree"))

    def test_duplicate_run_id_is_idempotent_not_rejected(self):
        """B-L04 改判：同 run_id 重放是幂等返回，不是拒绝（拒绝留给 --force）。"""
        rc, out = self.f.produce("--feature", "F001", "--run-id", "r1")
        self.assertEqual(rc, 0, out)
        rc, out = self.f.produce("--feature", "F001", "--run-id", "r1")
        self.assertEqual(rc, 0, out)
        self.assertIn("IDEMPOTENT", out)
        # 不同 run_id 仍是正常新记录
        rc, out = self.f.produce("--feature", "F001", "--run-id", "r1b")
        self.assertEqual(rc, 0, out)
        self.assertIn("EVIDENCE", out)

    def test_content_change_during_run_invalidates(self):
        self.f.write("docs/gate_mode", "modify")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "r2")
        self.assertEqual(rc, 3, out)
        ev = self.f.evidence("F001", "r2")
        self.assertTrue(ev["content_changed_during_run"])
        self.assertNotEqual(ev["content_digest_before"], ev["content_digest_after"])

    def test_gate_failure_recorded_but_not_passing(self):
        self.f.write("docs/gate_mode", "fail")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "r3")
        self.assertEqual(rc, 6, out)
        ev = self.f.evidence("F001", "r3")
        self.assertEqual(ev["gate_exit"], 1)
        self.assertEqual(ev["all_exit"], 1)
        self.assertIn("fail=1", ev["summary_lines"]["all"][0])

    def test_tampered_guard_blocks_evidence(self):
        self.f.write("tools/gate.sh", STUB_GATE + "\n# tampered\n")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "r4")
        self.assertEqual(rc, 7, out)
        self.assertIn("guard 未通过", out)

    def test_evidence_write_failure_exits_nonzero(self):
        d = self.f.root / "docs/evidence/gates/F001/r5"
        d.parent.mkdir(parents=True, exist_ok=True)
        d.write_text("not a directory", encoding="utf-8")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "r5")
        self.assertEqual(rc, 4, out)
        self.assertIn("无法保存", out)

    def test_duplicate_summary_is_kept_raw_for_consumer(self):
        self.f.write("docs/gate_mode", "dup")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "r6")
        self.assertEqual(rc, 0, out)  # 生成器不判门禁语义，交给验收方
        ev = self.f.evidence("F001", "r6")
        self.assertEqual(len(ev["summary_lines"]["all"]), 2)

    def test_compare_identical_and_different(self):
        self.f.produce("--feature", "F001", "--run-id", "a")
        self.f.produce("--feature", "F001", "--run-id", "b")
        a = str(self.f.root / "docs/evidence/gates/F001/a/evidence.json")
        b = str(self.f.root / "docs/evidence/gates/F001/b/evidence.json")
        p = subprocess.run([sys.executable, str(self.f.root / "tools/governance/gate_evidence.py"),
                            "compare", "--local", a, "--ci", b], capture_output=True, text=True)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn("COMPARE OK", p.stdout)

        eb = self.f.evidence("F001", "b")
        eb["policy_version"] = "OLD/0"
        eb["summary_lines"]["all"] = ["SUMMARY suite=all pass=41 fail=0 skip=0"]
        (self.f.root / "docs/evidence/gates/F001/b/evidence.json").write_text(
            json.dumps(eb), encoding="utf-8")
        p = subprocess.run([sys.executable, str(self.f.root / "tools/governance/gate_evidence.py"),
                            "compare", "--local", a, "--ci", b], capture_output=True, text=True)
        self.assertEqual(p.returncode, 1, p.stdout)
        self.assertIn("COMPARE DIFF", p.stdout)
        self.assertIn("policy_version", p.stdout)

    def test_end_to_end_evidence_then_accept(self):
        rc, out = self.f.status("start", "F001", "--by", "scheduler")
        self.assertEqual(rc, 0, out)
        self.f.commit("start")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "e2e", "--runner-id", "reviewer")
        self.assertEqual(rc, 0, out)
        self.f.commit("evidence")
        rc, out = self.f.status("await", "F001", "--by", "scheduler", "--run-id", "e2e")
        self.assertEqual(rc, 0, out)
        self.f.commit("await")
        digest = self.f.evidence("F001", "e2e")["candidate_content_digest"]
        self.f.write("docs/evidence/reviews/F001-e2e.json", json.dumps({
            "schema": "gmgf.review/1", "feature": "F001", "run_id": "e2e",
            "verdict": "pass", "reviewed_by": "reviewer",
            "candidate_content_digest": digest, "at": "2026-12-06T00:00:00Z",
        }, indent=2))
        rc, out = self.f.status("accept", "F001", "--by", "reviewer",
                                "--implemented-by", "codex", "--run-id", "e2e")
        self.assertEqual(rc, 0, out)
        rev = json.loads((self.f.root / "docs/evidence/accept-history.json").read_text("utf-8"))
        self.assertEqual(len(rev["revisions"]), 1)
        self.assertEqual(rev["revisions"][0]["evidence"],
                         "docs/evidence/gates/F001/e2e/evidence.json")
        # C-R1 正向：后续正常修改不使历史验收失效
        self.f.write("addons/gmgf/core/thing.gd", "extends RefCounted\nvar later = 1\n")
        self.f.commit("later feature")
        rc, out = self.f.status("audit")
        self.assertEqual(rc, 0, out)


    def _delta_setup(self, baseline, mode="ids"):
        self.f.write("docs/evidence/feature-baseline.json", json.dumps(baseline, indent=2))
        self.f.write("docs/gate_mode", mode)
        self.f.commit("delta fixture")

    def test_delta_baseline_unknown_when_baseline_has_no_ids(self):
        rc, out = self.f.produce("--feature", "F001", "--run-id", "d0")
        self.assertEqual(rc, 0, out)
        d = self.f.evidence("F001", "d0")["test_ids_delta"]
        self.assertEqual(d["status"], "baseline_unknown")
        self.assertIsNone(d["added"])
        self.assertIsNone(d["removed"])
        self.assertIsNone(d["added_count"])
        self.assertIsNone(d["removed_count"])
        self.assertEqual(d["drift_reconcile"], "paused")
        self.assertIsNone(d["current"]["ids_sha256"])

    def test_delta_fingerprint_only_baseline_is_not_no_drift(self):
        """基线只有 ids_sha256、没有集合：指纹相同也不得声称「无漂移」（NT-09）。"""
        ids = ["CT-01", "NT-01", "NT-02", "NT-03"]
        fp = __import__("hashlib").sha256("\n".join(sorted(ids)).encode("utf-8")).hexdigest()
        self._delta_setup({"all": 10, "compat": 10, "ids_sha256": fp})
        rc, out = self.f.produce("--feature", "F001", "--run-id", "d1")
        self.assertEqual(rc, 0, out)
        d = self.f.evidence("F001", "d1")["test_ids_delta"]
        self.assertEqual(d["status"], "baseline_unknown")
        self.assertIsNone(d["added"])
        self.assertIsNone(d["removed"])
        self.assertEqual(d["drift_reconcile"], "paused")

    def test_delta_added_and_removed_are_recomputable(self):
        self._delta_setup({"all": 10, "compat": 10,
                           "test_ids": ["CT-01", "NT-01", "NT-02", "NT-09"]})
        rc, out = self.f.produce("--feature", "F001", "--run-id", "d2")
        self.assertEqual(rc, 0, out)
        d = self.f.evidence("F001", "d2")["test_ids_delta"]
        self.assertEqual(d["status"], "available")
        self.assertEqual(d["added"], ["NT-03"])
        self.assertEqual(d["removed"], ["NT-09"])
        self.assertEqual(d["added_count"], 1)
        self.assertEqual(d["removed_count"], 1)
        self.assertEqual(d["attribution"], "suite_tagged")
        self.assertEqual(d["drift_reconcile"], "ready")
        self.assertEqual(d["current"]["ids_count"], 4)
        self.assertEqual(d["baseline"]["ids_count"], 4)
        rc, out = self.f.check(self.f.root / "docs/evidence/gates/F001/d2/evidence.json")
        self.assertEqual(rc, 0, out)

    def test_delta_unattributable_pauses_reconcile(self):
        """多父归属延期（R-1）：出现未归属标识就标 unattributable 并 paused，不猜归属。"""
        self._delta_setup({"all": 10, "compat": 10,
                           "test_ids": ["CT-01", "NT-01", "NT-02"]}, mode="ids_unattributed")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "d3")
        self.assertEqual(rc, 0, out)
        d = self.f.evidence("F001", "d3")["test_ids_delta"]
        self.assertEqual(d["status"], "available")
        self.assertEqual(d["added"], ["NT-03"])
        self.assertEqual(d["unattributable_ids"], 1)
        self.assertEqual(d["attribution"], "unattributable")
        self.assertEqual(d["drift_reconcile"], "paused")

    def test_delta_ids_unavailable_when_suite_emits_none(self):
        self._delta_setup({"all": 10, "compat": 10, "test_ids": ["CT-01", "NT-01"]}, mode="ok")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "d4")
        self.assertEqual(rc, 0, out)
        d = self.f.evidence("F001", "d4")["test_ids_delta"]
        self.assertEqual(d["status"], "ids_unavailable")
        self.assertIsNone(d["added"])
        self.assertIsNone(d["current"]["ids_count"])
        self.assertEqual(d["drift_reconcile"], "paused")

    def test_delta_missing_baseline_file_marks_baseline_unknown(self):
        (self.f.root / "docs/evidence/feature-baseline.json").unlink()
        self.f.commit("drop baseline")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "d5")
        self.assertEqual(rc, 0, out)
        d = self.f.evidence("F001", "d5")["test_ids_delta"]
        self.assertEqual(d["status"], "baseline_unknown")
        self.assertIsNone(d["baseline"]["path"])
        self.assertIsNone(d["added"])

    def test_check_rejects_available_when_no_id_was_emitted(self):
        """零标识却声称「可算且无漂移」必须被拒（§10 可复算 / §8 NT-09）。"""
        self._delta_setup({"all": 10, "compat": 10, "test_ids": ["CT-01", "NT-01"]}, mode="ok")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "dz")
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.f.evidence("F001", "dz")["test_ids_delta"]["status"], "ids_unavailable")

        def mut(ev):
            ev["test_ids_delta"].update({"status": "available", "added": [], "removed": [],
                                         "added_count": 0, "removed_count": 0,
                                         "drift_reconcile": "ready"})
        path = self._rewrite("dz", mut)
        rc, out = self.f.check(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("没有任何套件标识", out)

    def test_delta_no_change_is_valid_empty_delta(self):
        """真正的无变化：added/removed 都是 []，且必须 ready、check rc=0（不许误杀）。"""
        ids = ["CT-01", "NT-01", "NT-02", "NT-03"]
        self._delta_setup({"all": 10, "compat": 10, "test_ids": ids})
        rc, out = self.f.produce("--feature", "F001", "--run-id", "dn")
        self.assertEqual(rc, 0, out)
        d = self.f.evidence("F001", "dn")["test_ids_delta"]
        self.assertEqual(d["status"], "available")
        self.assertEqual(d["added"], [])
        self.assertEqual(d["removed"], [])
        self.assertEqual(d["drift_reconcile"], "ready")
        rc, out = self.f.check(self.f.root / "docs/evidence/gates/F001/dn/evidence.json")
        self.assertEqual(rc, 0, out)

    def test_check_rejects_delta_that_fakes_no_drift(self):
        cases = [
            lambda ev: ev["test_ids_delta"].__setitem__("status", "baseline_unknown"),
            lambda ev: ev["test_ids_delta"].update({"status": "baseline_unknown", "added": [],
                                                    "removed": [], "added_count": 0,
                                                    "removed_count": 0, "drift_reconcile": "ready"}),
            lambda ev: ev["test_ids_delta"].__setitem__("drift_reconcile", "paused"),
            lambda ev: ev["test_ids_delta"]["current"].__setitem__("ids_sha256", "d" * 64),
            lambda ev: ev["test_ids_delta"].__setitem__("added", ["NT-03", "NT-02"]),
            lambda ev: ev["test_ids_delta"].__setitem__("added_count", 5),
            lambda ev: ev["test_ids_delta"].pop("baseline"),
            lambda ev: ev.pop("test_ids_delta"),
            lambda ev: ev["test_ids_delta"]["baseline"].__setitem__("ids_sha256", "e" * 64),
            lambda ev: ev["test_ids_delta"].update({"attribution": "unattributable"}),
            lambda ev: ev["test_ids_delta"].__setitem__("added", [1]),
            lambda ev: ev["test_ids_delta"]["current"].__setitem__("ids_count", 99),
        ]
        self._delta_setup({"all": 10, "compat": 10,
                           "test_ids": ["CT-01", "NT-01", "NT-02", "NT-09"]})
        for i, mut in enumerate(cases):
            run_id = "dm%d" % i
            rc, out = self.f.produce("--feature", "F001", "--run-id", run_id)
            self.assertEqual(rc, 0, out)
            path = self._rewrite(run_id, mut)
            rc, out = self.f.check(path)
            self.assertEqual(rc, 2, "%d 号 delta 变形被放行：%s" % (i, out))

    def test_produce_same_run_id_is_idempotent(self):
        """同一 run_id 重放：返回既有记录，不重跑门禁、不改证据字节（合同 §1/§9）。"""
        rc, out = self.f.produce("--feature", "F001", "--run-id", "idem")
        self.assertEqual(rc, 0, out)
        p = self.f.root / "docs/evidence/gates/F001/idem/evidence.json"
        before, before_mtime = p.read_bytes(), p.stat().st_mtime_ns

        # 把门禁改成必失败并提交：若重放真的重跑门禁，就会以 E_GATE 结束
        self.f.write("docs/gate_mode", "fail")
        self.f.commit("gate fails now")

        rc, out = self.f.produce("--feature", "F001", "--run-id", "idem")
        self.assertEqual(rc, 0, out)
        self.assertIn("IDEMPOTENT", out)
        self.assertIn("SUMMARY suite=all", out)
        self.assertEqual(p.read_bytes(), before, "重放改写了既有证据")
        self.assertEqual(p.stat().st_mtime_ns, before_mtime, "重放重写了既有证据")
        runs = sorted(x.name for x in (self.f.root / "docs/evidence/gates/F001").iterdir())
        self.assertEqual(runs, ["idem"], "重放产生了第二份证据")

    def test_produce_force_is_denied(self):
        """--force 一律 DENIED(FORCE_DENIED)，且不写任何文件（OI-31 未裁决）。"""
        rc, out = self.f.produce("--feature", "F001", "--run-id", "f1")
        self.assertEqual(rc, 0, out)
        p = self.f.root / "docs/evidence/gates/F001/f1/evidence.json"
        before = p.read_bytes()

        rc, out = self.f.produce("--feature", "F001", "--run-id", "f1", "--force")
        self.assertEqual(rc, 5, out)
        self.assertIn("DENIED(FORCE_DENIED)", out)
        self.assertEqual(p.read_bytes(), before, "--force 不该改动既有证据")

        # 新 run_id 带 --force 也不得绕门禁
        rc, out = self.f.produce("--feature", "F001", "--run-id", "f2", "--force")
        self.assertEqual(rc, 5, out)
        self.assertIn("DENIED(FORCE_DENIED)", out)
        self.assertFalse((self.f.root / "docs/evidence/gates/F001/f2").exists())

    def test_replay_does_not_bless_broken_evidence(self):
        """既有证据坏了：既不覆盖也不放行（不许静默重写冒充成功）。"""
        rc, out = self.f.produce("--feature", "F001", "--run-id", "br")
        self.assertEqual(rc, 0, out)
        p = self.f.root / "docs/evidence/gates/F001/br/evidence.json"

        p.write_text("{", encoding="utf-8")
        rc, out = self.f.produce("--feature", "F001", "--run-id", "br")
        self.assertEqual(rc, 2, out)
        self.assertIn("不得静默覆盖", out)
        self.assertEqual(p.read_text(encoding="utf-8"), "{", "坏证据被静默重写")

        # 合法 JSON 但不自证通过：同样不覆盖
        rc, out = self.f.produce("--feature", "F001", "--run-id", "br2")
        self.assertEqual(rc, 0, out)
        p2 = self.f.root / "docs/evidence/gates/F001/br2/evidence.json"
        ev = json.loads(p2.read_text(encoding="utf-8"))
        ev["gate_exit"] = 1
        p2.write_text(json.dumps(ev, ensure_ascii=False, indent=2), encoding="utf-8", newline="\n")
        broken = p2.read_bytes()
        rc, out = self.f.produce("--feature", "F001", "--run-id", "br2")
        self.assertEqual(rc, 2, out)
        self.assertIn("未通过校验", out)
        self.assertEqual(p2.read_bytes(), broken)

    def test_query_is_read_only(self):
        """query 只读：打印已有事实，不建目录、不写文件、不跑门禁。"""
        rc, out = self.f.produce("--feature", "F001", "--run-id", "q1")
        self.assertEqual(rc, 0, out)
        before = self.f.tree_snapshot()

        rc, out = self.f.query("--feature", "F001", "--run-id", "q1")
        self.assertEqual(rc, 0, out)
        data = json.loads(out)
        self.assertEqual(data["run_id"], "q1")
        self.assertEqual(data["feature"], "F001")
        self.assertEqual(data["candidate"]["commit"], self.f.git("rev-parse", "HEAD").strip())
        self.assertEqual(data["gate_exit"], 0)
        self.assertEqual(data["test_ids_delta"]["status"], "baseline_unknown")
        self.assertEqual(self.f.tree_snapshot(), before, "query 写了文件")

    def test_query_lists_runs_and_rejects_unknown(self):
        for rid in ("q2", "q3"):
            rc, out = self.f.produce("--feature", "F001", "--run-id", rid)
            self.assertEqual(rc, 0, out)
        rc, out = self.f.query("--feature", "F001")
        self.assertEqual(rc, 0, out)
        rows = json.loads(out)
        self.assertEqual([r["run_id"] for r in rows], ["q2", "q3"])

        rc, out = self.f.query("--feature", "F001", "--run-id", "nope")
        self.assertEqual(rc, 2, out)
        self.assertIn("没有可查的 run", out)
        rc, out = self.f.query("--feature", "F064", "--run-id", "x")
        self.assertEqual(rc, 2, out)
        self.assertFalse((self.f.root / "docs/evidence/gates/F064").exists(), "query 建了目录")
        rc, out = self.f.query("--feature", "../x")
        self.assertEqual(rc, 2, out)

    def test_engine_comes_from_injected_stub(self):
        """引擎替身生效：engine 必须是替身版本串，且替身不落在 fixture 仓内。"""
        rc, out = self.f.produce("--feature", "F001", "--run-id", "r1", "--runner-id", "reviewer")
        self.assertEqual(rc, 0, out)
        ev = self.f.evidence("F001", "r1")
        self.assertEqual(ev["engine"], STUB_ENGINE_VERSION, ev)
        stub = Path(self.f.env["GODOT_BIN"])
        self.assertTrue(stub.exists(), stub)
        self.assertNotIn(str(self.f.root), str(stub), "替身必须留在仓外")
        self.assertEqual(list(self.f.root.rglob("fake_godot*")), [], "替身不得进入 fixture 仓")
        self.assertNotEqual(ev["engine"], "unknown")

class CiScopeTest(unittest.TestCase):
    """V3：CI 证据域——绑定提交/运行/引擎/结果，且不得被 Feature 验收路径接受。"""

    def setUp(self):
        self.f = Fixture()

    def tearDown(self):
        self.f.cleanup()

    def _head(self):
        return self.f.git("rev-parse", "HEAD").strip()

    def test_produce_ci_binds_commit_run_and_engine(self):
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-1",
                                 "--runner-id", "github-actions")
        self.assertEqual(rc, 0, out)
        self.assertIn("CI-EVIDENCE docs/evidence/ci/ci-1/evidence.json", out)
        ev = json.loads(self.f.ci_evidence_path("ci-1").read_text(encoding="utf-8"))
        self.assertEqual(ev["schema"], "gmgf.gate-evidence-ci/1")
        self.assertEqual(ev["scope"], "ci")
        self.assertEqual(ev["commit"], self._head())
        self.assertEqual(ev["tree"], self.f.git("rev-parse", "HEAD^{tree}").strip())
        self.assertEqual(ev["run_id"], "ci-1")
        self.assertEqual(ev["runner_id"], "github-actions")
        self.assertEqual(ev["engine"], STUB_ENGINE_VERSION)
        self.assertEqual(ev["gate_exit"], 0)
        self.assertEqual([r["name"] for r in ev["suites"]], ["all", "compat"])
        self.assertTrue(ev["summary_lines"]["all"] and ev["summary_lines"]["compat"])
        self.assertEqual(ev["content_digest_before"], ev["content_digest_after"])
        self.assertIs(ev["content_changed_during_run"], False)
        # 证据域隔离：CI 证据不得携带任何 Feature 绑定字段
        for key in ("feature", "candidate", "task_auth", "test_ids_delta"):
            self.assertNotIn(key, ev, "CI 证据不得携带 Feature 绑定字段 %s" % key)
        rc, out = self.f.check_ci(self.f.ci_evidence_path("ci-1"))
        self.assertEqual(rc, 0, out)
        self.assertIn("OK ci commit=", out)

    def test_ci_evidence_is_rejected_by_feature_check(self):
        """负例：CI 证据当作 Feature 证据送 check，必须被拒。"""
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-2")
        self.assertEqual(rc, 0, out)
        rc, out = self.f.check(str(self.f.ci_evidence_path("ci-2")))
        self.assertEqual(rc, 2, out)
        self.assertIn("CI 证据不得用于 Feature 验收", out)

    def test_ci_evidence_cannot_be_smuggled_into_feature_dir(self):
        """负例：把 CI 证据搬进 docs/evidence/gates/F001/ 也仍然无效（按 scope 拒收，不按位置）。"""
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-3")
        self.assertEqual(rc, 0, out)
        dst = self.f.root / "docs/evidence/gates/F001/ci-3/evidence.json"
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(self.f.ci_evidence_path("ci-3").read_bytes())
        rc, out = self.f.check(str(dst))
        self.assertEqual(rc, 2, out)
        self.assertIn("CI 证据不得用于 Feature 验收", out)

    def test_feature_evidence_is_rejected_by_ci_check(self):
        """反向隔离：Feature 证据也不能冒充 CI 证据。"""
        rc, out = self.f.produce("--feature", "F001", "--run-id", "r9")
        self.assertEqual(rc, 0, out)
        rc, out = self.f.check_ci(self.f.root / "docs/evidence/gates/F001/r9/evidence.json")
        self.assertEqual(rc, 2, out)
        self.assertIn("必须落在 docs/evidence/ci 下", out)
        self.assertIn("不得携带 candidate", out)

    def test_produce_ci_rejects_feature_flag_and_bad_targets(self):
        rc, out = self.f.produce("--scope", "ci", "--feature", "F001", "--run-id", "x1")
        self.assertEqual(rc, 2, out)
        self.assertIn("不接受 --feature", out)
        for commit in ("deadbeef", "0" * 40, "../etc"):
            rc, out = self.f.produce("--scope", "ci", "--commit", commit, "--run-id", "x2")
            self.assertEqual(rc, 2, "%r 被放行：%s" % (commit, out))
        for run_id in ("../escape", "a/b", "..", "."):
            rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", run_id)
            self.assertEqual(rc, 2, "%r 被放行：%s" % (run_id, out))
        self.assertFalse((self.f.root / "docs/evidence").joinpath("escape").exists(), "越界建了目录")

    def test_explicit_run_id_is_not_double_suffixed(self):
        """--run-id 已经带了 attempt 时不得再追加一次（否则目录名与 CI 记录对不上）。"""
        env = dict(self.f.env)
        env.update({"GITHUB_RUN_ID": "900001", "GITHUB_RUN_ATTEMPT": "1"})
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(),
                                 "--run-id", "900001-1", env=env)
        self.assertEqual(rc, 0, out)
        self.assertIn("docs/evidence/ci/900001-1/evidence.json", out)
        self.assertFalse((self.f.root / "docs/evidence/ci/900001-1-1").exists())
        # 未显式给 --run-id 时，从环境拼出的也是 900001-1（不是 900001-1-1）；
        # 该 run_id 已有证据，所以这一步必须以「拒绝重放」结束，且拒绝信息里仍是不双拼的路径
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), env=env)
        self.assertEqual(rc, 5, out)
        self.assertIn("docs/evidence/ci/900001-1/evidence.json", out)
        self.assertFalse((self.f.root / "docs/evidence/ci/900001-1-1").exists())

    def test_check_ci_detects_tampering(self):
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-4")
        self.assertEqual(rc, 0, out)
        path = self.f.ci_evidence_path("ci-4")
        good = json.loads(path.read_text(encoding="utf-8"))
        cases = (("commit", "0" * 40), ("tree", "1" * 40), ("scope", "feature"),
                 ("engine", "unknown"), ("gate_exit", 1), ("content_changed_during_run", True),
                 ("content_digest_after", "2" * 64), ("checker_version", "G-001C/4"))
        for key, val in cases:
            ev = dict(good)
            ev[key] = val
            path.write_text(json.dumps(ev, ensure_ascii=False), encoding="utf-8")
            rc, out = self.f.check_ci(path)
            self.assertEqual(rc, 2, "%s=%r 被放行：%s" % (key, val, out))
        ev = dict(good)
        ev["feature"] = "F001"
        path.write_text(json.dumps(ev, ensure_ascii=False), encoding="utf-8")
        rc, out = self.f.check_ci(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("不得携带 feature", out)
        ev = dict(good)
        ev["suites"] = [r for r in good["suites"] if r.get("name") != "compat"]
        path.write_text(json.dumps(ev, ensure_ascii=False), encoding="utf-8")
        rc, out = self.f.check_ci(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("缺 compat 套件", out)
        path.write_text(json.dumps(good, ensure_ascii=False), encoding="utf-8")
        rc, out = self.f.check_ci(path)
        self.assertEqual(rc, 0, out)

    def test_produce_ci_replay_is_refused_and_force_denied(self):
        """重放必须拒绝：幂等早退不跑门禁，等于「空转也判绿」（红队 R2-01）。"""
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-5")
        self.assertEqual(rc, 0, out)
        path = self.f.ci_evidence_path("ci-5")
        before = path.read_bytes()
        mtime = path.stat().st_mtime_ns
        # 把门禁换成必失败：若重放真的重跑门禁，会以 E_GATE 结束；若幂等早退，会 rc 0/IDEMPOTENT
        gate = self.f.root / "tools/gate.sh"
        gate.write_text("#!/bin/sh\necho FAIL 不该跑到这里\nexit 1\n", encoding="utf-8")
        gate.chmod(0o755)
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-5")
        self.assertEqual(rc, 5, out)
        self.assertIn("拒绝重放", out)
        self.assertNotIn("IDEMPOTENT", out)
        self.assertEqual(path.read_bytes(), before, "重放改写了既有 CI 证据")
        self.assertEqual(path.stat().st_mtime_ns, mtime)
        self.f.git("checkout", "--", "tools/gate.sh")
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-5",
                                 "--force")
        self.assertEqual(rc, 5, out)
        self.assertIn("FORCE_DENIED", out)
        self.assertEqual(path.read_bytes(), before)

    def test_ci_evidence_replay_does_not_bless_broken_evidence(self):
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-6")
        self.assertEqual(rc, 0, out)
        path = self.f.ci_evidence_path("ci-6")
        ev = json.loads(path.read_text(encoding="utf-8"))
        ev["gate_exit"] = 1
        path.write_text(json.dumps(ev, ensure_ascii=False), encoding="utf-8")
        broken = path.read_bytes()
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-6")
        self.assertEqual(rc, 5, out)
        self.assertIn("拒绝重放", out)
        self.assertEqual(path.read_bytes(), broken)

    def test_failed_run_evidence_cannot_pass_check(self):
        """回归：commit≠HEAD 时运行失败，留下的证据必须显式 ok=false，check-ci 不得放行。"""
        rc, out = self.f.produce("--scope", "ci", "--commit", self.f.git("rev-parse", "HEAD~1").strip(),
                                 "--run-id", "bad1")
        self.assertEqual(rc, 3, out)
        self.assertIn("不是当前 HEAD", out)
        path = self.f.ci_evidence_path("bad1")
        self.assertTrue(path.exists(), "失败运行未留证据，无法诊断")
        ev = json.loads(path.read_text(encoding="utf-8"))
        self.assertIs(ev["ok"], False)
        self.assertEqual([f["code"] for f in ev["failures"]], ["HEAD"])
        rc, out = self.f.check_ci(path)
        self.assertEqual(rc, 2, "失败运行的证据被当成通过凭据：%s" % out)
        self.assertIn("ok=False", out)

    def test_dirty_worktree_blocks_ci_evidence(self):
        """脏工作区：结果不得记在某个提交名下（Feature 有这条防线，CI 也必须有）。"""
        (self.f.root / "docs/progress.md").write_text("# p\n改动\n", encoding="utf-8")
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "d1")
        self.assertEqual(rc, 3, out)
        self.assertIn("工作区有未提交改动", out)
        ev = json.loads(self.f.ci_evidence_path("d1").read_text(encoding="utf-8"))
        self.assertIn("docs/progress.md", " ".join(ev["worktree_dirty"]["before"]))
        self.assertIs(ev["ok"], False)
        rc, out = self.f.check_ci(self.f.ci_evidence_path("d1"))
        self.assertEqual(rc, 2, out)
        # 未跟踪的引擎二进制/导入缓存不算脏（CI 检出后它们必然存在）
        self.f.git("checkout", "--", "docs/progress.md")
        (self.f.root / "godot").write_text("#!/bin/sh\n", encoding="utf-8")
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "d2")
        self.assertEqual(rc, 0, "未跟踪的引擎二进制把 CI 判脏了：%s" % out)
        ev = json.loads(self.f.ci_evidence_path("d2").read_text(encoding="utf-8"))
        self.assertEqual(ev["worktree_dirty"], {"before": [], "after": []})

    def test_ci_evidence_requires_real_run_identity(self):
        """没有 CI 运行身份（GITHUB_RUN_ID 等）时，本地不得产出可用的 CI 证据。"""
        env = {k: v for k, v in self.f.env.items() if not k.startswith("GITHUB_")}
        proc = subprocess.run([sys.executable, str(self.f.root / "tools/governance/gate_evidence.py"),
                               "produce", "--scope", "ci", "--commit", self._head(), "--run-id", "l1"],
                              cwd=str(self.f.root), capture_output=True, text=True, env=env)
        rc, out = proc.returncode, (proc.stdout or "") + (proc.stderr or "")
        self.assertEqual(rc, 2, out)
        self.assertIn("必须来自 CI 运行环境", out)
        self.assertFalse((self.f.root / "docs/evidence/ci/l1/evidence.json").exists())

    def test_check_ci_rejects_weak_workflow_and_logs(self):
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-7")
        self.assertEqual(rc, 0, out)
        path = self.f.ci_evidence_path("ci-7")
        good = json.loads(path.read_text(encoding="utf-8"))
        cases = (
            ("workflow.run_id=None", lambda ev: ev["workflow"].__setitem__("run_id", None), "workflow.run_id"),
            ("workflow.sha!=commit", lambda ev: ev["workflow"].__setitem__("sha", "5" * 40), "workflow.sha"),
            ("log_paths 不存在", lambda ev: ev.__setitem__("log_paths", ["docs/evidence/ci/ci-7/nope.log"]), "不存在"),
            ("log_paths 越界", lambda ev: ev.__setitem__("log_paths", ["../../etc/passwd"]), "越出本次运行目录"),
            ("log_dir 错位", lambda ev: ev.__setitem__("log_dir", "docs/evidence/gates/F001/ci-7"), "log_dir"),
            ("ok 缺失", lambda ev: ev.__setitem__("ok", None), "ok=None"),
            ("failures 非空", lambda ev: ev.__setitem__("failures", [{"code": "GATE", "detail": "x"}]), "failures"),
            ("head.commit 不符", lambda ev: ev["head"].__setitem__("commit", "0" * 40), "head.commit"),
            ("worktree_dirty 非空", lambda ev: ev.__setitem__("worktree_dirty", {"before": ["a"], "after": []}), "worktree_dirty"),
            ("suite result=fail", lambda ev: ev["suites"][0].__setitem__("result", "fail"), "result='fail'"),
        )
        for label, mutate, expect in cases:
            ev = json.loads(json.dumps(good))
            mutate(ev)
            path.write_text(json.dumps(ev, ensure_ascii=False), encoding="utf-8")
            rc, out = self.f.check_ci(path)
            self.assertEqual(rc, 2, "%s 被放行：%s" % (label, out))
            self.assertIn(expect, out, "%s 的报错没说到点上：%s" % (label, out))
        path.write_text(json.dumps(good, ensure_ascii=False), encoding="utf-8")
        rc, out = self.f.check_ci(path)
        self.assertEqual(rc, 0, out)

    def test_check_ci_enforces_policy_pass_floor(self):
        """测试静默缩水也要抓：通过数低于 policy 下限即无效。"""
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-8")
        self.assertEqual(rc, 0, out)
        path = self.f.ci_evidence_path("ci-8")
        good = json.loads(path.read_text(encoding="utf-8"))
        ev = json.loads(json.dumps(good))
        ev["summary_lines"]["all"] = ["SUMMARY suite=all pass=39 fail=0 skip=0"]
        path.write_text(json.dumps(ev, ensure_ascii=False), encoding="utf-8")
        rc, out = self.f.check_ci(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("低于 policy 下限", out)
        ev = json.loads(json.dumps(good))
        ev["summary_lines"]["compat"] = ["SUMMARY suite=compat pass=9 fail=1 skip=0"]
        path.write_text(json.dumps(ev, ensure_ascii=False), encoding="utf-8")
        rc, out = self.f.check_ci(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("有失败或跳过", out)

    def test_ci_evidence_does_not_dirty_feature_candidate(self):
        """CI 产物不得把 Feature 候选判脏（否则在本地跑过 CI 证据就再也产不出 Feature 证据）。"""
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-9")
        self.assertEqual(rc, 0, out)
        rc, out = self.f.produce("--feature", "F001", "--run-id", "f9")
        self.assertEqual(rc, 0, out)
        rc, out = self.f.check(str(self.f.root / "docs/evidence/gates/F001/f9/evidence.json"))
        self.assertEqual(rc, 0, "CI 产物拖脏了 Feature 候选：%s" % out)

    def test_compare_refuses_mixed_domains(self):
        """CI 证据与 Feature 证据不可比：要显式拒绝，不能给出「内容一致却 DIFF」的假象。"""
        rc, out = self.f.produce("--feature", "F001", "--run-id", "c1")
        self.assertEqual(rc, 0, out)
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "c2")
        self.assertEqual(rc, 0, out)
        rc, out = self.f.compare(str(self.f.root / "docs/evidence/gates/F001/c1/evidence.json"),
                                 str(self.f.ci_evidence_path("c2")))
        self.assertEqual(rc, 2, out)
        self.assertIn("不可比", out)

    def test_sha_mismatch_yields_failed_evidence_not_green(self):
        """GITHUB_SHA 与 --commit 不符：留 ok=false 诊断证据，check-ci 必须拒（红队 R2-02 的判据分叉）。"""
        head = self._head()
        env = dict(self.f.env, GITHUB_SHA=self.f.git("rev-parse", "HEAD~1").strip())
        rc, out = self.f.produce("--scope", "ci", "--commit", head, "--run-id", "sha-mis", env=env)
        self.assertEqual(rc, 3, out)
        self.assertIn("workflow.sha 与提交不符", out)
        path = self.f.ci_evidence_path("sha-mis")
        ev = json.loads(path.read_text(encoding="utf-8"))
        self.assertFalse(ev["ok"])
        self.assertIn("WORKFLOW", [f["code"] for f in ev["failures"]])
        rc, out = self.f.check_ci(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("workflow.sha", out)

    def test_check_ci_requires_hex40_sha(self):
        """P1-01：sha 不是 40 位提交号时曾被跳过一致性校验（'zzzz' 判 OK）。"""
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-11")
        self.assertEqual(rc, 0, out)
        path = self.f.ci_evidence_path("ci-11")
        good = json.loads(path.read_text(encoding="utf-8"))
        for bad in ("zzzz", "deadbeef", ""):
            ev = json.loads(json.dumps(good))
            ev["workflow"]["sha"] = bad
            path.write_text(json.dumps(ev, ensure_ascii=False), encoding="utf-8")
            rc, out = self.f.check_ci(path)
            self.assertEqual(rc, 2, "sha=%r 被放行：%s" % (bad, out))
            self.assertIn("workflow.sha", out)
        path.write_text(json.dumps(good, ensure_ascii=False), encoding="utf-8")
        self.assertEqual(self.f.check_ci(path)[0], 0)

    def test_check_ci_requires_head_tree(self):
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-12")
        self.assertEqual(rc, 0, out)
        path = self.f.ci_evidence_path("ci-12")
        good = json.loads(path.read_text(encoding="utf-8"))
        for bad in ("0" * 40, None):
            ev = json.loads(json.dumps(good))
            ev["head"]["tree"] = bad
            path.write_text(json.dumps(ev, ensure_ascii=False), encoding="utf-8")
            rc, out = self.f.check_ci(path)
            self.assertEqual(rc, 2, "head.tree=%r 被放行：%s" % (bad, out))
            self.assertIn("head.tree", out)

    def test_check_ci_summary_must_match_suite_assertions(self):
        """摘要与明细必须自洽：pass=99999 不能只靠下限过账（P2-04）。"""
        rc, out = self.f.produce("--scope", "ci", "--commit", self._head(), "--run-id", "ci-13")
        self.assertEqual(rc, 0, out)
        path = self.f.ci_evidence_path("ci-13")
        good = json.loads(path.read_text(encoding="utf-8"))
        ev = json.loads(json.dumps(good))
        ev["summary_lines"]["all"] = ["SUMMARY suite=all pass=99999 fail=0 skip=0"]
        path.write_text(json.dumps(ev, ensure_ascii=False), encoding="utf-8")
        rc, out = self.f.check_ci(path)
        self.assertEqual(rc, 2, out)
        self.assertIn("与套件断言数", out)

    def test_feature_scope_still_requires_real_feature_id(self):
        """严格校验保留：--scope feature 仍只认 F### 且任务文件必须存在。"""
        for feature in ("CI", "ci", "F00", "F0000", ""):
            rc, out = self.f.produce("--feature", feature, "--run-id", "f1")
            self.assertEqual(rc, 2, "%r 被放行：%s" % (feature, out))
        self.assertIn("F###", out)
        rc, out = self.f.produce("--run-id", "f2")
        self.assertEqual(rc, 2, out)
        self.assertIn("F###", out)
        rc, out = self.f.produce("--feature", "F999", "--run-id", "f3")
        self.assertEqual(rc, 2, out)
        self.assertIn("任务文件不存在", out)


class BudgetChainTest(unittest.TestCase):
    """F065 / B-L06：预算链哈希与 journal_sha256 重算（CT-22 / NT-12 / NT-33）。

    指向真实 gate_evidence.py，在临时目录里跑真实命令；不 mock 哈希、不 mock 文件系统。
    """

    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(prefix="gmgf-budget-"))

    def tearDown(self):
        shutil.rmtree(str(self.dir), ignore_errors=True)

    def run_tool(self, *args):
        p = subprocess.run([sys.executable, str(EVIDENCE)] + list(args),
                           cwd=str(self.dir), capture_output=True, text=True)
        return p.returncode, p.stdout + p.stderr

    def append(self, etype, **kw):
        argv = ["budget", "--account", kw.pop("account", "ba-1"), "--append", etype]
        for k, v in kw.items():
            if v is None:
                continue
            argv += ["--" + k.replace("_", "-"), str(v)]
        return self.run_tool(*argv)

    def verify(self, *extra):
        return self.run_tool("budget", "--account", "ba-1", *extra)

    def log_path(self):
        return self.dir / "docs" / "evidence" / "budgets" / "ba-1.jsonl"

    def lines(self):
        return [json.loads(x) for x in self.log_path().read_text(encoding="utf-8").splitlines() if x.strip()]

    def three_events(self):
        self.assertEqual(self.append("claim_issued", claim="c1", run_id="r1")[0], 0)
        self.assertEqual(self.append("execution_started", claim="c1", attempt=1, run_id="r1")[0], 0)
        self.assertEqual(self.append("execution_reverted", claim="c1", attempt=1,
                                    idempotency="env", run_id="r1")[0], 0)

    def test_chain_ok_and_head_is_last_hash(self):
        self.three_events()
        rc, out = self.verify("--json")
        self.assertEqual(rc, 0, out)
        doc = json.loads(out[out.index("{"):])
        self.assertTrue(doc["ok"])
        self.assertEqual(doc["events"], 3)
        self.assertEqual(doc["head"], self.lines()[-1]["hash"])

    def test_tampered_event_detected(self):
        self.three_events()
        data = self.log_path().read_text(encoding="utf-8")
        self.log_path().write_text(data.replace('"executor":""', '"executor":"evil"', 1),
                                   encoding="utf-8", newline="\n")
        rc, out = self.verify()
        self.assertEqual(rc, 3, out)
        self.assertIn("重算不一致", out)

    def test_truncation_detected_against_registered_head(self):
        self.three_events()
        head = self.lines()[-1]["hash"]
        keep = self.log_path().read_text(encoding="utf-8").splitlines()[:2]
        self.log_path().write_text("\n".join(keep) + "\n", encoding="utf-8", newline="\n")
        rc, out = self.verify("--expect-head", head)
        self.assertEqual(rc, 3, out)
        self.assertIn("head 与登记值不一致", out)

    def test_double_revert_rejected(self):
        self.three_events()
        self.append("execution_reverted", claim="c1", attempt=1, idempotency="env:unreported")
        rc, out = self.verify()
        self.assertEqual(rc, 3, out)
        self.assertIn("次冲正", out)

    def test_revert_without_start_rejected(self):
        self.append("claim_issued", claim="c9", run_id="r1")
        self.append("execution_reverted", claim="c9", attempt=1, idempotency="env")
        rc, out = self.verify()
        self.assertEqual(rc, 3, out)
        self.assertIn("没有对应的 execution_started", out)

    def test_bad_idempotency_key_rejected(self):
        self.append("execution_started", claim="c1", attempt=1)
        self.append("execution_reverted", claim="c1", attempt=1, idempotency="env:dup")
        rc, out = self.verify()
        self.assertEqual(rc, 3, out)
        self.assertIn("幂等键", out)

    def test_broken_prev_hash_rejected(self):
        self.three_events()
        rows = self.lines()
        rows[2]["prev_hash"] = "sha256:" + "1" * 64
        self.log_path().write_text("\n".join(json.dumps(r, sort_keys=True) for r in rows) + "\n",
                                   encoding="utf-8", newline="\n")
        rc, out = self.verify()
        self.assertEqual(rc, 3, out)
        self.assertIn("断链", out)

    def test_append_refuses_on_broken_chain(self):
        self.three_events()
        data = self.log_path().read_text(encoding="utf-8").replace('"seq":2', '"seq":9', 1)
        self.log_path().write_text(data, encoding="utf-8", newline="\n")
        rc, out = self.append("claim_void", claim="c1")
        self.assertEqual(rc, 3, out)
        self.assertIn("拒绝追加", out)

    def test_journal_sha256_stable_across_stage_appends(self):
        tx = self.dir / "docs" / "evidence" / "audit" / "tx" / "tx-1.json"
        tx.parent.mkdir(parents=True, exist_ok=True)
        prepared = {"tx_id": "tx-1", "intent": "accept", "before": {"status": "running"},
                    "plan": ["docs/feature-list.json"], "phase": "prepared"}
        payload = json.dumps({k: prepared[k] for k in ("tx_id", "intent", "before", "plan")},
                             sort_keys=True, ensure_ascii=False, separators=(",", ":"))
        digest = hashlib.sha256(payload.encode("utf-8")).hexdigest()
        tx.write_text(json.dumps(dict(prepared, journal_sha256=digest), sort_keys=True),
                      encoding="utf-8", newline="\n")
        rc, out = self.run_tool("tx", "--verify", "tx-1")
        self.assertEqual(rc, 0, out)
        later = dict(prepared, phase="staged", journal_sha256=digest,
                     staged=[{"path": "docs/feature-list.json", "phase": "staged"}],
                     verified=True, finalized=True)
        tx.write_text(json.dumps(later, sort_keys=True), encoding="utf-8", newline="\n")
        rc, out = self.run_tool("tx", "--verify", "tx-1")
        self.assertEqual(rc, 0, out)

    def test_journal_sha256_mismatch_is_drift(self):
        tx = self.dir / "docs" / "evidence" / "audit" / "tx" / "tx-2.json"
        tx.parent.mkdir(parents=True, exist_ok=True)
        tx.write_text(json.dumps({"tx_id": "tx-2", "intent": "accept",
                                  "before": {"status": "running"}, "plan": [],
                                  "journal_sha256": "0" * 64}, sort_keys=True),
                      encoding="utf-8", newline="\n")
        rc, out = self.run_tool("tx", "--verify", "tx-2")
        self.assertEqual(rc, 3, out)
        self.assertIn("重算的 prepared 条目哈希与 L-b 记录不一致", out)

    def test_nt12_la_deleted_before_verification_is_drift(self):
        tx = self.dir / "docs" / "evidence" / "audit" / "tx" / "tx-3.json"
        tx.parent.mkdir(parents=True, exist_ok=True)
        prepared = {"tx_id": "tx-3", "intent": "accept", "before": {"status": "running"}, "plan": []}
        payload = json.dumps(prepared, sort_keys=True, ensure_ascii=False, separators=(",", ":"))
        digest = hashlib.sha256(payload.encode("utf-8")).hexdigest()
        tx.write_text(json.dumps(dict(prepared, journal_sha256=digest, journal_source="L-a"),
                                 sort_keys=True), encoding="utf-8", newline="\n")
        rc, out = self.run_tool("tx", "--verify", "tx-3")
        self.assertEqual(rc, 3, out)
        self.assertIn("L-a 在核验前缺失", out)

    def test_missing_tx_record_rejected(self):
        rc, out = self.run_tool("tx", "--verify", "tx-none")
        self.assertEqual(rc, 3, out)
        self.assertIn("找不到 L-b 记录", out)


def _ge():
    """延迟导入 gate_evidence（gov 跑分器直接调用用例，不触发 setUpClass）。"""
    if not hasattr(_ge, "_mod"):
        sys.path.insert(0, str(REPO / "tools" / "governance"))
        import gate_evidence
        _ge._mod = gate_evidence
    return _ge._mod


class DeliveryStatusTest(unittest.TestCase):
    """F065 / B-L07：D1–D9 + P1/P2 + basis 只读谓词（CT-01 / CT-08 / CT-16 / NT-22 / NT-23）。

    谓词求值用纯函数直测；历史兼容与交付提交定位用真实仓库取证。
    """

    def entry(self, **kw):
        base = {"id": "F900", "status": "done", "tx_id": "tx-F900-abc123",
                "contract_version": "PLAN-1.1", "implemented_by": "hermes"}
        base.update(kw)
        return base

    def evidence(self, **kw):
        base = {"schema": "gmgf.evidence/1", "gate_exit": 0, "import_exit": 0,
                "all_exit": 0, "compat_exit": 0, "run_id": "bl04-r1",
                "policy_version": "G-001B/1", "task_auth": {"feature": "F900"},
                # 真实 produce 把内容摘要写在顶层（P1-06）
                "candidate_content_digest": "d" * 64,
                "candidate": {"commit": "a" * 40, "contract_version": "PLAN-1.1"}}
        base.update(kw)
        return base

    def review(self, **kw):
        base = {"verdict": "pass", "reviewed_by": "independent-review-agent/x",
                "run_id": "bl04-r1", "implemented_by": ["hermes"]}
        base.update(kw)
        return base

    def facts(self, **kw):
        base = {"commit": "a" * 40, "exists": True, "is_ancestor": True,
                "contains_lb": True, "subject": "feat(F900): 验收通过（tx tx-F900-abc123）"}
        base.update(kw)
        return base

    def rec(self, **kw):
        base = {"feature": "F900", "policy_version": "G-001B/1",
                "candidate_commit": "a" * 40, "candidate_content_digest": "d" * 64,
                "push_policy": "local_only"}
        base.update(kw)
        return base

    def evaluate(self, **kw):
        args = dict(entry=self.entry(), contract={"contract_version": "PLAN-1.1"},
                    rec=self.rec(), ev=self.evidence(), review=self.review(),
                    tx_doc={"tx_id": "tx-F900-abc123", "journal_sha256": "e" * 64,
                            "delivery_commit": "a" * 40},
                    l_a=None, git_facts=self.facts(), children=None, dirty=False)
        args.update(kw)
        if "digest_now" not in kw:
            # 默认把「现场内容摘要」钉成证据里的 candidate_content_digest（内容未变）；
            # 需要制造「produce 之后内容被改」时要显式覆盖 digest_now。
            args["digest_now"] = (args.get("ev") or {}).get("candidate_content_digest")
        return _ge().evaluate_delivery(**args)

    def test_all_predicates_true_is_confirmed(self):
        r = self.evaluate()
        self.assertTrue(r["confirmed"], r)
        self.assertTrue(r["dependency_eligible"])
        self.assertEqual(r["protocol_basis"], "new_protocol")
        self.assertEqual(r["missing"], [])

    def test_missing_lb_downgrades_to_transitional_and_d7_never_true(self):
        r = self.evaluate(tx_doc=None)
        self.assertEqual(r["protocol_basis"], "transitional")
        self.assertIs(r["predicates"]["D7"]["value"], _ge().NA)
        self.assertFalse(r["confirmed"])
        self.assertNotIn("D7", r["missing"])

    def test_dirty_tree_breaks_d6(self):
        r = self.evaluate(dirty=True)
        self.assertIs(r["predicates"]["D6"]["value"], False)

    def test_self_review_rejected(self):
        r = self.evaluate(review=self.review(reviewed_by="hermes"))
        self.assertIs(r["predicates"]["D5"]["value"], False)

    def test_non_independent_runner_rejected(self):
        r = self.evaluate(review=self.review(reviewed_by="review-agent/x", independence=""))
        self.assertIs(r["predicates"]["D5"]["value"], False)

    def test_failed_gate_exit_not_valid_evidence(self):
        r = self.evaluate(ev=self.evidence(compat_exit=1))
        self.assertIs(r["predicates"]["D4"]["value"], False)

    def test_content_changed_during_run_not_valid_evidence(self):
        r = self.evaluate(ev=self.evidence(content_changed_during_run=True))
        self.assertIs(r["predicates"]["D4"]["value"], False)

    def test_d4_missing_evidence_digest_is_false(self):
        """P1-02/P1-06：证据缺顶层内容摘要时必须不成立（此前缺失被当成成立）。"""
        ev = self.evidence()
        ev.pop("candidate_content_digest", None)
        r = self.evaluate(ev=ev)
        self.assertIs(r["predicates"]["D4"]["value"], False)
        self.assertFalse(r["confirmed"])

    def test_d4_gov_exit_nonzero_breaks_d4(self):
        """P1-03：gov 载体门槛失败不得算出成立。"""
        r = self.evaluate(ev=self.evidence(acceptance_profile="gov_tooling", gov_exit=1))
        self.assertIs(r["predicates"]["D4"]["value"], False)

    def test_d4_gov_profile_requires_gov_exit_key(self):
        r = self.evaluate(ev=self.evidence(acceptance_profile="gov_tooling"))
        self.assertIs(r["predicates"]["D4"]["value"], False)

    def test_d4_content_changed_after_produce_is_false(self):
        """P1-06：验收时现场内容摘要必须与 produce 时一致。"""
        r = self.evaluate(ev=self.evidence(candidate_content_digest="d" * 64),
                          digest_now="e" * 64)
        self.assertIs(r["predicates"]["D4"]["value"], False)

    def test_d4_digest_binding_uses_evidence_top_level_key(self):
        """P1-06：真实产物把摘要写在 evidence 顶层，candidate 里没有该键。"""
        ev = self.evidence(candidate_content_digest="d" * 64)
        ev["candidate"].pop("content_digest", None)
        r = self.evaluate(ev=ev, digest_now="d" * 64)
        self.assertIs(r["predicates"]["D4"]["value"], True, r)

    def test_d5_false_tokens_are_not_independent(self):
        """P1-04：'false'/'no'/'self'/'0'/False 都不是独立。"""
        for tok in ("false", "no", "self", "0", 0, False):
            r = self.evaluate(review=self.review(reviewed_by="review-agent/x", independence=tok))
            self.assertIs(r["predicates"]["D5"]["value"], False, tok)

    def test_d5_explicit_true_token_is_independent(self):
        r = self.evaluate(review=self.review(reviewed_by="review-agent/x", independence="true"))
        self.assertIs(r["predicates"]["D5"]["value"], True)

    def test_candidate_binding_required(self):
        r = self.evaluate(rec=self.rec(candidate_commit="b" * 40))
        self.assertIs(r["predicates"]["D4"]["value"], False)

    def test_contract_mismatch_breaks_d3(self):
        r = self.evaluate(contract={"contract_version": "PLAN-1.0"})
        self.assertIs(r["predicates"]["D3"]["value"], False)

    def test_d9_not_applicable_carries_basis_and_why(self):
        """P1-13：n/a 谓词必须同时带 basis 与 why，否则人类可读输出会 KeyError。"""
        r = self.evaluate(rec=self.rec(push_policy=None))
        d9 = r["predicates"]["D9"]
        self.assertEqual(d9["basis"], "not_applicable")
        self.assertIn("push_policy", d9["why"])

    def test_d9_without_push_policy_is_not_applicable(self):
        """P1-11：没有 push_policy 记录时不得默认成立（此前缺省即 True）。"""
        r = self.evaluate(rec=self.rec(push_policy=None))
        self.assertIsNone(r["predicates"]["D9"]["value"])
        self.assertFalse(r["confirmed"])

    def test_legacy_not_applicable_is_not_true(self):
        r = self.evaluate(entry=self.entry(tx_id=None), tx_doc=None, l_a=None,
                          git_facts=self.facts(commit=None, exists=False, is_ancestor=False, contains_lb=False))
        self.assertEqual(r["protocol_basis"], "historical_legacy")
        self.assertIs(r["predicates"]["D7"]["value"], _ge().NA)
        self.assertFalse(r["confirmed"])
        self.assertTrue(r["dependency_eligible"])

    def test_legacy_without_all_done_is_not_eligible(self):
        r = self.evaluate(entry=self.entry(tx_id=None, status="in_progress"), tx_doc=None,
                          git_facts=self.facts(commit=None, exists=False, is_ancestor=False))
        self.assertFalse(r["dependency_eligible"])

    def test_protocol_basis_three_branches(self):
        self.assertEqual(_ge().delivery_protocol_basis({"tx_id": "t", "status": "done"}, {"x": 1}), "new_protocol")
        self.assertEqual(_ge().delivery_protocol_basis({"tx_id": "t", "status": "done"}, None), "transitional")
        self.assertEqual(_ge().delivery_protocol_basis({"status": "done"}, None), "historical_legacy")
        self.assertEqual(_ge().delivery_protocol_basis({"status": "todo"}, None), "new_protocol")

    def test_parent_predicates_require_all_children(self):
        kids = [{"id": "F901", "dependency_eligible": True, "evidence": {"gate_exit": 0}},
                {"id": "F902", "dependency_eligible": False, "evidence": {"gate_exit": 1}}]
        r = self.evaluate(children=kids)
        self.assertIs(r["predicates"]["P1"]["value"], False)
        self.assertIs(r["predicates"]["P2"]["value"], False)

    def test_real_repo_f064_is_transitional_with_na_d7(self):
        r = _ge().gather_delivery("F064")
        self.assertEqual(r["protocol_basis"], "transitional")
        self.assertIs(r["predicates"]["D1"]["value"], True)
        self.assertIs(r["predicates"]["D7"]["value"], _ge().NA)
        self.assertFalse(r["confirmed"])

    def test_real_repo_f063_uses_delivery_commit_not_candidate(self):
        r = _ge().gather_delivery("F063")
        facts_commit = _ge().find_delivery_commit("tx-F063-6c1d2707763e")
        self.assertTrue(str(facts_commit).startswith("cbe774f"), facts_commit)
        self.assertIs(r["predicates"]["D6"]["value"], True)


if __name__ == "__main__":
    unittest.main(verbosity=2)
