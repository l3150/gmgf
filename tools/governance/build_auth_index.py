"""G-021-E：生成「仓内授权来源索引」。

目的：让审查者**仅凭正式仓**就能定位关键批准依据，并且看得见哪些依据**不在仓内**。

设计原则（EL-012 §三 G-021-E）：
1. 只索引仓内**已经存在**的文件，逐条抄录其自述状态，不推断、不改写、不补写审批事实；
2. 授权文档里提到但仓内不存在的引用（例如 `report/EL-010-*`），照样登记，
   但标 `present_in_repo: false` —— 缺口要可见，不能靠省略掩盖；
3. 不解析主观结论，只抓可机读的头部字段（状态/日期/依据）；
4. 幂等：同样的输入产出同样的字节（排序稳定、无时间戳）。

用法：
    py -3.12 -B tools/governance/build_auth_index.py            # 写 docs/evidence/guard/authorization-index.json
    py -3.12 -B tools/governance/build_auth_index.py --check     # 只比对，不写；有差异返回 1
"""
import hashlib
import io
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
AUTH_DIR = os.path.join("docs", "evidence", "guard", "authorizations")
GUARD_DIR = os.path.join("docs", "evidence", "guard")
OUT_REL = os.path.join("docs", "evidence", "guard", "authorization-index.json")
SCHEMA = "gmgf/authorization-index/1"

# `**状态：** \`AUTHORIZED — 实施中（未完成）\`` / `**状态：** REGISTERED`
RE_STATUS = re.compile(r"\*\*状态：\*\*\s*`?([^`\n]+?)`?(?:\s|$)")
RE_STATUS_LOOSE = re.compile(r"状态[：:]\s*`?([^`\n。]{2,60})")
RE_DATE = re.compile(r"\*\*(?:授权日|登记日|日期)：\*\*\s*(\d{4}-\d{2}-\d{2})")
RE_OWNER = re.compile(r"\*\*(?:授权人|签发)：\*\*\s*([^\n]+)")
# 仓外引用：report/EL-xxx、docs 之外的相对路径
RE_REF = re.compile(r"`?((?:report|_research)/[A-Za-z0-9._/\-]+\.(?:md|json))`?")


def _blob(path):
    """读原始字节并按 LF 归一。

    Windows 默认 core.autocrlf=true 会把仓内 LF 文件检出成 CRLF；索引若记原始字节，
    `--check` 在 Windows 上就恒报 DRIFT（复审 8th M-03）。归一化口径与
    check_guard.sha256_file 一致，bytes 也按归一口径记，否则同一文件两种字节数。
    """
    with open(path, "rb") as fh:
        return fh.read().replace(b"\r\n", b"\n")


def _sha256(path):
    return hashlib.sha256(_blob(path)).hexdigest()


def _size(path):
    return len(_blob(path))


def _read(path):
    with io.open(path, "r", encoding="utf-8", errors="replace") as fh:
        return fh.read()


def _kind(name):
    low = name.lower()
    for key, val in (("errata", "errata"), ("amendment", "amendment"), ("ratification", "ratification"),
                     ("registration", "registration"), ("auth", "authorization")):
        if key in low:
            return val
    return "other"


def _subject(name):
    """从文件名取主题（去掉日期与类型后缀），只做字符串切分，不猜测语义。"""
    base = os.path.basename(name).rsplit(".", 1)[0]
    base = re.sub(r"^\d{4}-\d{2}-\d{2}-", "", base)
    m_err = re.search(r"(ERRATUM)-(\d+)", base)
    if m_err:
        return base.split(m_err.group(1))[0].rstrip("-") + "-ERRATUM-" + m_err.group(2)
    for suf in ("-ERRATUM", "-SUPPLEMENT", "-REGISTRATION", "-AUTH", "-FIX"):
        if suf in base:
            head, _, tail = base.partition(suf)
            return (head + ("-" + suf.strip("-") if suf.strip("-") in ("ERRATUM",) else "")).strip("-")
    return base


def _entry_json(path, rel_path):
    """JSON 授权：只取已存在的机器字段，不自造状态。"""
    doc = json.loads(_read(path))
    frozen = str(doc.get("frozen_at") or "")
    return {
        "id": os.path.basename(rel_path).rsplit(".", 1)[0],
        "kind": "feature-freeze",
        "subject": str(doc.get("feature") or ""),
        "date": frozen[:10],
        "status_excerpt": "FROZEN（frozen_by=%s）" % (doc.get("frozen_by") or "-"),
        "status_source": "json-frozen-fields",
        "status_truncated": False,
        "signed_by": str(doc.get("frozen_by") or ""),
        "path": rel_path.replace("\\", "/"),
        "bytes": _size(path),
        "sha256": _sha256(path),
        "base_commit": str(doc.get("base_commit") or ""),
        "spec_digest": str(doc.get("spec_digest") or ""),
        "allowed_paths_count": len(doc.get("allowed_paths") or []),
        "external_refs": [],
        "external_refs_missing": [],
    }


def _entry(rel_path):
    path = os.path.join(ROOT, rel_path)
    if rel_path.lower().endswith(".json"):
        return _entry_json(path, rel_path)
    text = _read(path)
    _strict = True
    m_status = RE_STATUS.search(text)
    if m_status is None:
        _strict = False
        loose = RE_STATUS_LOOSE.search(text)
        # 松匹配只用来兜底：必须像状态（含英文大写串），避免把正文里
        # 「状态：见下表」之类的引用误当状态抄进索引。上限 160 字符只防整段误抓，
        # 真被截断时用 status_truncated 显式标出，不假装是逐字原文。
        if loose and re.search(r"[A-Z]{3,}", loose.group(1)) and len(loose.group(1)) <= 160:
            m_status = loose
    m_date = RE_DATE.search(text)
    m_owner = RE_OWNER.search(text)
    refs = []
    for ref in sorted(set(RE_REF.findall(text))):
        refs.append({"ref": ref, "present_in_repo": os.path.exists(os.path.join(ROOT, ref))})
    return {
        "id": os.path.basename(rel_path).rsplit(".", 1)[0],
        "kind": _kind(rel_path),
        "subject": _subject(rel_path),
        "date": (m_date.group(1) if m_date else
                 (re.match(r"(\d{4}-\d{2}-\d{2})", os.path.basename(rel_path)) or [None, ""])[1]),
        "status_excerpt": (m_status.group(1).strip()[:160] if m_status else ""),
        "status_source": (("markdown-" + ("strict" if _strict else "loose")) if m_status else ""),
        "status_truncated": bool(m_status and len(m_status.group(1).strip()) > 160),
        "signed_by": (m_owner.group(1).strip() if m_owner else ""),
        "path": rel_path.replace("\\", "/"),
        "bytes": _size(path),
        "sha256": _sha256(path),
        "external_refs": refs,
        "external_refs_missing": [r["ref"] for r in refs if not r["present_in_repo"]],
    }


def build():
    entries = []
    if os.path.isdir(os.path.join(ROOT, AUTH_DIR)):
        for name in sorted(os.listdir(os.path.join(ROOT, AUTH_DIR))):
            if name.endswith(".md"):
                entries.append(_entry(os.path.join(AUTH_DIR, name)))
    # 各 Feature 的授权 JSON 也登记（它们是「谁能改哪些路径」的直接依据）
    if os.path.isdir(os.path.join(ROOT, GUARD_DIR)):
        for name in sorted(os.listdir(os.path.join(ROOT, GUARD_DIR))):
            if name.endswith("-auth.json"):
                entries.append(_entry(os.path.join(GUARD_DIR, name)))
    entries.sort(key=lambda e: (e["date"], e["path"]))
    missing = sorted({r for e in entries for r in e["external_refs_missing"]})
    return {
        "schema": SCHEMA,
        "generated_by": "tools/governance/build_auth_index.py",
        "note": ("本索引只登记仓内既有文件与其自述状态；不推断、不补写任何审批事实。"
                 "external_refs_missing 列出被授权文档引用、但仓内不存在的依据，供审查者追讨缺口。"),
        "count": len(entries),
        "external_missing_count": len(missing),
        "external_missing": missing,
        "entries": entries,
    }


def main(argv):
    doc = build()
    text = json.dumps(doc, ensure_ascii=False, indent=2, sort_keys=False) + "\n"
    out = os.path.join(ROOT, OUT_REL)
    check = "--check" in argv
    if check:
        cur = _read(out) if os.path.exists(out) else ""
        same = cur == text
        print("AUTH-INDEX %s entries=%d external_missing=%d"
              % ("UP-TO-DATE" if same else "DRIFT", doc["count"], len(doc["external_missing"])))
        return 0 if same else 1
    # 复审 9th N-11：Windows 上 core.autocrlf=true 时检出的是 CRLF，这里写 LF 会让
    # `git status` 常驻一条 M（而 `git diff` 为空），让「UP-TO-DATE」与「工作区脏」并存。
    # 按仓库的检出风格写，--check 仍然比归一后的内容，两边都稳。
    _nl = "\n"
    try:
        _r = subprocess.run(["git", "-C", ROOT, "config", "--get", "core.autocrlf"],
                            capture_output=True, text=True)
        if (_r.stdout or "").strip().lower() == "true":
            _nl = "\r\n"
    except Exception:
        pass
    with io.open(out, "w", encoding="utf-8", newline=_nl) as fh:
        fh.write(text)
    print("AUTH-INDEX WROTE %s entries=%d external_missing=%d bytes=%d"
          % (OUT_REL.replace("\\", "/"), doc["count"], len(doc["external_missing"]), len(text.encode("utf-8"))))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
