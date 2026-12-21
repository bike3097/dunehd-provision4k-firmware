# R188 左上 oppo 字标官方尺寸对齐

## 问题

R187 左上角 oppo 字标使用 160×45 的控制尺寸与 291×81 通用字体字标，比例偏窄偏大，与真实 OPPO UDP-203 主页的白色字标不一致；用户要求按官方字体大小调整。

## 官方尺寸实测

对多张 OPPO UDP-203 官方/实拍主页截图（1280×716、1080×608）做左上区域字形定位测量：

| 来源分辨率 | 字标像素边界 | 比例换算到 1920×1080 |
|---|---|---|
| 1080×608 | x45–152，y34–49，108×16 | 192×28.4 |
| 1280×716 | x47–174，y42–61，128×20 | 192×30.0 |

结论：1920×1080 下官方字标约 **192×30px**，左上位置约 **(80,60)**，宽度约占屏宽 10%。

## 修改

1. 重绘 `packages/mediacenter/kodi-theme-bluray/files/media/oppo_wordmark.png` 为 192×30 透明底白色字标：从官方 1280 截图提取四个字形轮廓（去除星点噪点、保留原字标宽扁几何比例与 p 降部），LANCZOS 缩放抗锯齿。
2. `Home.xml`：左上字标控件从 `(78,48,160,45)` 改为 `(80,60,192,30)`，贴图保持 `aspectratio=keep` 不变形。
3. 皮肤版本升至 `2.0.0~rc151`；`smoke-test-dune` 版本断言、logo 坐标尺寸断言更新，新增 `oppo_wordmark.png` 尺寸 == (192,30) 检查。

## 验证

- `ant -f verify/build.xml validate audit kdk` 连续 2 次：BUILD SUCCESSFUL，kdk 3.4.0 `errors=0 warnings=0 muted=0`。
- `bash scripts/lint.sh -v`：PASS，`FAIL=0 SKIP=1`（缺 aarch64 交叉工具链）。
- `bash scripts/smoke-test-dune` 连续 2 次：`PASS=296 FAIL=0 SKIP=112`（含更新后的 R187/R188 字标回归）。
- `git diff --check`：PASS。
