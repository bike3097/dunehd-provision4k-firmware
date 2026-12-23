# WB 交接：R216 beta77 构建与真机验收

## 需要 WB 构建机执行

1. 基于 `coreelec-21-cpm` 最新提交（R216）执行 CoreELEC clean/增量构建，产出 beta77 镜像（`DUNE_RELEASE_TAG="1.0.1R1beta77"`）。
2. 确认 `script.dune-control` 版本 1.0.15 与 `dune-features` 的 `device-guard.sh`、`android-super.py` 已进入镜像；无需新增 Kodi C++ 补丁（R216 不涉及 kodi.bin 源码变更）。
3. 回传构建日志与镜像校验和；本机 VM 无完整 CoreELEC 交叉构建树，无法本机生成本版镜像。

## 真机验收（Dune HD Pro Vision 4K，beta77）

| 项 | 操作 | 预期 |
|---|---|---|
| device-guard 注册 | 设置 → DuneHD 增强 → 系统 → 注册本机 | 提示注册成功；`/flash/device-guard/allowlist.json` 存在；`mount \| grep /flash` 为 `ro`；`sh /usr/lib/coreelec/device-guard.sh --enrolled` rc=0 |
| device-guard 重置 | 清除注册（如菜单提供） | allowlist 删除，回到 OBSERVE；`/flash` 仍为 ro |
| OSD 更多菜单 | 播放电影按 OK → 更多 | 标题+9 行（含 TinyPPI）完整显示；面板底边在最后一行下方；进入画质子面板位置对齐 |
| 插件信息页 | 插件 → 程序插件 → DuneHD Enhancements → 信息 | 描述 5 行全显示（含末尾“硬件。”），与截图区域/关闭按钮不重叠 |
| super features | 系统 → 安卓分区特性，首次点击后 10s 内再点一次 | 首次显示导出进度并在 240s 内返回结果；第二次快速失败提示 busy，不出现双 Java/Python 并发 |
| AC3 转码 | 音频 → AC3 转码 | 不再直接弹失败；可手动选择并写入，失败时 textviewer 显示 RPC 错误 |
| TinyPPI App 链接 | 手机 DuneRemote v1.3.11 → 设置 → TinyPPI 监控数据源 | 明文显示令牌；输入 `FLMXLEHY` 或 `flmxlehy` 测试连接成功；显示仪表板地址，点击可在浏览器打开 `http://192.168.1.13:8099/` |

## 已知限制

- Kodi `Settings.GetSettingValue(audiooutput.ac3transcode)` 若在真机仍返回错误，本轮已改为允许手动写入并展示 RPC 详情；需 beta77 真机日志确认是设置未注册还是设置级别/依赖导致，后续可改为 Kodi 内置 `SetSetting` 命令或驱动层直接写 `guisettings.xml`（本轮不采用绕过 Kodi 设置系统的方案）。
- `android-super.py features` 首次仍需导出约 1.2GB 镜像，240s 是安全上限；若真机 eMMC 读速过慢仍超时，下一次迭代可加“成功后缓存报告 + 手动刷新”或改为只提取 build.prop/权限 XML 的局部读取方案。
- DuneRemote APK 由用户按既有流程自行发布 GitHub Release，不自动推 Release。

## WB 构建回填（2026-12-23，beta80 合入，暂不发布）

- 安装树 `script.dune-control` 版本 `1.0.15`；`device-guard.sh` / `audio-hotplug.py` / `android-super.py` 已随 dune-features / kodi / filesystem 重装进入镜像。
- 门禁：`ci-local.sh` 11/11 PASS，`smoke-test-dune` PASS=443 FAIL=0 SKIP=29，两遍 × 10 项额外复测 20/20 全绿。
- 未发布、未推送；真机验收仍待用户执行（见上表）。完整构建事实见 `docs/fix/BETA80_WB_BUILD_RECEIPT.md`。
