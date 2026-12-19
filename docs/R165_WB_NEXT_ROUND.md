# R165 下一轮执行文档（beta68 clean build 与真机验收补充）

日期：2026-12-19
分支：`coreelec-21-cpm`
基线：`ca346784b4`（R164）+ R165 修复提交（`kodi-102-native-emby.patch`、`scripts/smoke-test-dune`）
目标：WB 在构建机 clean build `1.0.1R1beta68`，完成 R164 + R165 全部门禁和真机验收后再发布。

> 根因与日志证据见 `docs/fix/R165_BETA67_STABILITY_EMBY_VFS_FIX.md` 与 `docs/fix/R164_BETA67_BOOT_CRASH_FIX.md`。本文件聚焦 WB 可执行动作和验收标准。

---

## 一、P0（阻塞发布）

### P0-01 停止分发 beta67

- 站点下线/替换 `1.0.1R1beta67`；公告说明 beta67 存在 LTO/ICF 错折叠（按键/向导/蓝光 ISO 播放等路径崩溃）与 Emby 同步联网探测缺陷，请用户不要继续刷入。
- 已刷 beta67 的用户：保留 `/storage/.r164/` 应急挂载（`kodi-beta67-fixed2.bin` + `wizard-fixed.xml` + `autostart.sh`），**删除** `/storage/.kodi/userdata/advancedsettings.xml` 中的 `dateadded=0`，等待 beta68；不要把 `/storage/.r164/` 打进固件。

### P0-02 拉取最新并确认 R165 落地

```bash
git fetch origin coreelec-21-cpm
git checkout coreelec-21-cpm && git pull --ff-only
git log --oneline -5      # 必须包含 R164 与 R165 提交
grep -n "ClassifyEmbyPath" projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch
grep -n "R165" scripts/smoke-test-dune
bash scripts/lint.sh -v
bash scripts/smoke-test-dune   # 期望 FAIL=0；34 原生 Emby 断言 PASS；SKIP 需逐条说明
```

### P0-03 Kodi clean build（禁止增量复用旧目标文件）

beta67 的致命缺陷来自 GCC 14.2.0 + LTO/IPA-ICF 与旧目标文件复用，**beta68 必须全新 clean build**：

```bash
# 1) 确认 R164 package.mk 已禁 LTO/ICF
grep -nF 'PKG_KODI_USE_LTO=""' projects/Amlogic-ce/packages/mediacenter/kodi/package.mk
grep -nF -- '-fno-lto -fno-ipa-icf' projects/Amlogic-ce/packages/mediacenter/kodi/package.mk

# 2) 清理 Kodi 包构建目录、解包源码、stamp 与旧产物（路径按构建机实际 PROJECT/DEVICE）
rm -rf build.*/build/kodi-e0614* build.*/sources/kodi/kodi-e0614* \
       build.*/stamps/kodi/* build.*/packages/mediacenter/kodi/*
export CCACHE_DISABLE=1

# 3) 全量 release + mkimage
env PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release 2>&1 | tee /tmp/r165-release.log
env PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image mkimage 2>&1 | tee /tmp/r165-mkimage.log
```

构建日志必须满足：
- 出现 `[R164] Kodi: disable LTO + IPA-ICF` 与 `-fno-lto -fno-ipa-icf` 实际编译参数；
- Kodi patch 应用日志包含 `kodi-102-native-emby.patch`（新 `EmbyFile.cpp` 332 行 hunk 应用成功）；
- 无“删除 stamp 后增量编译”的复用路径；确认 `kodi.bin` 构建时间晚于本次清理时间。

### P0-04 构建产物 ABI 门禁

```bash
python3 projects/Amlogic-ce/packages/mediacenter/kodi/scripts/verify-kodi-bin.py --self-test
python3 projects/Amlogic-ce/packages/mediacenter/kodi/scripts/verify-kodi-bin.py <build>/kodi.bin
```

必须确认：
- `CPeripheral::~CPeripheral` / `CPeripheral::PersistSettings(bool)` 不再同地址；
- `CDVDInputStreamBluray::GetState`、`CDVDInputStreamNavigator::GetState`、`DVDStateSerializer::DVDStateToXML`、`CBlurayStateSerializer::BlurayStateToXML` 不再同地址；
- `CWakeOnAccess::SaveToXML`/`SaveMACDiscoveryResult`、`CMediaSourceSettings::Save()` 两个重载、`CFavouritesService::Persist`/`Save` 不再同地址；
- `CEmbyFile::Exists`、`CEmbyFile::Stat` 符号存在且来自新编译目标（可用 `strings`/反汇编确认无 `ResolvePlaybackUrl` 调用路径；
  或在宿主跑 `scripts/smoke-test-dune` 的 R165 断言）。

### P0-05 镜像级门禁

```bash
bash scripts/smoke-test-dune 2>&1 | tee /tmp/r165-smoke-image.log
# 期望 FAIL=0、SKIP 为 0；若仍有 SKIP，逐条说明缺失产物
```

并检查镜像内：
- `/usr/lib/kodi/kodi.sh` 为 R164 新版（含 gdb TERM+2s+KILL 看门狗、EDID 恢复自动重启 Kodi 逻辑）；
- `/usr/lib/kodi/aml-wait-for-dispcap.sh` 含 90s 超时 pending 标记；
- 首次向导 XML 为 R164 修复版（1500/1501 无动态 visible）；
- 默认语言简体中文、按键音关闭、默认缓存策略与 R163 前一致（未回退）；
- 默认无 `advancedsettings.xml` 的 `dateadded=0`。

---

## 二、P1 真机验收（刷 beta68 后逐项打勾，记录日志）

### 2.1 首次启动与操作稳定性

- 刷机首次进向导：SSH/SMB 单选文字在框内、焦点正常、遥控可完成向导；无 `Control 1500 ... can't` 日志。
- 进入桌面后连续快速按遥控（上下左右/确认/返回/主页/菜单）5 分钟：无卡死、无自动重启、无新 crashlog。
- 反复待机唤醒、重启、关机各 3 次：关机/重启不卡 90 秒；EDID 缺失时可自动恢复字体。

### 2.2 Emby 同步与原生 VFS（R165 重点）

清空或复用测试 Emby 库（230 部电影），开启视频库 `dateadded=1` 默认行为：
- 冷启动同步计时，目标：同步期间 `EmbyService: resolved playback` **不再逐片刷屏**；记录实际同步耗时（预期显著低于 beta67 的 ~10 分钟）。
- 日志中 `Open - error probing input format, emby://play/...` 不再大量出现（允许实际播放时出现）。
- 浏览 Emby 库、切换分类、打开详情页、封面/背景图加载正常（验证 `Stat` 返回 `S_IFREG`、`S_IFDIR` 未破坏浏览/图片缓存）。
- 播放 Emby 普通电影、ISO 影片、STRM 302 影片各至少 1 次，起播、拖动、暂停、停止正常。
- 检查 `/storage/.kodi/temp/kodi.log` 无 `CEmbyFile` 相关错误/异常。

### 2.3 蓝光 ISO 与播放

- 播放蓝光 ISO ≥ 10 分钟，暂停/继续/停止/重新播放；确认无 `Failed to serialize Bluray state`、无 crashlog。
- 检查蓝光续播/状态保存功能正常（beta68 禁 ICF 后不应再用 `fixed2` 的 `return false`）。
- 播放 4K DV + SRT 字幕验证 R163 L5 signal mode 行为未回退。

### 2.4 稳定性观察

- 连续运行 ≥ 2 小时（含待机唤醒、Emby 浏览、本地 NAS 播放），无崩溃、无服务卡死；记录 `systemctl show kodi -p NRestarts` 和 crashlog 数量。

---

## 三、P2 构建/发布记录

- 在发布说明记录：beta68 必须为 clean build；Kodi 禁 LTO+ICF；含 R165 Emby VFS 修复；beta67 用户需刷 beta68，不建议停留 beta67 应急状态。
- 归档 `/tmp/r165-release.log`、`/tmp/r165-mkimage.log`、`/tmp/r165-smoke-image.log`、真机验收日志/crashlog 清单。
- 若 P0/P1 任一项不通过：不发布 beta68，把失败项、日志、复现步骤提交给开发继续定位。
