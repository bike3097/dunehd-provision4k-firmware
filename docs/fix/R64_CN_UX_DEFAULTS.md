# R64 国内操作习惯默认值适配

一句话结论：**把"按国内用户直觉是反的"三个默认值改掉（12 小时制、每按一下都响、A 区蓝光盘），
遥控重复延迟调到国内教程标配，且对老用户做一次性迁移、事后不覆盖用户选择。**

## 1. 为什么要改

用户反馈"项目操作不符合国内用户操作，反操作"。逐条比对实机 `guisettings.xml`
（`dune-logs-20261213_212344/guisettings.xml`）与国内社区通行口径后，确认根因不是功能缺失，
而是 **CoreELEC 上游的默认值 + zh_cn 语言包默认值本来就是给欧美/港台用户的**：

| # | 实机现状 | 国内习惯 | 判定 |
|---|---|---|---|
| 1 | `locale.country="Beijing (12h)"`、`locale.use24hourclock="regional"` | 24 小时制 | 时间显示反直觉 |
| 2 | `audiooutput.guisoundmode="1"`、`guisoundvolume="100"` | 按键音关闭 | 每按一下都响，晚上尤其吵 |
| 3 | `bluray.playerregion="1"`（A 区：美洲/日韩港台） | 国行碟 = C 区 | 插国行正版碟被区码拒 |
| 4 | 遥控重复延迟未调 | `-D 200 -P 100` | 长按方向键"卡住"，要按两下才动 |

## 2. 依据

- **24 小时制**：`locale.country` 的 `(12h)` 后缀来自 `resource.language.zh_cn` 语言包，不是用户选的。
  Kodi 里 `locale.use24hourclock` 优先级高于 `locale.country` 串，写 `true` 即可覆盖，不必动语言包。
- **按键音**：Kodi `audiooutput.guisoundmode` 取值 0=Never / 1=Always，上游默认 1。
  国内装机教程的"音效提示关掉"即此项。
- **蓝光区码**：Kodi `bluray.playerregion` 1=A 2=B 3=C。A 区不含中国大陆，国行碟为 C 区；
  全区碟不受影响，用户若以海外 A 区正版碟为主可在界面改回。
- **遥控延迟**：`ir-ctl -t 50000`、`ir-keytable -D 200 -P 100` 是国内 CoreELEC 教程的标准动作
  （见 nobug.cc TX3 双系统一文、恩山/什么值得买同类教程）。

## 3. 改了什么

1. `CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml`
   —— 新增 `locale.use24hourclock=true`、`audiooutput.guisoundmode=0`、
   `audiooutput.guisoundvolume=0`、`bluray.playerregion=3`。**只影响全新 /storage**。
2. `CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/cn-defaults-heal.py`
   —— 存量一次性迁移，开机前由 `skin-selfheal.sh` 调用，改完落标记
   `/storage/.config/.cn-defaults-r64-applied`，此后永不覆盖（与 `webserver-selfheal.py`
   的"每次开机强制收敛"刻意区分：那是安全项，这是偏好项）。
3. `scripts/autostart.sh` —— 新增第 4 节，`ir-keytable -D 200 -P 100`；无 rc 设备或无
   `ir-keytable` 时静默跳过。

## 4. 为什么这次没动

- **遥控确认/返回键映射**：必须用设备上的 `ir-keytable -p NEC -t` 抓真实 scancode 才能写
  `rc_keymaps`，凭空改会把用户现有遥控键位打乱。等实机抓码后再单独出一版。
- **缓存默认档**（`filecache.buffermode=3` / `readfactor=400` / `memorysize=256`）：
  与"起播速度 / VFS 双排队"是同一议题，用户尚未回填关缓存后的首帧实测，先不动默认值，
  避免把未验证的猜测写进固件。
- **菜单层级 / 设置入口**：属皮肤交互，已有 `patch-settings-entry.py` 一类脚本在管，与本项无关。

## 5. 怎么验

```sh
# 1) 看迁移标记与备份
ls -l /storage/.config/.cn-defaults-r64-applied
ls -l /storage/.kodi/userdata/guisettings.xml.cn-defaults-heal.bak

# 2) 看生效值
grep -nE "use24hourclock|guisoundmode|playerregion" /storage/.kodi/userdata/guisettings.xml

# 3) 看开机日志
grep -n "cn-defaults-heal" /storage/.kodi/temp/skin-selfheal.log

# 4) 遥控手感的当前参数
ir-keytable -D 200 -P 100   # 打印/设置重复延迟与周期
```

预期：`...onclock>true`、`guisoundmode>0`、`playerregion>3`；Kodi 右上角时间变 24 小时制；
按方向键不再"滴"一声；长按方向键连续滚动顺滑。

## 6. 怎么回退

- 单机回退：删掉 `/storage/.config/.cn-defaults-r64-applied` 后把对应值在 Kodi 界面改回去即可
  （改完不删标记也行，标记在就不会再被脚本覆盖）。
- 版本级回退：`git revert <本提交>`，或把 `skin-selfheal.sh` 里 `cn-defaults-heal.py` 调用块删掉。
