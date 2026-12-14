#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""治理套件跑分器（gov 载体，GOV-CHANGE-01）。

职责：把 `tests/governance/test_*.py` 跑成**一个** `SUMMARY suite=gov …` 行，
并产出可复算的测试标识与断言计数，供证据管线与验收按载体计量。

输出协议（固定，供 tools/gate.sh 与 gate_evidence.py 解析）：
  [gov] SUMMARY suite=gov pass=<通过用例数> fail=<失败数> skip=<跳过数>
  [gov] TESTID <id>            每个通过用例一行；id = <相对路径>::<类名>::<方法名>
  [gov] ASSERTS <n>            全部用例里 assert/fail 调用与 assert 语句总数（AST 数）
  [gov] CASES <n>              发现到的用例总数
  [gov] EMPTYASSERT <id>       零断言用例（视为刷量，直接判失败）
  [gov] MODULE <相对路径> <通过数>   每个模块一行的分项计数

退出码：0 通过；3 有失败/跳过/零断言/未发现用例；2 用法错误。

设计约束（GOV-CHANGE-01 §D1）：
  * 增长指标 = **实际运行并通过的治理用例数**，不与 GDScript 通过断言数混算；
  * 用例必须带可稳定比对的标识（标识集漂移须显式申报退役）；
  * skip 一律不允许（跳过项排除）；
  * 每个用例至少要有一条断言（防止把一条用例拆成多条空壳刷量）；
  * 每个模块在独立子进程里跑，避免模块间全局状态互相污染。
"""

import ast
import io
import json
import os
import subprocess
import sys
import unittest

sys.dont_write_bytecode = True

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SUITE_DIR = os.path.join(ROOT, "tests", "governance")
RESULT_TAG = "GOVRESULT "

E_OK, E_USAGE, E_FAIL = 0, 2, 3


def rel(path):
    return os.path.relpath(path, ROOT).replace("\\", "/")


def modules():
    if not os.path.isdir(SUITE_DIR):
        return []
    return sorted(os.path.join(SUITE_DIR, f) for f in os.listdir(SUITE_DIR)
                  if f.startswith("test_") and f.endswith(".py"))


def assert_counts(path):
    """AST 统计每个用例的断言数：assert* 调用 + self.fail + assert 语句。

    只做语法层计数，不执行代码；与用例实际执行结果一起，构成「防拆分刷量」的客观依据。
    """
    with io.open(path, encoding="utf-8") as fh:
        tree = ast.parse(fh.read(), filename=path)
    out = {}

    def count(node):
        n = 0
        for sub in ast.walk(node):
            if isinstance(sub, ast.Call):
                name = ""
                if isinstance(sub.func, ast.Attribute):
                    name = sub.func.attr
                elif isinstance(sub.func, ast.Name):
                    name = sub.func.id
                if name.startswith("assert") or name == "fail":
                    n += 1
            elif isinstance(sub, ast.Assert):
                n += 1
        return n

    for node in tree.body:
        if isinstance(node, ast.ClassDef):
            for sub in node.body:
                if isinstance(sub, (ast.FunctionDef, ast.AsyncFunctionDef)) and sub.name.startswith("test"):
                    out["%s::%s::%s" % (rel(path), node.name, sub.name)] = count(sub)
        elif isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)) and node.name.startswith("test"):
            out["%s::::%s" % (rel(path), node.name)] = count(node)
    return out


_ASSERT_COUNT = [0]
_ASSERT_METHODS = (
    "assertEqual", "assertNotEqual", "assertTrue", "assertFalse", "assertIs", "assertIsNot",
    "assertIsNone", "assertIsNotNone", "assertIn", "assertNotIn", "assertIsInstance",
    "assertNotIsInstance", "assertRaises", "assertRaisesRegex", "assertWarns", "assertWarnsRegex",
    "assertAlmostEqual", "assertNotAlmostEqual", "assertGreater", "assertGreaterEqual",
    "assertLess", "assertLessEqual", "assertRegex", "assertNotRegex", "assertCountEqual",
    "assertListEqual", "assertTupleEqual", "assertDictEqual", "assertSetEqual",
    "assertMultiLineEqual", "assertSequenceEqual", "assertLogs",
)


def _install_assert_counter():
    """把 unittest 的断言方法包一层计数：AST 断言数可以靠死代码刷，实际执行的断言数不能。"""
    if getattr(unittest.TestCase, "_gmgf_counted", False):
        return
    for name in _ASSERT_METHODS:
        orig = getattr(unittest.TestCase, name, None)
        if not callable(orig):
            continue
        setattr(unittest.TestCase, name, _counting(orig))
    unittest.TestCase._gmgf_counted = True


def _counting(orig):
    def wrapper(*a, **k):
        _ASSERT_COUNT[0] += 1
        return orig(*a, **k)
    wrapper.__name__ = getattr(orig, "__name__", "assert")
    return wrapper


def event_list(result, attr):
    return list(getattr(result, attr, []) or [])


def run_module(path):
    """子进程入口：只跑一个模块，把逐用例结果写成一行 JSON。"""
    sys.path.insert(0, SUITE_DIR)
    sys.path.insert(0, ROOT)
    name = "govmod_" + os.path.basename(path)[:-3]
    import importlib.util
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        sys.stderr.write("FAIL 无法加载模块 %s\n" % path)
        return E_FAIL
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)

    counts = assert_counts(path)
    prefix = rel(path)

    def to_id(test):
        raw = test.id()
        parts = raw.split(".")
        # 模块名来自合成包名，一律替换成真实相对路径，保证标识跨实现稳定。
        return "::".join([prefix] + parts[1:]) if len(parts) > 1 else "%s::::%s" % (prefix, parts[0])

    def _detail(items, limit=5, tb_limit=1500):
        """失败明细：只保留可 JSON 序列化的字段（测试 ID / 错误行 / traceback 尾部）。

        原实现直接把 (TestCase, traceback) 元组塞进 payload，任何模块一有失败就在
        json.dumps 处抛 TypeError，整个模块结果丢失（真实失败名被吞、CASES 偏小）。
        这里只换承载形式：通过/失败/跳过的判定与计数规则一律不动。
        """
        out = []
        for test, tb in items[:limit]:
            text = (tb or "").replace("\r\n", "\n")
            lines = [ln.strip() for ln in text.strip().splitlines() if ln.strip()]
            out.append({"test": to_id(test),
                        "error": lines[-1] if lines else "",
                        "traceback": text[-tb_limit:]})
        return out

    loader = unittest.TestLoader()
    suite = loader.loadTestsFromModule(mod)
    flat = []

    def walk(s):
        for item in s:
            if isinstance(item, unittest.TestSuite):
                walk(item)
            else:
                flat.append(item)

    walk(suite)
    result = unittest.TestResult()
    _install_assert_counter()
    for test in flat:
        test(result)
    passed, failed, skipped = [], [], []
    bad = set()
    for test, _tb in list(result.failures) + list(result.errors):
        bad.add(to_id(test))
    for test, _reason in result.skipped:
        skipped.append(to_id(test))
    # expectedFailure 不是"通过"：把它当作未达标（AC-4），否则用它就能给红用例挂免死金牌。
    for test, _tb in event_list(result, "expectedFailures"):
        bad.add(to_id(test))
    # unexpectedSuccess：标了"预期失败"却通过了，说明用例已失效，同样不计通过。
    for test, _tb in event_list(result, "unexpectedSuccesses"):
        bad.add(to_id(test))
    for test in flat:
        tid = to_id(test)
        if tid in bad:
            failed.append(tid)
        elif tid in skipped:
            continue
        else:
            passed.append(tid)

    payload = {
        "module": prefix,
        "passed": sorted(set(passed)),
        "failed": sorted(set(failed)),
        "skipped": sorted(set(skipped)),
        "asserts": sum(counts.values()),
        "exec_asserts": _ASSERT_COUNT[0],
        "counts": counts,
        "detail": _detail(result.failures + result.errors),
    }
    print(RESULT_TAG + json.dumps(payload, ensure_ascii=False))
    return E_OK


def aggregate():
    mods = modules()
    if not mods:
        sys.stderr.write("FAIL 没有发现 tests/governance/test_*.py\n")
        return E_FAIL

    env = dict(os.environ)
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    passed, failed, skipped, empty = [], [], [], []
    assert_total = 0
    exec_assert_total = 0
    per_module = []
    problems = []

    for path in mods:
        p = subprocess.run([sys.executable, "-B", os.path.abspath(__file__), "--module", path],
                           cwd=ROOT, capture_output=True, text=True, env=env)
        line = ""
        for l in (p.stdout or "").splitlines():
            if l.startswith(RESULT_TAG):
                line = l[len(RESULT_TAG):]
        if not line:
            problems.append("%s 子进程没有产出结果（exit=%s）" % (rel(path), p.returncode))
            sys.stderr.write((p.stdout or "")[-2000:])
            sys.stderr.write((p.stderr or "")[-2000:])
            failed.append("%s::::<module>" % rel(path))
            continue
        data = json.loads(line)
        passed.extend(data["passed"])
        failed.extend(data["failed"])
        skipped.extend(data["skipped"])
        assert_total += int(data["asserts"])
        exec_assert_total += int(data.get("exec_asserts") or 0)
        for tid, n in (data.get("counts") or {}).items():
            if int(n) == 0:
                empty.append(tid)
        per_module.append((data["module"], len(data["passed"])))

    for mod, n in per_module:
        print("[gov] MODULE %s %d" % (mod, n))
    for tid in sorted(set(passed)):
        print("[gov] TESTID %s" % tid)
    for tid in sorted(set(failed)):
        # 失败用例必须点名，否则只能看到计数（v14 排障代价：整轮重跑 25 分钟）
        print("[gov] FAILTEST %s" % tid)
    for tid in sorted(set(empty)):
        print("[gov] EMPTYASSERT %s" % tid)
    print("[gov] CASES %d" % (len(set(passed)) + len(set(failed)) + len(set(skipped))))
    print("[gov] ASSERTS %d" % assert_total)
    print("[gov] EXECASSERTS %d" % exec_assert_total)
    sys.stderr.write("".join("%s\n" % x for x in problems))
    print("[gov] SUMMARY suite=gov pass=%d fail=%d skip=%d"
          % (len(set(passed)), len(set(failed)), len(set(skipped))))

    if problems or failed or skipped or empty:
        return E_FAIL
    if not passed:
        sys.stderr.write("FAIL 治理套件没有发现任何用例\n")
        return E_FAIL
    return E_OK


def main(argv):
    if len(argv) >= 3 and argv[1] == "--module":
        return run_module(argv[2])
    if len(argv) != 1:
        sys.stderr.write("用法：python tools/governance/run_gov.py [--module <path>]\n")
        return E_USAGE
    return aggregate()


if __name__ == "__main__":
    sys.exit(main(sys.argv))
