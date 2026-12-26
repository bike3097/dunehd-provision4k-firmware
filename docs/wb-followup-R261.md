# WB 交接单 R261 / beta106（皮肤 2.0.0~rc175，dune-control 1.0.17，dune-features 1.0.14，dune-selftest v6.7）

## 需 WB 构建机执行
1. 干净解包源码树，确认 `DUNE_RELEASE_TAG="1.0.1R1beta106"`，执行 `bash tools/emby-r146/compile_check_all.sh`：应依次应用 31 个内置补丁（新增第 31 个 `kodi-132-r261-screenshot-overlay-only.patch`，零 fuzz）。
2. 重新构建 Kodi 21.3（补丁 132 将 `xbmc/utils/ScreenshotAML.cpp` 改为仅输出 GL GUI 覆盖层，停用 amvideocap 视频层混入）。
3. 重新构建 `ap6xxx-aml`：仓库已物理删除 `usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`（103.20.56.42/4.9.255 预编译），改由 `packages/linux/ap6xxx-aml`（101 源码 c952e407）与 4.9.269 同树生成 `dhdpci.ko`；请确认镜像 `/usr/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko` 存在且 `modinfo` 的 vermagic 与内核一致，`/usr/lib/kernel-overlays/.../ap6xxx-aml/` 下不再有旧 overlay。
4. 打包皮肤 keymaps/XML、`dune-control/default.py`、`skin-selfheal.sh`、`boot-trace.sh`、`smp-affinity.sh`、`40-r256-io-tuning.rules` 与 `dune-selftest v6.7`（`/storage/dune-selftest.txt`）。
5. 运行门禁：`bash scripts/smoke-test-dune`、`bash scripts/lint.sh -v`、`bash tools/emby-r146/compile_check_all.sh`。

## 变更清单
- 快进/快退：`packages/mediacenter/kodi-theme-bluray/files/1080p/VideoOSD.xml`、`PlayerControls.xml` 改为 `SmallSkipBackward/Forward`；`keymaps/zz-bluray-playback.xml` 在 remote 与 keyboard 双层覆盖 `forward/reverse/f/r/fastforward/rewind` → `PlayerControl(SmallSkipForward/Backward)`（单次 30s，不再持续倍速）。
- 截屏：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-132-r261-screenshot-overlay-only.patch`（240 行；移除 amvideocap/GE2D/AT_END 视频层路径，只保留 GL 覆盖层+黑底；INFO 日志 `R261 clean overlay screenshot`）。
- 启动：删除 DHD overlay `dhdpci.ko`；`smp-affinity.sh`（dirname 修 EIO、无 stdout 污染）；`boot-trace.sh`（每 4 轮 sync）；`skin-selfheal.sh`（启动前校验/隔离非法皮肤 settings.xml）；`40-r256-io-tuning.rules`（删除 nr_requests=128）。
- dune-control：AC3 设置 RPC 不可见时回退 `guisettings.xml`，写入被拒输出开启直通提示。
- selftest v6.7：20s、DHD 版本不匹配/WARNING: CPU/Call trace 检查。

## 真机验收（beta106）
| 项 | 操作 | 通过标准 |
|---|---|---|
| 快进快退 | 播放中按遥控快进/快退各一次，再连按 3 次 | 每次立即 ±30s 并保持 1x；无需暂停；kodi.log 不再出现 `seeks=54 resets=42` 倍速风暴与 decoder timeout |
| 截屏 | 播放 4K 10bit/DV 影片时截屏 1 张 | 无彩条/噪点/脏块（黑底+OSD/字幕）；kodi.log 有 `R261 clean overlay screenshot` |
| 冷启动 | 重启/冷启动 10 次 | 全部进桌面；dmesg 无 `disagrees about version of symbol`、无 `WARNING: CPU:`/`Call trace:`；selftest 20s 全 PASS |
| AC3 | 设置→音频 开关 AC3 转码 | 未开直通时提示开启直通，无 `Invalid params` WARN；开直通后读写正常 |
| 自检 | `dune-selftest` | v6.7，FAIL=0；20s 项通过 |

## 已知取舍 / 需 WB 关注
- 截屏不再包含影片画面（仅 GUI 覆盖层+纯黑底），这是彻底消除 4K/DV 彩条花屏的最终定案；不要恢复 amvideocap 回退。
- DHD overlay 删除后如 WB 构建未重新生成 `dhdpci.ko`，WiFi 将不可用；必须确认 ap6xxx-aml 101 源码模块被打入镜像。
- 代码与补丁 SHA256 及门禁结果见 `docs/fix/R261_checks_push_log.md`。
