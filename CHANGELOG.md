Dune HD Pro Vision 4K 固件更新日志

版本号：260724_0207_r24（内部修订 R19）
更新时间：2026-12-08
平台：Amlogic S905X4-J（sc2）· 内核 4.9.269 · CoreELEC 21.3 Omega / Kodi 21.3

本固件对标 Dune HD Pro Vision 4K 官方机型（官网固件代号 tv184a，S905X4-J，同一平台）。
版本号沿用官方最新稳定版 260724_0207_r24，官方更新日志见 dune-hd.com/firmware/provision4k。
下面按功能记录本固件有什么、补了什么、加了什么、改了什么。


【一、有哪些功能】

杜比视界开箱即用。内置从 4Pro 原厂固件提取的 dovi5 blob，开机自动校验并补齐成 dovi5.ko 加载，不用再自己找 5 内核的 dovi.ko。用户把自己的 dovi5.ko 放进 /storage/.config、/flash 或 /storage 时优先用自带的。

VS10 画质引擎。按片源和电视能力在 SDR、DV、HDR10+ 之间选输出路径，设置里能选 DV 调校档位。

音频源码透传全开。AC3、E-AC3、DTS、DTS-HD MA、TrueHD 都能直通，HDMI 和光纤 SPDIF 都能出。正版蓝光的 DTS-HD MA、TrueHD 不再被降级成 PCM。

正版蓝光播放。libbluray + libaacs + libbdplus 整条链路打通，内置 63.7MB、190846 条的 KEYDB.cfg，BD-J、HDMV、MVC、3D 都能读。

NAS 海报墙。走 SMB/NFS 读片，海报墙索引和预告片关联都在。

官方设置插件。用 CoreELEC 21.3 自带的 service.coreelec.settings，网络、服务、系统、更新、备份恢复、恢复出厂都走官方设置。界面品牌显示 DuneHD，关于页写的是 Dune HD Pro Vision 4K 型号和版本号，入口叫「关于」。

8080 远程控制通道。Kodi webserver 开在 8080，免密，监听所有网卡，只给 JSON-RPC，留给遥控器 App 用。

默认开 SSH。开机画面用原厂黑底 DUNE HD + LOADING，24bit 位深，不会花屏。

驱动底座对齐原厂。WiFi 用博通 AP6275P 的 brcmfmac，蓝牙 BCM4362A2，有线走 Amlogic 片上百兆 PHY；TCA6507 三通道灯条保留源码编译，1080p 全套窗口都有。

两种交付包。tar 升级包走 OTA/Recovery 升级，img.gz 固件包走整盘烧录，每次编译两个一起出。


【二、完善了哪些功能】

DV patcher 修掉四个实质问题。modinfo 槽位重排，depends=dv_compat_shim 写得下了；模块名改名计入 NUL 填充，dovi 改 dovi5 才真正生效；符号重命名按 symtab 的 st_name 精确处理，不再误伤同名符号；多处同名符号按引用消歧。产物 vermagic 4.9.269、name dovi5，符号由 shim 和 vmlinux 全部解析。

VS10 引擎首选路径从 aml_media 换成 amdolby_vision，补了 src_format、tmin、force_priority 探测，修掉非数字参与位运算的问题。

4Pro 硬件能力重新对齐。内核源码定硬件底座，Dune APK 定交互逻辑，只移植两层交集的部分。确认 4Pro 没有 Realtek VXP，也没有 ESS DAC，把这两个入口移除，FIP 改成 USB 外接 VFD，VS10 节点路径对齐实锤的 amdolby_vision。

上游 X10.6 补丁全量吸收。34 个提交、78 个文件合入，蓝光核心占七成：libbluray 29 个补丁覆盖 BD-J、HDMV、MVC、PiP、3D；ffmpeg 4 个补丁覆盖 DV 增强层、CAVS、AVS+。另含 BD-J 内置 JRE、VS10 元数据、蓝牙 HoG 冷启动重连、Python GIL 修复。

音频透传加了存量升级迁移。老用户 /storage 里旧的 ALSA 设备名格式会在启动时按 id 自动纠正，透传项缺的自动补，幂等，不动用户的其它设置。

DTS 设备树对齐 4Pro 原厂。cvbsout、amhdmitx 删掉多余的 clock-names，locker 设为 disabled，消除开机时误导性的 clock 报错；内核 vad_power 对 sc2 缺失的 switch_clk81 做容错，不再刷 error。以太网对齐原厂不改。

品牌和界面去标识。DISTRONAME 统一成 DuneHD，SKIN_DEFAULT 改成 dunehd，CoreELEC 和 forbxy 标识去掉；静态网页管理、游戏控制器、在线仓库入口、官方皮肤移除，metadata 海报墙和 inputstream 注入保留。设置页按蓝光机核心项重排，主导航和播放页 OSD 只留常用项，风格对齐原厂，结构做了简化。


【三、新增了哪些功能】

HDR10+ 优先级（R13）。HDR10+ 电视播放同时带 HDR10+ 和 DV 的片源时，保持原生 HDR10+ 直通，不走 DV 转换，对齐官方 r22 240930 那条修复。

aucpu 固件（R12）。aucpu_fw.bin 从用户自有 4Pro 原厂安卓固件的 vendor.img 里提取，16600 字节，打包进镜像，解决开机加载失败 -2。

新版 dovi5.ko（R12）。内置 5.15.170-android14 blob，用项目里的 patcher 转成 vermagic 4.9.269、depends dv_compat_shim、name dovi5，运行时自动识别已 patch 状态直接复制。

设备树源码化（R11）。原厂 DTB 反编译成可维护的 dts 纳入版本管理，给 tdmc/i2s2hdmi 补上 tdm_pins，消除 aml_tdm_get_pins 报错；DTB 真正打进镜像 FAT 分区，u-boot 优先加载适配版本，不再靠 eMMC 里的原厂 DTB。

开机自愈三件套（R10）。boot-trace 记启动轨迹，skin-selfheal 清旧皮肤残留，webserver-selfheal 在 Kodi 启动前校正 8080 设置。


【四、优化了哪些功能】

默认皮肤换成 Estuary MOD V2 Omega（R10）。自研 skin.dunehd 多轮调试后进不了桌面、缺文字、点击失效，按用户要求下线，换用现成稳定的皮肤，保证能进主页。

音频声道默认设成 2.0。规避 surround71 下 PCM fd 竞态导致的 snd_pcm_writei -77 报错。

启动日志降噪（R14）。DTS 源码严格对齐原厂，删除无 clocks 配套的 clock-names；内核侧把可选 clock 获取失败的 dev_err 降为 dev_dbg 并加 NULL 保护。启动日志里的 could not get clock、Can't get switch_clk81 不再出现。ethernet 的 no reset control 是 info 级、原厂同样存在，按原厂不动。

依赖下载镜像化。gettext、libiconv 走清华 TUNA，cmake 走 ghfast.top 代理 GitHub release，SHA256 与原版一致，解决境外源慢和中断。

双包交付流程固化（R15）。新增 scripts/build-dune-dual 封装 release + mkimage + 双包校验，每次编译必须同时产出 tar 升级包和 img.gz 固件包，任一包缺失或校验失败就中止交付，杜绝只传 img.gz 漏传 tar。

工具代码安全加固（R15）。wait-time-sync、full_manifest 补上严格 C11 下的声明和显式比较，cppcheck 零 error/warning，ASan/UBSan 全通过。

设置回归官方插件（R17）。移除自研 dune-settings 设置插件，改回 CoreELEC 21.3 自带的官方设置插件。网络、服务、系统、更新、备份恢复、恢复出厂全部由官方插件提供，跟 Kodi 21.3 保持一致，出问题也能按官方方式排查。

界面品牌统一（R17）。界面上写死的 CoreELEC 字样改成 DuneHD，主菜单和设置页原来的 CoreELEC 入口改名「关于」。关于页显示 Dune HD Pro Vision 4K 型号和版本号，介绍文字与支持链接换成 Dune HD，插件名称、提供者标识也统一成 DuneHD。

界面图标换成原厂 Dune HD logo（R18）。皮肤贴图包里的 CoreELEC 红色 C 图标全部换成从解包蓝光机固件提取的原厂 Dune HD logo，关于页、侧边栏、设置页、开机向导、菜单品牌图标都统一。贴图包解包后按原尺寸替换再重新打包，其余贴图不变。

画质与设备功能脚本补回（R18）。DV 调校、VS10 转换、VXP 与 AI PQ 画质档位、ESS 音频与前面板探测、设备指纹采集、设备绑定软门禁，作为系统工具装到 /usr/lib/coreelec，保留 R17 的官方设置界面不变。设备门禁只记录状态不锁机。

启动盘卷标改成 DuneHD（R19）。接电脑时启动分区不再显示 COREELEC，改为 Dune HD 品牌。卷标写入 DuneHD，引导侧按 FAT 规范用全大写 DUNEHD 匹配，写入端与引导端同步修改，开机照常进桌面。HDMI CEC 名称和 u-boot 启动标签一并改成 DuneHD。分区结构和已有数据不变，从 R18 升级保留设置。

插件精简与版本对齐（R16）。移除用不到的屏保、天气图标、音频编码插件，metadata 海报墙和 inputstream 注入保留。inputstream.adaptive 升到 21.5.24、inputstream.ffmpegdirect 对齐到 21.3.8，跟 Kodi 21.3 Omega 匹配。

恢复官方在线插件库（R22）。R16 精简时把 Kodi 官方仓库和 CoreELEC 仓库一起删了，导致「插件→安装插件」没有在线源，装插件只能本地塞 zip、坏了没法从线上恢复。R22 把两个官方仓库加回来：Kodi 官方 Omega 全集走官方镜像，CoreELEC 仓库走 CoreELEC 维护的 Omega 镜像，两个源都实测可用。用的都是官方原版仓库数据和图标，没有自研替代，开机就能在线装插件。CoreELEC 仓库原来的 device 路径已经失效，改成现行的 omega 路径。其他精简项照旧不动。

修复「关于」点击无反应、默认英文与汉化（R23）。真机 kodi.log 显示 Skin Shortcuts 的 includes 文件打不开，主菜单 shortcut 全部失效——「关于」正是主菜单里的一项，onclick 没绑定所以点了没反应。根因是 R21 为绕开只读分区把这个文件改成指向用户数据区的符号链接，新刷机时目标文件不存在就成了断链。R23 在构建期按主菜单定义生成一份完整有效的初始菜单文件，开机前补到用户数据区，符号链接从第一帧就不断链，之后由 Kodi 插件自动接管刷新。默认语言改为简体中文，只在没手动选过语言时生效，不覆盖用户选择。「关于」和「LibreELEC」两项原来写死文本，改成语言 ID，跟随系统语言显示中文或英文。设置插件本身、WiFi、音频透传、在线插件库这些都验证正常，没有动。

根治默认英文与 VS10 设置界面消失（R24）。刷 R23 后真机仍是英文、「关于」仍是写死的中文、VS10 引擎设置界面整个不见了。继续查 kodi.log 发现一条此前被忽略的报错：设置文件里缺 `<resolutions>`，加载失败后 Kodi 把所有配置重置成了出厂默认。这才是统一根因——默认英文、8080 关闭、音频透传关闭、VS10 界面消失，全是这一次重置的连锁反应。Kodi 21 加载设置文件时会检查五个子模块，缺了显示和视图两个节点就直接判整个文件无效。我们预置的设置文件恰好两个都缺。R24 把这两个节点补齐，新刷机和存量升级都补，设置级别也归位，DV/VS10 的高级设置项重新可见。语言值也纠正为 Kodi 21 要的语言插件 ID，之前写的 zh_CN 格式它不认。「关于」写死的中文还剩设置面板里一处，一并改成语言编号。「关于」首次点击无反应则来自设置插件自身：向导没完成时它拼语言文件路径用错了目录名，抛错又被吞掉，窗口打不开；R24 给它加了兜底，本地化出错也不会拦住窗口。DV 驱动本身正常——内核模块已加载，dovi5 blob 默认关闭是当初为避免内核崩溃有意设的，没动。WiFi、在线插件库、音频透传、品牌视觉全部保留。

界面字体换成开源字体（R60）。皮肤原来内的 Arial Unicode MS 是 Monotype 商业授权字体，中文显示全靠它；歌词特效另用到两款仅个人免费或商业授权的字体。为彻底规避字体授权风险，中文主字体换成思源黑体 SC（Noto Sans CJK SC，SIL 开源字体许可），常用汉字、标点全部覆盖，中英文显示和字体风格保持不变；两款受限歌词字体换成皮肤里已有的开源字体，歌词特效照常显示。系统不再附带任何商业或授权受限字体。


【历史沿革（beta1 / R25–R59）】

版本号换到 1.0.1R1 线（beta1）。对外版本、镜像名、系统信息统一用 1.0.1R1betaN，原厂对标号 260724_0207_r24 留档不显示；版本号只在 options 一处写，稳定版去掉 betaN 即全链路同步。

海报墙片源格式角标（beta1）。海报右上角按媒体库 HDR 信息贴 DOLBY VISION / HDR / HLG / SDR 标，海报墙、信息墙、Flix、马赛克视图都贴，文件夹与剧集封面不贴。

蓝光 DV 增强层修复，同步上游 X10.7（beta1）。给 libbluray 补播放列表丢失的杜比视界增强层注册——原盘主片段带 FEL 但播放列表没登记或把 PID 写错时，从片段信息确认真实 EL 补登记。

SACD 镜像播放（R33）。预装 Kodi 官方 audiodecoder.sacd 插件（本机 aarch64 源码编译），支持 .iso/.sacd、DSF/DFF、FLAC 24bit；S905X4 无原生 DSD/DoP 输出，解码为 PCM 走 HDMI/光纤。

普通片源花屏（R30）与进桌面皮肤花屏（R31）。前者是驱动把 SDR/HDR10/HLG 也交给 DV 引擎，清掉对应位让普通片源按原格式直通；后者是 DV core 被开机配置置全局常开连桌面 GUI 都过引擎，开机写 enable=N + FOLLOW_SOURCE 让 DV core 脱离桌面，放片源时再放行。

自加功能菜单入口（R32）。新增 script.dune-control 插件，在 Kodi「插件/程序」下分类收口画质档位、AI PQ、设备指纹、硬件探测，跟随系统语言中英文切换。

皮肤简体中文补齐（R31）。中文包与英文版对齐，缺 0 空 0；另留独立汉化补丁与一键恢复脚本（patches/apply-zh-cn.sh）。

R25–R59 其余逐版修复记录见 docs/fix/ 对应报告，对外逐版亮点见 docs/INDEX.md 索引；本文件只保留里程碑，避免多份日志互相打架。


【已知限制】

静态网页管理界面、游戏控制器、官方皮肤未安装，属于功能裁剪，不是缺陷。（在线插件仓库已于 R22 恢复，不再属于此列。）

GPU、DRM、安卓应用层、R3/R4 遥控 OTA、8K/AI SR 等属于 Dune 闭源生态或不同平台，没有硬套。

部分条目（DV insmod 后的 dmesg、8080 端到端、BD-J/MVC/3D 实际播放）沙箱里验证不了，需要实机确认。
