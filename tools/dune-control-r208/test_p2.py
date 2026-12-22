#!/usr/bin/env python3
"""R208 P2 ops_tools 离线单测（不依赖 Kodi / 真机）。"""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ADDON = ROOT / "packages/addons/script/dune-control"
sys.path.insert(0, str(ADDON))

# pylint: disable=wrong-import-position
import ops_tools as ops  # noqa: E402


class OpsRedactionTests(unittest.TestCase):
    def test_redact_secrets(self) -> None:
        text = (
            "password=abc123 token: xyz Authorization: Bearer zzz "
            'https://user:pass@example.com/a "token": "jsonsecret" '
            "X-Emby-Token: embytoken"
        )
        out = ops.redact_text(text)
        for secret in ("abc123", "xyz", "zzz", "user:pass", "jsonsecret", "embytoken"):
            self.assertNotIn(secret, out)
        self.assertIn("***", out)


class OpsFastVfsTests(unittest.TestCase):
    SAMPLE = (
        "2026-01-01 FastVFS: LRU config block=1MB total=100MB max_blocks=100\n"
        "2026-01-01 FastVFS: close summary reads=10 bytes=10485760 seeks=2 "
        "lru_hit=8 lru_miss=2 ring_fill=7 resets=0 tail_ok=1 tail_fail=0 errors=0 "
        "elapsed_ms=1200 url=http://host/emby/movie.mkv?api_key=secret123|token=x\n"
    )

    def test_parse_and_report(self) -> None:
        cfg = ops.parse_fastvfs_config(self.SAMPLE)
        self.assertEqual(cfg, {"block_mb": 1, "total_mb": 100, "max_blocks": 100})
        rows = ops.parse_fastvfs_summaries(self.SAMPLE)
        self.assertEqual(len(rows), 1)
        row = rows[0]
        self.assertEqual(row["reads"], 10)
        self.assertEqual(row["hit_rate"], 80.0)
        self.assertNotIn("secret123", row["url"])
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            log_dir = root / ".kodi/temp"
            log_dir.mkdir(parents=True)
            (log_dir / "kodi.log").write_text(self.SAMPLE, encoding="utf-8")
            stats = ops.fastvfs_stats(root)
            self.assertEqual(stats["config"]["total_mb"], 100)
            self.assertEqual(stats["hit_rate"], 80.0)
            report = ops.format_fastvfs_report(stats)
            self.assertIn("命中率 80.0%", report)
            self.assertNotIn("secret123", report)

    def test_restart_dry_run(self) -> None:
        self.assertTrue(ops.restart_kodi(dry_run=True))
        self.assertIn("systemctl restart kodi", " ".join(ops.kodi_restart_argv()))


class OpsStorageTests(unittest.TestCase):
    def test_disk_snapshot_and_levels(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            entries = ops.disk_snapshot([tmp, "/definitely/missing"])
            self.assertEqual(len(entries), 1)
            self.assertEqual(entries[0]["path"], tmp)
            self.assertIn(entries[0]["level"], ("ok", "warn", "critical"))
            self.assertIn("可用", ops.format_disk_report(entries))
        self.assertEqual(ops.format_disk_report([]), "未检测到可用存储路径")

    def test_usb_snapshot_with_fake_sysfs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            sys_block = Path(tmp) / "block"
            dev = sys_block / "sda"
            (dev / "device").mkdir(parents=True)
            (dev / "size").write_text("2048000\n", encoding="utf-8")
            (dev / "device/vendor").write_text("SanDisk\n", encoding="utf-8")
            (dev / "device/model").write_text("USB\n", encoding="utf-8")
            (sys_block / "sda1").mkdir()
            (sys_block / "sda1/size").write_text("2048000\n", encoding="utf-8")

            def fake(*_args, **_kwargs):
                return subprocess.CompletedProcess(
                    "smartctl", 0, "SMART overall-health self-assessment test result: PASSED\n", ""
                )

            devices = ops.usb_storage_snapshot(sys_block=sys_block, smart_runner=fake)
            self.assertEqual(len(devices), 1)
            self.assertEqual(devices[0]["device"], "/dev/sda")
            self.assertEqual(devices[0]["smart"], "passed")
            text = ops.format_usb_report(devices)
            self.assertIn("SanDisk USB", text)
            self.assertIn("SMART 通过", text)
        self.assertEqual(ops.format_usb_report([]), "未检测到 USB/SD 块设备")

    def test_recordings_delete_guard(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "rec"
            root.mkdir()
            keep = root / "a.ts"
            keep.write_bytes(b"1234")
            (root / "note.txt").write_text("x", encoding="utf-8")
            info = ops.recordings_snapshot(root)
            self.assertEqual(info["count"], 1)
            self.assertEqual(info["bytes"], 4)
            self.assertIn("录像目录", ops.format_recordings_report(info))
            with self.assertRaises(ops.OpsError):
                ops.delete_recording(root / "note.txt", root)
            outside = Path(tmp) / "outside.ts"
            outside.write_bytes(b"x")
            with self.assertRaises(ops.OpsError):
                ops.delete_recording(outside, root)
            self.assertEqual(ops.delete_recording(keep, root), 4)
            self.assertFalse(keep.exists())
        self.assertIn("不存在", ops.format_recordings_report({"exists": False, "root": "/x"}))


class OpsMountTests(unittest.TestCase):
    @staticmethod
    def _runner_factory(fail_on: str | None = None):
        calls: list[list[str]] = []

        def run(argv, **_kwargs):
            calls.append(list(argv))
            code = 1 if fail_on and fail_on in argv else 0
            return subprocess.CompletedProcess(argv, code, "ok", "boom" if code else "")

        run.calls = calls  # type: ignore[attr-defined]
        return run

    def test_validate_and_render(self) -> None:
        spec = ops.MountSpec("smb", "nas1", "192.168.1.10", "media", "u", "p", "WORKGROUP")
        unit, cred = ops.render_mount_unit(spec, "/storage")
        assert cred is not None
        self.assertIn("What=//192.168.1.10/media", unit)
        self.assertIn("Where=/storage/mounts/nas1", unit)
        self.assertIn("credentials=/storage/.config/dune-settings/mount-nas1.cred", unit)
        self.assertIn("password=p", cred)
        nfs = ops.MountSpec("nfs", "nfs1", "192.168.1.11", "volume1/video", read_only=True)
        unit_n, cred_n = ops.render_mount_unit(nfs, "/storage")
        self.assertIsNone(cred_n)
        self.assertIn("What=192.168.1.11:/volume1/video", unit_n)
        self.assertIn(",ro", unit_n)
        with self.assertRaises(ops.OpsError):
            ops.validate_mount_spec(ops.MountSpec("smb", "Bad Name", "h", "s", "u"))
        with self.assertRaises(ops.OpsError):
            ops.validate_mount_spec(ops.MountSpec("nfs", "n1", "h", "s", "u"))
        with self.assertRaises(ops.OpsError):
            ops.validate_mount_spec(ops.MountSpec("ftp", "n1", "h", "s"))

    def test_apply_list_remove(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            spec = ops.MountSpec("smb", "nas1", "nas.local", "media", "user", "pass")
            runner = self._runner_factory()
            result = ops.apply_mount(spec, root, runner=runner)
            self.assertEqual(result["unit"], "storage-mounts-nas1.mount")
            unit_path = root / ops.SYSTEMD_REL / "storage-mounts-nas1.mount"
            self.assertTrue(unit_path.is_file())
            cred = root / ".config/dune-settings/mount-nas1.cred"
            self.assertEqual(cred.stat().st_mode & 0o777, 0o600)
            self.assertIn("enable", runner.calls[1])  # type: ignore[attr-defined]
            listed = ops.list_mounts(root)
            self.assertEqual(len(listed), 1)
            self.assertEqual(listed[0]["name"], "nas1")
            self.assertTrue(ops.remove_mount("nas1", root, runner=runner))
            self.assertFalse(unit_path.exists())
            self.assertFalse(cred.exists())
            with self.assertRaises(ops.OpsError):
                ops.remove_mount("nas1", root, runner=runner)
            bad = self._runner_factory(fail_on="restart")
            with self.assertRaises(ops.OpsError):
                ops.apply_mount(spec, root, runner=bad)
            self.assertFalse(unit_path.exists(), "failed apply must roll back unit")
            self.assertFalse(cred.exists(), "failed apply must roll back credentials")

    def test_speed_test(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            result = ops.speed_test(tmp, size_mb=1)
            self.assertEqual(result["bytes"], 1024 * 1024)
            self.assertGreater(result["write_mb_s"], 0)
            self.assertGreater(result["read_mb_s"], 0)
            self.assertEqual(list(Path(tmp).iterdir()), [])
            with self.assertRaises(ops.OpsError):
                ops.speed_test(Path(tmp) / "missing", 1)


class OpsSkinResetTests(unittest.TestCase):
    def test_schedule_and_apply(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            settings = root / ".kodi" / ops.SKIN_SETTINGS_REL
            settings.parent.mkdir(parents=True)
            settings.write_text("<settings><setting id='ui.theme'>1</setting></settings>", "utf-8")
            plan = ops.schedule_skin_reset(root)
            self.assertTrue(Path(plan["backup"]).is_file())
            self.assertTrue(Path(plan["marker"]).is_file())
            self.assertTrue(ops.apply_pending_skin_reset(root))
            self.assertFalse(settings.exists())
            self.assertTrue(Path(plan["backup"]).is_file())
            self.assertFalse(ops.apply_pending_skin_reset(root))


class OpsDiagnosticsTests(unittest.TestCase):
    def test_export_redacts_and_excludes_session(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            log_dir = root / ".kodi/temp"
            log_dir.mkdir(parents=True)
            (log_dir / "kodi.log").write_text(
                "password=topsecret\n" + OpsFastVfsTests.SAMPLE, encoding="utf-8"
            )
            control_log = log_dir / "log"
            control_log.mkdir()
            (control_log / "dune-control.log").write_text("token=abc\n", encoding="utf-8")
            (root / ".kodi/userdata").mkdir(parents=True)
            (root / ".kodi/userdata/emby_session.json").write_text(
                '{"access_token":"emby-secret"}', encoding="utf-8"
            )
            selftest = root / "dune-selftest-v5.2-old.txt"
            selftest.write_text("selftest report\n", encoding="utf-8")
            result = ops.export_diagnostics(root, include_selftest=True)
            zip_path = Path(result["path"])
            self.assertTrue(zip_path.is_file())
            self.assertEqual(zip_path.stat().st_mode & 0o777, 0o600)
            self.assertEqual(result["selftest"], "latest_existing")
            with zipfile.ZipFile(zip_path) as archive:
                names = set(archive.namelist())
                self.assertIn("logs/kodi.log", names)
                self.assertIn("logs/dune-control.log", names)
                self.assertIn("system-info.txt", names)
                self.assertIn("fastvfs-report.txt", names)
                self.assertIn("manifest.json", names)
                self.assertFalse(any("emby_session" in name for name in names))
                blob = b"".join(archive.read(name) for name in names).decode("utf-8", "replace")
                self.assertNotIn("topsecret", blob)
                self.assertNotIn("emby-secret", blob)
                self.assertNotIn("secret123", blob)
                manifest = json.loads(archive.read("manifest.json").decode("utf-8"))
                self.assertTrue(manifest["redacted"])
            self.assertEqual(Path(result["path"]).parent, root / ops.DIAG_DIR_NAME)


if __name__ == "__main__":
    unittest.main(verbosity=2)
