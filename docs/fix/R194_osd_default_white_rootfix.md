# R194：OSD 默认透明底白底根因修复与简介滚动优化

日期：2026-12-21  
基线：`253a8a5ba9`（R193）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc155`（仍与 R193 同批 beta72 构建）

## 一、复核发现：R193 只修了三处公共行，默认样式根因仍在

R193 给 `OsdMenuRow` / `OsdQualityRow` / `PosterSortRow` 显式加了空
`<texturenofocus></texturenofocus>`，但 `1080p/Defaults.xml` 的公共默认样式仍是：

```xml
<texturenofocus colordiffuse="transparent">solid.png</texturenofocus>
```

Kodi 21.3 源码 `xbmc/guilib/GUITexture.cpp`：

```cpp
UTILS::COLOR::Color color =
    (m_info.diffuseColor) ? (UTILS::COLOR::Color)m_info.diffuseColor : m_diffuseColor;
```

`CGUIInfoColor::Parse("transparent")` 解析为 `0x00000000`，三目条件按整数 0 判定为
false，于是回退到 `m_diffuseColor`（控件默认 `FFFFFFFF` 白色），`solid.png`
被整块涂成不透明白底。于是所有**依赖默认样式**的 button / togglebutton /
radiobutton 未选中态都会渲染成白底，白字直接看不见（图一「更多」列表即此现象）。

## 二、修复内容

1. `Defaults.xml` 的 button / togglebutton / radiobutton 未选中底改为空贴图标签：
   `<texturenofocus></texturenofocus>`、`<alttexturenofocus></alttexturenofocus>`；
   `CTextureInfo` 文件名为空时 `CGUITexture::Render` 直接返回，不绘制任何底块。
2. 清理全皮肤 97 处冗余的空 `<texturenofocus>`（默认已统一为空，删除重复声明；
   `DialogContextMenu.xml` 自闭合空标签同步删除），kdk 维持 0 警告。
3. `Includes.xml` `PosterSortRow` 未选中圆点的 `transparent + white.png` 改为空贴图，
   排序面板未选中行左侧不再出现白块。
4. `DialogVideoInfo.xml` 简介 `autoscroll` 由 `time=3000 delay=4000 repeat=5000`
   调整为 `time=1200 delay=2500 repeat=4000`，长剧情 2.5 秒后按 1.2 秒/行平滑上滚。
5. 门禁：
   - `scripts/verify-skin-clean.py` 新增 `check_transparent_texture()`，禁止
     `colordiffuse="transparent"` 或 `00000000` 搭配非空贴图；
   - `scripts/smoke-test-dune` §30g 验证 Defaults 空贴图、全 1080p 无
     `colordiffuse="transparent"` 与简介新滚动参数；
   - 版本升至皮肤 `2.0.0~rc155`，同步 `addon.xml`/`changelog.txt`/`package.mk`/
     `release-notes-1.0.1R1beta72`/`docs/wb-followup-R193.md`。

## 三、复测结果（2026-12-21，VM `vm`）

| 项目 | 命令 | 结果 |
|---|---|---|
| kdk 第 1 次 | `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| kdk 第 2 次 | `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| 皮肤清理门禁 | `python3 scripts/verify-skin-clean.py` | PASS：include 55 全使用、media 111 全引用、透明误用 0、版本一致 |
| 按钮契约 | `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| 静态检查全家桶 | `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（Python/Shell/C 全通过，aarch64 交叉 ASan 工具链未装 SKIP） |
| 冒烟测试 | `bash scripts/smoke-test-dune` | PASS=301 FAIL=0 SKIP=112 |

说明：DuneRemote 本轮未改代码，v1.3.7 APK 仍为 R193 构建产物
（`DuneRemote/apk/DuneRemote-v1.3.7.apk`，SHA-256 `eff1e1667812fbe1720ed15f72b6e554c0afe311d7a88973d0ea07ed63a41596`）。
真机视觉验收仍需 WB 重编 beta72 后按 `docs/wb-followup-R193.md` 执行。