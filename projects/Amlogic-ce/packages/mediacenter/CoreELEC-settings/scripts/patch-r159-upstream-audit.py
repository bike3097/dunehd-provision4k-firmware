#!/usr/bin/env python3
r"""[R159] 上游 CoreELEC-settings 源码审计修复（构建期 post_patch 调用）。

用法: patch-r159-upstream-audit.py <src_dir>

修复：
1) dbus_bluez.py::RequestPasskey 与 dbus_obex.py::AuthorizePush 使用了
   `reply[0]` 但函数签名缺少 `ravel.method(result_keyword='reply')` 注入的
   `reply` 参数（同文件 RequestPinCode/RequestInput 均有该参数），触发时
   会导致 NameError/TypeError，影响蓝牙 passkey 配对与 OBEX 文件授权。
2) oe.py / connman.py / system.py 中多处非 raw 字符串含 `\[`、`\W`、`\.`、
   `\d`，Python 3.12+ 产生 SyntaxWarning，未来版本将升级为语法错误。

幂等：已修复文件再次执行不会重复改动；修复后用 compile() 验证语法。
"""

import sys
import warnings
from pathlib import Path

FIXES = {
    "resources/lib/dbus_bluez.py": [
        (
            "def RequestPasskey(self, device):\n",
            "def RequestPasskey(self, device, reply):  # R159: ravel reply 参数\n",
        ),
    ],
    "resources/lib/dbus_obex.py": [
        (
            "def AuthorizePush(self, transfer):\n",
            "def AuthorizePush(self, transfer, reply):  # R159: ravel reply 参数\n",
        ),
    ],
    "oe.py": [
        (
            "regex = '\\[TITLE\\](.*?)\\[\\/TITLE\\]'",
            "regex = r'\\[TITLE\\](.*?)\\[\\/TITLE\\]'",
        ),
        (
            "txt = re.findall('.{1,60}(?:\\W|$)', text)",
            "txt = re.findall(r'.{1,60}(?:\\W|$)', text)",
        ),
    ],
    "resources/lib/modules/connman.py": [
        (
            "'validate': '^([a-zA-Z0-9](?:[a-zA-Z0-9-\\.]*[a-zA-Z0-9]))$'",
            "'validate': r'^([a-zA-Z0-9](?:[a-zA-Z0-9-\\.]*[a-zA-Z0-9]))$'",
        ),
        (
            "'validate': '^([a-zA-Z0-9](?:[a-zA-Z0-9-\\.]*[a-zA-Z0-9]))$|^$'",
            "'validate': r'^([a-zA-Z0-9](?:[a-zA-Z0-9-\\.]*[a-zA-Z0-9]))$|^$'",
        ),
    ],
    "resources/lib/modules/system.py": [
        (
            "'validate': '^([a-zA-Z0-9](?:[a-zA-Z0-9-\\.]*[a-zA-Z0-9]))$'",
            "'validate': r'^([a-zA-Z0-9](?:[a-zA-Z0-9-\\.]*[a-zA-Z0-9]))$'",
        ),
        (
            "match = re.match('.*(?P<time_stamp>\\d{14}).*\\.tar', restore_file_path)",
            "match = re.match(r'.*(?P<time_stamp>\\d{14}).*\\.tar', restore_file_path)",
        ),
    ],
}


def patch_file(path, replacements):
    if not path.is_file():
        print("[R159][WARN] 文件不存在: %s" % path, file=sys.stderr)
        return False
    original = path.read_text(encoding="utf-8")
    text = original
    for old, new in replacements:
        if old in text:
            text = text.replace(old, new)
    changed = text != original
    if changed:
        path.write_text(text, encoding="utf-8")

    # 验证语法，并要求没有残留 SyntaxWarning（针对上述文件）
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always", SyntaxWarning)
        try:
            compile(text, str(path), "exec")
        except SyntaxError as exc:
            print("[R159][WARN] 语法错误 %s: %s" % (path, exc), file=sys.stderr)
            return False
    syntax_warnings = [w for w in caught if issubclass(w.category, SyntaxWarning)]
    if syntax_warnings:
        print(
            "[R159][WARN] %s 仍有 SyntaxWarning: %s" % (path.name, syntax_warnings[0].message),
            file=sys.stderr,
        )
        return False
    print("[R159] %s: %s" % (path.name, "已修复" if changed else "无需修改/已修复"))
    return True


def main():
    if len(sys.argv) != 2:
        print("usage: patch-r159-upstream-audit.py <src_dir>", file=sys.stderr)
        return 2
    src = Path(sys.argv[1])
    if not src.is_dir():
        print("[R159][WARN] src 目录不存在: %s" % src, file=sys.stderr)
        return 1
    ok = True
    for rel, replacements in FIXES.items():
        ok = patch_file(src / rel, replacements) and ok
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
