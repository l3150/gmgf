#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Feature 状态机（本地实现，遵循 yaya-loop 三文件 schema）。

用法：
  python tools/feature_status.py next                 # 打印下一个可执行 Feature
  python tools/feature_status.py start F019           # pending -> in_progress
  python tools/feature_status.py await F019 --all 2250 --compat 10 --note "..."
  python tools/feature_status.py accept F019 --by hermes --note "..."   # -> done
  python tools/feature_status.py reject F019 --reason "..."
  python tools/feature_status.py show F019
  python tools/feature_status.py audit                # 校验三文件一致性
"""
import json, os, sys, io, datetime, argparse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOCS = os.path.join(ROOT, "docs")
IDX = os.path.join(DOCS, "feature-list.json")
REV = os.path.join(DOCS, "feature-list-revisions.json")
FEAT = os.path.join(DOCS, "features")
PROG = os.path.join(DOCS, "progress.md")
BASE = os.path.join(DOCS, "evidence", "feature-baseline.json")


def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def load(path, default=None):
    if not os.path.exists(path):
        return default
    with io.open(path, encoding="utf-8") as f:
        return json.load(f)


def save(path, data):
    tmp = path + ".tmp"
    with io.open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")
    os.replace(tmp, path)


def idx():
    d = load(IDX)
    if d is None:
        sys.exit("缺 docs/feature-list.json，先跑生成脚本")
    return d


def find(d, fid):
    for f in d["features"]:
        if f["id"] == fid:
            return f
    sys.exit(f"没有 {fid}")


def detail(fid):
    return load(os.path.join(FEAT, fid + ".json"))


def append_progress(text):
    with io.open(PROG, "a", encoding="utf-8") as f:
        f.write(text)


def eligible(d):
    done = {f["id"] for f in d["features"] if f["status"] in ("done", "obsolete_done")}
    for f in d["features"]:
        if f["status"] == "pending" and all(x in done for x in f["depends_on"]):
            return f
    return None


def cmd_next(d):
    wip = [f for f in d["features"] if f["status"] == "in_progress" and not f.get("awaiting_review")]
    if wip:
        print(wip[0]["id"])
        return
    f = eligible(d)
    print(f["id"] if f else "NONE")


def cmd_start(d, fid):
    f = find(d, fid)
    if f["status"] not in ("pending", "blocked"):
        sys.exit(f"{fid} 状态是 {f['status']}，不能开始")
    done = {x["id"] for x in d["features"] if x["status"] == "done"}
    miss = [x for x in f["depends_on"] if x not in done]
    if miss:
        sys.exit(f"{fid} 依赖未完成：{miss}")
    f["status"] = "in_progress"
    f.pop("awaiting_review", None)
    save(IDX, d)
    append_progress(f"\n### {now()} - {fid} 开始\n\n当前工作：\n\n{fid} - {f['title']}\n")


def cmd_await(d, fid, args):
    f = find(d, fid)
    if f["status"] != "in_progress":
        sys.exit(f"{fid} 不是 in_progress")
    f["awaiting_review"] = True
    f["gate"] = {"all": args.all, "compat": args.compat, "note": args.note, "at": now()}
    save(IDX, d)
    d2 = detail(fid) or {}
    d2["notes"] = (d2.get("notes") or "").strip()
    rec = f"门禁证据 {now()}：all={args.all} compat={args.compat}；{args.note or '待独立复核'}"
    d2["notes"] = (d2["notes"] + "\n" + rec).strip()
    save(os.path.join(FEAT, fid + ".json"), d2)
    append_progress(f"\n### {now()} - {fid} 实现完成，等待独立复核\n\n{rec}\n")


def cmd_accept(d, fid, args):
    f = find(d, fid)
    if f["status"] != "in_progress":
        sys.exit(f"{fid} 不是 in_progress")
    f["status"] = "done"
    f.pop("awaiting_review", None)
    f["completed_at"] = now()
    save(IDX, d)
    d2 = detail(fid) or {}
    d2["notes"] = ((d2.get("notes") or "").strip() + f"\n验收 {now()} by {args.by}：{args.note or ''}").strip()
    save(os.path.join(FEAT, fid + ".json"), d2)
    append_progress(f"\n### {now()} - {fid} 验收通过（{args.by}）\n\n{args.note or ''}\n")
    if args.all:
        save(BASE, {"all": args.all, "compat": args.compat or 10, "at": now(), "feature": fid})


def cmd_reject(d, fid, args):
    f = find(d, fid)
    if f["status"] != "in_progress":
        sys.exit(f"{fid} 不是 in_progress")
    f["status"] = "pending"
    f.pop("awaiting_review", None)
    f.pop("gate", None)
    save(IDX, d)
    append_progress(f"\n### {now()} - {fid} 打回复核\n\n原因：{args.reason}\n")


def cmd_show(d, fid):
    f = find(d, fid)
    print(json.dumps({**f, "detail": detail(fid)}, ensure_ascii=False, indent=2))


def cmd_audit(d):
    problems = []
    ids = [f["id"] for f in d["features"]]
    if len(ids) != len(set(ids)):
        problems.append("索引里有重复 id")
    if d["meta"]["total_features"] != len(ids):
        problems.append(f"total_features={d['meta']['total_features']} 与实际 {len(ids)} 不符")
    for f in d["features"]:
        p = os.path.join(FEAT, f["id"] + ".json")
        if not os.path.exists(p):
            problems.append(f"{f['id']} 缺详情文件")
            continue
        dd = load(p) or {}
        if dd.get("id") != f["id"]:
            problems.append(f"{f['id']} 详情 id 不匹配")
        if not dd.get("acceptance_criteria"):
            problems.append(f"{f['id']} 无验收标准")
        for dep in f["depends_on"]:
            if dep not in ids:
                problems.append(f"{f['id']} 依赖不存在的 {dep}")
    known = set(ids)
    for f in d["features"]:
        if f["status"] == "done" and not f["completed_at"]:
            problems.append(f"{f['id']} done 但无 completed_at")
    for f in d["features"]:
        if f.get("awaiting_review") and f["status"] != "in_progress":
            problems.append(f"{f['id']} awaiting_review 但状态是 {f['status']}")
    print("\n".join(problems) if problems else f"AUDIT OK ({len(ids)} features)")
    return 1 if problems else 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd")
    ap.add_argument("fid", nargs="?")
    ap.add_argument("--all", type=int)
    ap.add_argument("--compat", type=int)
    ap.add_argument("--note")
    ap.add_argument("--by", default="hermes")
    ap.add_argument("--reason")
    a = ap.parse_args()
    d = idx()
    if a.cmd == "next":
        cmd_next(d)
    elif a.cmd == "start":
        cmd_start(d, a.fid)
    elif a.cmd == "await":
        cmd_await(d, a.fid, a)
    elif a.cmd == "accept":
        cmd_accept(d, a.fid, a)
    elif a.cmd == "reject":
        cmd_reject(d, a.fid, a)
    elif a.cmd == "show":
        cmd_show(d, a.fid)
    elif a.cmd == "audit":
        sys.exit(cmd_audit(d))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
