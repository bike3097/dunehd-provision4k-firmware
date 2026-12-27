"""dune-control 公共原子 JSON 状态存储（0700 目录 / 0600 文件）。

各功能模块只负责自己的数据校验与业务字段，统一的读取降级、目录创建、
临时文件写完 fsync 后 os.replace 的落盘逻辑集中在 StateStore，避免
emby_rules / emby_writeback / live_assistant / player_memory 各自复制一份。
"""

import json
import os
import tempfile

DEFAULT_SETTINGS_DIR = "/storage/.config/dune-settings"
DIR_MODE = 0o700
FILE_MODE = 0o600


def temp_dir():
    """返回系统临时目录（由运行环境 TMPDIR 决定，不在业务模块写死绝对路径）。"""
    return tempfile.gettempdir()


def temp_path(filename):
    """返回系统临时目录下的具名文件路径（锁文件/临时标记）。"""
    return os.path.join(temp_dir(), filename)


def default_path(
    filename,
    *,
    env_file="",
    env_dir="DUNE_SETTINGS_DIR",
    default_dir=DEFAULT_SETTINGS_DIR,
):
    """返回状态文件路径；支持整文件环境变量覆盖与设置目录环境变量覆盖。"""
    if env_file and os.environ.get(env_file):
        return os.environ[env_file]
    base = os.environ.get(env_dir) or default_dir
    return os.path.join(base, filename)


def load_json(path, default=None):
    """读取 JSON；文件缺失、不可读或内容非法时返回 default。"""
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return default


def save_json(path, payload, *, prefix, indent=None):
    """原子写入 JSON：同目录临时文件 + fchmod 0600 + fsync + os.replace。"""
    directory = os.path.dirname(path) or "."
    try:
        os.makedirs(directory, mode=DIR_MODE, exist_ok=True)
    except OSError:
        pass
    fd, tmp = tempfile.mkstemp(prefix=prefix, suffix=".tmp", dir=directory)
    try:
        os.fchmod(fd, FILE_MODE)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, ensure_ascii=False, indent=indent, sort_keys=True)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp, path)
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
