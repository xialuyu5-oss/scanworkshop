# 不经过应用商店安装 ScanWorkshop（sideloading）

本文说明如何直接安装发布页中的安装包。ScanWorkshop 不要求 Google services、应用商店账户或联网激活。文档、照片和识别数据不会因为安装或运行而离开设备。

## 测试状态

截至本文撰写时（2026-12-05），这些安装包尚未由本项目实际构建，也没有在任何真实设备或系统上安装测试。下面的步骤是按各平台的通用安装行为整理的。首次真实构建后需要逐项复核。

| 安装物 | 已构建测试 | 已安装测试 |
| --- | --- | --- |
| Android APK | 否 | 否 |
| iOS unsigned IPA | 否 | 否 |
| Windows Inno Setup installer / portable zip | 否 | 否 |
| macOS DMG | 否 | 否 |
| Linux AppImage / deb | 否 | 否 |

## Android：APK

文件名形如：

- `ScanWorkshop-<ver>-android-arm64-v8a.apk`
- `ScanWorkshop-<ver>-android-armeabi-v7a.apk`
- `ScanWorkshop-<ver>-android-x86_64.apk`

选择合适的 ABI（application binary interface）：

- `arm64-v8a`：大多数近代 Android 手机和平板，优先选择。
- `armeabi-v7a`：较老的 32 位 ARM 设备。
- `x86_64`：x86 模拟器、部分平板或 PC 设备。

安装步骤：

1. 把 APK 下载或复制到设备。
2. 用文件管理器打开 APK。
3. 系统提示“安装未知应用”（install unknown apps）时，只允许当前用来打开 APK 的文件管理器或浏览器安装。不要把这项权限长期授予不需要的应用。
4. 确认应用名为 ScanWorkshop，然后安装。
5. 安装完成后可以撤回“安装未知应用”权限。

如果系统提示签名冲突，说明设备上已有一个用不同签名密钥安装的 ScanWorkshop。Android 不允许用签名不同的 APK 直接更新。先导出或备份文档，再卸载旧版本，然后安装新版本。使用临时密钥（throw-away key）构建的 APK 彼此之间也不能更新；只有使用同一个正式发布密钥签名的版本才能正常覆盖更新。

## iOS：unsigned IPA

文件名形如 `ScanWorkshop-<ver>-ios-unsigned.ipa`。这个 IPA 没有开发者签名，需要用 AltStore、SideStore 或 Sideloadly 这类 sideloading 工具，由用户自己的 Apple ID 签名后安装。

一般步骤：

1. 在电脑上安装 AltStore、SideStore 或 Sideloadly。
2. 用数据线连接 iPhone 或 iPad，并按工具提示信任电脑。
3. 在工具中选择 `ScanWorkshop-<ver>-ios-unsigned.ipa`。
4. 输入 Apple ID。工具会用这个账户生成临时签名并安装应用。
5. 首次打开前，如果系统要求信任开发者证书，在“设置 → 通用 → VPN与设备管理”中信任自己的 Apple ID 对应的描述文件。

限制由 Apple 的签名规则决定：

- 免费 Apple ID：应用签名 7 天后过期，需要连接电脑或通过 AltStore / SideStore 刷新；同一时间最多侧载 3 个应用。
- 付费 Apple Developer Program 账户：签名通常 1 年后过期。
- 企业证书（enterprise certificate）不能用于这种公开发布。它只允许在组织内部使用，也不适合作为 ScanWorkshop 的公开分发方式。

这种安装方式不需要越狱，也不修改系统。

## Windows：installer 和 portable zip

Windows 提供两种文件：

- `ScanWorkshop-<ver>-windows-x64-setup.exe`：Inno Setup 安装器。它安装到当前用户的 `AppData\Local\Programs\ScanWorkshop`，不需要管理员权限。
- `ScanWorkshop-<ver>-windows-x64-portable.zip`：便携版。解压后运行其中的 `scanworkshop.exe`。

当前安装器没有经过微软或第三方证书签名。首次运行时 SmartScreen 可能显示“Windows protected your PC”或“未识别的应用”。只有在确认文件来自 ScanWorkshop 的正式发布页后，才选择“More info”再选择“Run anyway”。如果来源不确定，不要运行。

安装器版本会创建开始菜单快捷方式。便携版不写开始菜单，适合放在用户有写权限的目录中运行。

## macOS：DMG

文件名形如 `ScanWorkshop-<ver>-macos.dmg`。它是 universal build，目标是同时支持 Apple silicon（arm64）和 Intel（x86_64）Mac。应用使用 ad-hoc signature，还没有 Apple Developer ID 签名和 notarisation。

安装步骤：

1. 打开 DMG。
2. 把 ScanWorkshop 拖到 `Applications` 文件夹。
3. 首次启动时在 Finder 中右键点击应用并选择“Open”，再在对话框中确认。不要直接双击后被第一次警告阻止就放弃。

如果仍然无法打开，并且已经确认 DMG 来自正式发布页，可以在 Terminal 中清除 quarantine 属性：

```sh
xattr -dr com.apple.quarantine /Applications/ScanWorkshop.app
```

如果实际应用目录名不是 `ScanWorkshop.app`，请按真实路径调整命令。`xattr` 命令会绕过 Gatekeeper 对这一个应用的隔离提示，只应用于确认来源的文件。

## Linux：AppImage 和 deb

### AppImage

文件名形如 `ScanWorkshop-<ver>-linux-x86_64.AppImage`。

```sh
chmod +x ScanWorkshop-<ver>-linux-x86_64.AppImage
./ScanWorkshop-<ver>-linux-x86_64.AppImage
```

AppImage 通常不需要管理员权限。当前打包使用需要系统 FUSE 接口的 AppImage runtime。如果出现 `Cannot mount AppImage` 或 `libfuse.so.2` 相关错误，在 Debian / Ubuntu 上安装 FUSE 兼容库后再运行：

```sh
# Ubuntu 22.04 及相近版本
sudo apt install libfuse2

# Ubuntu 24.04 及使用新包名的 Debian / Ubuntu
sudo apt install libfuse2t64
```

在不能或不想使用 FUSE 的系统上，也可以解包运行：

```sh
./ScanWorkshop-<ver>-linux-x86_64.AppImage --appimage-extract
./squashfs-root/AppRun
```

### deb

文件名形如 `scanworkshop_<ver>_amd64.deb`，适用于使用 glibc 的 x86-64 Debian / Ubuntu 系统。

```sh
sudo apt install ./scanworkshop_<ver>_amd64.deb
scanworkshop
```

`apt` 会同时安装 GTK 等运行库。也可以用 `sudo dpkg -i` 安装；如果依赖缺失，再运行 `sudo apt -f install`。卸载命令是：

```sh
sudo apt remove scanworkshop
```

deb 内包含 desktop file、图标和 AppStream metadata。安装后可以从桌面环境的应用列表启动 ScanWorkshop。
