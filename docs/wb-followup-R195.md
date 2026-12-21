# WB 交接：beta72 合入 R195（v5.1 日志复查补漏）并重编验收

日期：2026-12-21  
目标：`1.0.1R1beta72`（皮肤 rc155、dune-control 1.0.10、dune-selftest **v5.2**）  
关联：`docs/fix/R195_logv51_review_and_fixes.md`、`docs/wb-followup-R193.md`、`docs/wb-followup-R192-iso-playback.md`

## 一、WB 需要做的事

1. **拉取最新源码**：`dunehd-provision4k-firmware` 分支 `coreelec-21-cpm`，包含 R195 提交。
2. **确认 R192 Kodi C++ 补丁仍在构建树**（`docs/fix/patches/R192-iso-playback.patch`：PSR15 音频能力、ISO 跳过 ActiveArea 扫描、discSource 纳入 iso/img）；未合入则 `patch -p1 --dry-run` 后合入，否则 ISO 声音/卡顿修复不会生效。
3. **clean 重编 beta72**（至少重编 `kodi`、`CoreELEC-settings`、`kodi-fs-maintain`、`kodi-theme-bluray`、`kodi-addon-filteredmovies` 及镜像 manifest 注入阶段）：
   - R195 CoreELEC-settings 新补丁 `scripts/patch-r195-release-hint.py` 必须在 `post_patch` 成功输出 `[R195] release-notes boot.hint consume patched`；若出现 `[R195][WARN] ... anchor not found` 说明上游 `service.py` 版本变化，请贴出日志给开发更新锚点；
   - `kodi-fs-maintain` 安装阶段应输出 `/usr/bin/kodi-fs-maintain`（post_install 兜底拷贝）；service 应为 `ExecStart=/bin/sh /usr/bin/kodi-fs-maintain boot`；
   - 自检脚本镜像应为 v5.2；release-notes-1.0.1R1beta72 首行应显示 `dune-selftest v5.2`。
4. **构建后镜像核对（任一失败阻断发布）**：
   ```bash
   ls -l /usr/bin/kodi-fs-maintain              # 必须存在且 0755
   sh -n /usr/bin/kodi-fs-maintain              # 语法通过
   grep '^ExecStart=' /usr/lib/systemd/system/kodi-fs-maintain-boot.service   # /bin/sh /usr/bin/kodi-fs-maintain boot
   grep -q 'R195_RELEASE_HINT_CLEAR' /usr/share/kodi/addons/service.coreelec.settings/resources/lib/service.py 2>/dev/null || \
     grep -q 'R195_RELEASE_HINT_CLEAR' /usr/share/kodi/addons/service.coreelec.settings/service.py
   grep -n 'disc.playback' /usr/share/kodi/config/guisettings.xml   # 新刷机默认 2
   grep -n 'SELFTEST_VER=' /usr/lib/coreelec/dune-selftest.sh         # v5.2
   ```
   并确认 `smoke-test-dune` 的镜像断言 PASS（含 R195 `/usr/bin/kodi-fs-maintain` 可执行/语法、R195 补丁幂等、cn-defaults R195 迁移、selftest 5.2 停止键不误报）；把完整 stdout 与退出码存档。
5. **更新站点/发布页**：将 `dune-selftest.txt` 更新为镜像内 v5.2 版本并同步 SHA256；release-notes beta72 已写入 R195 条目，请保持一致。

## 二、beta72 真机验收（先保留旧 `/storage` 升级，再新刷机复核）

### A. R195（v5.1 日志复查补漏）

1. **发布说明只弹一次**：升级 beta72 后首次启动允许出现一次 Release Notes；随后 `systemctl restart kodi` 两次，等待 >10s，不应再自动加载 `DialogTextViewer.xml` / 抢焦点；检查 `/storage/.config/boot.hint` 为 `OK`。
2. **存量 `disc.playback` 迁移**：升级前若 `/storage/.kodi/userdata/guisettings.xml` 为 `disc.playback=1`，升级启动后应变为 `2`（`/storage/.config/.cn-defaults-r195-disc-playback` 标记存在）；手动改为 0/1 后重启应保留。
3. **文件维护服务**：`systemctl status kodi-fs-maintain-boot.service --no-pager -l` 不再 failed/203/EXEC；`systemctl --failed` 无失败单元；自检 v5.2 section 18 显示 `[PASS] 文件维护服务`。
4. **自检 v5.2**：真机运行 `sh /storage/dune-selftest.txt --no-bundle`，预期 `皮肤播放页停止键` PASS（不再 WARN），WARN 应不再出现上述两项；若仍有 WARN 请贴完整报告。

### B. R192/R193/R194 回归（与 R193 文档相同）

5. Emby 直出 1917 ISO：有声音（6 条音轨可选，默认 TrueHD Atmos 8ch）；播放中 OSD 可呼出并上下左右移动；91 GB ISO 不卡顿、不无限 `worker reset`；停止后重开不再 `FastVFS open failed`/`no scannable .m2ts`。
6. 播放 OSD 更多/画质浮层无白底白字；海报墙排序面板无白块；详情页长简介自动上滚；详情页搜索进检索页；DuneRemote 监控页视频编码/分辨率/帧率有值（v1.3.7 APK 已交付）。

## 三、设备侧清理

刷 beta72 前/首次启动后删除 beta71 测试残留 overlay，避免遮蔽系统预装插件：

```bash
rm -rf /storage/.kodi/addons/plugin.video.filteredmovies
rm -f /storage/screenshots/screenshot00000.png
systemctl restart kodi
```

## 四、已知非阻断项

- kodi.log 中 `unsupported protocol(emby)`（3 条）、`unhandled libbluray event 34`（2 条）、JSONRPC SettingList/UPower 噪声属无害提示；后续如需彻底静默再排 Kodi 补丁。
- 日志包含 guisettings 明文默认 Web 口令、Emby 用户名/内网地址及 fw_printenv 设备标识；对外转发前请脱敏。
- 本机 VM 无 ant/aarch64 交叉 ASan 工具链与完整镜像，相关门禁请在 WB 构建环境补跑。

---

## 附：R196 后续补注

本文件编写的 R195 结论中“Emby 192 条重复 episode 清理已正常”已被后续测试日志复查推翻：R196（`bb6ddd1d86`）确认根因为 `CleanupStale` 调用 `GetEpisodesNav("videodb://tvshows/titles/", ..., idShow)` 时 itemType 为 tvshows、`tvshowid` 被忽略，导致每轮同步全库枚举并误删 192 条分集。请 WB 以 `docs/wb-followup-R196.md` 为最新交接与回执，beta72 构建时一并合入 R196 并清理旧 overlay。
