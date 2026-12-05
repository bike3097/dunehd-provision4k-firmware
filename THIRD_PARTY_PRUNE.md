# Phase F — 第三方依赖库源码裁剪（极简蓝光机 / 腾讯极光4 Pro）

> 日期：2026-12-05
> 基线：`CoreELEC-cpm/`（cpm-code/CoreELEC，NG 4.9 内核）
> 目标：**删除构建链用不上的第三方依赖库源码**（延续驱动裁剪 Phase E 的范式）
> 方法：系统化定位（先取证后删除）+ 编程专家（可回滚、改配置一致性、最小完整）

---

## 1. 取证：什么叫"用不上"（黄金标准）

CoreELEC 用 `scripts/genbuildplan.py` 从触发包 `image` 递归展开 `PKG_DEPENDS_*` 生成真实构建闭包；**未被任何包引用的 package.mk 会被自动裁掉**（源码第 265-291 行 `isWanted()` 逻辑）。

由于构建系统禁止 root，且品牌名 `DUNE HD` 含空格会破坏 BUILD 目录名，我在**隔离副本**（`audit/closure*`，排除 .git）里临时去掉 root 检查、把 `DISTRONAME` 改为无空格值（仅影响目录名，不影响依赖）后运行：

| 指标 | 数值 |
|------|------|
| 仓库 package.mk 总数 | 1080 |
| `image` 构建闭包（真实会编译） | **303** |
| 闭包外（未被引用） | **777** |

> 这 777 个是上游 CoreELEC 为其他平台/可选功能保留的"配方"，与本蓝光机镜像构建无关。

---

## 2. 系统化定位：从 777 收敛到 176（三层过滤，避免误删）

"不在闭包"≠"可删"。做了三层取证，逐层剔除不可删项：

**第 1 层 — 目录分档**：未用包集中在 emulation(79)、x11(35)、graphics(30)、multimedia(18)、audio(17)、tools(17)、wayland(11) 七类；addons/mediacenter 类的未用包按用户确认**不删除**（见第 5 节）。

**第 2 层 — 闭包内引用扫描**：扫描所有 `PKG_DEPENDS_*` / `get_pkg_version` / `get_pkg_directory` / `SOURCES/<name>` 引用，找出被闭包内包引用的 28 个包（如 `libXinerama`←jre-libXinerama、`libXtst`←jre.zulu、`spirv-tools`←mesa:host、`libdvdnav`←kodi、`pipewire`←image），**全部剔除保留**。这些多为条件依赖（`[ "$SW" = yes ] && PKG_DEPENDS+=`），即便当前开关关闭，为防用户改开关后断裂，保守保留。

**第 3 层 — 删后死引用回扫**：首轮删 179 个后重跑 genbuildplan 发现 `installer` → `grub`/`newt`/`syslinux` 死引用（`installer` 被 image 条件引用而保留，其依赖不能删）→ 恢复这 3 个。最终删除 **176** 个。

> 关键教训：genbuildplan 对 `PKG_DEPENDS_UNPACK` 和条件依赖的处理有盲区，必须"删后精确复扫"（与 Phase E 误删 kernel-firmware 的教训一致）。

---

## 3. 删除清单（176 个，7 类）

| 类别 | 删除数 | 代表包 | 理由 |
|------|--------|--------|------|
| emulation | 79 | libretro-* 全系、cyclone68000、rcheevos | 游戏模拟器，蓝光机零关系 |
| x11 | 28 | libX*、xorg-server、xkbcomp、font-* | `DISPLAYSERVER=no`，X11 永不启用 |
| graphics | 22 | mesa 变体、libmali、nvidia-*、glm、glew | Amlogic 用私有 opengl-meson，不用 mesa/NVIDIA |
| tools | 13 | amlogic-boot-fip、atf、rkbin、flashrom、crust | 其他平台 bootloader/烧录工具 |
| multimedia | 10 | aom、bento4、intel-vaapi-driver、rtmpdump | 未启用的编码/VAAPI/流媒体库 |
| audio | 14 | lame、fdk-aac、fluidsynth、pipewire 相关 | 未启用的音频编码/服务 |
| wayland | 10 | weston、wlroots、seatd、waylandpp | `DISPLAYSERVER=no`，Wayland 永不启用 |

完整逐包清单：`backup/deps-prune-manifest.txt`（176 行，cat/name/path 三列）。

---

## 4. 执行与回滚

```sh
bash scripts/prune-deps.sh --dry-run    # 只看
bash scripts/prune-deps.sh --apply      # 备份后删除（已执行）
bash scripts/prune-deps.sh --restore    # 从备份还原
```

- 备份：`backup/deps-prune-backup/`（2.4M，176 个包，与 manifest 严格一一对应）
- git 双保险：`CoreELEC-cpm/` 是 git 仓库，可 `git checkout -- <path>`
- 脚本必须用 **bash** 运行（`IFS=$'\t'` 是 bash 语法，dash 不支持）

---

## 5. 未删除的两类（用户询问建议）

按用户确认，以下两类**本次不删**，给出建议：

| 类 | 规模 | 建议 | 理由 |
|----|------|------|------|
| `kodi-binary-addons` | 158 包 / 1.3M | **可删，但收益极小** | 二进制插件源码，通过 `create_addon` 独立构建发布到在线仓库；不进固件镜像。删后无法本地编译这些插件，但在线仓库 `ADDON_SERVER_URL` 仍可下载已编译版 |
| `addons/`（addon-depends/service/script…） | 307 包 / 14M | **建议保留** | 其中 `jre-depends`/`chrome-depends` 是 JRE(BD-J) 与依赖链的源包（如 jre-libXinerama 通过 `PKG_DEPENDS_UNPACK` 引用 libXinerama）；删 addon-depends 会断 BD-J 菜单。且这些是 Kodi 在线插件的本地依赖源码，体积仅 14M |

> 结论：kodi-binary-addons 若追求极致精简可删（1.3M）；addons/ 建议保留（BD-J 命脉 + 在线插件依赖）。用户若要删 kodi-binary-addons，可单独授权后按同一范式处理。

---

## 6. 验证结果（全绿）

| 验证项 | 结果 |
|--------|------|
| **构建闭包一致性（黄金标准）** | 删除前 303 包 → 删除后 **303 包**，零丢失零新增；构建步骤 357 步不变 |
| genbuildplan 无新增死引用 | ✅（剩余死引用全是 Phase E 驱动裁剪的历史遗留，与本次无关）|
| 关键保留包存在（opentee/brcmfmac/kodi/JRE/皮肤/驱动虚拟包）| ✅ 6/6 |
| 设备守卫 | ✅ 9/9 |
| VS10 引擎 | ✅ 9/9 |
| 皮肤焦点门禁三树 | ✅ 3/3 |
| 三树一致性 | ✅ 零差异 |
| 删除脚本语法 | ✅ bash -n |
| manifest ↔ 备份一一对应 | ✅ 176=176 |

> 验证注意：闭包对比必须在条件完全一致的两个隔离副本上做。曾因一个副本的 options 被验证脚本污染成空文件，导致误报 openvfd 死引用——重建干净副本后确认生产仓库 options 完整（214 行）。

---

## 7. 仍待实机

- 完整固件编译（沙箱受 root 限制 + 工具链下载，未跑）：确认 176 包删除后 release 镜像正常产出
- 若实机发现 Kodi 在线安装某插件报缺依赖，从 `backup/deps-prune-backup/` 定向 restore 对应包即可

## 8. 未解决的历史遗留（不在本次授权范围）

`packages/virtual/linux-drivers/package.mk` 的 `ADDITIONAL_DRIVERS` 默认值（distributions 层）仍列有 openvfd-driver/RTL8812AU 等 13 个 Phase E 已删驱动包，产生死引用警告。当前 Amlogic-ng 设备 options 已覆盖为 `gpu-aml media_modules-aml`（正常构建不受影响），但发行版默认配置存在不一致。建议后续单独清理，本次不动。
