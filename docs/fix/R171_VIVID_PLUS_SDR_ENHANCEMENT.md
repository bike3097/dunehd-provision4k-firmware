# R171 Vivid+ SDR 画质增强（软件近似）源码报告与 WB 编译交接

日期：2026-12-20  
范围：CoreELEC 21 / beta68 `coreelec-21-cpm` 源码树（`dune-control` 1.0.8 + `vxp-engine.sh` + 门禁/自检）  
状态：**源码已改完，本地静态/回归门禁全部通过；尚未编译新固件镜像，需要 WB 拉取后重编并在真机确认观感。**

## 一、先说结论

- 在现有固件中新增 **Vivid+ SDR 画质增强（软件近似）**：`VXP vivid_max` 预设叠加 `AI PQ high`，面向 SDR 视频提升饱和度、对比度、亮部层次和锐度观感，对标流媒体会员画质增强的**视觉方向**。
- **不是**华为视频「臻彩 MAX / 臻彩 1080P」或爱奇艺「帧绮映画 MAX / 帧享」的官方实现，也**不是** HDR Vivid 动态元数据输出；未下载、未反编译任何闭源商业 App，不涉及私有算法或 DRM。
- 视频菜单新增 **「Vivid+ 画质增强（SDR 软件近似）」** 一键开关；开启时 `vxp --preset vivid_max --apply` + `aipq --preset high --apply`，关闭时恢复 `vxp standard` + `aipq off`。
- 「画质档位」里也可单独选择新增的 `vivid_max` 档位；`dune-control` 升到 **1.0.8**，中英文字符串已补齐。
- **限制说明**：4Pro 的 4.9-20 内核没有 `sharpness/sharp` 节点（脚本会尝试候选节点，不存在则跳过并记录，不伪造效果）；真正 HDR Vivid 需要 Kodi/HDMI/内核整条链路支持，当前 Amlogic 4.9 栈不具备，本次不冒充 HDR Vivid。

## 二、改动内容

### 2.1 `vxp-engine.sh`

新增预设：

```text
vivid_max: ace=1|shadows=42|highlights=55|deinterlace=auto|saturation=88|contrast=22|sharpness=30
```

- 解析器新增可选维度 `contrast` / `sharpness`；旧档位未显式提供 `contrast` 时仍沿用 `ace` 映射，保持原行为。
- `vivid_max` 显式 `contrast=22` 优先于 `ace`；亮度走 `shadows=42` 写 `/sys/class/video/brightness`（候选节点依次探测），饱和度写 `/sys/class/video/saturation`，对比度写 `/sys/class/video/contrast` 等候选节点。
- 锐度按 `/sys/class/video/sharpness` → `/sys/class/video/sharp` → `/sys/class/amvideo/sharpness` 顺序探测，存在才写；真实 4Pro 4.9-20 无该节点时跳过。
- `--list` 与帮助文本加入 `vivid_max`。

### 2.2 `dune-control`（1.0.7 → 1.0.8）

- `VXP_PRESETS` 增加 `("vivid_max", 30205)`。
- 新增 `_toggle_vivid_plus()`：读取当前 VXP 档位决定开/关方向；同时调用 `vxp` 与 `aipq` 两个脚本；记录 `VIVID_PLUS` 日志；任一失败则错误通知并展示两段脚本输出。
- 视频菜单末尾新增 `L(30205)` 入口（原有 0–4 项索引保持不变，避免破坏既有皮肤/测试契约），索引 5 调用 `_toggle_vivid_plus()`。
- `strings.po` 中英文补齐 `#30205 / #30206 / #30207`。
- `addon.xml` 与 `package.mk` 版本同步 `1.0.8`，双语 changelog 增加 1.0.8 条目。

### 2.3 门禁与真机自检

- `scripts/smoke-test-dune`：
  - VXP mock 新增 `vivid_max` 断言：亮度 42 / 对比度 22 / 饱和度 88 / 锐度 30 / `bypass_all=0` / 持久化 `vivid_max`；
  - Python 插件 mock 新增 Vivid+ 开/关路径断言（`vxp vivid_max + aipq high` 与 `vxp standard + aipq off`，分别通知 `L30206` / `L30207`）；
  - 版本一致性断言更新为 `1.0.8`，自检 mock 纳入 `[PASS] Vivid+ SDR 增强`。
- `dune-selftest.sh`：新增 Vivid+ 入口/预设存在性检查（`dune-control 1.0.8+`）。

## 三、为什么是软件近似，而不是原生 HDR Vivid

- 已核对 FFmpeg 8.1.4：`libavutil/hdr_dynamic_vivid_metadata.h`、`AVDynamicHDRVivid` 存在，`libavcodec/hevc/hevcdec.c` 会把 HDR Vivid 解析挂到 `AV_FRAME_DATA_DYNAMIC_HDR_VIVID`；但当前 Kodi 21 播放链没有读取该 side data，Amlogic 4.9 内核/HDMI 链路也不能输出 HDR Vivid 动态元数据。
- 华为「臻彩」、爱奇艺「帧绮映画」是各自闭源 App/终端侧的画质增强品牌与算法体系，包含私有处理与认证环节；不通过下载/反编译商业 App 提取。
- 因此本轮落地的是可直接在现有 CoreELEC 源码中生效的 **SDR 软件画质增强风格**：通过内核可用的 VXP/AI PQ 节点提升饱和度、对比度和明暗层次，观感方向接近会员增强，但不等同于官方认证画质。

## 四、验证结果（本地，2026-12-20）

| 项目 | 结果 |
|---|---|
| `python3 -m py_compile dune-control/default.py` | PASS |
| `sh -n vxp-engine.sh` / `dune-selftest.sh` / `bash -n smoke-test-dune` | PASS |
| `msgfmt -c`（中/英 strings.po） | PASS |
| `./scripts/smoke-test-dune` | **PASS=286 FAIL=0 SKIP=112**（SKIP 为无本地镜像/kodi.bin） |
| `./scripts/verify-kdk` | **errors=0 warnings=0 muted=6** |
| `python3 scripts/skin_button_contract.py` | **PASS（78 checks）** |
| `bash scripts/lint.sh -v` | **FAIL=0 SKIP=1**（仅缺 aarch64 交叉工具链 ASan SKIP） |

本地无构建镜像与 Android/真机环境，未运行 aarch64 交叉 ASan 与真机画面验收。

## 五、WB 编译与真机验收交接

1. 拉取 `coreelec-21-cpm` 最新提交（包含本报告及 R171 源码提交）。
2. 重点确保 `dune-control`（1.0.8）与 `dune-features` 脚本重新打包进镜像；如构建缓存保留旧插件包，请清理旧 `script.dune-control` / `dune-features` 产物后重编。
3. 产物核对：
   - 镜像内 `/usr/share/kodi/addons/script.dune-control/addon.xml` 版本为 `1.0.8`；
   - `/usr/share/kodi/addons/script.dune-control/default.py` 含 `_toggle_vivid_plus` 与 `vivid_max`；
   - `/usr/lib/coreelec/vxp-engine.sh` 的 `--list` 输出包含 `vivid_max` 及上述参数。
4. 真机验收步骤：
   - 进入「插件 / 程序 → DuneHD Enhancements → 视频」，确认出现「Vivid+ 画质增强（SDR 软件近似）」；
   - 播放 SDR 片源，开启 Vivid+，观察色彩/对比度/层次变化；再次选择同一项可关闭并恢复 `standard` + AI PQ off；
   - 通过 SSH 执行 `sh /usr/lib/coreelec/vxp-engine.sh --probe`、`--current` 与 `sh /usr/lib/coreelec/aipq-engine.sh --current`，确认节点写入/档位符合预期；
   - 运行 `dune-selftest.sh`，确认出现 `[PASS] Vivid+ SDR 增强` 与 `dune-control 版本 1.0.8`。
5. 观感调参：如真机觉得过艳/过锐，可调整 `vivid_max` 中的 `saturation` / `contrast` / `shadows` / `sharpness`（当前 `saturation=88`、`contrast=22`、`shadows=42`、`sharpness=30`）；4Pro 若无锐度节点，锐度不会生效属预期。

## 六、改动文件清单

- `packages/addons/script/dune-features/scripts/vxp-engine.sh`
- `packages/addons/script/dune-control/default.py`
- `packages/addons/script/dune-control/addon.xml`
- `packages/addons/script/dune-control/package.mk`
- `packages/addons/script/dune-control/resources/language/resource.language.zh_cn/strings.po`
- `packages/addons/script/dune-control/resources/language/resource.language.en_gb/strings.po`
- `packages/addons/script/dune-features/scripts/dune-selftest.sh`
- `scripts/smoke-test-dune`
- `docs/fix/R171_VIVID_PLUS_SDR_ENHANCEMENT.md`