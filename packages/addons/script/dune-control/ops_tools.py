"""R208 P2 系统运维与可观测工具（纯标准库，可离线单测）。

覆盖：
  * 诊断包导出（日志/自检报告/系统信息，统一脱敏）
  * FastVFS LRU 日志解析与清缓存（重启 Kodi 释放内存缓存）
  * 存储 / USB 硬盘 / 录像目录可观测
  * SMB/NFS 挂载单元生成、应用、列表、删除与读写测速
  * 仅清皮肤设置（写 pending 标记，由 dune-skin-reset.service 在 Kodi 启动前执行）

所有写操作都限制在 /storage 下（可通过 storage_root 覆盖便于测试）；
不读取/打包 emby_session.json、备份里的凭据文件或输入的密码。
"""

from __future__ import annotations

import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable, Iterable

DEFAULT_STORAGE = "/storage"
DIAG_DIR_NAME = "dune-diagnostics"
DIAG_MAX_FILE = 1536 * 1024
DIAG_MAX_TOTAL = 12 * 1024 * 1024
SELFTEST_TIMEOUT = 30
RECORDING_SUFFIXES = (".ts", ".pvr", ".mkv", ".mp4", ".m4v", ".avi", ".mov", ".mpg", ".mpeg")
SKIN_SETTINGS_REL = Path("userdata/addon_data/skin.bluray/settings.xml")
SKIN_RESET_MARKER = ".dune-skin-reset.pending"
MOUNT_MARKER = "# Managed by dune-control R208"
MOUNT_BASE_REL = Path("mounts")
SYSTEMD_REL = Path(".config/system.d")

Runner = Callable[..., "subprocess.CompletedProcess[str]"]

_SECRET_PATTERNS: tuple[tuple[re.Pattern[str], str], ...] = (
    (
        re.compile(
            r"(?i)\b(password|passwd|pwd|token|access_token|api[_-]?key|apikey|secret)"
            r"(\s*[=:]\s*)([^\s&\"'<>]+)"
        ),
        r"\1\2***",
    ),
    (
        re.compile(r"(?i)(Authorization\s*[:=]\s*)(Bearer\s+)?[^\s,;\"']+"),
        r"\1***",
    ),
    (
        re.compile(r"(?i)(X-Emby-Token\s*[:=]\s*)[^\s,;\"']+"),
        r"\1***",
    ),
    (re.compile(r"(://[^/\s:@]+):[^/\s@]+@"), r"\1:***@"),
    (
        re.compile(
            r"(?i)(\"(?:password|passwd|token|access_token|api_key|apiKey|secret)\"\s*:\s*)\"[^\"]*\""
        ),
        r"\1\"***\"",
    ),
)

_FASTVFS_SUMMARY = re.compile(r"FastVFS:\s+(\S+)\s+summary\s+(.*)$")
_FASTVFS_CONFIG = re.compile(
    r"FastVFS:\s+LRU config\s+block=(\d+)MB\s+total=(\d+)MB\s+max_blocks=(\d+)"
)
_SELFTEST_GLOB = "dune-selftest*.txt"


class OpsError(Exception):
    """运维操作失败（带可展示原因）。"""

    def __init__(self, message: str, code: str = "ops_error"):
        super().__init__(message)
        self.code = code


def redact_text(text: str) -> str:
    """脱敏日志/JSON 中的密码、token 与 URL 凭据。"""
    result = str(text)
    for pattern, repl in _SECRET_PATTERNS:
        result = pattern.sub(repl, result)
    return result


def _human_bytes(num: float) -> str:
    value = float(num)
    for unit in ("B", "KiB", "MiB", "GiB", "TiB"):
        if abs(value) < 1024.0 or unit == "TiB":
            return f"{value:.1f} {unit}" if unit != "B" else f"{int(value)} B"
        value /= 1024.0
    return f"{num} B"


def human_size(num: float) -> str:
    """对外暴露的字节格式化函数。"""
    return _human_bytes(num)


def _sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


# ---------------------------------------------------------------------------
# FastVFS
# ---------------------------------------------------------------------------


def parse_fastvfs_config(text: str) -> dict[str, int] | None:
    """从日志里解析最近一次 FastVFS LRU 配置。"""
    matches = list(_FASTVFS_CONFIG.finditer(text or ""))
    if not matches:
        return None
    match = matches[-1]
    return {
        "block_mb": int(match.group(1)),
        "total_mb": int(match.group(2)),
        "max_blocks": int(match.group(3)),
    }


def parse_fastvfs_summaries(text: str, limit: int = 20) -> list[dict[str, Any]]:
    """解析 FastVFS 会话 summary 行，返回最近的 limit 条。"""
    rows: list[dict[str, Any]] = []
    for line in (text or "").splitlines():
        match = _FASTVFS_SUMMARY.search(line)
        if not match:
            continue
        reason = match.group(1)
        rest = match.group(2)
        row: dict[str, Any] = {"reason": reason}
        url_match = re.search(r"\burl=(.*)$", rest)
        metrics = rest[: url_match.start()] if url_match else rest
        for key, value in re.findall(r"(\w+)=(\d+)", metrics):
            row[key] = int(value)
        row["url"] = redact_text(url_match.group(1).strip()) if url_match else ""
        hits = int(row.get("lru_hit", 0))
        misses = int(row.get("lru_miss", 0))
        total = hits + misses
        row["hit_rate"] = round(hits * 100.0 / total, 1) if total else None
        rows.append(row)
    return rows[-limit:]


def _read_fastvfs_logs(storage_root: Path) -> str:
    chunks: list[str] = []
    for rel in (".kodi/temp/kodi.old.log", ".kodi/temp/kodi.log"):
        path = storage_root / rel
        if path.is_file():
            try:
                with path.open("rb") as fh:
                    fh.seek(0, os.SEEK_END)
                    size = fh.tell()
                    fh.seek(max(0, size - DIAG_MAX_FILE))
                    chunks.append(fh.read().decode("utf-8", errors="replace"))
            except OSError:
                continue
    return "\n".join(chunks)


def fastvfs_stats(storage_root: Path | str = DEFAULT_STORAGE) -> dict[str, Any]:
    """读取 Kodi 日志得到 FastVFS 配置、最近 summary 和聚合命中率。"""
    root = Path(storage_root)
    text = _read_fastvfs_logs(root)
    rows = parse_fastvfs_summaries(text)
    config = parse_fastvfs_config(text)
    hits = sum(int(item.get("lru_hit", 0)) for item in rows)
    misses = sum(int(item.get("lru_miss", 0)) for item in rows)
    reads = sum(int(item.get("reads", 0)) for item in rows)
    read_bytes = sum(int(item.get("bytes", 0)) for item in rows)
    errors = sum(int(item.get("errors", 0)) for item in rows)
    return {
        "config": config,
        "sessions": rows,
        "hits": hits,
        "misses": misses,
        "reads": reads,
        "bytes": read_bytes,
        "errors": errors,
        "hit_rate": round(hits * 100.0 / (hits + misses), 1) if hits + misses else None,
    }


def format_fastvfs_report(stats: dict[str, Any]) -> str:
    """格式化 FastVFS 可读报告。"""
    lines = ["FastVFS 缓存（进程内 LRU，无磁盘缓存目录）"]
    cfg = stats.get("config")
    if cfg:
        lines.append(
            f"LRU 配置：block={cfg['block_mb']}MB / total={cfg['total_mb']}MB / "
            f"max_blocks={cfg['max_blocks']}"
        )
    else:
        lines.append("LRU 配置：日志中未找到（可能尚未产生 FastVFS 会话）")
    rate = stats.get("hit_rate")
    lines.append(
        "近期汇总：命中率 {} / reads={} / 读取={} / 错误={}".format(
            f"{rate}%" if rate is not None else "—",
            stats.get("reads", 0),
            _human_bytes(int(stats.get("bytes", 0))),
            stats.get("errors", 0),
        )
    )
    sessions = stats.get("sessions") or []
    lines.append(f"会话记录：{len(sessions)} 条（最多显示 20 条）")
    for item in sessions[-8:]:
        rate_text = f"{item['hit_rate']}%" if item.get("hit_rate") is not None else "—"
        url = item.get("url") or "—"
        if len(url) > 72:
            url = url[:69] + "..."
        lines.append(
            "  [{}] 命中率={} hit={} miss={} 错误={} elapsed={}ms url={}".format(
                item.get("reason", "?"),
                rate_text,
                item.get("lru_hit", 0),
                item.get("lru_miss", 0),
                item.get("errors", 0),
                item.get("elapsed_ms", 0),
                url,
            )
        )
    return "\n".join(lines)


def kodi_restart_argv() -> list[str]:
    """返回延迟重启 Kodi 的命令（用于释放 FastVFS 内存缓存）。"""
    return ["sh", "-c", "sleep 1; systemctl restart kodi"]


def restart_kodi(dry_run: bool = False, runner: Callable[..., Any] | None = None) -> bool:
    """重启 Kodi；dry_run 时不真正执行，供菜单/测试使用。"""
    argv = kodi_restart_argv()
    if dry_run:
        return True
    if runner is not None:
        runner(argv)
        return True
    subprocess.Popen(argv, start_new_session=True)  # noqa: S603 - fixed argv, no user input
    return True


# ---------------------------------------------------------------------------
# 存储 / USB / 录像
# ---------------------------------------------------------------------------


def _space_level(percent: float, free: int) -> str:
    if percent >= 90.0 or free < 2 * 1024**3:
        return "critical"
    if percent >= 80.0 or free < 5 * 1024**3:
        return "warn"
    return "ok"


def disk_snapshot(paths: Iterable[str | Path]) -> list[dict[str, Any]]:
    """返回各路径所在文件系统的空间占用。"""
    result: list[dict[str, Any]] = []
    seen: set[str] = set()
    for item in paths:
        path = Path(item)
        if not path.exists():
            continue
        key = str(path)
        if key in seen:
            continue
        seen.add(key)
        try:
            usage = shutil.disk_usage(path)
        except OSError:
            continue
        percent = round(usage.used * 100.0 / usage.total, 1) if usage.total else 0.0
        result.append(
            {
                "path": key,
                "total": usage.total,
                "used": usage.used,
                "free": usage.free,
                "percent": percent,
                "level": _space_level(percent, usage.free),
            }
        )
    return result


def format_disk_report(entries: list[dict[str, Any]]) -> str:
    """格式化磁盘占用报告。"""
    if not entries:
        return "未检测到可用存储路径"
    level_label = {"ok": "正常", "warn": "注意", "critical": "告警"}
    lines: list[str] = []
    for item in entries:
        lines.append(
            "[{}] {} 已用 {}/{} ({}%) 可用 {}".format(
                level_label.get(item["level"], item["level"]),
                item["path"],
                _human_bytes(item["used"]),
                _human_bytes(item["total"]),
                item["percent"],
                _human_bytes(item["free"]),
            )
        )
    return "\n".join(lines)


def _read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace").strip()
    except OSError:
        return ""


def _mount_map() -> list[tuple[str, str]]:
    mounts: list[tuple[str, str]] = []
    try:
        with open("/proc/mounts", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                parts = line.split()
                if len(parts) >= 2:
                    mounts.append((parts[0], parts[1].replace("\\040", " ")))
    except OSError:
        return []
    return mounts


def usb_storage_snapshot(
    sys_block: Path | str = "/sys/block", smart_runner: Runner | None = None
) -> list[dict[str, Any]]:
    """枚举 USB/SD 块设备（sd*、mmcblk*），读取容量、型号、挂载点与 SMART 健康。"""
    block_dir = Path(sys_block)
    devices: list[dict[str, Any]] = []
    mounts = _mount_map()
    smartctl = shutil.which("smartctl")
    if smartctl is None and smart_runner is not None:
        smartctl = "/usr/sbin/smartctl"
    if not block_dir.is_dir():
        return devices
    for dev_dir in sorted(block_dir.iterdir()):
        name = dev_dir.name
        if not (name.startswith("sd") or name.startswith("mmcblk")):
            continue
        if name.startswith("sd") and len(name) > 3 and name[3].isdigit():
            continue
        size_text = _read_text(dev_dir / "size")
        if not size_text.isdigit() or int(size_text) <= 0:
            continue
        capacity = int(size_text) * 512
        vendor = _read_text(dev_dir / "device/vendor")
        model = _read_text(dev_dir / "device/model")
        mount_points = [
            mp for src, mp in mounts if src == f"/dev/{name}" or src.startswith(f"/dev/{name}")
        ]
        health = "unavailable"
        if smartctl and name.startswith("sd"):
            runner = smart_runner or subprocess.run
            try:
                proc = runner(
                    [smartctl, "-H", f"/dev/{name}"],
                    capture_output=True,
                    text=True,
                    timeout=5,
                    check=False,
                )
                output = f"{proc.stdout}\n{proc.stderr}".upper()
                if "FAILED" in output or (proc.returncode & 8 and "PASSED" not in output):
                    health = "failed"
                elif "PASSED" in output or "HEALTH STATUS: OK" in output:
                    health = "passed"
                elif "UNKNOWN" not in output and proc.returncode == 0:
                    health = "ok"
            except (OSError, subprocess.SubprocessError):
                health = "unavailable"
        devices.append(
            {
                "device": f"/dev/{name}",
                "capacity": capacity,
                "vendor": vendor,
                "model": model,
                "mounts": mount_points,
                "smart": health,
            }
        )
    return devices


def format_usb_report(devices: list[dict[str, Any]]) -> str:
    """格式化 USB 存储报告。"""
    if not devices:
        return "未检测到 USB/SD 块设备"
    lines: list[str] = []
    for item in devices:
        label = " ".join(part for part in (item.get("vendor", ""), item.get("model", "")) if part)
        mounts = ", ".join(item.get("mounts") or []) or "未挂载"
        smart_label = {
            "passed": "通过",
            "failed": "异常",
            "ok": "正常",
            "unavailable": "不可用",
        }.get(str(item.get("smart")), str(item.get("smart")))
        lines.append(
            "{} {} 容量 {} 挂载 {} SMART {}".format(
                item["device"],
                label or "-",
                _human_bytes(int(item["capacity"])),
                mounts,
                smart_label,
            )
        )
    return "\n".join(lines)


def recordings_snapshot(
    root: Path | str = "/storage/recordings", top: int = 20, max_files: int = 5000
) -> dict[str, Any]:
    """统计录像目录体积、文件数与最大文件列表。"""
    rec_root = Path(root)
    info: dict[str, Any] = {
        "root": str(rec_root),
        "exists": rec_root.is_dir(),
        "count": 0,
        "bytes": 0,
        "files": [],
        "truncated": False,
    }
    if not rec_root.is_dir():
        return info
    files: list[tuple[int, str]] = []
    for dirpath, _dirnames, filenames in os.walk(rec_root):
        for filename in filenames:
            path = Path(dirpath) / filename
            if path.suffix.lower() not in RECORDING_SUFFIXES:
                continue
            if path.is_symlink():
                continue
            try:
                size = path.stat().st_size
            except OSError:
                continue
            info["count"] += 1
            info["bytes"] += size
            files.append((size, str(path)))
            if info["count"] >= max_files:
                info["truncated"] = True
                break
        if info["truncated"]:
            break
    files.sort(reverse=True)
    info["files"] = [{"path": path, "bytes": size} for size, path in files[:top]]
    return info


def format_recordings_report(info: dict[str, Any]) -> str:
    """格式化录像空间报告。"""
    if not info.get("exists"):
        return f"录像目录不存在：{info.get('root')}（可能未配置或未启用 PVR 录制）"
    lines = [
        f"录像目录：{info['root']}",
        "文件数：{}  合计：{}".format(
            info.get("count", 0), _human_bytes(int(info.get("bytes", 0)))
        ),
    ]
    if info.get("truncated"):
        lines.append("文件数超过扫描上限，统计可能不完整")
    files = info.get("files") or []
    if files:
        lines.append("最大文件：")
        for index, item in enumerate(files[:10], start=1):
            lines.append(f"  {index}. {_human_bytes(item['bytes'])}  {item['path']}")
    return "\n".join(lines)


def delete_recording(path: Path | str, root: Path | str = "/storage/recordings") -> int:
    """删除录像目录内单个录像文件，返回释放字节数。拒绝符号链接与目录外路径。"""
    rec_root = Path(root).resolve()
    target = Path(path)
    if target.is_symlink():
        raise OpsError("拒绝删除符号链接", "unsafe_path")
    try:
        resolved = target.resolve(strict=True)
    except OSError as exc:
        raise OpsError(f"文件不存在：{path}", "not_found") from exc
    if not resolved.is_relative_to(rec_root):
        raise OpsError("拒绝删除录像目录之外的文件", "unsafe_path")
    if not resolved.is_file():
        raise OpsError("目标不是普通文件", "unsafe_path")
    if resolved.suffix.lower() not in RECORDING_SUFFIXES:
        raise OpsError("不是支持的录像文件类型", "unsafe_path")
    size = resolved.stat().st_size
    try:
        resolved.unlink()
    except OSError as exc:
        raise OpsError(f"删除失败：{exc}", "io_error") from exc
    return size


# ---------------------------------------------------------------------------
# SMB / NFS 挂载与测速
# ---------------------------------------------------------------------------


@dataclass(frozen=True)
class MountSpec:
    """网络挂载参数。"""

    kind: str
    name: str
    host: str
    share: str
    username: str = ""
    password: str = ""
    domain: str = ""
    read_only: bool = False


_MOUNT_NAME_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,31}$")
_HOST_RE = re.compile(r"^[A-Za-z0-9](?:[A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$")


def _check_no_control(label: str, value: str) -> None:
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in value):
        raise OpsError(f"{label} 含非法控制字符", "invalid_input")


def validate_mount_spec(spec: MountSpec) -> MountSpec:
    """校验并规范化挂载参数。"""
    kind = spec.kind.strip().lower()
    if kind not in ("smb", "nfs"):
        raise OpsError("仅支持 SMB / NFS", "invalid_input")
    name = spec.name.strip()
    if not _MOUNT_NAME_RE.match(name):
        raise OpsError("挂载名称仅允许小写字母/数字/连字符/下划线，最长 32 位", "invalid_input")
    host = spec.host.strip()
    if not host or not _HOST_RE.match(host) or ".." in host:
        raise OpsError("主机地址格式无效", "invalid_input")
    share = spec.share.strip().strip("/")
    if not share or ".." in share:
        raise OpsError("共享路径格式无效", "invalid_input")
    for label, value in (("共享路径", share), ("用户名", spec.username), ("域名", spec.domain)):
        _check_no_control(label, value)
    _check_no_control("密码", spec.password)
    if kind == "smb" and not spec.username:
        raise OpsError("SMB 挂载需要填写用户名", "invalid_input")
    if kind == "nfs" and (spec.username or spec.password):
        raise OpsError("NFS 挂载不支持用户名/密码", "invalid_input")
    return MountSpec(
        kind=kind,
        name=name,
        host=host,
        share=share,
        username=spec.username.strip(),
        password=spec.password,
        domain=spec.domain.strip(),
        read_only=bool(spec.read_only),
    )


def mount_point(storage_root: Path | str, name: str) -> Path:
    """返回挂载点路径。"""
    if not _MOUNT_NAME_RE.match(name):
        raise OpsError("挂载名称无效", "invalid_input")
    return Path(storage_root) / MOUNT_BASE_REL / name


def mount_unit_name(name: str) -> str:
    """返回 systemd 单元文件名。"""
    if not _MOUNT_NAME_RE.match(name):
        raise OpsError("挂载名称无效", "invalid_input")
    return f"storage-mounts-{name}.mount"


def _mount_credentials_path(storage_root: Path | str, name: str) -> Path:
    return Path(storage_root) / ".config/dune-settings" / f"mount-{name}.cred"


def render_mount_unit(
    spec: MountSpec, storage_root: Path | str = DEFAULT_STORAGE
) -> tuple[str, str | None]:
    """生成 systemd .mount 单元内容与（SMB）凭据文件内容。"""
    valid = validate_mount_spec(spec)
    where = str(mount_point(storage_root, valid.name))
    if valid.kind == "smb":
        what = f"//{valid.host}/{valid.share}"
        cred_path = str(_mount_credentials_path(storage_root, valid.name))
        options = [
            f"credentials={cred_path}",
            "iocharset=utf8",
            "vers=3.0",
            "file_mode=0777",
            "dir_mode=0777",
            "nofail",
            "_netdev",
        ]
        cred_lines = [f"username={valid.username}", f"password={valid.password}"]
        if valid.domain:
            cred_lines.insert(1, f"domain={valid.domain}")
        raw_cred = "\n".join(cred_lines) + "\n"
        fstype = "cifs"
    else:
        what = f"{valid.host}:/{valid.share}"
        options = ["nfsvers=4", "soft", "timeo=30", "retrans=3", "nofail", "_netdev"]
        raw_cred = ""
        fstype = "nfs"
    if valid.read_only:
        options.append("ro")
    unit = "\n".join(
        [
            MOUNT_MARKER,
            "[Unit]",
            f"Description=Dune Control network mount {valid.name} ({valid.kind})",
            "After=network-online.target",
            "Wants=network-online.target",
            "",
            "[Mount]",
            f"What={what}",
            f"Where={where}",
            f"Type={fstype}",
            f"Options={','.join(options)}",
            "TimeoutSec=30",
            "",
            "[Install]",
            "WantedBy=multi-user.target",
            "",
        ]
    )
    return unit, raw_cred if valid.kind == "smb" else None


def _run(argv: list[str], timeout: int = 45) -> subprocess.CompletedProcess[str]:
    return subprocess.run(  # noqa: S603 - fixed argv built from validated fields
        argv, capture_output=True, text=True, timeout=timeout, check=False
    )


def _write_atomic(path: Path, data: str | bytes, mode: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.tmp-{os.getpid()}")
    try:
        if isinstance(data, str):
            tmp.write_text(data, encoding="utf-8")
        else:
            tmp.write_bytes(data)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    finally:
        if tmp.exists():
            try:
                tmp.unlink()
            except OSError:
                pass


def _require_helper(spec: MountSpec, runner: Runner | None) -> None:
    if runner is not None:
        return
    helper = "mount.cifs" if spec.kind == "smb" else "mount.nfs"
    if not shutil.which(helper):
        raise OpsError(f"系统缺少 {helper}，无法挂载 {spec.kind.upper()}", "missing_helper")


def _restore_or_remove(path: Path, previous: bytes | None, mode: int) -> None:
    try:
        if previous is None:
            if path.exists():
                path.unlink()
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(previous)
            os.chmod(path, mode)
    except OSError:
        pass


def apply_mount(
    spec: MountSpec,
    storage_root: Path | str = DEFAULT_STORAGE,
    runner: Runner | None = None,
) -> dict[str, str]:
    """写入并启用 systemd 挂载单元。runner 可注入用于离线测试。"""
    valid = validate_mount_spec(spec)
    _require_helper(valid, runner)
    root = Path(storage_root)
    unit_name = mount_unit_name(valid.name)
    unit_path = root / SYSTEMD_REL / unit_name
    cred_path = _mount_credentials_path(root, valid.name)
    where = mount_point(root, valid.name)
    unit_text, cred_text = render_mount_unit(valid, root)
    previous_unit = unit_path.read_bytes() if unit_path.is_file() else None
    previous_cred = (
        cred_path.read_bytes() if cred_text is not None and cred_path.is_file() else None
    )
    where.mkdir(parents=True, exist_ok=True)
    os.chmod(where, 0o755)
    if cred_text is not None:
        _write_atomic(cred_path, cred_text, 0o600)
    _write_atomic(unit_path, unit_text, 0o644)

    run = runner or _run
    try:
        for argv in (
            ["systemctl", "daemon-reload"],
            ["systemctl", "enable", unit_name],
            ["systemctl", "restart", unit_name],
        ):
            proc = run(argv)
            if proc.returncode != 0:
                detail = (proc.stderr or proc.stdout or "").strip()
                raise OpsError(f"{' '.join(argv)} 失败：{detail}", "systemctl_failed")
    except Exception:
        try:
            run(["systemctl", "disable", "--now", unit_name])
            run(["systemctl", "daemon-reload"])
        except Exception:  # noqa: BLE001 - 回滚阶段尽力而为
            pass
        _restore_or_remove(unit_path, previous_unit, 0o644)
        if cred_text is not None:
            _restore_or_remove(cred_path, previous_cred, 0o600)
        raise
    return {"unit": unit_name, "where": str(where), "unit_path": str(unit_path)}


def _parse_unit_fields(text: str) -> dict[str, str]:
    section = ""
    fields: dict[str, str] = {}
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1]
            continue
        if "=" in line:
            key, value = line.split("=", 1)
            fields[f"{section}.{key.strip()}"] = value.strip()
    return fields


def list_mounts(storage_root: Path | str = DEFAULT_STORAGE) -> list[dict[str, str]]:
    """列出由 dune-control 管理的挂载单元。"""
    unit_dir = Path(storage_root) / SYSTEMD_REL
    if not unit_dir.is_dir():
        return []
    result: list[dict[str, str]] = []
    for path in sorted(unit_dir.glob("storage-mounts-*.mount")):
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        if MOUNT_MARKER not in text:
            continue
        fields = _parse_unit_fields(text)
        name = path.name[len("storage-mounts-") : -len(".mount")]
        result.append(
            {
                "name": name,
                "unit": path.name,
                "what": fields.get("Mount.What", ""),
                "where": fields.get("Mount.Where", ""),
                "type": fields.get("Mount.Type", ""),
                "options": fields.get("Mount.Options", ""),
            }
        )
    return result


def remove_mount(
    name: str,
    storage_root: Path | str = DEFAULT_STORAGE,
    runner: Runner | None = None,
) -> bool:
    """停用并删除由 dune-control 管理的挂载单元与凭据。"""
    unit_name = mount_unit_name(name)
    root = Path(storage_root)
    unit_path = root / SYSTEMD_REL / unit_name
    if not unit_path.is_file():
        raise OpsError(f"挂载不存在：{name}", "not_found")
    try:
        text = unit_path.read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        raise OpsError(f"读取挂载单元失败：{exc}", "io_error") from exc
    if MOUNT_MARKER not in text:
        raise OpsError("该挂载不由 Dune 运维管理，拒绝删除", "unsafe_path")
    run = runner or _run
    proc = run(["systemctl", "disable", "--now", unit_name])
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout or "").strip()
        raise OpsError(f"停用挂载失败：{detail}", "systemctl_failed")
    for path in (unit_path, _mount_credentials_path(root, name)):
        try:
            path.unlink()
        except FileNotFoundError:
            pass
        except OSError as exc:
            raise OpsError(f"删除文件失败：{exc}", "io_error") from exc
    reload_proc = run(["systemctl", "daemon-reload"])
    if reload_proc.returncode != 0:
        detail = (reload_proc.stderr or reload_proc.stdout or "").strip()
        raise OpsError(f"systemctl daemon-reload 失败：{detail}", "systemctl_failed")
    return True


def speed_test(path: Path | str, size_mb: int = 16) -> dict[str, Any]:
    """对目录写入再读回临时文件测速，完成后清理。"""
    target_dir = Path(path)
    if not target_dir.is_dir():
        raise OpsError(f"目录不存在：{target_dir}", "not_found")
    size_mb = max(1, min(int(size_mb), 64))
    size_bytes = size_mb * 1024 * 1024
    try:
        free = shutil.disk_usage(target_dir).free
    except OSError as exc:
        raise OpsError(f"无法读取空间信息：{exc}", "io_error") from exc
    if free < size_bytes * 2:
        raise OpsError("可用空间不足（至少需要测试大小的 2 倍）", "no_space")
    tmp_name = ""
    try:
        with tempfile.NamedTemporaryFile(
            mode="wb", dir=str(target_dir), prefix=".dune-speedtest-", delete=False
        ) as fh:
            tmp_name = fh.name
            chunk = os.urandom(1024 * 1024)
            start = time.monotonic()
            written = 0
            while written < size_bytes:
                fh.write(chunk)
                written += len(chunk)
            fh.flush()
            os.fsync(fh.fileno())
            write_seconds = max(time.monotonic() - start, 1e-6)
        start = time.monotonic()
        read_bytes = 0
        with open(tmp_name, "rb") as fh:
            while True:
                data = fh.read(1024 * 1024)
                if not data:
                    break
                read_bytes += len(data)
        read_seconds = max(time.monotonic() - start, 1e-6)
    except OSError as exc:
        raise OpsError(f"测速失败：{exc}", "io_error") from exc
    finally:
        if tmp_name:
            try:
                os.unlink(tmp_name)
            except OSError:
                pass
    return {
        "path": str(target_dir),
        "bytes": size_bytes,
        "write_mb_s": round(size_bytes / (1024 * 1024) / write_seconds, 1),
        "read_mb_s": round(read_bytes / (1024 * 1024) / read_seconds, 1),
    }


# ---------------------------------------------------------------------------
# 仅清皮肤设置（待 Kodi 启动前生效）
# ---------------------------------------------------------------------------


def schedule_skin_reset(storage_root: Path | str = DEFAULT_STORAGE) -> dict[str, str]:
    """备份皮肤设置并写入 pending 标记，下次启动 Kodi 前由 systemd 删除生效。"""
    root = Path(storage_root)
    settings_path = root / ".kodi" / SKIN_SETTINGS_REL
    stamp = time.strftime("%Y%m%d-%H%M%S")
    backup_path = root / "backups/dune-settings" / f"skin-settings-{stamp}.xml"
    if settings_path.is_file() and not settings_path.is_symlink():
        data = settings_path.read_bytes()
        _write_atomic(backup_path, data, 0o600)
    marker = root / SKIN_RESET_MARKER
    _write_atomic(marker, f"{stamp}\n", 0o600)
    return {
        "marker": str(marker),
        "backup": str(backup_path) if backup_path.exists() else "",
        "settings": str(settings_path),
    }


def apply_pending_skin_reset(storage_root: Path | str = DEFAULT_STORAGE) -> bool:
    """消费皮肤重置标记：删除皮肤设置文件（保留备份）。"""
    root = Path(storage_root)
    marker = root / SKIN_RESET_MARKER
    if not marker.is_file():
        return False
    settings_path = root / ".kodi" / SKIN_SETTINGS_REL
    try:
        if settings_path.is_file() and not settings_path.is_symlink():
            settings_path.unlink()
    except OSError:
        return False
    try:
        marker.unlink()
    except OSError:
        return False
    return True


# ---------------------------------------------------------------------------
# 诊断包导出
# ---------------------------------------------------------------------------


def _collect_system_info(root: Path) -> str:
    lines = [
        "Dune diagnostics system info",
        f"time: {time.strftime('%Y-%m-%d %H:%M:%S %Z')}",
        f"platform: {platform.platform()}",
        f"python: {platform.python_version()}",
        f"storage_root: {root}",
        "",
        "== disk ==",
        format_disk_report(disk_snapshot([root])),
        "",
        "== usb ==",
        format_usb_report(usb_storage_snapshot()),
        "",
        "== network mounts (dune-control) ==",
    ]
    mounts = list_mounts(root)
    if not mounts:
        lines.append("none")
    for item in mounts:
        lines.append(f"{item['name']}: {item['type']} {item['what']} -> {item['where']}")
    lines.extend(["", "== fastvfs ==", format_fastvfs_report(fastvfs_stats(root))])
    return "\n".join(lines) + "\n"


def _tail_file(path: Path, limit: int = DIAG_MAX_FILE) -> bytes:
    try:
        with path.open("rb") as fh:
            fh.seek(0, os.SEEK_END)
            size = fh.tell()
            fh.seek(max(0, size - limit))
            return fh.read()
    except OSError:
        return b""


def _run_selftest_if_present(root: Path, run: Runner | None) -> tuple[str, str] | None:
    script = root / "usr/lib/coreelec/dune-selftest.sh"
    if not script.is_file():
        return None
    report_path = Path(tempfile.gettempdir()) / f"dune-selftest-ops-{os.getpid()}.txt"
    runner = run
    try:
        if runner is None:
            proc = _run(
                ["sh", str(script), "--no-bundle", "--out", str(report_path)],
                timeout=SELFTEST_TIMEOUT,
            )
        else:
            proc = runner(["sh", str(script), "--no-bundle", "--out", str(report_path)])
        if report_path.is_file():
            text = report_path.read_text(encoding="utf-8", errors="replace")
            status = "ok" if proc.returncode == 0 else f"exit={proc.returncode}"
            return text, status
        detail = (proc.stderr or proc.stdout or "").strip()
        return f"selftest produced no report: {detail}\n", "missing"
    except (OSError, subprocess.SubprocessError) as exc:
        return f"selftest failed: {exc}\n", "failed"
    finally:
        try:
            report_path.unlink()
        except OSError:
            pass


def export_diagnostics(
    storage_root: Path | str = DEFAULT_STORAGE,
    output_dir: Path | str | None = None,
    run: Runner | None = None,
    include_selftest: bool = True,
) -> dict[str, Any]:
    """导出脱敏诊断 zip 包（原子写入 0600）。"""
    root = Path(storage_root)
    dest_dir = Path(output_dir) if output_dir is not None else root / DIAG_DIR_NAME
    dest_dir.mkdir(parents=True, exist_ok=True)
    os.chmod(dest_dir, 0o755)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    final_path = dest_dir / f"dune-diagnostics-{stamp}.zip"
    tmp_fd, tmp_name = tempfile.mkstemp(prefix=".dune-diag-", suffix=".zip", dir=str(dest_dir))
    os.close(tmp_fd)
    total = 0
    entries: list[dict[str, Any]] = []
    missing: list[str] = []

    def add_bytes(arcname: str, payload: bytes) -> bool:
        nonlocal total
        if total + len(payload) > DIAG_MAX_TOTAL:
            return False
        cleaned = redact_text(payload.decode("utf-8", errors="replace")).encode("utf-8")
        if len(cleaned) > DIAG_MAX_TOTAL - total:
            return False
        archive.writestr(arcname, cleaned)
        entries.append({"path": arcname, "size": len(cleaned), "sha256": _sha256_bytes(cleaned)})
        total += len(cleaned)
        return True

    try:
        with zipfile.ZipFile(tmp_name, "w", compression=zipfile.ZIP_DEFLATED) as archive:
            candidates = [
                (".kodi/temp/kodi.log", "logs/kodi.log"),
                (".kodi/temp/kodi.old.log", "logs/kodi.old.log"),
                (".kodi/temp/log/dune-control.log", "logs/dune-control.log"),
                (".kodi/temp/log/dune-control.log.1", "logs/dune-control.log.1"),
                (".kodi/temp/log/dune-control.log.2", "logs/dune-control.log.2"),
                (".kodi/temp/log/dune-control.log.3", "logs/dune-control.log.3"),
            ]
            for rel, arc in candidates:
                path = root / rel
                if not path.is_file():
                    missing.append(rel)
                    continue
                add_bytes(arc, _tail_file(path))

            selftest_status = "not_found"
            selftest_text = ""
            if include_selftest:
                fresh = _run_selftest_if_present(root, run)
                if fresh is not None:
                    selftest_text, selftest_status = fresh
                    add_bytes("selftest/selftest.txt", selftest_text.encode("utf-8"))
                else:
                    reports = sorted(root.glob(_SELFTEST_GLOB), key=lambda p: p.stat().st_mtime)
                    if reports:
                        latest = reports[-1]
                        add_bytes(f"selftest/{latest.name}", _tail_file(latest))
                        selftest_status = "latest_existing"
                    else:
                        missing.append("selftest report")

            add_bytes("system-info.txt", _collect_system_info(root).encode("utf-8"))
            add_bytes(
                "fastvfs-report.txt", format_fastvfs_report(fastvfs_stats(root)).encode("utf-8")
            )
            manifest = {
                "tool": "dune-control-ops",
                "version": 1,
                "created": stamp,
                "redacted": True,
                "excluded": ["emby_session.json", "settings backups", "credentials", "screenshots"],
                "selftest": selftest_status,
                "files": entries,
                "missing": missing,
            }
            archive.writestr(
                "manifest.json",
                json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8"),
            )
        os.chmod(tmp_name, 0o600)
        os.replace(tmp_name, final_path)
        return {
            "path": str(final_path),
            "bytes": final_path.stat().st_size,
            "files": len(entries) + 1,
            "selftest": selftest_status,
            "missing": missing,
        }
    finally:
        if os.path.exists(tmp_name):
            try:
                os.unlink(tmp_name)
            except OSError:
                pass


def main(argv: list[str] | None = None) -> int:
    """CLI 入口：目前只供 dune-skin-reset.service 调用。"""
    args = list(sys.argv[1:] if argv is None else argv)
    if "--apply-skin-reset" in args:
        root = DEFAULT_STORAGE
        if "--storage-root" in args:
            idx = args.index("--storage-root")
            if idx + 1 < len(args):
                root = args[idx + 1]
        apply_pending_skin_reset(root)
        return 0
    print("usage: ops_tools.py --apply-skin-reset [--storage-root DIR]")
    return 2


if __name__ == "__main__":
    sys.exit(main())
