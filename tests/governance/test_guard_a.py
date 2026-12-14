#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""G-001A 反向/正向测试：保护范围与修改完整性。

运行：python tests/governance/test_guard_a.py
每个用例都在临时 Git 仓库里跑真实 git 命令，不 mock。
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

RUN_GD = '''extends SceneTree

const SUITES: Array[String] = ["alpha", "beta"]


# === PROTOCOL:run BEGIN ===
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var suite: String = _suite_argument()
	print("SUMMARY suite=%s pass=2 fail=0 skip=0" % suite)
	quit(0)
# === PROTOCOL:run END ===


func _run_suite(suite: String) -> void:
	match suite:
		"alpha": preload("res://tests/unit/alpha.gd").run()
		"beta": preload("res://tests/unit/beta.gd").run()
		_:
			pass


func _suite_argument() -> String:
	return "all"
'''

GATE_SH = "#!/usr/bin/env bash\necho gate\n"
FEATURE = {
    "id": "F001",
    "title": "fixture",
    "status": "todo",
    "allowed_paths": ["addons/gmgf/core/x/**", "tests/unit/x/**", "docs/features/F001.json"],
}

FILES = {
    "tests/run.gd": RUN_GD,
    "tools/gate.sh": GATE_SH,
    "tools/feature_status.py": "# fixture\n",
    "tests/compatibility/compat_suite.gd": "extends RefCounted\n",
    "addons/gmgf/core/x/placeholder.gd": "extends RefCounted\n",
    "tests/unit/x/placeholder.gd": "extends RefCounted\n",
    "docs/features/F001.json": json.dumps(FEATURE, ensure_ascii=False, indent=2) + "\n",
    ".gitignore": ".godot/\n*.tmp\n*.log\n",
}


class Fixture(object):
    def __init__(self, seal=True):
        self.root = Path(tempfile.mkdtemp(prefix="gmgf-guard-"))
        (self.root / "tools" / "governance").mkdir(parents=True)
        shutil.copy2(CHECKER, self.root / "tools" / "governance" / "check_guard.py")
        for rel, text in FILES.items():
            p = self.root / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(text, encoding="utf-8", newline="\n")
        self.git("init", "-q", "-b", "main")
        self.git("config", "core.autocrlf", "false")
        self.git("config", "user.name", "fixture")
        self.git("config", "user.email", "fixture@local")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "init")
        rc, out = self.guard("baseline", "--authorized-by", "fixture", "--reason", "init")
        assert rc == 0, out
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "governance: manifest")
        if not seal:
            return
        rc, out = self.guard("seal", "--by", "fixture")
        assert rc == 0, out
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "governance: seal")

    def git(self, *args):
        p = subprocess.run(["git"] + list(args), cwd=str(self.root),
                           capture_output=True, text=True)
        if p.returncode != 0:
            raise AssertionError("git %s 失败：%s" % (" ".join(args), p.stderr))
        return p.stdout

    def guard(self, *args):
        p = subprocess.run([sys.executable, str(self.root / "tools/governance/check_guard.py"),
                            args[0], "--repo", str(self.root)] + list(args[1:]),
                           cwd=str(self.root), capture_output=True, text=True)
        return p.returncode, p.stdout + p.stderr

    def write(self, rel, text):
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8", newline="\n")

    def read(self, rel):
        return (self.root / rel).read_text(encoding="utf-8")

    def head(self):
        return self.git("rev-parse", "HEAD").strip()

    def cleanup(self):
        shutil.rmtree(str(self.root), ignore_errors=True)


class GuardBaselineTest(unittest.TestCase):
    def setUp(self):
        self.f = Fixture()

    def tearDown(self):
        self.f.cleanup()

    def verify(self):
        return self.f.guard("verify")

    # A0 正常
    def test_baseline_verify_ok_and_sealed(self):
        rc, out = self.verify()
        self.assertEqual(rc, 0, out)
        self.assertIn("已封印".replace("已封印", "sealed"), out)

    # A1 保护文件被改
    def test_protected_file_modified(self):
        self.f.write("tools/gate.sh", GATE_SH + "echo hacked\n")
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("保护文件被修改：tools/gate.sh", out)

    # A1b 保护目录内容变更
    def test_protected_tree_file_added(self):
        self.f.write("tests/compatibility/extra_suite.gd", "extends RefCounted\n")
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("保护目录内容变更：tests/compatibility", out)

    # A-R2 同时改保护文件和本地清单（A-R2 修正点）
    def test_manifest_and_protected_modified_together(self):
        self.f.write("tools/gate.sh", GATE_SH + "echo hacked\n")
        rc, out = self.f.guard("baseline", "--authorized-by", "attacker", "--reason", "x")
        self.assertEqual(rc, 0, out)
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertTrue("清单内容与封印摘要不一致" in out or "不一致" in out, out)

    # A1c 检查器被改
    def test_checker_modified(self):
        p = self.f.root / "tools/governance/check_guard.py"
        p.write_text(p.read_text(encoding="utf-8") + "\n# tampered\n", encoding="utf-8")
        rc, out = self.verify()
        self.assertEqual(rc, 5, out)
        self.assertIn("检查器自身被修改", out)

    # A4 协议块被改
    def test_protocol_block_modified(self):
        text = self.f.read("tests/run.gd")
        text = text.replace('pass=2 fail=0', 'pass=3 fail=0')
        self.f.write("tests/run.gd", text)
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("协议区 run 内容被修改", out)

    # A4b 标记重复
    def test_marker_duplicated(self):
        text = self.f.read("tests/run.gd")
        text = text.replace("# === PROTOCOL:run BEGIN ===",
                            "# === PROTOCOL:run BEGIN ===\n# === PROTOCOL:run BEGIN ===")
        self.f.write("tests/run.gd", text)
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("数量为 2/1", out)

    # A4c 标记被移动（协议体被挪出保护区）
    def test_marker_moved(self):
        text = self.f.read("tests/run.gd")
        text = text.replace("# === PROTOCOL:run BEGIN ===\n", "")
        text = text.replace("func _suite_argument() -> String:",
                            "# === PROTOCOL:run BEGIN ===\nfunc _suite_argument() -> String:")
        self.f.write("tests/run.gd", text)
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)

    # A5 删除既有注册
    def test_existing_registration_removed(self):
        text = self.f.read("tests/run.gd")
        text = text.replace('["alpha", "beta"]', '["alpha"]')
        self.f.write("tests/run.gd", text)
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("既有测试注册被删除或替换：beta", out)

    # A5b 替换既有分支实现
    def test_existing_arm_replaced(self):
        text = self.f.read("tests/run.gd")
        text = text.replace('preload("res://tests/unit/beta.gd").run()',
                            'preload("res://tests/unit/beta.gd").run_skipped()')
        self.f.write("tests/run.gd", text)
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("既有分支被修改：beta", out)

    # A6 新增注册必须走重新 baseline（15th R15-01 语义变更）
    #
    # 旧版这里断言「不重建清单也 rc=0」。R15 证明那正是漏洞：清单里的 arms / suite_names
    # 是声明式跳过，删掉一行分支摘要或清空 suite_names 后，往受保护 tests/run.gd 注入仍
    # verify rc=0、gate.sh GATE OK（CI 判据 gate.yml:43 就是 verify）。现在改为双向：
    # 文件里有而未登记 → 拒绝；合法演进 = 重新 baseline + 治理变更记录 + seal。
    def test_new_registration_requires_rebaseline(self):
        text = self.f.read("tests/run.gd")
        text = text.replace('["alpha", "beta"]', '["alpha", "beta", "gamma"]')
        text = text.replace('\t\t"beta": preload("res://tests/unit/beta.gd").run()',
                            '\t\t"beta": preload("res://tests/unit/beta.gd").run()\n'
                            '\t\t"gamma": preload("res://tests/unit/gamma.gd").run()')
        self.f.write("tests/run.gd", text)
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("未登记的分支", out)
        self.assertIn("gamma", out)
        # 合法演进仍可行：重新 baseline 后即可重新封印并通过
        self.rebaseline()
        rc2, out2 = self.verify()
        self.assertEqual(rc2, 0, out2)

    # A7 协议标记被删（16th R16-01 blocker 的回归）
    #
    # 删掉 `# === PROTOCOL:... ===` 行后，文件侧解析出 blocks=[]。此前清单侧以
    # `info["blocks"] and info["suite_line"]` 为前提，于是「没有协议块」被当成合法，
    # baseline 会生成 blocks=[] / residual_sha256="" 的清单、seal rc=0，随后分支体之外
    # 的区域（_run 的 SUMMARY/_pass/_fail/quit、_run_suite 序言）全部失守。
    def test_protocol_markers_deleted_rejected(self):
        text = self.f.read("tests/run.gd")
        kept = [l for l in text.replace("\r\n", "\n").split("\n")
                if "=== PROTOCOL:" not in l]
        self.f.write("tests/run.gd", "\n".join(kept))
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("协议区", out)

    # A8 SUITES 行尾同行追加（17th R17-01 blocker 的回归）
    #
    # SUITES 行原本被残差整行剔除，行内只比对引号里的名字，所以在 `]` 后追加
    # `; func _finalize()...` 既不入残差也不改名字。现在整行进残差，必须被拒。
    def test_suites_line_inline_append_rejected(self):
        text = self.f.read("tests/run.gd").replace("\r\n", "\n")
        lines = text.split("\n")
        idx = [i for i, l in enumerate(lines) if l.startswith("const SUITES")][0]
        lines[idx] = lines[idx] + ' ; var _pwn = 1'
        self.f.write("tests/run.gd", "\n".join(lines))
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("未授权修改", out)

    # A9 删协议标记时 seal 也必须拒（16th R16-01 的 seal 侧回归，R17-04）
    def test_protocol_markers_deleted_seal_rejected(self):
        text = self.f.read("tests/run.gd")
        kept = [l for l in text.replace("\r\n", "\n").split("\n")
                if "=== PROTOCOL:" not in l]
        self.f.write("tests/run.gd", "\n".join(kept))
        self.f.git("add", "-A")
        self.f.git("commit", "-q", "-m", "markers gone")
        rc, out = self.f.guard("seal", "--by", "fixture")
        self.assertEqual(rc, 9, out)
        # 两条防线任一命中即可：血统门（重锚未授权）或内容门（清单未登记任何协议块）
        self.assertTrue("协议块" in out or "REANCHOR" in out, out)

    def rebaseline(self):
        # G1（v10）：tests/run.gd 属受保护载体（gdscript_protocol），重锚必须留下
        # 按内容的治理变更授权；否则 seal 会按 SEAL_PROTECTED_REANCHOR 拒绝——
        # 那正是保护面生效的证据，不是缺陷。
        import hashlib
        body = self.f.read("tests/run.gd").replace("\r\n", "\n")
        rec = {"authorized_by": "fixture",
               "reason": "契约测试：重锚测试载体",
               "files": [{"path": "tests/run.gd",
                          "sha256": hashlib.sha256(body.encode("utf-8")).hexdigest()}]}
        gp = self.f.root / "docs/evidence/guard/governance-changes.jsonl"
        gp.parent.mkdir(parents=True, exist_ok=True)
        with open(gp, "a", encoding="utf-8", newline="") as fh:
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
        self.f.git("add", "-A")
        self.f.git("commit", "-q", "-m", "wip")
        rc, out = self.f.guard("baseline", "--authorized-by", "fixture", "--reason", "test")
        self.assertEqual(rc, 0, out)
        self.f.git("add", "-A")
        self.f.git("commit", "-q", "-m", "manifest")
        rc, out = self.f.guard("seal", "--by", "fixture")
        self.assertEqual(rc, 0, out)
        self.f.git("add", "-A")
        self.f.git("commit", "-q", "-m", "seal")

    # A6c 新增 suite 的 preload 管线行必须放行（不改变行为，只接线）
    def test_const_preload_added_allowed(self):
        text = self.f.read("tests/run.gd")
        text = text.replace('const SUITES',
                            'const GammaSuite = preload("res://tests/unit/gamma.gd")\n\nconst SUITES')
        self.f.write("tests/run.gd", text)
        rc, out = self.verify()
        self.assertEqual(rc, 0, out)

    # A6d 替换既有 preload 目标（等于悄悄换掉测试内容）必须拒绝
    def test_const_preload_replaced_rejected(self):
        text = self.f.read("tests/run.gd")
        text = text.replace('const SUITES',
                            'const GammaSuite = preload("res://tests/unit/gamma.gd")\n\nconst SUITES')
        self.f.write("tests/run.gd", text)
        self.rebaseline()
        text = self.f.read("tests/run.gd")
        self.f.write("tests/run.gd",
                     text.replace('preload("res://tests/unit/gamma.gd")',
                                  'preload("res://tests/unit/delta.gd")'))
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("测试套件 preload 被替换：const GammaSuite", out)

    # A6e 删除既有 preload 管线行必须拒绝
    def test_const_preload_removed_rejected(self):
        text = self.f.read("tests/run.gd")
        text = text.replace('const SUITES',
                            'const GammaSuite = preload("res://tests/unit/gamma.gd")\n\nconst SUITES')
        self.f.write("tests/run.gd", text)
        self.rebaseline()
        text = self.f.read("tests/run.gd")
        self.f.write("tests/run.gd",
                     text.replace('const GammaSuite = preload("res://tests/unit/gamma.gd")\n\n', ''))
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("测试套件 preload 被删除：const GammaSuite", out)

    # A6b 注册与协议之外的行为修改
    def test_residual_change_rejected(self):
        text = self.f.read("tests/run.gd")
        text = text.replace('\treturn "all"', '\treturn "all"  # 顺手改一点')
        self.f.write("tests/run.gd", text)
        rc, out = self.verify()
        self.assertEqual(rc, 2, out)
        self.assertIn("注册与协议段之外存在未授权修改", out)

    # A9 行尾差异不算改动（Windows CRLF / CI LF 必须同哈希）
    def test_line_ending_change_not_a_modification(self):
        p = self.f.root / "tools/gate.sh"
        data = p.read_bytes().replace(b"\n", b"\r\n")
        p.write_bytes(data)
        rc, out = self.verify()
        self.assertEqual(rc, 0, out)

    # A8 历史
    def test_history_lists_manifest_commits(self):
        rc, out = self.f.guard("history")
        self.assertEqual(rc, 0, out)
        self.assertIn("governance", out)

    # 未封印也必须如实报告
    def test_unsealed_reports_warning(self):
        # 11th R11-05：封过印的仓再「只清 root」属于剪掉封印证据（rc=2），
        # 不再是 rc=4。这里要测的是真正的「从未封印」首次初始化仓。
        f = Fixture(seal=False)
        try:
            p = subprocess.run([sys.executable, str(f.root / "tools/governance/check_guard.py"),
                                "verify", "--repo", str(f.root)],
                               cwd=str(f.root), capture_output=True, text=True)
            rc, out = p.returncode, p.stdout + p.stderr
        finally:
            f.cleanup()
        # EL-013 v16（复审 9th N-01）：未封印不再算「校验通过」。
        # 未封印仓的 verify 必须 fail-closed（rc=4），否则「清空封印 + 削弱保护面」
        # 会得到 rc=0 —— 那正是第九轮的 blocker。
        self.assertEqual(rc, 4, out)
        self.assertIn("未封印", out)


class GuardScopeTest(unittest.TestCase):
    def setUp(self):
        self.f = Fixture()
        rc, out = self.f.guard("freeze", "--feature", "F001", "--by", "scheduler")
        self.assertEqual(rc, 0, out)

    def tearDown(self):
        self.f.cleanup()

    def scope(self, *extra):
        return self.f.guard("scope", "--feature", "F001", *extra)

    def test_allowed_paths_pass(self):
        self.f.write("addons/gmgf/core/x/new.gd", "extends RefCounted\n")
        rc, out = self.scope()
        self.assertEqual(rc, 0, out)

    def test_outside_path_rejected(self):
        self.f.write("tools/feature_status.py", "# sneaky\n")
        rc, out = self.scope()
        self.assertEqual(rc, 3, out)
        self.assertIn("不在允许路径内", out)

    def test_staged_only_rejected(self):
        self.f.write("tools/gate.sh", GATE_SH + "echo x\n")
        self.f.git("add", "tools/gate.sh")
        rc, out = self.scope()
        self.assertEqual(rc, 3, out)

    def test_rename_outside_rejected(self):
        self.f.git("mv", "addons/gmgf/core/x/placeholder.gd", "addons/gmgf/core/y.gd")
        rc, out = self.scope()
        self.assertEqual(rc, 3, out)
        self.assertIn("addons/gmgf/core/y.gd", out)

    def test_gitignore_hidden_file_rejected(self):
        self.f.write("evil.tmp", "hidden\n")
        rc, out = self.scope()
        self.assertEqual(rc, 3, out)
        self.assertIn("gitignore", out)

    def test_controlled_state_file_not_violation(self):
        """状态机自己写的 docs/feature-list.json 不该被算成越界（真跑 F061 时踩到）。"""
        self.f.write("docs/feature-list.json", json.dumps({"features": [{"id": "F001", "status": "in_progress"}]}))
        rc, out = self.scope()
        self.assertEqual(rc, 0, out)
        self.assertIn("受控写入", out)

    def test_godot_uid_not_violation(self):
        """Godot 导入时为每个脚本生成 .uid，被 gitignore 忽略但不是人工改动。"""
        self.f.write("addons/gmgf/core/x/new.gd.uid", "uid://abc123\n")
        rc, out = self.scope()
        self.assertEqual(rc, 0, out)

    def test_allowed_untracked_noise_accepted(self):
        self.f.write(".godot/imported/a.bin", "x")
        rc, out = self.scope()
        self.assertEqual(rc, 0, out)

    def test_spec_modified_after_freeze_rejected(self):
        spec = json.loads(self.f.read("docs/features/F001.json"))
        spec["allowed_paths"].append("tools/**")
        self.f.write("docs/features/F001.json", json.dumps(spec, ensure_ascii=False, indent=2))
        rc, out = self.scope()
        self.assertEqual(rc, 8, out)
        self.assertIn("冻结后被修改", out)

    def test_unfrozen_requires_flag(self):
        os.remove(os.path.join(str(self.f.root), "docs/evidence/guard/F001-auth.json"))
        rc, out = self.scope()
        self.assertEqual(rc, 8, out)
        rc, out = self.scope("--allow-live-spec")
        self.assertEqual(rc, 0, out)
        self.assertIn("实时 Feature JSON", out)

    def test_freeze_refuses_silent_overwrite(self):
        rc, out = self.f.guard("freeze", "--feature", "F001", "--by", "scheduler")
        self.assertEqual(rc, 8, out)
        rc, out = self.f.guard("freeze", "--feature", "F001", "--by", "scheduler", "--refresh")
        self.assertEqual(rc, 0, out)


class GuardStatusTest(unittest.TestCase):
    def setUp(self):
        self.f = Fixture()

    def tearDown(self):
        self.f.cleanup()

    def test_clean_repo_ok(self):
        rc, out = self.f.guard("status")
        self.assertEqual(rc, 0, out)

    def test_branch_drift_detected(self):
        self.f.git("checkout", "-q", "-b", "side")
        rc, out = self.f.guard("status")
        self.assertEqual(rc, 6, out)
        self.assertIn("分支", out)

    def test_stash_detected(self):
        self.f.write("tools/gate.sh", GATE_SH + "echo stashed\n")
        self.f.git("stash", "push", "-q")
        rc, out = self.f.guard("status")
        self.assertEqual(rc, 6, out)
        self.assertIn("stash", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)

class SealDirtyPolicyTest(unittest.TestCase):
    """20th（第二审查者 V-09）：闸门跑完留下的 `*.uid` 不该把 seal 挡成 rc=6。

    `policy.allowed_untracked` 是清单里被授权过的声明；verify/scope 认它，seal 也得认——
    否则「先跑门禁、再封印」在同一工作副本里永远走不通（而这是正常开发流）。
    """

    def setUp(self):
        self.f = Fixture(seal=False)

    def tearDown(self):
        self.f.cleanup()

    def test_allowed_untracked_does_not_block_seal(self):
        (self.f.root / "addons/gmgf/core/x").mkdir(parents=True, exist_ok=True)
        (self.f.root / "addons/gmgf/core/x/a.gd.uid").write_text("uid://abc\n",
                                                                 encoding="utf-8")
        rc, out = self.f.guard("seal", "--by", "fixture")
        self.assertEqual(rc, 0, out)

    def test_other_untracked_still_blocks_seal(self):
        (self.f.root / "notes.txt").write_text("scratch\n", encoding="utf-8")
        rc, out = self.f.guard("seal", "--by", "fixture")
        self.assertEqual(rc, 6, out)
        self.assertIn("工作区不干净", out)

