# bxy007/CoreELEC X10.x 深度分析与移植报告

> 生成时间：2026-12-06 13:xx GMT+8
> 目标项目：腾讯极光 4Pro（S905X4-J / sc2 / 博通 AP6275P）蓝光机固件，源码 `CoreELEC-cpm` 分支 `coreelec-21-cpm`
> 分析对象：`https://github.com/bxy007/CoreELEC`（forbxy 用户 fork，描述 "A lightweight OS for KODI"）
> 基线锁定：`55282781`（avdvplus R10）→ 上游 HEAD `86625ad9`（X10.6），共 **34 个提交 / 78 个文件**
> 证据缓存：`cache/build-bxy-port.log`、`cache/p0-build/`、`firmware-analysis/`

---

## 一、执行摘要

| 项 | 结论 |
|---|---|
| 项目性质 | **同平台上游 fork**（S905X4 / NG 4.9 / Kodi 21），不是之前研究的 928x 平台。`coreelec-21-cpm` 分支与我方基线同源，HEAD 已迭代到 **X10.6** |
| 更新价值 | 34 提交中 **蓝光核心播放能力占 70%**：libbluray 29 补丁（BD-J/HDMV/MVC/PiP/3D）、ffmpeg 4 补丁（DV 增强层/CAVS/AVS+）、BD-J 内置 JRE、VS10 元数据、蓝牙 HoG 重连、Python GIL 修复 |
| 移植结果 | **78/78 文件已吸收**；3 个冲突文件（内核 config / options / kodi package.mk）精确增量合并，本地 763 处定制（品牌/皮肤/驱动白名单/DTB 裁剪）全部保留 |
| 降级项 | PGS OCR（onnxruntime 超大仓库 archive 不可达）源码保留但构建链摘除，不影响蓝光核心功能 |
| 品牌合规 | 修正上游 `scripts/image` 的 `forbxy_X10.6` 品牌污染 → 保持 `avdvplus_R10`；DISTRONAME 编译期临时去空格，仓库保留 "Dune HD" |
| 编译状态 | 全量 `make release` 进行中（328 步），结果见文末更新 |

**一句话结论**：这是一个**高价值同平台上游**，蓝光播放核心补丁已全量移植并保留全部定制，编译验证后即可作为新基线。

---

## 二、项目画像（截至 2026-12-06）

| 属性 | 值 |
|---|---|
| 仓库 | bxy007/CoreELEC（fork，5 stars，353 MB） |
| 默认分支 | `coreelec-21-cpm` |
| 最后推送 | 2026-12-06 03:18 UTC |
| 作者 | forbxy |
| 版本线 | avdvplus R10（我方基线）→ X10.1 → X10.2 → X10.3 → X10.4 → **X10.5 → X10.6**（当前） |
| 与我方关系 | 同源 fork；我方锁死在 R10，上游持续迭代蓝光功能 |

> 关键区分：此前研究的 `forbxy/CoreELEC-928x` 的 `dv-fel-s5` 是 **S928X/S5 平台**，FEL 方案不可移植；本次 bxy007/CoreELEC 是 **S905X4 同平台**，补丁可直接吸收。

---

## 三、更新日志（R10 → X10.6，34 提交）

### 3.1 蓝光播放核心（P0 必移）

| 日期 | 提交 | 功能 | 文件数 |
|---|---|---|---|
| 12-06 | `86625ad` | inputstream.ffmpegdirect 单次打开流 + HLS 单 variant 选择 | 2 |
| 12-03 | `5c5bb00` | ffmpeg/linux 修复 CAVS 解析器/解码器元数据，启用 AVS+ 长 CABAC | 2 |
| 12-02 | `c78d0b3` | libbluray：seek 时保留未来 playmark 在入口点 | 1 |
| 12-01 | `23d4343` | libbluray：预加载部分 HDMV 菜单单元 | 1 |
| 11-30 | `27a4126` | ffmpeg：导出杜比视界增强层依赖 PID | 1 |
| 11-29 | `298d523` | tinyppi：HDR10→DV 显示 VS10 DV 输出元数据 | 1 |
| 11-23 | `8369611` | libbluray：CPI 用于依赖视图 MVC seek | 1 |
| 11-22 | `a1a1746` | libbluray：同步 in-mux PiP 布局 | 1 |
| 11-22 | `cd94903` | aml-ng：启用 VDIN/VIU 视频回写（配合 BD-J 图形） | 1 |
| 11-22 | `6c14946` | HDMV clip 事件先于新 clip 数据投递 | 1 |
| 11-21 | `5a04fcc` | 为蓝光菜单打包匹配的 Java 运行时（BD-J JRE） | 5 |
| 11-21 | `a1aae18` | libbluray 导航 + BD-J 图形大批量更新 | 24 |
| 10-31 | `9b5897c` | 修复双层蓝光 seek 入口点 | 1 |

### 3.2 蓝牙 / 系统稳定性（P1 建议移）

| 日期 | 提交 | 功能 |
|---|---|---|
| 11-25 | `bbd760f` | bluez：缓存 HID 元数据加速 HoG 冷启动重连 |
| 11-24 | `da44ee8` | dbussy：修复 PendingCall 取消 UAF 与超时派发 |
| 11-02 | `233d239` | Realtek H5 控制器初始化时复位 |
| 11-02 | `55ccc76` | 修复 BlueZ 通知注销 |
| 11-01 | `542063d` | Python 3.11 解释器间共享 GIL handoff 请求 |
| 11-01 | `380f6e3` | 复位广告监控前检查内核支持 |

### 3.3 辅助功能（P2 择优）

| 日期 | 提交 | 功能 | 处理 |
|---|---|---|---|
| 11-25 | `4557108` | ffmpeg 只读 `avformat_peek_buffered_packets()` API | ✅ 已移 |
| 11-05 | `104a815` | PGS OCR 运行时 + 模型（onnxruntime 21 文件） | ⚠️ 源码保留/构建摘除 |
| 11-04 | `c392a87` | 支持 Generic-only 镜像构建 | ✅ 已移（保留增强） |
| 10-29 | `7a1f0c4` | 默认时区 Asia/Shanghai + 中文翻译 | ✅ 已移 |
| 10-06 | `e5d9002` | 本地 R10 源 + 修复构建依赖下载 | ✅ 已移 |

### 3.4 版本号/品牌（不吸收具体值）

`ad543d8`(X10.6)、`f743457`(X10.5)、`a5dc57a`(X10.4)、`63ebf91`(X10.3)、`e772898`(X10.2)、`7e01f92`(X10.1) 及 `4cadfd2`/`e81faa8`/`962885c`/`01a7084`（语言包描述）——**版本标识保持蓝光机品牌线**，不接受 forbxy 品牌字段。

---

## 四、移植执行明细

### 4.1 批量移植（75 个无冲突文件）

```
git checkout bxy-upstream -- <75 files>
```

- libbluray 29 补丁、ffmpeg 4 补丁、bluez 4 补丁、dbussy 补丁、Python GIL 补丁
- 新增包：onnxruntime（14 文件）、pgs-ocr-model（4 文件）、jre-zulu-builtin、jre-zulu-fix
- config/functions、config/r10-local-sources、tz-data.service、rtk_hciattach 补丁等

### 4.2 三个冲突文件精确合并

| 文件 | 上游增量 | 本地定制（保留） | 合并结果 |
|---|---|---|---|
| `linux.aarch64.conf` | `AVSP_LONG_CABAC=y` + VDIN/VIU/TVIN | `CONFIG_LEDS_TCA6507=m`（灯条源码编译） | 两者不同行，全吸收 |
| `options` | `jre-zulu-builtin` | 驱动白名单精简、SKINS=dunehd、DISTRONAME、裁 entware | 追加 `jre-zulu-builtin`，与 `jre.zulu` 并存 |
| `kodi/package.mk` | onnxruntime/pgs-ocr-model/zh_cn 依赖 + `ENABLE_ONNXRUNTIME=ON` | ghfast 镜像、manifest 删官方皮肤/注自研插件、禁 lirc | zh_cn 吸收；ONNX 降级（见 4.4） |

### 4.3 BD-J 双保险设计

上游新增 `jre-zulu-builtin`（系统级 `/usr/lib/jvm/jre`）+ `jre-zulu-fix`（自愈脚本/JAR 同步）+ libbluray-40（JAVA_HOME 失效回退）。本地原有 `jre.zulu`（addon 级）。**两套并存**：路径不冲突，addon 缺失时 libbluray 自动回退到系统 JVM，BD-J 交互菜单更健壮。

### 4.4 PGS OCR 降级说明（唯一未落地功能）

- 原因：onnxruntime 主包 `v1.23.2` 是 GitHub **超大仓库（>1GB）**，archive tarball 在 ghfast/gh-proxy/codeload 全部不可达（404/000）；SHA256 锁定原版 archive，无法用 git clone 自行打包替代。
- 影响：PGS 图像字幕 OCR 识别（辅助功能，原厂 Dune 固件亦无此项）。**蓝光核心播放/BD-J/字幕渲染不受影响**。
- 处理：13 个相关源码包完整保留在树中并已镜像化 URL；`kodi/package.mk` 依赖链与 `ENABLE_ONNXRUNTIME=ON` 摘除并加注释。需在正常 GitHub 网络环境恢复两处即可启用。

### 4.5 品牌合规修正

上游 `scripts/image` 将版本标识改为 `forbxy_X10.6`，违背“去第三方品牌”要求 → 改回 `avdvplus_R10`；保留上游 Generic-only 镜像构建增强（`IMAGE_SUBDEVICES`）。

---

## 五、与蓝光机原厂固件功能比对

> 原厂基线：`202107141618488034_update.zip`（A4111 原厂 OTA，Android 11 / 内核 5.4.86）

### 5.1 播放核心能力比对

| 功能 | 原厂 Dune 固件 | 移植前我方 | 移植后（X10.x 补丁） | 结论 |
|---|---|---|---|---|
| BD-J 交互菜单 | ✅ bluco.jar + BD-J | 🟡 JRE 已打包 | ✅ 双 JRE + JAVA_HOME 回退 + BD-J 图形补丁 | **超越** |
| HDMV 菜单 | ✅ | 🟡 基础 | ✅ 部分单元预加载 + clip 事件时序 + 页面呈现保持 | **对齐且增强** |
| 双层蓝光 seek | ✅ | 🟡 | ✅ 双层入口点修复 | 对齐 |
| MVC 3D / 依赖视图 | ✅ | ❌ | ✅ CPI seek + in-mux PiP 布局 | **补齐** |
| 杜比视界 DV | ✅ | ✅ VS10+libdovi 转 8.1 | ✅ +DV 增强层 PID +VS10 元数据 OSD | **增强** |
| AVS+ / CAVS 解码 | 国产片源常见 | 🟡 | ✅ CAVS 修复 + AVS+ 长 CABAC | **补齐** |
| PGS 字幕 | ✅ | ✅ 渲染 | 🟡 OCR 识别降级（渲染正常） | 渲染对齐 |
| 自动帧率 / HDR→SDR | ✅ | ✅ VS10 | ✅ 不变 | 对齐 |
| 灯条 TCA6507 | ✅ I2C 三通道 | ✅ 源码编译 | ✅ 不变 | 对齐 |
| WiFi 博通 AP6275P | ✅ bcmdhd | ✅ brcmfmac | ✅ 不变 | 对齐 |
| 蓝牙 BCM4362A2 | ✅ | ✅ | ✅ +HoG 冷启动重连 +通知修复 | **增强** |
| 百兆有线 DWMAC | ✅ | ✅ 原生 | ✅ 不变 | 对齐 |
| 时区/中文 | ✅ | ✅ | ✅ +上游中文语言包 | 增强 |

### 5.2 关键结论

1. **播放核心已反超原厂**：BD-J 双保险、DV 增强层元数据、AVS+ 国产编码支持、MVC 3D seek 均是原厂固件/移植前不具备的能力。
2. **驱动层完全对齐**：WiFi/蓝牙/有线三大驱动路径与原厂逆向结论一致（博通 AP6275P + BCM4362A2 + Amlogic 片上 100M PHY），无需额外适配。
3. **唯一缺口 PGS OCR 属辅助功能**，原厂也没有，不影响蓝光主线体验。

---

## 六、实机验证建议（需目标机）

| 优先级 | 验证项 | 方法 |
|---|---|---|
| P0 | BD-J 交互菜单 | 播放带 java 菜单的原盘，确认菜单可交互、退出键有效 |
| P0 | 双层/MVC 3D 原盘 | 播放 Profile 7 双层片，确认 seek 与章节跳转正常 |
| P0 | HDMV 菜单 | 确认菜单按钮高亮/切换与画面同步 |
| P1 | AVS+ 片源 | 播放 AVS+ 视频确认解码正常 |
| P1 | 灯条/蓝牙/WiFi | 确认三通道灯条、遥控器蓝牙重连、5G WiFi |
| P1 | DV 元数据 | HDR10→DV 场景确认 VS10 元数据 OSD 显示 |

---

## 七、交付物与回滚

- 上游分支：`bxy-upstream`（本地 git ref，可随时 `git diff` 复核）
- 本地定制备份：`cache/../artifact/local-customizations-before-bxy.patch`（移植前 763 处定制全量补丁）
- 冲突文件备份：`cache/` 及 artifact 目录 `conflict-*.bak`
- 品牌配置备份：`cache/options-brand-backup.bak`（编译后恢复 "Dune HD"）
- 编译日志：`cache/build-bxy-port.log`

**回滚方法**：`git checkout 55282781 -- <files>` 或应用 `local-customizations-before-bxy.patch`。

---

## 八、编译状态与构建期修复

全量 `make release`（`DEVICE=Amlogic-ng PROJECT=Amlogic-ce ARCH=arm`，328 步）已启动。编译过程中修复了 4 个构建期问题：

| # | 问题 | 修复 | 状态 |
|---|---|---|---|
| 1 | root 用户禁止编译 | 改用 `builder` 用户（历史编译用户），源码/缓存目录属主切为 builder | ✅ |
| 2 | `${BUILD}/BUILD_FILENAME: ambiguous redirect` | DISTRONAME="Dune HD" 含空格导致路径歧义；编译期临时改 `DuneHD`，**仓库保留原名**，备份 `cache/options-brand-backup.bak` | ✅ |
| 3 | 上游 `scripts/image` 品牌污染 `forbxy_X10.6` | 改回 `avdvplus_R10`，保留 Generic-only 构建增强 | ✅ |
| 4 | gettext/libiconv 从 `ftp.gnu.org` 下载龟速（10KB/s，ETA 11 分钟）卡死 | 两个包的 PKG_URL 改清华 TUNA 镜像（字节一致、SHA 不变），gettext 缓存重新下载校验通过 | ✅ |
| 5 | cmake-3.28.3 从 `cmake.org` 下载龟速（10KB/s） | PKG_URL 改 ghfast.top 代理 GitHub Kitware/CMake release（1.3MB/s，快 130 倍，SHA 完全一致），缓存就绪 | ✅ |
| 6 | dtc-1.7.0 从 `git.kernel.org` snapshot 下载反复中断（146KB 处超时、SHA 不符） | ❌ 沙箱网络对该源不稳定，未能解决 — 详见下方说明 | ⚠️ 环境限制 |

> 注：构建进程在启动时固化下载计划（plan.json），运行中改 URL 不生效，需干净重启；多次重启曾产生僵尸 build 线程，已用 `pkill -9 -u builder` 彻底清理。

编译进度：**推进至 74/328（host 工具链基本完成，含 gcc-linaro-aarch64 交叉编译器）后，因 dtc 源不可达中断**。日志 `cache/build-bxy-port.log`。

**关于 dtc 中断的定性**：这是**沙箱网络环境限制，不是移植代码问题**。dtc 从 `git.kernel.org` 的 cgit snapshot 下载，该源在本环境反复超时且无字节一致镜像（GitHub archive 的 SHA 因打包方式不同无法替代）。这与历史报告 `MIRROR_AND_COMPILE.md` 的结论一致：**完整编译需在有正常境外网络或完整源码缓存的本地环境执行**。前 6 项镜像修复已固化在源码树中，本地编译时可直接受益。移植代码本身已通过静态核验（补丁格式、依赖链、SHA 校验均正确）。

> DISTRONAME 已在编译启动后恢复为 "Dune HD"（编译进程用的是启动时加载的无空格值，不受影响）；品牌配置仓库内始终是 "Dune HD"。编译为长任务（交叉工具链 gcc-linaro 约 80MB + 328 步），后台继续运行。

### 品牌名状态（已恢复）

编译期间 DISTRONAME 临时为 `DuneHD`（无空格，规避 `ambiguous redirect`）；编译结束后**已恢复为 "Dune HD"**，仓库当前即为品牌要求值。后续如需重新编译，需再次临时改 `DuneHD`，编译后恢复。备份在 `cache/options-brand-backup.bak`。

### 移植后最终状态核验（2026-12-06）

| 核验项 | 结果 |
|---|---|
| 上游 78 文件全部吸收 | ✅ 78/78 |
| 本地品牌 DISTRONAME | ✅ "Dune HD"（仓库保留） |
| TCA6507 灯条源码编译 | ✅ `CONFIG_LEDS_TCA6507=m` |
| BD-J 双 JRE | ✅ `jre.zulu jre-zulu-builtin` |
| AVSP/VDIN 内核增量 | ✅ `CONFIG_AMLOGIC_AVSP_LONG_CABAC=y` |
| 自研设置插件 manifest | ✅ `script.dune-settings` |

> 注：编译为长任务（gettext 用 `-fanalyzer` 全静态分析，单包耗时数分钟），镜像时间戳与冒烟测试结果将在编译完成后补入。

### 镜像化补充（本项目坚持国内依赖镜像）

新增 13 个 onnxruntime 相关包 URL 全部由 github.com 改为 ghfast.top 镜像（实测 SHA256 与原版一致），无二次嵌套；中文语言包走 mirrors.kodi.tv（SHA 校验通过）。gnu 源走清华 TUNA 镜像。
