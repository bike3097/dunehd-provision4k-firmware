"""
[R32+] DuneHD 增强菜单操作日志 (dune_menu_log)
================================================================
目的：后期用户遇到问题时，可直接提供一份结构化日志供排查。

落盘路径（kodi.log 同目录下的 log 子目录）：
  /storage/.kodi/temp/log/dune-control.log
  kodi.log 位于 /storage/.kodi/temp/kodi.log。
  可用环境变量 DUNE_MENU_LOG_DIR 覆盖（便于离线 / mock 测试）。

设计要点：
  1. 双写：落盘 + 同步到 Kodi 标准日志（xbmc.log，带 [dune-control] 前缀）。
  2. 自动轮转：单文件超过 256KB 轮转为 .1/.2/.3，避免占满磁盘。
  3. 绝不抛异常：日志失败不能影响菜单主流程。
  4. 结构化：时间 + 级别 + 事件 + 详情。
  5. 线程安全：RLock 保护落盘。

兼容性：Kodi 21 / xbmc.python 3.0.0 (Python 3.11)。
"""

import os
import threading
import time

import xbmc

_DIR_ENV = "DUNE_MENU_LOG_DIR"
_DEFAULT_DIR = "/storage/.kodi/temp/log"
_LOG_NAME = "dune-control.log"
_MAX_BYTES = 256 * 1024
_KEEP = 3
_LOCK = threading.RLock()

_LEVELS = {"D": "DEBUG", "I": "INFO ", "W": "WARN ", "E": "ERROR"}
_XBMC_LEVEL: dict = {}


def _xbmc_level(code):
    if not _XBMC_LEVEL:
        _XBMC_LEVEL.update(
            {
                "D": getattr(xbmc, "LOGDEBUG", 0),
                "I": getattr(xbmc, "LOGINFO", 1),
                "W": getattr(xbmc, "LOGWARNING", 2),
                "E": getattr(xbmc, "LOGERROR", 3),
            }
        )
    return _XBMC_LEVEL.get(code, 1)


def log_dir():
    """返回日志目录（可被环境变量覆盖，便于测试）。"""
    return os.environ.get(_DIR_ENV) or _DEFAULT_DIR


def log_path():
    return os.path.join(log_dir(), _LOG_NAME)


def _ensure_dir():
    try:
        os.makedirs(log_dir(), exist_ok=True)
        return True
    except Exception:  # noqa: BLE001
        return False


def _rotate():
    """单文件超过阈值时轮转，保留最近 _KEEP 份。"""
    path = log_path()
    try:
        if not os.path.isfile(path) or os.path.getsize(path) < _MAX_BYTES:
            return
        # [R57 审计] 原实现在循环后多一次 remove(path.3)，恰好删掉循环内刚从
        # .2 移入的 .3，导致第 3 份备份恒丢失（稳态只剩 .1/.2）。循环内已按
        # i=2→1 顺序 remove(dst=旧.3) 再 rename(.2→.3)，最老份已正确淘汰，
        # 循环外无需再次删除。
        for i in range(_KEEP - 1, 0, -1):
            src = f"{path}.{i}"
            dst = f"{path}.{i + 1}"
            if os.path.isfile(src):
                try:
                    os.remove(dst)
                except Exception:  # noqa: BLE001
                    pass
                os.rename(src, dst)
        os.rename(path, f"{path}.1")
    except Exception:  # noqa: BLE001
        pass


def write(code, event, detail=""):
    """写一条日志：先 xbmc.log，再落盘。任何失败都静默。"""
    try:
        detail = str(detail).replace("\r", " ").replace("\n", " ")
        xbmc.log(f"[dune-control][{event}] {detail}", _xbmc_level(code))
    except Exception:  # noqa: BLE001
        pass
    try:
        detail = str(detail).replace("\r", " ").replace("\n", " ")
        ts = time.strftime("%Y-%m-%d %H:%M:%S")
        line = "{} [{}] [{}] {}\n".format(ts, _LEVELS.get(code, "INFO "), event, detail)
        with _LOCK:
            if not _ensure_dir():
                return
            _rotate()
            with open(log_path(), "a", encoding="utf-8") as fh:
                fh.write(line)
    except Exception:  # noqa: BLE001
        pass


def debug(event, detail=""):
    write("D", event, detail)


def info(event, detail=""):
    write("I", event, detail)


def warn(event, detail=""):
    write("W", event, detail)


def error(event, detail=""):
    write("E", event, detail)


def banner(version, extra=""):
    """会话启动横幅：记录版本 / 日志路径，方便定位。"""
    info("SESSION", "=" * 58)
    info("SESSION", "DuneHD Enhancements menu start")
    info("SESSION", f"plugin version : {version}")
    info("SESSION", "local time     : {}".format(time.strftime("%Y-%m-%d %H:%M:%S %Z")))
    info("SESSION", f"log file       : {log_path()}")
    if extra:
        info("SESSION", f"extra          : {extra}")
    info("SESSION", "=" * 58)


def snapshot(n=800):
    """返回最近 n 行日志文本（供诊断 / 查看窗口使用）。"""
    try:
        with open(log_path(), "r", encoding="utf-8") as fh:
            lines = fh.readlines()
        return "".join(lines[-n:]) if lines else "(日志为空)"
    except Exception as exc:  # noqa: BLE001
        return f"(读取日志失败: {exc})"
