"""
[Aurora4Pro] Dune HD 统一日志模块 (dune_logger)
================================================================
目的：后期用户遇到问题时，能直接提供一份结构化日志供我们排查。

设计要点：
  1. 双写：落盘到插件数据目录 + 同步到 Kodi 标准日志(xbmc.log)。
  2. 落盘路径固定且用户可达：
       /storage/.kodi/userdata/addon_data/script.dune-settings/dune-settings.log
     可用环境变量 DUNE_LOG_DIR 覆盖（便于离线 / mock 测试）。
  3. 自动轮转：单文件超过 256KB 轮转为 .1/.2/.3，避免占满磁盘。
  4. 绝不抛异常：日志失败不能影响插件主流程。
  5. 结构化：时间 + 级别 + 模块标签 + 消息；异常带完整堆栈。

兼容性：Kodi 21 / xbmc.python 3.0.0 (Python 3.11)。
"""

import os
import threading
import time
import traceback

import xbmc

_DIR_ENV = 'DUNE_LOG_DIR'
_DEFAULT_DIR = '/storage/.kodi/userdata/addon_data/script.dune-settings'
_LOG_NAME = 'dune-settings.log'
_MAX_BYTES = 256 * 1024
_KEEP = 3
_LOCK = threading.RLock()

_LEVELS = {'D': 'DEBUG', 'I': 'INFO ', 'W': 'WARN ', 'E': 'ERROR'}
_XBMC_LEVEL = {}


def _xbmc_level(code):
    if not _XBMC_LEVEL:
        _XBMC_LEVEL.update({
            'D': getattr(xbmc, 'LOGDEBUG', 0),
            'I': getattr(xbmc, 'LOGINFO', 1),
            'W': getattr(xbmc, 'LOGWARNING', 2),
            'E': getattr(xbmc, 'LOGERROR', 3),
        })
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
        for i in range(_KEEP - 1, 0, -1):
            src = '{}.{}'.format(path, i)
            dst = '{}.{}'.format(path, i + 1)
            if os.path.isfile(src):
                try:
                    os.remove(dst)
                except Exception:  # noqa: BLE001
                    pass
                os.rename(src, dst)
        try:
            os.remove('{}.{}'.format(path, _KEEP))
        except Exception:  # noqa: BLE001
            pass
        os.rename(path, '{}.1'.format(path))
    except Exception:  # noqa: BLE001
        pass


def write(code, tag, msg):
    """写一条日志：先 Kodi 日志，再落盘。任何失败都静默。"""
    try:
        xbmc.log('[dune-settings][{}] {}'.format(tag, msg), _xbmc_level(code))
    except Exception:  # noqa: BLE001
        pass
    try:
        ts = time.strftime('%Y-%m-%d %H:%M:%S')
        line = '{} [{}] [{}] {}\n'.format(ts, _LEVELS.get(code, 'INFO '), tag, msg)
        with _LOCK:
            if not _ensure_dir():
                return
            _rotate()
            with open(log_path(), 'a', encoding='utf-8') as fh:
                fh.write(line)
    except Exception:  # noqa: BLE001
        pass


def debug(tag, msg):
    write('D', tag, msg)


def info(tag, msg):
    write('I', tag, msg)


def warn(tag, msg):
    write('W', tag, msg)


def error(tag, msg):
    write('E', tag, msg)


def exception(tag, msg):
    """记录错误 + 完整堆栈。"""
    write('E', tag, '{} | TRACEBACK:\n{}'.format(msg, traceback.format_exc()))


def snapshot(n=800):
    """返回最近 n 行日志文本（供诊断报告 / 查看窗口使用）。"""
    try:
        with open(log_path(), 'r', encoding='utf-8') as fh:
            lines = fh.readlines()
        return ''.join(lines[-n:]) if lines else '(日志为空)'
    except Exception as exc:  # noqa: BLE001
        return '(读取日志失败: {})'.format(exc)


def banner(version, extra=''):
    """会话启动横幅：记录关键环境，方便定位版本 / 内核问题。"""
    info('SESSION', '=' * 60)
    info('SESSION', 'Dune HD settings session start')
    info('SESSION', 'plugin version : {}'.format(version))
    info('SESSION', 'local time     : {}'.format(time.strftime('%Y-%m-%d %H:%M:%S %Z')))
    if extra:
        info('SESSION', 'extra          : {}'.format(extra))
    info('SESSION', '=' * 60)
