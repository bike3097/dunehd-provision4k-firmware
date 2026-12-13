# 仓库整理执行记录（第一批 / R61）

日期：2026-12-13
依据：《4Pro 固件项目仓库整理方案》，基线 96c2678（R60）
范围：第一批低风险文本改动（用户授权）。不动 Git 历史、不碰已发布口径。
提交：内层 `coreelec-21-cpm` = `5030f0ef1c`；外层 `master` = `fd580b4`；均已推送 Gitee，远端 HEAD 一致。

## 各条实际结果

| 方案条目 | 结果 | 说明 |
|---|---|---|
| 3.1 文档归并 | ✅ 完成 | 46 份报告按职责归入 docs/ 五类（build 13 / reverse 15 / fix 11 / decision 5 / reference 2），git 全部识别为 100% rename、内容零改动；README 留根目录。根目录 .md 从 47 降到 3（README/CHANGELOG/BINARIES）。 |
| 3.2 更新日志收敛 | ✅ 完成 | 三份日志合一为根目录唯一 CHANGELOG.md。两份旧 txt（R15 / beta1）独有内容（版本号换线、角标、X10.7 增强层、SACD、R30-R33 花屏/汉化）并入「历史沿革」节后删除。校验无脚本引用旧路径。 |
| 3.4 docs/INDEX.md | ✅ 完成 | 四列表（文件/结论/版本/是否有效），标注 BOOT_DESKTOP_FIX_REPORT(R3) 已被 R24/R59 取代、GITEE_PUSH_STATUS 强推后 SHA 已变等。 |
| 4.2 .gitignore 加固 | ✅ 完成 | 追加 `*.apk/*.apk.*/*.iso/*.mkv/*.m2ts/*.7z/*.rar/*.onnx.*/derived//*.dump`；check-ignore 实测命中。 |
| 4.3 dovi5 反选 | ✅ 完成 | 内外层 .gitignore 各加显式反选。核实：blob 本来就未被忽略、两层均跟踪（方案"靠 force-add"判断不准，反选是保险，防止 future `*.ko` 规则误伤）。 |
| 4.4 BINARIES.md | ✅ 完成 | 五行登记表 + 已剔除/上游自带两节。 |
| 6.x 版本单一来源 | ⚠️ 部分（按用户决定） | options TAG 保持 beta15 唯一真值；自检脚本 `2.8 (R58/beta16…)` **保持现状不改**（该版本已随 SHA `9cd4d684` 发布上线，改动会破坏版本前后同口径）。beta16 记为已知偏差，写入 RELEASE_SOP 第②节，下一发版窗口统一修。 |
| 7.1 skin.dunehd 重复树 | ⚠️ 部分（保守处置） | 核实发现自研 skin.dunehd 已于 R10 下线，当前镜像用 skin.estuary.modv2；build.sh 与 build-dune-dual 均不读 build-custom，两份 skin.dunehd 是历史残留、不参与编译。故未按方案 A 做"构建脚本复制"（前提不成立），仅各加防呆 README 标注状态与重复字体风险；物理删除留后续窗口。 |
| 7.2 ap6xxx 防呆 | ✅ 完成 | NE 那份 package.mk 头部加三行防呆注释（不参与 NG 构建、NG 走共享那份、保留为 rebase 兼容）。 |
| 9 发布 SOP | ✅ 完成 | 落成 docs/decision/RELEASE_SOP.md 长期守则（10 步 + 强推纪律）。 |
| README 重写 | ✅ 完成 | 加入三条硬规矩 + 目录职责表 + 快速入口 + 正确相对链接；本次改动文件内部链接校验 0 断链。 |

## 方案判断偏差记录

1. **体积数据过时**：方案写 .git 674MB / 工作区 815MB；沙箱实测 .git 147MB（R60 已重写+GC 后）、工作区 39G（含 build 中间物）。方案的体积数字应是 Windows 本地旧 clone 的值。
2. **dovi5 force-add 判断不准**：blob 实际未被 ignore、正常跟踪，反选只是保险。
3. **skin.dunehd 重复树处置前提不成立**：方案按"两份都参与构建"设计处置 A/B，实际自研皮肤已下线、两份都不参与当前编译，改为防呆标注、不物理删。
4. **版本号"明知故犯"定性偏重**：beta16 是已发布包的一部分，保持它与发布口径一致是对的；方案要求立即改三处会破坏已发布版本的前后一致性。

## 未做（按用户授权范围）

- 第五批历史治理（filter-repo 剔 98.5MB APK blob + 强推）：属第三批不可逆操作，未授权，未执行。APK blob `34b02a4f68` 仍在历史中。
- 版本号立即统一、自检脚本重发：按用户决定保持已发布口径。

> 本记录保留"当时怎么想、哪条判断错了"，供后续接手人参考，不追求好看。

---

## R62 追加：物理删除两份 skin.dunehd（2026-12-13）

**授权**：用户本轮明确选择"只删旧 skin.dunehd"，不动历史、不强推、版本口径保持现状。
**操作**：`git rm -r skin.dunehd build-custom/packages/skin.dunehd`，共 825 个文件（412+413），外层 backup 仓库跟踪，内层 CoreELEC-cpm 不跟踪（0 文件）。**历史仍完整保留，可随时 `git checkout` 恢复，可逆。**

删除前安全核实：
- 构建链 `scripts/build-dune-dual` / `scripts/image release`：不读这两份目录 ✅
- 真机自检 `dune-selftest.sh`（内层）：不引用 ✅
- 当前镜像默认皮肤 `skin.estuary.modv2`（kodi-theme-modv2）：不依赖这两份目录 ✅

**删除后仍硬引用该路径的历史脚本（均不参与当前构建/发布，属预期内失效，未改代码）**：

| 脚本 | 性质 | 影响 |
|---|---|---|
| `scripts/tests/test_py_runtime.py` | 开发期全家桶测试 | 以已删目录为素材，运行会 FAIL；如需再跑须先从 git 恢复皮肤源 |
| `scripts/deploy.sh` | 历史 U 盘部署（R10 后已不走） | **R63 已处置**：整块删除“安装皮肤 + 写 lookandfeel.skin”两节（原第 1、2 节）并重排章节号。原第 52 行 `skin.set('value','skin.dunehd')` 会把 guisettings 指向镜像中已不存在的皮肤 ID，Kodi 加载失败即 Terminating、反复重启——不是“须留意”，是跑一次就砖。现脚本只管开机画面/驱动/autostart/减肥 |
| `scripts/apply_p5.py` / `patch-osd-entry.py` / `ant_audit_fix.py` | 历史一次性补丁重放工具 | 硬编码三树路径，当前无需重放；如重放须先恢复皮肤源 |

配套文档同步：README.md 三处描述由"历史保留"改为"R62 已物理删除，仅留 git 历史"。
