# R291：bxy007/CoreELEC X10.6.1 兼容移植与不兼容隔离

- 对应版本：`1.0.1R1beta125`
- 来源：`https://github.com/bxy007/CoreELEC` @ `e9978f29`（Release `X10.6.1`，2026-12-14）；关联子仓库 `bxy007/xbmc` @ `4a8c790`、`bxy007/service.coreelec.settings` @ `5628110`
- 原则：**只移植经零 fuzz 与真实交叉编译验证、且与 DuneHD 定制层无冲突的改动**；不兼容项明确隔离，不混刷、不推翻 R274/R251/R261/R282 等既有修复

## 1. 上游基线核对（先确认哪些不需要移植）

| 基线项 | X10.6.1 | beta124 | 结论 |
|---|---|---|---|
| 内核 `avdvplus/linux-amlogic` | `fb3ddc33…` | `fb3ddc33…` | 一致 |
| Kodi `avdvplus/xbmc` | `e0614d7a…` | `e0614d7a…` | 一致 |
| `CoreELEC-settings` | `53345322…` | `53345322…` | **本轮升级到 `5628110…`** |
| `ap6xxx-aml` | `c952e407…` | `c952e407…` | 一致 |
| 通用 Kodi 补丁 20 个 | 一致 | 一致 | 无需移植 |
| libbluray 补丁 41 个（含 `libbluray-68` DV EL 注册恢复） | 一致 | 一致 | **X10.6.1 第 4 条已在 beta124 逐字节包含** |
| `libbluray-69` udfread 大小写不敏感 | 无 | 有 | beta124 独有，保留 |
| `filecache.memorysize` 默认 256 MiB | `4a8c790` | beta124 已为 256 | 行为已具备，无需移植 |
| `connman-07` (`is_vpn6` 误用 ipv4_config) | 有 | 1.44 已内含 | 无需移植 |

## 2. 本轮兼容移植（3 项，全部零 fuzz 通过）

### 2.1 CoreELEC-settings 基线升级

`533453227da6930d7f192788c602a6a14553defa` → `5628110ccb65846ac82350920096b09bd6f5b2ad`（`bxy007/service.coreelec.settings`，7 个增量提交）：

- 对应 X10.6.1 Release 第 5 条「优化 CoreELEC 设置中的更新检查，解决网络异常时设置菜单卡顿、内容空白」
- `f83ab02` 修非 ASCII 更新通道与设置/更新 I/O 加固；`5628110` 手动发布目录只用配置 feed；`19fd7de` 仅在启用时检查更新；`c7c0124` 取消超时 D-Bus 调用；`18bc305`/`c7d5280` 蓝牙电量与启动连接优化；`85e3b66` Samba 设置立即生效
- 打包 SHA256 `9bc94cf0b8387becc5b855aec0cabad4068acb34f2e8f08f25fc64dae4c5be7f`，已缓存 `sources/CoreELEC-settings/`

**兼容性验证**：

- `0001-open-configuration-window-direct-module.patch` 零 fuzz 应用成功（有 line offset，fuzz=0）
- 9 个 `post_patch` 脚本全部通过：R24、R158、R164、R159、R195、R217、R228 均成功；R26 仅两处 `[WARN]`（`service.py` openConfigurationWindow guard、`updates.py` check_updates_v2），经核对系上游 `5628110` 已合入 `[Aurora4Pro]` 兼容逻辑与 `if update_json:` 真值判断，**非回归**
- 预防措施：构建时仍应核对 `post_patch` 日志中 R26 的 WARN 仅为上述两项

### 2.2 新增第 36 个 Kodi 补丁 `kodi-137-r291-bluray-refresh-title.patch`

移植 `bxy007/xbmc` `0f1208f`（`Bluray: refresh active title info after direct SetState selection`），改 `xbmc/cores/VideoPlayer/DVDInputStreams/DVDInputStreamBluray.cpp` 两处 hunk：蓝光直接 `SetState` 定位后刷新活动标题信息，减少 ISO/蓝光直接定位时标题状态滞后。

### 2.3 新增第 37 个 Kodi 补丁 `kodi-138-r291-stereo-gui-thread.patch`

移植 `bxy007/xbmc` `758307c`（`GUI: defer off-thread stereo setting changes to the GUI thread`），改 `xbmc/guilib/StereoscopicsManager.cpp` 一处 hunk：线程外的立体声设置变更延迟到 GUI 线程执行，避免 3D/立体声模式切换时的跨线程竞争。

两项补丁均在「权威 Kodi 基线 + cpm 既有 35 补丁」的模拟树上使用 `patch -p1 --fuzz=0` 累积验证通过，并由 `tools/emby-r146/compile_check_all.sh` 统一进行 37 补丁零 fuzz 与真实交叉编译检查。

## 3. 不兼容隔离清单（明确未移植）

在「权威 Kodi 基线 + cpm 35 补丁」上逐项 dry-run 的结果：

以下上游提交的失败 hunk 合计 **112+ 处**，全部属于与 DuneHD 定制层不兼容：

| 上游提交 | 内容 | 失败 hunk 数 | 隔离原因 |
|---|---|---|---|
| `8c0131d` | MVC 网络 ISO 顺序预读 | 29 | 与 FastVFS / ISO 流 / R249 缓存补丁大面积冲突 |
| `1f24156` | FileCache Linux 网络挂载预读 | 17 | 同上；且 `FileCache.h`/`IFileTypes.h` 已被 cpm 定制 |
| `67fb857` | MVC ISO 在 SMB/NFS 上的共享预读 | 52 | 同上 |
| `f71c440` | all-files 模式 MVC 预读 | 14 | `UDFBlockInput` 基线差异大 |
| `dacc989` | 跳过未用 MVC view / loopback 网络镜像 | 6 | `DVDInputStreamBluray.cpp` 已被 R134/R135/R266 深度改动 |
| `2c2249a` | Kodi 22 实时启动同步与流打开中止 | 70 | 与 cpm 35 补丁及 R251/R282 退出链路冲突 |
| `bce454a`/`e4a5737` | DemuxFFmpeg 慢读与 HLS 单次打开 | 2 / 7 | 与 R121/R122 双轨 ISO 补丁冲突 |

其余明确不移植项：

- **内核 54 个增量提交**（`bxy007/linux-amlogic`）：涉及 R251/R261 IRQ 亲和性、103 `dhdpci.ko` overlay、DHD 驱动与 `smp-affinity.sh`，高风险，保持 4.9.269 基线不变
- **TinyPPI 换基线**：beta124 用 DuneHD 定制版 `1cf129fa` + 2 个 Dune 补丁（Web Dashboard/设置），A 侧 `fc325e7c` + `0004-hdr10-vs10-dv-output-metadata.patch` 会丢失 Dune 定制
- **`media_modules-aml` 4 个提交**：与 DuneHD 视频输出/VS10 定制耦合，不纳入
- **皮肤/驱动/dovi5 机制**：A 侧 `skin.avdvplus.estuary`、`dhdpci.ko`（4,432,304 B）、不自带 dovi5 blob；beta124 保留 `skin.bluray`、103 overlay（3,009,968 B）、内置 `dovi5-blob.ko`

**不可混刷**：两侧 `kodi.bin`、`dhdpci.ko`、`libudfread.so.3.0.0`、皮肤、systemd unit 与 dovi5 机制均不互换。

## 4. 真机验收要点（代理未执行，不冒充完成）

1. 设置页「关于」进入与从主页「网络」一键落网正常（R26/0001 兼容验证）
2. 系统 → CoreELEC 更新检查在离线/中文通道下不卡顿、不空白（X10.6.1 第 5 条）
3. 播放 UHD ISO / 蓝光原盘 ≥8 秒后重启 Kodi，确认 4–8 秒 `Deactivated successfully` 干净退出、无 `stop-sigterm timed out`/`SIGKILL`（R282/R288 累计项）
4. 3D/立体声模式切换与 R279 虚拟环绕动态项无异常
5. `dune-selftest` v6.12 全项 `FAIL=0 WARN=0`，R281 失败单元清零
