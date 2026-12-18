// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'ScanWorkshop';

  @override
  String get captureActionAdjust => 'Adjust';

  @override
  String get captureActionCrop => 'Crop';

  @override
  String get captureActionDelete => 'Delete';

  @override
  String get captureActionRetake => 'Retake';

  @override
  String get captureActionRotate => 'Rotate';

  @override
  String get captureAlternatePreview =>
      'Use live greyscale if preview is black';

  @override
  String get captureApplyAll => 'Apply to all pages';

  @override
  String captureApplyAllDone(int count) {
    return 'Applied to all $count pages';
  }

  @override
  String get captureAutoCropped => 'Auto-cropped. Tap to adjust.';

  @override
  String get captureBackToCrop => 'Back to crop';

  @override
  String get captureBrightness => 'Brightness';

  @override
  String get captureCameraErrorBody =>
      'Camera initialisation failed. Please try again.';

  @override
  String get captureCameraErrorTitle => 'Could not open camera';

  @override
  String get captureCameraInUseBody =>
      'Close the other app using the camera and try again.';

  @override
  String get captureCameraInUseTitle => 'Camera is in use';

  @override
  String get captureCaptureFailed => 'Capture failed. Please try again.';

  @override
  String get captureCheckEdges => 'Edges estimated. Tap to check.';

  @override
  String get captureContrast => 'Contrast';

  @override
  String get captureCropAuto => 'Auto';

  @override
  String get captureCropCornerBl => 'Bottom-left corner';

  @override
  String get captureCropCornerBr => 'Bottom-right corner';

  @override
  String get captureCropCornerTl => 'Top-left corner';

  @override
  String get captureCropCornerTr => 'Top-right corner';

  @override
  String get captureCropEdgeBottom => 'Bottom edge';

  @override
  String get captureCropEdgeLeft => 'Left edge';

  @override
  String get captureCropEdgeRight => 'Right edge';

  @override
  String get captureCropEdgeTop => 'Top edge';

  @override
  String get captureCropNoDocument => 'No clear page edge found';

  @override
  String get captureCropTitle => 'Crop page';

  @override
  String get captureCropWhole => 'Whole page';

  @override
  String get captureDiscardBody =>
      'Leaving will discard the current pages or edits.';

  @override
  String get captureDiscardConfirm => 'Discard';

  @override
  String get captureDiscardTitle => 'Discard unsaved pages?';

  @override
  String captureDoneCount(int count) {
    return 'Review ($count)';
  }

  @override
  String get captureExposureBrighter => 'Raise exposure';

  @override
  String get captureExposureDarker => 'Lower exposure';

  @override
  String get captureExposureNormal => 'Normal exposure';

  @override
  String get captureExposureUnavailable =>
      'This camera cannot use that exposure setting';

  @override
  String get captureFilterBlackWhite => 'Black & white';

  @override
  String get captureFilterEnhance => 'Enhance';

  @override
  String get captureFilterGrayscale => 'Greyscale';

  @override
  String get captureFilterLighten => 'Lighten';

  @override
  String get captureFilterOriginal => 'Original';

  @override
  String get captureFlashAuto => 'Flash auto';

  @override
  String get captureFlashOff => 'Flash off';

  @override
  String get captureFlashTorch => 'Torch on';

  @override
  String get captureFrameLost => 'Greyscale preview interrupted';

  @override
  String get captureFullImage => 'Full image kept. Tap to crop.';

  @override
  String get captureHintCapturing => 'Capturing…';

  @override
  String get captureHintHoldStill => 'Hold still';

  @override
  String get captureHintInferred =>
      'Edges estimated. Retake if text is covered.';

  @override
  String get captureHintNext => 'Page captured. Scan the next sheet.';

  @override
  String get captureHintPoint => 'Point at a document';

  @override
  String get captureHintReview =>
      'Full image kept. Retake if text is cut off or covered.';

  @override
  String get captureHintTilt =>
      'Full image kept. Shoot straight on for better proportions.';

  @override
  String get captureImportFailed =>
      'Could not import this photo. Try again with the same shot?';

  @override
  String captureImportingProgress(int current, int total) {
    return 'Page $current of $total';
  }

  @override
  String get captureImportingTitle => 'Detecting page edges';

  @override
  String get captureKeepEditing => 'Keep editing';

  @override
  String captureLastPageTooltip(int count) {
    return 'Review $count captured pages';
  }

  @override
  String get captureManualFallback =>
      'Live edges unavailable. Use the shutter.';

  @override
  String get captureModeAuto => 'Auto';

  @override
  String get captureModeManual => 'Manual';

  @override
  String get captureModeTooltip => 'Switch auto or manual capture';

  @override
  String get captureNativePreview => 'Use normal preview';

  @override
  String get captureNextPage => 'Next page';

  @override
  String get captureNoCameraBody => 'This device has no available camera.';

  @override
  String get captureNoCameraTitle => 'No camera available';

  @override
  String get captureNoFrame => 'No greyscale image received';

  @override
  String capturePageCounter(int current, int total) {
    return '$current / $total';
  }

  @override
  String get capturePermissionBody =>
      'Allow camera access in system settings to scan paper documents.';

  @override
  String get capturePermissionTitle => 'Camera permission needed';

  @override
  String get capturePreviewPaused =>
      'Camera paused. Return to the app to resume.';

  @override
  String get capturePreviousPage => 'Previous page';

  @override
  String get captureRatioA4Landscape => 'A4 · landscape';

  @override
  String get captureRatioA4Portrait => 'A4 · portrait';

  @override
  String get captureRatioAuto => 'Automatic aspect ratio';

  @override
  String get captureRatioId1Landscape => 'ID-1 · landscape';

  @override
  String get captureRatioId1Portrait => 'ID-1 · portrait';

  @override
  String get captureRatioLetterLandscape => 'US Letter · landscape';

  @override
  String get captureRatioLetterPortrait => 'US Letter · portrait';

  @override
  String get captureRatioWarning =>
      'The camera angle makes the proportions hard to estimate. To avoid stretching the page, choose its paper size or keep the whole photo.';

  @override
  String get captureResetAdjust => 'Reset';

  @override
  String get captureReviewTitle => 'Review';

  @override
  String get captureSetProportions =>
      'Full image kept. Tap to set proportions.';

  @override
  String get captureShutterTooltip => 'Capture page';

  @override
  String get captureTitle => 'Scan documents';

  @override
  String get captureTooDark => 'Very dark. Check the lens or add light.';

  @override
  String get captureUseEstimate => 'Use estimate';

  @override
  String get captureViewfinderOptions => 'Viewfinder and exposure options';

  @override
  String get captureWaitingFrame => 'Waiting for camera image…';

  @override
  String get commonBack => 'Back';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonClose => 'Close';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonDone => 'Done';

  @override
  String get commonErrorGeneric => 'That did not complete. Please try again.';

  @override
  String get commonLocalOnly => 'Processed on this device only';

  @override
  String get commonMore => 'More';

  @override
  String get commonNext => 'Next';

  @override
  String get commonOk => 'OK';

  @override
  String commonPageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String get commonRename => 'Rename';

  @override
  String get commonRetry => 'Try again';

  @override
  String get commonSave => 'Save';

  @override
  String get commonShare => 'Share';

  @override
  String get documentAddPages => 'Add pages';

  @override
  String get documentDeletePage => 'Delete page';

  @override
  String documentDeletePageConfirm(int number) {
    return 'Delete page $number?';
  }

  @override
  String documentDeletePagesConfirm(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count selected pages',
      one: '1 selected page',
    );
    return 'Delete $_temp0?';
  }

  @override
  String get documentEdit => 'Edit';

  @override
  String get documentEditConflict =>
      'This page changed elsewhere. Your edits were not saved.';

  @override
  String get documentEditTitleTooltip => 'Edit document title';

  @override
  String get documentExport => 'Export';

  @override
  String get documentFilterBlackWhite => 'Black and white';

  @override
  String get documentFilterEnhance => 'Enhance';

  @override
  String get documentFilterGrayscale => 'Grayscale';

  @override
  String get documentFilterLighten => 'Lighten';

  @override
  String get documentFilterOriginal => 'Original';

  @override
  String get documentInspectorActions => 'Page actions';

  @override
  String get documentInspectorFilter => 'Filter';

  @override
  String get documentInspectorNoText => 'No text recognised yet';

  @override
  String get documentInspectorSize => 'Size';

  @override
  String get documentInspectorText => 'Recognised text';

  @override
  String get documentMoveDown => 'Move down';

  @override
  String get documentMoveUp => 'Move up';

  @override
  String get documentNoPages => 'This document has no pages';

  @override
  String get documentNotFound => 'Document not found';

  @override
  String documentPageNumber(int number) {
    return 'Page $number';
  }

  @override
  String get documentRecognizeText => 'Recognise text';

  @override
  String get documentReorderHint => 'Drag pages to reorder';

  @override
  String get documentRotate => 'Rotate';

  @override
  String get documentSelectPages => 'Select pages';

  @override
  String get documentText => 'Text';

  @override
  String get exportCompression => 'File size';

  @override
  String get exportCompressionBalanced => 'Balanced';

  @override
  String get exportCompressionBalancedDesc => 'Up to 2000 px · JPEG 82';

  @override
  String get exportCompressionBalancedPngDesc => 'Up to 2000 px · lossless PNG';

  @override
  String get exportCompressionCompact => 'Compact';

  @override
  String get exportCompressionCompactDesc => 'Up to 1200 px · JPEG 68';

  @override
  String get exportCompressionCompactPngDesc => 'Up to 1200 px · lossless PNG';

  @override
  String get exportCompressionOriginal => 'Original';

  @override
  String get exportCompressionOriginalDesc =>
      'Original pixels · stored quality';

  @override
  String get exportCompressionOriginalPngDesc =>
      'Original pixels · lossless PNG';

  @override
  String get exportFailed => 'The export did not finish. Try again.';

  @override
  String get exportFileName => 'File name';

  @override
  String get exportFileNameHint => 'No extension needed';

  @override
  String get exportFormat => 'Format';

  @override
  String get exportFormatJpg => 'JPG';

  @override
  String get exportFormatJpgDesc => 'Save each page as a JPG image';

  @override
  String get exportFormatPdf => 'PDF';

  @override
  String get exportFormatPdfDesc => 'Combine all pages into one PDF';

  @override
  String get exportFormatPng => 'PNG';

  @override
  String get exportFormatPngDesc => 'Save each page as a lossless PNG image';

  @override
  String get exportIncludeTextLayer =>
      'Include text layer (searchable, copyable)';

  @override
  String get exportInvalidFileName => 'Enter a file name';

  @override
  String get exportNoWatermark => 'No watermark';

  @override
  String exportPageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String get exportPageSize => 'Page size';

  @override
  String exportRecognising(int current, int total) {
    return 'Recognising page $current of $total';
  }

  @override
  String exportResultSummary(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0 · $size';
  }

  @override
  String get exportSaveToFile => 'Save to file';

  @override
  String get exportSaved => 'Saved';

  @override
  String get exportShare => 'Share';

  @override
  String get exportTextLayerHint =>
      'Missing text is recognised on this device first';

  @override
  String get exportTitle => 'Export';

  @override
  String get exportWorking => 'Exporting…';

  @override
  String get libraryClearSearch => 'Clear search';

  @override
  String libraryDeleteDocConfirm(String title) {
    return 'Delete \"$title\"? This cannot be undone.';
  }

  @override
  String libraryDeleteDocsConfirm(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count selected documents',
      one: '1 selected document',
    );
    return 'Delete $_temp0? This cannot be undone.';
  }

  @override
  String get libraryDocTitleHint => 'Document title';

  @override
  String get libraryEmptyBody =>
      'Add a document in three ways: scan with the camera, import images, or import a PDF.';

  @override
  String get libraryEmptyFolderBody =>
      'Create a scan or move existing documents here.';

  @override
  String get libraryEmptyFolderTitle => 'This folder is empty';

  @override
  String get libraryEmptyTitle => 'No documents yet';

  @override
  String get libraryExport => 'Export';

  @override
  String get libraryMoveToFolder => 'Move to folder';

  @override
  String get libraryMultiSelect => 'Select documents';

  @override
  String get libraryNoFolder => 'No folder (All documents)';

  @override
  String get libraryOpenSettings => 'Open settings';

  @override
  String get libraryRenameDocTitle => 'Rename document';

  @override
  String get librarySearchEmptyBody =>
      'Try another search term or clear the filter.';

  @override
  String get librarySearchEmptyTitle => 'No matching documents';

  @override
  String get librarySearchHint => 'Search title or recognised text';

  @override
  String get librarySelectAll => 'Select all';

  @override
  String librarySelectedCount(int count) {
    return '$count selected';
  }

  @override
  String get librarySort => 'Sort';

  @override
  String get librarySortCreated => 'Date created';

  @override
  String get librarySortTitle => 'Title';

  @override
  String get librarySortUpdated => 'Last modified';

  @override
  String get libraryTitle => 'All documents';

  @override
  String libraryToday(String time) {
    return 'Today $time';
  }

  @override
  String get libraryViewGrid => 'Grid view';

  @override
  String get libraryViewList => 'List view';

  @override
  String libraryYesterday(String time) {
    return 'Yesterday $time';
  }

  @override
  String get ocrCopiedAll => 'All text copied';

  @override
  String get ocrCopiedPage => 'Page text copied';

  @override
  String get ocrCopyAll => 'Copy all';

  @override
  String get ocrCopyPage => 'Copy page';

  @override
  String get ocrEmptyPage => 'No text has been recognised on this page';

  @override
  String get ocrFailed => 'Text recognition did not finish. Try again.';

  @override
  String get ocrNoModelsBody =>
      'This build does not include the text recognition models, so text cannot be recognised.';

  @override
  String get ocrNoModelsTitle => 'This build has no recognition models';

  @override
  String ocrPageLabel(int number) {
    return 'Page $number';
  }

  @override
  String get ocrRecogniseAgain => 'Recognise again';

  @override
  String ocrRecognising(int current, int total) {
    return 'Recognising page $current of $total';
  }

  @override
  String get ocrTitle => 'Recognised text';

  @override
  String get ocrToolDesc => 'Capture or import images and recognise text';

  @override
  String get ocrToolPickImages => 'Choose images';

  @override
  String get ocrToolTitle => 'Image to text';

  @override
  String get ocrToolUseCamera => 'Take photos';

  @override
  String get settingsAutoOcr => 'Recognise text automatically after scanning';

  @override
  String get settingsAutoOcrSubtitle =>
      'Extract text on this device after scanning for search and export';

  @override
  String get settingsCaptureResolution => 'Capture resolution';

  @override
  String get settingsCaptureResolutionCompact => 'Compact (720p · 1280×720)';

  @override
  String get settingsCaptureResolutionHigh =>
      'High (up to 4K · 3840×2160, falls back if unsupported)';

  @override
  String get settingsCaptureResolutionStandard =>
      'Standard (1080p · 1920×1080)';

  @override
  String get settingsDefaultFilter => 'Default filter';

  @override
  String get settingsDefaultPdfPageSize => 'Default PDF page size';

  @override
  String get settingsJpegQuality => 'Stored page quality';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsLanguageJa => '日本語';

  @override
  String get settingsLanguageSystem => 'System default';

  @override
  String get settingsLanguageZh => '简体中文';

  @override
  String get settingsLicenses => 'Open-source licences';

  @override
  String get settingsPageSizeFitImage => 'Fit image';

  @override
  String get settingsPrivacyBody =>
      'Scanning, image processing, text recognition, and export all run on this device. There is no account, no ads, and no usage data collection.';

  @override
  String get settingsQualityHigh => 'High (JPEG 92 · up to 3000 px)';

  @override
  String get settingsQualitySmall => 'Compact (JPEG 70 · up to 3000 px)';

  @override
  String get settingsQualityStandard => 'Standard (JPEG 85 · up to 3000 px)';

  @override
  String get settingsSectionGeneral => 'General';

  @override
  String get settingsSectionPrivacy => 'Privacy';

  @override
  String get settingsSectionScan => 'Scanning and export';

  @override
  String get settingsSectionStorage => 'Storage and about';

  @override
  String get settingsStorageUsed => 'Storage used';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeSystem => 'System default';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsVersion => 'Version';

  @override
  String get shellAllDocuments => 'All documents';

  @override
  String get shellDefaultDocTitlePrefix => 'Scan';

  @override
  String get shellDeleteFolder => 'Delete folder';

  @override
  String shellDeleteFolderConfirm(String name) {
    return 'Deleting \"$name\" keeps its documents in All documents.';
  }

  @override
  String get shellFolderNameHint => 'Folder name';

  @override
  String get shellFoldersHeading => 'Folders';

  @override
  String shellImportFailedFiles(String files) {
    return 'Could not import: $files';
  }

  @override
  String shellImportFailedHeic(String files, String formats) {
    return 'Could not import: $files. HEIC/HEIF is not supported yet; convert to $formats first.';
  }

  @override
  String shellImportFailedImages(String files, String formats) {
    return 'Could not import: $files. Supported formats: $formats (HEIC/HEIF is not supported yet).';
  }

  @override
  String get shellImportImages => 'Import images';

  @override
  String get shellImportPdf => 'Import PDF';

  @override
  String shellImportingProgress(int completed, int total, String name) {
    return 'Processing $completed/$total: $name';
  }

  @override
  String get shellImportingTitle => 'Importing';

  @override
  String get shellNavDocuments => 'Documents';

  @override
  String get shellNavSettings => 'Settings';

  @override
  String get shellNewFolder => 'New folder';

  @override
  String get shellNewScan => 'New scan';

  @override
  String get shellRenameFolder => 'Rename folder';

  @override
  String get shellScanCamera => 'Scan with camera';
}
