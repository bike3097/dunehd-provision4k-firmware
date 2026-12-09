# Estuary MOD V2 简体中文汉化补丁（R31）

## 背景

本皮肤的简体中文语言包 `files/language/resource.language.zh_cn/strings.po` 在 R31 之前
缺少 50 个 msgid、7 个空翻译，且自定义 label `#31700–#31723`（VS10 引擎/状态、
杜比视界配置文件/版本、音频编码与声道等）完全没有中文条目，导致这些自加功能
在中文界面显示英文原名。

R31 已把 `strings.po` 补齐到与英文版 `en_gb` 完全对齐（620 条，缺失 0、空翻译 0）。

## 防覆盖设计

皮肤语言包在皮肤 addon 自身目录内，正常情况下 Kodi 在线更新官方中文语言包
（`resource.language.zh_cn`）不会覆盖它。但为防以后升级皮肤/汉化包时本地改动丢失，
本目录保留两份可重放资产：

- `zh_cn-localization.patch` —— 从"未汉化原版"到"R31 完整汉化"的标准 diff 补丁。
- `apply-zh-cn.sh` —— 一键重放脚本：检测缺失条目后自动打补丁，幂等（已补过则跳过）。

## 使用

如果在某次升级后发现 VS10/DV 界面变回英文、或"DuneHD 增强功能"状态区消失，
在源码根目录执行一键恢复（幂等，已恢复则跳过）：

```sh
cd CoreELEC-cpm
sh packages/mediacenter/kodi-theme-modv2/patches/apply-zh-cn.sh
```

脚本逐项检测并应用三份补丁，全部可 `patch -p1 --dry-run` 验证。

## 补丁清单

| 补丁 | 作用 |
|---|---|
| `zh_cn-localization.patch` | 简体中文补齐到 620 条（与 en_gb 对齐，缺失 0/空翻译 0）+ `#31700–31723` 中文 + `#31802–31808` GUI label |
| `en_gb-gui-labels.patch` | 英文版追加 `#31802–31808` 自加功能 GUI label |
| `dune-features-gui.patch` | 播放信息面板 HDR&DV 区追加"DuneHD 增强功能"只读状态展示（VXP/AI-PQ/硬件探测/设备指纹/设备绑定） |

## 补丁内容细节

- 新增 `#31700–#31723` 共 24 条中文（VS10 引擎/状态、杜比视界配置文件/版本、
  音频编码与声道、HDR 模式等），这些是自加功能.Display 面板用到的 label。
- 补齐 26 条缺失 msgid + 6 条空翻译。
- 新增 `#31802–31808`：`DuneHD 增强功能` 标题 + 5 个功能名 + `built-in/已内置`。
- `msgid` 保持英文源文本，`msgstr` 为中文，符合 gettext 规范，随 Kodi 语言切换显示。

## 设计说明

自加功能是 7 个系统脚本（dv-tune/vs10-engine/vxp/aipq/硬件探测/设备指纹/软门禁），
Kodi 无法直接执行 shell，因此 GUI 采用**只读状态展示**：DV/VS10 显示实时
`Player.Process` 状态，其余功能显示内置状态标识。真实档位调整仍走命令行脚本。
此方案零新增插件、零 pyc 改动、随 Kodi 语言中英文切换。
