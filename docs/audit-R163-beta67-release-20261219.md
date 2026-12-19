# beta67 发布上线回执（R163 DV L5 字幕信号修复）

日期：2026-12-19
仓库：`CoreELEC-cpm` · 分支 `coreelec-21-cpm`
版本口径：`1.0.1R1beta66` → `1.0.1R1beta67`

> **【R164 紧急勘误 2026-12-19】beta67 存在致命 `kodi.bin` 构建产物缺陷（GCC LTO/IPA-ICF 把 `CPeripheral::PersistSettings` 与析构错折叠，按键即栈溢出崩溃；首次向导焦点失败、无 EDID 时 0 字体、gdb 崩溃回溯卡死）。本文件仅保留为历史发布记录，beta67 不应继续分发；修复、根因证据与 beta68 构建/验收清单见 `docs/fix/R164_BETA67_BOOT_CRASH_FIX.md` 与 `docs/R164_NEXT_ROUND_EXECUTION.md`。**

> 后续状态说明（2026-12-19 收口修正）：本回执记录 `f52ec8c02f` 时点。之后 `004171e9e8` 及本次文档/门禁收口提交已推送 GitHub `origin/coreelec-21-cpm`；最终提交后 smoke 口径为 `PASS=392 FAIL=0 SKIP=29`；构建机 `ci-local` 实测为 `FAIL=0 SKIP=0`（原 10 步），本次已将 `compile_check_dvl5.sh` 补接为第 11 步，待构建机复跑整套；Gitee 未在本仓库配置远端，同步状态需按实际授权回执单独确认。另：beta67 构建为删除 Kodi stamp 与 Kodi 源码根后的增量编译 327/327（非全量 clean build），按 R163 阶段 5 严格口径尚未留全量 clean build 记录，建议后续补一次干净构建确认或留存书面风险接受。

---

## 一、本轮做了什么

| 环节 | 结果 |
|---|---|
| 拉取 | GitHub 无新提交，本地基线 `52e2d9d809` |
| 文档后续工作 | R163 文档可在本机执行的项全部完成；真机项如实标注未完成 |
| 上一轮 bug 修复 | DV L5 字幕信号补丁完成真实交叉编译验证；修复 `compile_check.py` 的 include 改写缺陷 |
| 版本升级 | `DUNE_RELEASE_TAG` beta66 → beta67；新增 `release-notes-1.0.1R1beta67` |
| 编译 | 增量编译 RC=0，327/327 DONE，0 FAILED |
| mkimage | RC=0 |
| 门禁 | 全绿 |
| 发布 | 站点已上架 beta67，对外版本切换完成，线上回读一致 |
| 推送 | 待授权后推送两远端 |

---

## 二、DV L5 补丁的编译验证（上一轮遗留）

R163 提交只做了**静态验证**（补丁能 `patch -p1` 应用），从未真实编译过。本轮补上。

### 2.1 遇到的真问题

用 `compile_check.py` 编译补丁涉及的 `VideoPlayer.cpp` / `RenderManager.cpp` 时报错：

```
error: 'bool CVideoPlayer::IsSubtitleTrackEnabled() const' marked 'override', but does not override
```

追查后确认**不是补丁的缺陷**，而是编译检查工具的问题：

`compile_check.py` 的 `remap_include_paths()` 会把**所有**以构建树源码根为前缀的 `-I` 改写到受检临时树。但其中有一条指向构建产物目录 `.armv8a-*/build`，该目录存放构建期生成的头文件（`DllPaths_generated.h`）。改写后指向临时树中不存在的路径，导致：

1. 生成头找不到 → 编译失败；
2. 头文件解析回退到构建树的旧版 `RenderManager.h`（不含新方法）→ 报出误导性的 `override` 错误。

### 2.2 修复

`tools/emby-r146/compile_check.py`：`remap_include_paths()` 现在识别指向构建产物目录的 `-I`（路径首段为 `.armv8a*`），**原样保留不改写**；只改写源码树的 `-I`。

修复后在干净解包树上重编，DV L5 补丁 **2/2 通过**，无需人工干预。

### 2.3 固化为门禁

新增 `tools/emby-r146/compile_check_dvl5.sh`，与 `compile_check_all.sh` 同构（解包权威基线 → 零 fuzz 应用 101/102/103 三补丁 → 用真实交叉编译参数编译 103 补丁涉及的 2 个 cpp）。

> 说明：`compile_check_all.sh` 保持 16/16 契约不变（双补丁），DV L5 走独立脚本，不并入原有计数。

---

## 三、编译与门禁

### 3.1 增量编译

| 项 | 值 |
|---|---|
| 命令 | `runuser -u builder -- sh -c "cd '$REPO' && env PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release"` |
| 耗时 | 5 分 37 秒（增量，对比全量约 52 分钟） |
| 退出码 | 0 |
| 步数 | 327/327 DONE，0 FAILED |
| 真实 error | 无（`groff: fatal error`、`libgpg-error` 包名属信息性输出） |

**增量策略**：删除 kodi 包的 stamp 与源码根（`build/kodi-e0614.../`），强制重新解包以应用新增的 `kodi-103` 补丁，其余包 stamp 保留复用。

### 3.2 门禁套件

| 门禁 | 结果 |
|---|---|
| smoke-test-dune | PASS=390 FAIL=0 SKIP=30 |
| lint.sh | FAIL=0 SKIP=0 |
| compile_check_all.sh（双补丁） | 16/16 |
| compile_check_dvl5.sh（103 补丁） | 2/2 |
| emby run_tests.sh | 54/54 |
| fastvfs-harness | 36/36 |

### 3.3 产物核验

`kodi.bin` 红线符号齐全：

| 符号 | 状态 |
|---|---|
| `CFastCurlFile` / `FastVFS:` | OK |
| `CEmbyService` / `emby://` | OK |
| `removed stored Emby password` | OK |
| `libsqlite3.so.0`（DT_NEEDED） | OK（beta58 故障未复现） |
| `IsSubtitleTrackEnabled`（本轮 DV L5） | OK |

产物 SHA256：

| 产物 | SHA256 |
|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta67.tar` | `fcf26afae132a29943f583c04d22ee9fb9a0285c418385ab89971496cd67bc93` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta67-Generic.img.gz` | `db6217a2442a3333480b436c54114d3e174c120f023eb8274f4aa5ac91fe1781` |

---

## 四、站点发布

| 项 | 状态 |
|---|---|
| 产物上架 | tar / img.gz / 两个 sha256 文件已复制到站点目录，副本 SHA 与仓库一致 |
| 下载链接 | 两处已切到 beta67 |
| 标题与徽标 | 标题、版本徽标、页脚口径全部切到 beta67 |
| 更新日志 | 新增 beta67 段（面向用户，无编译测试内容）；beta66 / beta65 降级为历史归档 |
| 真机回归矩阵 | 补第 15 条 DV L5 字幕信号验收，条目数口径 12 → 15 |
| 自检脚本 | v4.9，仓库 / 镜像内 / 站点三处 SHA 一致（`d8efd967…`） |

### 线上回读

| 校验 | 结果 |
|---|---|
| index HTTP | 200 |
| 线上版本显示 | `版本 1.0.1R1beta67` |
| 线上下载链接 | tar / img.gz 两条均为 beta67 |
| 线上 SHA 展示 | 与仓库一致 |
| 线上 beta67 更新段 | 存在 |
| **线上 tar 流式下载 SHA** | `fcf26afa…`，与仓库**完全一致** |
| 线上 img.gz HTTP | 200，content-length 245171604 |

---

## 五、完成了 / 没完成

### 已完成

1. 拉取并合并 R161/R162/R163；
2. DV L5 补丁真实交叉编译验证（此前从未编译过）；
3. 修复 `compile_check.py` 的 include 改写缺陷；
4. 新增 `compile_check_dvl5.sh` 门禁脚本；
5. 修复 aarch64 ASan 全家桶在 qemu-user 下的段错误（静态链接 sanitizer 运行时），lint SKIP 由 1 降到 0；
6. 版本升级 beta66 → beta67，新增 release-notes；
7. 增量编译 + mkimage，327/327；
8. 全套门禁通过；
9. 站点发布上线，线上回读一致。

### 未完成

| 项 | 原因 |
|---|---|
| 真机验收 | 无真机环境。第 15 条 DV L5 字幕信号需真机确认字幕是否全程连续 |
| Gitee / GitHub 推送 | 需授权 |
| ci-local 全语言门禁 | 缺交叉工具链、libcurl ≥ 7.83、JDK + ant（SKIP=6） |
| kvim2 硬件确认 | 非目标设备，需对应硬件 |
| pkgcheck 误报复核 | 需上游仓库环境 |

---

## 六、红线合规

- 未改动 dovi blob、dtb；
- 保留 skin.bluray / DV / VS10 / FEL / AI PQ / 音频透传 / SSH；
- 8080 默认开启（kodi/kodi）保持；
- 对外更新日志不出现编译测试相关内容；
- 令牌仅临时内联使用，输出脱敏，git 配置无残留。
