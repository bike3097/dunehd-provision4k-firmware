# 开机画面（splash/皮肤）问题定位与修复报告 R4

日期：2026-12-07
触发：用户刷入 R3 后回传 boot-trace + 电视屏幕照片，反馈"皮肤界面有问题"

## 一、现象与证据

### 日志（boot-trace3，只有 boot-count + boot-1.log）
- boot-count = 1（仅启动一次，无崩溃循环）
- kodi_alive = 1，从 up=19.89 持续到 up=26.29
- crashes = 0，无 crash 日志，boot_status 空、kodi_FAILED=no

**结论：R2/R3 的 skin 修复已生效，Kodi 正常启动且稳定运行，未进 SAFE 模式。**

### 照片
- 顶部黑色窄条 + 左上角 `DUNE HD PRO VISION 4K` 白字（小、贴边）
- 下方蓝色竖条纹铺满，右侧有一块颜色不同的矩形
- 无任何 Kodi 主界面图标/菜单
- 照片蓝色区平均 RGB = (57,126,215)，为鲜明亮蓝

## 二、已确认事实

1. skin.dunehd 的 XML 层全部完整：
   - Home.xml / Startup.xml / Includes.xml 语法合法
   - include 链（DuneColors/DuneBackground/DuneTopBar/DuneBottomBar/DuneLargeIconButton）全部有定义
   - 本地化字符串 31100-31132 在 en_gb/zh_cn 均存在
   - 字体 Font.xml 定义完整，3 个 ttf 文件齐全
   - 8 个 large_icons 图标 PNG 均为 RGBA、存在且有效
2. 镜像内 initramfs splash-1080.png 是官方纯黑图；Kodi splash.png 纯黑；applaunch_screen 黑底蓝点——都不是照片的亮蓝竖条纹
3. 唯一含蓝色竖条纹 + `DUNE HD PRO VISION 4K` 的资源是 boot_assets/oemsplash.png（未进镜像）及其 8-bit 索引色 BMP 版本
4. **确认存在 bug**：生效的 boot-logo-1080.bmp.gz 是 8-bit 索引色 BMP（1920x1080x8，256 色调色板）

## 三、根因（代码级实锤）

U-Boot `drivers/video/video_bmp.c` 第 234-241 行的位深匹配规则：

```c
if (bmp_bpix == 8  && bpix == 16) ...   // 8bit BMP 只配 16bpp LCD
if (bmp_bpix == 24 && bpix == 32) ...   // 24bit BMP 配 32bpp LCD
```

4Pro 的 framebuffer 是 **32bpp**，而旧的 boot-logo 是 **8-bit 索引色 BMP**——不在 U-Boot 支持组合内，会被错误解码/拒绝，表现为色块错位、条纹、文字压边（与照片症状一致）。

另外发现两处配套 bug：
- `bootloader/update.sh`：boot-logo 更新分支只覆盖 Odroid/LePotato/Radxa 等特定 SUBDEVICE，**4Pro 的 SUBDEVICE=Generic 不在其中**，刷机/升级时不会更新启动分区 logo
- `bootloader/mkimage`：同样问题，Generic 设备不把 boot-logo 打包进刷机包启动分区

## 四、修复（3 处，均已进新包）

| 修复 | 内容 |
|------|------|
| boot-logo 源 | `distributions/CoreELEC/splash/Amlogic-ng/boot-logo-1080.bmp.gz` 由 8-bit BMP 重建为 **24-bit BMP**（1920x1080x24，bit_count=24），内容沿用 Dune HD PRO VISION 4K logo；原 8bit 源备份至 boot_assets/ |
| update.sh | 新增 Generic 分支，刷机/升级时把 24bit boot-logo 拷到启动分区 |
| mkimage | 新增 Generic 分支，把 24bit boot-logo 打包进刷机包启动分区 |

验证：
- install_pkg 与最终镜像的 boot-logo 均为 1920x1080x24（bit_count=24）✅
- 两个 bootloader 脚本 bash -n 语法检查通过 ✅
- make release + make image 零错误 ✅
- 回归检查：R2/R3 的 manifest/sqlite/settings/8080/音频预置修复全部保留 ✅

## 五、尚需实机确认（重要）

静态证据已排除 skin XML 问题，并修复了一个确凿的 8bit BMP 兼容性 bug。但照片里"图标/菜单未显示"的完整根因仍需真机确认，请用户反馈：

1. 照片那个画面是**一直静止卡住**，还是**几秒后会出现 Kodi 主菜单**？
2. 用遥控器按方向键/OK，画面有无反应？
3. 若能进主菜单，图标是否只是拍摄曝光看不清？

若刷入本包 R4 后开机 logo 恢复正常（居中 DUNE HD logo + 竖条纹背景，无错位花屏），说明 8bit BMP 位深问题已解决；若仍停在异常界面，请回传 `/storage/.kodi/temp/kodi.log`（本次日志包未包含），以便定位 Kodi GUI 渲染层问题。

## 六、交付

- 新包：DuneHD-Amlogic-ng.arm-21.3-Omega_avdvplus_R10_20261207194926-Generic.img.gz（264M）
  SHA256: 62fef6e7b088e62b7d8e2825e17af2319f2da8397ad04437e14e0b88352b97a2
