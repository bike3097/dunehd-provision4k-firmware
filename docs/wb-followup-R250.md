# R250 WB 交接（并入 beta97）

- 构建目标：`1.0.1R1beta97`（与 R249 同一版本，尚未构建）；皮肤 `2.0.0~rc174`、`script.dune-control 1.0.17` 需重新打包；Kodi 补丁序列与 TinyPPI/FilteredMovies/dune-features/dune-selftest 不变。
- 本轮代码变更：
  1. 皮肤 `Home.xml`/`SkinSettings.xml`/`Variables.xml` 恢复 R242 前形态（7 槽×9 候选、63 个 HomeNavButton、影片/连续剧固定原生 `videodb://`，删除 1164–1170 剧库按钮/焦点）、`Includes.xml` 移除 `act3/cond3`；双语 strings 删 `#31874`。
  2. `script.dune-control 1.0.17`：删除槽位 `juku` 与字符串 `#30651`；保留 Emby 开关与禁用保护；`addon.xml`/`package.mk` 升 1.0.17。
- 构建/真机检查：
  1. WB 跑 `compile_check_all.sh`（27 补丁不变，本轮未动 Kodi 补丁）、打包皮肤与 dune-control；`scripts/smoke-test-dune` 两轮通过。
  2. 真机确认底部导航任意槽打开选择框为 10 项（无「剧库」），主页不再出现剧库入口，影片/连续剧直接进原生 Kodi 视频库；已安装原版 `plugin.video.juku` 的机器从插件入口可正常打开/播放。
  3. 旧设备 `home.slotN=juku` 应显示该槽默认按钮不空槽，重新选一次槽位即恢复。
  4. Emby 开关、关闭后停同步/清 `emby://` 条目、重新开启全量同步、rc173 海报墙返回无淡出等待继续回归。
- SSH 反馈结论（供 WB 内核排查引用，不改 sshd）：
  - 依据 `dune-logs-v6.4` 的 `journalctl.txt`：sshd 自 01:26:09 起监听 0.0.0.0:22 与 ::22，无重启/认证失败；21:21:16 登录；21:28:49 RCU stall、21:29:15 CPU1 soft lockup 22s（`__do_softirq`）、21:29:18 解码器 reset 同刻 sshd 会话 reset，21:29:42 重连成功。
  - 结论：SSH 短暂失联是内核 CPU1 软中断锁死/解码器 Reset 的连带现象，与 R249 的 linux-amlogic 内核排查项合并，不需要改 sshd/防火墙。
- 已知未验证：真实 aarch64 完整构建、皮肤 rc174 实际加载、旧配置回退、原版剧库独立使用真机复测；本机无 Kodi 基线 tar/构建环境。
