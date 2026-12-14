#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""GOV-CHANGE-01 载体口径测试：分类载体、冻结基线、标识稳定、防拆分与 fail-closed。

运行：python tests/governance/test_gov_profile_d.py

全部在临时 Git 仓库里跑真实子进程（不 mock 状态机），外加真实 run_gov.py 的两轮复算。
每个用例对应 GOV-CHANGE-01 §验收条件 的一条：同一份代码在真实仓库与这里都要能重算出同一数字。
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
STATUS = REPO / "tools" / "feature_status.py"
POLICY = REPO / "tools" / "governance" / "policy.json"
RUN_GOV = REPO / "tools" / "governance" / "run_gov.py"
EVIDENCE = REPO / "tools" / "governance" / "gate_evidence.py"

RUN_GD = """extends SceneTree

const SUITES: Array[String] = ["alpha"]


# === PROTOCOL:run BEGIN ===
func _initialize() -> void:
\tprint("SUMMARY suite=all pass=40 fail=0 skip=0")
\tquit(0)
# === PROTOCOL:run END ===


func _run_suite(_suite: String) -> void:
\tmatch _suite:
\t\t"alpha": pass
\t\t_: pass


func _record(_condition: bool, _observation: String) -> void:
\tpass
# === PROTOCOL:record BEGIN ===
# === PROTOCOL:record END ==="""

GATE_STUB = """#!/usr/bin/env bash
set -u
if [ "${1:-}" = "gov" ]; then
  if [ -f docs/evidence/gov-stub.txt ]; then cat docs/evidence/gov-stub.txt; fi
  exit 0
fi
echo "SUMMARY suite=${1:-all} pass=40 fail=0 skip=0"
exit 0
"""

MOD_OK = """import unittest


class T(unittest.TestCase):
    def test_alpha(self):
        self.assertEqual(1, 1)

    def test_beta(self):
        self.assertTrue(True)
"""

MOD_SKIP = """import unittest


class T(unittest.TestCase):
    @unittest.skip("暂不可跑")
    def test_skipped(self):
        self.assertTrue(True)
"""

MOD_XFAIL = """import unittest


class T(unittest.TestCase):
    @unittest.expectedFailure
    def test_known_bad(self):
        self.assertEqual(1, 2)

    def test_good(self):
        self.assertTrue(True)
"""

# 死代码里的断言：AST 数得到、运行时一条都不执行 —— 用来验证「防拆分」看的是执行数不是 AST 数。
MOD_DEADCODE = """import unittest


class T(unittest.TestCase):
    def test_good(self):
        self.assertTrue(True)

    def test_dead(self):
        if False:
            self.assertEqual(1, 1)
            self.assertEqual(2, 2)
            self.assertEqual(3, 3)
"""

MOD_EMPTY = """import unittest


class T(unittest.TestCase):
    def test_no_assert(self):
        pass
"""

GOV_IDS = ["tests/governance/test_a.py::T::test_%s" % x for x in
           ("alpha", "beta", "gamma", "delta")]


def gov_stub(pass_n=100, asserts=300, ids=None, skip=0, fail=0):
    """伪造 `bash tools/gate.sh gov` 的输出：SUMMARY + 逐用例标识 + 断言操作数。

    pass_n 与标识条数刻意解耦：stub 只提供「基线数字 + 一份标识样本」，
    真实仓库里两者由 run_gov.py 从同一轮实跑同时产生。
    """
    use = list(ids if ids is not None else GOV_IDS)
    lines = ["[gov] TESTID %s" % x for x in use]
    lines.append("[gov] CASES %d" % (pass_n + fail + skip))
    lines.append("[gov] ASSERTS %d" % asserts)
    lines.append("[gov] EXECASSERTS %d" % asserts)
    lines.append("[gov] SUMMARY suite=gov pass=%d fail=%d skip=%d" % (pass_n, fail, skip))
    return "\n".join(lines) + "\n"


class GovFixture(object):
    def __init__(self, profile="gov_tooling", retired=None):
        self.root = Path(tempfile.mkdtemp(prefix="gmgf-gov-"))
        (self.root / "tools" / "governance").mkdir(parents=True)
        (self.root / "docs" / "features").mkdir(parents=True)
        (self.root / "docs" / "evidence").mkdir(parents=True)
        shutil.copy2(CHECKER, self.root / "tools/governance/check_guard.py")
        shutil.copy2(STATUS, self.root / "tools/feature_status.py")
        shutil.copy2(POLICY, self.root / "tools/governance/policy.json")
        shutil.copy2(RUN_GOV, self.root / "tools/governance/run_gov.py")
        shutil.copy2(EVIDENCE, self.root / "tools/governance/gate_evidence.py")

        self.write("tests/run.gd", RUN_GD)
        self.write("tools/gate.sh", GATE_STUB)
        self.write("tests/compatibility/compat_suite.gd", "extends RefCounted\n")
        self.write("addons/gmgf/core/thing.gd", "extends RefCounted\n")
        self.write("docs/evidence/accept-history.json",
                   json.dumps({"meta": {}, "revisions": []}, ensure_ascii=False, indent=2))
        self.write("docs/evidence/feature-baseline.json",
                   json.dumps({"all": 40, "compat": 10}, ensure_ascii=False, indent=2))
        self.write("docs/progress.md", "# progress\n")
        self.write(".gitignore", ".godot/\n*.log\n")
        self.set_task("F001", profile=profile, retired=retired)
        self.set_task("F002", profile="game_framework")
        self.write_index()
        self.set_gov(gov_stub())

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
    def set_task(self, fid, profile=None, retired=None, title=None):
        task = {
            "id": fid,
            "title": title or ("fixture %s" % fid),
            "acceptance_criteria": ["A1"],
            "allowed_paths": ["addons/gmgf/core/**", "docs/features/%s.json" % fid],
        }
        if profile:
            task["acceptance_profile"] = profile
        if retired:
            task["gov_retired_ids"] = retired
        self.write("docs/features/%s.json" % fid, json.dumps(task, ensure_ascii=False, indent=2))

    def write_index(self):
        self.write("docs/feature-list.json", json.dumps({
            "meta": {"total_features": 2},
            "features": [
                {"id": "F001", "title": "fixture F001", "status": "pending",
                 "depends_on": [], "completed_at": None},
                {"id": "F002", "title": "fixture F002", "status": "pending",
                 "depends_on": [], "completed_at": None},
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

    def status(self, *args, env=None):
        p = subprocess.run([sys.executable, "-B", str(self.root / "tools/feature_status.py")] + list(args),
                           cwd=str(self.root), capture_output=True, text=True, env=env)
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def checker(self, *args):
        p = subprocess.run([sys.executable, "-B", str(self.root / "tools/governance/check_guard.py"),
                            args[0], "--repo", str(self.root)] + list(args[1:]),
                           cwd=str(self.root), capture_output=True, text=True)
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def set_gov(self, text):
        self.write("docs/evidence/gov-stub.txt", text)

    def feature(self, fid="F001"):
        for f in self.read_json("docs/feature-list.json")["features"]:
            if f["id"] == fid:
                return f
        raise KeyError(fid)

    def digest(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location("fsmod", str(self.root / "tools/feature_status.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod.content_digest()[0]

    def make_evidence(self, fid="F001", run_id="r1", all_pass=40, compat_pass=10,
                      gov_pass=120, gov_ids=None, asserts=400, digest=None,
                      skip_gov=False, with_ids=True):
        summaries = {"all": ["SUMMARY suite=all pass=%d fail=0 skip=0" % all_pass],
                     "compat": ["SUMMARY suite=compat pass=%d fail=0 skip=0" % compat_pass]}
        ev = {
            "schema": "gmgf.gate-evidence/1",
            "feature": fid, "run_id": run_id,
            "import_exit": 0, "all_exit": 0, "compat_exit": 0,
            "runner": "independent",
            "candidate_content_digest": digest if digest is not None else self.digest(),
            "policy_version": self.read_json("tools/governance/policy.json")["rule_version"],
            "checker_version": "G-001C/5",
            "engine": "4.5.stable.unittest",
            "commands": ["bash tools/gate.sh all compat gov"],
            "log_paths": [],
            "guard": {"verdict": "ok",
                      "manifest_sha256": self.read_json("tools/governance/trusted.json")["manifest_sha256"]},
        }
        if not skip_gov:
            use = list(gov_ids if gov_ids is not None else GOV_IDS)
            ev["gov_exit"] = 0
            summaries["gov"] = ["SUMMARY suite=gov pass=%d fail=0 skip=0" % gov_pass]
            ev["carrier_metrics"] = {"gov": {"cases": gov_pass, "assert_ops": asserts,
                                             "exec_assert_ops": asserts, "modules": 1}}
        ev["summary_lines"] = summaries
        ev["suites"] = [
            {"name": "all", "pass": all_pass, "fail": 0, "skip": 0, "assertions": all_pass,
             "definition_sha256": "0" * 64, "version": "run.gd@000000000000",
             "ids_sha256": "1" * 64, "test_ids": [], "ids_unavailable": True},
            {"name": "compat", "pass": compat_pass, "fail": 0, "skip": 0, "assertions": compat_pass,
             "definition_sha256": "0" * 64, "version": "run.gd@000000000000",
             "ids_sha256": "2" * 64, "test_ids": [], "ids_unavailable": True},
        ]
        if not skip_gov:
            ids = list(gov_ids if gov_ids is not None else GOV_IDS)
            ev["suites"].append({
                "name": "gov", "pass": gov_pass, "fail": 0, "skip": 0, "assertions": gov_pass,
                "definition_sha256": "3" * 64, "version": "run_gov.py@333333333333",
                "ids_sha256": "4" * 64,
                "test_ids": ids if with_ids else [], "ids_unavailable": not with_ids})
        self.write("docs/evidence/gates/%s/%s/evidence.json" % (fid, run_id),
                   json.dumps(ev, ensure_ascii=False, indent=2))
        return ev

    def make_review(self, fid="F001", run_id="r1"):
        self.write("docs/evidence/reviews/%s-%s.json" % (fid, run_id), json.dumps({
            "schema": "gmgf.review/1", "feature": fid, "run_id": run_id,
            "verdict": "pass", "reviewed_by": "reviewer",
            "candidate_content_digest": self.digest(),
            "at": "2026-12-08T00:00:00Z",
        }, ensure_ascii=False, indent=2))

    def ready(self, fid="F001", run_id="r1", **kw):
        rc, out = self.status("start", fid, "--by", "scheduler")
        assert rc == 0, out
        self.commit("chore: start %s" % fid)
        rc, out = self.status("await", fid, "--by", "scheduler", "--run-id", run_id)
        assert rc == 0, out
        self.commit("chore: await %s" % fid)
        self.make_evidence(fid, run_id, **kw)
        self.make_review(fid, run_id)

    def accept(self, fid="F001", run_id="r1"):
        return self.status("accept", fid, "--by", "reviewer", "--implemented-by", "codex",
                           "--run-id", run_id, "--no-commit")

    def cleanup(self):
        shutil.rmtree(str(self.root), ignore_errors=True)


class FreezeTest(unittest.TestCase):
    """start 冻结基线：验收只与冻结值比，不跟 rolling 基线漂。"""

    def setUp(self):
        self.f = GovFixture()
        rc, out = self.f.status("start", "F001", "--by", "scheduler")
        self.assertEqual(rc, 0, out)

    def tearDown(self):
        self.f.cleanup()

    def test_start_freezes_gov_baseline(self):
        fz = self.f.feature()["frozen_baseline"]
        self.assertEqual(fz["profile"], "gov_tooling")
        self.assertEqual(fz["gov"], 100)
        self.assertEqual(fz["gov_asserts"], 300)
        self.assertEqual(sorted(fz["gov_ids"]), sorted(GOV_IDS))
        self.assertEqual(fz["all"], 40)
        self.assertEqual(fz["compat"], 10)

    def test_start_does_not_run_gov_for_game_framework(self):
        """game_framework 不跑 gov：不许多花一轮治理套件的时间，也不许把 gov 混进判定。"""
        rc, out = self.f.status("start", "F002", "--by", "scheduler")
        self.assertEqual(rc, 0, out)
        fz = self.f.feature("F002")["frozen_baseline"]
        self.assertNotIn("gov", fz)
        self.assertEqual(fz["profile"], "game_framework")

    def test_frozen_baseline_survives_rolling_change(self):
        """rolling 基线被别的 Feature 抬高，也不许抬高本 Feature 的门槛。"""
        self.f.write("docs/evidence/feature-baseline.json",
                     json.dumps({"all": 999, "compat": 10}, ensure_ascii=False))
        self.f.commit("chore: rolling baseline moved")
        self.assertEqual(self.f.feature()["frozen_baseline"]["all"], 40)


class FailClosedTest(unittest.TestCase):
    def setUp(self):
        self.f = None

    def tearDown(self):
        if self.f:
            self.f.cleanup()

    def test_unknown_profile_rejected(self):
        self.f = GovFixture(profile="no_such_type")
        rc, out = self.f.status("start", "F001", "--by", "scheduler")
        self.assertNotEqual(rc, 0, out)
        self.assertIn("未在 policy", out)

    def test_carrier_not_built_rejected(self):
        self.f = GovFixture(profile="editor")
        rc, out = self.f.status("start", "F001", "--by", "scheduler")
        self.assertNotEqual(rc, 0, out)
        self.assertIn("载体尚未建成", out)

    def test_disabled_carrier_rejected(self):
        self.f = GovFixture()
        pol = self.f.read_json("tools/governance/policy.json")
        pol["feature_gate"]["profiles"]["gov_tooling"]["carrier_available"] = False
        self.f.write("tools/governance/policy.json", json.dumps(pol, ensure_ascii=False, indent=2))
        self.f.commit("chore: disable gov carrier")
        rc, out = self.f.status("start", "F001", "--by", "scheduler")
        self.assertNotEqual(rc, 0, out)
        self.assertIn("载体尚未建成", out)

    def test_retired_ids_must_exist(self):
        self.f = GovFixture(retired=["tests/governance/test_a.py::T::test_ghost"])
        rc, out = self.f.status("start", "F001", "--by", "scheduler")
        self.assertNotEqual(rc, 0, out)
        self.assertIn("不存在", out)


class AcceptTest(unittest.TestCase):
    def setUp(self):
        self.f = GovFixture()

    def tearDown(self):
        self.f.cleanup()

    def test_gov_delta_pass(self):
        self.f.ready()
        rc, out = self.f.accept()
        self.assertEqual(rc, 0, out)
        base = self.f.read_json("docs/evidence/feature-baseline.json")
        self.assertEqual(base["gov"], 120)
        self.assertEqual(base["gov_asserts"], 400)
        rev = self.f.read_json("docs/evidence/accept-history.json")["revisions"][-1]
        self.assertEqual(rev["after"]["gov"], 120)
        self.assertEqual(rev["acceptance_profile"], "gov_tooling")

    def test_gov_below_delta_rejected(self):
        self.f.ready(gov_pass=110)
        rc, out = self.f.accept()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("未达 baseline", out)

    def test_all_regression_rejected(self):
        """gov 增长不得以 all 回归为代价。"""
        self.f.ready(all_pass=39)
        rc, out = self.f.accept()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("回归", out)

    def test_missing_gov_suite_rejected(self):
        self.f.ready(skip_gov=True)
        rc, out = self.f.accept()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("gov", out)

    def test_gov_without_ids_rejected(self):
        """无标识不许放行：治理载体按标识集判定。"""
        self.f.ready(with_ids=False)
        rc, out = self.f.accept()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("标识", out)

    def test_removed_id_undeclared_rejected(self):
        ids = [x for x in GOV_IDS if not x.endswith("delta")]
        self.f.ready(gov_ids=ids)
        rc, out = self.f.accept()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("标识", out)

    def test_removed_id_declared_allowed(self):
        retired = ["tests/governance/test_a.py::T::test_delta"]
        self.f.cleanup()
        self.f = GovFixture(retired=retired)
        ids = [x for x in GOV_IDS if not x.endswith("delta")] + \
              ["tests/governance/test_a.py::T::test_epsilon"]
        self.f.ready(gov_ids=ids, gov_pass=120, asserts=420)
        rc, out = self.f.accept()
        self.assertEqual(rc, 0, out)

    def test_split_cases_rejected(self):
        """用例数涨、断言数不动 = 拆旧用例刷量。"""
        self.f.ready(gov_pass=120, asserts=300)
        rc, out = self.f.accept()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("刷量", out)

    def test_profile_drift_rejected(self):
        self.f.ready()
        self.f.set_task("F001", profile="game_framework")
        self.f.commit("chore: change profile after start")
        rc, out = self.f.accept()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("漂移", out)

    def test_game_framework_unchanged(self):
        """默认类型行为与 G-001B 一致：all +20，不看 gov。"""
        self.f.ready(fid="F002", all_pass=60)
        rc, out = self.f.accept(fid="F002")
        self.assertEqual(rc, 0, out)
        base = self.f.read_json("docs/evidence/feature-baseline.json")
        self.assertNotIn("gov", base)

    def test_gov_feature_without_frozen_rejected(self):
        """未 start 冻结就验收 = 门槛无从判定：不许退化成「基线 0」蒙过 +20。"""
        self.f.make_evidence(gov_pass=120)
        self.f.make_review()
        rc, out = self.f.accept()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("冻结", out)

    def test_game_framework_below_delta_rejected(self):
        self.f.ready(fid="F002", all_pass=59)
        rc, out = self.f.accept(fid="F002")
        self.assertNotEqual(rc, 0, out)
        self.assertIn("未达 baseline", out)


class RunnerTest(unittest.TestCase):
    """run_gov.py 自身：可复算、标识稳定、跳过与零断言一律不放行。"""

    def setUp(self):
        self.f = GovFixture()
        (self.f.root / "tests" / "governance").mkdir(parents=True, exist_ok=True)
        self.runner = self.f.root / "tools" / "governance" / "run_gov.py"

    def tearDown(self):
        self.f.cleanup()

    def run_once(self):
        p = subprocess.run([sys.executable, "-B", str(self.runner)], cwd=str(self.f.root),
                           capture_output=True, text=True)
        return p.returncode, (p.stdout or "") + (p.stderr or "")

    def test_counts_ids_and_asserts(self):
        self.f.write("tests/governance/test_a.py", MOD_OK)
        rc, out = self.run_once()
        self.assertEqual(rc, 0, out)
        self.assertIn("SUMMARY suite=gov pass=2 fail=0 skip=0", out)
        self.assertIn("[gov] TESTID tests/governance/test_a.py::T::test_alpha", out)
        self.assertIn("[gov] ASSERTS 2", out)

    def test_reproducible(self):
        self.f.write("tests/governance/test_a.py", MOD_OK)
        rc1, out1 = self.run_once()
        rc2, out2 = self.run_once()
        self.assertEqual((rc1, rc2), (0, 0))
        self.assertEqual(out1, out2)

    def test_skip_rejected(self):
        self.f.write("tests/governance/test_a.py", MOD_SKIP)
        rc, out = self.run_once()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("skip=1", out)

    def test_expected_failure_rejected(self):
        """@expectedFailure 不能当免死金牌：它不计通过，且出现即判套件失败。"""
        self.f.write("tests/governance/test_a.py", MOD_XFAIL)
        rc, out = self.run_once()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("fail=1", out)

    def test_dead_code_asserts_not_counted_as_executed(self):
        """死代码能刷高 AST 断言数，但执行断言数不变；两者必须分开报。"""
        self.f.write("tests/governance/test_a.py", MOD_DEADCODE)
        rc, out = self.run_once()
        self.assertEqual(rc, 0, out)
        ast_n = int([l for l in out.splitlines() if l.startswith("[gov] ASSERTS ")][-1].split()[2])
        exe_n = int([l for l in out.splitlines() if l.startswith("[gov] EXECASSERTS ")][-1].split()[2])
        self.assertEqual(ast_n, 4, out)      # 1 条活断言 + 3 条死代码断言
        self.assertEqual(exe_n, 1, out)      # 只有活的那条真跑了

    def test_zero_assert_case_rejected(self):
        self.f.write("tests/governance/test_a.py", MOD_EMPTY)
        rc, out = self.run_once()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("EMPTYASSERT", out)

    def test_empty_suite_rejected(self):
        rc, out = self.run_once()
        self.assertNotEqual(rc, 0, out)


FAKE_GODOT = """#!/usr/bin/env bash
case "$*" in
  *--version*) echo "4.5.stable.fake" ; exit 0 ;;
  *--import*)  exit 0 ;;
esac
echo "SUMMARY suite=all pass=1 fail=0 skip=0"
exit 0
"""


class GateContractTest(unittest.TestCase):
    """契约测试：不用桩，直接跑真实 tools/gate.sh 的 gov 分支。

    P0 回归点：measure_gov() 与 gate_evidence 都从 `bash tools/gate.sh gov` 的 **stdout**
    里读 `[gov] TESTID / ASSERTS / EXECASSERTS`。只要 gate.sh 把这些行吞掉，
    真实仓库里任何 gov/mixed Feature 都无法立项——而桩测试永远是绿的。
    所以这里必须让真文件上场：真 gate.sh + 假 Godot（只喂 SUMMARY）+ 真 run_gov.py。
    """

    SAMPLE = """import unittest


class T(unittest.TestCase):
    def test_one(self):
        self.assertEqual(1, 1)

    def test_two(self):
        self.assertTrue(True)
"""

    def setUp(self):
        self.f = GovFixture()
        shutil.copy2(REPO / "tools" / "gate.sh", self.f.root / "tools/gate.sh")
        # 18th R18-01：真实 gate.sh 现在依赖 gate_check.py 与门禁下限文件（信任锚）。
        # 夹具必须把它们一起搬过来，否则 gate.sh 会 fail-closed——这正是设计意图。
        shutil.copy2(REPO / "tools" / "governance" / "gate_check.py",
                     self.f.root / "tools" / "governance" / "gate_check.py")
        self.f.write("tools/governance/gate_expectations.json", json.dumps({
            "schema": 1, "canary_suite": "failcheck", "suites": ["gov"],
            "per_suite_min_pass": {"gov": 2}, "all_min_pass": 2,
            "governance": {"min_execasserts": 2}}, ensure_ascii=False, indent=2) + "\n")
        self.f.write("tests/governance/test_sample.py", self.SAMPLE)
        self.f.write("tools/fake_godot.sh", FAKE_GODOT)
        # 假引擎要真被执行（gate.sh 直接调用它），POSIX 下必须有执行位；
        # 缺执行位时 Linux 报 Permission denied（rc=126），_import_ 步骤失败。
        os.chmod(str(self.f.root / "tools" / "fake_godot.sh"), 0o755)
        # G-021：tools/gate.sh 是受保护文件，替换它有独立治理变更授权
        # （按内容摘要授权，一条授权只覆盖这一次字节，不能永久放行）。
        import hashlib
        changed = ["tools/gate.sh", "tools/governance/gate_check.py",
                   "tools/governance/gate_expectations.json"]
        self.f.write("docs/evidence/guard/governance-changes.jsonl", json.dumps(
            {"authorized_by": "fixture", "reason": "契约测试：换成真实 gate.sh + 门禁判据",
             "files": [{"path": p, "sha256": hashlib.sha256(
                 (self.f.root / p).read_bytes()).hexdigest()} for p in changed]},
            ensure_ascii=False) + "\n")
        self.f.commit("contract: real gate.sh + fake engine")
        rc, out = self.f.checker("baseline", "--authorized-by", "fixture", "--reason", "contract")
        self.assertEqual(rc, 0, out)
        self.f.commit("contract: baseline")
        rc, out = self.f.checker("seal", "--by", "fixture")
        self.assertEqual(rc, 0, out)
        self.f.commit("contract: seal")
        self.env = dict(os.environ)
        self.env["GODOT_BIN"] = str(self.f.root / "tools" / "fake_godot.sh").replace("\\", "/")
        self.env["PYTHON"] = sys.executable

    def test_start_freezes_real_gov_numbers(self):
        rc, out = self.f.status("start", "F001", env=self.env)
        self.assertEqual(rc, 0, out)
        fb = self.f.feature("F001")["frozen_baseline"]
        # 真跑 test_sample.py：2 个用例、2 条断言
        self.assertEqual(fb["gov"], 2, fb)
        self.assertEqual(fb["gov_asserts"], 2, fb)
        self.assertEqual(len(fb["gov_ids"]), 2, fb)
        for one in fb["gov_ids"]:
            self.assertIn("tests/governance/test_sample.py::T::test_", one)

    def test_measure_gov_reads_ids_from_gate_output(self):
        rc, out = self.f.status("start", "F001", env=self.env)
        self.assertEqual(rc, 0, out)
        self.assertNotIn("ids=0", out)
        self.assertNotIn("asserts=None", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
