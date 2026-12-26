# R261 / beta106 门禁与推送记录

- 时间：2026-12-26
- 版本：`1.0.1R1beta106`（分支 `coreelec-21-cpm`）
- 结论：源码修复完成并提交推送；未 WB 构建，真机验收待 beta106 镜像。

## 门禁结果（两轮一致）
| 检查 | 结果 |
|---|---|
| `bash scripts/smoke-test-dune` 第 1 轮 | `PASS=365 FAIL=0 SKIP=113`（无构建产物，镜像级判据 SKIP） |
| `bash scripts/smoke-test-dune` 第 2 轮 | `PASS=365 FAIL=0 SKIP=113` |
| `bash scripts/lint.sh -v` 第 1 轮 | `FAIL=0 SKIP=1`（Python/Shell/C/kdk 全部通过；aarch64 交叉 ASan 未安装跳过） |
| `bash scripts/lint.sh -v` 第 2 轮 | `FAIL=0 SKIP=1` |
| `python3 -B tools/kodi-r243/test_volume_curve.py` | PASS（`R243 volume curve assertions OK`） |
| `kodi-132` 补丁零 fuzz 应用 | PASS（在 114/120/124/130 之后 `patch -p1 --fuzz=0 --batch --dry-run`） |
| `tools/emby-r146/compile_check_all.sh` | 本机缺少权威 Kodi 基线 tar，按设计返回 3 SKIP；WB 构建机需跑 31 补丁编译检查 |
| `dune-selftest v6.7 --sysroot` mock | 20s 四项全部 PASS（keymap/OSD/DHD overlay/截屏日志） |
| XML 解析 | `VideoOSD.xml`、`PlayerControls.xml`、`zz-bluray-playback.xml` 通过 `ET.parse` |
| Shell 语法 | `smp-affinity.sh`、`boot-trace.sh`、`skin-selfheal.sh`、`dune-selftest.sh` `bash -n`/`dash -n` 通过 |

## 关键文件 SHA256
```text
10d10e06c69973ee576436c415435bd7e07cb188c6b35b03d94efb09b5c97131  projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-132-r261-screenshot-overlay-only.patch
c53fd83154b975034be3cd405caebad4f218f845e0548057d1c45022818b142c  packages/mediacenter/kodi-theme-bluray/keymaps/zz-bluray-playback.xml
9ed25721daa3429bb79832d86d6856b7d46d27f29003482c4288b4d83f3ba1b2  packages/mediacenter/kodi-theme-bluray/files/1080p/VideoOSD.xml
c6951df129b01b2ae908da6bb4aad88315647e2f4889d65cff099c30061f5c76  packages/mediacenter/kodi-theme-bluray/files/1080p/PlayerControls.xml
020e8980065e00d7c3c065d7e0412de5552b4faa8657dead8685df5816b3e313  packages/addons/script/dune-features/scripts/dune-selftest.sh
c3750aad6af7b4dd4ce43c199b3441a60183216eb595aa7f8c28b1d2a9a5227a  packages/addons/script/dune-control/default.py
ffc5a4b06641fc8cd0359582aff2cb35cda8cfcf2ae3adb0f0bda6c43d7b1a3b  projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/coreelec/smp-affinity.sh
a4272d19e404184fd9136554b52f7b3061c6af059f12f9c63d88794ed4ab333f  projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/boot-trace.sh
4dda31d3c0353ad72d42ac66016feaa0a572164ae6e25b453a2dc70098e3e2cc  projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/skin-selfheal.sh
3e5e3904bd9b4dc95baa5bcafeec7ff9257c848f3090b6d54e0f18e3047bf038  projects/Amlogic-ce/packages/linux/udev.d/40-r256-io-tuning.rules
```

## 推送
- 远端：`git@github-dune:bike3097/dunehd-provision4k-firmware.git`，分支 `coreelec-21-cpm`
- 提交说明：`R261: beta105 日志一次性修复（快进快退步进/截屏overlay-only/启动/AC3）`
- 状态：本地提交并推送（见 `git log -1`）。
