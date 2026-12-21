# R189 OPPO 字标全页统一调用

## 问题

R188 仅更新了主页 `oppo_wordmark.png`（192×30），其他带 OPPO 字标的页面仍沿用旧尺寸/旧烘焙图：

- `DialogBusy.xml` 起播加载页：直接引用 `oppo_wordmark.png`，但控件仍是旧 291×81、位置 (814,430)，会被拉伸变形。
- `DialogVideoInfo.xml` 影片详情页：使用旧烘焙图 `detail_brand_oppo_cinema.png`（260×64，内置旧字体 oppo + CINEMA），与主页新字标不一致。

## 修改

1. `Includes.xml` 新增公共 include `OppoWordmark`：
   - 固定 192×30 官方比例尺寸、贴图 `oppo_wordmark.png`、`aspectratio=keep`；
   - 参数 `x/y/color/visible`，各页只调用不重复内联定义。
2. `Home.xml`：改为调用 `OppoWordmark`（x=80, y=60）。
3. `DialogBusy.xml`：改为调用 `OppoWordmark`（x=864, y=430，居中 192×30；保留起播可见条件）。
4. `DialogVideoInfo.xml`：改为调用 `OppoWordmark`（x=80, y=54，着色 `ThemePrimaryVar`），右侧增加 `CINEMA` 标签（x=292, y=54, font10/18px，与字标垂直居中），替代旧烘焙图；文本走本地化字符串 `#31856`，颜色沿用 Default label 的 `ThemePrimaryVar`，无硬编码/未翻译告警。
5. 删除死文件 `media/detail_brand_oppo_cinema.png`；全皮肤 XML 中 `oppo_wordmark.png` 仅在 `Includes.xml` 出现一次。
6. 皮肤版本升至 `2.0.0~rc152`；`smoke-test-dune` 更新 R186/R187 断言并新增 `34r189` 全页统一回归。

## 验证

- `ant -f verify/build.xml validate audit kdk` 连续 2 次：BUILD SUCCESSFUL，kdk `errors=0 warnings=0 muted=0`。
- `bash scripts/lint.sh -v`：PASS，`FAIL=0 SKIP=1`（缺 aarch64 交叉工具链）。
- `bash scripts/smoke-test-dune` 连续 2 次：`PASS=297 FAIL=0 SKIP=112`（含 34r189）。
- `git diff --check`：PASS。
