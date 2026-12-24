# WB 交接：R239 / beta93 追加（AI PQ 重启恢复、详情页搜索进入 FilteredMovies 插件）

## 一、本轮改动清单（并入尚未构建的 beta93）

1. `packages/addons/script/dune-features/scripts/aipq-engine.sh`：新增 `--restore`（读 `/storage/.config/aipq/preset` 重新应用，失败只记日志返回 0）。
2. `packages/addons/script/dune-features/scripts/vxp-engine.sh`：新增 `--restore`（同步修复 Vivid+/VXP 重启丢失）。
3. 新增 `packages/addons/script/dune-features/system.d/picture-preset-restore.service`：`After=local-fs.target`、`Before=kodi.service`，开机依次恢复 AI PQ/VXP 档位；`package.mk` `post_install()` 启用该服务。
4. `packages/mediacenter/kodi-theme-bluray/files/1080p/DialogVideoInfo.xml` 控件 302：
   - `Dialog.Close(all,true)` 后，插件启用时 `RunScript(plugin.video.filteredmovies, ?mode=launch_filter)` 打开搜索/筛选插件；
   - 插件禁用时回退 `VideoLibrary.Search`。
5. `dune-selftest.sh` v6.3：20p 搜索入口/恢复服务检查；21 节保存档位与 `aipq_set_policy` 运行态一致性比对；UNITS 14 个；日志包补采 `vxp_preset.txt`。
6. `scripts/smoke-test-dune`、`scripts/audit-aipq-probe.py` 更新回归；新增本报告与 `docs/fix/R239_aipq_restore_search_plugin.md`。
7. 版本保持待构建的 `1.0.1R1beta93` / 皮肤 `2.0.0~rc170` / `dune-features 1.0.11` / `dune-selftest v6.3`，不新开 beta94，避免未构建版本号来回跳。

## 二、WB 构建要求

- 重打包 `skin.bluray` rc170（新 `DialogVideoInfo.xml`）、`dune-features 1.0.11`（新 systemd 单元与 aipq/vxp 脚本）、`dune-selftest v6.3`；无需重编 `kodi.bin`（无 C++ 补丁变化）。
- 确认镜像 `/usr/lib/systemd/system/picture-preset-restore.service` 存在，且 `/etc/systemd/system/multi-user.target.wants/picture-preset-restore.service` 链接由 `post_install` 创建。
- 若已从旧提交构建过 beta93，需重新打包镜像并重新刷机，确保上述皮肤/脚本/服务更新进入镜像。

## 三、真机验收清单（beta93 刷机后）

1. **AI PQ 持久化**：视频→AI PQ 选「中」→ 重启 → `cat /sys/module/amvideo/parameters/aipq_set_policy` 应为 `1`；`dune-selftest` 21 节 `AI PQ 运行态一致` 应为 PASS（旧 beta92 为保存 middle / policy=0）。
2. **Vivid+ 持久化**：一键 Vivid+ 或选 VXP 档位 → 重启 → `/sys/class/video/{brightness,contrast,saturation}` 应与所选档位一致；关闭 Vivid+ 后重启保持关闭。
3. **详情页搜索**：任意影片详情页→右上「搜索」→应关闭详情页并进入 FilteredMovies 全屏筛选/搜索页（`kodi.log` 应出现 `plugin.video.filteredmovies` CPythonInvoker 调用 `?mode=launch_filter`）；不再只退回海报墙。禁用插件时应回退原生搜索。
4. 运行 `dune-selftest v6.3`：期望 FAIL=0；重点 20p（R239 搜索入口/恢复服务）、21（AI PQ 运行态一致）。
5. 抓新日志包回传，确认为 beta93 新镜像并包含 `aipq_preset.txt`、`vxp_preset.txt`（旧版 beta92 无 `vxp_preset.txt`）。

## 四、说明

- 本次未改动 FilteredMovies 插件的 T9 删除状态与全屏筛选逻辑，仅恢复详情页搜索按钮启动该插件；不新增搜索框功能。
- 本机仅做脚本/XML/mock 静态验证，真机开机时序与画面效果待 beta93 刷机确认。