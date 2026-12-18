// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get appName => 'ScanWorkshop';

  @override
  String get captureActionAdjust => '調整';

  @override
  String get captureActionCrop => '切り抜き';

  @override
  String get captureActionDelete => '削除';

  @override
  String get captureActionRetake => '撮り直し';

  @override
  String get captureActionRotate => '回転';

  @override
  String get captureAlternatePreview => '画面が暗い場合はグレー表示を使用';

  @override
  String get captureApplyAll => 'すべてのページに適用';

  @override
  String captureApplyAllDone(int count) {
    return 'すべての $count ページに適用しました';
  }

  @override
  String get captureAutoCropped => '自動で切り抜きました。タップで調整';

  @override
  String get captureBackToCrop => '切り抜きに戻る';

  @override
  String get captureBrightness => '明るさ';

  @override
  String get captureCameraErrorBody => 'カメラの初期化に失敗しました。もう一度お試しください。';

  @override
  String get captureCameraErrorTitle => 'カメラを起動できません';

  @override
  String get captureCameraInUseBody => 'カメラを使用している他のアプリを閉じてから再試行してください。';

  @override
  String get captureCameraInUseTitle => 'カメラは他のアプリで使用中です';

  @override
  String get captureCaptureFailed => '撮影に失敗しました。もう一度お試しください。';

  @override
  String get captureCheckEdges => '輪郭を補いました。タップで確認';

  @override
  String get captureContrast => 'コントラスト';

  @override
  String get captureCropAuto => '自動検出';

  @override
  String get captureCropCornerBl => '左下の角';

  @override
  String get captureCropCornerBr => '右下の角';

  @override
  String get captureCropCornerTl => '左上の角';

  @override
  String get captureCropCornerTr => '右上の角';

  @override
  String get captureCropEdgeBottom => '下辺';

  @override
  String get captureCropEdgeLeft => '左辺';

  @override
  String get captureCropEdgeRight => '右辺';

  @override
  String get captureCropEdgeTop => '上辺';

  @override
  String get captureCropNoDocument => '輪郭が見つかりませんでした';

  @override
  String get captureCropTitle => 'ページを切り抜き';

  @override
  String get captureCropWhole => '全体';

  @override
  String get captureDiscardBody => '戻ると、撮影または編集した内容は失われます。';

  @override
  String get captureDiscardConfirm => '破棄';

  @override
  String get captureDiscardTitle => '未保存のページを破棄しますか？';

  @override
  String captureDoneCount(int count) {
    return '確認（$count）';
  }

  @override
  String get captureExposureBrighter => '露出を上げる';

  @override
  String get captureExposureDarker => '露出を下げる';

  @override
  String get captureExposureNormal => '標準露出';

  @override
  String get captureExposureUnavailable => 'このカメラでは指定の露出に変更できません';

  @override
  String get captureFilterBlackWhite => '白黒';

  @override
  String get captureFilterEnhance => 'くっきり';

  @override
  String get captureFilterGrayscale => 'グレースケール';

  @override
  String get captureFilterLighten => '明るく';

  @override
  String get captureFilterOriginal => 'オリジナル';

  @override
  String get captureFlashAuto => 'フラッシュ自動';

  @override
  String get captureFlashOff => 'フラッシュオフ';

  @override
  String get captureFlashTorch => 'ライト点灯';

  @override
  String get captureFrameLost => 'グレーの映像が途切れました';

  @override
  String get captureFullImage => '画像全体を保持。タップで切り抜き';

  @override
  String get captureHintCapturing => '撮影中…';

  @override
  String get captureHintHoldStill => '動かさずにお待ちください';

  @override
  String get captureHintInferred => '輪郭を補いました。文字が隠れていたら再撮影してください';

  @override
  String get captureHintNext => '撮影しました。次の用紙を撮影できます';

  @override
  String get captureHintPoint => '書類にカメラを向けてください';

  @override
  String get captureHintReview => '画像全体を保持。見切れや文字の隠れがあれば再撮影してください';

  @override
  String get captureHintTilt => '画像全体を保持。紙面の正面から撮るとより正確です';

  @override
  String get captureImportFailed => '写真を取り込めませんでした。同じ写真でもう一度試しますか？';

  @override
  String captureImportingProgress(int current, int total) {
    return '$current / $total ページ';
  }

  @override
  String get captureImportingTitle => 'ページの輪郭を検出中';

  @override
  String get captureKeepEditing => '編集を続ける';

  @override
  String captureLastPageTooltip(int count) {
    return '撮影した $count ページを確認';
  }

  @override
  String get captureManualFallback => '輪郭を検出できません。手動で撮影してください';

  @override
  String get captureModeAuto => '自動';

  @override
  String get captureModeManual => '手動';

  @override
  String get captureModeTooltip => '自動・手動撮影を切り替え';

  @override
  String get captureNativePreview => '通常のプレビューに戻す';

  @override
  String get captureNextPage => '次のページ';

  @override
  String get captureNoCameraBody => 'この端末で利用できるカメラがありません。';

  @override
  String get captureNoCameraTitle => 'カメラが見つかりません';

  @override
  String get captureNoFrame => 'グレーの映像を受信できません';

  @override
  String capturePageCounter(int current, int total) {
    return '$current / $total';
  }

  @override
  String get capturePermissionBody => '書類を撮影するには、システム設定でカメラへのアクセスを許可してください。';

  @override
  String get capturePermissionTitle => 'カメラの権限が必要です';

  @override
  String get capturePreviewPaused => '撮影を一時停止しました。アプリに戻ると再開します。';

  @override
  String get capturePreviousPage => '前のページ';

  @override
  String get captureRatioA4Landscape => 'A4 · 横';

  @override
  String get captureRatioA4Portrait => 'A4 · 縦';

  @override
  String get captureRatioAuto => '縦横比を自動推定';

  @override
  String get captureRatioId1Landscape => 'ID-1 · 横';

  @override
  String get captureRatioId1Portrait => 'ID-1 · 縦';

  @override
  String get captureRatioLetterLandscape => 'レター · 横';

  @override
  String get captureRatioLetterPortrait => 'レター · 縦';

  @override
  String get captureRatioWarning =>
      '斜めから撮影したため、自動推定ではページが伸びることがあります。用紙サイズを選ぶか、写真全体を残してください。';

  @override
  String get captureResetAdjust => 'リセット';

  @override
  String get captureReviewTitle => '確認と調整';

  @override
  String get captureSetProportions => '画像全体を保持。タップで用紙の縦横比を選択';

  @override
  String get captureShutterTooltip => 'ページを撮影';

  @override
  String get captureTitle => '書類を撮影';

  @override
  String get captureTooDark => '暗すぎます。レンズや照明を確認してください';

  @override
  String get captureUseEstimate => '推定値を使う';

  @override
  String get captureViewfinderOptions => 'プレビューと露出の設定';

  @override
  String get captureWaitingFrame => 'カメラ映像を待っています…';

  @override
  String get commonBack => '戻る';

  @override
  String get commonCancel => 'キャンセル';

  @override
  String get commonClose => '閉じる';

  @override
  String get commonDelete => '削除';

  @override
  String get commonDone => '完了';

  @override
  String get commonErrorGeneric => '処理を完了できませんでした。もう一度お試しください。';

  @override
  String get commonLocalOnly => 'この端末内でのみ処理';

  @override
  String get commonMore => 'その他';

  @override
  String get commonNext => '次へ';

  @override
  String get commonOk => 'OK';

  @override
  String commonPageCount(int count) {
    return '$count ページ';
  }

  @override
  String get commonRename => '名前を変更';

  @override
  String get commonRetry => '再試行';

  @override
  String get commonSave => '保存';

  @override
  String get commonShare => '共有';

  @override
  String get documentAddPages => 'ページを追加';

  @override
  String get documentDeletePage => 'ページを削除';

  @override
  String documentDeletePageConfirm(int number) {
    return '$number ページ目を削除しますか。';
  }

  @override
  String documentDeletePagesConfirm(int count) {
    return '選択した $count ページを削除しますか。';
  }

  @override
  String get documentEdit => '編集';

  @override
  String get documentEditConflict => 'このページは別の場所で変更されたため、今回の編集内容は保存されませんでした。';

  @override
  String get documentEditTitleTooltip => 'タイトルを編集';

  @override
  String get documentExport => '書き出し';

  @override
  String get documentFilterBlackWhite => '白黒';

  @override
  String get documentFilterEnhance => '補正';

  @override
  String get documentFilterGrayscale => 'グレースケール';

  @override
  String get documentFilterLighten => '明るく';

  @override
  String get documentFilterOriginal => 'オリジナル';

  @override
  String get documentInspectorActions => 'ページ操作';

  @override
  String get documentInspectorFilter => 'フィルター';

  @override
  String get documentInspectorNoText => 'テキストはまだ認識されていません';

  @override
  String get documentInspectorSize => 'サイズ';

  @override
  String get documentInspectorText => '認識テキスト';

  @override
  String get documentMoveDown => '下へ移動';

  @override
  String get documentMoveUp => '上へ移動';

  @override
  String get documentNoPages => 'このドキュメントにはページがありません';

  @override
  String get documentNotFound => 'ドキュメントが見つかりません';

  @override
  String documentPageNumber(int number) {
    return '$number ページ';
  }

  @override
  String get documentRecognizeText => 'テキスト認識';

  @override
  String get documentReorderHint => 'ドラッグしてページ順を変更';

  @override
  String get documentRotate => '回転';

  @override
  String get documentSelectPages => 'ページを選択';

  @override
  String get documentText => 'テキスト';

  @override
  String get exportCompression => 'ファイルサイズ最適化';

  @override
  String get exportCompressionBalanced => 'バランス';

  @override
  String get exportCompressionBalancedDesc => '長辺上限 2000 px・JPEG 82';

  @override
  String get exportCompressionBalancedPngDesc => '長辺上限 2000 px・可逆 PNG';

  @override
  String get exportCompressionCompact => 'コンパクト';

  @override
  String get exportCompressionCompactDesc => '長辺上限 1200 px・JPEG 68';

  @override
  String get exportCompressionCompactPngDesc => '長辺上限 1200 px・可逆 PNG';

  @override
  String get exportCompressionOriginal => 'オリジナル';

  @override
  String get exportCompressionOriginalDesc => 'リサイズなし・元の画質';

  @override
  String get exportCompressionOriginalPngDesc => 'リサイズなし・可逆 PNG';

  @override
  String get exportFailed => '書き出しを完了できませんでした。もう一度お試しください。';

  @override
  String get exportFileName => 'ファイル名';

  @override
  String get exportFileNameHint => '拡張子は不要です';

  @override
  String get exportFormat => '形式';

  @override
  String get exportFormatJpg => 'JPG';

  @override
  String get exportFormatJpgDesc => '各ページを JPG 画像として保存します';

  @override
  String get exportFormatPdf => 'PDF';

  @override
  String get exportFormatPdfDesc => 'すべてのページを 1 つの PDF にまとめます';

  @override
  String get exportFormatPng => 'PNG';

  @override
  String get exportFormatPngDesc => '各ページを可逆 PNG 画像として保存します';

  @override
  String get exportIncludeTextLayer => 'テキストレイヤーを含める（検索・コピー可）';

  @override
  String get exportInvalidFileName => 'ファイル名を入力してください';

  @override
  String get exportNoWatermark => '透かしなし';

  @override
  String exportPageCount(int count) {
    return '$count ページ';
  }

  @override
  String get exportPageSize => '用紙サイズ';

  @override
  String exportRecognising(int current, int total) {
    return '$total ページ中 $current ページを認識中';
  }

  @override
  String exportResultSummary(int count, String size) {
    return '$count ページ · $size';
  }

  @override
  String get exportSaveToFile => 'ファイルに保存';

  @override
  String get exportSaved => '保存済み';

  @override
  String get exportShare => '共有';

  @override
  String get exportTextLayerHint => '未認識のページは先にこの端末で認識します';

  @override
  String get exportTitle => '書き出し';

  @override
  String get exportWorking => '書き出し中…';

  @override
  String get libraryClearSearch => '検索をクリア';

  @override
  String libraryDeleteDocConfirm(String title) {
    return '「$title」を削除しますか。この操作は取り消せません。';
  }

  @override
  String libraryDeleteDocsConfirm(int count) {
    return '選択した $count 件のドキュメントを削除しますか。この操作は取り消せません。';
  }

  @override
  String get libraryDocTitleHint => 'ドキュメント名';

  @override
  String get libraryEmptyBody => 'カメラでスキャン、画像の読み込み、PDFの読み込みの3通りでドキュメントを追加できます。';

  @override
  String get libraryEmptyFolderBody => '新規スキャンするか、既存のドキュメントをここへ移動してください。';

  @override
  String get libraryEmptyFolderTitle => 'このフォルダは空です';

  @override
  String get libraryEmptyTitle => 'ドキュメントはまだありません';

  @override
  String get libraryExport => '書き出し';

  @override
  String get libraryMoveToFolder => 'フォルダへ移動';

  @override
  String get libraryMultiSelect => 'ドキュメントを選択';

  @override
  String get libraryNoFolder => 'フォルダなし（すべてのドキュメント）';

  @override
  String get libraryOpenSettings => '設定を開く';

  @override
  String get libraryRenameDocTitle => 'ドキュメント名を変更';

  @override
  String get librarySearchEmptyBody => '別のキーワードを試すか、検索条件をクリアしてください。';

  @override
  String get librarySearchEmptyTitle => '一致するドキュメントがありません';

  @override
  String get librarySearchHint => 'タイトルや認識テキストを検索';

  @override
  String get librarySelectAll => 'すべて選択';

  @override
  String librarySelectedCount(int count) {
    return '$count 件選択中';
  }

  @override
  String get librarySort => '並べ替え';

  @override
  String get librarySortCreated => '作成日時順';

  @override
  String get librarySortTitle => 'タイトル順';

  @override
  String get librarySortUpdated => '更新日時順';

  @override
  String get libraryTitle => 'すべてのドキュメント';

  @override
  String libraryToday(String time) {
    return '今日 $time';
  }

  @override
  String get libraryViewGrid => 'グリッド表示';

  @override
  String get libraryViewList => 'リスト表示';

  @override
  String libraryYesterday(String time) {
    return '昨日 $time';
  }

  @override
  String get ocrCopiedAll => 'すべての文字をコピーしました';

  @override
  String get ocrCopiedPage => 'ページの文字をコピーしました';

  @override
  String get ocrCopyAll => 'すべてコピー';

  @override
  String get ocrCopyPage => 'このページをコピー';

  @override
  String get ocrEmptyPage => 'このページではまだ文字が認識されていません';

  @override
  String get ocrFailed => '文字認識を完了できませんでした。もう一度お試しください。';

  @override
  String get ocrNoModelsBody => 'このビルドには文字認識モデルが含まれていないため、文字を認識できません。';

  @override
  String get ocrNoModelsTitle => 'このビルドには認識モデルがありません';

  @override
  String ocrPageLabel(int number) {
    return '$number ページ';
  }

  @override
  String get ocrRecogniseAgain => '再認識';

  @override
  String ocrRecognising(int current, int total) {
    return '$total ページ中 $current ページを認識中';
  }

  @override
  String get ocrTitle => '文字認識';

  @override
  String get ocrToolDesc => '画像を撮影または読み込んで文字を認識します';

  @override
  String get ocrToolPickImages => '画像を選択';

  @override
  String get ocrToolTitle => '画像を文字に変換';

  @override
  String get ocrToolUseCamera => '写真を撮る';

  @override
  String get settingsAutoOcr => 'スキャン後に自動でテキスト認識';

  @override
  String get settingsAutoOcrSubtitle => 'スキャン後に端末内で文字を抽出し、検索や書き出しに利用します';

  @override
  String get settingsCaptureResolution => '撮影解像度';

  @override
  String get settingsCaptureResolutionCompact => '省容量（720p・1280×720）';

  @override
  String get settingsCaptureResolutionHigh => '高画質（最大 4K・3840×2160、非対応時は自動調整）';

  @override
  String get settingsCaptureResolutionStandard => '標準（1080p・1920×1080）';

  @override
  String get settingsDefaultFilter => 'デフォルトフィルター';

  @override
  String get settingsDefaultPdfPageSize => 'デフォルトPDF用紙サイズ';

  @override
  String get settingsJpegQuality => '保存ページの画質';

  @override
  String get settingsLanguage => '言語';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsLanguageJa => '日本語';

  @override
  String get settingsLanguageSystem => 'システムに従う';

  @override
  String get settingsLanguageZh => '简体中文';

  @override
  String get settingsLicenses => 'オープンソースライセンス';

  @override
  String get settingsPageSizeFitImage => '画像に合わせる';

  @override
  String get settingsPrivacyBody =>
      'スキャン、画像処理、文字認識、書き出しはすべてこの端末内で完結します。アカウント不要、広告なし、利用データの収集も行いません。';

  @override
  String get settingsQualityHigh => '高画質（JPEG 92・長辺上限 3000 px）';

  @override
  String get settingsQualitySmall => '省容量（JPEG 70・長辺上限 3000 px）';

  @override
  String get settingsQualityStandard => '標準（JPEG 85・長辺上限 3000 px）';

  @override
  String get settingsSectionGeneral => '一般';

  @override
  String get settingsSectionPrivacy => 'プライバシー';

  @override
  String get settingsSectionScan => 'スキャンと書き出し';

  @override
  String get settingsSectionStorage => 'ストレージと情報';

  @override
  String get settingsStorageUsed => '使用中のストレージ';

  @override
  String get settingsTheme => 'テーマ';

  @override
  String get settingsThemeDark => 'ダーク';

  @override
  String get settingsThemeLight => 'ライト';

  @override
  String get settingsThemeSystem => 'システムに従う';

  @override
  String get settingsTitle => '設定';

  @override
  String get settingsVersion => 'バージョン';

  @override
  String get shellAllDocuments => 'すべてのドキュメント';

  @override
  String get shellDefaultDocTitlePrefix => 'スキャン';

  @override
  String get shellDeleteFolder => 'フォルダを削除';

  @override
  String shellDeleteFolderConfirm(String name) {
    return '「$name」を削除しても、中のドキュメントは「すべてのドキュメント」に残ります。';
  }

  @override
  String get shellFolderNameHint => 'フォルダ名';

  @override
  String get shellFoldersHeading => 'フォルダ';

  @override
  String shellImportFailedFiles(String files) {
    return '読み込めなかったファイル：$files';
  }

  @override
  String shellImportFailedHeic(String files, String formats) {
    return '読み込めなかったファイル：$files。HEIC/HEIF 形式には未対応のため、$formats に変換してから読み込んでください。';
  }

  @override
  String shellImportFailedImages(String files, String formats) {
    return '読み込めなかったファイル：$files。対応形式：$formats（HEIC/HEIF は未対応）。';
  }

  @override
  String get shellImportImages => '画像を読み込む';

  @override
  String get shellImportPdf => 'PDFを読み込む';

  @override
  String shellImportingProgress(int completed, int total, String name) {
    return '処理中 $completed/$total：$name';
  }

  @override
  String get shellImportingTitle => '読み込み中';

  @override
  String get shellNavDocuments => 'ドキュメント';

  @override
  String get shellNavSettings => '設定';

  @override
  String get shellNewFolder => '新規フォルダ';

  @override
  String get shellNewScan => '新規スキャン';

  @override
  String get shellRenameFolder => 'フォルダ名を変更';

  @override
  String get shellScanCamera => 'カメラでスキャン';
}
