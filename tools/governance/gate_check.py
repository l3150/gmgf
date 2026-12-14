#!/usr/bin/env python3
"""门禁输出的独立判据（R18-01 修复；R2 补 R02/R03）。

背景：`tools/gate.sh` 原本只看 runner 自己打印的 `SUMMARY ... fail=0` 与进程退出码，
于是「测试体内记录真失败 → 自打一条全绿 SUMMARY → quit(0)」就能拿到 GATE OK
（第十八轮 R18-01 实测）。本脚本不再相信 SUMMARY 的数字，而是从**原始日志**独立统计：

  * `^PASS ` / `^FAIL ` 行数（`_record` 每执行一条断言就打一行，与 SUMMARY 无因果关系）
  * SUMMARY 的**唯一性**与**位置**（必须是最后一条有意义的输出）
  * **每一条原始记录归属哪个套件**（22nd R2/R03）：`tests/run.gd` 在**每个套件跑完之后**
    打一条 `[suite] <name> pass=<n> fail=<n>`，所以这条明细行是它前面那段记录的**结束标记**。
    本脚本据此把日志切成「段」，每段归属紧随其后的那条明细行，并逐段核对：
    段内 `^PASS `/`^FAIL ` 行数必须等于该明细行声明的数字。
  * 套件集合必须等于登记集合，且每个套件的通过数不得低于封印时登记的下限
  * 汇总 pass/fail 必须等于各套件明细之和，也必须等于独立统计的原始行数
  * Godot 进程退出码、`fail=0`、`pass>0` 三者一致
  * 故意失败探针（canary suite）必须**红**——判据自身能判红才可信

为什么段内核对能挡住「跨套件搬移」：搬一条 PASS 到下一段，两段的段内计数都会与各自的
明细行不符；自己伪造一条 `[suite]` 明细行去吸收，会造成套件名重复或未登记；伪造 SUMMARY
会造成 SUMMARY 不唯一或不位于末尾。测试主体只能向后追加输出，无法改写已打印的段落，
因此这些伪造都必然留下矛盾。

**架构限制（必须如实登记，不假装已解决）**：Godot 把 runner 与测试主体输出到同一个
stdout，进程内代码理论上可以在 `_record` 前后插入任意文本。本判据能保证的是
「任何与明细行/汇总/退出码矛盾的日志都判红」，也就是伪造不能换来绿；它**不能**证明
每条 PASS 都真的来自断言执行（这一条是 R18V-02 的信任边界，仓内无法自证）。

用法：
  gate_check.py --log <raw.log> --suite all --exit 0 [--expect <gate_expectations.json>]
  gate_check.py --log <raw.log> --suite compat --exit 0 [--expect ...]
  gate_check.py --log <raw.log> --suite failcheck --exit 1 --expect-fail

退出码：0 = 判据通过（绿），1 = 判据不通过（红），2 = 用法/文件错误（同样视为红）。
"""

import argparse
import json
import os
import re
import sys

# 22nd R3：SUMMARY 的**正式协议**（见 docs/evidence/guard/EL-013-R3/SUMMARY-PROTOCOL.md）。
#   字段固定四个、固定顺序：suite / pass / fail / skip，缺一不可，多一个也不认；
#   数字必须是规范十进制（无正负号、无前导零、无空格、无科学计数），重复字段非法；
#   可选前缀 `[gov] `（gov 走 Python 载体）。任何以 SUMMARY 开头的行都必须满足本协议，
#   否则整条日志判红——「长得像 SUMMARY 但没按协议写」不能当作噪声忽略（R3/B14）。
SUMMARY_CANON_RE = re.compile(
    r"^(?:\[gov\] )?SUMMARY suite=(\S+) pass=(0|[1-9][0-9]{0,8}) "
    r"fail=(0|[1-9][0-9]{0,8}) skip=(0|[1-9][0-9]{0,8})$"
)
GOV_RESERVED_RE = re.compile(r"^\[gov\] (?:TESTID|CASES|EXECASSERTS)")
# 23rd R3（复审 F2）：不得用 \b 做起始判定——`SUMMARYsuite=...`、`SUMMARY2`、
# `[gov] SUMMARY_extra` 都不是单词边界，旧写法让整行被当成噪声忽略。
# 凡是「可选 [gov] 前缀 + 字面 SUMMARY」开头的行，一律进协议校验。
SUMMARY_LIKE_RE = re.compile(r"^\s*(?:\[gov\] )?SUMMARY")
SUMMARY_RE = SUMMARY_CANON_RE
SUITE_LINE_RE = re.compile(r"^\[suite\] (\S+) pass=(\d+) fail=(\d+)\s*$")
# 22nd R3：每条原始记录的身份标记 `PASS <套件>#<序号> <观察文本>`。
# 序号在套件内从 1 起连续；跨套件搬移会让「段内声明套件」与「记录身份套件」不一致，
# 复制覆盖会让序号重复或断开。身份由 runner 打，测试体要在进程内改写它属于 R18V-02 边界。
RECORD_RE = re.compile(r"^(PASS|FAIL) ([A-Za-z0-9_.\-]+)#([1-9][0-9]{0,5}) (.*)$")
GOV_EXEC_RE = re.compile(r"^\[gov\] EXECASSERTS (\d+)\s*$")
GOV_CASES_RE = re.compile(r"^\[gov\] CASES (\d+)\s*$")
GOV_TESTID_RE = re.compile(r"^\[gov\] TESTID (\S+)\s*$")
GOV_FAILTEST_RE = re.compile(r"^\[gov\] FAILTEST (\S+)\s*$")
GOV_EMPTY_RE = re.compile(r"^\[gov\] EMPTYASSERT (\S+)\s*$")

# SUMMARY 之后允许出现的「引擎噪声」。除此之外任何行出现在 SUMMARY 之后，
# 都说明还有代码在跑（SUMMARY 不是完成点），判红。
NOISE_PREFIXES = (
    "",                       # 空行（单独判断：空前缀会匹配一切）
    "WARNING:",
    "  at:",
    "Godot Engine v",
    "Vulkan ",
    "OpenGL ",
    "TextServer:",
    "Editing project:",
    "Freeing ",
    "Terminating ",
)

# 不走 Godot 记录协议的两个套件：gov 是 Python 载体（用 EXECASSERTS/TESTID），
# failcheck 是自检探针（只要求「按断言失败的方式判红」，没有套件明细）。
NO_BLOCK_SUITES = ("gov", "failcheck")


def read_lines(path):
    with open(path, "r", encoding="utf-8", errors="replace", newline=None) as fh:
        return fh.read().split("\n")


def load_expect(path):
    if not path:
        return None
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def split_segments(lines):
    """把日志切成段：`[suite] ...` 是**结束标记**，段归属它。

    返回 [(name, declared_pass, declared_fail, line_no, pass_rows, fail_rows)]，
    最后一段（末尾到日志结束）的 name 为 None，用于抓「没有归属的游离记录」。
    """
    segments = []
    start = 0
    for idx, line in enumerate(lines):
        m = SUITE_LINE_RE.match(line)
        if not m:
            continue
        seg = _segment(lines, start, idx)
        seg.update({"name": m.group(1), "declared_pass": int(m.group(2)),
                    "declared_fail": int(m.group(3)), "line_no": idx + 1})
        segments.append(seg)
        start = idx + 1
    seg = _segment(lines, start, len(lines))
    seg.update({"name": None, "declared_pass": None, "declared_fail": None,
                "line_no": len(lines)})
    segments.append(seg)
    return segments


def _segment(lines, start, end):
    """收集一段里的原始记录，并带上行号与身份标记（R3：归属校验要能报出行号）。"""
    rows = lines[start:end]
    records = []
    for offset, row in enumerate(rows):
        if not (row.startswith("PASS ") or row.startswith("FAIL ")):
            continue
        m = RECORD_RE.match(row)
        if m:
            records.append((start + offset + 1, m.group(1), m.group(2), int(m.group(3)), m.group(4)))
        else:
            records.append((start + offset + 1, row.split(" ", 1)[0], None, None, row))
    return {
        "start": start,
        "end": end,
        "records": records,
        "pass_rows": len([r for r in rows if r.startswith("PASS ")]),
        "fail_rows": len([r for r in rows if r.startswith("FAIL ")]),
    }


def check_blocks(segments, suite):
    """R02/R03：原始记录与套件明细的归属核对（all 与单套件走**同一套**判据）。

    返回 (problems, blocks)。
    """
    problems = []
    blocks = [s for s in segments if s["name"] is not None]
    tail = segments[-1] if segments and segments[-1]["name"] is None else None

    # 1) 末尾游离记录：明细行之后还有 PASS/FAIL，说明有套件没打明细行就写记录
    if tail and (tail["pass_rows"] or tail["fail_rows"]):
        problems.append(
            "最后一条套件明细之后仍有 %d 条原始记录（未归属任何套件）"
            % (tail["pass_rows"] + tail["fail_rows"])
        )

    # 2) 单套件模式必须恰好一条明细，且名字就是请求的套件
    if suite != "all":
        if not blocks:
            total_rows = sum(s["pass_rows"] + s["fail_rows"] for s in segments)
            problems.append("缺少套件明细行（无法把套件 %s 的 %d 条原始记录绑定到套件）"
                            % (suite, total_rows))
        elif len(blocks) > 1:
            problems.append(
                "单套件模式收到 %d 条套件明细（只允许 1 条）：%s"
                % (len(blocks), ", ".join(b["name"] for b in blocks[:5]))
            )
        elif blocks[0]["name"] != suite:
            problems.append(
                "套件明细名 %s 与请求的套件 %s 不一致" % (blocks[0]["name"], suite)
            )

    # 2b) 身份绑定（R3/B16/B23）：每条记录自带 `套件#序号`，
    #     段内记录的套件必须等于段名、序号必须是 1..N 连续且不重复。
    #     跨套件搬移 → 身份套件与段名不符；复制覆盖 → 序号重复或断开。
    for b in blocks:
        unnamed = [r for r in b["records"] if r[2] is None]
        if unnamed:
            problems.append(
                "套件 %s 有 %d 条记录缺少身份标记（应为 `PASS %s#<序号> <文本>`；"
                "第 %d 行：%s）" % (b["name"], len(unnamed), b["name"], unnamed[0][0],
                                   str(unnamed[0][4])[:60])
            )
        foreign = [r for r in b["records"] if r[2] is not None and r[2] != b["name"]]
        if foreign:
            problems.append(
                "套件 %s 的段内出现 %d 条属于其它套件的记录（第 %d 行：%s#%d）"
                % (b["name"], len(foreign), foreign[0][0], foreign[0][2], foreign[0][3])
            )
        seqs = [r[3] for r in b["records"] if r[3] is not None]
        want = list(range(1, len(seqs) + 1))
        if seqs != want:
            if len(set(seqs)) != len(seqs):
                dup = sorted({s for s in seqs if seqs.count(s) > 1})
                problems.append(
                    "套件 %s 的记录序号重复（%s）：有记录被覆盖"
                    % (b["name"], ", ".join("#%d" % s for s in dup[:5]))
                )
            else:
                first_gap = next((w for w, s in zip(want, seqs) if w != s), None)
                problems.append(
                    "套件 %s 的记录序号不是 1..%d 连续（首个不符：#%s）"
                    % (b["name"], len(seqs), first_gap if first_gap is not None else "?")
                )

    # 3) 逐段：段内原始行数必须等于明细行声明的数字（R03 的搬移/删改都在这里露出来）
    for b in blocks:
        if b["pass_rows"] != b["declared_pass"]:
            problems.append(
                "套件 %s 明细 pass=%d 与原始 PASS 行数 %d 不一致"
                % (b["name"], b["declared_pass"], b["pass_rows"])
            )
        if b["fail_rows"] != b["declared_fail"]:
            problems.append(
                "套件 %s 明细 fail=%d 与原始 FAIL 行数 %d 不一致"
                % (b["name"], b["declared_fail"], b["fail_rows"])
            )
    return problems, blocks



# 23rd R3（复审三轮，类别清扫）：保留前缀的「形状扫描」。
# 事实：判据只看能解析的行，解析失败的行会静默消失。于是每一类保留前缀都出现同一族
# 绕过形状——分隔符换成 Tab、多打一个空格、行首缩进、BOM、尾词、前导零。
# 修法不是逐个形状打补丁，而是：只要一行「像」保留前缀，它就必须逐字符合正式语法。
# EL-014（R4 P1-01）：`[suite]` 的候选识别只看前缀本身（`^\[suite\]`），
# 因此 `[suite]	compat …` / `[suite] 	 compat …` 这类 Tab 与混合空白变体
# 都进入严格校验并被判红，不再因为「字面空格」而整行被忽略。
SHAPE_GOV_RE = re.compile(r"^\[gov\]\s+(?:TESTID|CASES|EXECASSERTS|FAILTEST|EMPTYASSERT|SUMMARY)")
SHAPE_SUITE_RE = re.compile(r"^\[suite\]")
SHAPE_RECORD_HEAD_RE = re.compile(r"^(?:PASS|FAIL)(?:\s|$)")
STRICT_SUITE_RE = re.compile(r"^\[suite\] (\S+) pass=(0|[1-9][0-9]*) fail=(0|[1-9][0-9]*)$")
STRICT_GOV_TESTID_RE = re.compile(r"^\[gov\] TESTID (\S+)$")
STRICT_GOV_INT_RE = re.compile(r"^\[gov\] (?:CASES|EXECASSERTS) (0|[1-9][0-9]*)$")
STRICT_GOV_FLAG_RE = re.compile(r"^\[gov\] (?:FAILTEST|EMPTYASSERT) (\S+)$")


def _strict_ok(line, suite_hint=None):
    """这一行是否逐字符合它所属保留前缀的正式语法。

    23rd R3 五轮（复审 P1-1）：**不得整行去尾空白**。
    `PASS <套件>#<序号> ` 的空正文本来就以一个空格结尾，去掉尾空白会把合法记录判红
    （误拒）；反过来 `[gov] TESTID a\t` 去掉尾空白后变成合法，伪造行就能补位（漏放）。
    换行由读取层处理（universal newlines），行内任何空白都属于语法本身。
    """
    s = line
    if SUMMARY_CANON_RE.match(s):
        return True
    if STRICT_SUITE_RE.match(s):
        return True
    if RECORD_RE.match(s):
        return True
    if STRICT_GOV_TESTID_RE.match(s) or STRICT_GOV_INT_RE.match(s) or STRICT_GOV_FLAG_RE.match(s):
        return True
    return False


def reserved_shape_problems(lines):
    """凡「像保留前缀」但又不逐字合规的行，报行号判红。

    覆盖：SUMMARY（含 `[gov] SUMMARY`）、`[suite]`、PASS/FAIL、`[gov] TESTID|CASES|
    EXECASSERTS|FAILTEST|EMPTYASSERT`。检测很宽松（允许 Tab、多空格、行首空白、BOM），
    校验很严格（一个字符都不许差）。
    """
    bad = []
    for n, raw in enumerate(lines):
        s = raw.lstrip("\ufeff \t")
        looks = (SHAPE_GOV_RE.match(s) or SUMMARY_LIKE_RE.match(raw) or s.startswith("SUMMARY")
                 or SHAPE_SUITE_RE.match(s) or SHAPE_RECORD_HEAD_RE.match(s))
        if not looks:
            continue
        if _strict_ok(raw):
            continue
        bad.append((n + 1, raw))
    return bad


def check(log_path, suite, exit_code, expect, expect_fail):
    lines = read_lines(log_path)
    problems = []

    # 0a) 保留前缀的形状扫描（三轮复审类别清扫）：解析失败的行不能悄悄消失。
    shape_bad = reserved_shape_problems(lines)
    if shape_bad:
        n, txt = shape_bad[0]
        problems.append(
            "第 %d 行以保留前缀开头但不符合正式语法（分隔符/空白/大小写/尾词/前导零都不允许）：%s"
            % (n, txt[:100])
        )

    # 0c) 探针套件不得走普通判据（五轮复审 P1-3）：failcheck 存在的意义是「必须红」，
    # 它一旦全绿，说明探针失效或判据被绕过——这时给 GATE OK 就是把自检变成放行通道。
    if suite == "failcheck" and not expect_fail:
        problems.append("failcheck 是自检探针套件，必须用反向判据（--expect-fail）；"
                        "普通判据下探针全绿不能被接受")
    # 六轮复审 P1-3：探针名与普通登记必须互斥。登记表里出现 failcheck，或 all 的明细里
    # 出现 failcheck 段，都意味着「探针的普通 PASS」可以计入主套件通过数——那就是拿自检
    # 当绿灯。生产登记表目前没有重名，但判据不能依赖这个巧合。
    if not expect_fail:
        for _name in (expect or {}).get("per_suite_min_pass", {}):
            if _name == "failcheck":
                problems.append("登记表不得包含探针套件 failcheck（探针名与普通集合必须互斥）")
                break

    # 0d) 探针零断言兜底（五轮复审 P1-2）：runner 在入口未执行任何断言时会打一条 FAIL、
    # 与「断言真的失败」共用同一条记录通道。少了这个标记，门禁无法区分「探针按预期失败」
    # 和「探针根本没跑」。标记行由 runner 单独打印，伪造标记只会让日志判红。
    # 六轮复审 P1-1：`[canary]` 前缀只由 runner 在**自身故障**时打印——零断言兜底
    # （NOOP）、探针加载失败（LOADFAIL）、脚本错误（SCRIPTERR）。这些都不是「断言按预期
    # 失败」，一律判红；以后新增同类故障也只要沿用这个前缀，判据无需再改。
    if expect_fail:
        _canary_fault = [l for l in lines if l.startswith("[canary] ")]
        if _canary_fault:
            problems.append("探针侧故障（不是断言失败），不能作为判据有效的证据：%s"
                            % _canary_fault[0][:60])

    # 0b) 自检的反向判据：唯一失败必须来自被检套件本身（复审 P1-3）。
    # 否则探针缺失时，拿别的套件的一条 FAIL 就能把「没有自检证据」补绿。
    if expect_fail:
        # 五轮复审 P1-1：自检免分段，但记录身份仍然可证。把所有 PASS/FAIL 记录当成
        # 一个隐式段，要求全部属于被检套件、序号从 1 起连续且按出现顺序递增——
        # 否则 `FAIL failcheck#2`、重复的 `#1`、混入别的套件的 `PASS` 都能冒名补位。
        _mismatch = []
        for _l in lines:
            _m = RECORD_RE.match(_l)
            if _m is not None and _m.group(2) != suite:
                _mismatch.append(_l)
        if _mismatch:
            problems.append("自检记录必须全部来自 %s 套件，发现不属于它的记录：%s"
                            % (suite, _mismatch[0][:60]))
        _seqs = [int(m.group(3)) for m in (RECORD_RE.match(l) for l in lines) if m]
        if _seqs and _seqs != list(range(1, len(_seqs) + 1)):
            problems.append("自检记录序号必须从 1 起连续且按顺序出现，实际为 %s" % _seqs[:12])
        for l in lines:
            m = RECORD_RE.match(l)
            if m and m.group(1) == "FAIL" and m.group(2) != suite:
                problems.append(
                    "自检的失败证据必须来自 %s 套件，发现来自 %s#%s（不能拿别的套件冒名）"
                    % (suite, m.group(2), m.group(3)))

    pass_lines = [l for l in lines if l.startswith("PASS ")]
    fail_lines = [l for l in lines if l.startswith("FAIL ")]

    # 0) SUMMARY 正式协议（R3/B14）：凡以 SUMMARY 开头的行都必须合规，
    #    否则「长得像摘要但少字段」会被当成噪声忽略——那正是被接受的绕过路径。
    summary_like = [(n + 1, l) for n, l in enumerate(lines) if SUMMARY_LIKE_RE.match(l)]
    if suite != "gov":
        prefixed = [(n, l) for n, l in summary_like if l.startswith("[gov] ")]
        if prefixed:
            problems.append(
                "非 gov 套件使用了 [gov] 摘要前缀（第 %d 行）：%s"
                % (prefixed[0][0], prefixed[0][1][:80])
            )
    bad_shape = [(n, l) for n, l in summary_like if not SUMMARY_CANON_RE.match(l)]
    if bad_shape:
        problems.append(
            "第 %d 行 SUMMARY 不符合正式协议（suite/pass/fail/skip 四字段按序齐全、"
            "规范十进制、不得重复或带未知字段）：%s" % (bad_shape[0][0], bad_shape[0][1][:100])
        )

    summaries = []
    for idx, line in enumerate(lines):
        m = SUMMARY_RE.match(line)
        if m:
            summaries.append((idx, m))

    # 1) SUMMARY 必须唯一
    if not summaries:
        problems.append("缺少 SUMMARY（崩溃、未注册套件或输出被截断）")
    elif len(summaries) > 1:
        problems.append("SUMMARY 出现 %d 次（只允许一条）" % len(summaries))
    if not summaries:
        return problems, {"pass": 0, "fail": 0, "fail_lines": len(fail_lines),
                          "summaries": 0, "exit": exit_code}

    idx, m = summaries[-1]
    sum_suite, sum_pass, sum_fail, sum_skip = m.group(1), int(m.group(2)), int(m.group(3)), int(m.group(4))

    # 2) 套件名必须与请求一致
    if sum_suite != suite:
        problems.append("SUMMARY 套件=%s，但请求的是 %s" % (sum_suite, suite))

    # 3) SUMMARY 必须是最后一条有意义的输出（否则「测试未跑完就报 SUMMARY」）
    def _is_noise(line):
        if not line.strip():
            return True
        return any(line.startswith(p) for p in NOISE_PREFIXES if p)

    after = [(n + 1, l) for n, l in enumerate(lines) if n > idx and not _is_noise(l)]
    if after:
        n, l = after[0]
        problems.append("SUMMARY 之后仍有输出（第 %d 行：%s）" % (n, l[:80]))

    # 4) 原始 FAIL 行与 SUMMARY 的 fail 必须一致且为 0
    #    expect_fail（故意失败探针）只放宽「应该有失败」这一条，协议/结构/一致性一律照查：
    #    23rd R3 复审 F1 证明，如果这里整体跳过，前插一条格式错误的摘要就能让自检由红转绿。
    if not expect_fail:
        if fail_lines:
            problems.append("原始日志有 %d 行 FAIL（首条：%s）" % (len(fail_lines), fail_lines[0][:80]))
        if sum_fail != 0:
            problems.append("SUMMARY fail=%d" % sum_fail)
    if sum_fail != len(fail_lines):
        problems.append("SUMMARY fail=%d 与原始 FAIL 行数 %d 不一致" % (sum_fail, len(fail_lines)))

    # 5) gov 是 Python 载体，断言计数走 EXECASSERTS；其余走 PASS 行
    exec_asserts = None
    if suite == "gov":
        # 23rd R3 复审 F3：gov 也必须核「记录身份」，不能只数 TESTID 行。
        # 旧实现取最后一条 EXECASSERTS、只比 TESTID 行数，于是「同一 ID 写两遍」、
        # 「CASES 与通过数脱钩」、「两份互相冲突的执行总数」都能过。
        # 23rd R3（复审 F3 残留）：保留前缀必须整行合规。
        # 旧写法用 `(\S+)` 取 ID、`(\d+)\s*$` 取数，于是 `[gov] TESTID `（只有空格）、
        # `[gov] TESTID a extra`、`[gov] CASES 1 extra`、`[gov] EXECASSERTS 1 extra`
        # 都不匹配正则 → 被当作噪声整行忽略，等于给伪造行留了后门。
        bad_gov_shape = []
        for n, l in enumerate(lines):
            if not GOV_RESERVED_RE.match(l.lstrip()):
                continue
            if l == l.lstrip() and (GOV_TESTID_RE.match(l) or GOV_CASES_RE.match(l)
                                   or GOV_EXEC_RE.match(l)):
                continue
            bad_gov_shape.append((n + 1, l))
        if bad_gov_shape:
            problems.append(
                "第 %d 行 [gov] 记录不符合协议（TESTID/CASES/EXECASSERTS 必须整行规范，"
                "不得为空、不得带尾词）：%s" % (bad_gov_shape[0][0], bad_gov_shape[0][1][:60])
            )
        gov_exec = [int(m.group(1)) for m in (GOV_EXEC_RE.match(l) for l in lines) if m]
        gov_cases = [int(m.group(1)) for m in (GOV_CASES_RE.match(l) for l in lines) if m]
        gov_ids = [m.group(1) for m in (GOV_TESTID_RE.match(l) for l in lines) if m]
        exec_asserts = gov_exec[-1] if gov_exec else None
        if exec_asserts is None:
            problems.append("gov 缺少 EXECASSERTS（无法独立核验断言数）")
        if len(gov_exec) > 1:
            problems.append("gov EXECASSERTS 出现 %d 次（只允许一条，冲突总数不采信）" % len(gov_exec))
        if not gov_cases:
            problems.append("gov 缺少 CASES（无法核对用例总数）")
        elif len(gov_cases) > 1:
            problems.append("gov CASES 出现 %d 次（只允许一条）" % len(gov_cases))
        empty_ids = [i for i in gov_ids if not i.strip()]
        if empty_ids:
            problems.append("gov 有 %d 条空 TESTID" % len(empty_ids))
        dup_ids = sorted({i for i in gov_ids if gov_ids.count(i) > 1})
        if dup_ids:
            problems.append("gov TESTID 重复 %d 个（首例：%s）——记录被覆盖" % (len(dup_ids), dup_ids[0][:40]))
        if len(set(gov_ids)) != sum_pass:
            problems.append(
                "gov SUMMARY pass=%d 与不同 TESTID 数 %d 不一致" % (sum_pass, len(set(gov_ids)))
            )
        if gov_cases and sum_fail == 0 and sum_skip == 0 and gov_cases[0] != sum_pass:
            problems.append(
                "gov CASES=%d 与 SUMMARY pass=%d 不一致（全绿时两者必须相等）"
                % (gov_cases[0], sum_pass)
            )
        if [l for l in lines if GOV_FAILTEST_RE.match(l)]:
            problems.append("gov 有 FAILTEST 行")
        if [l for l in lines if GOV_EMPTY_RE.match(l)]:
            problems.append("gov 有 EMPTYASSERT 行（零断言用例）")
    else:
        if len(pass_lines) != sum_pass:
            problems.append("SUMMARY pass=%d 与原始 PASS 行数 %d 不一致" % (sum_pass, len(pass_lines)))

    # 6) 退出码
    if not expect_fail:
        if exit_code != 0:
            problems.append("Godot 退出码=%d" % exit_code)
        if sum_pass <= 0:
            problems.append("零断言（pass=0）视为失败")
    if sum_skip != 0:
        problems.append("skip=%d（不允许跳过）" % sum_skip)

    # 7) 原始记录 ↔ 套件明细的归属核对（R02/R03；all 与单套件同一套判据）
    per_suite = []
    if suite not in NO_BLOCK_SUITES:
        segments = split_segments(lines)
        block_problems, blocks = check_blocks(segments, suite)
        problems.extend(block_problems)
        per_suite = [(b["name"], b["declared_pass"], b["declared_fail"]) for b in blocks]
        # 六轮复审 P1-3：主日志里不允许出现探针套件的明细段（探针名与普通集合互斥）。
        if any(n == "failcheck" for n, _, _ in per_suite):
            problems.append("主日志不得包含探针套件 failcheck 的明细段（探针名与普通集合必须互斥）")

        if expect:
            if suite == "all":
                names = [n for n, _, _ in per_suite]
                dup = sorted({n for n in names if names.count(n) > 1})
                if dup:
                    problems.append("重复的套件明细行：%s" % ", ".join(dup[:5]))
                registry = list(expect.get("suites") or [])
                missing = [n for n in registry if n not in names]
                extra = [n for n in names if n not in registry]
                if missing:
                    problems.append("未执行的登记套件 %d 个：%s" % (len(missing), ", ".join(missing[:5])))
                if extra:
                    problems.append("未登记的套件明细 %d 个：%s" % (len(extra), ", ".join(extra[:5])))
            floors = {} if expect_fail else (expect.get("per_suite_min_pass") or {})
            low = [(n, p, floors[n]) for n, p, _ in per_suite if n in floors and p < floors[n]]
            if low:
                problems.append(
                    "套件通过数低于封印下限：%s" % "; ".join("%s %d<%d" % t for t in low[:5])
                )
            unknown = [] if expect_fail else [n for n, _, _ in per_suite if n not in floors]
            if unknown:
                problems.append("套件缺少登记下限：%s" % ", ".join(unknown[:5]))
            # 明细之和 == SUMMARY（pass 侧与 fail 侧都要核）
            if per_suite and sum(p for _, p, _ in per_suite) != sum_pass:
                problems.append(
                    "各套件 pass 之和 %d 与 SUMMARY pass=%d 不一致"
                    % (sum(p for _, p, _ in per_suite), sum_pass)
                )
            if per_suite and sum(f for _, _, f in per_suite) != sum_fail:
                problems.append(
                    "各套件 fail 之和 %d 与 SUMMARY fail=%d 不一致"
                    % (sum(f for _, _, f in per_suite), sum_fail)
                )
            if suite == "all" and not per_suite:
                problems.append("all 模式没有任何套件明细（无法核验覆盖与下限）")
        elif suite == "all":
            problems.append("all 模式缺少 gate_expectations.json（无法核验覆盖与下限）")

    # 8) 全局下限
    if expect:
        if suite == "gov" and exec_asserts is not None:
            floor = (expect.get("governance") or {}).get("min_execasserts")
            if floor is not None and exec_asserts < floor:
                problems.append("gov EXECASSERTS=%d 低于封印下限 %d" % (exec_asserts, floor))
        if suite == "all" and not expect_fail:
            floor = expect.get("all_min_pass")
            if floor is not None and sum_pass < floor:
                problems.append("汇总通过数 %d 低于封印下限 %d" % (sum_pass, floor))

    stats = {"pass": sum_pass, "fail": sum_fail, "exec_asserts": exec_asserts,
             "fail_lines": len(fail_lines), "summaries": len(summaries), "exit": exit_code,
             "blocks": len(per_suite)}
    return problems, stats


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--log", required=True)
    ap.add_argument("--suite", required=True)
    ap.add_argument("--exit", dest="exit_code", type=int, required=True)
    ap.add_argument("--expect", default=None)
    ap.add_argument("--expect-fail", action="store_true",
                    help="该套件必须判红（故意失败探针 / canary）")
    args = ap.parse_args(argv)

    if not os.path.exists(args.log):
        print("[gate-check] FAIL(2) 日志不存在：%s" % args.log)
        return 2
    try:
        expect = load_expect(args.expect)
    except Exception as exc:                      # noqa: BLE001 - 配置坏了也要判红
        print("[gate-check] FAIL(2) 无法读取 expectations：%s" % exc)
        return 2

    problems, stats = check(args.log, args.suite, args.exit_code, expect, args.expect_fail)

    if args.expect_fail:
        # 反向判据：探针必须**按预定方式**红。
        # 20th（codex 独立审查 R18V-01）：原来只要「有任何 problem」就算自检通过，
        # 于是 Godot 段错误（无 SUMMARY）也被当成「判据有效」——崩溃不能证明判据能识别
        # 断言失败。必须同时满足：恰好一条 SUMMARY、SUMMARY fail>0、原始日志有 FAIL 行、
        # 引擎退出码非 0。缺任何一条 → 自检失败（而不是放行后续套件）。
        # 23rd R3（复审 F1）：结构性问题必须仍然致命。
        # 旧实现只要「有失败证据」就返回 0，于是前插一条格式错误的 SUMMARY（例如 fail=01、
        # 行尾空格）会把本该判红的自检变成绿——那等于把 canary 变成放行通道。
        ok_red = (not problems and stats.get("summaries") == 1 and stats.get("fail_lines", 0) > 0
                  and int(stats.get("fail", 0)) > 0 and stats.get("exit") not in (0, None))
        if ok_red:
            print("[gate-check] OK %s 按预期判红（原始 FAIL 行 %d / SUMMARY fail=%d / 退出码=%s）"
                  % (args.suite, stats["fail_lines"], stats["fail"], stats["exit"]))
            return 0
        print("[gate-check] FAIL 探针 %s 没有拿到「断言失败」的证据——判据不可信" % args.suite)
        for p in (problems or ["（日志全绿）"]):
            print("  ! %s" % p)
        return 1

    if problems:
        print("[gate-check] FAIL %s" % args.suite)
        for p in problems:
            print("  ! %s" % p)
        return 1

    extra = ""
    if stats.get("exec_asserts") is not None:
        extra = " exec_asserts=%d" % stats["exec_asserts"]
    print("[gate-check] OK %s pass=%d fail=0%s" % (args.suite, stats["pass"], extra))
    return 0


if __name__ == "__main__":
    sys.exit(main())
