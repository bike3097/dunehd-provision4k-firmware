# Amlogic S905X4-J（A4111）CoreELEC 定制固件

面向 Amlogic S905X4-J（A4111）平台的 CoreELEC 21 / Kodi 21.3 定制固件源码树。固件基于 CoreELEC / LibreELEC 构建体系与 Kodi 开源项目，遵循 GPLv2 及上游各组件的原始许可。

> 分支说明：`master` 为历史源码快照与分支备份；当前持续维护的功能、修复与构建记录位于 `coreelec-21-cpm` 分支。

## 当前状态

| 项目 | 说明 |
|---|---|
| 分支 | `master`（历史快照）；活跃开发分支为 `coreelec-21-cpm` |
| 平台 | Amlogic S905X4-J（SC2） |
| 系统 | CoreELEC 21.3 Omega / Kodi 21.3，Linux 内核 4.9.269 |
| 许可 | 自研部分 GPL-2.0；上游代码遵循各自许可 |

## 主要内容

- **播放与缓存**：内置 FastVFS 流式缓存模块，支持 HTTP/HTTPS 流 Range 预读、内存 LRU 与环形缓冲。
- **媒体库**：原生 Emby 媒体库同步、播放地址解析与增量更新能力。
- **界面皮肤**：蓝光机风格皮肤 `skin.bluray`，提供多套主题与统一播放 OSD。
- **画质与音频**：HDR / Dolby Vision 输出策略、音频直通与 AC3 转码；画质档位与 AI PQ 为软件近似实现。
- **插件与工具**：FilteredMovies 筛选/搜索增强、`dune-control` 设置与诊断工具、只读真机自检脚本。
- **系统维护**：启动轨迹记录、配置自检与服务恢复脚本。

## 构建

在具备完整 CoreELEC 交叉工具链与依赖的 Linux x86_64 构建环境中执行：

```bash
PROJECT=Amlogic-ce DEVICE=Amlogic-ng ARCH=arm make image
```

开发机/审计环境不包含完整交叉工具链时，可先运行仓库内的静态检查与冒烟脚本；实际镜像构建与真机验证由构建机和目标硬件完成。

## 仓库结构

| 路径 | 说明 |
|---|---|
| `CoreELEC-cpm/` | CoreELEC 构建源码树与定制包 |
| `board/`、`kernel/`、`rootfs/` | 平台相关源码与配置 |
| `boot_assets/` | 启动画面等资源 |
| `scripts/` | 构建、自检与审计脚本 |
| `docs/` | 开发、修复与验证文档 |

## 质量检查

```bash
bash scripts/lint.sh -v
bash scripts/smoke-test-dune
```

完整检查项与构建回执以活跃分支文档为准。

## 许可与声明

- 本项目新增代码按 GPLv2 发布；上游 CoreELEC / LibreELEC / Kodi 及其依赖的版权归各自作者所有，遵循其原始许可。
- 本项目为独立开源定制项目，与任何第三方硬件厂商或媒体品牌不存在隶属、代理、授权或背书关系；文中提及的名称仅用于说明硬件兼容性与格式。
- 使用者应自行确认固件使用符合当地法律法规与设备许可要求。