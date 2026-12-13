# 扫描工坊（ScanWorkshop）

<a id="english" href="README.en.md">English</a> · **简体中文** · [日本語](README.ja.md) · **[作品集](https://crazysop.github.io/projects/scanworkshop/?lang=zh-CN)**

<a href="https://crazysop.github.io/projects/scanworkshop/?lang=zh-CN"><img align="right" src=".github/rootseeker.png" width="80" alt="扫描工坊"></a>

`非商业授权源码` · Rust · Flutter · PP-OCRv5

**拍下纸质文件，校正透视，在导出的 PDF 中直接搜索文字。**

构建前须下载 OCR 模型，识别在设备端完成。商业使用需另行授权。

> v0.1.0 及以前导出的文件可能保留已裁掉的图像或隐藏文字。请勿用裁剪代替脱敏。

[导出风险公告](docs/security/advisory-2026-001-crop-text-layer.md) · [模型准备](app/assets/models/ppocrv5/README.md)

ScanWorkshop（扫描工坊）是一款本地优先（local-first）的文档扫描工具。支持在 iOS、Android 手机和平板上拍摄扫描，并在 Windows、macOS、Linux 桌面上整理、编辑和导出。图像处理与文字识别均在设备本地完成，无需账号，无广告，无导出水印，也不会自动上传文档。

> **源码可见声明**：本仓库以 [PolyForm Noncommercial 1.0.0](LICENSE) 许可证公开源代码，**不是 OSI 意义上的开源软件**；个人与非商业使用免费，商业使用（含企业内部业务使用）需另行授权。详见 [COMMERCIAL.md](COMMERCIAL.md)。

## 界面设计

以下图片取自项目界面设计稿，展示手机文档库、拍摄、预览和桌面编辑布局，并非实际运行截图。

<p>
  <img src="docs/design/screens/phone-library.png" width="240" alt="手机文档库设计稿">
  <img src="docs/design/screens/phone-capture.png" width="240" alt="手机拍摄设计稿">
  <img src="docs/design/screens/phone-review.png" width="240" alt="手机预览与滤镜设计稿">
</p>

![桌面文档编辑设计稿](docs/design/screens/desktop-editor.png)

## 公开版功能清单（v0.1）

公开版提供核心扫描、编辑、本机文字识别与文档导出能力。完整功能说明见 [功能矩阵](docs/product/feature-matrix.md)。

| 模块 | 公开版能力 |
| --- | --- |
| 拍摄与导入 | 移动端支持相机扫描、实时找边、稳定后自动拍摄、多页连拍与补拍。手机和桌面端均可通过文件选择器导入图片（JPEG、PNG、WebP、BMP、TIFF、GIF）或 PDF（逐页转为图像）。桌面端不支持相机与拖放导入。 |
| 裁剪与调色 | 支持拖动四角或四条边，配合放大镜对齐纸边并校正透视，支持常见纸型比例锁定。提供原图、增强、增亮、灰度、黑白五种滤镜（去阴影包含在增强与灰度中），并可调节亮度与对比度。 |
| 整理与查找 | 支持旋转、排序、删除和追加页面。文档库支持文件夹、列表和网格视图，可按标题或已保存的识别文字搜索。 |
| 本机文字识别 | 使用本地 PP-OCRv5 模型在设备端识别文字，不限次数、不联网，支持简体中文、繁体中文、日文与英文。 |
| 导出与分享 | 支持导出普通 PDF、可搜索 PDF（嵌入不可见文字层）、逐页 JPG 与 PNG，均无水印。桌面端可选择保存路径，移动端通过系统分享面板保存或分享。 |
| 界面与主题 | 支持中文、英文、日文三语界面，支持浅色与深色主题。 |

> 说明：当前版本仍在持续完善中，真机相机硬件测试与部分平台安装包的实机验证尚在进行中；发布前请勿对未签署发布的早期版本跳过安全检查，已知问题详见 [安全公告 SWSA-2026-001](docs/security/advisory-2026-001-crop-text-layer.md)。

## 公开版与商业完整版对照

除本仓库公开的核心扫描与识别功能外，ScanWorkshop 另有面向进阶效率、自动化及商业合规场景的商业完整版，详情与授权方式见 [COMMERCIAL.md](COMMERCIAL.md)。

| 功能 | 公开版（PolyForm Noncommercial） | 商业完整版 |
| --- | :---: | :---: |
| 相机扫描、找边裁剪、滤镜与调色 | ✓ | ✓ |
| 文档库、文件夹与全文搜索 | ✓ | ✓ |
| 本机多语种 OCR（PP-OCRv5） | ✓ | ✓ |
| 导出 PDF、可搜索 PDF、JPG、PNG | ✓ | ✓ |
| 中 / 英 / 日界面与浅色 / 深色主题 | ✓ | ✓ |
| 证件拼版（正反面按物理尺寸排至 A4）与模板 | — | ✓ |
| PDF 合并、拆分（选页与重排）、旋转工具 | — | ✓ |
| 长图拼接导出与纯文本（TXT）导出 | — | ✓ |
| 桌面命令行批量工具 `scanworkshop` | — | ✓ |
| 商业使用授权与后续专业功能 | — | ✓ |

## 隐私与安全边界

- **离线运行**：图像解码、透视校正、滤镜、PP-OCRv5 文字识别和 PDF 写入均在本地完成，不连接远端服务器。
- **无遥测、无账号**：不集成广告、使用统计或崩溃上报 SDK，不要求登录账号；文档和照片仅在用户主动导出或分享时离开应用。
- **权限最小化**：Android 主清单仅声明相机权限，未声明 `INTERNET` 权限，且移除了录音、外部存储读写和网络状态权限。
- 漏洞报告与安全公告见 [SECURITY.md](SECURITY.md)。

## 从源码构建

构建环境需要 Flutter 3.47+（当前基线为 3.47.7，Dart 3.13+）、Rust stable（版本固定于 `rust-toolchain.toml`）、Python 3 以及目标平台原生工具链。

### 1. 下载本地 OCR 模型并准备依赖

从仓库根目录开始。如果 Windows 开发机未开启符号链接权限，请在 `flutter pub get` 之前运行 `python tools/win_plugin_links.py`。

```sh
python tools/fetch_models.py --dest app/assets/models/ppocrv5
cd app
flutter pub get
```

### 2. 构建各平台应用

在 `app/` 目录下按目标平台执行对应命令：

| 目标平台 | 构建命令 |
| --- | --- |
| Android | `flutter build apk --release --split-per-abi` |
| iOS（需 macOS 主机） | `flutter build ios --release --no-codesign` |
| Windows | `flutter build windows --release` |
| macOS | `flutter build macos --release` |
| Linux | `flutter build linux --release` |

不经过应用商店的各平台侧载安装说明见 [侧载指南](docs/distribution/sideloading.md)。

## 仓库结构与文档

| 路径 | 说明 |
| --- | --- |
| [core/crates/](core/crates/) | Rust 核心库：`scan-types`、`scan-imaging`、`scan-pdf`、`scan-ocr` |
| [app/lib/](app/lib/) · [app/rust/](app/rust/) | Flutter 界面、本地数据库与 `flutter_rust_bridge` 桥接层 |
| [tools/](tools/) · [packaging/](packaging/) | 模型下载、多语言合并、许可检查与平台打包脚本 |
| [docs/architecture/overview.md](docs/architecture/overview.md) | 架构说明与数据流 |
| [docs/specs/](docs/specs/) | 各模块设计规格 |
| [AGENTS.md](AGENTS.md) | 贡献者工程规范与测试命令 |
| [SECURITY.md](SECURITY.md) | 安全策略与已知公告 |
| [COMMERCIAL.md](COMMERCIAL.md) | 商业授权与完整版说明 |
| [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) · [deny.toml](deny.toml) | 第三方宽松许可证清单与 Rust 许可策略 |

---

<a id="english"></a>

---

[← RootSeeker · 全部作品](https://github.com/xialuyu5-oss/xialuyu5-oss/blob/main/README.zh-CN.md)
