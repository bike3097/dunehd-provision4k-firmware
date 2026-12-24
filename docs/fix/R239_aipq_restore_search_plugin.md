# R239：AI PQ 插件重启不生效修复与详情页搜索进入 FilteredMovies 插件

日期：2026-12-25  
基线：`ce85a7a134`（R238，beta93 源码未 WB 构建）；本轮继续并入待构建的 beta93，不新开 beta94  
皮肤：`2.0.0~rc170`（同一待构建版本内修订）；`dune-features 1.0.11`；`dune-selftest v6.3`

## 一、问题与根因

### 1. AI PQ 档位重启后失效

- 真机 beta92 `dune-control.log`：18:59:52 用户选择 AI PQ「中」，`aipq-engine.sh --preset middle --apply` 返回成功，写入 `aipq_set_policy=1`、`aipq_en=127`、`pq_data` 25 场景缩放表，并保存 `/storage/.config/aipq/preset=middle`。
- 同机 20:31 重启后自检 `dune-selftest v6.2`（20:39 执行）：
  - `AI PQ 持久化档位 :: 当前保存档位=middle`
  - `AI PQ sysfs :: /sys/module/amvideo/parameters/aipq_set_policy = 0`
  - `aipq_en=127`（am_vecm 内核默认 127）、`pq_default=default`。
- 根因：内核 `aipq_set_policy` / `aipq_en` / 25 场景 `pq_data` 在重启后回到默认值，旧实现只在插件点击时写 sysfs 并保存偏好文件，`dune-features` 没有任何开机恢复服务，偏好文件不会被重放。
- 同源问题：VXP「画质档位」与 Vivid+ 里的 `vxp vivid_max` 也只保存 `/storage/.config/vxp/preset`，重启后 `/sys/class/video/{brightness,contrast,saturation}` 回默认；UI `--current` 读偏好文件仍显示已选，实际画面未生效，导致状态与运行态不一致。

### 2. 详情页右上角「搜索」未进入搜索插件

- beta92 皮肤 rc169 的 `DialogVideoInfo.xml` 控件 302 为 `Dialog.Close(all,true)` + `VideoLibrary.Search`（R198 改为 Kodi 原生搜索），点击后只关闭详情页退回底层海报墙/影片库，未进入用户预期的搜索插件页面（设备上唯一搜索/筛选插件为 `plugin.video.filteredmovies`）。
- 本轮按用户要求改为：关闭详情页后启动 `plugin.video.filteredmovies` 的 `?mode=launch_filter` 全屏筛选/搜索窗口；若插件被禁用则回退 `VideoLibrary.Search`。R198 删除的 T9 数字键盘/索引逻辑保持不恢复。

## 二、修复内容

### 2.1 AI PQ / VXP 开机恢复

- `packages/addons/script/dune-features/scripts/aipq-engine.sh`：
  - 新增 `--restore` 入口与 `restore_saved()`：读取 `/storage/.config/aipq/preset`，仅接受 `low|middle|high|off`；有效则调用既有 `apply_preset "$saved" 1` 重放策略位图与 PQ 表；无偏好、无效值、节点缺失/写入失败只记日志并返回 0（不阻断启动、保留偏好下次重试）。
- `packages/addons/script/dune-features/scripts/vxp-engine.sh`：
  - 新增 `--restore` 与 `restore_saved()`，按 `standard|movie|vivid|vivid_max|game|off` 白名单重放，缺节点/失败只记日志返回 0。
- 新增 `packages/addons/script/dune-features/system.d/picture-preset-restore.service`：
  - `Type=oneshot`，`After=local-fs.target`、`Before=kodi.service`，依次执行 `aipq-engine.sh --restore` 与 `vxp-engine.sh --restore`，`WantedBy=multi-user.target`。
- `packages/addons/script/dune-features/package.mk`：`post_install()` 增加 `enable_service picture-preset-restore.service`。

### 2.2 详情页搜索按钮进入搜索插件

- `packages/mediacenter/kodi-theme-bluray/files/1080p/DialogVideoInfo.xml` 控件 302：
  - `Dialog.Close(all,true)` 保持先关闭模态详情页；
  - `System.AddonIsEnabled(plugin.video.filteredmovies)` 时执行 `RunScript(plugin.video.filteredmovies, ?mode=launch_filter)`（打开全屏筛选/搜索页）；
  - 插件禁用时回退 `VideoLibrary.Search`。
- `addon.xml` rc170 news 与 `changelog.txt` 同步说明；版本仍为待构建的 `2.0.0~rc170`。

### 2.3 自检与门禁

- `dune-selftest.sh`（仍为 v6.3，随未构建 beta93 一并更新）：
  - `UNITS` 增加 `picture-preset-restore.service`（14 个单元）；
  - 20p：只读检查皮肤 `DialogVideoInfo.xml` 含 `RunScript(plugin.video.filteredmovies, ?mode=launch_filter)` + `VideoLibrary.Search` 回退，及 aipq/vxp `--restore` + `picture-preset-restore.service` 就位；
  - 21 节：读取保存的 AI PQ 档位后与 `aipq_set_policy` 运行态比对，`low/middle/high` 期望 1、`off` 期望 0，不一致记 WARN；
  - 日志包补采 `/storage/.config/vxp/preset` 为 `vxp_preset.txt`。
- `scripts/smoke-test-dune`：
  - AI PQ low apply 后模拟重启节点回 0，断言 `--restore` 重放 `policy=1/aipq_en=127/pq_data`；无偏好时跳过且返回 0；
  - 断言 `picture-preset-restore.service` 文件与 `package.mk enable_service`；VXP `--restore` mock 重放 `vivid_max`（42/22/88）；
  - R198 搜索按钮断言更新为 302 的 `Dialog.Close` + 条件 `launch_filter` + 禁用回退 `VideoLibrary.Search`。
- `scripts/audit-aipq-probe.py`：新增 `restore_middle_after_reboot` 场景，基准 10→11 项（11/11）。

## 三、验证结果

- `python3 scripts/audit-aipq-probe.py`：11/11 PASS（100% fixture，含 `restore_middle_after_reboot`）。
- `sh -n`：aipq-engine.sh、vxp-engine.sh、dune-selftest.sh、smoke-test-dune 全通过；`DialogVideoInfo.xml` XML 解析通过。
- 自检 mock：
  - 保存 `middle` 而 `aipq_set_policy=0` → `[WARN] AI PQ 运行态一致 :: 已保存 middle 但 aipq_set_policy=0（重启后未恢复；需 picture-preset-restore.service）`（复现 beta92 现状）；
  - 保存 `middle` 且 `aipq_set_policy=1` + 新皮肤/服务就位 → 20p 两项 PASS、`AI PQ 运行态一致 :: 已保存 middle，aipq_set_policy=1（开机恢复已生效）`。
- 连续两轮 `bash scripts/smoke-test-dune`：**PASS=349 FAIL=0 SKIP=113**（两轮一致；新增 AI PQ/VXP `--restore` mock、服务/package.mk、302 三动作条件断言与 R239 文档门禁全 PASS）。
- 连续两轮 `bash scripts/lint.sh -v`：**FAIL=0 SKIP=1**（Python 6 项、Shell、C cppcheck/clang-tidy/ASan+UBSan、kdk 全过；SKIP 仅缺 aarch64 交叉工具链）。
- 皮肤门禁：`verify-skin-clean.py` PASS（include 58/media 150/字符串 0 死项/版本一致）；`verify-kdk --strict` errors=0 warnings=0；`skin_audit.py --root packages/mediacenter/kodi-theme-bluray` 全部 PASS；`skin_button_contract.py` 见下方复测记录。

## 四、未验证项 / 真机验收要求

- 本机不能运行 Kodi/真实 sysfs；`picture-preset-restore.service` 在真机开机时序、`pq_data` 写入耗时与 `aipq_set_policy` 实际生效需 beta93 刷机后验证：
  - 在视频→AI PQ 选择「中」→ 重启 → 检查 `/sys/module/amvideo/parameters/aipq_set_policy` 应为 1，自检 21 节 `AI PQ 运行态一致` 应为 PASS，画面需人工确认。
  - 设置→视频→一键 Vivid+ / VXP 档位后重启，确认亮度/对比度/饱和度与 AI PQ 同步恢复。
  - 影片详情页右上「搜索」：选择任意影片→焦点移到搜索→OK，应先关闭详情页并打开 FilteredMovies 全屏筛选/搜索页；禁用插件时回退 Kodi 搜索。
- beta93 尚未 WB 构建；本轮不新开 beta94，所有变更合并进入待构建的 beta93 源码与 release notes。