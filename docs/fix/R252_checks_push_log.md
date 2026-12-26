# R252 两轮门禁与推送记录

日期：2026-12-26
分支：`coreelec-21-cpm`；基线 HEAD：`ff11f405d5`（R251 回填）
版本：`1.0.1R1beta99`（源码修改，未 WB 构建）

## 一、代码冻结后的两轮本地门禁

| 门禁 | 第 1 轮 | 第 2 轮 |
|---|---|---|
| `bash scripts/lint.sh -v` | rc=0，FAIL=0 SKIP=1（本机无 aarch64 交叉 ASan 工具链，既有 SKIP） | rc=0，FAIL=0 SKIP=1 |
| `bash scripts/smoke-test-dune` | rc=0，PASS=358 FAIL=0 SKIP=113（无镜像产物，既有 113 条 SKIP） | rc=0，PASS=358 FAIL=0 SKIP=113 |
| `bash scripts/verify-kdk --strict` | rc=0，errors=0 warnings=0 muted=0，结论 PASS | rc=0，errors=0 warnings=0 muted=0，结论 PASS |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | rc=0，结论：全部通过 | rc=0，结论：全部通过 |
| `python3 scripts/verify-skin-clean.py` | rc=0，皮肤清理门禁 PASS | rc=0，皮肤清理门禁 PASS |
| `python3 scripts/skin_button_contract.py` | rc=0，PASS (78 checks) | rc=0，PASS (78 checks) |
| `python3 -B scripts/check-r219-dtb.py --selftest` | rc=0，R219 DTB 门禁自检 OK（dtc 1.4.5 / 1.7.0） | rc=0，R219 DTB 门禁自检 OK |
| `bash tools/emby-r146/compile_check_all.sh` | rc=3 SKIP（本机缺 `sources/kodi/kodi-e0614*.tar.gz` 与含 compile_commands.json 的构建目录；语法与 29 补丁登记由 smoke R252 校验） | 同左（单次执行） |

对比基线（R251 后）：smoke 为 PASS=357 FAIL=0 SKIP=113；本轮新增 R252 门禁断言 1 条，PASS=358；FAIL 持续为 0。首次 lint 因 `tools/kodi-r243/test_volume_curve.py` 新增长断言未按 black 格式化被拦，已用 `python3 -m black --line-length 100` 格式化并复跑两轮全绿。

## 二、专项静态验证

1. **29 补丁权威基线零 fuzz 应用**：本机临时下载 `CoreELEC/xbmc` commit `e0614d7a6713369bbcfe42152223f1cdaec3dbf1`（与 `compile_check_all.sh` 权威基线 tar 相同源码）到 `/tmp/kodi-base`，按 `compile_check_all.sh` 顺序（101.50、102~124、126、dovi-cmv40-compat、128、129、130）执行 `patch -p1 --fuzz=0 --batch --no-backup-if-mismatch`：29 个补丁全部成功，`find . \( -name '*.rej' -o -name '*.orig' \)` 计数 0；`ScreenshotAML.cpp` 与补丁 130 工作副本 `cmp` 逐字节一致；补丁 129/130 均仅改目标文件。
2. **补丁 130 只改 `xbmc/utils/ScreenshotAML.cpp`**：新增 `CAP_FLAG_AT_END=2`、`AMVIDEOCAP_IOW_SET_WANTFRAME_WAIT_MAX_MS`（`unsigned long long`，匹配内核 `u64` ioctl 宽度）、`AMVIDEOCAP_WAIT_MAX_MS=60`、`AMVIDEOCAP_AT_END_ATTEMPTS=4`、`AMVIDEOCAP_MAX_BUFFER_BYTES=8MiB`、`GE2D_FORMAT_S24_RGB=0x01000200`；`ConfigureCapture` + `pread(captureFd, ..., 0)` 重试 + `AT_CURRENT` 回退 + `GET_FRAME_FORMAT/WIDTH/HEIGHT` 校验；新增行不再含 `GE2D_FORMAT_S24_BGR` / `lseek(captureFd`（二者在删除行中）；保留 R246 的 `std::clamp` 预乘混合与 `std::nothrow` 分配（补丁 124 文件未改动）。
3. **C++ 语法检查**：在临时目录用最小桩 `utils/log.h`（`CLog::Log` 模板 + `LOGDEBUG/LOGWARNING`）执行 `g++ -std=c++17 -Wall -Wextra -Werror -fsyntax-only -I. utils/ScreenshotAML.cpp` → 退出 0（本机缺 spdlog/fmt，不能做完整 Kodi 编译，真实交叉编译由 WB 执行）。
4. **内核/CoreELEC 22 源证据核对**：
   - `CoreELEC/xbmc` 分支 `aml-5.15.196-22.0` commit `6382444e4d1464dee48e4d61dafbe86921188a6d` 的 `xbmc/utils/ScreenshotAML.cpp`：`CAP_FLAG_AT_END`、`AMVIDEOCAP_WAIT_MAX_MS=40`、`pread(...,0)` + `usleep(10000)` 重试、默认 `GE2D_FORMAT_S24_RGB`；
   - `CoreELEC/linux-amlogic` 分支 `amlogic-4.9-20` commit `50c8e8154c5aba3c7cd8438d04dd5fdd51733e41` 的 `drivers/amlogic/media/video_sink/video.c:1436-1448`（`ext_get_cur_video_frame` 无引用）、`video.c:1452-1503`（`ext_register_end_frame_callback`/`ext_frame_capture_poll`）、`amvideocap.c:756-880,925-1000`（AT_CURRENT 即时抓 vs AT_END 回调、`wait_max_ms` 与 `pread` pos=0 语义）；`include/linux/amlogic/media/video_sink/amvideocap.h` 的 ioctl 编号与 `u64` 参数类型、`ge2d.h` 的 `GE2D_FORMAT_S24_RGB=0x01000200`；
   - `3rdparty/bootloader/sc2_s905x4_tencent_aurora4pro.dtb` 反编译确认 `amvideocap max_size = <0x8>`（8MiB），因此 1080p 抓帧 6,220,800 字节可用，4K GUI 3840×2160×3≈24.8MB 超限必须跳过视频层。
5. **版本/门禁口径**：`options`=`1.0.1R1beta99`；release-notes beta99 首行 beta99、含 R252 段与 beta98 及更早归档；Kodi patches 目录 29 个 `.patch`；`compile_check_all.sh`、`smoke-test-dune`、`tools/kodi-r243/test_volume_curve.py`、README 全部同步 29 补丁/beta99；R246 历史块（检查补丁 124 文件本身）继续 PASS，R251 块更新为 29 补丁后 PASS。

## 三、本地未执行项（按既有约定由 WB 闭环）

- 真实 aarch64 交叉编译、Kodi 全量编译链接、固件镜像打包、发布站点同步：本机无 `sources/kodi` 基线 tar / 含 `compile_commands.json` 的构建目录 / 目标工具链，`compile_check_all.sh` 返回 3 SKIP；临时下载的 `/tmp/kodi-base` 仅用于补丁零 fuzz 应用验证，未写入仓库。
- 真机验收（4K UHD DV/HDR10 播放/暂停/OSD 截屏无彩条噪点、`at_end=1/0` 日志、连续截屏、主界面回归）见 `docs/wb-followup-R252.md` 第四节。

## 四、提交与推送

- `27664509ee`（`R252: 参考 CoreELEC 22 截图源码修复截屏花屏（beta99）`），已推送 `github-dune:bike3097/dunehd-provision4k-firmware.git` `ff11f405d5..27664509ee`（`coreelec-21-cpm`）。

## WB 实跑回填（beta103 已发布，2026-12-26）

R252 截屏 AT_END 补丁 130 已并入 beta103 由 WB 干净解包全量构建上线；`kodi.bin` 含 `blended verified video layer {}x{} (at_end={})` 符号；门禁与产物 SHA256 见 `docs/fix/BETA103_WB_BUILD_RECEIPT.md`。
