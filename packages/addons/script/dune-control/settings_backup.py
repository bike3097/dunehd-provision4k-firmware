"""设置备份/恢复（R206）：只备份配置文本，不打包媒体库/缩略图/缓存。

设计目标：
  - 纯标准库实现，不依赖 Kodi 模块，方便离线 mock/单测；
  - 备份 Kodi 核心配置、皮肤/插件 settings.xml、键位、Dune 增强配置；
  - zip 内含 manifest.json（版本/时间/路径/size/sha256/mode），恢复前逐项校验；
  - 恢复前先自动生成快照，写入采用临时文件 + fsync + os.replace，失败回滚；
  - 路径白名单 + 拒绝符号链接/绝对路径/..，防止恶意备份覆盖任意文件；
  - 备份含账号/密码等敏感配置，目录 0700、文件 0600，不写日志/不打印内容。
"""

import contextlib
import datetime
import errno
import fcntl
import hashlib
import json
import os
import re
import stat
import sys
import tempfile
import time
import zipfile
from pathlib import Path, PurePosixPath

BACKUP_MAGIC = "dune-settings-backup"
BACKUP_FORMAT_VERSION = 1
BACKUP_PREFIX = "dune-settings"
PRE_RESTORE_PREFIX = "pre-restore"
MANIFEST_NAME = "manifest.json"
PENDING_NAME = "pending.zip"
PENDING_MARKER = "pending.json"
PENDING_FAILED_NAME = "pending.failed.zip"

MAX_FILES = 400
MAX_MEMBER_BYTES = 4 * 1024 * 1024
MAX_TOTAL_BYTES = 16 * 1024 * 1024
MAX_MANIFEST_BYTES = 1 * 1024 * 1024
KEEP_REGULAR = 10
KEEP_PRE_RESTORE = 5

USERDATA_TOP_FILES = (
    "guisettings.xml",
    "sources.xml",
    "favourites.xml",
    "advancedsettings.xml",
    "playercorefactory.xml",
    "profiles.xml",
)
CONFIG_FILES = (
    "pppoe/pppoe.conf",
    "aipq/preset",
    "vxp/preset",
    "dovi5.conf",
)
ADDON_ID_RE = re.compile(r"^[A-Za-z0-9_.-]{1,128}$")


class BackupError(Exception):
    """备份/恢复错误，code 用于 UI 映射多语言文案。"""

    def __init__(self, code, detail=""):
        self.code = code
        self.detail = detail
        super().__init__(detail or code)


class SettingsBackup:
    """面向 /storage 设置目录的备份/恢复管理器。"""

    def __init__(self, storage_root="/storage", backup_dir=None, pending_dir=None):
        self.storage_root = Path(storage_root)
        self.userdata = self.storage_root / ".kodi" / "userdata"
        self.config = self.storage_root / ".config"
        self.backup_dir = (
            Path(backup_dir) if backup_dir else self.storage_root / "backups" / "dune-settings"
        )
        self.pending_dir = (
            Path(pending_dir) if pending_dir else self.storage_root / ".dune-settings-restore"
        )

    # ---------- 基础工具 ----------
    @staticmethod
    def _fsync_dir(path):
        try:
            fd = os.open(str(path), os.O_RDONLY)
        except OSError:
            return
        try:
            os.fsync(fd)
        except OSError:
            pass
        finally:
            os.close(fd)

    @staticmethod
    def _iso_now():
        return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    @contextlib.contextmanager
    def _operation_lock(self):
        try:
            os.makedirs(self.backup_dir, mode=0o700, exist_ok=True)
            os.chmod(self.backup_dir, 0o700)
            fd = os.open(
                str(self.backup_dir / ".backup.lock"),
                os.O_CREAT | os.O_RDWR,
                0o600,
            )
        except OSError as exc:
            raise BackupError("io_error", str(exc)) from exc
        try:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError as exc:
                if exc.errno in (errno.EACCES, errno.EAGAIN):
                    raise BackupError("busy", "backup or restore already running") from exc
                raise BackupError("io_error", str(exc)) from exc
            yield
        finally:
            try:
                fcntl.flock(fd, fcntl.LOCK_UN)
            except OSError:
                pass
            os.close(fd)

    def _collect_sources(self):
        """收集允许备份的设置文件，返回 [(archive_path, src_path, stat_result)]。"""
        items = []
        seen = set()

        def add_file(archive_path, src_path):
            src = Path(src_path)
            if src.is_symlink() or not src.is_file():
                return
            st = src.stat()
            if not stat.S_ISREG(st.st_mode):
                return
            if st.st_size > MAX_MEMBER_BYTES:
                raise BackupError("too_large", f"{archive_path} exceeds single file limit")
            key = archive_path
            if key in seen:
                return
            seen.add(key)
            items.append((archive_path, src, st))
            if len(items) > MAX_FILES:
                raise BackupError("too_many", "too many settings files")

        def walk_dir(root, archive_prefix):
            root = Path(root)
            if root.is_symlink() or not root.is_dir():
                return
            for dirpath, dirnames, filenames in os.walk(str(root), followlinks=False):
                dirnames.sort()
                filenames.sort()
                current = Path(dirpath)
                for dirname in list(dirnames):
                    if (current / dirname).is_symlink():
                        dirnames.remove(dirname)
                for filename in filenames:
                    full = current / filename
                    rel = full.relative_to(root).as_posix()
                    add_file(f"{archive_prefix}/{rel}", full)

        for name in USERDATA_TOP_FILES:
            add_file(f"files/userdata/{name}", self.userdata / name)

        walk_dir(self.userdata / "keymaps", "files/userdata/keymaps")

        addon_data = self.userdata / "addon_data"
        if not addon_data.is_symlink() and addon_data.is_dir():
            for child in sorted(addon_data.iterdir(), key=lambda p: p.name):
                if child.is_symlink() or not child.is_dir():
                    continue
                if not ADDON_ID_RE.match(child.name):
                    continue
                add_file(
                    f"files/userdata/addon_data/{child.name}/settings.xml",
                    child / "settings.xml",
                )

        for rel in CONFIG_FILES:
            add_file(f"files/config/{rel}", self.config / rel)
        walk_dir(self.config / "dune-settings", "files/config/dune-settings")

        total = sum(st.st_size for _arc, _src, st in items)
        if total > MAX_TOTAL_BYTES:
            raise BackupError("too_large", "settings exceed total size limit")
        return items

    def _unique_archive_path(self, prefix):
        stamp = time.strftime("%Y%m%d-%H%M%S", time.localtime())
        base = f"{prefix}-{stamp}"
        candidate = self.backup_dir / f"{base}.zip"
        suffix = 2
        while candidate.exists():
            candidate = self.backup_dir / f"{base}-{suffix}.zip"
            suffix += 1
        return candidate

    def _prune(self, prefix, keep):
        try:
            entries = [
                p
                for p in self.backup_dir.iterdir()
                if p.is_file()
                and not p.is_symlink()
                and p.name.startswith(prefix + "-")
                and p.name.endswith(".zip")
            ]
        except OSError:
            return
        entries.sort(key=lambda p: (p.stat().st_mtime, p.name), reverse=True)
        for old in entries[keep:]:
            try:
                old.unlink()
            except OSError:
                pass

    # ---------- 备份 ----------
    def _create_backup_locked(self, prefix, app_version="", kodi_version=""):
        sources = self._collect_sources()
        if not sources:
            raise BackupError("no_files", "no settings files found")
        entries = []
        manifest_files = []
        for archive_path, src, st in sources:
            try:
                data = src.read_bytes()
            except OSError as exc:
                raise BackupError("io_error", f"read {archive_path}: {exc}") from exc
            if len(data) > MAX_MEMBER_BYTES:
                raise BackupError("too_large", f"{archive_path} exceeds single file limit")
            digest = hashlib.sha256(data).hexdigest()
            mode = stat.S_IMODE(st.st_mode) & 0o777
            try:
                original = src.relative_to(self.storage_root).as_posix()
            except ValueError:
                original = archive_path
            entries.append((archive_path, data))
            manifest_files.append(
                {
                    "archive_path": archive_path,
                    "original_path": original,
                    "size": len(data),
                    "sha256": digest,
                    "mode": mode,
                }
            )
        manifest = {
            "format": BACKUP_MAGIC,
            "format_version": BACKUP_FORMAT_VERSION,
            "created": self._iso_now(),
            "app_version": app_version or "",
            "kodi_version": kodi_version or "",
            "files": manifest_files,
        }
        manifest_bytes = json.dumps(manifest, ensure_ascii=False, sort_keys=True).encode("utf-8")
        final = self._unique_archive_path(prefix)
        tmp_fd, tmp_name = tempfile.mkstemp(
            prefix=".dune-backup-", suffix=".zip", dir=str(self.backup_dir)
        )
        os.close(tmp_fd)
        try:
            with zipfile.ZipFile(tmp_name, "w", compression=zipfile.ZIP_DEFLATED) as zf:
                zf.writestr(MANIFEST_NAME, manifest_bytes)
                for archive_path, data in entries:
                    zf.writestr(archive_path, data)
            fd = os.open(tmp_name, os.O_RDONLY)
            try:
                os.fsync(fd)
            finally:
                os.close(fd)
            os.chmod(tmp_name, 0o600)
            os.replace(tmp_name, final)
            self._fsync_dir(self.backup_dir)
        except Exception as exc:  # noqa: BLE001 - 统一清理临时文件并转为业务错误
            try:
                os.unlink(tmp_name)
            except OSError:
                pass
            if isinstance(exc, BackupError):
                raise
            raise BackupError("io_error", str(exc)) from exc
        keep = KEEP_PRE_RESTORE if prefix == PRE_RESTORE_PREFIX else KEEP_REGULAR
        self._prune(prefix, keep)
        return {
            "path": str(final),
            "name": final.name,
            "files": len(manifest_files),
            "size": final.stat().st_size,
            "created": manifest["created"],
        }

    def create_backup(self, app_version="", kodi_version=""):
        with self._operation_lock():
            return self._create_backup_locked(BACKUP_PREFIX, app_version, kodi_version)

    # ---------- 备份列表 ----------
    def list_backups(self):
        if not self.backup_dir.is_dir():
            return []
        result = []
        try:
            entries = list(self.backup_dir.iterdir())
        except OSError:
            return []
        for path in entries:
            if path.is_symlink() or not path.is_file():
                continue
            name = path.name
            if not name.endswith(".zip"):
                continue
            is_pre = name.startswith(PRE_RESTORE_PREFIX + "-")
            if not (name.startswith(BACKUP_PREFIX + "-") or is_pre):
                continue
            try:
                st = path.stat()
            except OSError:
                continue
            result.append(
                {
                    "path": str(path),
                    "name": name,
                    "mtime": st.st_mtime,
                    "size": st.st_size,
                    "files": 0,
                    "pre_restore": is_pre,
                }
            )
        result.sort(key=lambda x: (x["mtime"], x["name"]), reverse=True)
        return result

    # ---------- 恢复校验 ----------
    @staticmethod
    def _safe_parts(archive_path):
        if not isinstance(archive_path, str) or not archive_path:
            raise BackupError("unsafe_path", "empty path")
        if "\x00" in archive_path or "\\" in archive_path or archive_path.startswith("/"):
            raise BackupError("unsafe_path", f"bad path: {archive_path!r}")
        pure = PurePosixPath(archive_path)
        parts = pure.parts
        if not parts or any(part in ("", ".", "..") for part in parts):
            raise BackupError("unsafe_path", f"bad path: {archive_path!r}")
        return parts

    def _safe_target(self, base, parts):
        base_resolved = base.resolve()
        cur = base
        for part in parts[:-1]:
            cur = cur / part
            if cur.is_symlink():
                raise BackupError("unsafe_path", f"symlink in path: {cur}")
            if cur.exists() and not cur.is_dir():
                raise BackupError("unsafe_path", f"not a directory: {cur}")
        target = cur / parts[-1]
        if target.is_symlink():
            raise BackupError("unsafe_path", f"symlink target: {target}")
        parent_resolved = target.parent.resolve()
        try:
            if os.path.commonpath([str(base_resolved), str(parent_resolved)]) != str(base_resolved):
                raise BackupError("unsafe_path", f"escapes base: {target}")
        except ValueError as exc:
            raise BackupError("unsafe_path", f"escapes base: {target}") from exc
        return target

    def _map_destination(self, archive_path):
        parts = self._safe_parts(archive_path)
        if len(parts) < 3 or parts[0] != "files":
            raise BackupError("unsafe_path", f"unexpected path: {archive_path}")
        scope = parts[1]
        rel = parts[2:]
        if scope == "userdata":
            base = self.userdata
            if len(rel) == 1 and rel[0] in USERDATA_TOP_FILES:
                pass
            elif len(rel) >= 2 and rel[0] == "keymaps":
                pass
            elif (
                len(rel) == 3
                and rel[0] == "addon_data"
                and ADDON_ID_RE.match(rel[1])
                and rel[2] == "settings.xml"
            ):
                pass
            else:
                raise BackupError("unsafe_path", f"disallowed userdata path: {archive_path}")
        elif scope == "config":
            base = self.config
            rel_s = "/".join(rel)
            if rel_s in CONFIG_FILES:
                pass
            elif len(rel) >= 2 and rel[0] == "dune-settings":
                pass
            else:
                raise BackupError("unsafe_path", f"disallowed config path: {archive_path}")
        else:
            raise BackupError("unsafe_path", f"disallowed scope: {archive_path}")
        return self._safe_target(base, rel)

    def _validate_archive(self, zip_path):
        path = Path(zip_path)
        if path.is_symlink() or not path.is_file():
            raise BackupError("invalid_archive", "backup file not found")
        try:
            archive_size = path.stat().st_size
        except OSError as exc:
            raise BackupError("io_error", str(exc)) from exc
        if archive_size <= 0 or archive_size > MAX_TOTAL_BYTES:
            raise BackupError("invalid_archive", "backup size out of range")

        try:
            with zipfile.ZipFile(str(path), "r") as zf:
                infos = zf.infolist()
                if len(infos) > MAX_FILES + 1:
                    raise BackupError("invalid_archive", "too many entries")
                names = [info.filename for info in infos]
                if len(names) != len(set(names)):
                    raise BackupError("invalid_archive", "duplicate entries")
                total_declared = 0
                for info in infos:
                    if info.flag_bits & 0x1:
                        raise BackupError("invalid_archive", "encrypted zip is not supported")
                    if info.is_dir():
                        raise BackupError("invalid_archive", "directory entries are not allowed")
                    st_mode = (info.external_attr >> 16) & 0o170000
                    if stat.S_ISLNK(st_mode):
                        raise BackupError("invalid_archive", "symlink entries are not allowed")
                    limit = (
                        MAX_MANIFEST_BYTES if info.filename == MANIFEST_NAME else MAX_MEMBER_BYTES
                    )
                    if info.file_size > limit:
                        raise BackupError("too_large", f"{info.filename} is too large")
                    total_declared += info.file_size
                if total_declared > MAX_TOTAL_BYTES:
                    raise BackupError("too_large", "archive content is too large")
                manifest_info = next((i for i in infos if i.filename == MANIFEST_NAME), None)
                if manifest_info is None:
                    raise BackupError("invalid_manifest", "manifest.json missing")
                manifest_raw = zf.read(manifest_info)
                try:
                    manifest = json.loads(manifest_raw.decode("utf-8"))
                except (UnicodeDecodeError, ValueError) as exc:
                    raise BackupError("invalid_manifest", "manifest is not valid JSON") from exc
                if not isinstance(manifest, dict) or manifest.get("format") != BACKUP_MAGIC:
                    raise BackupError("unsupported_format", "not a Dune settings backup")
                if manifest.get("format_version") != BACKUP_FORMAT_VERSION:
                    raise BackupError("unsupported_format", "unsupported format version")
                files_meta = manifest.get("files")
                if not isinstance(files_meta, list) or not files_meta:
                    raise BackupError("invalid_manifest", "empty file list")
                if len(files_meta) > MAX_FILES:
                    raise BackupError("too_many", "too many files in manifest")
                zip_files = {
                    info.filename: info for info in infos if info.filename != MANIFEST_NAME
                }
                if len(zip_files) != len(files_meta):
                    raise BackupError("invalid_manifest", "manifest/file count mismatch")
                selected = []
                seen = set()
                for meta in files_meta:
                    if not isinstance(meta, dict):
                        raise BackupError("invalid_manifest", "bad file entry")
                    archive_path = meta.get("archive_path")
                    parts = self._safe_parts(archive_path)
                    if parts[0] != "files" or archive_path == MANIFEST_NAME:
                        raise BackupError("unsafe_path", f"bad archive path: {archive_path}")
                    if archive_path in seen:
                        raise BackupError("invalid_manifest", "duplicate manifest path")
                    seen.add(archive_path)
                    info = zip_files.get(archive_path)
                    if info is None:
                        raise BackupError("invalid_manifest", f"missing zip member: {archive_path}")
                    size = meta.get("size")
                    digest = meta.get("sha256")
                    mode = meta.get("mode", 0o600)
                    if not isinstance(size, int) or size < 0 or size != info.file_size:
                        raise BackupError("invalid_manifest", f"size mismatch: {archive_path}")
                    if not isinstance(digest, str) or len(digest) != 64:
                        raise BackupError("invalid_manifest", f"bad sha256: {archive_path}")
                    if not isinstance(mode, int) or mode < 0 or mode > 0o777:
                        mode = 0o600
                    try:
                        data = zf.read(info)
                    except (zipfile.BadZipFile, OSError, RuntimeError) as exc:
                        raise BackupError(
                            "invalid_archive", f"read failed: {archive_path}"
                        ) from exc
                    if len(data) != size:
                        raise BackupError("invalid_manifest", f"size mismatch: {archive_path}")
                    if hashlib.sha256(data).hexdigest() != digest.lower():
                        raise BackupError("checksum_mismatch", f"checksum mismatch: {archive_path}")
                    dest = self._map_destination(archive_path)
                    selected.append(
                        {
                            "archive_path": archive_path,
                            "dest": dest,
                            "data": data,
                            "mode": mode,
                        }
                    )
                if seen != set(zip_files):
                    raise BackupError("invalid_manifest", "unlisted zip members")
        except (zipfile.BadZipFile, zipfile.LargeZipFile, OSError, ValueError) as exc:
            raise BackupError("invalid_archive", str(exc)) from exc
        return manifest, selected

    # ---------- 恢复写入 ----------
    def _atomic_write(self, dest, data, mode):
        try:
            dest.parent.mkdir(parents=True, exist_ok=True, mode=0o755)
        except OSError as exc:
            raise BackupError("io_error", str(exc)) from exc
        if dest.parent.is_symlink() or dest.is_symlink():
            raise BackupError("unsafe_path", f"symlink target: {dest}")
        tmp_fd = -1
        tmp_name = ""
        try:
            tmp_fd, tmp_name = tempfile.mkstemp(
                prefix=".dune-restore-", suffix=".tmp", dir=str(dest.parent)
            )
            with os.fdopen(tmp_fd, "wb") as fh:
                tmp_fd = -1
                fh.write(data)
                fh.flush()
                os.fsync(fh.fileno())
            os.chmod(tmp_name, mode)
            os.replace(tmp_name, dest)
            self._fsync_dir(dest.parent)
            tmp_name = ""
        except OSError as exc:
            raise BackupError("io_error", str(exc)) from exc
        finally:
            if tmp_fd >= 0:
                try:
                    os.close(tmp_fd)
                except OSError:
                    pass
            if tmp_name:
                try:
                    os.unlink(tmp_name)
                except OSError:
                    pass

    def _rollback(self, originals):
        errors = []
        for dest_s, previous in originals.items():
            dest = Path(dest_s)
            try:
                if previous is None:
                    if dest.exists() and not dest.is_symlink():
                        dest.unlink()
                else:
                    self._atomic_write(dest, previous[0], previous[1])
            except Exception as exc:  # noqa: BLE001 - 回滚 best effort 并汇报
                errors.append(f"{dest.name}: {exc}")
        return "; ".join(errors)

    def _apply_entries(self, entries):
        """在当前进程内原子写入全部条目；失败回滚已写文件。"""
        originals = {}
        for entry in entries:
            dest = entry["dest"]
            if dest.exists() and not dest.is_symlink():
                try:
                    originals[str(dest)] = (
                        dest.read_bytes(),
                        stat.S_IMODE(dest.stat().st_mode) & 0o777,
                    )
                except OSError as exc:
                    raise BackupError("io_error", str(exc)) from exc
            else:
                originals[str(dest)] = None
        try:
            for entry in entries:
                self._atomic_write(entry["dest"], entry["data"], entry["mode"])
        except Exception as exc:  # noqa: BLE001 - 写入失败回滚后抛出业务错误
            rollback_error = self._rollback(originals)
            if isinstance(exc, BackupError):
                if rollback_error:
                    raise BackupError(
                        exc.code, f"{exc.detail}; rollback: {rollback_error}"
                    ) from exc
                raise
            detail = f"{exc}; rollback: {rollback_error}" if rollback_error else str(exc)
            raise BackupError("io_error", detail) from exc

    def _write_pending(self, manifest, entries, source_name, safety_name):
        """把已校验恢复包写入 pending 目录，供 Kodi 下次启动前再次应用。"""
        try:
            os.makedirs(self.pending_dir, mode=0o700, exist_ok=True)
            os.chmod(self.pending_dir, 0o700)
        except OSError as exc:
            raise BackupError("io_error", str(exc)) from exc
        pending = self.pending_dir / PENDING_NAME
        marker = self.pending_dir / PENDING_MARKER
        if pending.is_symlink() or marker.is_symlink():
            raise BackupError("unsafe_path", "pending path is a symlink")
        manifest_bytes = json.dumps(manifest, ensure_ascii=False, sort_keys=True).encode("utf-8")
        tmp_fd = -1
        tmp_name = ""
        try:
            tmp_fd, tmp_name = tempfile.mkstemp(
                prefix=".dune-pending-", suffix=".zip", dir=str(self.pending_dir)
            )
            with os.fdopen(tmp_fd, "wb") as fh:
                tmp_fd = -1
                with zipfile.ZipFile(fh, "w", compression=zipfile.ZIP_DEFLATED) as zf:
                    zf.writestr(MANIFEST_NAME, manifest_bytes)
                    for entry in entries:
                        zf.writestr(entry["archive_path"], entry["data"])
                fh.flush()
                os.fsync(fh.fileno())
            os.chmod(tmp_name, 0o600)
            os.replace(tmp_name, pending)
            tmp_name = ""
            marker_data = json.dumps(
                {
                    "created": manifest.get("created", ""),
                    "source": source_name,
                    "safety_backup": safety_name,
                },
                ensure_ascii=False,
                sort_keys=True,
            ).encode("utf-8")
            m_fd, m_tmp = tempfile.mkstemp(
                prefix=".dune-pending-", suffix=".json", dir=str(self.pending_dir)
            )
            try:
                with os.fdopen(m_fd, "wb") as mf:
                    m_fd = -1
                    mf.write(marker_data)
                    mf.flush()
                    os.fsync(mf.fileno())
                os.chmod(m_tmp, 0o600)
                os.replace(m_tmp, marker)
                m_tmp = ""
            finally:
                if m_fd >= 0:
                    os.close(m_fd)
                if m_tmp:
                    try:
                        os.unlink(m_tmp)
                    except OSError:
                        pass
            self._fsync_dir(self.pending_dir)
        except Exception as exc:  # noqa: BLE001 - 清理临时文件并转业务错误
            if tmp_fd >= 0:
                try:
                    os.close(tmp_fd)
                except OSError:
                    pass
            if tmp_name:
                try:
                    os.unlink(tmp_name)
                except OSError:
                    pass
            if isinstance(exc, BackupError):
                raise
            raise BackupError("io_error", str(exc)) from exc

    def _clear_pending(self):
        for path in (self.pending_dir / PENDING_NAME, self.pending_dir / PENDING_MARKER):
            try:
                if path.exists() and not path.is_symlink():
                    path.unlink()
            except OSError:
                pass

    def restore_backup(self, zip_path, app_version="", kodi_version=""):
        with self._operation_lock():
            manifest, entries = self._validate_archive(zip_path)
            try:
                safety = self._create_backup_locked(PRE_RESTORE_PREFIX, app_version, kodi_version)
            except BackupError as exc:
                if exc.code == "no_files":
                    safety = None
                else:
                    raise
            safety_name = safety["name"] if safety else ""
            self._write_pending(manifest, entries, Path(zip_path).name, safety_name)
            try:
                self._apply_entries(entries)
            except Exception:
                self._clear_pending()
                raise
            return {
                "restored": len(entries),
                "safety_backup": safety_name,
                "created": manifest.get("created", ""),
                "app_version": manifest.get("app_version", ""),
                "kodi_version": manifest.get("kodi_version", ""),
                "pending_staged": True,
            }

    def apply_pending_restore(self):
        """Kodi 启动前由 systemd ExecStartPre 调用：应用并消费 pending 恢复包。"""
        pending = self.pending_dir / PENDING_NAME
        if pending.is_symlink() or not pending.is_file():
            return None
        try:
            with self._operation_lock():
                manifest, entries = self._validate_archive(pending)
                self._apply_entries(entries)
                self._clear_pending()
                return {
                    "restored": len(entries),
                    "created": manifest.get("created", ""),
                    "app_version": manifest.get("app_version", ""),
                }
        except BackupError:
            # 无效 pending 隔离为 .failed 并消费标记，避免每次启动重复失败/卡启动
            try:
                failed = self.pending_dir / PENDING_FAILED_NAME
                os.replace(pending, failed)
                try:
                    os.chmod(failed, 0o600)
                except OSError:
                    pass
                marker = self.pending_dir / PENDING_MARKER
                if marker.exists() and not marker.is_symlink():
                    marker.unlink()
            except OSError:
                pass
            raise


def _boot_log(message):
    path = os.environ.get("DUNE_RESTORE_LOG") or "/storage/.kodi/temp/log/dune-settings-restore.log"
    try:
        parent = os.path.dirname(path)
        if parent:
            os.makedirs(parent, exist_ok=True)
        with open(path, "a", encoding="utf-8") as fh:
            fh.write(f"{time.strftime('%Y-%m-%d %H:%M:%S')} {message}\n")
    except OSError:
        pass


def _cli_apply_pending(storage_root=None, pending_dir=None):
    root = storage_root or os.environ.get("DUNE_STORAGE_ROOT") or "/storage"
    pdir = pending_dir or os.environ.get("DUNE_PENDING_DIR") or None
    manager = SettingsBackup(root, pending_dir=pdir)
    try:
        result = manager.apply_pending_restore()
    except BackupError as exc:
        _boot_log(f"ERROR code={exc.code} detail={exc.detail}")
        return 0
    if result:
        _boot_log(f"applied files={result['restored']} created={result.get('created', '')}")
    return 0


def main(argv=None):
    args = list(sys.argv[1:] if argv is None else argv)
    if "--apply-pending" in args:
        root = None
        pending = None
        if "--storage-root" in args:
            idx = args.index("--storage-root")
            if idx + 1 < len(args):
                root = args[idx + 1]
        if "--pending-dir" in args:
            idx = args.index("--pending-dir")
            if idx + 1 < len(args):
                pending = args[idx + 1]
        return _cli_apply_pending(root, pending)
    print("usage: settings_backup.py --apply-pending [--storage-root DIR] [--pending-dir DIR]")
    return 2


if __name__ == "__main__":
    sys.exit(main())
