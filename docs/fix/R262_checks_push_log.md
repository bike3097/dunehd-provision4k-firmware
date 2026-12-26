# R262 / beta107 门禁与推送记录

- 时间：2026-12-26
- 版本：`1.0.1R1beta107`（分支 `coreelec-21-cpm`）
- DuneRemote：v1.5.1（versionCode 30），分支 `duneremote-app`，tag `DuneRemote-v1.5.1`

## 门禁结果
| 检查 | 结果 |
|---|---|
| `scripts/smoke-test-dune` | 两轮：`PASS=366 FAIL=0 SKIP=113` |
| `scripts/lint.sh -v` | 两轮：`FAIL=0 SKIP=1`（aarch64 交叉 ASan 未安装 SKIP） |
| `kodi-133` 补丁零 fuzz 应用 | PASS（基线干净源码 `patch -p1 --fuzz=0 --batch --dry-run`） |
| `ess-hw-detect.sh` mock | PASS：4Pro mock（/dev/fb1+strip-blue）→ fip_display=not_present / led_indicator=present；fb name=fip-display → fip_display=present |
| DuneRemote 单元测试 | `:app:testDebugUnitTest --offline`：104 tests，BUILD SUCCESSFUL |
| DuneRemote release | `:app:assembleRelease --offline`：BUILD SUCCESSFUL；APK `DuneRemote/apk/DuneRemote-v1.5.1.apk` 2,402,000 字节；aapt2 `versionCode='30' versionName='1.5.1'`；apksigner v2 证书 SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`；APK SHA-256 `ad353741d8fc37b5376d0f55de7b8ff474809216ebeaace5434a33d0aad94763` |
| `tools/emby-r146/compile_check_all.sh` | 本机缺权威 Kodi 基线 tar，按设计返回 3 SKIP；WB 需执行 32 补丁编译检查 |

## 关键文件 SHA256
```text
41ad0143da1b4da5d4c19f1ebe58f41c45b1622a0bdf7e13e1b5e7650aaa9121  projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-133-r262-resume-button-visibility.patch
30aae0a50e3b87be2b818b9a6d5e196d5a41586c407d4ada826a114b6537c0be  packages/mediacenter/kodi-theme-bluray/files/1080p/DialogVideoInfo.xml
91b5b4ee273a783e262890af4e692446a9258aa21fe6be394647b425eebf9a09  packages/addons/script/dune-features/scripts/ess-hw-detect.sh
c7c61bbee91734fc315d86a5d68c467de11e175f1a30fd3e7d61f12f0e5c0c4e  packages/addons/script/dune-features/scripts/dune-selftest.sh
```

## 推送
- 固件仓库：`coreelec-21-cpm` 提交 `R262: 截图复查——续播按钮显隐/DuneRemote去重续播/硬件探测修正`
- DuneRemote：`762d0f585d release(duneremote): v1.5.1 历史播放去重、归类与续播落点修复`（tag `DuneRemote-v1.5.1`）
