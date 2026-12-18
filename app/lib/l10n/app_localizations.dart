import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ja.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ja'),
    Locale('zh'),
  ];

  /// No description provided for @appName.
  ///
  /// In zh, this message translates to:
  /// **'扫描工坊'**
  String get appName;

  /// No description provided for @captureActionAdjust.
  ///
  /// In zh, this message translates to:
  /// **'调节'**
  String get captureActionAdjust;

  /// No description provided for @captureActionCrop.
  ///
  /// In zh, this message translates to:
  /// **'裁切'**
  String get captureActionCrop;

  /// No description provided for @captureActionDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get captureActionDelete;

  /// No description provided for @captureActionRetake.
  ///
  /// In zh, this message translates to:
  /// **'重拍'**
  String get captureActionRetake;

  /// No description provided for @captureActionRotate.
  ///
  /// In zh, this message translates to:
  /// **'旋转'**
  String get captureActionRotate;

  /// No description provided for @captureAlternatePreview.
  ///
  /// In zh, this message translates to:
  /// **'黑屏时使用实时灰度取景'**
  String get captureAlternatePreview;

  /// No description provided for @captureApplyAll.
  ///
  /// In zh, this message translates to:
  /// **'应用到全部页面'**
  String get captureApplyAll;

  /// No description provided for @captureApplyAllDone.
  ///
  /// In zh, this message translates to:
  /// **'已应用到全部 {count} 页'**
  String captureApplyAllDone(int count);

  /// No description provided for @captureAutoCropped.
  ///
  /// In zh, this message translates to:
  /// **'已自动裁切，点按调整'**
  String get captureAutoCropped;

  /// No description provided for @captureBackToCrop.
  ///
  /// In zh, this message translates to:
  /// **'返回裁切'**
  String get captureBackToCrop;

  /// No description provided for @captureBrightness.
  ///
  /// In zh, this message translates to:
  /// **'亮度'**
  String get captureBrightness;

  /// No description provided for @captureCameraErrorBody.
  ///
  /// In zh, this message translates to:
  /// **'相机初始化失败，请重试。'**
  String get captureCameraErrorBody;

  /// No description provided for @captureCameraErrorTitle.
  ///
  /// In zh, this message translates to:
  /// **'无法启动相机'**
  String get captureCameraErrorTitle;

  /// No description provided for @captureCameraInUseBody.
  ///
  /// In zh, this message translates to:
  /// **'请关闭正在使用相机的应用后重试。'**
  String get captureCameraInUseBody;

  /// No description provided for @captureCameraInUseTitle.
  ///
  /// In zh, this message translates to:
  /// **'相机正被其他应用占用'**
  String get captureCameraInUseTitle;

  /// No description provided for @captureCaptureFailed.
  ///
  /// In zh, this message translates to:
  /// **'拍摄失败，请重试'**
  String get captureCaptureFailed;

  /// No description provided for @captureCheckEdges.
  ///
  /// In zh, this message translates to:
  /// **'已补全边框，点按核对'**
  String get captureCheckEdges;

  /// No description provided for @captureContrast.
  ///
  /// In zh, this message translates to:
  /// **'对比度'**
  String get captureContrast;

  /// No description provided for @captureCropAuto.
  ///
  /// In zh, this message translates to:
  /// **'自动识别'**
  String get captureCropAuto;

  /// No description provided for @captureCropCornerBl.
  ///
  /// In zh, this message translates to:
  /// **'左下角'**
  String get captureCropCornerBl;

  /// No description provided for @captureCropCornerBr.
  ///
  /// In zh, this message translates to:
  /// **'右下角'**
  String get captureCropCornerBr;

  /// No description provided for @captureCropCornerTl.
  ///
  /// In zh, this message translates to:
  /// **'左上角'**
  String get captureCropCornerTl;

  /// No description provided for @captureCropCornerTr.
  ///
  /// In zh, this message translates to:
  /// **'右上角'**
  String get captureCropCornerTr;

  /// No description provided for @captureCropEdgeBottom.
  ///
  /// In zh, this message translates to:
  /// **'下边缘'**
  String get captureCropEdgeBottom;

  /// No description provided for @captureCropEdgeLeft.
  ///
  /// In zh, this message translates to:
  /// **'左边缘'**
  String get captureCropEdgeLeft;

  /// No description provided for @captureCropEdgeRight.
  ///
  /// In zh, this message translates to:
  /// **'右边缘'**
  String get captureCropEdgeRight;

  /// No description provided for @captureCropEdgeTop.
  ///
  /// In zh, this message translates to:
  /// **'上边缘'**
  String get captureCropEdgeTop;

  /// No description provided for @captureCropNoDocument.
  ///
  /// In zh, this message translates to:
  /// **'未找到明确边界，保持当前选区'**
  String get captureCropNoDocument;

  /// No description provided for @captureCropTitle.
  ///
  /// In zh, this message translates to:
  /// **'裁切页面'**
  String get captureCropTitle;

  /// No description provided for @captureCropWhole.
  ///
  /// In zh, this message translates to:
  /// **'整页'**
  String get captureCropWhole;

  /// No description provided for @captureDiscardBody.
  ///
  /// In zh, this message translates to:
  /// **'返回将丢弃当前拍摄或修改的内容。'**
  String get captureDiscardBody;

  /// No description provided for @captureDiscardConfirm.
  ///
  /// In zh, this message translates to:
  /// **'放弃'**
  String get captureDiscardConfirm;

  /// No description provided for @captureDiscardTitle.
  ///
  /// In zh, this message translates to:
  /// **'放弃未保存的页面？'**
  String get captureDiscardTitle;

  /// No description provided for @captureDoneCount.
  ///
  /// In zh, this message translates to:
  /// **'复核（{count}）'**
  String captureDoneCount(int count);

  /// No description provided for @captureExposureBrighter.
  ///
  /// In zh, this message translates to:
  /// **'提高曝光'**
  String get captureExposureBrighter;

  /// No description provided for @captureExposureDarker.
  ///
  /// In zh, this message translates to:
  /// **'降低曝光'**
  String get captureExposureDarker;

  /// No description provided for @captureExposureNormal.
  ///
  /// In zh, this message translates to:
  /// **'标准曝光'**
  String get captureExposureNormal;

  /// No description provided for @captureExposureUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'此相机无法调整到该曝光值'**
  String get captureExposureUnavailable;

  /// No description provided for @captureFilterBlackWhite.
  ///
  /// In zh, this message translates to:
  /// **'黑白'**
  String get captureFilterBlackWhite;

  /// No description provided for @captureFilterEnhance.
  ///
  /// In zh, this message translates to:
  /// **'增强'**
  String get captureFilterEnhance;

  /// No description provided for @captureFilterGrayscale.
  ///
  /// In zh, this message translates to:
  /// **'灰度'**
  String get captureFilterGrayscale;

  /// No description provided for @captureFilterLighten.
  ///
  /// In zh, this message translates to:
  /// **'提亮'**
  String get captureFilterLighten;

  /// No description provided for @captureFilterOriginal.
  ///
  /// In zh, this message translates to:
  /// **'原图'**
  String get captureFilterOriginal;

  /// No description provided for @captureFlashAuto.
  ///
  /// In zh, this message translates to:
  /// **'自动闪光灯'**
  String get captureFlashAuto;

  /// No description provided for @captureFlashOff.
  ///
  /// In zh, this message translates to:
  /// **'闪光灯关闭'**
  String get captureFlashOff;

  /// No description provided for @captureFlashTorch.
  ///
  /// In zh, this message translates to:
  /// **'常亮补光'**
  String get captureFlashTorch;

  /// No description provided for @captureFrameLost.
  ///
  /// In zh, this message translates to:
  /// **'灰度画面已中断'**
  String get captureFrameLost;

  /// No description provided for @captureFullImage.
  ///
  /// In zh, this message translates to:
  /// **'已保留整图，点按裁切'**
  String get captureFullImage;

  /// No description provided for @captureHintCapturing.
  ///
  /// In zh, this message translates to:
  /// **'正在拍摄…'**
  String get captureHintCapturing;

  /// No description provided for @captureHintHoldStill.
  ///
  /// In zh, this message translates to:
  /// **'保持稳定，即将自动拍摄'**
  String get captureHintHoldStill;

  /// No description provided for @captureHintInferred.
  ///
  /// In zh, this message translates to:
  /// **'已补全边框。正文被挡请重拍'**
  String get captureHintInferred;

  /// No description provided for @captureHintNext.
  ///
  /// In zh, this message translates to:
  /// **'已收好，可继续拍下一张'**
  String get captureHintNext;

  /// No description provided for @captureHintPoint.
  ///
  /// In zh, this message translates to:
  /// **'对准纸张或文档'**
  String get captureHintPoint;

  /// No description provided for @captureHintReview.
  ///
  /// In zh, this message translates to:
  /// **'已保留整图。缺边或挡字请重拍'**
  String get captureHintReview;

  /// No description provided for @captureHintTilt.
  ///
  /// In zh, this message translates to:
  /// **'斜拍已保留整图。正对纸面拍更准'**
  String get captureHintTilt;

  /// No description provided for @captureImportFailed.
  ///
  /// In zh, this message translates to:
  /// **'照片已拍下，但导入失败。要用这张照片重试吗？'**
  String get captureImportFailed;

  /// No description provided for @captureImportingProgress.
  ///
  /// In zh, this message translates to:
  /// **'第 {current} / {total} 页'**
  String captureImportingProgress(int current, int total);

  /// No description provided for @captureImportingTitle.
  ///
  /// In zh, this message translates to:
  /// **'正在识别页面边界'**
  String get captureImportingTitle;

  /// No description provided for @captureKeepEditing.
  ///
  /// In zh, this message translates to:
  /// **'继续编辑'**
  String get captureKeepEditing;

  /// No description provided for @captureLastPageTooltip.
  ///
  /// In zh, this message translates to:
  /// **'查看已拍摄的 {count} 页'**
  String captureLastPageTooltip(int count);

  /// No description provided for @captureManualFallback.
  ///
  /// In zh, this message translates to:
  /// **'实时找边不可用，请手动拍摄'**
  String get captureManualFallback;

  /// No description provided for @captureModeAuto.
  ///
  /// In zh, this message translates to:
  /// **'自动拍摄'**
  String get captureModeAuto;

  /// No description provided for @captureModeManual.
  ///
  /// In zh, this message translates to:
  /// **'手动拍摄'**
  String get captureModeManual;

  /// No description provided for @captureModeTooltip.
  ///
  /// In zh, this message translates to:
  /// **'切换自动或手动拍摄'**
  String get captureModeTooltip;

  /// No description provided for @captureNativePreview.
  ///
  /// In zh, this message translates to:
  /// **'切回普通取景'**
  String get captureNativePreview;

  /// No description provided for @captureNextPage.
  ///
  /// In zh, this message translates to:
  /// **'下一页'**
  String get captureNextPage;

  /// No description provided for @captureNoCameraBody.
  ///
  /// In zh, this message translates to:
  /// **'当前设备没有可用的相机。'**
  String get captureNoCameraBody;

  /// No description provided for @captureNoCameraTitle.
  ///
  /// In zh, this message translates to:
  /// **'未检测到可用相机'**
  String get captureNoCameraTitle;

  /// No description provided for @captureNoFrame.
  ///
  /// In zh, this message translates to:
  /// **'没有收到灰度画面'**
  String get captureNoFrame;

  /// No description provided for @capturePageCounter.
  ///
  /// In zh, this message translates to:
  /// **'{current} / {total}'**
  String capturePageCounter(int current, int total);

  /// No description provided for @capturePermissionBody.
  ///
  /// In zh, this message translates to:
  /// **'请在系统设置中允许访问相机，以便拍摄文档。'**
  String get capturePermissionBody;

  /// No description provided for @capturePermissionTitle.
  ///
  /// In zh, this message translates to:
  /// **'需要相机权限'**
  String get capturePermissionTitle;

  /// No description provided for @capturePreviewPaused.
  ///
  /// In zh, this message translates to:
  /// **'取景已暂停，回到应用后会自动恢复。'**
  String get capturePreviewPaused;

  /// No description provided for @capturePreviousPage.
  ///
  /// In zh, this message translates to:
  /// **'上一页'**
  String get capturePreviousPage;

  /// No description provided for @captureRatioA4Landscape.
  ///
  /// In zh, this message translates to:
  /// **'A4 · 横向'**
  String get captureRatioA4Landscape;

  /// No description provided for @captureRatioA4Portrait.
  ///
  /// In zh, this message translates to:
  /// **'A4 · 纵向'**
  String get captureRatioA4Portrait;

  /// No description provided for @captureRatioAuto.
  ///
  /// In zh, this message translates to:
  /// **'自动宽高比'**
  String get captureRatioAuto;

  /// No description provided for @captureRatioId1Landscape.
  ///
  /// In zh, this message translates to:
  /// **'ID-1 · 横向'**
  String get captureRatioId1Landscape;

  /// No description provided for @captureRatioId1Portrait.
  ///
  /// In zh, this message translates to:
  /// **'ID-1 · 纵向'**
  String get captureRatioId1Portrait;

  /// No description provided for @captureRatioLetterLandscape.
  ///
  /// In zh, this message translates to:
  /// **'美式信纸 · 横向'**
  String get captureRatioLetterLandscape;

  /// No description provided for @captureRatioLetterPortrait.
  ///
  /// In zh, this message translates to:
  /// **'美式信纸 · 纵向'**
  String get captureRatioLetterPortrait;

  /// No description provided for @captureRatioWarning.
  ///
  /// In zh, this message translates to:
  /// **'斜拍时，自动估算可能拉伸页面。知道纸张尺寸就选对应比例，不确定可以选「整页」保留原图。'**
  String get captureRatioWarning;

  /// No description provided for @captureResetAdjust.
  ///
  /// In zh, this message translates to:
  /// **'重置'**
  String get captureResetAdjust;

  /// No description provided for @captureReviewTitle.
  ///
  /// In zh, this message translates to:
  /// **'预览与调整'**
  String get captureReviewTitle;

  /// No description provided for @captureSetProportions.
  ///
  /// In zh, this message translates to:
  /// **'已保留整图，点按选择纸张比例'**
  String get captureSetProportions;

  /// No description provided for @captureShutterTooltip.
  ///
  /// In zh, this message translates to:
  /// **'拍摄一页'**
  String get captureShutterTooltip;

  /// No description provided for @captureTitle.
  ///
  /// In zh, this message translates to:
  /// **'拍摄文档'**
  String get captureTitle;

  /// No description provided for @captureTooDark.
  ///
  /// In zh, this message translates to:
  /// **'画面过暗，请检查镜头或补光'**
  String get captureTooDark;

  /// No description provided for @captureUseEstimate.
  ///
  /// In zh, this message translates to:
  /// **'仍用估算比例'**
  String get captureUseEstimate;

  /// No description provided for @captureViewfinderOptions.
  ///
  /// In zh, this message translates to:
  /// **'取景与曝光选项'**
  String get captureViewfinderOptions;

  /// No description provided for @captureWaitingFrame.
  ///
  /// In zh, this message translates to:
  /// **'等待相机画面…'**
  String get captureWaitingFrame;

  /// No description provided for @commonBack.
  ///
  /// In zh, this message translates to:
  /// **'返回'**
  String get commonBack;

  /// No description provided for @commonCancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get commonCancel;

  /// No description provided for @commonClose.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get commonClose;

  /// No description provided for @commonDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get commonDelete;

  /// No description provided for @commonDone.
  ///
  /// In zh, this message translates to:
  /// **'完成'**
  String get commonDone;

  /// No description provided for @commonErrorGeneric.
  ///
  /// In zh, this message translates to:
  /// **'操作没有完成，请重试'**
  String get commonErrorGeneric;

  /// No description provided for @commonLocalOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅在本机处理'**
  String get commonLocalOnly;

  /// No description provided for @commonMore.
  ///
  /// In zh, this message translates to:
  /// **'更多'**
  String get commonMore;

  /// No description provided for @commonNext.
  ///
  /// In zh, this message translates to:
  /// **'下一步'**
  String get commonNext;

  /// No description provided for @commonOk.
  ///
  /// In zh, this message translates to:
  /// **'好'**
  String get commonOk;

  /// No description provided for @commonPageCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 页'**
  String commonPageCount(int count);

  /// No description provided for @commonRename.
  ///
  /// In zh, this message translates to:
  /// **'重命名'**
  String get commonRename;

  /// No description provided for @commonRetry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get commonRetry;

  /// No description provided for @commonSave.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get commonSave;

  /// No description provided for @commonShare.
  ///
  /// In zh, this message translates to:
  /// **'分享'**
  String get commonShare;

  /// No description provided for @documentAddPages.
  ///
  /// In zh, this message translates to:
  /// **'添加页面'**
  String get documentAddPages;

  /// No description provided for @documentDeletePage.
  ///
  /// In zh, this message translates to:
  /// **'删除页面'**
  String get documentDeletePage;

  /// No description provided for @documentDeletePageConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定删除第 {number} 页？'**
  String documentDeletePageConfirm(int number);

  /// No description provided for @documentDeletePagesConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定删除选中的 {count} 页？'**
  String documentDeletePagesConfirm(int count);

  /// No description provided for @documentEdit.
  ///
  /// In zh, this message translates to:
  /// **'编辑'**
  String get documentEdit;

  /// No description provided for @documentEditConflict.
  ///
  /// In zh, this message translates to:
  /// **'页面已在别处更改，本次编辑未保存。'**
  String get documentEditConflict;

  /// No description provided for @documentEditTitleTooltip.
  ///
  /// In zh, this message translates to:
  /// **'编辑文档标题'**
  String get documentEditTitleTooltip;

  /// No description provided for @documentExport.
  ///
  /// In zh, this message translates to:
  /// **'导出'**
  String get documentExport;

  /// No description provided for @documentFilterBlackWhite.
  ///
  /// In zh, this message translates to:
  /// **'黑白'**
  String get documentFilterBlackWhite;

  /// No description provided for @documentFilterEnhance.
  ///
  /// In zh, this message translates to:
  /// **'增强'**
  String get documentFilterEnhance;

  /// No description provided for @documentFilterGrayscale.
  ///
  /// In zh, this message translates to:
  /// **'灰度'**
  String get documentFilterGrayscale;

  /// No description provided for @documentFilterLighten.
  ///
  /// In zh, this message translates to:
  /// **'提亮'**
  String get documentFilterLighten;

  /// No description provided for @documentFilterOriginal.
  ///
  /// In zh, this message translates to:
  /// **'原图'**
  String get documentFilterOriginal;

  /// No description provided for @documentInspectorActions.
  ///
  /// In zh, this message translates to:
  /// **'页面操作'**
  String get documentInspectorActions;

  /// No description provided for @documentInspectorFilter.
  ///
  /// In zh, this message translates to:
  /// **'滤镜'**
  String get documentInspectorFilter;

  /// No description provided for @documentInspectorNoText.
  ///
  /// In zh, this message translates to:
  /// **'尚未识别文本'**
  String get documentInspectorNoText;

  /// No description provided for @documentInspectorSize.
  ///
  /// In zh, this message translates to:
  /// **'尺寸'**
  String get documentInspectorSize;

  /// No description provided for @documentInspectorText.
  ///
  /// In zh, this message translates to:
  /// **'识别文本'**
  String get documentInspectorText;

  /// No description provided for @documentMoveDown.
  ///
  /// In zh, this message translates to:
  /// **'下移一页'**
  String get documentMoveDown;

  /// No description provided for @documentMoveUp.
  ///
  /// In zh, this message translates to:
  /// **'上移一页'**
  String get documentMoveUp;

  /// No description provided for @documentNoPages.
  ///
  /// In zh, this message translates to:
  /// **'这份文档还没有页面'**
  String get documentNoPages;

  /// No description provided for @documentNotFound.
  ///
  /// In zh, this message translates to:
  /// **'找不到这份文档'**
  String get documentNotFound;

  /// No description provided for @documentPageNumber.
  ///
  /// In zh, this message translates to:
  /// **'第 {number} 页'**
  String documentPageNumber(int number);

  /// No description provided for @documentRecognizeText.
  ///
  /// In zh, this message translates to:
  /// **'识别文本'**
  String get documentRecognizeText;

  /// No description provided for @documentReorderHint.
  ///
  /// In zh, this message translates to:
  /// **'拖动页面可调整顺序'**
  String get documentReorderHint;

  /// No description provided for @documentRotate.
  ///
  /// In zh, this message translates to:
  /// **'旋转'**
  String get documentRotate;

  /// No description provided for @documentSelectPages.
  ///
  /// In zh, this message translates to:
  /// **'选择页面'**
  String get documentSelectPages;

  /// No description provided for @documentText.
  ///
  /// In zh, this message translates to:
  /// **'文本'**
  String get documentText;

  /// No description provided for @exportCompression.
  ///
  /// In zh, this message translates to:
  /// **'文档瘦身'**
  String get exportCompression;

  /// No description provided for @exportCompressionBalanced.
  ///
  /// In zh, this message translates to:
  /// **'均衡'**
  String get exportCompressionBalanced;

  /// No description provided for @exportCompressionBalancedDesc.
  ///
  /// In zh, this message translates to:
  /// **'长边上限 2000 px · JPEG 82'**
  String get exportCompressionBalancedDesc;

  /// No description provided for @exportCompressionBalancedPngDesc.
  ///
  /// In zh, this message translates to:
  /// **'长边上限 2000 px · 无损 PNG'**
  String get exportCompressionBalancedPngDesc;

  /// No description provided for @exportCompressionCompact.
  ///
  /// In zh, this message translates to:
  /// **'紧凑'**
  String get exportCompressionCompact;

  /// No description provided for @exportCompressionCompactDesc.
  ///
  /// In zh, this message translates to:
  /// **'长边上限 1200 px · JPEG 68'**
  String get exportCompressionCompactDesc;

  /// No description provided for @exportCompressionCompactPngDesc.
  ///
  /// In zh, this message translates to:
  /// **'长边上限 1200 px · 无损 PNG'**
  String get exportCompressionCompactPngDesc;

  /// No description provided for @exportCompressionOriginal.
  ///
  /// In zh, this message translates to:
  /// **'原始'**
  String get exportCompressionOriginal;

  /// No description provided for @exportCompressionOriginalDesc.
  ///
  /// In zh, this message translates to:
  /// **'不缩放 · 保留原画质'**
  String get exportCompressionOriginalDesc;

  /// No description provided for @exportCompressionOriginalPngDesc.
  ///
  /// In zh, this message translates to:
  /// **'不缩放 · 无损 PNG'**
  String get exportCompressionOriginalPngDesc;

  /// No description provided for @exportFailed.
  ///
  /// In zh, this message translates to:
  /// **'导出没有完成，请重试'**
  String get exportFailed;

  /// No description provided for @exportFileName.
  ///
  /// In zh, this message translates to:
  /// **'文件名'**
  String get exportFileName;

  /// No description provided for @exportFileNameHint.
  ///
  /// In zh, this message translates to:
  /// **'不需要填写扩展名'**
  String get exportFileNameHint;

  /// No description provided for @exportFormat.
  ///
  /// In zh, this message translates to:
  /// **'格式'**
  String get exportFormat;

  /// No description provided for @exportFormatJpg.
  ///
  /// In zh, this message translates to:
  /// **'JPG'**
  String get exportFormatJpg;

  /// No description provided for @exportFormatJpgDesc.
  ///
  /// In zh, this message translates to:
  /// **'每页保存为一张 JPG 图片'**
  String get exportFormatJpgDesc;

  /// No description provided for @exportFormatPdf.
  ///
  /// In zh, this message translates to:
  /// **'PDF'**
  String get exportFormatPdf;

  /// No description provided for @exportFormatPdfDesc.
  ///
  /// In zh, this message translates to:
  /// **'全部页面合成一个 PDF'**
  String get exportFormatPdfDesc;

  /// No description provided for @exportFormatPng.
  ///
  /// In zh, this message translates to:
  /// **'PNG'**
  String get exportFormatPng;

  /// No description provided for @exportFormatPngDesc.
  ///
  /// In zh, this message translates to:
  /// **'每页保存为一张无损 PNG 图片'**
  String get exportFormatPngDesc;

  /// No description provided for @exportIncludeTextLayer.
  ///
  /// In zh, this message translates to:
  /// **'包含文字层（可搜索、可复制）'**
  String get exportIncludeTextLayer;

  /// No description provided for @exportInvalidFileName.
  ///
  /// In zh, this message translates to:
  /// **'请输入文件名'**
  String get exportInvalidFileName;

  /// No description provided for @exportNoWatermark.
  ///
  /// In zh, this message translates to:
  /// **'不加水印'**
  String get exportNoWatermark;

  /// No description provided for @exportPageCount.
  ///
  /// In zh, this message translates to:
  /// **'共 {count} 页'**
  String exportPageCount(int count);

  /// No description provided for @exportPageSize.
  ///
  /// In zh, this message translates to:
  /// **'纸张大小'**
  String get exportPageSize;

  /// No description provided for @exportRecognising.
  ///
  /// In zh, this message translates to:
  /// **'正在识别第 {current} / {total} 页'**
  String exportRecognising(int current, int total);

  /// No description provided for @exportResultSummary.
  ///
  /// In zh, this message translates to:
  /// **'{count} 页 · {size}'**
  String exportResultSummary(int count, String size);

  /// No description provided for @exportSaveToFile.
  ///
  /// In zh, this message translates to:
  /// **'保存到文件'**
  String get exportSaveToFile;

  /// No description provided for @exportSaved.
  ///
  /// In zh, this message translates to:
  /// **'已保存'**
  String get exportSaved;

  /// No description provided for @exportShare.
  ///
  /// In zh, this message translates to:
  /// **'分享'**
  String get exportShare;

  /// No description provided for @exportTextLayerHint.
  ///
  /// In zh, this message translates to:
  /// **'缺少文字时会先在本机识别'**
  String get exportTextLayerHint;

  /// No description provided for @exportTitle.
  ///
  /// In zh, this message translates to:
  /// **'导出'**
  String get exportTitle;

  /// No description provided for @exportWorking.
  ///
  /// In zh, this message translates to:
  /// **'正在导出…'**
  String get exportWorking;

  /// No description provided for @libraryClearSearch.
  ///
  /// In zh, this message translates to:
  /// **'清除搜索'**
  String get libraryClearSearch;

  /// No description provided for @libraryDeleteDocConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定删除“{title}”？此操作不可撤销。'**
  String libraryDeleteDocConfirm(String title);

  /// No description provided for @libraryDeleteDocsConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定删除选中的 {count} 份文档？此操作不可撤销。'**
  String libraryDeleteDocsConfirm(int count);

  /// No description provided for @libraryDocTitleHint.
  ///
  /// In zh, this message translates to:
  /// **'文档标题'**
  String get libraryDocTitleHint;

  /// No description provided for @libraryEmptyBody.
  ///
  /// In zh, this message translates to:
  /// **'你可以用三种方式添加文档：拍照扫描、导入图片或导入 PDF。'**
  String get libraryEmptyBody;

  /// No description provided for @libraryEmptyFolderBody.
  ///
  /// In zh, this message translates to:
  /// **'新建扫描或将已有文档移动到这里。'**
  String get libraryEmptyFolderBody;

  /// No description provided for @libraryEmptyFolderTitle.
  ///
  /// In zh, this message translates to:
  /// **'这个文件夹还是空的'**
  String get libraryEmptyFolderTitle;

  /// No description provided for @libraryEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'还没有文档'**
  String get libraryEmptyTitle;

  /// No description provided for @libraryExport.
  ///
  /// In zh, this message translates to:
  /// **'导出'**
  String get libraryExport;

  /// No description provided for @libraryMoveToFolder.
  ///
  /// In zh, this message translates to:
  /// **'移动到文件夹'**
  String get libraryMoveToFolder;

  /// No description provided for @libraryMultiSelect.
  ///
  /// In zh, this message translates to:
  /// **'选择文档'**
  String get libraryMultiSelect;

  /// No description provided for @libraryNoFolder.
  ///
  /// In zh, this message translates to:
  /// **'移出文件夹（全部文档）'**
  String get libraryNoFolder;

  /// No description provided for @libraryOpenSettings.
  ///
  /// In zh, this message translates to:
  /// **'打开设置'**
  String get libraryOpenSettings;

  /// No description provided for @libraryRenameDocTitle.
  ///
  /// In zh, this message translates to:
  /// **'重命名文档'**
  String get libraryRenameDocTitle;

  /// No description provided for @librarySearchEmptyBody.
  ///
  /// In zh, this message translates to:
  /// **'试试更换关键词，或清空搜索条件。'**
  String get librarySearchEmptyBody;

  /// No description provided for @librarySearchEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'没有找到匹配的文档'**
  String get librarySearchEmptyTitle;

  /// No description provided for @librarySearchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索标题或识别文本'**
  String get librarySearchHint;

  /// No description provided for @librarySelectAll.
  ///
  /// In zh, this message translates to:
  /// **'全选'**
  String get librarySelectAll;

  /// No description provided for @librarySelectedCount.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count} 项'**
  String librarySelectedCount(int count);

  /// No description provided for @librarySort.
  ///
  /// In zh, this message translates to:
  /// **'排序'**
  String get librarySort;

  /// No description provided for @librarySortCreated.
  ///
  /// In zh, this message translates to:
  /// **'按创建时间'**
  String get librarySortCreated;

  /// No description provided for @librarySortTitle.
  ///
  /// In zh, this message translates to:
  /// **'按标题'**
  String get librarySortTitle;

  /// No description provided for @librarySortUpdated.
  ///
  /// In zh, this message translates to:
  /// **'按最近修改'**
  String get librarySortUpdated;

  /// No description provided for @libraryTitle.
  ///
  /// In zh, this message translates to:
  /// **'全部文档'**
  String get libraryTitle;

  /// No description provided for @libraryToday.
  ///
  /// In zh, this message translates to:
  /// **'今天 {time}'**
  String libraryToday(String time);

  /// No description provided for @libraryViewGrid.
  ///
  /// In zh, this message translates to:
  /// **'网格视图'**
  String get libraryViewGrid;

  /// No description provided for @libraryViewList.
  ///
  /// In zh, this message translates to:
  /// **'列表视图'**
  String get libraryViewList;

  /// No description provided for @libraryYesterday.
  ///
  /// In zh, this message translates to:
  /// **'昨天 {time}'**
  String libraryYesterday(String time);

  /// No description provided for @ocrCopiedAll.
  ///
  /// In zh, this message translates to:
  /// **'已复制全部文字'**
  String get ocrCopiedAll;

  /// No description provided for @ocrCopiedPage.
  ///
  /// In zh, this message translates to:
  /// **'已复制本页文字'**
  String get ocrCopiedPage;

  /// No description provided for @ocrCopyAll.
  ///
  /// In zh, this message translates to:
  /// **'复制全部'**
  String get ocrCopyAll;

  /// No description provided for @ocrCopyPage.
  ///
  /// In zh, this message translates to:
  /// **'复制本页'**
  String get ocrCopyPage;

  /// No description provided for @ocrEmptyPage.
  ///
  /// In zh, this message translates to:
  /// **'本页还没有识别出的文字'**
  String get ocrEmptyPage;

  /// No description provided for @ocrFailed.
  ///
  /// In zh, this message translates to:
  /// **'文字识别没有完成，请重试'**
  String get ocrFailed;

  /// No description provided for @ocrNoModelsBody.
  ///
  /// In zh, this message translates to:
  /// **'当前构建未包含文字识别模型，无法识别文字。'**
  String get ocrNoModelsBody;

  /// No description provided for @ocrNoModelsTitle.
  ///
  /// In zh, this message translates to:
  /// **'此版本没有识别模型'**
  String get ocrNoModelsTitle;

  /// No description provided for @ocrPageLabel.
  ///
  /// In zh, this message translates to:
  /// **'第 {number} 页'**
  String ocrPageLabel(int number);

  /// No description provided for @ocrRecogniseAgain.
  ///
  /// In zh, this message translates to:
  /// **'重新识别'**
  String get ocrRecogniseAgain;

  /// No description provided for @ocrRecognising.
  ///
  /// In zh, this message translates to:
  /// **'正在识别第 {current} / {total} 页'**
  String ocrRecognising(int current, int total);

  /// No description provided for @ocrTitle.
  ///
  /// In zh, this message translates to:
  /// **'识别文字'**
  String get ocrTitle;

  /// No description provided for @ocrToolDesc.
  ///
  /// In zh, this message translates to:
  /// **'拍摄或导入图片并识别文字'**
  String get ocrToolDesc;

  /// No description provided for @ocrToolPickImages.
  ///
  /// In zh, this message translates to:
  /// **'选择图片'**
  String get ocrToolPickImages;

  /// No description provided for @ocrToolTitle.
  ///
  /// In zh, this message translates to:
  /// **'图片转文字'**
  String get ocrToolTitle;

  /// No description provided for @ocrToolUseCamera.
  ///
  /// In zh, this message translates to:
  /// **'拍摄图片'**
  String get ocrToolUseCamera;

  /// No description provided for @settingsAutoOcr.
  ///
  /// In zh, this message translates to:
  /// **'扫描后自动识别文本'**
  String get settingsAutoOcr;

  /// No description provided for @settingsAutoOcrSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'新扫描页面保存后在本机提取文字，便于搜索与导出'**
  String get settingsAutoOcrSubtitle;

  /// No description provided for @settingsCaptureResolution.
  ///
  /// In zh, this message translates to:
  /// **'拍摄分辨率'**
  String get settingsCaptureResolution;

  /// No description provided for @settingsCaptureResolutionCompact.
  ///
  /// In zh, this message translates to:
  /// **'省空间（720p · 1280×720）'**
  String get settingsCaptureResolutionCompact;

  /// No description provided for @settingsCaptureResolutionHigh.
  ///
  /// In zh, this message translates to:
  /// **'高清（最高 4K · 3840×2160，不支持时自动回落）'**
  String get settingsCaptureResolutionHigh;

  /// No description provided for @settingsCaptureResolutionStandard.
  ///
  /// In zh, this message translates to:
  /// **'标准（1080p · 1920×1080）'**
  String get settingsCaptureResolutionStandard;

  /// No description provided for @settingsDefaultFilter.
  ///
  /// In zh, this message translates to:
  /// **'默认滤镜'**
  String get settingsDefaultFilter;

  /// No description provided for @settingsDefaultPdfPageSize.
  ///
  /// In zh, this message translates to:
  /// **'默认 PDF 纸张尺寸'**
  String get settingsDefaultPdfPageSize;

  /// No description provided for @settingsJpegQuality.
  ///
  /// In zh, this message translates to:
  /// **'页面存储画质'**
  String get settingsJpegQuality;

  /// No description provided for @settingsLanguage.
  ///
  /// In zh, this message translates to:
  /// **'语言'**
  String get settingsLanguage;

  /// No description provided for @settingsLanguageEn.
  ///
  /// In zh, this message translates to:
  /// **'English'**
  String get settingsLanguageEn;

  /// No description provided for @settingsLanguageJa.
  ///
  /// In zh, this message translates to:
  /// **'日本語'**
  String get settingsLanguageJa;

  /// No description provided for @settingsLanguageSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsLanguageZh.
  ///
  /// In zh, this message translates to:
  /// **'简体中文'**
  String get settingsLanguageZh;

  /// No description provided for @settingsLicenses.
  ///
  /// In zh, this message translates to:
  /// **'开源许可'**
  String get settingsLicenses;

  /// No description provided for @settingsPageSizeFitImage.
  ///
  /// In zh, this message translates to:
  /// **'适应图片'**
  String get settingsPageSizeFitImage;

  /// No description provided for @settingsPrivacyBody.
  ///
  /// In zh, this message translates to:
  /// **'所有扫描、图像处理、文字识别与导出都在本机完成。本应用无需登录账号，不含广告，也不收集任何使用数据。'**
  String get settingsPrivacyBody;

  /// No description provided for @settingsQualityHigh.
  ///
  /// In zh, this message translates to:
  /// **'高清（JPEG 92 · 长边上限 3000 px）'**
  String get settingsQualityHigh;

  /// No description provided for @settingsQualitySmall.
  ///
  /// In zh, this message translates to:
  /// **'省空间（JPEG 70 · 长边上限 3000 px）'**
  String get settingsQualitySmall;

  /// No description provided for @settingsQualityStandard.
  ///
  /// In zh, this message translates to:
  /// **'标准（JPEG 85 · 长边上限 3000 px）'**
  String get settingsQualityStandard;

  /// No description provided for @settingsSectionGeneral.
  ///
  /// In zh, this message translates to:
  /// **'通用'**
  String get settingsSectionGeneral;

  /// No description provided for @settingsSectionPrivacy.
  ///
  /// In zh, this message translates to:
  /// **'隐私与本机处理'**
  String get settingsSectionPrivacy;

  /// No description provided for @settingsSectionScan.
  ///
  /// In zh, this message translates to:
  /// **'扫描与导出'**
  String get settingsSectionScan;

  /// No description provided for @settingsSectionStorage.
  ///
  /// In zh, this message translates to:
  /// **'存储与关于'**
  String get settingsSectionStorage;

  /// No description provided for @settingsStorageUsed.
  ///
  /// In zh, this message translates to:
  /// **'已用存储空间'**
  String get settingsStorageUsed;

  /// No description provided for @settingsTheme.
  ///
  /// In zh, this message translates to:
  /// **'外观主题'**
  String get settingsTheme;

  /// No description provided for @settingsThemeDark.
  ///
  /// In zh, this message translates to:
  /// **'深色'**
  String get settingsThemeDark;

  /// No description provided for @settingsThemeLight.
  ///
  /// In zh, this message translates to:
  /// **'浅色'**
  String get settingsThemeLight;

  /// No description provided for @settingsThemeSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get settingsThemeSystem;

  /// No description provided for @settingsTitle.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get settingsTitle;

  /// No description provided for @settingsVersion.
  ///
  /// In zh, this message translates to:
  /// **'版本'**
  String get settingsVersion;

  /// No description provided for @shellAllDocuments.
  ///
  /// In zh, this message translates to:
  /// **'全部文档'**
  String get shellAllDocuments;

  /// No description provided for @shellDefaultDocTitlePrefix.
  ///
  /// In zh, this message translates to:
  /// **'扫描'**
  String get shellDefaultDocTitlePrefix;

  /// No description provided for @shellDeleteFolder.
  ///
  /// In zh, this message translates to:
  /// **'删除文件夹'**
  String get shellDeleteFolder;

  /// No description provided for @shellDeleteFolderConfirm.
  ///
  /// In zh, this message translates to:
  /// **'删除文件夹“{name}”后，里面的文档会保留在“全部文档”中。'**
  String shellDeleteFolderConfirm(String name);

  /// No description provided for @shellFolderNameHint.
  ///
  /// In zh, this message translates to:
  /// **'文件夹名称'**
  String get shellFolderNameHint;

  /// No description provided for @shellFoldersHeading.
  ///
  /// In zh, this message translates to:
  /// **'文件夹'**
  String get shellFoldersHeading;

  /// No description provided for @shellImportFailedFiles.
  ///
  /// In zh, this message translates to:
  /// **'以下文件未能导入：{files}'**
  String shellImportFailedFiles(String files);

  /// No description provided for @shellImportFailedHeic.
  ///
  /// In zh, this message translates to:
  /// **'以下文件未能导入：{files}。暂不支持 HEIC/HEIF 格式，请先转为 {formats} 后再导入。'**
  String shellImportFailedHeic(String files, String formats);

  /// No description provided for @shellImportFailedImages.
  ///
  /// In zh, this message translates to:
  /// **'以下文件未能导入：{files}。当前支持 {formats}（暂不支持 HEIC/HEIF）。'**
  String shellImportFailedImages(String files, String formats);

  /// No description provided for @shellImportImages.
  ///
  /// In zh, this message translates to:
  /// **'导入图片'**
  String get shellImportImages;

  /// No description provided for @shellImportPdf.
  ///
  /// In zh, this message translates to:
  /// **'导入 PDF'**
  String get shellImportPdf;

  /// No description provided for @shellImportingProgress.
  ///
  /// In zh, this message translates to:
  /// **'正在处理 {completed}/{total}：{name}'**
  String shellImportingProgress(int completed, int total, String name);

  /// No description provided for @shellImportingTitle.
  ///
  /// In zh, this message translates to:
  /// **'正在导入'**
  String get shellImportingTitle;

  /// No description provided for @shellNavDocuments.
  ///
  /// In zh, this message translates to:
  /// **'文档'**
  String get shellNavDocuments;

  /// No description provided for @shellNavSettings.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get shellNavSettings;

  /// No description provided for @shellNewFolder.
  ///
  /// In zh, this message translates to:
  /// **'新建文件夹'**
  String get shellNewFolder;

  /// No description provided for @shellNewScan.
  ///
  /// In zh, this message translates to:
  /// **'新建扫描'**
  String get shellNewScan;

  /// No description provided for @shellRenameFolder.
  ///
  /// In zh, this message translates to:
  /// **'重命名文件夹'**
  String get shellRenameFolder;

  /// No description provided for @shellScanCamera.
  ///
  /// In zh, this message translates to:
  /// **'拍照扫描'**
  String get shellScanCamera;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ja', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ja':
      return AppLocalizationsJa();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
