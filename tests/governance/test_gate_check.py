"""gate_check 判据的单元回归（18th R18-01）。

这些用例直接喂合成日志，不跑 Godot：判据本身的正/反向语义必须能被机器验证，
否则「修好了」只是又一次自述。
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CHECKER = os.path.join(ROOT, "tools", "governance", "gate_check.py")

EXPECT = {
    "schema": 1,
    "canary_suite": "failcheck",
    "suites": ["probe", "compat"],
    "per_suite_min_pass": {"probe": 3, "compat": 2},
    "all_min_pass": 5,
    "governance": {"min_execasserts": 4},
}

GREEN_ALL = """\
PASS probe#1 a
PASS probe#2 b
PASS probe#3 c
[suite] probe pass=3 fail=0
PASS compat#1 d
PASS compat#2 e
[suite] compat pass=2 fail=0
SUMMARY suite=all pass=5 fail=0 skip=0
"""


class _Fixture(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="gatechk-")
        self.expect = os.path.join(self.tmp, "expect.json")
        with open(self.expect, "w", encoding="utf-8") as fh:
            json.dump(EXPECT, fh)

    def run_checker(self, text, suite="all", exit_code=0, expect_fail=False, expect=None):
        log = os.path.join(self.tmp, "raw.log")
        with open(log, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(text)
        args = [sys.executable, "-B", CHECKER, "--log", log, "--suite", suite,
                "--exit", str(exit_code)]
        if expect is not False:
            args += ["--expect", expect or self.expect]
        if expect_fail:
            args.append("--expect-fail")
        return subprocess.run(args, capture_output=True, text=True, encoding="utf-8")





class ReservedShapeSweep(_Fixture):
    """23rd R3 四轮：保留前缀的「像但不合规」一律判红（类别清扫，不按形状打补丁）。

    三轮复审用 134 组形状证明：每一类保留前缀都有 Tab / 多空格 / 行首缩进 / BOM /
    尾词 / 前导零 的变体，旧实现把它们当噪声忽略。这里逐类钉住。
    """

    def _out(self, text, suite="all", exit_code=0):
        # gov 静态扫描按「函数体里有没有 self.assert*」判定零断言用例，
        # 所以每个用例必须在自己函数体里直接断言，不能只靠辅助函数。
        return self.run_checker(text, suite=suite, exit_code=exit_code).stdout

    def test_baseline_green(self):
        r = self.run_checker(GREEN_ALL)
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_pass_tab_separator_is_red(self):
        self.assertIn("保留前缀", self._out(GREEN_ALL.replace("PASS probe#2 b", "PASS\tprobe#2 b")))

    def test_fail_tab_separator_is_red(self):
        self.assertIn("保留前缀",
                      self._out(GREEN_ALL.replace("SUMMARY", "FAIL\tcompat#3 x\nSUMMARY"), exit_code=1))

    def test_suite_line_tail_word_is_red(self):
        self.assertIn("保留前缀", self._out(GREEN_ALL.replace(
            "[suite] compat pass=2 fail=0", "[suite] compat pass=2 fail=0 extra")))

    def test_suite_line_double_space_is_red(self):
        self.assertIn("保留前缀", self._out(GREEN_ALL.replace(
            "[suite] compat pass=2 fail=0", "[suite]  compat pass=2 fail=0")))

    # EL-014（R4 独立审查 P1-01）：`[suite]` 后 Tab / 混合空白的变体曾整行被忽略，
    # 与 SUMMARY 自相矛盾的明细因此能留在日志里而判决仍绿。
    def test_suite_line_tab_separator_is_red(self):
        self.assertIn("保留前缀", self._out(GREEN_ALL.replace(
            "[suite] compat pass=2 fail=0", "[suite]\tcompat pass=2 fail=0")))

    def test_suite_line_mixed_whitespace_is_red(self):
        self.assertIn("保留前缀", self._out(GREEN_ALL.replace(
            "[suite] compat pass=2 fail=0", "[suite] \t compat pass=2 fail=0")))

    def test_suite_line_tab_with_contradicting_counts_is_red(self):
        # 审查给出的原样攻击：明细 fail=1 与 SUMMARY fail=0 冲突，Tab 分隔不得被忽略。
        self.assertIn("保留前缀", self._out(GREEN_ALL.replace(
            "[suite] compat pass=2 fail=0", "[suite]\tcompat pass=1 fail=1")))

    def test_gov_double_space_is_red(self):
        text = ("[gov] TESTID a\n[gov]  TESTID b\n[gov] CASES 2\n"
                "[gov] EXECASSERTS 8\n[gov] SUMMARY suite=gov pass=2 fail=0 skip=0\n")
        self.assertIn("保留前缀", self._out(text, suite="gov"))

    def test_gov_tab_separator_is_red(self):
        text = ("[gov] TESTID a\n[gov]\tCASES 2\n[gov] EXECASSERTS 8\n"
                "[gov] SUMMARY suite=gov pass=1 fail=0 skip=0\n")
        self.assertIn("保留前缀", self._out(text, suite="gov"))

    def test_gov_leading_zero_is_red(self):
        text = ("[gov] TESTID a\n[gov] CASES 02\n[gov] EXECASSERTS 8\n"
                "[gov] SUMMARY suite=gov pass=1 fail=0 skip=0\n")
        self.assertIn("保留前缀", self._out(text, suite="gov"))

    def test_gov_exec_leading_zero_is_red(self):
        text = ("[gov] TESTID a\n[gov] CASES 1\n[gov] EXECASSERTS 0008\n"
                "[gov] SUMMARY suite=gov pass=1 fail=0 skip=0\n")
        self.assertIn("保留前缀", self._out(text, suite="gov"))

    def test_summary_with_bom_is_red(self):
        self.assertIn("保留前缀", self._out(GREEN_ALL.replace("SUMMARY suite=all", "\ufeffSUMMARY suite=all")))

    def test_gov_records_outside_gov_suite_are_checked(self):
        self.assertIn("保留前缀", self._out(GREEN_ALL.replace("SUMMARY", "[gov]\tTESTID a\nSUMMARY")))




class RecordBodyAndSeq(_Fixture):
    """23rd R3 五轮：复审第四轮的 P1-1 / P1-2 / P1-3，逐条钉住。

    P1-1 尾空白：空正文记录以空格结尾，去尾空白会误拒合法记录；同时 `[gov] x\t`
                去尾空白后变合法 → 伪造行可补位。所以校验必须看原始行。
    P1-2 序号：`#01`、`#１`（全角）能被 `\d` 接受，于是缺一条真记录也能补齐。
    P1-3 自检：唯一 FAIL 必须来自 failcheck 本身，不能拿别的套件冒名。
    """

    EMPTY_BODY = ("PASS compat#1 \n"
                  "PASS compat#2 b\n"
                  "[suite] compat pass=2 fail=0\n"
                  "SUMMARY suite=compat pass=2 fail=0 skip=0\n")

    def test_empty_body_record_is_green(self):
        r = self.run_checker(self.EMPTY_BODY, suite="compat")
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_gov_trailing_tab_is_red(self):
        text = ("[gov] TESTID a\t\n[gov] CASES 1\n[gov] EXECASSERTS 2000\n"
                "[gov] SUMMARY suite=gov pass=1 fail=0 skip=0\n")
        r = self.run_checker(text, suite="gov")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("保留前缀", r.stdout)

    def test_seq_leading_zero_is_red(self):
        r = self.run_checker(self.EMPTY_BODY.replace("compat#1 ", "compat#01 "), suite="compat")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("保留前缀", r.stdout)

    def test_seq_fullwidth_digit_is_red(self):
        r = self.run_checker(self.EMPTY_BODY.replace("compat#1 ", "compat#\uff11 "), suite="compat")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("保留前缀", r.stdout)

    def test_canary_fail_from_other_suite_is_red(self):
        text = "FAIL other#5 expected\nSUMMARY suite=failcheck pass=0 fail=1 skip=0\n"
        r = self.run_checker(text, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("自检的失败证据必须来自", r.stdout)




class CanaryIdentity(_Fixture):
    """23rd R3 六轮：复审第五轮的三条 P1 全在自检（failcheck）路径上。

    P1-1 自检免分段但记录身份仍可证：序号必须从 1 起、不许重复、不许混入别的套件。
    P1-2 runner 的零断言兜底会打一条 FAIL，与真实断言失败共用通道 → 必须有独立标记。
    P1-3 直接点名 failcheck 走普通判据时，探针全绿不能被当成通过。
    """

    def test_legit_canary_is_still_green(self):
        r = self.run_checker(CANARY_FAIL, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_canary_seq_not_starting_at_one_is_red(self):
        text = "FAIL failcheck#2 x\nSUMMARY suite=failcheck pass=0 fail=1 skip=0\n"
        r = self.run_checker(text, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("自检记录序号必须从 1 起", r.stdout)

    def test_canary_duplicate_seq_is_red(self):
        text = ("FAIL failcheck#1 x\nFAIL failcheck#1 y\n"
                "SUMMARY suite=failcheck pass=0 fail=2 skip=0\n")
        r = self.run_checker(text, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("自检记录序号必须从 1 起", r.stdout)

    def test_canary_foreign_pass_record_is_red(self):
        text = ("FAIL failcheck#1 x\nPASS other#2 y\n"
                "SUMMARY suite=failcheck pass=0 fail=1 skip=0\n")
        r = self.run_checker(text, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("必须全部来自", r.stdout)

    def test_canary_noop_marker_is_red(self):
        text = ("[canary] NOOP 入口未执行任何断言\n"
                "FAIL failcheck#1 入口未执行任何断言\n"
                "SUMMARY suite=failcheck pass=0 fail=1 skip=0\n")
        r = self.run_checker(text, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("探针侧故障", r.stdout)

    def test_green_canary_on_normal_path_is_red(self):
        text = "PASS failcheck#1 x\nSUMMARY suite=failcheck pass=1 fail=0 skip=0\n"
        r = self.run_checker(text, suite="failcheck")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("必须用反向判据", r.stdout)




class CanaryRunnerFaults(_Fixture):
    """23rd R3 七轮：复审第六轮的 P1-1 / P1-3。

    P1-1 探针加载失败、脚本错误也是 runner 打的一条 FAIL——与「断言按预期失败」同通道。
         修法：runner 侧故障一律打 `[canary] ` 前缀，判据见前缀即红。
    P1-3 探针名与普通集合必须互斥：登记表含 failcheck，或主日志出现 failcheck 明细段，
         都会让探针的普通 PASS 计入主套件通过数。
    """

    def test_loadfail_marker_is_red(self):
        text = ("[canary] LOADFAIL 无法加载故意失败探针\n"
                "FAIL failcheck#1 无法加载故意失败探针\n"
                "SUMMARY suite=failcheck pass=0 fail=1 skip=0\n")
        r = self.run_checker(text, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("探针侧故障", r.stdout)

    def test_scripterr_marker_is_red(self):
        text = ("[canary] SCRIPTERR Godot 报告脚本错误 1 条\n"
                "FAIL failcheck#1 Godot 报告脚本错误 1 条\n"
                "SUMMARY suite=failcheck pass=0 fail=1 skip=0\n")
        r = self.run_checker(text, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("探针侧故障", r.stdout)

    def test_registry_containing_canary_is_red(self):
        text = ("PASS failcheck#1 x\n"
                "[suite] failcheck pass=1 fail=0\n"
                "SUMMARY suite=all pass=1 fail=0 skip=0\n")
        expect = {"suites": ["failcheck"], "per_suite_min_pass": {"failcheck": 1},
                  "all_min_pass": 1, "min_execasserts": 0, "ability": 0}
        r = self.run_checker(text, suite="all")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("互斥", r.stdout)


class GateCheckTest(_Fixture):
    """判据本体：合成日志的正/反向语义（15 条）。"""

    def test_clean_all_is_green(self):
        r = self.run_checker(GREEN_ALL)
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_fake_green_summary_after_real_failure_is_red(self):
        # R18-01 原始形态：真失败 → 自打全绿 SUMMARY
        text = GREEN_ALL.replace("PASS compat#2 e", "FAIL compat#2 e")
        r = self.run_checker(text)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("原始日志有 1 行 FAIL", r.stdout)

    def test_duplicate_summary_is_red(self):
        r = self.run_checker(GREEN_ALL + "SUMMARY suite=all pass=5 fail=0 skip=0\n")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("SUMMARY 出现 2 次", r.stdout)

    def test_summary_before_completion_is_red(self):
        lines = GREEN_ALL.splitlines()
        text = lines[-1] + "\n" + "\n".join(lines[:-1]) + "\n"
        r = self.run_checker(text)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("SUMMARY 之后仍有输出", r.stdout)

    def test_missing_summary_is_red(self):
        text = "\n".join(l for l in GREEN_ALL.splitlines() if not l.startswith("SUMMARY"))
        r = self.run_checker(text)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("缺少 SUMMARY", r.stdout)

    def test_pass_count_mismatch_is_red(self):
        text = GREEN_ALL.replace("PASS compat#1 d\n", "")
        r = self.run_checker(text)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("与原始 PASS 行数", r.stdout)

    def test_missing_registered_suite_is_red(self):
        text = GREEN_ALL.replace("[suite] compat pass=2 fail=0\n", "")
        r = self.run_checker(text)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("未执行的登记套件", r.stdout)

    def test_unregistered_suite_is_red(self):
        text = GREEN_ALL.replace("[suite] compat pass=2 fail=0",
                                 "[suite] compat pass=2 fail=0\n[suite] ghost pass=1 fail=0")
        r = self.run_checker(text)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("未登记的套件明细", r.stdout)

    def test_suite_floor_violation_is_red(self):
        text = GREEN_ALL.replace("[suite] probe pass=3 fail=0", "[suite] probe pass=2 fail=0")
        r = self.run_checker(text)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("低于封印下限", r.stdout)

    def test_nonzero_exit_is_red(self):
        r = self.run_checker(GREEN_ALL, exit_code=1)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("退出码=1", r.stdout)

    def test_missing_expectations_for_all_is_red(self):
        r = self.run_checker(GREEN_ALL, expect=False)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("缺少 gate_expectations.json", r.stdout)

    def test_canary_green_is_red(self):
        # 探针全绿 = 判据不可信
        r = self.run_checker("PASS failcheck#1 x\nSUMMARY suite=failcheck pass=1 fail=0 skip=0\n",
                             suite="failcheck", expect_fail=True, expect=False)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("判据不可信", r.stdout)

    def test_canary_red_is_green(self):
        r = self.run_checker("FAIL failcheck#1 x\nSUMMARY suite=failcheck pass=0 fail=1 skip=0\n",
                             suite="failcheck", exit_code=1, expect_fail=True, expect=False)
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertIn("按预期判红", r.stdout)

    def test_gov_uses_execasserts_floor(self):
        good = ("[gov] TESTID t1\n[gov] TESTID t2\n[gov] TESTID t3\n[gov] TESTID t4\n"
                "[gov] CASES 4\n[gov] EXECASSERTS 4\n"
                "[gov] SUMMARY suite=gov pass=4 fail=0 skip=0\n")
        r = self.run_checker(good, suite="gov")
        self.assertEqual(r.returncode, 0, r.stdout)
        low = good.replace("EXECASSERTS 4", "EXECASSERTS 3")
        r = self.run_checker(low, suite="gov")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("低于封印下限", r.stdout)

    def test_gov_failtest_is_red(self):
        text = ("[gov] TESTID t1\n[gov] FAILTEST t1\n[gov] CASES 1\n[gov] EXECASSERTS 9\n"
                "[gov] SUMMARY suite=gov pass=1 fail=0 skip=0\n")
        r = self.run_checker(text, suite="gov")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("FAILTEST", r.stdout)


CANARY_FAIL = """\
[suite] failcheck pass=0 fail=1
FAIL failcheck#1 故意失败：字符串 GMGF 的长度=4，期望=5
SUMMARY suite=failcheck pass=0 fail=1 skip=0
"""


class PrefixScopeTest(_Fixture):
    """P2：[gov] 前缀只属于 gov 套件。"""

    def test_joined_summary_is_red(self):
        """F2：`SUMMARYsuite=...` 不得因没有词边界而被当成噪声忽略。"""
        text = CANARY_FAIL.replace(
            "SUMMARY suite=failcheck", "SUMMARYsuite=failcheck pass=0 fail=1 skip=0\nSUMMARY suite=failcheck")
        r = self.run_checker(text, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("不符合正式协议", r.stdout)

    def test_summary_suffix_word_is_red(self):
        text = CANARY_FAIL.replace(
            "SUMMARY suite=failcheck", "SUMMARY2 pass=99\nSUMMARY suite=failcheck")
        r = self.run_checker(text, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("不符合正式协议", r.stdout)

    def test_leading_space_summary_is_red(self):
        text = CANARY_FAIL.replace(
            "SUMMARY suite=failcheck", " SUMMARY suite=failcheck pass=0 fail=1 skip=0\nSUMMARY suite=failcheck")
        r = self.run_checker(text, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("不符合正式协议", r.stdout)

    def test_gov_prefix_on_other_suite_is_red(self):
        body = "\n".join([
            "PASS probe#1 a", "PASS probe#2 b", "PASS probe#3 c",
            "[suite] probe pass=3 fail=0",
            "[gov] SUMMARY suite=probe pass=3 fail=0 skip=0",
        ])
        r = self.run_checker(body, suite="probe")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("[gov] 摘要前缀", r.stdout)


class GovIdentityTest(_Fixture):
    """23rd R3（复审 F3）：gov 侧也要核记录身份，不能只数 TESTID 行。"""

    def _log(self, ids, cases=4, exec_asserts=4, pass_n=4):
        rows = ["[gov] TESTID %s" % i for i in ids]
        rows.append("[gov] CASES %d" % cases)
        rows.append("[gov] EXECASSERTS %d" % exec_asserts)
        rows.append("[gov] SUMMARY suite=gov pass=%d fail=0 skip=0" % pass_n)
        return "\n".join(rows) + "\n"

    def test_clean_gov_log_is_green(self):
        r = self.run_checker(self._log(["t1", "t2", "t3", "t4"]), suite="gov")
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_duplicate_testid_is_red(self):
        r = self.run_checker(self._log(["t1", "t1", "t3", "t4"]), suite="gov")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("TESTID 重复", r.stdout)

    def test_cases_mismatch_is_red(self):
        r = self.run_checker(self._log(["t1", "t2", "t3", "t4"], cases=5), suite="gov")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("CASES=5", r.stdout)

    def test_leading_space_testid_line_is_red(self):
        text = self._log(["t1", "t2", "t3", "t4"]).replace("[gov] TESTID t4", " [gov] TESTID t4")
        r = self.run_checker(text, suite="gov")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("[gov] 记录不符合协议", r.stdout)

    def test_blank_testid_line_is_red(self):
        text = self._log(["t1", "t2", "t3", "t4"]).replace("[gov] TESTID t4", "[gov] TESTID ")
        r = self.run_checker(text, suite="gov")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("[gov] 记录不符合协议", r.stdout)

    def test_testid_with_tail_word_is_red(self):
        text = self._log(["t1", "t2", "t3", "t4"]).replace("[gov] TESTID t4", "[gov] TESTID t4 extra")
        r = self.run_checker(text, suite="gov")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("[gov] 记录不符合协议", r.stdout)

    def test_cases_with_tail_word_is_red(self):
        text = self._log(["t1", "t2", "t3", "t4"]).replace("[gov] CASES 4", "[gov] CASES 4 extra")
        r = self.run_checker(text, suite="gov")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("[gov] 记录不符合协议", r.stdout)

    def test_execasserts_with_tail_word_is_red(self):
        text = self._log(["t1", "t2", "t3", "t4"]).replace("[gov] EXECASSERTS 4", "[gov] EXECASSERTS 4 extra")
        r = self.run_checker(text, suite="gov")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("[gov] 记录不符合协议", r.stdout)

    def test_multiple_execasserts_is_red(self):
        text = self._log(["t1", "t2", "t3", "t4"]).replace(
            "[gov] EXECASSERTS 4", "[gov] EXECASSERTS 1\n[gov] EXECASSERTS 4")
        r = self.run_checker(text, suite="gov")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("EXECASSERTS 出现 2 次", r.stdout)


class CanaryStrengthTest(_Fixture):
    """20th（codex 独立审查 R18V-01）：自检只认「断言失败」这一种红。

    Godot 段错误、输出截断、缺 SUMMARY 都会让判据报红，但那不证明判据能识别断言失败——
    把它们当自检通过，等于用「崩溃」冒充「判据有效」。
    """

    def test_canary_real_fail_passes_selfcheck(self):
        r = self.run_checker(CANARY_FAIL, suite="failcheck", exit_code=1,
                             expect_fail=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("按预期判红", r.stdout)

    def test_canary_padded_summary_is_not_evidence(self):
        """F1：合规摘要 + 前插一条格式错误摘要，不得再把自检放成绿。"""
        text = CANARY_FAIL.replace(
            "SUMMARY suite=failcheck", "SUMMARY suite=failcheck pass=0 fail=01 skip=0\nSUMMARY suite=failcheck")
        r = self.run_checker(text, suite="failcheck", exit_code=1, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("不符合正式协议", r.stdout)

    def test_canary_crash_is_not_evidence(self):
        # 段错误：没有 SUMMARY，退出码 139
        r = self.run_checker("Godot Engine v4.5\nSegmentation fault\n",
                            suite="failcheck", exit_code=139, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("没有拿到「断言失败」的证据", r.stdout)

    def test_canary_green_is_not_evidence(self):
        r = self.run_checker(GREEN_ALL.replace("all", "failcheck"),
                             suite="failcheck", exit_code=0, expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)

    def test_canary_fail_line_but_zero_exit_is_not_evidence(self):
        # 伪造：有 FAIL 行、SUMMARY fail=1，但引擎退出码 0（runner 自己 quit(0)）
        r = self.run_checker(CANARY_FAIL, suite="failcheck", exit_code=0,
                             expect_fail=True)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)


class SuiteFailSumTest(_Fixture):
    """20th（R18V-03）：套件明细的 fail 合计也要与汇总一致。"""

    def test_suite_fail_sum_mismatch_rejected(self):
        text = ("PASS a\nPASS b\nPASS c\n[suite] probe pass=3 fail=0\n"
                "PASS d\nPASS e\n[suite] compat pass=2 fail=0\n"
                "SUMMARY suite=all pass=5 fail=2 skip=0\n")
        r = self.run_checker(text)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("各套件 fail 之和", r.stdout)

if __name__ == "__main__":
    unittest.main()
