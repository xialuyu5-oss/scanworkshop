# 扫描工坊架构

一份可重编的扫描页由源照片、编辑参数和渲染结果组成。Flutter 管理交互、文件和页序，Rust 负责图像处理、文字识别和 PDF 写入。编辑时可以从源照片重新渲染，导出时读取成品页。

```text
camera / file picker
        |
        v
import_image --> source JPEG --> detect_document --> PageDraft
                     |                                  |
                     +----------> render_page <---------+ toRecipe()
                                      |
                         +------------+------------+
                         v                         v
                    page JPEG                  thumbnail
                         |
                         +--> ocr_recognize --> OcrLine[] --+
                         |                                 |
                         +------------> PdfPageSpec <-------+
                                            |
                                      export_pdf
                                            |
                                      write_pdf --> PDF
```

## 各层的职责

| 位置 | 职责 |
| --- | --- |
| `app/lib/app`、`features`、`ui` | 应用壳、路由和各功能界面。Riverpod 提供状态和服务。`buildTheme` 将 `SwColors` 等设计变量映射到明暗主题，布局使用 `SwSpace`、`SwRadius` 和 `SwBreakpoints`。 |
| `app/lib/data` | `DriftDocumentRepository` 管理文档、页和图片文件。`AppDatabase` 用 Drift/SQLite 存储目录、文档、页信息和设置。 |
| `app/lib/engine`、`app/rust` | Dart 侧以 `ScanEngine` 为接口。`scanEngineProvider` 默认提供 `RustScanEngine`，组件测试可注入 `FakeScanEngine`。`app/rust/src/api/scan.rs` 处理文件路径、坐标转换和核心库之间的数据组装。 |
| `scan-types` | 定义像素坐标下的 `Point`、`Quad` 和带置信度的 `TextLine`，供成像、识别和 PDF 模块交换数据。 |
| `scan-imaging` | 解码和校正 EXIF 方向，检测纸边，执行透视展开、缩放、旋转、滤镜和 JPEG 编码，也能将裁好的证件图排成一页。 |
| `scan-ocr` | 用纯 Rust 的 RTen 在本机运行 PP-OCRv5 ONNX 检测和识别模型。检测得到文字框，识别器逐框校正并做 CTC 解码，输出按阅读顺序排列的行。 |
| `scan-pdf` | 将成品图和可选文字层写为 PDF。已有 PDF 的计页、合并、选页和旋转分别由 `page_count`、`merge`、`select_pages` 和 `rotate_pages` 处理。 |
| `scan-cli` | 命令行程序 `scanworkshop` 直接调用这些库。`scan` 串起图片到 PDF 的流程，`detect`、`ocr` 和 `pdf` 可单独运行。 |

## 从拍照到导出

1. 相机预览将亮度平面、宽高和行步长交给 `detectDocumentLuma`。拍照后，`takePicture()` 返回路径，`importImage` 调 Rust 的 `import_image`，通过 `load_image` 按 EXIF 方向解码，再用 `save_jpeg` 保存工作源图。文件选择器经 `importImageFiles` 走同一导入接口。导入已有 PDF 时，`importPdfFiles` 先用 pdfrx/PDFium 逐页栅格化。
2. 对静态源图调用 `detectDocument` → `detect_document`。相机流程在未找到轮廓时使用 `fullQuad`。用户调整裁剪框、旋转、滤镜、亮度和对比度，参数保存在 `PageDraft` 中。`render_preview` 可以在缩小的源图上按相同参数返回 JPEG 字节。
3. 保存时，`createDocument` 或 `addPages` 暂存源图，用 `PageDraft.toRecipe()` 生成 `PageRecipe`。桥接函数 `render_page` 调 `process_page`，依次按需要执行 `warp_perspective` 或缩放、旋转、`enhance`，随后写成品 JPEG 和缩略图。仓库将文件移入文档目录，并在数据库事务中保存页序、路径、尺寸和编辑参数。
4. 可搜索 PDF 需要先识别**成品页**。`loadOcr` → `ocr_load` → `OcrEngine::from_dir` 载入并复用模型。`recognize` → `ocr_recognize` 返回文字、行框和置信度，仓库提供 `saveOcr` 保存结果。只导出图像时可直接传空行列表。
5. `exportPdf` → `export_pdf` 按传入的页序读取每个 `PdfPageSpec.image_path`。普通 JPEG 直接作为 JPEG 数据使用，黑白页可选择二值表示。桥接层将文字行框还原为成品图像素坐标，再调用 `scan_pdf::write_pdf`。文字层用不可见文字和 `ToUnicode` 映射支持选取和搜索。

以上 OCR 和导出链路描述的是引擎接口。核对时，Flutter 入口 `openOcrText` 和 `showExportSheet` 仍为空实现，尚未验证从这两个界面完成操作。

### 四角坐标为什么归一化

Rust 核心以图像左上为原点，四角按左上、右上、右下、左下排列。桥接层的 `normalise` 分别用图宽和图高去除像素尺度。例如，距左边四分之一的位置，在全尺寸 JPEG 和等比例预览中都是同一个横坐标。裁剪界面只需保存一组角点，`core_recipe` 渲染时调用 `to_pixels`，按实际输入图尺寸还原。裁剪框以源图为基准，OCR 行框以成品图为基准，这个区别决定了文字能否对齐。

## 桥接、文件与模型

- **构建与启动。** 在 `app/` 中运行 `flutter_rust_bridge_codegen generate` 时，生成器按 `flutter_rust_bridge.yaml` 从 `rust/` 的 `crate::api` 读取接口，将 Dart 绑定写入 `lib/src/rust`。`rust_builder` 是 Flutter 的本地插件，其 cargokit 通过各平台的构建步骤编译、链接或打包 `rust_lib_scanworkshop`。桥接 crate 可生成 `cdylib` 和 `staticlib`，其 manifest 显式指向 `../../core`。桥接和 CLI 因此共享 `core/Cargo.toml` 工作区、`core/Cargo.lock` 及核心库版本。应用在 `main()` 中等待 `RustLib.init()` 后再启动界面。
- **用户文件。** 拍照和预览的临时 JPEG 位于系统临时目录的 `scanworkshop_capture/`。持久图片位于应用支持目录的 `library/doc_<id>/`，同一页分别保存 `<stem>_src.jpg`、`<stem>_page.jpg`、`<stem>_thumb.jpg`。工作源图是导入时写出的 JPEG。数据库 `scanworkshop` 也在应用支持目录，页表保存路径、裁剪参数和可选 OCR 结果。导出接口将 PDF 写到调用方给定的路径。
- **模型文件。** `tools/fetch_models.py` 按固定的 Hugging Face 修订下载并逐文件校验 SHA-256。默认目的地为 `core/models/ppocrv5/`，打包流程通过 `--dest app/assets/models/ppocrv5` 写入 Flutter 声明的资源目录。运行时 `from_dir` 从传入目录读取 `det/inference.onnx`、`rec/inference.onnx` 和含字符字典的 `rec/inference.yml`。导出/OCR 规格约定将资源解包到应用支持目录的 `models/ppocrv5/`，本次未验证安装包内资源及首次解包。见[功能规格](../specs/app-export-ocr.md)。
- **开发工具。** `tools/merge_arb.py` 合并各功能的中英日字符串，检测重复键和缺译。`tools/win_plugin_links.py` 在缺少符号链接权限的 Windows 开发机上为 Flutter 桌面插件建立目录联接。

## 离线与许可证边界

运行时规则要求文档留在设备上，用户主动导出或分享才交给外部。扫描接口接收调用方指定的本地路径，OCR 读取本地模型，PDF 写入本地文件。跨桥传递的是路径、页参数和识别结果，预览 JPEG 与相机亮度帧是传递图像字节的两处例外。下载依赖、模型和 PDFium 原生库发生在开发或打包阶段。Android 主 manifest 未声明网络权限，debug/profile manifest 为开发工具声明了该权限。本次未检查各平台最终合并的权限或采集网络流量。

闭源分发仅接受根 `AGENTS.md` 列出的许可证，新增依赖还须核查传递依赖和发布时间。`deny.toml` 配置 Rust 许可证白名单，包含开发依赖，忽略私有工作区包，拒绝未知注册表和 Git 来源。CI 的 Rust 步骤运行 `cargo deny --manifest-path core/Cargo.toml check licenses sources`。跨生态检查用 `python tools/list_licenses.py --check`，它读取锁定的 Cargo 元数据、Pub 缓存内的许可证正文及附带声明，并将未识别或未获允许的条款列为失败。发布时间需另外核查。当前依赖、模型修订和阻断项见[生成的许可证清单](../../THIRD_PARTY_LICENSES.md)。

## 测量与验证范围

以下实测来自在本机直接运行已有的 `core/target/debug/deps` 测试程序。本次没有重新编译，无法据此确认当前工作树的发布性能。

| 项目 | 规格与本次观测 |
| --- | --- |
| 纸边检测与透视 | 合成场景要求平均角点误差低于图像对角线的 1.5%，至少 90% 的场景低于 3%。本机检测到 72/72 个场景，平均误差 0.1003%，全部低于 3%。独立投影往返测试的平均通道绝对差为 1.877/255。[成像规格](../specs/core-imaging.md) |
| 桌面发布性能 | 对 12 MP 输入，规格目标为检测低于 80 ms，透视展开低于 500 ms，每种滤镜低于 700 ms。本次测试输出将发布性能用例标为忽略，以上值均为目标。[成像规格](../specs/core-imaging.md) |
| OCR | 规格要求整行精确匹配率至少 90%。本机使用系统字体生成多语言文档，灰底页有 29/30 行完全匹配，耗时约 1.48 秒。一处可复现差异为 `ページ 123` 被识别为 `ページ123`。本次未测实拍文档准确率、发布版耗时、峰值内存或二进制增量。[OCR 规格](../specs/core-ocr.md) |
| PDF 内存 | 写入器的规格目标是处理 500 页、每页 2 MB 的 JPEG 时，内存约在总输入的两倍以内。桥接层会先收集各页图像数据，本次未测写入器或完整导出流程的峰值。[PDF 规格](../specs/core-pdf.md) |
