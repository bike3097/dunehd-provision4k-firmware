# R133 真机一键自检 v4.3：补齐近期修复与运行态诊断

日期：2026-12-16  
脚本：`packages/addons/script/dune-features/scripts/dune-selftest.sh`（`SELFTEST_VER=4.3`）

## 目标

把之前分散在人工核验里的近期修复项全部纳入 `dune-selftest.sh`，做到真机执行一次脚本即可回答：
- 硬件/驱动/网络/服务/磁盘健康是否有 FAIL；
- 最新皮肤与 dune-control 修复是否真的编译进了盒子；
- 主题与背景四项设置是否同步；
- boot-trace R130 收尾是否生效；
- 需要回传时自动打成一个日志包。

## v4.3 新增/增强

1. **20d 近期修复上线核验（R127–R136 / dune-control 1.0.6）**
   - 皮肤 `DialogSelect` id 5/7（确定/取消按钮）；
   - 皮肤 `DialogKeyboard` 5 组 grouplist + `KeyboardKeyCell` 导航；
   - 皮肤 `DialogConfirm` 窗口级 depth、非注释层级检查（避免把注释误判为已修复）；
   - 皮肤 `VideoOSD` 更多浮层停止键 `70046` + `RunScript(script.dune-control,stop)`；
   - 皮肤主题补丁 `theme.switch` / `theme.sync.v1` / `MenuBgTextureVar` 跟随 `ui.theme` / Settings 不再硬编码 `oppo_bg`；
   - 运行态读取 `skin.bluray/settings.xml`（兼容 guisettings.xml），核对 `ui.theme`、`bg_style`、`menu.bg_theme`、`nav.style` 是否一致；
   - dune-control 1.0.6 `_choice_label` 与失败输出展示；`stop` 停播命令。
   - 旧版皮肤/插件不会误报 PASS，会直接标出“需 rc136+ / 需 1.0.6”。

2. **13 节 boot-trace R130 增强**
   - 检查 service `After` 是否包含 `dtb-autoupdate`；
   - 检查 `boot-trace.sh` 是否包含 `ensure_flash_rw` / `restore_flash_ro` / `MILESTONE_SUMMARY`；
   - 检查 `/flash` 当前挂载是否 ro；
   - 最新 boot 日志必须同时含 `MILESTONE M3` / `MILESTONE_SUMMARY` / `DESKTOP REACHED`，运行超过 120 秒仍缺失会 WARN。

3. **日志包补采**
   - 增加 `skin_settings.xml`，后续反馈可直接核对主题/背景四项运行值。

4. **测试**
   - `scripts/smoke-test-dune` 更新版本断言兼容 4.x，并新增 R133 静态判据与 mock 运行态主题不一致诊断断言。
   - 实测：`smoke PASS=235 FAIL=0 SKIP=104`；`lint FAIL=0 SKIP=1`；`ci-local FAIL=0 SKIP=1`（仅 aarch64 ASan 依赖缺失）。

## 真机用法

```sh
sh /storage/dune-selftest.sh
# 只自检不打包
sh /storage/dune-selftest.sh --no-bundle
# 指定报告
sh /storage/dune-selftest.sh --out /storage/dune-selftest.txt
```

执行后先看：
- `[FAIL]`：硬故障；
- `[WARN] 皮肤…（需 rc…+）` / `dune-control…（需 1.0.6）`：仓库修复还没增量编译进盒子；
- `[WARN] 主题背景同步`：主题四项设置不一致，升级 rc136 后重启会自动迁移（刻意自定义可忽略）；
- 汇总行及末尾日志包路径。
