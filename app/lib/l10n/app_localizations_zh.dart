// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appName => '扫描工坊';

  @override
  String get captureActionAdjust => '调节';

  @override
  String get captureActionCrop => '裁切';

  @override
  String get captureActionDelete => '删除';

  @override
  String get captureActionRetake => '重拍';

  @override
  String get captureActionRotate => '旋转';

  @override
  String get captureAlternatePreview => '黑屏时使用实时灰度取景';

  @override
  String get captureApplyAll => '应用到全部页面';

  @override
  String captureApplyAllDone(int count) {
    return '已应用到全部 $count 页';
  }

  @override
  String get captureAutoCropped => '已自动裁切，点按调整';

  @override
  String get captureBackToCrop => '返回裁切';

  @override
  String get captureBrightness => '亮度';

  @override
  String get captureCameraErrorBody => '相机初始化失败，请重试。';

  @override
  String get captureCameraErrorTitle => '无法启动相机';

  @override
  String get captureCameraInUseBody => '请关闭正在使用相机的应用后重试。';

  @override
  String get captureCameraInUseTitle => '相机正被其他应用占用';

  @override
  String get captureCaptureFailed => '拍摄失败，请重试';

  @override
  String get captureCheckEdges => '已补全边框，点按核对';

  @override
  String get captureContrast => '对比度';

  @override
  String get captureCropAuto => '自动识别';

  @override
  String get captureCropCornerBl => '左下角';

  @override
  String get captureCropCornerBr => '右下角';

  @override
  String get captureCropCornerTl => '左上角';

  @override
  String get captureCropCornerTr => '右上角';

  @override
  String get captureCropEdgeBottom => '下边缘';

  @override
  String get captureCropEdgeLeft => '左边缘';

  @override
  String get captureCropEdgeRight => '右边缘';

  @override
  String get captureCropEdgeTop => '上边缘';

  @override
  String get captureCropNoDocument => '未找到明确边界，保持当前选区';

  @override
  String get captureCropTitle => '裁切页面';

  @override
  String get captureCropWhole => '整页';

  @override
  String get captureDiscardBody => '返回将丢弃当前拍摄或修改的内容。';

  @override
  String get captureDiscardConfirm => '放弃';

  @override
  String get captureDiscardTitle => '放弃未保存的页面？';

  @override
  String captureDoneCount(int count) {
    return '复核（$count）';
  }

  @override
  String get captureExposureBrighter => '提高曝光';

  @override
  String get captureExposureDarker => '降低曝光';

  @override
  String get captureExposureNormal => '标准曝光';

  @override
  String get captureExposureUnavailable => '此相机无法调整到该曝光值';

  @override
  String get captureFilterBlackWhite => '黑白';

  @override
  String get captureFilterEnhance => '增强';

  @override
  String get captureFilterGrayscale => '灰度';

  @override
  String get captureFilterLighten => '提亮';

  @override
  String get captureFilterOriginal => '原图';

  @override
  String get captureFlashAuto => '自动闪光灯';

  @override
  String get captureFlashOff => '闪光灯关闭';

  @override
  String get captureFlashTorch => '常亮补光';

  @override
  String get captureFrameLost => '灰度画面已中断';

  @override
  String get captureFullImage => '已保留整图，点按裁切';

  @override
  String get captureHintCapturing => '正在拍摄…';

  @override
  String get captureHintHoldStill => '保持稳定，即将自动拍摄';

  @override
  String get captureHintInferred => '已补全边框。正文被挡请重拍';

  @override
  String get captureHintNext => '已收好，可继续拍下一张';

  @override
  String get captureHintPoint => '对准纸张或文档';

  @override
  String get captureHintReview => '已保留整图。缺边或挡字请重拍';

  @override
  String get captureHintTilt => '斜拍已保留整图。正对纸面拍更准';

  @override
  String get captureImportFailed => '照片已拍下，但导入失败。要用这张照片重试吗？';

  @override
  String captureImportingProgress(int current, int total) {
    return '第 $current / $total 页';
  }

  @override
  String get captureImportingTitle => '正在识别页面边界';

  @override
  String get captureKeepEditing => '继续编辑';

  @override
  String captureLastPageTooltip(int count) {
    return '查看已拍摄的 $count 页';
  }

  @override
  String get captureManualFallback => '实时找边不可用，请手动拍摄';

  @override
  String get captureModeAuto => '自动拍摄';

  @override
  String get captureModeManual => '手动拍摄';

  @override
  String get captureModeTooltip => '切换自动或手动拍摄';

  @override
  String get captureNativePreview => '切回普通取景';

  @override
  String get captureNextPage => '下一页';

  @override
  String get captureNoCameraBody => '当前设备没有可用的相机。';

  @override
  String get captureNoCameraTitle => '未检测到可用相机';

  @override
  String get captureNoFrame => '没有收到灰度画面';

  @override
  String capturePageCounter(int current, int total) {
    return '$current / $total';
  }

  @override
  String get capturePermissionBody => '请在系统设置中允许访问相机，以便拍摄文档。';

  @override
  String get capturePermissionTitle => '需要相机权限';

  @override
  String get capturePreviewPaused => '取景已暂停，回到应用后会自动恢复。';

  @override
  String get capturePreviousPage => '上一页';

  @override
  String get captureRatioA4Landscape => 'A4 · 横向';

  @override
  String get captureRatioA4Portrait => 'A4 · 纵向';

  @override
  String get captureRatioAuto => '自动宽高比';

  @override
  String get captureRatioId1Landscape => 'ID-1 · 横向';

  @override
  String get captureRatioId1Portrait => 'ID-1 · 纵向';

  @override
  String get captureRatioLetterLandscape => '美式信纸 · 横向';

  @override
  String get captureRatioLetterPortrait => '美式信纸 · 纵向';

  @override
  String get captureRatioWarning =>
      '斜拍时，自动估算可能拉伸页面。知道纸张尺寸就选对应比例，不确定可以选「整页」保留原图。';

  @override
  String get captureResetAdjust => '重置';

  @override
  String get captureReviewTitle => '预览与调整';

  @override
  String get captureSetProportions => '已保留整图，点按选择纸张比例';

  @override
  String get captureShutterTooltip => '拍摄一页';

  @override
  String get captureTitle => '拍摄文档';

  @override
  String get captureTooDark => '画面过暗，请检查镜头或补光';

  @override
  String get captureUseEstimate => '仍用估算比例';

  @override
  String get captureViewfinderOptions => '取景与曝光选项';

  @override
  String get captureWaitingFrame => '等待相机画面…';

  @override
  String get commonBack => '返回';

  @override
  String get commonCancel => '取消';

  @override
  String get commonClose => '关闭';

  @override
  String get commonDelete => '删除';

  @override
  String get commonDone => '完成';

  @override
  String get commonErrorGeneric => '操作没有完成，请重试';

  @override
  String get commonLocalOnly => '仅在本机处理';

  @override
  String get commonMore => '更多';

  @override
  String get commonNext => '下一步';

  @override
  String get commonOk => '好';

  @override
  String commonPageCount(int count) {
    return '$count 页';
  }

  @override
  String get commonRename => '重命名';

  @override
  String get commonRetry => '重试';

  @override
  String get commonSave => '保存';

  @override
  String get commonShare => '分享';

  @override
  String get documentAddPages => '添加页面';

  @override
  String get documentDeletePage => '删除页面';

  @override
  String documentDeletePageConfirm(int number) {
    return '确定删除第 $number 页？';
  }

  @override
  String documentDeletePagesConfirm(int count) {
    return '确定删除选中的 $count 页？';
  }

  @override
  String get documentEdit => '编辑';

  @override
  String get documentEditConflict => '页面已在别处更改，本次编辑未保存。';

  @override
  String get documentEditTitleTooltip => '编辑文档标题';

  @override
  String get documentExport => '导出';

  @override
  String get documentFilterBlackWhite => '黑白';

  @override
  String get documentFilterEnhance => '增强';

  @override
  String get documentFilterGrayscale => '灰度';

  @override
  String get documentFilterLighten => '提亮';

  @override
  String get documentFilterOriginal => '原图';

  @override
  String get documentInspectorActions => '页面操作';

  @override
  String get documentInspectorFilter => '滤镜';

  @override
  String get documentInspectorNoText => '尚未识别文本';

  @override
  String get documentInspectorSize => '尺寸';

  @override
  String get documentInspectorText => '识别文本';

  @override
  String get documentMoveDown => '下移一页';

  @override
  String get documentMoveUp => '上移一页';

  @override
  String get documentNoPages => '这份文档还没有页面';

  @override
  String get documentNotFound => '找不到这份文档';

  @override
  String documentPageNumber(int number) {
    return '第 $number 页';
  }

  @override
  String get documentRecognizeText => '识别文本';

  @override
  String get documentReorderHint => '拖动页面可调整顺序';

  @override
  String get documentRotate => '旋转';

  @override
  String get documentSelectPages => '选择页面';

  @override
  String get documentText => '文本';

  @override
  String get exportCompression => '文档瘦身';

  @override
  String get exportCompressionBalanced => '均衡';

  @override
  String get exportCompressionBalancedDesc => '长边上限 2000 px · JPEG 82';

  @override
  String get exportCompressionBalancedPngDesc => '长边上限 2000 px · 无损 PNG';

  @override
  String get exportCompressionCompact => '紧凑';

  @override
  String get exportCompressionCompactDesc => '长边上限 1200 px · JPEG 68';

  @override
  String get exportCompressionCompactPngDesc => '长边上限 1200 px · 无损 PNG';

  @override
  String get exportCompressionOriginal => '原始';

  @override
  String get exportCompressionOriginalDesc => '不缩放 · 保留原画质';

  @override
  String get exportCompressionOriginalPngDesc => '不缩放 · 无损 PNG';

  @override
  String get exportFailed => '导出没有完成，请重试';

  @override
  String get exportFileName => '文件名';

  @override
  String get exportFileNameHint => '不需要填写扩展名';

  @override
  String get exportFormat => '格式';

  @override
  String get exportFormatJpg => 'JPG';

  @override
  String get exportFormatJpgDesc => '每页保存为一张 JPG 图片';

  @override
  String get exportFormatPdf => 'PDF';

  @override
  String get exportFormatPdfDesc => '全部页面合成一个 PDF';

  @override
  String get exportFormatPng => 'PNG';

  @override
  String get exportFormatPngDesc => '每页保存为一张无损 PNG 图片';

  @override
  String get exportIncludeTextLayer => '包含文字层（可搜索、可复制）';

  @override
  String get exportInvalidFileName => '请输入文件名';

  @override
  String get exportNoWatermark => '不加水印';

  @override
  String exportPageCount(int count) {
    return '共 $count 页';
  }

  @override
  String get exportPageSize => '纸张大小';

  @override
  String exportRecognising(int current, int total) {
    return '正在识别第 $current / $total 页';
  }

  @override
  String exportResultSummary(int count, String size) {
    return '$count 页 · $size';
  }

  @override
  String get exportSaveToFile => '保存到文件';

  @override
  String get exportSaved => '已保存';

  @override
  String get exportShare => '分享';

  @override
  String get exportTextLayerHint => '缺少文字时会先在本机识别';

  @override
  String get exportTitle => '导出';

  @override
  String get exportWorking => '正在导出…';

  @override
  String get libraryClearSearch => '清除搜索';

  @override
  String libraryDeleteDocConfirm(String title) {
    return '确定删除“$title”？此操作不可撤销。';
  }

  @override
  String libraryDeleteDocsConfirm(int count) {
    return '确定删除选中的 $count 份文档？此操作不可撤销。';
  }

  @override
  String get libraryDocTitleHint => '文档标题';

  @override
  String get libraryEmptyBody => '你可以用三种方式添加文档：拍照扫描、导入图片或导入 PDF。';

  @override
  String get libraryEmptyFolderBody => '新建扫描或将已有文档移动到这里。';

  @override
  String get libraryEmptyFolderTitle => '这个文件夹还是空的';

  @override
  String get libraryEmptyTitle => '还没有文档';

  @override
  String get libraryExport => '导出';

  @override
  String get libraryMoveToFolder => '移动到文件夹';

  @override
  String get libraryMultiSelect => '选择文档';

  @override
  String get libraryNoFolder => '移出文件夹（全部文档）';

  @override
  String get libraryOpenSettings => '打开设置';

  @override
  String get libraryRenameDocTitle => '重命名文档';

  @override
  String get librarySearchEmptyBody => '试试更换关键词，或清空搜索条件。';

  @override
  String get librarySearchEmptyTitle => '没有找到匹配的文档';

  @override
  String get librarySearchHint => '搜索标题或识别文本';

  @override
  String get librarySelectAll => '全选';

  @override
  String librarySelectedCount(int count) {
    return '已选 $count 项';
  }

  @override
  String get librarySort => '排序';

  @override
  String get librarySortCreated => '按创建时间';

  @override
  String get librarySortTitle => '按标题';

  @override
  String get librarySortUpdated => '按最近修改';

  @override
  String get libraryTitle => '全部文档';

  @override
  String libraryToday(String time) {
    return '今天 $time';
  }

  @override
  String get libraryViewGrid => '网格视图';

  @override
  String get libraryViewList => '列表视图';

  @override
  String libraryYesterday(String time) {
    return '昨天 $time';
  }

  @override
  String get ocrCopiedAll => '已复制全部文字';

  @override
  String get ocrCopiedPage => '已复制本页文字';

  @override
  String get ocrCopyAll => '复制全部';

  @override
  String get ocrCopyPage => '复制本页';

  @override
  String get ocrEmptyPage => '本页还没有识别出的文字';

  @override
  String get ocrFailed => '文字识别没有完成，请重试';

  @override
  String get ocrNoModelsBody => '当前构建未包含文字识别模型，无法识别文字。';

  @override
  String get ocrNoModelsTitle => '此版本没有识别模型';

  @override
  String ocrPageLabel(int number) {
    return '第 $number 页';
  }

  @override
  String get ocrRecogniseAgain => '重新识别';

  @override
  String ocrRecognising(int current, int total) {
    return '正在识别第 $current / $total 页';
  }

  @override
  String get ocrTitle => '识别文字';

  @override
  String get ocrToolDesc => '拍摄或导入图片并识别文字';

  @override
  String get ocrToolPickImages => '选择图片';

  @override
  String get ocrToolTitle => '图片转文字';

  @override
  String get ocrToolUseCamera => '拍摄图片';

  @override
  String get settingsAutoOcr => '扫描后自动识别文本';

  @override
  String get settingsAutoOcrSubtitle => '新扫描页面保存后在本机提取文字，便于搜索与导出';

  @override
  String get settingsCaptureResolution => '拍摄分辨率';

  @override
  String get settingsCaptureResolutionCompact => '省空间（720p · 1280×720）';

  @override
  String get settingsCaptureResolutionHigh => '高清（最高 4K · 3840×2160，不支持时自动回落）';

  @override
  String get settingsCaptureResolutionStandard => '标准（1080p · 1920×1080）';

  @override
  String get settingsDefaultFilter => '默认滤镜';

  @override
  String get settingsDefaultPdfPageSize => '默认 PDF 纸张尺寸';

  @override
  String get settingsJpegQuality => '页面存储画质';

  @override
  String get settingsLanguage => '语言';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsLanguageJa => '日本語';

  @override
  String get settingsLanguageSystem => '跟随系统';

  @override
  String get settingsLanguageZh => '简体中文';

  @override
  String get settingsLicenses => '开源许可';

  @override
  String get settingsPageSizeFitImage => '适应图片';

  @override
  String get settingsPrivacyBody =>
      '所有扫描、图像处理、文字识别与导出都在本机完成。本应用无需登录账号，不含广告，也不收集任何使用数据。';

  @override
  String get settingsQualityHigh => '高清（JPEG 92 · 长边上限 3000 px）';

  @override
  String get settingsQualitySmall => '省空间（JPEG 70 · 长边上限 3000 px）';

  @override
  String get settingsQualityStandard => '标准（JPEG 85 · 长边上限 3000 px）';

  @override
  String get settingsSectionGeneral => '通用';

  @override
  String get settingsSectionPrivacy => '隐私与本机处理';

  @override
  String get settingsSectionScan => '扫描与导出';

  @override
  String get settingsSectionStorage => '存储与关于';

  @override
  String get settingsStorageUsed => '已用存储空间';

  @override
  String get settingsTheme => '外观主题';

  @override
  String get settingsThemeDark => '深色';

  @override
  String get settingsThemeLight => '浅色';

  @override
  String get settingsThemeSystem => '跟随系统';

  @override
  String get settingsTitle => '设置';

  @override
  String get settingsVersion => '版本';

  @override
  String get shellAllDocuments => '全部文档';

  @override
  String get shellDefaultDocTitlePrefix => '扫描';

  @override
  String get shellDeleteFolder => '删除文件夹';

  @override
  String shellDeleteFolderConfirm(String name) {
    return '删除文件夹“$name”后，里面的文档会保留在“全部文档”中。';
  }

  @override
  String get shellFolderNameHint => '文件夹名称';

  @override
  String get shellFoldersHeading => '文件夹';

  @override
  String shellImportFailedFiles(String files) {
    return '以下文件未能导入：$files';
  }

  @override
  String shellImportFailedHeic(String files, String formats) {
    return '以下文件未能导入：$files。暂不支持 HEIC/HEIF 格式，请先转为 $formats 后再导入。';
  }

  @override
  String shellImportFailedImages(String files, String formats) {
    return '以下文件未能导入：$files。当前支持 $formats（暂不支持 HEIC/HEIF）。';
  }

  @override
  String get shellImportImages => '导入图片';

  @override
  String get shellImportPdf => '导入 PDF';

  @override
  String shellImportingProgress(int completed, int total, String name) {
    return '正在处理 $completed/$total：$name';
  }

  @override
  String get shellImportingTitle => '正在导入';

  @override
  String get shellNavDocuments => '文档';

  @override
  String get shellNavSettings => '设置';

  @override
  String get shellNewFolder => '新建文件夹';

  @override
  String get shellNewScan => '新建扫描';

  @override
  String get shellRenameFolder => '重命名文件夹';

  @override
  String get shellScanCamera => '拍照扫描';
}
