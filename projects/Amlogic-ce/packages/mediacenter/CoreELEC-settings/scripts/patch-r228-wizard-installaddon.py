#!/usr/bin/env python3
"""[R228] CoreELEC-settings 首次向导空 InstallAddon() 参数修复。

用法: patch-r228-wizard-installaddon.py <oeWindows.py 或 src 目录>

真机证据（beta82 kodi.log 18:42:08，全新直刷后首次向导结束）：
  installaddon called with invalid number of parameters (should be: 1, is 0)
根因：
  oeWindows.py 顶层 lang_new / lang_str 初始化为空，只有用户在向导中主动
  选择语言才会赋值；向导最后一步无条件执行 InstallAddon(<lang_new>) 和
  SetGUILanguage(<lang_str>)，未改语言（默认中文）时生成 InstallAddon() 0 参。
修法：
  仅当 lang_new 非空才调用 InstallAddon 并等待；仅当 lang_str 非空才执行
  SetGUILanguage。幂等：已含 R228_WIZARD_INSTALLADDON_FIX 标记则跳过。
"""

import sys
from pathlib import Path

MARK = "R228_WIZARD_INSTALLADDON_FIX"

OLD = """                if self.is_last_wizard == True:
                    xbmc.executebuiltin('UpdateAddonRepos')
                    langAddon = "InstallAddon(" + lang_new + ")"
                    xbmc.executebuiltin(langAddon)
                    self.oe.xbmcm.waitForAbort(0.5)
                    xbmc.executebuiltin('SendClick(10100,11)')
                    self.oe.write_setting('coreelec', 'wizard_completed', 'True')
                    self.visible = False
                    self.close()
                    xbmc.executebuiltin(lang_str)"""

NEW = """                if self.is_last_wizard == True:
                    xbmc.executebuiltin('UpdateAddonRepos')
                    # R228_WIZARD_INSTALLADDON_FIX: only invoke InstallAddon /
                    # SetGUILanguage when the user actually chose a new language.
                    # Keeping the default language leaves lang_new and lang_str
                    # empty; unconditional calls produced InstallAddon() with 0
                    # parameters and Kodi logged "invalid number of parameters".
                    if lang_new:
                        langAddon = "InstallAddon(" + lang_new + ")"
                        xbmc.executebuiltin(langAddon)
                        self.oe.xbmcm.waitForAbort(0.5)
                    xbmc.executebuiltin('SendClick(10100,11)')
                    self.oe.write_setting('coreelec', 'wizard_completed', 'True')
                    self.visible = False
                    self.close()
                    if lang_str:
                        xbmc.executebuiltin(lang_str)"""


def main():
    if len(sys.argv) != 2:
        print("usage: patch-r228-wizard-installaddon.py <oeWindows.py|src-dir>", file=sys.stderr)
        return 2
    target = Path(sys.argv[1])
    if target.is_dir():
        target = target / "resources/lib/oeWindows.py"
    if not target.is_file():
        print(f"R228: oeWindows.py not found: {target}", file=sys.stderr)
        return 1
    text = target.read_text(encoding="utf-8")
    if MARK in text:
        print("R228: wizard InstallAddon guard already applied")
        return 0
    if OLD not in text:
        print("R228: wizard InstallAddon block not found (upstream changed?)", file=sys.stderr)
        return 1
    target.write_text(text.replace(OLD, NEW, 1), encoding="utf-8")
    print("R228: wizard InstallAddon guard applied")
    return 0


if __name__ == "__main__":
    sys.exit(main())
