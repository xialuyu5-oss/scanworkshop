# 安全公告 SWSA-2026-001：裁剪并发竞态可能导致已裁剪内容进入导出文件

**编号**：SWSA-2026-001  
**严重程度**：高（High）  
**影响范围**：本地隐私边界 / 导出内容完整性  
**受影响版本**：`<= 0.1.0`（`v0.1.0` 及之前版本）  
**修复状态**：核心修复已在开发分支实现；公开修复版本待发布（v0.1.1）

[English](#english)

---

## 摘要

在 ScanWorkshop `v0.1.0` 及之前版本中，由于页面裁剪保存与异步后台任务之间缺少基于图像版本的并发一致性校验，用户在裁剪页面后导出文件时，**原本已被裁掉的画面内容可能通过两条路径进入最终导出的 PDF 或图片文件**：

1. **文字层通道**：裁剪前启动的后台 OCR 任务在裁剪完成后才写回数据库，使已裁剪区域的文字被写入新版页面，并在导出可搜索 PDF 时进入隐藏文字层。
2. **像素通道**：在页面裁剪提交前或提交过程中启动的导出任务，可能已读取并缓存旧页图像路径或解码旧像素，在裁剪完成后仍将包含已裁剪区域的旧页面写入导出文件（影响普通 PDF、可搜索 PDF 的图像层及逐页 JPG / PNG 导出）。

该问题可能导致接收导出文件的第三方通过目视查看或全文搜索/文本提取，获取用户以为已经裁掉的敏感信息。

---

## 受影响版本

- ScanWorkshop `v0.1.0` 及所有更早的开发/预览版本。

---

## 技术细节

### 1. 后台 OCR 文字层竞态

在默认开启后台文字识别的配置下，系统会在页面入库后触发异步 OCR 任务，该任务持有裁剪前的旧页面图像进行推理：

1. OCR 任务读取旧页图像并开始本地推理。
2. 用户在文档编辑器中裁掉页面中的敏感区域并保存；早期编辑逻辑会替换页图并清空数据库中的 OCR 字段，但未给页图绑定单调递增的版本号，也未限制旧 OCR 任务的写回条件。
3. 旧 OCR 任务推理完成后，仅依据 `pageId` 将识别出的旧区域文字写回同一条页面记录。
4. 用户随后导出可搜索 PDF 时，导出服务直接读取页面记录中已保存的 OCR 文本，将已裁剪区域的文字写入 PDF 的不可见文字层。

在此情形下，PDF 页面画面显示的是裁剪后的新图，但阅读器仍可通过全文搜索、划词复制或文本提取工具读取到被裁掉的文字。

### 2. 并发导出像素竞态

在界面编辑保存与导出操作未建立版本互斥时，像素通道同样存在竞态窗口：

1. 导出任务在页面裁剪完成前读取了文档快照与旧页文件路径（或已开始解码与拷贝旧图像素）。
2. 在导出完成写入、用户触发保存或系统分享之前，用户提交了新的裁剪结果。
3. 导出服务未在编码完成后及最终交付前再次核对页面版本，也未清理临时导出目录，导致已读取旧像素的导出产物（无文字层的普通 PDF、可搜索 PDF 页面图像、逐页 JPG 或 PNG）被直接交付给保存位置或系统分享面板。

在此情形下，收件人无需提取文字层，即可直接在导出文件的画面中看到本应被裁掉的区域。

---

## 用户自查指引

如果您曾在 `v0.1.0` 或更早版本中，对包含敏感信息（如身份证号、姓名、账号、金额、地址或内部备注）的页面进行过**入库后的二次裁剪**，并将导出文件发送给他人，建议对已发出的文件执行以下自查：

1. **目视检查**：
   - 打开已发送的 PDF、JPG 或 PNG 文件，逐页核对页面四边与内容区域，确认没有出现裁剪前的多余边框或敏感局部画面。
2. **全文搜索与文本提取检查（针对可搜索 PDF）**：
   - 在 PDF 阅读器中使用查找（Ctrl+F / Cmd+F）搜索本应被裁掉的关键词、数字或姓名；
   - 或在 PDF 中执行全选（Ctrl+A / Cmd+A）并复制粘贴到纯文本编辑器，也可使用命令行工具（如 `pdftotext`）提取全文，核查隐藏文字层中是否残留已裁剪区域的文字。

如果发现残留内容，请等待或升级至修复版本后，在应用内重新核对页面裁剪状态并重新导出，再替换已发送的文件。在未升级至修复版本前，建议在编辑裁剪全部完成后再开启或手动触发识别与导出，避免在编辑过程中同时点击导出。

---

## 修复方案与版本

修复包含以下两层防护：

1. **页图像版本绑定与条件写回**：
   - 每次换源、裁剪、旋转或调整滤镜保存时，数据库中的 `imageVersion` 单调递增并同步清空旧 OCR 字段；
   - 后台 OCR 任务在启动时记录目标页的 `imageVersion`，写回时执行 `(pageId, imageVersion)` 条件更新，若版本已变更则丢弃结果；读取与导出文本层时同步校验 `ocrImageVersion == imageVersion`。
2. **导出全链路版本核验与交付前阻断**：
   - 导出流程在启动时捕获各页 `(pageId, imageVersion)` 与页序快照；
   - 在生成导出文件之后、以及交付给保存/系统分享处理器之前，均再次校验当前文档的页序与 `imageVersion` 是否与快照完全一致；若发生变更，立即中止交付并删除本次产生的全部临时导出文件；
   - 在页面编辑提交期间禁用界面导出入口，减少并发冲突。

**修复版本**：v0.1.1（https://github.com/xialuyu5-oss/scanworkshop/releases）

---

## 时间线

- **2026-12-06**：内部安全审查首次复现并记录裁剪与后台 OCR 写回竞态（文字层通道）。
- **2026-12-07**：完成 OCR 条件写回修复；复审过程中进一步识别并发导出像素竞态（像素通道），随后补齐导出后及交付前全格式版本校验与临时产物清理。
- **2026-12-07**：发布包含完整修复的版本。
- **2026-12-07**：公开本安全公告（SWSA-2026-001）。

---

## 致谢

感谢内部安全审查流程对文字层与像素两条并发通道的发现、复现与验证。

---

<a id="english"></a>

# Security Advisory SWSA-2026-001: Crop Race Conditions Can Include Cropped-Out Content in Exported Files

**Advisory ID**: SWSA-2026-001  
**Severity**: High  
**Impact**: Local Privacy Boundary / Export Content Integrity  
**Affected Versions**: `<= 0.1.0` (`v0.1.0` and earlier)  
**Fix Status**: Core fix implemented on the development branch; public patched release pending (v0.1.1)

---

## Summary

In ScanWorkshop `v0.1.0` and earlier, missing image-version checks between page crop saves and asynchronous background/export tasks could allow **content that the user had already cropped out to be included in exported PDF or image files** through two distinct channels:

1. **Text-layer channel**: A background OCR job started before cropping could finish after the crop was saved and write the pre-crop text back to the page record, causing cropped-out text to appear in the invisible text layer of an exported searchable PDF.
2. **Pixel channel**: An export operation started before or concurrently with a crop commit could read the old page image path or decode pre-crop pixels, delivering the uncropped image inside standard PDFs, searchable PDF image layers, or per-page JPG/PNG exports.

As a result, recipients of an exported file could recover information the sender intended to crop away, either visually or via PDF text search and extraction.

---

## Affected Versions

- ScanWorkshop `v0.1.0` and all earlier development or preview builds.

---

## Technical Details

### 1. Background OCR Text-Layer Race

When background text recognition was enabled by default, an asynchronous OCR task could run against the pre-crop page image:

1. The OCR task read the original page image and started on-device inference.
2. The user cropped out sensitive regions in the editor and saved the page. Earlier code replaced the rendered page image and cleared stored OCR columns, but did not version the page image or guard OCR write-backs.
3. Once inference completed, the stale OCR task wrote its results back by `pageId` alone, re-populating OCR text from the pre-crop image onto the cropped page record.
4. Exporting a searchable PDF read the stored OCR lines directly, embedding cropped-out text in the invisible PDF text layer while displaying the cropped image.

### 2. Concurrent Export Pixel Race

Without version verification across the entire export-and-delivery pipeline, a concurrent export could also capture stale pixels:

1. An export started before a crop save completed, resolving page image paths (or beginning encoding/copying) from the pre-crop page version.
2. While encoding or awaiting user confirmation for save/share, the user committed a crop on the page.
3. Because the export pipeline did not re-verify page versions after writing and prior to delivery, the stale output (including image-only PDFs, searchable PDF image streams, and per-page JPG/PNG files) could still be handed to the file saver or system share sheet.

---

## User Self-Check Guidance

If you used ScanWorkshop `v0.1.0` or earlier to **re-crop** pages containing sensitive data (such as ID numbers, names, account details, amounts or private notes) after import/capture and shared the exported files, inspect those exported files as follows:

1. **Visual inspection**:
   - Open the sent PDF, JPG or PNG files and inspect every page edge to confirm no pre-crop areas remain visible.
2. **Full-text search and text extraction (searchable PDFs)**:
   - Use Find (`Ctrl+F` / `Cmd+F`) in a PDF viewer to search for words, numbers or names that were supposed to be cropped out;
   - Alternatively, select all text (`Ctrl+A` / `Cmd+A`) and paste it into a plain-text editor, or run a text extraction tool such as `pdftotext`, to verify that no cropped-out text remains in the hidden text layer.

If any cropped-out content is present, upgrade to a patched release, verify the cropped page inside the app, re-export the document and replace the previously shared copy. Until upgraded, wait until all crop edits are saved before triggering OCR or export, and avoid exporting while edits are being committed.

---

## Remediation and Fixed Versions

The fix introduces two complementary safeguards:

1. **Image-versioned conditional OCR write-back**:
   - Saving any source change, crop, rotation or filter adjustment increments `imageVersion` monotonically and clears stored OCR data;
   - OCR jobs capture the target page's `imageVersion` at start and perform a conditional update matching both `pageId` and `imageVersion`, discarding stale results. Queries and exports also verify `ocrImageVersion == imageVersion`.
2. **End-to-end export version verification and cleanup**:
   - Every export captures a snapshot of ordered `(pageId, imageVersion)` pairs at start;
   - After writing output files and again immediately before handing files to the save or share handler, the service verifies that all page IDs, ordering and `imageVersion` values still match the snapshot. Any mismatch aborts delivery and deletes the temporary export directory;
   - Export triggers in the document UI are disabled while page edits are committing.

**Fixed Version**: v0.1.1 (https://github.com/xialuyu5-oss/scanworkshop/releases)

---

## Timeline

- **2026-12-06**: Internal security review reproduced and reported the crop vs. background OCR write-back race (text-layer channel).
- **2026-12-07**: Conditional OCR write-back implemented; follow-up review identified the concurrent export pixel race (pixel channel), followed by pre-delivery version verification and temporary file cleanup across all export formats.
- **2026-12-07**: Patched release published.
- **2026-12-07**: Public advisory SWSA-2026-001 published.

---

## Acknowledgements

Thanks to the internal security review process for discovering, reproducing and verifying both the text-layer and pixel concurrency channels.
