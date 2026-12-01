extends RefCounted


## 仅由 failcheck 入口运行，用实际值不符的断言验证失败退出码。
static func run(record: Callable) -> void:
	var observed: int = "GMGF".length()
	record.call(observed == 5, "故意失败：字符串 GMGF 的长度=%d，期望=5" % observed)
