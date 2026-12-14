#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""F065 / B-L05 正向与负向测试：四项路径检查 + 正向白名单 + 字段级 + 内容级。

运行：python tests/governance/test_path_guard.py
每个用例都在临时 Git 仓库里跑真实 git 命令，不 mock。
规则来源：GI-03 V1.3 §8.1–§8.4、G-002-GATE-POLICY §4（内置常量，见 check_guard.py）。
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

ALLOWED = [
    "docs/features/F001.json",
    "tests/unit/**",
    "addons/gmgf/core/**",
]

FEATURE_LIST = {
    "schema": "gmgf.feature-list/1",
    "features": [{
        "id": "F001",
        "title": "fixture",
        "status": "todo",
        "allowed_paths": ALLOWED,
    }],
}

CONTRACT = {
    "id": "F001",
    "title": "fixture",
    "status": "todo",
    "allowed_paths": ALLOWED,
    "scenarios": ["CT-01"],
}

FILES = {
    "tools/gate.sh": "#!/usr/bin/env bash\necho gate\n",
    "tests/unit/a.gd": "extends RefCounted\n",
    "addons/gmgf/core/x.gd": "extends RefCounted\n",
    "docs/features/F001.json": json.dumps(CONTRACT, ensure_ascii=False, indent=2) + "\n",
    "docs/feature-list.json": json.dumps(FEATURE_LIST, ensure_ascii=False, indent=2) + "\n",
    "docs/evidence/gates/G-000/legacy/gate.log": "legacy evidence log\n",
    ".gitignore": ".godot/\n*.tmp\n",
}

AUTH = {
    "schema": "gmgf.task-authorization/1",
    "feature": "F001",
    "base_commit": "",
    "allowed_paths": ALLOWED,
    "spec_files": ["docs/features/F001.json"],
    "rule_version": "G-001A/2",
}


class Fixture(object):
    def __init__(self):
        self.root = Path(tempfile.mkdtemp(prefix="gmgf-path-"))
        (self.root / "tools" / "governance").mkdir(parents=True)
        shutil.copy2(CHECKER, self.root / "tools" / "governance" / "check_guard.py")
        for rel, text in FILES.items():
            self.write(rel, text)
        self.git("init", "-q", "-b", "main")
        self.git("config", "core.autocrlf", "false")
        self.git("config", "user.name", "fixture")
        self.git("config", "user.email", "fixture@local")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "init")
        self.base = self.head()
        self.git("update-ref", "refs/remotes/origin/main", self.base)
        # 冻结记录由 start 引入：base_commit + frozen_baseline 写进 feature-list
        fl = dict(FEATURE_LIST)
        fl["features"] = [dict(FEATURE_LIST["features"][0], base_commit=self.base,
                               frozen_baseline={"gov": 1, "gov_asserts": 1})]
        self.write("docs/feature-list.json",
                   json.dumps(fl, ensure_ascii=False, indent=2) + "\n")
        self.freeze_commit = self.commit("freeze")
        auth = dict(AUTH)
        auth["base_commit"] = self.base
        self.write("docs/evidence/guard/F001-auth.json",
                   json.dumps(auth, ensure_ascii=False, indent=2) + "\n")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "authorization")

    def git(self, *args):
        p = subprocess.run(["git"] + list(args), cwd=str(self.root),
                           capture_output=True, text=True)
        if p.returncode != 0:
            raise AssertionError("git %s 失败：%s" % (" ".join(args), p.stderr))
        return p.stdout

    def try_git(self, *args):
        return subprocess.run(["git"] + list(args), cwd=str(self.root),
                              capture_output=True, text=True).returncode

    def guard(self, *args):
        p = subprocess.run([sys.executable, str(self.root / "tools/governance/check_guard.py"),
                            args[0], "--repo", str(self.root)] + list(args[1:]),
                           cwd=str(self.root), capture_output=True, text=True)
        return p.returncode, p.stdout + p.stderr

    def check(self, *extra):
        return self.guard("check-paths", "--feature", "F001", "--base", self.base, *extra)

    def write(self, rel, text):
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8", newline="\n")

    def write_bytes(self, rel, data):
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(data)

    def commit(self, msg="change"):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", msg)
        return self.head()

    def head(self):
        return self.git("rev-parse", "HEAD").strip()

    def cleanup(self):
        shutil.rmtree(str(self.root), ignore_errors=True)


class FourPathTest(unittest.TestCase):
    def setUp(self):
        self.f = Fixture()

    def tearDown(self):
        self.f.cleanup()

    def test_clean_baseline_ok(self):
        rc, out = self.f.check()
        self.assertEqual(rc, 0, out)
        self.assertIn("GUARD check-paths OK", out)

    def test_json_report_has_four_paths(self):
        rc, out = self.f.guard("check-paths", "--feature", "F001", "--base", self.f.base, "--json")
        self.assertEqual(rc, 0, out)
        doc = json.loads(out[out.index("{"):])
        self.assertEqual(sorted(doc["four_paths"].keys()), ["P-1", "P-2", "P-3", "P-4"])
        self.assertEqual(doc["rule"], "GI03/8.1-8.4+POLICY/4")

    def test_staged_whitelisted_change_ok(self):
        self.f.write("tests/unit/a.gd", "extends RefCounted\n# edit\n")
        self.f.git("add", "-A")
        rc, out = self.f.check("--json")
        self.assertEqual(rc, 0, out)
        doc = json.loads(out[out.index("{"):])
        self.assertEqual(doc["four_paths"]["P-1"]["paths"], 1)

    def test_staged_outside_path_rejected(self):
        self.f.write("src/app.js", "hidden\n")
        self.f.git("add", "-A")
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("P-5", out)

    def test_committed_outside_path_rejected(self):
        self.f.write("src/app.js", "hidden\n")
        self.f.commit()
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("src/app.js", out)

    def test_committed_whitelisted_change_ok(self):
        self.f.write("tests/unit/a.gd", "extends RefCounted\n# ok\n")
        self.f.commit()
        rc, out = self.f.check()
        self.assertEqual(rc, 0, out)

    def test_deleted_whitelisted_file_ok(self):
        self.f.git("rm", "-q", "tests/unit/a.gd")
        self.f.git("commit", "-q", "-m", "delete")
        rc, out = self.f.check()
        self.assertEqual(rc, 0, out)

    def test_forbidden_log_new_file_rejected(self):
        self.f.write("tests/unit/run.log", "noise\n")
        self.f.commit()
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("禁止路径", out)

    def test_legacy_tracked_log_not_reported(self):
        # 基线里已存在的 docs/evidence/**/gate.log 属历史遗留，不追溯
        rc, out = self.f.check("--json")
        self.assertEqual(rc, 0, out)
        doc = json.loads(out[out.index("{"):])
        self.assertEqual(doc["four_paths"]["P-3"]["paths"], 0)

    def test_new_tracked_attempt_file_rejected_by_p3(self):
        self.f.write("notes/attempt1.md", "draft\n")
        self.f.commit()
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("P-3", out)

    def test_missing_remote_fails_closed(self):
        self.f.try_git("update-ref", "-d", "refs/remotes/origin/main")
        rc, out = self.f.check()
        self.assertEqual(rc, 2, out)
        self.assertIn("无法判定待推送范围", out)

    def test_unknown_base_fails_closed(self):
        rc, out = self.f.guard("check-paths", "--feature", "F001",
                               "--base", "0" * 40)
        self.assertEqual(rc, 2, out)

    def test_missing_authorization_rejected(self):
        rc, out = self.f.guard("check-paths", "--feature", "F999")
        self.assertEqual(rc, 8, out)


class ContentRuleTest(unittest.TestCase):
    def setUp(self):
        self.f = Fixture()

    def tearDown(self):
        self.f.cleanup()

    def test_credential_assignment_rejected(self):
        value = "a1" * 12  # 24 字符，形态上像令牌；拼装写出，避免本文件自身含字面凭据
        self.f.write("tests/unit/b.gd", 'var cfg = {"' + "api" + '_key": "' + value + '"}\n')
        self.f.commit()
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("CRED_ASSIGN", out)

    def test_private_key_block_rejected(self):
        head = "-----BEGIN RSA " + "PRIVATE KEY-----"  # 拼装写出，避免本文件自身含私钥头
        self.f.write("tests/unit/key.txt", head + "\nMIIE\n")
        self.f.commit()
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("CRED_PRIVATE_KEY", out)

    def test_absolute_home_path_rejected(self):
        home = "C:" + "\\" + "Users" + "\\" + "someone\\project"  # 拼装写出，避免本文件自身含绝对家目录
        self.f.write("tests/unit/c.gd", "# 路径 " + home + "\n")
        self.f.commit()
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("PATH_ABS_HOME", out)

    def test_machine_name_rejected(self):
        self.f.write("tests/unit/d.gd", "# host FIXTUREHOST-01\n")
        self.f.commit()
        rc, out = self.f.check("--hostname", "FIXTUREHOST-01")
        self.assertEqual(rc, 3, out)
        self.assertIn("MACHINE_NAME", out)

    def test_binary_not_scanned(self):
        blob = b"\x89PNG\r\n\x1a\n\x00" + b"api" + b"_key: " + b"z" * 24
        self.f.write_bytes("tests/unit/tex.bin", blob)
        self.f.commit()
        rc, out = self.f.check()
        self.assertEqual(rc, 0, out)

    def test_oversized_text_rejected(self):
        self.f.write("tests/unit/big.txt", "x" * (1024 * 1024 + 10))
        self.f.commit()
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("超过", out)

    def test_clean_whitelisted_text_ok(self):
        self.f.write("tests/unit/e.gd", "extends RefCounted\n# 普通注释\n")
        self.f.commit()
        rc, out = self.f.check()
        self.assertEqual(rc, 0, out)


class FieldRuleTest(unittest.TestCase):
    def setUp(self):
        self.f = Fixture()

    def tearDown(self):
        self.f.cleanup()

    def _mutate_entry(self, **kw):
        doc = json.loads(self.f.root.joinpath("docs/feature-list.json").read_text(encoding="utf-8"))
        doc["features"][0].update(kw)
        self.f.write("docs/feature-list.json", json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
        self.f.commit()

    def test_status_change_allowed(self):
        self._mutate_entry(status="running")
        rc, out = self.f.check()
        self.assertEqual(rc, 0, out)

    def test_allowed_paths_change_rejected(self):
        self._mutate_entry(allowed_paths=ALLOWED + ["src/**"])
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("allowed_paths", out)

    def test_unknown_field_rejected(self):
        self._mutate_entry(sneaky="x")
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("不在可变白名单内", out)

    def test_contract_scenarios_change_rejected(self):
        self.f.write("docs/features/F001.json",
                     json.dumps(dict(CONTRACT, scenarios=["CT-01", "CT-02"]),
                                ensure_ascii=False, indent=2) + "\n")
        self.f.commit()
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("scenarios", out)

    def test_entry_deletion_rejected(self):
        self.f.write("docs/feature-list.json",
                     json.dumps({"schema": "gmgf.feature-list/1", "features": []},
                                ensure_ascii=False, indent=2) + "\n")
        self.f.commit()
        rc, out = self.f.check()
        # 删除后现在由冻结锚先拒（rc2 SCHEMA_INVALID），此前是字段级 rc3；两者都属拒绝，
        # 断言改为「必须拒绝且明确指出条目缺失」，不给删除留任何 rc0 空间。
        self.assertNotEqual(rc, 0, out)
        self.assertTrue(("被删除" in out) or ("条目缺失" in out), out)


class AuthAnchorTest(unittest.TestCase):
    """P1-05 / P1-08：授权面与基线必须锚在冻结数据上，不能由 auth 自证。"""

    def setUp(self):
        import importlib.util
        import tempfile
        self.tmp = tempfile.mkdtemp(prefix="gmgf-authanchor-")
        self.addCleanup(shutil.rmtree, self.tmp, True)
        os.makedirs(os.path.join(self.tmp, "docs", "features"))
        self.write("docs/features/F001.json", {"id": "F001", "allowed_paths": ["tools/**"]})
        self.write("docs/feature-list.json", {"features": [{
            "id": "F001", "status": "in_progress", "base_commit": "a" * 40,
            "frozen_baseline": {"gov": 1}}]})
        mod_path = str(CHECKER)
        spec = importlib.util.spec_from_file_location("cg_for_authanchor", str(mod_path))
        self.cg = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.cg)

    def write(self, rel, obj):
        full = os.path.join(self.tmp, rel)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8") as fh:
            json.dump(obj, fh, ensure_ascii=False)

    def auth(self, **kw):
        base = {"feature": "F001", "base_commit": "a" * 40,
                "allowed_paths": ["tools/**"], "spec_files": ["docs/features/F001.json"]}
        base.update(kw)
        return base

    def test_base_commit_mismatch_rejected(self):
        probs = self.cg.auth_scope_problems(self.tmp, "F001", self.auth(base_commit="b" * 40))
        self.assertTrue(any("base_commit" in p for p in probs), probs)

    def test_spec_files_without_contract_rejected(self):
        probs = self.cg.auth_scope_problems(self.tmp, "F001", self.auth(spec_files=["docs/policy.md"]))
        self.assertTrue(any("spec_files" in p for p in probs), probs)

    def test_new_protocol_contract_requires_allowed_paths(self):
        self.write("docs/features/F001.json", {"id": "F001"})
        probs = self.cg.auth_scope_problems(self.tmp, "F001", self.auth())
        self.assertTrue(any("必须声明非空 allowed_paths" in p for p in probs), probs)

    def test_allowed_paths_mismatch_rejected_while_open(self):
        probs = self.cg.auth_scope_problems(self.tmp, "F001", self.auth(allowed_paths=["tools/**", "docs/**"]))
        self.assertTrue(any("与合同不一致" in p for p in probs), probs)

    def _accept_fixture(self):
        """已验收历史的证据形状（真产物形状：tx + 64 位摘要 + 命令列表 + 审查文件）。"""
        self.write("docs/feature-list.json", {"features": [{
            "id": "F001", "status": "done", "base_commit": "a" * 40,
            "frozen_baseline": {"gov": 1}}]})
        self.write("docs/evidence/gates/F001/20260101T000000Z-f001-abcdef0/evidence.json",
                   {"feature": "F001", "candidate_content_digest": "d" * 64,
                    "commands": [{"cmd": "gate.sh all", "rc": 0}]})
        self.write("docs/evidence/reviews/F001.json", {"verdict": "pass"})
        self.write("docs/evidence/accept-history.json", {"revisions": [{
            "feature": "F001", "tx_id": "tx-F001-aaaaaaaaaaaa",
            "evidence": "docs/evidence/gates/F001/20260101T000000Z-f001-abcdef0/evidence.json",
            "review": "docs/evidence/reviews/F001.json"}]})
        # G-017：历史记录缺内容摘要 → 白名单（同一提交进树）担保
        import hashlib
        import os as _os
        with open(_os.path.join(self.tmp, "docs/evidence/gates/F001/20260101T000000Z-f001-abcdef0/evidence.json"), "rb") as fh:
            ev_sha = hashlib.sha256(fh.read().replace(b"\r\n", b"\n")).hexdigest()
        self.write("tools/governance/legacy-revisions.json", {
            "schema": "gmgf/legacy-revisions/1",
            "revisions": [{"tx_id": "tx-F001-aaaaaaaaaaaa", "feature": "F001",
                           "evidence_sha256": ev_sha}]})
        self._seal_fixture()

    def _seal_fixture(self):
        """G-017：把 fixture 做成真实封印态（可信根指向含历史的提交）。"""
        import os as _os
        import subprocess as _sp

        def g(*a):
            return _sp.run(["git"] + list(a), cwd=self.tmp, capture_output=True, text=True,
                           check=True).stdout.strip()

        if not _os.path.isdir(_os.path.join(self.tmp, ".git")):
            g("init", "-q")
            g("config", "user.email", "g017@example.invalid")
            g("config", "user.name", "G-017 fixture")
        g("add", "-A")
        g("commit", "-q", "-m", "fixture: 验收提交（证据 + 历史 + 白名单）")
        src = g("rev-parse", "HEAD")
        self.write("tools/governance/trusted.json", {"sealed": True, "trusted_governance_commit": src})
        g("add", "-A")
        g("commit", "-q", "-m", "fixture: 封印可信根")

    def _commit_and_snapshot(self, paths):
        """G-015：快照必须锚在真实提交上——临时仓库也要真 git init/commit，不能 mock。"""
        import subprocess

        def g(*args):
            subprocess.run(["git"] + list(args), cwd=self.tmp, capture_output=True, text=True,
                           check=True)

        g("init", "-q")
        g("config", "user.email", "g015@example.invalid")
        g("config", "user.name", "G-015 fixture")
        g("add", "-A")
        g("commit", "-q", "-m", "fixture: 已验收历史")
        src = subprocess.run(["git", "rev-parse", "HEAD"], cwd=self.tmp,
                             capture_output=True, text=True).stdout.strip()

        self.write("tools/governance/auth-scope-baseline.json", {
            "schema": "gmgf.auth-scope-baseline/1",
            "features": {"F001": {"allowed_paths": sorted(paths), "source_commit": src}}})

    def test_done_feature_with_accept_record_keeps_historical_scope(self):
        """G-015 语义：历史门槛照旧（宽于合同可以），但授予宽面这一步必须有历史快照背书。"""
        self._accept_fixture()
        auth = self.auth(allowed_paths=["tools/**", "docs/**"])
        self.write("docs/evidence/guard/F001-auth.json", auth)
        self._commit_and_snapshot(auth["allowed_paths"])
        self.assertEqual(self.cg.auth_scope_problems(self.tmp, "F001", auth), [])

    def test_done_feature_without_snapshot_is_not_exempt(self):
        """G-015：没有快照 = 没有上限，等于恢复缺陷本身 → fail-closed。"""
        self._accept_fixture()
        auth = self.auth(allowed_paths=["tools/**", "docs/**"])
        self.write("docs/evidence/guard/F001-auth.json", auth)
        probs = self.cg.auth_scope_problems(self.tmp, "F001", auth)
        self.assertTrue(any("缺少授权面基线快照" in p for p in probs), probs)

    def test_done_feature_widening_after_accept_record_rejected(self):
        """G-015：验收后继续加宽 → 拒绝（这是缺陷本体）。"""
        self._accept_fixture()
        auth = self.auth(allowed_paths=["tools/**", "docs/**"])
        self.write("docs/evidence/guard/F001-auth.json", auth)
        self._commit_and_snapshot(["tools/**"])
        probs = self.cg.auth_scope_problems(self.tmp, "F001", auth)
        self.assertTrue(any("加宽" in p for p in probs), probs)

    def _sealed_fake_history(self, revision, extra_files=None):
        """G-021-D：把「伪造历史」做成真封印态，否则判据早退到 HISTORY_UNKNOWN，
        用例会因为「没有可信根」而通过，而不是因为证据形状不合格而通过。"""
        import hashlib
        import os as _os
        self.write("docs/feature-list.json", {"features": [{
            "id": "F001", "status": "done", "base_commit": "a" * 40,
            "frozen_baseline": {"gov": 1}}]})
        for rel, doc in (extra_files or {}).items():
            self.write(rel, doc)
        self.write("docs/evidence/reviews/F001.json", {"verdict": "pass"})
        self.write("docs/evidence/accept-history.json", {"revisions": [revision]})
        ev = revision.get("evidence")
        entries = []
        if ev and _os.path.exists(_os.path.join(self.tmp, ev)):
            with open(_os.path.join(self.tmp, ev), "rb") as fh:
                entries.append({"tx_id": revision.get("tx_id"), "feature": "F001",
                                "evidence_sha256": hashlib.sha256(
                                    fh.read().replace(b"\r\n", b"\n")).hexdigest()})
        self.write("tools/governance/legacy-revisions.json",
                   {"schema": "gmgf/legacy-revisions/1", "revisions": entries})
        self._seal_fixture()

    def test_fake_evidence_path_is_not_exempt(self):
        """P1-09 + G-021-D：证据路径形状不合格 → done 豁免不成立（封印态下也必须如此）。"""
        self._sealed_fake_history({
            "feature": "F001", "tx_id": "tx-F001-aaaaaaaaaaaa",
            "evidence": "docs/evidence/fake.json",
            "review": "docs/evidence/reviews/F001.json"}, extra_files={
            "docs/evidence/fake.json": {"candidate_content_digest": "d" * 64,
                                        "commands": [{"cmd": "x", "rc": 0}]}})
        self.assertFalse(self.cg.accepted_in_history(self.tmp, "F001"))
        probs = self.cg.auth_scope_problems(self.tmp, "F001", self.auth(allowed_paths=["tools/**", "docs/**"]))
        self.assertTrue(probs, probs)

    def test_shape_gate_is_load_bearing(self):
        """G-021-D：把证据形状判据换成恒 True，上述负向结论必须翻转（否则拦住它的不是形状判据）。"""
        self._sealed_fake_history({
            "feature": "F001", "tx_id": "tx-F001-aaaaaaaaaaaa",
            "evidence": "docs/evidence/fake.json",
            "review": "docs/evidence/reviews/F001.json"}, extra_files={
            "docs/evidence/fake.json": {"candidate_content_digest": "d" * 64,
                                        "commands": [{"cmd": "x", "rc": 0}]}})
        ah = self.cg._load_acceptance_history()
        self.assertFalse(ah.accepted_now(ah.evaluate(self.tmp, use_cache=False), "F001"))
        original = ah.evidence_shape_ok
        try:
            ah.evidence_shape_ok = lambda fid, rel: True
            ah.clear_cache()
            flipped = ah.accepted_now(ah.evaluate(self.tmp, use_cache=False), "F001")
        finally:
            ah.evidence_shape_ok = original
            ah.clear_cache()
        self.assertTrue(flipped, "证据形状判据失去约束力：换成恒 True 后结论未翻转")

    def test_valid_fixture_is_exempt(self):
        """合法印刷态是对照组：同一装配流程下，形状合法时必须通过。"""
        self._accept_fixture()
        self.assertTrue(self.cg.accepted_in_history(self.tmp, "F001"))

    def test_bare_accept_history_row_is_not_exempt(self):
        """P1-09 + G-021-D：只写一个 {"feature": "F001"} 不能激活 done 豁免。"""
        self._sealed_fake_history({"feature": "F001"})
        self.assertFalse(self.cg.accepted_in_history(self.tmp, "F001"))
        probs = self.cg.auth_scope_problems(self.tmp, "F001", self.auth(allowed_paths=["tools/**", "docs/**"]))
        self.assertTrue(probs, probs)

    def test_done_status_without_accept_record_is_not_exempt(self):
        """把 status 改成 done 不能豁免授权面校验（必须真有验收记录）。"""
        self.write("docs/feature-list.json", {"features": [{
            "id": "F001", "status": "done", "base_commit": "a" * 40,
            "frozen_baseline": {"gov": 1}}]})
        probs = self.cg.auth_scope_problems(self.tmp, "F001", self.auth(allowed_paths=["tools/**", "docs/**"]))
        # 复审 v11 S3-a：历史不可核对时不再伪装成「与合同不一致（疑似自我扩权）」，
        # 而是明说「无法证明」；两种都属于「没有豁免」，本用例要防的是「豁免生效」。
        self.assertTrue(probs, probs)
        self.assertTrue(any(("与合同不一致" in p) or p.startswith("HISTORY_NOT_SEALED")
                            for p in probs), probs)


class FreezeAnchorTest(unittest.TestCase):
    """P1-10：冻结基线/冻结基点不得在引入之后被改（field_guard 因状态机白名单不报）。"""

    def test_frozen_baseline_downgrade_detected(self):
        f = Fixture()
        fl = json.loads((f.root / "docs/feature-list.json").read_text(encoding="utf-8"))
        fl["features"][0]["frozen_baseline"]["gov"] = 0
        f.write("docs/feature-list.json", json.dumps(fl, ensure_ascii=False, indent=2) + "\n")
        rc, out = f.check()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("冻结基线", out)

    def _refreeze(self, f, mutate, touch_auth=True):
        fl = json.loads((f.root / "docs/feature-list.json").read_text(encoding="utf-8"))
        mutate(fl["features"][0])
        f.write("docs/feature-list.json", json.dumps(fl, ensure_ascii=False, indent=2) + "\n")
        if touch_auth:
            auth = json.loads((f.root / "docs/evidence/guard/F001-auth.json").read_text(encoding="utf-8"))
            auth["frozen_at"] = "2026-12-09T00:00:00Z"
            auth["base_commit"] = fl["features"][0].get("base_commit", auth.get("base_commit"))
            f.write("docs/evidence/guard/F001-auth.json",
                    json.dumps(auth, ensure_ascii=False, indent=2) + "\n")
        f.commit("refreeze")
        return f.check()

    def test_frozen_baseline_replaced_by_null_rejected(self):
        """R7-02：整块冻结数据被换成 null（不是 dict）也是削弱。"""
        f = Fixture()
        rc, out = self._refreeze(f, lambda e: e.update({"frozen_baseline": None}))
        self.assertNotEqual(rc, 0, out)
        self.assertIn("非结构", out)

    def test_bool_floor_rejected(self):
        """R7-02：gov 168→true（int(True)=1）也是削弱。"""
        f = Fixture()
        rc, out = self._refreeze(
            f, lambda e: e.update({"frozen_baseline": dict(e["frozen_baseline"], gov=True)}))
        self.assertNotEqual(rc, 0, out)
        self.assertIn("布尔", out)

    def test_advancing_base_cannot_hide_out_of_scope_commit(self):
        """R7-01：把 base_commit 前移到越界提交，审计窗口不能跟着缩小。"""
        f = Fixture()
        f.write("README.md", "越界\n")
        f.commit("oob")
        bad = f.git("rev-parse", "HEAD").strip()
        rc, out = self._refreeze(f, lambda e: e.update({"base_commit": bad}))
        self.assertNotEqual(rc, 0, out)

    def test_authorized_refreeze_in_one_commit_passes(self):
        """P1-R6-02/03/04：授权重封印（feature-list 与授权记录同一提交刷新）必须放行。"""
        f = Fixture()
        fl = json.loads((f.root / "docs/feature-list.json").read_text(encoding="utf-8"))
        fl["features"][0]["frozen_baseline"]["gov"] = 2
        f.write("docs/feature-list.json", json.dumps(fl, ensure_ascii=False, indent=2) + "\n")
        auth = json.loads((f.root / "docs/evidence/guard/F001-auth.json").read_text(encoding="utf-8"))
        auth["frozen_at"] = "2026-12-09T00:00:00Z"
        f.write("docs/evidence/guard/F001-auth.json",
                json.dumps(auth, ensure_ascii=False, indent=2) + "\n")
        f.commit("refresh")
        rc, out = f.check()
        self.assertEqual(rc, 0, out)

    def test_lowering_with_auth_sync_still_rejected(self):
        """冻结阈值只许抬高：连授权记录一起改也不能下调。"""
        f = Fixture()
        fl = json.loads((f.root / "docs/feature-list.json").read_text(encoding="utf-8"))
        fl["features"][0]["frozen_baseline"] = {"gov": 0, "gov_asserts": 0, "gov_ids": []}
        f.write("docs/feature-list.json", json.dumps(fl, ensure_ascii=False, indent=2) + "\n")
        auth = json.loads((f.root / "docs/evidence/guard/F001-auth.json").read_text(encoding="utf-8"))
        auth["frozen_at"] = "2026-12-09T00:00:00Z"
        f.write("docs/evidence/guard/F001-auth.json",
                json.dumps(auth, ensure_ascii=False, indent=2) + "\n")
        f.commit("lower-with-auth")
        rc, out = f.check()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("削弱", out)

    def test_refreeze_without_auth_sync_rejected(self):
        """只在 feature-list 上改冻结值（不刷授权记录）必须仍被拒。"""
        f = Fixture()
        fl = json.loads((f.root / "docs/feature-list.json").read_text(encoding="utf-8"))
        fl["features"][0]["frozen_baseline"]["gov"] = 2
        f.write("docs/feature-list.json", json.dumps(fl, ensure_ascii=False, indent=2) + "\n")
        f.commit("silent")
        rc, out = f.check()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("冻结基线", out)

    def test_done_without_record_does_not_escape_anchor(self):
        """把 status 改成 done（没有验收记录）不能豁免冻结锚。"""
        f = Fixture()
        fl = json.loads((f.root / "docs/feature-list.json").read_text(encoding="utf-8"))
        fl["features"][0]["status"] = "done"
        fl["features"][0]["frozen_baseline"]["gov"] = 0
        f.write("docs/feature-list.json", json.dumps(fl, ensure_ascii=False, indent=2) + "\n")
        rc, out = f.check()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("冻结基线", out)

    def test_git_out_ignores_replace_refs(self):
        """R5-08：把冻结引入提交 replace 成「还没有冻结数据」的那版，读取必须仍拿到真实内容。"""
        import importlib.util
        spec = importlib.util.spec_from_file_location("cg_r5", str(CHECKER))
        cg = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cg)
        f = Fixture()
        # base 提交里的 feature-list 尚无 frozen_baseline；replace 生效则读到的是它
        f.git("replace", "-f", f.freeze_commit, f.base)
        rc, out = cg._git_out(str(f.root), "show", "%s:docs/feature-list.json" % f.freeze_commit)
        self.assertEqual(rc, 0)
        self.assertIn("frozen_baseline", out, "git replace 覆盖层被读到了：锚点可被伪造")

    def test_deleted_entry_keeps_anchor(self):
        """P1-05：整条条目删掉不能摘掉冻结锚（历史里有冻结记录就不许消失）。"""
        f = Fixture()
        f.write("docs/feature-list.json",
                json.dumps({"schema": "gmgf.feature-list/1", "features": []},
                           ensure_ascii=False, indent=2) + "\n")
        f.commit()
        rc, out = f.check()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("条目缺失", out)

    def test_id_rename_does_not_reset_anchor(self):
        """把 F001 改名成 F999 再新建一个不带冻结记录的 F001，不能借此清掉锚。"""
        f = Fixture()
        fl = json.loads((f.root / "docs/feature-list.json").read_text(encoding="utf-8"))
        fl["features"][0]["id"] = "F999"
        fl["features"].append({"id": "F001", "title": "renamed", "status": "in_progress",
                               "spec_files": ["docs/features/F001.json"], "depends_on": []})
        f.write("docs/feature-list.json", json.dumps(fl, ensure_ascii=False, indent=2) + "\n")
        rc, out = f.check()
        self.assertNotEqual(rc, 0, out)
        self.assertIn("冻结", out)

    def test_base_commit_moved_detected(self):
        f = Fixture()
        fl = json.loads((f.root / "docs/feature-list.json").read_text(encoding="utf-8"))
        fl["features"][0]["base_commit"] = f.freeze_commit
        f.write("docs/feature-list.json", json.dumps(fl, ensure_ascii=False, indent=2) + "\n")
        # 把 base 前移到 init（去掉 freeze 提交的影响），仍须被判为改动
        rc, out = f.guard("check-paths", "--feature", "F001", "--base", f.base)
        self.assertNotEqual(rc, 0, out)
        self.assertIn("冻结基点", out)


class ScenarioCoverageTest(unittest.TestCase):
    """18 项主责场景中的 B-L05 侧口径（CT-11 / CT-14 / CT-18 / CT-31 / GT-19）。"""

    def setUp(self):
        self.f = Fixture()

    def tearDown(self):
        self.f.cleanup()

    def contract(self, **kw):
        doc = dict(CONTRACT)
        doc.update(kw)
        return doc

    def test_ct14_path_rules_version_mismatch_is_schema_invalid(self):
        self.f.write("docs/features/F001.json",
                     json.dumps(self.contract(path_rules_version="GI03/0.1"), ensure_ascii=False) + "\n")
        self.f.commit("contract declares unsupported rules version")
        rc, out = self.f.check()
        self.assertEqual(rc, 2, out)
        self.assertIn("SCHEMA_INVALID", out)
        self.assertIn("path_rules_version", out)

    def test_ct14_supported_version_not_schema_invalid(self):
        """支持的版本不被 SCHEMA_INVALID 拦；仍会因「冻结后改合同字段」被字段级白名单拒。"""
        self.f.write("docs/features/F001.json",
                     json.dumps(self.contract(path_rules_version="GI03/8.1-8.4+POLICY/4"),
                                ensure_ascii=False) + "\n")
        self.f.commit("contract declares supported rules version")
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertNotIn("SCHEMA_INVALID", out)
        self.assertIn("path_rules_version 冻结后被改", out)

    def test_ct14_allowed_paths_must_be_string_list(self):
        self.f.write("docs/features/F001.json",
                     json.dumps(self.contract(allowed_paths={"a": 1}), ensure_ascii=False) + "\n")
        self.f.commit("broken allowed_paths")
        rc, out = self.f.check()
        self.assertEqual(rc, 2, out)
        self.assertIn("allowed_paths 必须是字符串数组", out)

    def test_ct31_depends_on_change_rejected(self):
        doc = json.loads((self.f.root / "docs/feature-list.json").read_text(encoding="utf-8"))
        doc["features"][0]["depends_on"] = ["F000"]
        self.f.write("docs/feature-list.json", json.dumps(doc, ensure_ascii=False) + "\n")
        self.f.commit("edit depends_on after delivery")
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("depends_on", out)

    def test_ct18_four_ledgers_pass_whitelist(self):
        doc = json.loads((self.f.root / "docs/feature-list.json").read_text(encoding="utf-8"))
        doc["features"][0]["status"] = "running"
        self.f.write("docs/feature-list.json", json.dumps(doc, ensure_ascii=False) + "\n")
        self.f.write("docs/feature-list-revisions.json",
                     json.dumps({"schema": "gmgf.revisions/1", "revisions": []}, ensure_ascii=False) + "\n")
        self.f.write("docs/progress.md", "# progress\n\n- F001 running\n")
        self.f.write("docs/PROJECT_STATUS.md", "# status\n")
        self.f.commit("four ledgers update")
        rc, out = self.f.check()
        self.assertEqual(rc, 0, out)

    def test_gt19_repo_tx_dir_in_push_range_rejected(self):
        self.f.write(".ul-tx/tx-1.json", "{}\n")
        self.f.commit("add tx dir")
        self.f.git("rm", "-q", "-r", ".ul-tx")
        self.f.git("commit", "-q", "-m", "drop tx dir")
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("[P-4]", out)
        self.assertIn(".ul-tx/", out)

    def test_auth_scope_escalation_is_schema_invalid(self):
        """P1-01：授权面（auth.json）自行扩权必须被合同交叉校验挡住。"""
        auth = dict(AUTH)
        auth["base_commit"] = self.f.base
        auth["allowed_paths"] = list(ALLOWED) + ["tools/helper.py"]
        self.f.write("docs/evidence/guard/F001-auth.json",
                     json.dumps(auth, ensure_ascii=False, indent=2) + "\n")
        self.f.write("tools/helper.py", "print('x')\n")
        self.f.commit("self-escalation")
        rc, out = self.f.check()
        self.assertEqual(rc, 2, out)
        self.assertIn("SCHEMA_INVALID", out)
        self.assertIn("自我扩权", out)

    def test_missing_contract_is_schema_invalid(self):
        """P2-01：合同被删除时不得整体跳过字段级检查。"""
        (self.f.root / "docs" / "features" / "F001.json").unlink()
        self.f.commit("delete contract")
        rc, out = self.f.check()
        self.assertEqual(rc, 2, out)
        self.assertIn("合同缺失", out)

    def test_p5_contract_scope_and_prefix_fallback(self):
        """P-5 纯函数：有合同 allowed_paths 时以合同为唯一授权面；无合同才退化为正向前缀。"""
        import importlib.util
        mod_path = REPO / "tools" / "governance" / "check_guard.py"
        spec = importlib.util.spec_from_file_location("cg_for_p5", str(mod_path))
        cg = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cg)
        self.assertEqual(cg.path_guard_violations(["tests/unit/x.gd"], [], []), [])
        self.assertTrue(cg.path_guard_violations(["tools/other.sh"], [], []))
        self.assertEqual(
            cg.path_guard_violations(["tools/governance/check_guard.py"],
                                     ["tools/governance/check_guard.py"], []), [])
        bad = cg.path_guard_violations(["tests/unit/x.gd"], ["docs/**"], [])
        self.assertEqual(len(bad), 1)
        self.assertIn("不在合同 allowed_paths 内", bad[0]["why"])

    def test_ct11_boundary_violation_cannot_reuse_earlier_clean_candidate(self):
        good = self.f.head()
        rc, out = self.f.check("--candidate", good)
        self.assertEqual(rc, 0, out)
        self.f.write("tools/other.sh", "#!/bin/sh\n")
        self.f.commit("out of whitelist change")
        rc, out = self.f.check()
        self.assertEqual(rc, 3, out)
        self.assertIn("tools/other.sh", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
