# CoreELEC 定制系统构建方案

> 从源码构建一套 **开箱即用** 的蓝光机系统：CoreELEC 21.3-Omega 基础 + DuneHD 皮肤 + 驱动集成 + 深度减肥。
> 编译环境：Linux x86_64（Ubuntu 22.04+），需要 ~50GB 磁盘、8GB+ 内存、良好网络。

## 一、构建流程总览

```
1. 拉取 CoreELEC 源码 (coreelec-21 分支)
2. 应用裁剪配置 (删除插件/服务)
3. 集成 skin.dunehd package
4. 集成 dovi.ko 等驱动
5. 替换默认皮肤为 DuneHD
6. 替换开机 logo
7. 配置 DTB (腾讯原厂 dt.img)
8. 编译镜像
9. 刷机
```

## 二、拉取源码

```bash
git clone --depth 1 -b coreelec-21 https://ghfast.top/https://github.com/CoreELEC/CoreELEC.git
cd CoreELEC
```

关键目录：
| 目录 | 作用 |
|------|------|
| `projects/Amlogic/` | 平台配置（options、image 定义）|
| `packages/` | 所有软件包（package.mk）|
| `distributions/` | 发行版配置 |
| `config/` | 全局配置 |
| `Makefile` | 构建入口 |

## 三、深度减肥配置

### 3.1 修改项目配置

创建 `projects/Amlogic/options`（若不存在），添加：

```bash
# 禁用不需要的功能
DISABLE_VULKAN="yes"
DISABLE_OPENCV="yes"
DISABLE_CEC="no"           # 保留 CEC（蓝光机需要 HDMI 控制）
```

### 3.2 移除 Kodi 内置插件

编辑 `packages/mediacenter/kodi/PKG-*.mk` 或在 `projects/Amlogic/kodi.mk` 中：

```bash
# 从 KODI_ADDON_DEPENDS 中移除：
#   screensaver.rsxs
#   visualization.fishbmc
#   weather.yahoo
#   service.xbmc.versioncheck
#   pvr.*  (全部 PVR 客户端)
#   game.* (游戏)
```

具体：创建 `projects/Amlogic/packages/kodi/kodi.mk`：
```bash
KODI_ADDITIONAL_DEPENDS=" "
# 只保留蓝牙/网络/文件系统，去掉流媒体与游戏
```

### 3.3 应用减肥补丁

```bash
cp build-custom/patches/*.patch CoreELEC/
cd CoreELEC && patch -p1 < 01-slim-addons.patch
```

## 四、集成 DuneHD 皮肤

```bash
# 1. 复制 package 到源码树
cp -r build-custom/packages/skin.dunehd \
      CoreELEC/packages/mediacenter/kodi-binary-addons/

# 2. 把皮肤加入 Kodi 依赖（使其编译进镜像）
# 编辑 packages/mediacenter/kodi/package.mk:
#   PKG_DEPENDS_TARGET="$PKG_DEPENDS_TARGET skin.dunehd"
```

## 五、修改默认皮肤

创建补丁 `build-custom/patches/02-default-skin.patch`（见文件），修改 Kodi 默认 skin 设置：
- `guisettings.xml` 默认 `<setting id="lookandfeel.skin">skin.dunehd</setting>`

或在 `projects/Amlogic/image/bootloader/` 里预置 `/storage/.kodi/userdata/guisettings.xml`。

## 六、集成驱动 (dovi.ko 等)

```bash
# 创建驱动 package
mkdir -p CoreELEC/packages/driver/aurora-drivers/files/lib/firmware
cp extra/dovi.ko CoreELEC/packages/driver/aurora-drivers/files/lib/modules/
cp extra/dovi_fw.bin CoreELEC/packages/driver/aurora-drivers/files/lib/firmware/
# 其余 amvdec_*.ko / dhdpci.ko 按需
```

`packages/driver/aurora-drivers/package.mk`（见 build-custom/packages 模板）：
```bash
makeinstall_target() {
  mkdir -p $INSTALL/lib/modules
  cp -a $PKG_DIR/files/lib/modules/* $INSTALL/lib/modules/
  mkdir -p $INSTALL/lib/firmware
  cp -a $PKG_DIR/files/lib/firmware/* $INSTALL/lib/firmware/
}
```

> **注意**：`dovi.ko`  vermagic 为 `5.4.61-android11`，CoreELEC 21.3 内核版本需在编译后核对（`uname -r`）。若不一致，需要在 CoreELEC 内核树中重新编译 dovi 模块，或从 CoreELEC DV 专题获取对应版本。

## 七、替换开机 logo

```bash
# CoreELEC 开机 logo 位于项目 bootloader
cp boot_assets/boot-logo-1080.bmp.gz \
   CoreELEC/projects/Amlogic/bootloader/boot-logo-1080.bmp.gz
# oemsplash
cp boot_assets/oemsplash.png \
   CoreELEC/projects/Amlogic/bootloader/oemsplash.png
```

## 八、配置 DTB（关键）

项目已确认：腾讯极光4 Pro 与 Dune 同 ohm 平台，**必须用腾讯原厂 dt.img**（PCIe WiFi + 内置 PHY 已配好）。

```bash
# 把原厂 dt.img 放入镜像根目录，重命名为 dtb.img
cp backup/dune_firmware/partitions/dt.img \
   CoreELEC/projects/Amlogic/images/dtb.img
# 或从项目已有 firmware 提取：
# cp firmware/partitions/dt.img ...
```

> 用户从 U 盘启动时，也可直接把 `dtb.img` 放到 U 盘根目录覆盖（最简单，无需重编译）。

## 九、编译

```bash
cd CoreELEC

# 编译 Amlogic-ne 通用镜像（S905X4）
PROJECT=Amlogic DEVICE=Generic ARCH=aarch64 \
  make image

# 产物:
#   target/CoreELEC-Amlogic-ne.aarch64-21.3-Omega-Generic.img.gz
```

首次编译会下载大量源码，耗时 1-3 小时。增量编译较快。

## 十、刷机

1. 用 balenaEtcher/Rufus 把 img.gz 写入 U 盘/TF 卡
2. 把 `dtb.img`（腾讯原厂）放到启动盘根目录
3. 盒子插 U 盘，按住复位键通电，从 U 盘启动
4. 可选：`ceemmc` 写入 eMMC（双系统或单系统）

## 十一、补丁文件说明

| 文件 | 用途 |
|------|------|
| `01-slim-addons.patch` | 移除流媒体/游戏/天气/PVR 插件 |
| `02-default-skin.patch` | 默认皮肤改为 DuneHD |
| `03-boot-logo.patch` | 替换为 Dune 开机画面 |

## 十二、风险与回退

- **内核模块版本**：dovi.ko 可能与 CoreELEC 内核不匹配，是最主要风险
- **DTB**：务必用腾讯原厂 dt.img，否则 WiFi 起不来
- **回退**：保留原厂 CoreELEC 镜像，随时可重刷
