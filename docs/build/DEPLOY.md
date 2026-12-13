# Aurora 蓝光机 — 部署指南

> 基于 **CoreELEC 21.3-Omega**（Amlogic-ne.aarch64 / Kodi 21）定制
> 目标：1:1 还原 Dune HD Pro Vision 4K 界面，减肥为纯蓝光播放器

## 一、交付内容一览

| 目录/文件 | 用途 |
|-----------|------|
| `skin.dunehd/` | Kodi 皮肤，1:1 仿 Dune HD UI（主界面/海报墙/播放页/详情页），素材来自 Dune 官方固件 |
| `boot_assets/` | 开机画面（oemsplash.png + boot-logo-1080.bmp.gz） |
| `extra/` | 45 个驱动模块（dovi.ko 等） |
| `scripts/deploy.sh` | 一键部署脚本（在盒子上运行） |
| `scripts/slim-coreelec.sh` | 减肥脚本 |
| `scripts/autostart.sh` | 开机驱动加载 |
| `scripts/aai2png.py` | Dune .aai 图标转换工具（开发用） |
| `backup/` | Dune 固件完整解包资源（只读参考） |
| `CORELEC_BUILD.md` | 完整系统定制构建方案 |

## 二、快速部署（推荐：已有 CoreELEC 21.3 的盒子）

### 前置条件
- 盒子已刷 CoreELEC 21.3-Omega（Amlogic-ne）
- 已启用 SSH（root / coreelec）或能挂载 U 盘
- 目标硬件：S905X4-J（ohm 平台）

### 步骤

**1. 把文件传到盒子**

方式 A — SCP：
```bash
# 在电脑上执行（把 <盒子IP> 换成实际 IP）
scp -r skin.dunehd boot_assets extra scripts root@<盒子IP>:/storage/aurora-deploy/
```

方式 B — U 盘：
```
把 skin.dunehd、boot_assets、extra、scripts 四个目录
拷到 U 盘根目录的 aurora-deploy/ 文件夹
把 U 盘插到盒子
```

**2. 运行一键部署**
```bash
# SSH 登录盒子后
ssh root@<盒子IP>              # 密码 coreelec
cd /storage/aurora-deploy       # 或 U 盘: cd /media/USB/aurora-deploy
sh scripts/deploy.sh .
```

**3. 重启**
```bash
reboot
```

重启后：
- Kodi 使用 DuneHD 皮肤（灰蓝拉丝主界面 + 大图标）
- 开机画面变为 Dune 风格
- dovi.ko 等驱动自动加载（日志：`/storage/.config/aurora-autostart.log`）

## 三、皮肤说明

### 界面还原对照

| Dune 蓝光机界面 | 皮肤文件 | 使用的原生素材 |
|-----------------|----------|----------------|
| 开机画面 | boot_assets + Startup.xml | Dune logo + 拉丝背景 |
| 主界面（3×2 大图标）| Home.xml | large_icons/*.png（movie/tv/setup 等）|
| 海报墙 | MyVideoNav.xml | no_poster.png + 影片封面 |
| 播放页 OSD | VideoFullScreen.xml | osd_icons/*.png + DV 标识 |
| 播放详情页 | DialogVideoInfo.xml | 海报 + 影片信息 |

### 图标来源
824 个 `.aai`（Dune 私有动画图标）已通过 `scripts/aai2png.py` 无损转换为 PNG：
- 格式：8 字节头（宽/高，uint32 LE）+ BGRA 原始像素
- 转换后可直接被 Kodi 皮肤读取

## 四、减肥说明

`slim-coreelec.sh` 移除/禁用了：
- 流媒体插件（inputstream.adaptive 等）
- 游戏插件（game.*）
- 天气插件（weather.*）
- PVR 插件（pvr.*）
- 屏保/可视化（screensaver.rsxs / visualization.*）
- 其他 repository 插件

保留核心：视频/音乐/图片播放、海报墙、Dolby Vision、BD-J。

> 保守策略：不删除只读系统分区文件，安全可回退。

## 五、驱动说明

| 驱动 | 用途 | 来源 |
|------|------|------|
| dovi.ko | Dolby Vision FEL 双层（内核 5.4.61） | Dune odm.img |
| dovi_fw.bin | DV 配套固件 | Dune odm_ext.img |
| dhdpci.ko | Broadcom BCM43752 PCIe WiFi | Dune vendor.img |
| amvdec_*.ko | AV1/HEVC/H264/VP9 硬解 | Dune vendor.img |
| mali.ko / vpu.ko | GPU / 显示引擎 | Dune vendor.img |

**重要**：`dovi.ko` 的 vermagic 是 `5.4.61-android11`。CoreELEC 21.3 内核是 5.4.x 但**具体版本可能不同**，如果 insmod 报 `Invalid module format`，需要：
1. 查看 CoreELEC 内核版本：`uname -r`
2. 用对应内核重新编译 dovi.ko，或
3. 从 CoreELEC DV 专题帖获取匹配版本（详见 `BLURAY_COREELEC_DEV.md` §5.1）

## 六、回退

```bash
# 恢复默认皮肤
rm -rf /storage/.kodi/addons/skin.dunehd
# 编辑 guisettings.xml 把 lookandfeel.skin 改回 skin.estuary
# 或删除高级设置
rm /storage/.kodi/userdata/advancedsettings.xml
# 恢复开机画面
mount -o remount,rw /flash && rm -f /flash/oemsplash.png /flash/user-boot-logo-1080.bmp.gz && mount -o remount,ro /flash
```

## 七、常见问题

| 现象 | 原因 | 解决 |
|------|------|------|
| 皮肤没生效 | Kodi 运行中未重启 | reboot |
| 皮肤加载失败 | XML 错误 | 查看 `/storage/.kodi/temp/kodi.log` |
| dovi.ko 加载失败 | 内核版本不匹配 | 见第五节 |
| 开机画面没变 | boot logo 需重启 | reboot 后生效 |
| 图标缺失 | 素材路径问题 | 检查 skin.dunehd/media/ |
