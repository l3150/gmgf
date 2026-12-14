"""R2 定向修复的攻击矩阵：R02（单套件明细校验）与 R03（原始记录↔套件归属绑定）。

第十八轮 R18-01 的门禁判据只看 `SUMMARY` 与退出码，于是「明细与 SUMMARY 不一致」
「把一条 PASS 搬到下一个套件」都能拿到 `GATE OK`。22nd 授权书（GMGF-EL-013-R2）
要求：单套件与全量走**同一套**判据，且原始 `PASS`/`FAIL` 行必须逐段绑定到
`tests/run.gd` 打的 `[suite] <name> pass=<n> fail=<n>` 明细行。

本文件用**人写的最小日志**逐条固定这些边界，与 `r2_r03_matrix.py`（真实日志篡改）
互为补充：小日志保证语义清晰，真实日志保证不只在玩具输入上成立。
"""

import json
import os
import tempfile
import unittest

from tools.governance import gate_check as GC

EXPECT = {
    "schema": 1,
    "canary_suite": "failcheck",
    "suites": ["probe", "compat"],
    "per_suite_min_pass": {"probe": 3, "compat": 2},
    "all_min_pass": 5,
    "governance": {"min_execasserts": 10},
}

ALL_GREEN = """PASS probe#1 p1
PASS probe#2 p2
PASS probe#3 p3
[suite] probe pass=3 fail=0
PASS compat#1 c1
PASS compat#2 c2
[suite] compat pass=2 fail=0
SUMMARY suite=all pass=5 fail=0 skip=0"""

COMPAT_GREEN = """PASS compat#1 c1
PASS compat#2 c2
[suite] compat pass=2 fail=0
SUMMARY suite=compat pass=2 fail=0 skip=0"""


class _Base(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="gattack_")
        self.addCleanup(lambda: __import__("shutil").rmtree(self.dir, True))
        self.expect = os.path.join(self.dir, "gate_expectations.json")
        with open(self.expect, "w", encoding="utf-8") as fh:
            json.dump(EXPECT, fh)

    def judge(self, body, suite, exit_code=0):
        log = os.path.join(self.dir, "log.txt")
        with open(log, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(body)
        probs, _stats = GC.check(log, suite, exit_code, EXPECT, False)
        return probs

    def assertRed(self, body, suite, needle=None, exit_code=0):
        probs = self.judge(body, suite, exit_code)
        self.assertTrue(probs, "应当判红但判绿了：\n%s" % body)
        if needle:
            self.assertTrue(any(needle in p for p in probs), probs)
        return probs

    def assertGreen(self, body, suite, exit_code=0):
        probs = self.judge(body, suite, exit_code)
        self.assertEqual(probs, [], "应当判绿但判红了：\n%s" % body)


class R02SingleSuite(_Base):
    """单套件模式（compat）必须与 all 走同一套明细判据。"""

    def test_compat_normal_is_green(self):
        self.assertGreen(COMPAT_GREEN, "compat")

    def test_missing_detail_is_red(self):
        body = "PASS c1\nPASS c2\nSUMMARY suite=compat pass=2 fail=0 skip=0"
        self.assertRed(body, "compat", "缺少套件明细行")

    def test_wrong_counts_is_red(self):
        body = COMPAT_GREEN.replace("[suite] compat pass=2 fail=0", "[suite] compat pass=1 fail=0")
        self.assertRed(body, "compat", "与原始 PASS 行数")

    def test_fail_counted_as_suite_fail_is_red(self):
        body = ("PASS c1\nFAIL c2\n[suite] compat pass=1 fail=1\n"
                "SUMMARY suite=compat pass=2 fail=0 skip=0")
        self.assertRed(body, "compat", "原始日志有 1 行 FAIL")

    def test_renamed_suite_is_red(self):
        body = COMPAT_GREEN.replace("[suite] compat", "[suite] probe")
        self.assertRed(body, "compat", "不一致")

    def test_duplicate_detail_is_red(self):
        body = COMPAT_GREEN.replace("[suite] compat pass=2 fail=0\n",
                                    "[suite] compat pass=2 fail=0\n[suite] compat pass=2 fail=0\n")
        self.assertRed(body, "compat", "只允许 1 条")

    def test_extra_suite_detail_is_red(self):
        body = COMPAT_GREEN.replace("[suite] compat pass=2 fail=0",
                                    "[suite] probe pass=0 fail=0\n[suite] compat pass=2 fail=0")
        self.assertRed(body, "compat", "只允许 1 条")


class R03Binding(_Base):
    """全量模式：原始记录必须逐段绑定到明细行。"""

    def test_all_normal_is_green(self):
        self.assertGreen(ALL_GREEN, "all")

    def test_move_pass_across_suites_is_red(self):
        body = """PASS p1
PASS probe#1 p2
[suite] probe pass=3 fail=0
PASS compat#1 p3
PASS compat#2 c1
PASS compat#3 c2
[suite] compat pass=2 fail=0
SUMMARY suite=all pass=5 fail=0 skip=0"""
        self.assertRed(body, "all", "与原始 PASS 行数")

    def test_swap_declared_counts_is_red(self):
        body = ALL_GREEN.replace("[suite] probe pass=3 fail=0", "[suite] probe pass=2 fail=0") \
                        .replace("[suite] compat pass=2 fail=0", "[suite] compat pass=3 fail=0")
        self.assertRed(body, "all", "与原始 PASS 行数")

    def test_forged_pass_line_is_red(self):
        body = ALL_GREEN.replace("PASS compat#1 c1\n", "PASS compat#1 c1\nPASS 伪造\n")
        self.assertRed(body, "all", "与原始 PASS 行数")

    def test_forged_summary_is_red(self):
        body = ALL_GREEN + "\nSUMMARY suite=all pass=5 fail=0 skip=0"
        self.assertRed(body, "all", "SUMMARY 出现 2 次")

    def test_summary_must_be_last(self):
        body = "PASS p1\nPASS p2\nPASS p3\n[suite] probe pass=3 fail=0\n" \
               "PASS c1\nPASS c2\n[suite] compat pass=2 fail=0\n" \
               "SUMMARY suite=all pass=5 fail=0 skip=0\nPASS trailing"
        self.assertRed(body, "all", "SUMMARY 之后仍有输出")

    def test_duplicate_boundary_is_red(self):
        body = ALL_GREEN.replace("[suite] probe pass=3 fail=0\n",
                                 "[suite] probe pass=3 fail=0\n[suite] probe pass=3 fail=0\n")
        self.assertRed(body, "all", "重复的套件明细行")

    def test_missing_suite_is_red(self):
        body = "PASS p1\nPASS p2\nPASS p3\n[suite] probe pass=3 fail=0\n" \
               "SUMMARY suite=all pass=5 fail=0 skip=0"
        self.assertRed(body, "all", "未执行的登记套件")

    def test_orphan_records_after_last_detail_is_red(self):
        body = ALL_GREEN.replace("[suite] compat pass=2 fail=0\n",
                                 "[suite] compat pass=2 fail=0\nPASS orphan\n")
        self.assertRed(body, "all", "未归属任何套件")

    def test_forged_fail_then_green_summary_is_red(self):
        # R18-01 的原始攻击形态：真失败 + 自打全绿 SUMMARY + 退出码 0
        body = "PASS p1\nFAIL p2\nPASS p3\n[suite] probe pass=2 fail=1\n" \
               "SUMMARY suite=all pass=5 fail=0 skip=0"
        self.assertRed(body, "all", "原始日志有 1 行 FAIL")

    def test_forged_pass_with_self_made_boundary_is_red(self):
        """测试体既伪造 PASS 又自造一条明细行来吸收：套件名重复 → 仍然判红。"""
        body = """PASS p1
PASS probe#1 p2
PASS probe#2 p3
[suite] probe pass=3 fail=0
PASS probe#1 c1
PASS probe#2 c2
[suite] probe pass=1 fail=0
[suite] compat pass=2 fail=0
SUMMARY suite=all pass=5 fail=0 skip=0"""
        self.assertRed(body, "all", "重复的套件明细行")

    def test_test_body_summary_then_quit_is_red(self):
        """测试体记了 FAIL 之后自打一条 SUMMARY 并 quit(0)：记录仍在最后一条明细之后 → 判红。"""
        body = """PASS p1
PASS probe#1 p2
PASS probe#2 p3
[suite] probe pass=3 fail=0
PASS c1
FAIL c2
SUMMARY suite=all pass=5 fail=0 skip=0"""
        probs = self.assertRed(body, "all")
        self.assertTrue(any("未归属任何套件" in p or "原始日志有 1 行 FAIL" in p for p in probs), probs)

    def test_registry_extra_suite_is_red(self):
        body = "PASS p1\nPASS p2\nPASS p3\n[suite] probe pass=3 fail=0\n" \
               "PASS c1\nPASS c2\n[suite] compat pass=2 fail=0\n" \
               "[suite] ghost pass=0 fail=0\n" \
               "SUMMARY suite=all pass=5 fail=0 skip=0"
        self.assertRed(body, "all", "未登记的套件明细")


class NormalDevelopment(_Base):
    """正常开发兼容性：加断言、加套件都必须照常绿，且不用改判据。"""

    def test_more_assertions_than_floor_is_green(self):
        body = """PASS probe#1 p1
PASS probe#2 p2
PASS probe#3 p3
PASS probe#4 p4
[suite] probe pass=4 fail=0
PASS compat#1 c1
PASS compat#2 c2
[suite] compat pass=2 fail=0
SUMMARY suite=all pass=6 fail=0 skip=0"""
        self.assertGreen(body, "all")

    def test_newly_registered_suite_runs(self):
        expect = dict(EXPECT)
        expect["suites"] = ["probe", "compat", "newbie"]
        expect["per_suite_min_pass"] = {"probe": 3, "compat": 2, "newbie": 1}
        expect["all_min_pass"] = 6
        log = os.path.join(self.dir, "log.txt")
        with open(log, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(ALL_GREEN.replace(
                "SUMMARY suite=all pass=5 fail=0 skip=0",
                "PASS newbie#1 n1\n[suite] newbie pass=1 fail=0\nSUMMARY suite=all pass=6 fail=0 skip=0"))
        probs, _ = GC.check(log, "all", 0, expect, False)
        self.assertEqual(probs, [], probs)


class R3RecordIdentity(_Base):
    """23rd R3（B16/B23）：原始记录带 `套件#序号` 身份，搬移与覆盖必须判红。"""

    def test_bidirectional_swap_keeps_counts_is_red(self):
        """B16：两个套件各换一条 PASS，条数、总数、SUMMARY 全不变。"""
        body = "\n".join([
            "PASS probe#1 a",
            "PASS compat#1 b",          # compat 的记录混进 probe 段
            "[suite] probe pass=2 fail=0",
            "PASS probe#2 c",           # probe 的记录混进 compat 段
            "PASS compat#2 d",
            "[suite] compat pass=2 fail=0",
            "SUMMARY suite=all pass=4 fail=0 skip=0",
        ])
        self.assertRed(body, "all", "属于其它套件的记录")

    def test_duplicate_record_overwrites_another_is_red(self):
        """B23：用重复 PASS 覆盖另一条，记录数不变、SUMMARY 不变。"""
        body = "\n".join([
            "PASS probe#1 a",
            "PASS probe#1 a",           # 覆盖掉本应是 #2 的那条
            "PASS probe#3 c",
            "[suite] probe pass=3 fail=0",
            "SUMMARY suite=probe pass=3 fail=0 skip=0",
        ])
        self.assertRed(body, "probe", "序号重复")

    def test_record_without_identity_is_red(self):
        body = "\n".join([
            "PASS a",
            "PASS probe#2 b",
            "PASS probe#3 c",
            "[suite] probe pass=3 fail=0",
            "SUMMARY suite=probe pass=3 fail=0 skip=0",
        ])
        self.assertRed(body, "probe", "缺少身份标记")

    def test_sequence_gap_is_red(self):
        body = "\n".join([
            "PASS probe#1 a",
            "PASS probe#3 b",
            "PASS probe#3 c",
            "[suite] probe pass=3 fail=0",
            "SUMMARY suite=probe pass=3 fail=0 skip=0",
        ])
        self.assertRed(body, "probe", "序号")

    def test_sequence_out_of_order_is_red(self):
        body = "\n".join([
            "PASS probe#2 a",
            "PASS probe#1 b",
            "PASS probe#3 c",
            "[suite] probe pass=3 fail=0",
            "SUMMARY suite=probe pass=3 fail=0 skip=0",
        ])
        self.assertRed(body, "probe", "序号")


class R3SummaryProtocol(_Base):
    """23rd R3（B14）：SUMMARY 正式协议——缺字段/未知字段/重复字段/非规范数字一律判红。"""

    def _body(self, summary):
        # probe 的封印下限是 3，摘要与记录都按 3 条造，避免下限把用例判红
        return "\n".join([
            "PASS probe#1 a", "PASS probe#2 b", "PASS probe#3 c",
            "[suite] probe pass=3 fail=0", summary,
        ])

    def test_canonical_summary_is_green(self):
        self.assertGreen(self._body("SUMMARY suite=probe pass=3 fail=0 skip=0"), "probe")

    def test_missing_skip_field_is_red(self):
        self.assertRed(self._body("SUMMARY suite=probe pass=3 fail=0"), "probe", "正式协议")

    def test_missing_fail_field_is_red(self):
        self.assertRed(self._body("SUMMARY suite=probe pass=3 skip=0"), "probe", "正式协议")

    def test_unknown_field_is_red(self):
        self.assertRed(self._body("SUMMARY suite=probe pass=3 fail=0 skip=0 extra=1"), "probe", "正式协议")

    def test_duplicate_field_is_red(self):
        self.assertRed(self._body("SUMMARY suite=probe pass=3 pass=3 fail=0 skip=0"), "probe", "正式协议")

    def test_reordered_fields_are_red(self):
        self.assertRed(self._body("SUMMARY pass=3 suite=probe fail=0 skip=0"), "probe", "正式协议")

    def test_zero_padded_number_is_red(self):
        self.assertRed(self._body("SUMMARY suite=probe pass=03 fail=0 skip=0"), "probe", "正式协议")

    def test_signed_or_spaced_number_is_red(self):
        for bad in ("SUMMARY suite=probe pass=+3 fail=0 skip=0",
                    "SUMMARY suite=probe pass=3 fail=0 skip=0 ",
                    "SUMMARY suite=probe pass=3.0 fail=0 skip=0"):
            self.assertRed(self._body(bad), "probe", "正式协议")


if __name__ == "__main__":
    unittest.main()
