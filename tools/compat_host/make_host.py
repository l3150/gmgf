"""把实际 addon 和独立宿主夹具复制到系统临时目录。"""

import argparse
import base64
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


TOOL_DIR = Path(__file__).resolve().parent
REPO = TOOL_DIR.parents[1]
RUNNER = Path("tests/compatibility/compat_runner.gd")


def make_host():
    temp_root = Path(tempfile.gettempdir()).resolve()
    if temp_root == REPO or REPO in temp_root.parents:
        raise ValueError(f"临时目录落在仓库内：{temp_root}")

    addon = REPO / "addons" / "gmgf"
    files = sorted(path.relative_to(addon).as_posix() for path in addon.rglob("*") if path.is_file())
    if not files:
        raise ValueError(f"没有可复制的 addon 文件：{addon}")

    host = Path(tempfile.mkdtemp(prefix="gmgf-compat-", dir=temp_root))
    for template in (TOOL_DIR / "template").glob("*.in"):
        shutil.copyfile(template, host / template.stem)
    shutil.copytree(addon, host / "addons" / "gmgf")
    (host / RUNNER.parent).mkdir(parents=True)
    shutil.copyfile(REPO / RUNNER, host / RUNNER)
    (host / "addon-files.json").write_text(json.dumps(files, ensure_ascii=False), encoding="utf-8")
    return host


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", metavar="GODOT", help="生成后用指定 Godot 运行独立宿主测试")
    args = parser.parse_args()
    try:
        host = make_host()
        if args.run is None:
            print(host.as_posix())
            return 0
        command = [args.run, "--headless", "--path", host.as_posix(), "-s", f"res://{RUNNER.as_posix()}"]
        result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=90)
        print_result(f"{host.as_posix()}\n", result.stdout)
        return result.returncode
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        message = f"兼容宿主生成或执行失败：{error}\n"
        if args.run is None:
            print(message, end="", file=sys.stderr)
        else:
            print_result(message, getattr(error, "output", None) or b"")
        return 1


def print_result(message, output):
    # Windows 下 Godot 的同步进程接口按系统代码页解码，使用 ASCII 封装保留 UTF-8。
    encoded = base64.b64encode(message.encode("utf-8") + output).decode("ascii")
    print(f"COMPAT64 {encoded}")


if __name__ == "__main__":
    sys.exit(main())
