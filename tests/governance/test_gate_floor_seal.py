"""封印侧门禁下限判据（19th：R18-01 + 第二审查者 V-04/V-05/V-08）。

`_gate_floor_problems` 是「不许靠改 gate_expectations.json 把门禁调松」的封印层兜底。
它必须：套件只增不减、每套件下限不降、汇总/gov 下限不降、探针不改名、文件不可删、
文件形状坏（null/[]/空登记）当判据拒绝而不是崩栈。

⚠ 只测这一条纯函数 + 真 Git 仓，不启动 Godot。
"""

import json
import os
import shutil
import types
import subprocess
import tempfile
import unittest

from tools.governance import check_guard as G

REL = G.GATE_EXP_REL


def _git(repo, *args):
    r = subprocess.run(["git"] + list(args), cwd=repo, capture_output=True, text=True)
    assert r.returncode == 0, r.stderr
    return r.stdout


def floors(suites, per_suite, all_min, gov, canary="failcheck"):
    return json.dumps({
        "schema": 1,
        "canary_suite": canary,
        "suites": suites,
        "per_suite_min_pass": per_suite,
        "all_min_pass": all_min,
        "governance": {"min_execasserts": gov},
    }, ensure_ascii=False, indent=2, sort_keys=True)


BASE = floors(["all", "gov", "probe"], {"all": 30, "gov": 4, "probe": 24}, 58, 100)


class Base(unittest.TestCase):
    def setUp(self):
        self.repo = tempfile.mkdtemp(prefix="gfloor_")
        self.addCleanup(shutil.rmtree, self.repo, True)
        _git(self.repo, "init", "-q")
        _git(self.repo, "config", "user.email", "t@t")
        _git(self.repo, "config", "user.name", "t")
        self.write(".keep", "x")
        self.commit("init")

    def write(self, rel, body):
        p = os.path.join(self.repo, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(body)

    def commit(self, msg):
        _git(self.repo, "add", "-A")
        # --allow-empty：同值重写也要能成一次提交（否则 "nothing to commit" 让用例失真）
        _git(self.repo, "commit", "-q", "--allow-empty", "-m", msg)
        return _git(self.repo, "rev-parse", "HEAD").strip()

    def put_floor(self, body, msg="floor"):
        self.write(REL, body)
        return self.commit(msg)


class FirstRegistration(Base):
    def test_first_registration_allowed(self):
        """历史里从未有该文件：首次登记放行（由 Owner 审那一份 diff）。"""
        head = self.put_floor(BASE)
        self.assertEqual(G._gate_floor_problems(self.repo, None, head), [])
        self.assertEqual(G._gate_floor_problems(self.repo, head, head), [])


class Regression(Base):
    def setUp(self):
        super().setUp()
        self.old = self.put_floor(BASE)

    def test_raise_allowed(self):
        head = self.put_floor(floors(["all", "gov", "probe", "unit"],
                                     {"all": 30, "gov": 4, "probe": 26, "unit": 9},
                                     69, 120), "raise")
        self.assertEqual(G._gate_floor_problems(self.repo, self.old, head), [])

    def test_lower_one_suite_rejected(self):
        head = self.put_floor(floors(["all", "gov", "probe"],
                                     {"all": 30, "gov": 4, "probe": 20}, 58, 100), "lower")
        probs = G._gate_floor_problems(self.repo, self.old, head)
        self.assertTrue(any("probe" in p and "降低" in p for p in probs), probs)

    def test_drop_suite_rejected(self):
        head = self.put_floor(floors(["all", "probe"], {"all": 30, "probe": 24}, 58, 100), "drop")
        probs = G._gate_floor_problems(self.repo, self.old, head)
        self.assertTrue(any("套件被删除" in p and "gov" in p for p in probs), probs)

    def test_lower_all_and_gov_rejected(self):
        head = self.put_floor(floors(["all", "gov", "probe"],
                                     {"all": 10, "gov": 2, "probe": 9}, 21, 50), "lower2")
        probs = G._gate_floor_problems(self.repo, self.old, head)
        self.assertTrue(any("all_min_pass 被降低" in p for p in probs), probs)
        self.assertTrue(any("gov 断言下限被降低" in p for p in probs), probs)

    def test_rename_canary_rejected(self):
        head = self.put_floor(floors(["all", "gov", "probe"],
                                     {"all": 30, "gov": 4, "probe": 24}, 58, 100,
                                     canary="other"), "canary")
        probs = G._gate_floor_problems(self.repo, self.old, head)
        self.assertTrue(any("探针套件被改名" in p for p in probs), probs)

    def test_delete_file_rejected(self):
        os.remove(os.path.join(self.repo, REL))
        head = self.commit("del")
        probs = G._gate_floor_problems(self.repo, self.old, head)
        self.assertTrue(any("被删除" in p for p in probs), probs)


class Shapes(Base):
    """V-05：坏形状要当判据拒绝（rc=9），不许 AttributeError 崩栈。"""

    def setUp(self):
        super().setUp()
        self.old = self.put_floor(BASE)

    def test_null_document(self):
        head = self.put_floor("null", "null")
        probs = G._gate_floor_problems(self.repo, self.old, head)
        self.assertTrue(any("不是对象" in p for p in probs), probs)

    def test_array_document(self):
        head = self.put_floor("[]", "arr")
        probs = G._gate_floor_problems(self.repo, self.old, head)
        self.assertTrue(any("不是对象" in p for p in probs), probs)

    def test_empty_suites(self):
        head = self.put_floor(floors([], {}, 0, 0), "empty")
        probs = G._gate_floor_problems(self.repo, self.old, head)
        self.assertTrue(probs and any("没有登记任何套件" in p for p in probs), probs)

    def test_all_lower_than_sum(self):
        head = self.put_floor(floors(["all", "gov", "probe"],
                                     {"all": 30, "gov": 4, "probe": 24}, 10, 100), "bad-sum")
        probs = G._gate_floor_problems(self.repo, self.old, head)
        self.assertTrue(any("自相矛盾" in p for p in probs), probs)


class FirstSealWindow(Base):
    """R2/R01：**首封窗口**（old_com 为空、trusted.json 里没有 snapshot）也必须继承历史下限。

    第三方复审实测：候选仓里「下限文件已入库、trusted.json 之后再没变过」，
    旧实现只按 `git log -- trusted.json` 取历史 → `history_len=0`，
    把 ability 39→38 后 `problems=[]`，首封就能把门口悄悄调松。
    """

    def setUp(self):
        super().setUp()
        self.old = self.put_floor(BASE)

    def test_lower_rejected_without_old_root(self):
        head = self.put_floor(floors(["all", "gov", "probe"],
                                     {"all": 30, "gov": 4, "probe": 20}, 58, 100), "lower")
        probs = G._gate_floor_problems(self.repo, None, head)
        self.assertTrue(any("probe" in p and "降低" in p for p in probs), probs)

    def test_lower_rejected_after_root_cleared(self):
        """baseline 清空旧可信根（trusted.json 不存在）后仍然拦得住。"""
        tpath = os.path.join(self.repo, G.TRUSTED_REL)
        if os.path.exists(tpath):
            os.remove(tpath)
        head = self.put_floor(floors(["all", "gov", "probe"],
                                     {"all": 30, "gov": 4, "probe": 20}, 58, 100), "lower2")
        probs = G._gate_floor_problems(self.repo, None, head)
        self.assertTrue(any("probe" in p and "降低" in p for p in probs), probs)

    def test_same_value_allowed(self):
        head = self.put_floor(floors(["all", "gov", "probe"],
                                     {"all": 30, "gov": 4, "probe": 24}, 58, 100), "same")
        self.assertEqual(G._gate_floor_problems(self.repo, None, head), [])

    def test_raise_allowed(self):
        # 抬高套件下限必须同步抬高汇总下限（all_min_pass >= 各套件下限之和）
        head = self.put_floor(floors(["all", "gov", "probe"],
                                     {"all": 31, "gov": 4, "probe": 25}, 60, 100), "raise")
        self.assertEqual(G._gate_floor_problems(self.repo, None, head), [])

    def test_delete_after_root_cleared_rejected(self):
        os.remove(os.path.join(self.repo, REL))
        head = self.commit("del")
        probs = G._gate_floor_problems(self.repo, None, head)
        self.assertTrue(any("被删除" in p for p in probs), probs)

    def test_corrupt_history_blob_rejected(self):
        """历史里有坏 JSON：必须 fail-closed，不许当「没有历史」。"""
        self.write(REL, "{ not json")
        self.commit("corrupt")
        head = self.put_floor(floors(["all", "gov", "probe"],
                                     {"all": 30, "gov": 4, "probe": 24}, 58, 100), "restore")
        probs = G._gate_floor_problems(self.repo, None, head)
        self.assertTrue(any("形状非法" in p for p in probs), probs)

    def test_bad_snapshot_shape_rejected(self):
        self.write(G.TRUSTED_REL, json.dumps({"schema": G.SCHEMA_TRUSTED, "gate_floor": []}))
        head = self.put_floor(floors(["all", "gov", "probe"],
                                     {"all": 30, "gov": 4, "probe": 20}, 58, 100), "lower3")
        probs = G._gate_floor_problems(self.repo, None, head)
        self.assertTrue(any("形状非法" in p for p in probs), probs)


class SealLevelWindow(Base):
    """R2/R02 复审 P1-01：**封印入口**必须真的走到下限比较，而不是只在纯函数里对。

    第三方复审构造：仓里先有 trusted，然后移除、重跑 baseline（清根 → old_com 为空），
    再把 ability 39→38 提交、重建清单、seal —— 旧实现 seal rc=0 并把 38 写进快照，
    尽管 `_gate_floor_problems()` 单独调用能报出「被降低」。
    根因：seal 里的下限比较被放在 `if old_com:` 分支内，首封窗口整体跳过。
    """

    def setUp(self):
        # 最小可封印仓：真 git + 真 cmd_baseline/cmd_seal，不启动 Godot。
        self.repo = tempfile.mkdtemp(prefix="gseal_")
        self.addCleanup(shutil.rmtree, self.repo, True)
        _git(self.repo, "init", "-q")
        _git(self.repo, "config", "user.email", "t@t")
        _git(self.repo, "config", "user.name", "t")
        self.write(".keep", "x")
        self.commit("init")

    def baseline_and_seal(self):
        rep = {"verdict": "ok", "reasons": [], "warnings": []}
        rc = G.cmd_baseline(self.repo, types.SimpleNamespace(authorized_by="qa", reason="probe"), rep)
        self.assertEqual(rc, 0, rep)
        self.commit("baseline")
        rep2 = {"verdict": "ok", "reasons": [], "warnings": []}
        rc2 = G.cmd_seal(self.repo, types.SimpleNamespace(by="qa", drop=None), rep2)
        return rc2, rep2

    def test_first_window_lowering_is_rejected_by_seal(self):
        self.put_floor(BASE, "floor39")
        self.put_floor(floors(["all", "gov", "probe"], {"all": 30, "gov": 4, "probe": 20},
                              58, 100), "floor38-lowered")
        rc, rep = self.baseline_and_seal()
        self.assertEqual(rc, 9, rep)
        self.assertTrue(any("SEAL_GATE_FLOOR_REGRESSION" in r for r in rep["reasons"]), rep)
        self.assertTrue(any("probe" in r and "降低" in r for r in rep["reasons"]), rep)

    def test_first_window_same_value_is_allowed_by_seal(self):
        self.put_floor(BASE, "floor39")
        self.put_floor(BASE, "floor39-again")
        rc, rep = self.baseline_and_seal()
        self.assertEqual(rc, 0, rep)

    def test_first_window_deleted_floor_is_rejected_by_seal(self):
        self.put_floor(BASE, "floor39")
        os.remove(os.path.join(self.repo, G.GATE_EXP_REL))
        self.commit("delete floor")
        rc, rep = self.baseline_and_seal()
        self.assertEqual(rc, 9, rep)
        self.assertTrue(any("SEAL_GATE_FLOOR_REGRESSION" in r for r in rep["reasons"]), rep)

    def test_history_canary_conflict_is_rejected_by_seal(self):
        """R2 复审 P2-01：历史里探针名出现过两个值，不能只保留第一个当基准。"""
        self.put_floor(BASE, "floor39-failcheck")
        self.put_floor(floors(["all", "gov", "probe"], {"all": 30, "gov": 4, "probe": 24},
                              58, 100, canary="secondary"), "floor39-secondary")
        self.put_floor(BASE, "floor39-back-to-failcheck")
        rc, rep = self.baseline_and_seal()
        self.assertEqual(rc, 9, rep)
        self.assertTrue(any("探针套件名在历史里出现过多个值" in r for r in rep["reasons"]), rep)


class TrustedSnapshot(Base):
    """V-04：旧可信根没有该文件，但 trusted 快照里有历史高值 → 降低仍要被拦。"""

    def test_snapshot_blocks_lowering(self):
        head = self.put_floor(floors(["all", "gov", "probe"],
                                     {"all": 30, "gov": 4, "probe": 20}, 58, 100), "lower")
        self.write(G.TRUSTED_REL, json.dumps({
            "schema": G.SCHEMA_TRUSTED,
            "gate_floor": {"suites": ["all", "gov", "probe"],
                           "per_suite_min_pass": {"all": 30, "gov": 4, "probe": 24},
                           "all_min_pass": 58,
                           "governance": {"min_execasserts": 100},
                           "canary_suite": "failcheck"},
        }, ensure_ascii=False, indent=2, sort_keys=True))
        probs = G._gate_floor_problems(self.repo, None, head)   # old_com 为空＝首封
        self.assertTrue(any("probe" in p and "降低" in p for p in probs), probs)


if __name__ == "__main__":
    unittest.main()
