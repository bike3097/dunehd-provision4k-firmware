# R159 上游源码全量审计报告（bxy X10.5/X10.6/X10.7 / avdvplus / 第三方拉取源）

日期：2026-12-19  
审计对象：`beta23-src`（`coreelec-21-cpm`）所依赖的上游源码与第三方拉取源  
结论：**确认并本地修复 2 类 CoreELEC-settings 上游缺陷；确认 2 类 Amlogic 上游构建/配置风险（已由本地配置规避并列入 WB 交接）；第三方包完整性总体受 SHA256 锁定。未执行镜像构建与真机验证。**

## 1. 审计范围与版本核验

### 1.1 bxy007/CoreELEC（X10.5 / X10.6 / X10.7）

- 克隆地址：`https://github.com/bxy007/CoreELEC.git`，分支 `coreelec-21-cpm`
- 当前上游 HEAD：`e9978f291d`（tag `X10.6.1`）
- 关键节点：`55282781`（avdvplus 基线 R10）→ `5c5bb00e1d`（X10.5）→ `86625ad9fb`（X10.6）→ `e9978f291d`（X10.6.1）
- 变更规模：`55282781..x10.5` 76 文件 / 12187 插入；`x10.5..x10.6` 3 文件；`x10.6..HEAD` 2 文件（`libbluray-68` + `scripts/image`）
- 与本地树逐文件比对：79 个上游变更文件中 58 个完全相同、21 个差异、0 个缺失。21 个差异均为本地既有定制（镜像/去品牌/配置/移除 onnxruntime/FFmpeg 8.1.4 重基/kodi package 定制），未发现遗漏上游修复。
- 本地 `libbluray-68-restore-playitem-dolby-vision-el.patch` 内容 SHA256 与上游提交 `228d287ad5` 完全一致（`c8c1ee30c666b5e9d6aec3ac37cc706bc338d5357ac7dab9a450a48f443989f0`）。

### 1.2 avdvplus 四个源码包

四个 pin 的下载包 SHA256 均与 `package.mk` 一致，且 `git ls-remote` 显示四个 pin 均为对应仓库当前 HEAD：

| 源码包 | pin | SHA256 与 package.mk |
|---|---|---|
| `avdvplus/xbmc` | `e0614d7a6713369bbcfe42152223f1cdaec3dbf1` | 一致 |
| `avdvplus/linux-amlogic` | `fb3ddc33631576a725322e2fd53aff03f4f626b8` | 一致 |
| `avdvplus/media_modules-aml` | `097866c9a45f63eaf5020e00e217e349b1f216f8` | 一致 |
| `avdvplus/service.coreelec.settings` | `533453227da6930d7f192788c602a6a14553defa` | 一致 |

### 1.3 第三方来源元数据

- 1047 个 `package.mk` 含 `PKG_URL`，其中 952 个带 64 位 `PKG_SHA256`。
- 仅 3 个带版本的外部 URL 无字面 SHA256：
  - `projects/Amlogic-ce/devices/Amlogic-ne/packages/linux/package.mk`（非目标 Amlogic-ng 设备）
  - `projects/Amlogic-ce/devices/Amlogic-ne/packages/mediacenter/kodi/package.mk`（同上）
  - `projects/Amlogic-ce/packages/addons/driver/dvb-latest/package.mk`（`https://git.linuxtv.org/media_build.git`，`PKG_VERSION=0f25e6fb...`，建议补提交 pin 与 SHA256 或归档校验）
- 592 个 URL 经 `ghfast.top` 拉取；本次审计环境 `ghfast.top` DNS 解析失败，github.com 直连可用。说明清理构建高度依赖该镜像的可用性，建议 WB 侧确认镜像策略与失败回退。

## 2. 确认问题与处理

### A. 已修复：CoreELEC-settings DBus Agent 缺少 `reply` 形参（真实运行时缺陷）

- 位置：
  - `resources/lib/dbus_bluez.py:97` `def RequestPasskey(self, device):`，函数体使用 `reply[0]`，装饰器为 `@ravel.method(... result_keyword='reply')`；同文件 `RequestPinCode(self, device, reply)` 签名正确。
  - `resources/lib/dbus_obex.py:42` `def AuthorizePush(self, transfer):`，同样使用 `reply[0]` 但缺形参。
- 影响：蓝牙 passkey 配对、OBEX 文件授权推送触发时会出现 `TypeError`/`NameError`，对应功能失败。
- 处理：新增 `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/scripts/patch-r159-upstream-audit.py`，在 `post_patch` 中幂等补齐 `reply` 形参；本地真实上游源打补丁后 `compileall -W error` 通过。

### B. 已修复：CoreELEC-settings Python 无效转义 SyntaxWarning

- 涉及 `oe.py` 2 处（`\[TITLE\]`、`\W`）、`resources/lib/modules/connman.py` 4 处、`resources/lib/modules/system.py` 2 处（主机名校验正则、`\d{14}` 备份文件名正则）。
- 影响：Python 3.11/3.12 构建与运行产生 `SyntaxWarning: invalid escape sequence`，后续 Python 版本将升级为 `SyntaxError`。
- 处理：同一 R159 补丁脚本将相关字符串改为 raw string；`post_patch` 调用并做 `compile()` 语法与告警校验。`package.mk` 调用位于 R158 之后。

### C. 已本地规避，需 WB 上游修复：media_modules `avs_multi.c` 使用未声明变量 `gw`

- 位置：`avdvplus/media_modules-aml @097866c9` 的 `drivers/frame_provider/decoder/avs_multi/avs_multi.c:2063`：
  ```c
  struct vdec_avs_hw_s *hw = gw;
  ```
  位于 `#ifdef AVSP_LONG_CABAC` 分支；全仓库仅此一处 `gw`；`avs.h` 在 `CONFIG_AMLOGIC_AVSP_LONG_CABAC` 时定义 `AVSP_LONG_CABAC`。
- 影响：一旦启用 `CONFIG_AMLOGIC_AVSP_LONG_CABAC=y`，该文件编译报 `gw` 未声明。bxy X10.5 提交 `5c5bb00e1d` 开启了该配置，上游存在真实构建缺陷。
- 当前处理：本地 `linux.aarch64.conf` 已 `# CONFIG_AMLOGIC_AVSP_LONG_CABAC is not set` 并注释原因，规避成立；同提交的 FFmpeg CAVS 补丁保留。
- 建议 WB：修复 `avs_multi.c` 的硬件上下文引用后再开启该配置。

### D. 已本地规避，需 WB 评估：Amlogic VIN / V4L2 构建兼容性

- bxy X10.5 开启 `CONFIG_AMLOGIC_MEDIA_VIN=y`、`TVIN/VDIN/VIUIN=y`。
- 本地 4.9 基线 `CONFIG_VIDEO_V4L2=m`、`VIDEOBUF2_*=m`；本地配置注释记录：`=y` 时 vmlinux 链接失败、`=m` 时 MODPOST 符号未导出。bxy 同版本同样为 `V4L2=m`，存在同平台构建兼容风险。
- 当前处理：本地保持 VIN not set。建议 WB 统一 V4L2/VIDEOBUF2 与 VIN 的 `y/m` 组合并完成 aarch64 全链路编译验证。

### E. libbluray-1.5.0 补丁与构建验证

- 下载上游 `libbluray-1.5.0.tar.xz`，SHA256 与 `package.mk` 一致。
- 对源码应用本地全部 41 个 libbluray 补丁：全部成功、0 reject。
- `meson setup` + `ninja -j2`：73/73 目标构建成功。
- 仅一条基线编译警告：`mpls_parse.c:1265 ignoring return value of bs_seek_byte`（低风险，未改动）。
- cppcheck 因未配置 `DIR_SEP`/`BLURAY_VERSION_STRING` 宏无法完整分析，不代表代码错误。
- X10.6 新增 `ffmpegdirect-001-open-ffmpeg-streams-once.patch` 与 FFmpeg `0012-avformat-hls-add-option-to-load-a-single-variant.patch` 已静态阅读，未确认代码级 bug，待 WB 在真实网络流/构建环境回归。

## 3. 变更文件

- 新增 `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/scripts/patch-r159-upstream-audit.py`
- 修改 `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/package.mk`（R159 post_patch 调用）
- 修改 `scripts/lint-scope.txt`（纳入 R159 补丁脚本）
- 修改 `scripts/smoke-test-dune`（新增 34e 回归：幂等、reply 形参、raw 化、`py_compile -W error`）

## 4. 验证结果

| 项目 | 结果 |
|---|---|
| 真实上游 CoreELEC-settings 源打 R159 补丁（两次，幂等） | 5 个文件均已修复，二次无改动 |
| 真实上游源 `python3 -W error -m compileall` | 通过 |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（aarch64 cross ASan 缺工具链） |
| `./scripts/smoke-test-dune` | PASS=262 FAIL=0 SKIP=112 |
| libbluray 41 补丁 + meson/ninja | 41/41 应用，73/73 构建成功 |
| avdvplus 4 源码包 archive SHA256 | 4/4 与 `package.mk` 一致 |
| 镜像构建 / 真机回归 | 未执行（当前无构建产物与真机环境） |

## 5. 交给 WB 的后续问题与注意点

1. **[高] `media_modules-aml` `avs_multi.c:2063` 未声明变量 `gw`**：需修复后才能在 X10.5+ 开启 `CONFIG_AMLOGIC_AVSP_LONG_CABAC`；当前本地配置保持禁用。
2. **[高] VIN/V4L2 配置组合兼容**：确认 `CONFIG_AMLOGIC_MEDIA_VIN=y` 与 `CONFIG_VIDEO_V4L2=m`/`VIDEOBUF2_*=m` 是否能通过链接与 MODPOST；未统一前本地保持 VIN not set。
3. **[中] CoreELEC-settings DBus `reply` 形参**：本地 R159 补丁已修，建议同步上游 `avdvplus/service.coreelec.settings`，否则后续 pin 升级若上游未修仍需携带补丁。
4. **[中] 无效转义清理**：本地 R159 补丁已 raw 化 `oe.py`/`connman.py`/`system.py`；建议上游同步，降低未来 Python 升级风险。
5. **[中] 第三方源完整性**：`dvb-latest` 等缺少 SHA256 的外部 git 依赖建议补 pin/SHA256 或归档校验；`ghfast.top` 高占比依赖需准备直连/备用镜像回退方案。
6. **[低] `libbluray` `mpls_parse.c:1265` 未检查 `bs_seek_byte` 返回值**：构建有警告，当前未确认功能影响，建议上游评估。
7. **[低] X10.6 HLS/ffmpegdirect 新补丁**：静态阅读未发现代码缺陷，需在真实网络流与 X10.6 配置下回归。

## 6. 生效说明

R159 为构建期补丁：下次完整构建/OTA 打包时自动应用到 CoreELEC-settings 源码，随后 `post_makeinstall_target` 编译并安装。无需手动修改设备内文件；未做镜像构建前，无法在真机确认 DBus 修复与 SyntaxWarning 清理的运行效果。