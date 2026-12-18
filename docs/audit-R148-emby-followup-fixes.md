# R148 原生 Emby 后续审计修复（2026-12-18）

> 对象：`kodi-102-native-emby.patch`（R147，17 文件：9 新增 + 8 修改）。
> 三处缺陷均由主理人逐条读源码确认为真，本轮在同一 beta64（未发布）中修复，不新增版本号。
> 工作源码树：已应用 R146+R147 的 `kodi-clean`；基线：`kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1.tar.gz`。

## 一、三处缺陷

### 缺陷 1（P1 数据丢失）：SyncFavourites 在 master lock 下全量覆盖删除用户收藏

- **位置**：`xbmc/filesystem/Emby/EmbyLibrary.cpp:283` `SyncFavourites()`（修复前 283-313 行）。
- **触发条件**：用户开启 master lock，或当前 profile 对某媒体目录加锁；此时发生 Emby 同步
  （`CEmbyLibrary::Sync` 末尾 `SyncFavourites(favourites)`）或退出登录
  （`Purge()` → `SyncFavourites({})`）。
- **根因**：`CFavouritesService::GetAll()`（`FavouritesService.cpp:324-345`）在
  `IsMasterLockUnlocked(false)` 为假时只返回「媒体源未加锁」的收藏子集；而
  `SyncFavourites` 用这个子集构造 `updated`，再调用 `Save()`（`FavouritesService.cpp:194-206`）
  做 `m_favourites.Clear()` + `Copy(items)` + `Persist()` **全量覆盖** favourites.xml。
  被 `GetAll()` 过滤掉的用户收藏（包括加锁目录）因此被永久删除。`m_favourites` 是 private，
  `GetAll()` 是唯一公开读取接口且带过滤，故无法只靠原有 API 取得完整列表。
- **修复**：
  - `FavouritesService.h`：public 区新增 `void GetAllUnfiltered(CFileItemList& items) const;`。
  - `FavouritesService.cpp`：实现为持 `std::lock_guard lock(m_criticalSection)` 后
    `items.Clear(); items.Copy(m_favourites, true);`，不做任何 master-lock 过滤。
  - `EmbyLibrary.cpp`：`SyncFavourites` 改用 `GetAllUnfiltered()` 读取完整列表；
    随后原有的「跳过 `[Emby] ` 前缀条目、重建 Emby 条目」逻辑不变。
- **保证**：Emby 自有条目仍被完整替换/清空（退出登录时传空集），用户自建收藏无论是否加锁都不删除。

### 缺陷 2（P1 安全）：密码未点登录直接退出仍明文落盘

- **位置**：`system/settings/settings.xml:1696` 的 `emby.password`（type=string + edit + hidden），
  键名常量 `CSettings::SETTING_EMBY_PASSWORD`（`xbmc/settings/Settings.h:110`）。
- **触发条件**：在设置页密码框输入密码，不点「登录并同步」，直接返回（设置页
  `CGUIWindowSettingsCategory::OnBack()` → `Save()` → `m_settings->Save()`）。
- **根因**：编辑控件在输入时就把值写入内存 setting；
  `CSettingsValueXmlSerializer::SerializeSetting()`（`SettingsValueXmlSerializer.cpp:76-100`）
  只跳过 reference 和 action 类型，普通 string 会被序列化进 guisettings.xml。
  R147 只在点登录时（`MediaSettings.cpp:359-364`）清空密码，覆盖不到「输入后直接返回」路径。
- **修复**：
  - `SettingsValueXmlSerializer.cpp`：include `settings/Settings.h`，在 `SerializeSetting()`
    中增加 `if (setting->GetId() == CSettings::SETTING_EMBY_PASSWORD) return;`。
  - `SettingsValueFlatJsonSerializer.cpp`：同样 include 与判断（guisettings 走 XML，
    但同步覆盖 JSON 序列化器，避免遗漏）。
  - 保留 `CEmbyService::ClearStoredPassword()`（`EmbyService.cpp:117-133`），用于清除
    beta62/beta63 已落盘的存量明文（启动时调用）。
- **保证**：输入但不登录直接返回 → guisettings.xml 不含明文；点登录 → 密码仍从内存 setting
  读取换 token（序列化跳过不影响内存值），登录后照常清空；OTA 存量清密路径不变。

### 缺陷 3（P2 正确性）：分页重复检测在 push 之后，重复页仍入库两遍

- **位置**：`xbmc/filesystem/Emby/EmbyClient.cpp:554` `CEmbyClient::GetItems()`（修复前 570-616 行）。
- **触发条件**：服务端 / 反向代理忽略 `StartIndex` 重放同一页。
- **根因**：循环内先 `outItems.push_back(std::move(item))`（原 604 行），之后才判断
  `if (!firstId.empty() && firstId == lastFirstId) break;`（原 612 行）。重复页在 break 前
  已被整页 push，造成重复入库、进度/收藏计数翻倍。R147 的 `lastFirstId` 只防死循环。
- **修复**：把整页先解析到局部 `std::vector<EmbyItem> pageItems`，`firstId` 仍取本页第一个
  非空 `item.id`；在 push 任何条目之前先与 `lastFirstId` 比较，命中重复则整页丢弃并 break；
  未重复才逐项 `push_back` 到 `outItems` 并调用 `progress`。空页跳出、`pageCount < kPageSize`
  跳出逻辑保留。`firstId` 取代 `lastFirstId` 的时机仍在确认非重复之后。

## 二、改动文件

| 文件 | 缺陷 | 性质 |
|---|---|---|
| `xbmc/favourites/FavouritesService.h` | 1 | 修改（新增 public 方法声明） |
| `xbmc/favourites/FavouritesService.cpp` | 1 | 修改（新增方法实现） |
| `xbmc/filesystem/Emby/EmbyLibrary.cpp` | 1 | 修改（改用 GetAllUnfiltered） |
| `xbmc/settings/SettingsValueXmlSerializer.cpp` | 2 | 修改（跳过密码序列化） |
| `xbmc/settings/SettingsValueFlatJsonSerializer.cpp` | 2 | 修改（跳过密码序列化） |
| `xbmc/filesystem/Emby/EmbyClient.cpp` | 3 | 修改（重复检测前移） |

补丁由 17 文件增至 **21 文件**（原 17 + 上述 6 个改动中不属于原补丁的 4 个：
FavouritesService.h/.cpp、两个 serializer；EmbyLibrary.cpp 与 EmbyClient.cpp 原已在补丁中）。
任务预估的「最多 19 文件」按实际修复需要被超出，原因如上。

## 三、验证结果

1. **编译检查**：`tools/emby-r146/compile_check.py`，补丁 `+++ b/` 行自动推导受检文件，
   `--build-dir` 用绝对路径、`--kodi-src` 指向修复后工作树：
   **11/11 通过**（原 8 个 cpp + FavouritesService.cpp + 两个 serializer），0 失败。
   注：`--build-dir` 用相对路径会让 `build_kodi_src` 成为相对路径，与编译数据库里的绝对路径
   无法匹配而全部跳过（0/0）；须用绝对路径。头文件由引用它的 cpp 传递覆盖。
2. **补丁重新生成**：干净基线 tar 解压 → 应用 `kodi-101.50-builtin-fastvfs.patch`（10 文件）
   → 与修复后完整源码树做 `git diff --no-index --src-prefix= --dst-prefix=` → 新补丁 94277 bytes / 21 文件。
3. **零 fuzz 应用**：在**全新**干净基线上 `patch -p1 --fuzz=0` 依次应用 fastvfs（10 文件）与
   新 emby 补丁（21 文件），两次 exit=0；日志无 fuzz/rej/malformed/FAILED 标记，无 `.rej`/`.orig`；
   应用后整棵树与修复后工作树 `diff -rq` 完全一致（rc=0）。
4. **门禁**：`bash scripts/lint.sh -v` → **FAIL=0 SKIP=1**；
   `bash scripts/smoke-test-dune` → **PASS=365 FAIL=0 SKIP=30**，第 34 节补丁文本断言全通过
   （新补丁保留 `lastFirstId` 等全部断言 token，无需改动 smoke 断言）。
5. **版本 / 范围**：未递增版本号（仍 beta64）、未 git commit / 未推送；未触碰 dovi blob / dtb /
   8080 / FastVFS 逻辑；未修改 `tools/emby-r146/` 下的测试文件，仅使用 `compile_check.py`。

## 四、仍需真机验证（本机无法确证）

- 缺陷 1：真机开启 master lock / 对媒体目录加锁后，执行同步与退出登录，确认 favourites.xml 中
  用户自建收藏仍在、`[Emby] ` 条目按预期替换/清空。
- 缺陷 2：真机在设置页输入密码后不点登录直接返回，grep guisettings.xml 确认无明文；再走一次
  正常登录确认仍能换 token；OTA 从 beta63 升级确认 `ClearStoredPassword` 清掉存量明文。
- 缺陷 3：用忽略 `StartIndex` 的 mock/反代重放同一页，确认入库无重复、进度与收藏计数不翻倍。
- 完整交叉编译与镜像重编由主理人 / 构建机统一决策；本轮只做补丁级单文件编译检查。
