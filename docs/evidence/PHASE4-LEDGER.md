| 包 | codex 退出 | 门禁 | SUMMARY(suite) | SUMMARY(all) | 时间 |
|---|---|---|---|---|---|
| P4-01 | 0 | exit=0 | SUMMARY suite=hfsm pass=99 fail=0 skip=0 | SUMMARY suite=all pass=969 fail=0 skip=0 | 2026-12-02 12:48:06 |
| P4-02 | 0 | exit=1 | SUMMARY suite=parallel pass=118 fail=0 skip=0 | 无 | 2026-12-02 12:55:54 |
| P4-01 | 0 | exit=0 | SUMMARY suite=hfsm pass=99 fail=0 skip=0 | SUMMARY suite=all pass=969 fail=0 skip=0 | 2026-12-02 12:47 |
| P4-02 | 0 | 红→复跑绿 | SUMMARY suite=parallel pass=118 fail=0 skip=0 | 首次红：`all` 无 SUMMARY 直接 exit=1（崩在并行夹具 `OS.execute` 子进程检查前）；Hermes 复跑 `all` 4 次全绿 1087/0，与 P4-02 无关的并发瞬时失败 | 2026-12-02 12:55 |
