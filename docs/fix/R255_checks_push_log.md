# R255 检查与推送记录

## 1. 皮肤与固件门禁（第一轮）

- `python3 -B scripts/verify-skin-clean.py`：RC=0；PASS（include 58 项全使用、variable 无死项、控件 id 无重复、media 158 项全引用、字符串无死项、透明误用 0、字体引用完整、版本一致）。
- `/home/user/tools/apache-ant-1.10.18/bin/ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk`：RC=0，BUILD SUCCESSFUL；skin_audit 全部 PASS（xml 81、info 129、var 93、include 571、texture 485、po 262、localize 354 提示 94 项已人工确认、version 1、focus 203；失败 0）；kdk omega errors=0 warnings=0。
- `bash scripts/lint.sh`：RC=0，FAIL=0 SKIP=1；Python/Shell/C 通过，kdk errors=0 warnings=0。
- `bash scripts/smoke-test-dune`：RC=0；`PASS=361 FAIL=0 SKIP=113`（未检测到 WB 构建产物 image/target，113 条镜像级判据按脚本规则 SKIP）；R255 门禁 `详情页继续播放改用 ListItem.IsResumable、皮肤 rc175 / 固件 beta102、DuneRemote v1.5.0 历史播放门禁通过`。
- 首轮发现的自身问题及修复：`addon.xml` news 中未转义 `<0.5%` 导致 XML 解析失败 → 改为「低于 0.5%」；R228 历史门禁的字符串拼接 `~rc + 174` 未随版本替换 → 更新为 175；R255 门禁对 `defaultcontrol` 误写为无 `always` 属性 → 按现状 `defaultcontrol always="true">8` 校验通过。

## 2. DuneRemote v1.5.0

- 最终代码：`./gradlew :app:testDebugUnitTest :app:detekt :app:lintDebug --offline --rerun-tasks --no-daemon`：BUILD SUCCESSFUL；102 tests / 0 failures / 0 errors；`HistoryFeatureTest` 11/11 PASS；Detekt 0 issue（detekt.txt 空）；Android Lint `No Issues Found`（`lint-results-debug.xml` 仅 `<issues format="6" by="lint 9.5.3"></issues>`，0 条）。
- 之前一轮同命令（版本号仍 28 时）同样 102/102 PASS、Detekt 0、Lint 0 issues；版本升至 29 后复跑通过。
- Release：`./gradlew :app:assembleRelease --offline --no-daemon`：BUILD SUCCESSFUL；APK 2,401,996 字节；`aapt2 dump badging` 确认 `versionCode='29' versionName='1.5.0'`；`apksigner verify --print-certs` 通过 v2 签名，证书 SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`；SHA-256 `6029cfcfd91e0fe6708a97c5894a0e9583de6dc6ecb759ff58559a52a0cbab1e`。
- 已提交并推送 `duneremote-app` 分支：`14d60123e1 release(duneremote): v1.5.0 历史播放与续播`；tag `DuneRemote-v1.5.0` 已推送；APK 位于 `DuneRemote/apk/DuneRemote-v1.5.0.apk`。

## 3. 说明与未验证项

- 当前环境无 WB 固件构建产物（image/target），113 条镜像级 smoke 判据为 SKIP；未执行 WB 镜像构建（按交接单由 WB 完成）。
- DuneRemote 未做真机/模拟器手工 UI 走查：当前云主机无 Android 模拟器与真实电视设备；JVM 单元测试覆盖历史模型/控制器/ViewModel/RPC 契约，APK 为真实 Release 构建并签名校验通过。
- 固件实时 R255 改动仅为皮肤 XML `<visible>` 与版本/文档/门禁，未改 Kodi C++/内核补丁，无数据库或协议迁移。

## WB 实跑回填（beta103 已发布，2026-12-26）

R255 皮肤 rc175 `ListItem.IsResumable` 与 DuneRemote v1.5.0 已并入 beta103 由 WB 干净解包全量构建上线；DuneRemote v1.5.0 APK SHA256 `6029cfcfd91e0fe6708a97c5894a0e9583de6dc6ecb759ff58559a52a0cbab1e` 已核对，站点无 App 专区、APK 不打包进镜像。
