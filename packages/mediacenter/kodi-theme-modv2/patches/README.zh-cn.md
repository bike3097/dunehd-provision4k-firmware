# Estuary MOD V2 简体中文汉化补丁（R32）

## 背景

本皮肤的简体中文语言包 `files/language/resource.language.zh_cn/strings.po` 在 R31 之前
缺少 50 个 msgid、7 个空翻译，且自定义 label `#31700–#31723`（VS10 引擎/状态、
杜比视界配置文件/版本、音频编码与声道等）完全没有中文条目，导致这些自加功能
在中文界面显示英文原名。

R31 已把 `strings.po` 补齐到与英文版 `en_gb` 完全对齐（缺失 0、空翻译 0）。

## R32 变更（功能移出皮肤）

R31 曾把 DuneHD 增强功能以"只读状态标签"贴到播放信息面板，并用 `#31802–31808`
中英 label 展示 VXP/AI-PQ/硬件探测/设备指纹/设备绑定。R32 纠正了这一做法：

- 功能入口移到独立插件 `script.dune-control`（Kodi 原生对话框，位于「插件/程序」菜单）；
- 皮肤 `DialogPlayerProcessInfo.xml` 的只读展示区已删除；
- 皮肤 `strings.po` 的 `#31802–31808` 已删除（这些字符串只服务已废弃的展示区）；
- 能力诚实降级：VXP → Picture Preset（软件近似，非原厂 VXP）、ESS/FIP → USB VFD 探测。

因此本目录**只保留汉化补丁**一张，R31 的 `en_gb-gui-labels.patch`、
`dune-features-gui.patch` 已移除。

## 防覆盖设计

皮肤语言包在皮肤 addon 自身目录内，正常情况下 Kodi 在线更新官方中文语言包
（`resource.language.zh_cn`）不会覆盖它。但为防以后升级皮肤/汉化包时本地改动丢失，
本目录保留两份可重放资产：

- `zh_cn-localization.patch` —— 从"未汉化原版"到"R32 完整汉化"的标准 diff 补丁。
- `apply-zh-cn.sh` —— 一键重放脚本：检测缺失条目后自动打补丁，幂等（已补过则跳过）。

## 使用

如果在某次升级后发现 VS10/DV 界面变回英文，在源码根目录执行一键恢复（幂等）：

```sh
cd CoreELEC-cpm
sh packages/mediacenter/kodi-theme-modv2/patches/apply-zh-cn.sh
```

脚本检测中文 label 是否存在，存在则跳过、缺失则应用补丁，可 `patch -p1 --dry-run --forward` 验证。

## 补丁清单

| 补丁 | 作用 |
|---|---|
| `zh_cn-localization.patch` | 简体中文补齐到与 en_gb 对齐（缺失 0 / 空翻译 0）+ `#31700–31723` VS10/DV/音频中文 |

## 补丁内容细节

- 新增 `#31700–#31723` 共 24 条中文（VS10 引擎/状态、杜比视界配置文件/版本、
  音频编码与声道、HDR 模式等），这些是自加功能 Display 面板用到的 label。
- 补齐 26 条缺失 msgid + 6 条空翻译。
- `msgid` 保持英文源文本，`msgstr` 为中文，符合 gettext 规范，随 Kodi 语言切换显示。

## 增强功能入口说明（R32）

DuneHD 增强功能的可操作入口现在是独立 addon `script.dune-control`，位于
Kodi「插件 / 程序」菜单。它用原生 `Dialog().select()` 呈现分类，调用
`/usr/lib/coreelec/` 下的系统脚本（dv-tune/vs10/vxp/aipq/硬件探测/设备指纹/软门禁）。
能力标注诚实：Amlogic 4Pro 无 Realtek VXP 硬件、无 ESS DAC，相关档位为软件近似、
硬件探测返回 USB VFD 实际状态，不伪造效果。
