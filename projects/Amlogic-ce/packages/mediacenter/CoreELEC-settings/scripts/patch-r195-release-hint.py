#!/usr/bin/env python3
"""[R195] CoreELEC-settings service.py：发布说明只弹一次，展示后消费 boot.hint。

用法: patch-r195-release-hint.py <service.py路径>

背景（v5.1 真机日志包）：
  /storage/.config/boot.hint 在 OTA 后为 UPDATE，`service_thread.run()` 每次
  Kodi 启动都会调用 `openReleaseNotes()`，弹出 DialogTextViewer 抢焦点。
  `kodi-after` 只在 kodi-halt/poweroff/reboot 的 ExecStartPre 运行，普通
  `systemctl restart kodi` 或异常断电不会清 UPDATE，于是以后每次启动都重复弹窗。
  R192 真机也观察到 OSD 导航被该窗口占用焦点。

修法：在弹出发布说明前把 boot.hint 写回 OK，保证一次升级只展示一次。
幂等：已含 R195_RELEASE_HINT_CLEAR 标记则直接退出。
"""

import sys

MARKER = "R195_RELEASE_HINT_CLEAR"
OLD = """            elif self.oe.BOOT_HINT == 'UPDATE' and self.oe.HAS_RNOTES:
                threading.Thread(target=self.oe.openReleaseNotes).start()
"""
NEW = """            elif self.oe.BOOT_HINT == 'UPDATE' and self.oe.HAS_RNOTES:
                # R195_RELEASE_HINT_CLEAR: 发布说明展示后立即消费 boot.hint（写 OK），
                # 避免 systemctl restart kodi / 异常断电后每次启动重复弹 DialogTextViewer。
                try:
                    with open('/storage/.config/boot.hint', 'w', encoding='utf-8') as _hint:
                        _hint.write('OK' + chr(10))
                except OSError:
                    pass
                threading.Thread(target=self.oe.openReleaseNotes).start()
"""


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: patch-r195-release-hint.py <service.py>", file=sys.stderr)
        return 2
    path = sys.argv[1]
    try:
        with open(path, "r", encoding="utf-8") as fh:
            text = fh.read()
    except OSError as exc:
        print(f"[R195][WARN] cannot read {path}: {exc}", file=sys.stderr)
        return 0
    if MARKER in text:
        return 0
    if OLD not in text:
        print(f"[R195][WARN] service.py release-notes anchor not found in {path}", file=sys.stderr)
        return 0
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text.replace(OLD, NEW, 1))
    print(f"[R195] release-notes boot.hint consume patched in {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
