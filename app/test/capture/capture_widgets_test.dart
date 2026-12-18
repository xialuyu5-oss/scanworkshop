import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart' show ResolutionPreset;
import 'package:flutter/material.dart' hide ImageInfo;
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:scanworkshop/data/settings.dart';
import 'package:scanworkshop/engine/engine_provider.dart';
import 'package:scanworkshop/engine/fake_scan_engine.dart';
import 'package:scanworkshop/engine/page_draft.dart';
import 'package:scanworkshop/engine/scan_engine.dart';
import 'package:scanworkshop/features/capture/camera_device.dart';
import 'package:scanworkshop/features/capture/camera_screen.dart';
import 'package:scanworkshop/features/capture/capture_temp_dir.dart';
import 'package:scanworkshop/features/capture/crop_screen.dart';
import 'package:scanworkshop/features/capture/quad_geometry.dart';
import 'package:scanworkshop/features/capture/review_screen.dart';
import 'package:scanworkshop/features/capture/scan_flow.dart';
import 'package:scanworkshop/l10n/app_localizations.dart';
import 'package:scanworkshop/ui/theme.dart';

class _FakeCameraSession implements CameraSession, CameraExposureControl {
  _FakeCameraSession({
    required this.capturePath,
    this.pictureCompleter,
    this.streamFails = false,
    this.streamReady,
    this.releaseBarrier,
    this.previewColor = Colors.black,
  });

  final String capturePath;
  final bool streamFails;
  final Completer<void>? streamReady;
  final Completer<void>? releaseBarrier;
  final Color previewColor;
  double? exposure;

  @override
  Future<double?> setExposure(double ev) async => exposure = ev;
  @override
  Size get previewSize => const Size(1280, 720);
  @override
  int get sensorOrientation => 90;

  Completer<String>? pictureCompleter;
  CameraLumaFrameCallback? frameCallback;
  CaptureFlashMode flashMode = CaptureFlashMode.off;
  bool disposed = false;
  int takePictureCalls = 0;
  int previewBuilds = 0;

  @override
  Widget buildPreview(BuildContext context) {
    previewBuilds++;
    return ColoredBox(
      key: const ValueKey('fake_camera_preview'),
      color: previewColor,
    );
  }

  @override
  Future<void> startLumaStream(CameraLumaFrameCallback onFrame) async {
    if (streamFails) throw StateError('analysis unavailable');
    frameCallback = onFrame;
    await streamReady?.future;
  }

  @override
  Future<void> stopLumaStream() async {
    frameCallback = null;
  }

  @override
  Future<void> setFlashMode(CaptureFlashMode mode) async {
    flashMode = mode;
  }

  @override
  Future<String> takePicture() async {
    takePictureCalls += 1;
    final completer = pictureCompleter;
    if (completer != null) {
      return completer.future;
    }
    return capturePath;
  }

  @override
  Future<void> dispose() async {
    await releaseBarrier?.future;
    disposed = true;
    frameCallback = null;
  }

  void emitFrame() {
    frameCallback?.call(
      CameraLumaFrame(
        luma: Uint8List(64)..fillRange(0, 64, 180),
        width: 8,
        height: 8,
        rowStride: 8,
        sensorOrientation: sensorOrientation,
      ),
    );
  }
}

class _TemporaryCameraSession extends _FakeCameraSession
    implements TemporaryStillSession {
  _TemporaryCameraSession({required super.capturePath});
}

class _InterruptedImport extends FakeScanEngine {
  final inputs = <String>[];
  final partials = <File>[];
  bool fail = true;

  @override
  Future<ImageInfo> importImage({
    required String inputPath,
    required String outputPath,
    int? maxLongEdge,
    int jpegQuality = 92,
  }) async {
    inputs.add(inputPath);
    if (fail) {
      final partial = File(outputPath);
      partials.add(partial);
      await partial.writeAsBytes([0xff, 0xd8]);
      throw const FileSystemException('No space left');
    }
    return super.importImage(inputPath: inputPath, outputPath: outputPath);
  }
}

class _UnstablePreview extends FakeScanEngine {
  _UnstablePreview(this.detect);

  final Future<ScanDetection?> Function() detect;

  @override
  Future<ScanDetection?> detectDocumentLuma({
    required Uint8List luma,
    required int width,
    required int height,
    required int rowStride,
  }) => detect();
}

class _DelayedStill extends FakeScanEngine {
  final pending = Completer<ScanDetection?>();
  bool started = false;

  @override
  Future<ScanDetection?> detectDocument(String imagePath) {
    started = true;
    return pending.future;
  }
}

class _FakeCameraBackend implements CameraBackend {
  _FakeCameraBackend({this.sessionFactory, this.error, this.authorization});

  final _FakeCameraSession Function()? sessionFactory;
  final CameraAccessException? error;
  final Completer<bool>? authorization;
  int openCount = 0;
  CaptureResolution? lastResolution;
  final List<_FakeCameraSession> sessions = [];

  @override
  Future<CameraSession> open({
    CaptureResolution resolution = CaptureResolution.standard,
  }) async {
    openCount += 1;
    lastResolution = resolution;
    if (authorization != null && !await authorization!.future) {
      throw const CameraAccessException(CameraErrorKind.permissionDenied);
    }
    if (error != null) throw error!;
    final session = sessionFactory!();
    sessions.add(session);
    return session;
  }
}

void main() {
  late Directory tempDir;
  late String sampleImage1;
  late String sampleImage2;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('sw_capture_test_');
    sampleImage1 = p.join(tempDir.path, 'page1.jpg');
    sampleImage2 = p.join(tempDir.path, 'page2.jpg');
    await File(sampleImage1).writeAsBytes(FakeScanEngine.tinyJpeg);
    await File(sampleImage2).writeAsBytes(FakeScanEngine.tinyJpeg);
  });

  tearDown(() async {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } on FileSystemException {
      // Windows can briefly hold a handle from Image.file decoding in tests.
    }
  });

  /// Advance real file I/O alongside test frames. An offscreen spinner can
  /// tick forever in fake time; wait for the observable result, not all tickers.
  Future<void> flushIoAndSettle(
    WidgetTester tester, {
    bool Function()? ready,
  }) async {
    bool observed() =>
        ready?.call() ??
        find.byType(CircularProgressIndicator).evaluate().isEmpty;
    var stable = 0;
    for (var i = 0; i < 160; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      stable = observed() ? stable + 1 : 0;
      if (stable >= 6) return;
    }
    expect(observed(), isTrue, reason: 'Capture/preview I/O did not complete');
  }

  Widget wrapApp({
    required FakeScanEngine engine,
    CameraBackend? cameraBackend,
    AppSettings settings = const AppSettings(),
    required Widget home,
    Brightness brightness = Brightness.light,
    Locale locale = const Locale('en'),
  }) {
    return ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(settings),
        scanEngineProvider.overrideWithValue(engine),
        captureTempDirProvider.overrideWithValue(() async => tempDir),
        if (cameraBackend != null)
          cameraBackendProvider.overrideWithValue(cameraBackend),
      ],
      child: MaterialApp(
        locale: locale,
        theme: buildTheme(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );
  }

  Widget cameraLauncher(
    CameraScreen screen,
    ValueChanged<List<PageDraft>?> onReturn,
  ) => Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () async {
          final pages = await Navigator.of(context)
              .push<List<PageDraft>>(MaterialPageRoute(builder: (_) => screen));
          onReturn(pages);
        },
        child: const Text('Scan'),
      ),
    ),
  );

  group('ReviewScreen', () {
    testWidgets('review opens the full source and acknowledges a manual crop', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 740);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        wrapApp(
          engine: FakeScanEngine(detection: null),
          home: ReviewScreen(
            initialDrafts: [
              PageDraft(
                sourcePath: sampleImage1,
                cropReview: CropReview.fullImage,
              ),
            ],
          ),
        ),
      );
      await flushIoAndSettle(t);
      final notice = find.text('Full image kept. Tap to crop.');
      await t.tap(notice.hitTestable());
      await t.pumpAndSettle();
      final crop = t.widget<CropScreen>(find.byType(CropScreen));
      expect(crop.initialQuad, fullQuad);
      expect(crop.sourcePath, sampleImage1);
      final ratio = find.byType(DropdownButton<CropPaper>);
      final label = AppLocalizations.of(t.element(ratio))
          .captureRatioLetterLandscape;
      await t.tap(ratio);
      await t.pumpAndSettle();
      await t.tap(find.text(label).hitTestable());
      await t.pumpAndSettle();
      expect(
        t.widget<DropdownButton<CropPaper>>(ratio).value,
        CropPaper.letterLandscape,
      );
      expect(t.getRect(ratio).right, lessThanOrEqualTo(360));
      expect(t.getSize(ratio).height, greaterThanOrEqualTo(44));
      expect(t.takeException(), isNull);
      await t.tap(find.text('Done'));
      await flushIoAndSettle(t);
      expect(notice, findsNothing);
      expect(find.text('Crop').hitTestable(), findsOneWidget);
    });

    testWidgets(
      'tapping a filter calls renderPreview and Save returns drafts with that filter',
      (tester) async {
        final engine = FakeScanEngine();
        List<PageDraft>? saved;

        await tester.pumpWidget(
          wrapApp(
            engine: engine,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    saved = await Navigator.of(context).push<List<PageDraft>>(
                      MaterialPageRoute(
                        builder: (_) => ReviewScreen(
                          initialDrafts: [PageDraft(sourcePath: sampleImage1)],
                        ),
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pump(const Duration(milliseconds: 350));
        await flushIoAndSettle(tester);

        final callsBefore = engine.calls
            .where((c) => c == 'renderPreview')
            .length;
        expect(callsBefore, greaterThan(0));

        await tester.tap(find.text('Black & white'));
        await flushIoAndSettle(tester);

        final callsAfter = engine.calls
            .where((c) => c == 'renderPreview')
            .length;
        expect(callsAfter, greaterThan(callsBefore));

        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(saved, isNotNull);
        expect(saved, hasLength(1));
        expect(saved!.first.filter, ScanFilter.blackWhite);
      },
    );

    testWidgets('Apply to all pages updates every draft', (tester) async {
      final engine = FakeScanEngine();
      List<PageDraft>? saved;

      await tester.pumpWidget(
        wrapApp(
          engine: engine,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  saved = await Navigator.of(context).push<List<PageDraft>>(
                    MaterialPageRoute(
                      builder: (_) => ReviewScreen(
                        initialDrafts: [
                          PageDraft(
                            sourcePath: sampleImage1,
                            filter: ScanFilter.enhance,
                          ),
                          PageDraft(
                            sourcePath: sampleImage2,
                            filter: ScanFilter.original,
                          ),
                        ],
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump(const Duration(milliseconds: 350));
      await flushIoAndSettle(tester);

      expect(find.text('1 / 2'), findsOneWidget);

      await tester.tap(find.text('Greyscale'));
      await flushIoAndSettle(tester);

      await tester.tap(find.text('Apply to all pages'));
      await flushIoAndSettle(tester);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved, hasLength(2));
      expect(saved![0].filter, ScanFilter.grayscale);
      expect(saved![1].filter, ScanFilter.grayscale);
    });

    testWidgets(
      'renders cleanly at 360px light and 1440px dark without overflow',
      (tester) async {
        final engine = FakeScanEngine();

        // 360 px light theme.
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          wrapApp(
            engine: engine,
            brightness: Brightness.light,
            home: ReviewScreen(
              initialDrafts: [
                PageDraft(sourcePath: sampleImage1),
                PageDraft(sourcePath: sampleImage2),
              ],
              allowRetake: true,
              onRetake: (_) async => null,
            ),
          ),
        );
        await flushIoAndSettle(tester);
        expect(tester.takeException(), isNull);

        // Tapping Adjust reveals brightness & contrast sliders.
        await tester.tap(find.text('Adjust'));
        await tester.pumpAndSettle();
        expect(find.text('Brightness'), findsOneWidget);
        expect(find.text('Contrast'), findsOneWidget);

        // 1440 px dark theme moves filter strip and sliders to right-hand panel.
        tester.view.physicalSize = const Size(1440, 900);
        await tester.pumpWidget(
          wrapApp(
            engine: engine,
            brightness: Brightness.dark,
            home: ReviewScreen(
              initialDrafts: [
                PageDraft(sourcePath: sampleImage1),
                PageDraft(sourcePath: sampleImage2),
              ],
              allowRetake: true,
              onRetake: (_) async => null,
            ),
          ),
        );
        await flushIoAndSettle(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('Brightness'), findsOneWidget);
        expect(find.text('Contrast'), findsOneWidget);
      },
    );

    testWidgets('leaving with unsaved pages asks for confirmation', (
      tester,
    ) async {
      final engine = FakeScanEngine();
      List<PageDraft>? result = [PageDraft(sourcePath: sampleImage1)];

      await tester.pumpWidget(
        wrapApp(
          engine: engine,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<List<PageDraft>>(
                    MaterialPageRoute(
                      builder: (_) => ReviewScreen(
                        initialDrafts: [PageDraft(sourcePath: sampleImage1)],
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump(const Duration(milliseconds: 350));
      await flushIoAndSettle(tester);

      // Tap Close -> confirmation dialog appears.
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved pages?'), findsOneWidget);

      // Keep editing stays on ReviewScreen.
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Save'), findsOneWidget);

      // Tap Close again and confirm Discard -> returns null.
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(result, isNull);
    });
  });

  group('CropScreen', () {
    testWidgets('landscape keeps full-image corner and edge drags separate', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(740, 360);
      t.view.padding = const FakeViewPadding(
        left: 56,
        top: 24,
        right: 56,
        bottom: 24,
      );
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        wrapApp(
          locale: const Locale('ja'),
          engine: FakeScanEngine(),
          home: CropScreen(sourcePath: sampleImage1, initialQuad: fullQuad),
        ),
      );
      await flushIoAndSettle(t);
      final corner = find.byKey(const Key('crop_handle_tl'));
      final top = find.byKey(const Key('crop_handle_top'));
      final left = find.byKey(const Key('crop_handle_left'));
      final original = t.getRect(corner);
      expect(original.right, lessThanOrEqualTo(t.getRect(top).left));
      expect(original.bottom, lessThanOrEqualTo(t.getRect(left).top));
      expect(original.left, greaterThanOrEqualTo(56));
      expect(
        find.byType(DropdownButton<CropPaper>).hitTestable(),
        findsOneWidget,
      );
      await t.drag(corner, const Offset(28, 24));
      await t.pumpAndSettle();
      expect(t.getRect(corner).left, greaterThan(original.left));
      expect(t.getRect(corner).top, greaterThan(original.top));
    });

    testWidgets(
      'dragging a handle shows magnifier and Done returns the dragged quad',
      (tester) async {
        final engine = FakeScanEngine();
        const initialQuad = ScanQuad(
          tl: ScanPoint(x: 0.2, y: 0.2),
          tr: ScanPoint(x: 0.8, y: 0.2),
          br: ScanPoint(x: 0.8, y: 0.8),
          bl: ScanPoint(x: 0.2, y: 0.8),
        );
        ScanQuad? returnedQuad;
        CropPaper? returnedPaper;

        await tester.pumpWidget(
          wrapApp(
            engine: engine,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    returnedQuad = await Navigator.of(context).push<ScanQuad>(
                      MaterialPageRoute(
                        builder: (_) => CropScreen(
                          sourcePath: sampleImage1,
                          initialQuad: initialQuad,
                          onPaperConfirmed: (paper) => returnedPaper = paper,
                        ),
                      ),
                    );
                  },
                  child: const Text('Crop'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Crop'));
        await tester.pumpAndSettle();

        final tlHandle = find.byKey(const ValueKey<String>('crop_handle_tl'));
        expect(tlHandle, findsOneWidget);

        final gesture = await tester.startGesture(tester.getCenter(tlHandle));
        await gesture.moveBy(const Offset(24, 18));
        await tester.pump();
        await gesture.moveBy(const Offset(24, 18));
        await tester.pump();

        // Magnifier is visible while dragging.
        expect(
          find.byKey(const ValueKey<String>('crop_magnifier')),
          findsOneWidget,
        );

        await gesture.up();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('crop_magnifier')),
          findsNothing,
        );

        // Arrow keys nudge the last touched handle (tl).
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();

        await tester.tap(find.text('Automatic aspect ratio'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('A4 · portrait').last);
        await tester.pumpAndSettle();
        expect(returnedPaper, isNull);
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();

        expect(returnedPaper, CropPaper.a4Portrait);
        expect(returnedQuad, isNotNull);
        expect(returnedQuad!.tl.x, greaterThan(initialQuad.tl.x));
        expect(returnedQuad!.tl.y, greaterThan(initialQuad.tl.y));
        expect(isValidCropQuad(returnedQuad!), isTrue);
      },
    );

    testWidgets('a late edge fit cannot override Whole page', (t) async {
      final engine = _DelayedStill();
      await t.pumpWidget(
        wrapApp(
          engine: engine,
          home: CropScreen(
            sourcePath: sampleImage1,
            initialQuad: engine.detection!.quad,
          ),
        ),
      );
      await flushIoAndSettle(t);
      await t.tap(find.text('Auto'));
      await t.pump();
      await t.tap(find.text('Whole page'));
      await t.pump();
      final handle = find.byKey(const Key('crop_handle_tl'));
      final whole = t.getCenter(handle);
      engine.pending.complete(engine.detection);
      await t.pumpAndSettle();
      expect(t.getCenter(handle), whole);
    });

    testWidgets('a late edge fit cannot move a paper ratio selection', (
      t,
    ) async {
      final engine = _DelayedStill();
      const suggested = ScanQuad(
        tl: ScanPoint(x: .185, y: .226),
        tr: ScanPoint(x: .815, y: .226),
        br: ScanPoint(x: .700, y: .674),
        bl: ScanPoint(x: .300, y: .674),
      );
      await t.pumpWidget(
        wrapApp(
          engine: engine,
          home: CropScreen(sourcePath: sampleImage1, initialQuad: suggested),
        ),
      );
      await flushIoAndSettle(
        t,
        ready: () => find.byType(RawImage).evaluate().isNotEmpty,
      );
      final handles = [
        for (final id in ['tl', 'tr', 'br', 'bl'])
          find.byKey(Key('crop_handle_$id')),
      ];
      final before = handles.map(t.getCenter).toList();
      await t.tap(find.text('Auto'));
      await t.pump();
      expect(engine.started, isTrue);
      final menu = find.byType(DropdownButton<CropPaper>);
      // Settle only the menu transitions, not the four-second detection timeout.
      await t.tap(menu);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('A4 · portrait').hitTestable());
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(
        t.widget<DropdownButton<CropPaper>>(menu).value,
        CropPaper.a4Portrait,
      );
      engine.pending.complete(engine.detection);
      await t.pumpAndSettle();
      expect(handles.map(t.getCenter), orderedEquals(before));
    });

    testWidgets('Whole page and Auto buttons update the quad', (tester) async {
      final engine = FakeScanEngine();
      ScanQuad? returnedQuad;

      await tester.pumpWidget(
        wrapApp(
          engine: engine,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  returnedQuad = await Navigator.of(context).push<ScanQuad>(
                    MaterialPageRoute(
                      builder: (_) => CropScreen(
                        sourcePath: sampleImage1,
                        initialQuad: engine.detection!.quad,
                      ),
                    ),
                  );
                },
                child: const Text('Crop'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Crop'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Whole page'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(returnedQuad, fullQuad);
    });
  });

  group('CameraScreen with fake camera', () {
    testWidgets('large text keeps close, capture mode and shutter reachable', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 740);
      t.view.padding = const FakeViewPadding(top: 24, bottom: 44);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final session = _FakeCameraSession(capturePath: sampleImage1);
      await t.pumpWidget(
        wrapApp(
          engine: FakeScanEngine(),
          cameraBackend: _FakeCameraBackend(sessionFactory: () => session),
          home: const CameraScreen(),
        ),
      );
      await t.pumpAndSettle();
      for (final label in [
        'Close',
        'Viewfinder and exposure options',
        'Flash off',
      ]) {
        expect(find.byTooltip(label).hitTestable(), findsOneWidget);
      }
      await t.tap(find.text('Auto').hitTestable());
      await t.pumpAndSettle();
      expect(find.text('Manual').hitTestable(), findsOneWidget);
      final shutter = find.byTooltip('Capture page');
      final preview = find.byKey(const Key('fake_camera_preview'));
      expect(
        t.getRect(preview).bottom,
        lessThanOrEqualTo(t.getRect(shutter).top),
      );
      await t.tap(shutter.hitTestable());
      await flushIoAndSettle(
        t,
        ready: () => find.text('Review (1)').evaluate().isNotEmpty,
      );
      expect(find.text('Review (1)').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets(
      'live edges leave the paper colour and full field of view intact',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(360, 792);
        t.view.padding = const FakeViewPadding(top: 24, bottom: 44);
        addTearDown(t.view.reset);
        const colour = Color(0xffd57d32);
        final session = _FakeCameraSession(
          capturePath: sampleImage1,
          previewColor: colour,
        );
        final scene = GlobalKey();
        var now = DateTime.utc(2026);
        await t.pumpWidget(
          wrapApp(
            engine: FakeScanEngine(),
            cameraBackend: _FakeCameraBackend(sessionFactory: () => session),
            home: RepaintBoundary(
              key: scene,
              child: CameraScreen(clock: () => now),
            ),
          ),
        );
        await t.pumpAndSettle();
        for (var i = 0; i < 2; i++) {
          session.emitFrame();
          await t.pump();
          now = now.add(const Duration(milliseconds: 200));
        }
        await t.pump();
        final boundary =
            scene.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await t.runAsync(() => boundary.toImage());
        final rgba = await t.runAsync(
          () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
        );
        final pixels = rgba!.buffer.asUint8List();
        final width = image!.width;
        image.dispose();
        List<int> at(int x, int y) {
          final i = (y * width + x) * 4;
          return pixels.sublist(i, i + 4);
        }

        final preview = t.getRect(find.byKey(const Key('fake_camera_preview')));
        final center = preview.center;
        expect(at(center.dx.round(), center.dy.round()), [213, 125, 50, 255]);
        expect(preview.left, greaterThanOrEqualTo(0));
        expect(preview.right, lessThanOrEqualTo(360));
        expect(preview.top, greaterThanOrEqualTo(24));
        expect(
          preview.bottom,
          lessThan(t.getCenter(find.byTooltip('Capture page')).dy),
        );
        expect(preview.width / preview.height, closeTo(720 / 1280, .001));
        // At mid-height the rotated test sheet's left edge lies at x = 11%.
        final x = (preview.left + .11 * preview.width).round();
        expect(at(x, center.dy.round()), isNot([213, 125, 50, 255]));
      },
    );

    for (final reason in ['missing', 'failed', 'stalled']) {
      testWidgets('steady print captures one full still with $reason edges', (
        t,
      ) async {
        final pending = Completer<ScanDetection?>();
        var attempts = 0;
        final engine = _UnstablePreview(() async {
          attempts++;
          if (reason == 'failed') throw StateError('No live edges');
          return reason == 'stalled' ? pending.future : null;
        });
        final session = _FakeCameraSession(capturePath: sampleImage1);
        var now = DateTime.utc(2026);
        List<PageDraft>? scans;
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(360, 740);
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpWidget(
          wrapApp(
            engine: engine,
            cameraBackend: _FakeCameraBackend(sessionFactory: () => session),
            home: cameraLauncher(
              CameraScreen(clock: () => now),
              (pages) => scans = pages,
            ),
          ),
        );
        await t.tap(find.text('Scan'));
        await t.pumpAndSettle();
        final y = Uint8List(256 * 192)..fillRange(0, 256 * 192, 222);
        for (var row = 30; row < 160; row += 10) {
          y.fillRange(256 * row + 40, 256 * row + 220, 44);
        }
        final frame = CameraLumaFrame(
          luma: y,
          width: 256,
          height: 192,
          rowStride: 256,
          sensorOrientation: 90,
        );
        for (var i = 0; i < 20; i++) {
          session.frameCallback!(frame);
          await t.pump();
          if (i == 11) {
            expect(session.takePictureCalls, 1);
            if (reason == 'stalled') {
              expect(attempts, 1);
              pending.complete(engine.detection);
            }
            await flushIoAndSettle(
              t,
              ready: () => find.text('Review (1)').evaluate().isNotEmpty,
            );
            final hint = find.textContaining('Retake if text is cut off');
            expect(
              t.renderObject<RenderParagraph>(hint).didExceedMaxLines,
              isFalse,
            );
          }
          now = now.add(const Duration(milliseconds: 200));
        }
        expect(session.takePictureCalls, 1);
        expect(
          engine.calls,
          containsAllInOrder(['importImage', 'detectDocument']),
        );
        await t.tap(find.text('Review (1)'));
        await t.pumpAndSettle();
        final page = scans!.single;
        expect(page.cropReview, CropReview.fullImage);
        expect(page.filter, ScanFilter.original);
        expect(page.toRecipe().quad, isNull);
        expect(
          File(page.sourcePath).readAsBytesSync(),
          FakeScanEngine.tinyJpeg,
        );
      });
    }

    testWidgets(
      'dark frames do not fire the shutter, ignore padding, recover and support retry',
      (t) async {
        final backend = _FakeCameraBackend(
          sessionFactory: () => _FakeCameraSession(capturePath: sampleImage1),
        );
        final engine = FakeScanEngine();
        var now = DateTime(2026);
        await t.pumpWidget(
          wrapApp(
            engine: engine,
            cameraBackend: backend,
            home: CameraScreen(clock: () => now),
          ),
        );
        await t.pumpAndSettle();
        final session = backend.sessions.single;
        final send = session.frameCallback!;
        void dark() {
          final bytes = Uint8List(96);
          for (var y = 0; y < 8; y++) {
            bytes.fillRange(y * 12 + 8, y * 12 + 12, 255);
          }
          send(
            CameraLumaFrame(
              luma: bytes,
              width: 8,
              height: 8,
              rowStride: 12,
              sensorOrientation: 90,
            ),
          );
        }

        session.emitFrame();
        await t.pump();
        dark();
        await t.pump();
        expect(find.textContaining('Very dark'), findsNothing);
        now = now.add(const Duration(seconds: 1));
        dark();
        await t.pump();
        expect(find.textContaining('Very dark'), findsOneWidget);
        expect(find.text('Manual'), findsOneWidget);
        expect(
          engine.calls.where((v) => v == 'detectDocumentLuma'),
          hasLength(1),
        );
        session.emitFrame();
        await t.pump();
        expect(find.text('Auto'), findsOneWidget);
        expect(session.takePictureCalls, 0);
        await t.pump(const Duration(seconds: 5));
        expect(
          find.text('Live edges unavailable. Use the shutter.'),
          findsOneWidget,
        );
        await t.tap(find.byTooltip('Try again'));
        await t.pumpAndSettle();
        expect(backend.sessions, hasLength(2));
        expect(session.disposed, isTrue);
        dark();
        now = now.add(const Duration(seconds: 1));
        dark();
        await t.pump();
        expect(find.textContaining('Very dark'), findsNothing);
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'valid frames survive a missing stream startup acknowledgement',
      (t) async {
        final ready = Completer<void>();
        final camera = _FakeCameraSession(
          capturePath: sampleImage1,
          streamReady: ready,
        );
        await t.pumpWidget(
          wrapApp(
            engine: FakeScanEngine(),
            cameraBackend: _FakeCameraBackend(sessionFactory: () => camera),
            home: const CameraScreen(),
          ),
        );
        await t.pumpAndSettle();
        for (var i = 0; i < 3; i++) {
          camera.emitFrame();
          await t.pump(const Duration(seconds: 3));
        }
        expect(find.text('Auto'), findsOneWidget);
        ready.complete();
        await t.pump(const Duration(seconds: 2));
        expect(find.text('Manual'), findsOneWidget);
        camera.emitFrame();
        await t.pump();
        expect(find.text('Auto'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'missing grey frames allow retry and return to a manual camera',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final platform = tester.platformDispatcher;
        addTearDown(platform.clearTextScaleFactorTestValue);
        final backend = _FakeCameraBackend(
          sessionFactory: () => _FakeCameraSession(capturePath: sampleImage1),
        );
        await tester.pumpWidget(
          wrapApp(
            engine: FakeScanEngine(),
            cameraBackend: backend,
            home: const CameraScreen(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Viewfinder and exposure options'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.ancestor(
            of: find.text('Use live greyscale if preview is black'),
            matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Point at a document'), findsNothing);
        platform.textScaleFactorTestValue = 1.6;
        final lateFrame = backend.sessions.single.frameCallback!;
        await tester.pump(const Duration(seconds: 5));
        expect(find.text('No greyscale image received'), findsOneWidget);
        expect(find.text('Waiting for camera image…'), findsNothing);
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(backend.sessions.first.disposed, isTrue);
        expect(backend.openCount, 2);
        tester.view.physicalSize = const Size(740, 360);
        await tester.pump(const Duration(seconds: 3));
        lateFrame(
          CameraLumaFrame(
            luma: Uint8List(64),
            width: 8,
            height: 8,
            rowStride: 8,
            sensorOrientation: 0,
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Use normal preview'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('fake_camera_preview')),
          findsOneWidget,
        );
        expect(find.text('Manual'), findsOneWidget);
        backend.sessions.last.emitFrame();
        await tester.pump();
        expect(find.text('Auto'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'analysis failure keeps native preview and manual shutter usable',
      (tester) async {
        final session = _FakeCameraSession(
          capturePath: sampleImage1,
          streamFails: true,
        );
        await tester.pumpWidget(
          wrapApp(
            engine: FakeScanEngine(),
            cameraBackend: _FakeCameraBackend(sessionFactory: () => session),
            home: const CameraScreen(),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('fake_camera_preview')),
          findsOneWidget,
        );
        expect(find.text('Manual'), findsOneWidget);
        await tester.tap(find.byTooltip('Capture page'));
        await flushIoAndSettle(
          tester,
          ready: () => find.text('Review (1)').evaluate().isNotEmpty,
        );
        expect(session.takePictureCalls, 1);
        expect(File(sampleImage1).existsSync(), isTrue);
        final captures = Directory(
          p.join(tempDir.path, 'scanworkshop_capture'),
        );
        expect(captures.listSync(), hasLength(1));
        await tester.pumpWidget(const SizedBox());
        await flushIoAndSettle(
          tester,
          ready: () => captures.listSync().isEmpty,
        );
        expect(File(sampleImage1).existsSync(), isTrue);
      },
    );

    testWidgets(
      'alternate view displays live luma, respects row padding, and can return to texture',
      (tester) async {
        final session = _FakeCameraSession(capturePath: sampleImage1);
        await tester.pumpWidget(
          wrapApp(
            engine: FakeScanEngine(),
            cameraBackend: _FakeCameraBackend(sessionFactory: () => session),
            home: const CameraScreen(),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> option(String name) async {
          await tester.tap(find.byTooltip('Viewfinder and exposure options'));
          await tester.pumpAndSettle();
          await tester.tap(
            find.ancestor(
              of: find.text(name),
              matching: find.byWidgetPredicate(
                (w) => w is CheckedPopupMenuItem,
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        await option('Raise exposure');
        expect(session.exposure, 1);
        const alternate = 'Use live greyscale if preview is black';
        await option(alternate);
        expect(find.text('Waiting for camera image…'), findsOneWidget);
        // Keep the stream callback and its watchdog on the widget test clock.
        session.frameCallback!(
          CameraLumaFrame(
            luma: Uint8List.fromList([0, 64, 255, 128, 192, 255]),
            width: 2,
            height: 2,
            rowStride: 3,
            sensorOrientation: 90,
          ),
        );
        final raw = find.byWidgetPredicate(
          (w) => w is RawImage && w.image != null,
        );
        await flushIoAndSettle(tester, ready: () => raw.evaluate().isNotEmpty);
        final image = tester.widget<RawImage>(raw).image!;
        final bytes = await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
        );
        expect(bytes!.buffer.asUint8List(), [
          0,
          0,
          0,
          255,
          64,
          64,
          64,
          255,
          128,
          128,
          128,
          255,
          192,
          192,
          192,
          255,
        ]);
        expect(
          tester
              .widget<RotatedBox>(
                find.ancestor(of: raw, matching: find.byType(RotatedBox)),
              )
              .quarterTurns,
          1,
        );
        await tester.pump(const Duration(seconds: 5));
        expect(raw, findsNothing);
        expect(find.text('Greyscale preview interrupted'), findsOneWidget);
        session.emitFrame();
        await flushIoAndSettle(tester, ready: () => raw.evaluate().isNotEmpty);
        expect(find.text('Greyscale preview interrupted'), findsNothing);
        await option(alternate);
        expect(
          find.byKey(const ValueKey('fake_camera_preview')),
          findsOneWidget,
        );
        expect(find.text('Waiting for camera image…'), findsNothing);
      },
    );

    testWidgets('resuming and changing preset wait for old native teardown', (
      tester,
    ) async {
      final release = Completer<void>();
      final backend = _FakeCameraBackend(
        sessionFactory: () => _FakeCameraSession(
          capturePath: sampleImage1,
          releaseBarrier: release,
        ),
      );
      await tester.pumpWidget(
        wrapApp(
          engine: FakeScanEngine(),
          cameraBackend: backend,
          home: const CameraScreen(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Viewfinder and exposure options'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.textContaining('Compact (720p'),
          matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(backend.openCount, 1);
      release.complete();
      await tester.pumpAndSettle();
      expect(backend.openCount, 2);
      expect(backend.lastResolution, CaptureResolution.compact);
      expect(backend.sessions.first.disposed, isTrue);
      expect(backend.sessions.last.disposed, isFalse);
    });

    testWidgets(
      'acquiring and losing a page does not rebuild the camera preview',
      (tester) async {
        final engine = FakeScanEngine();
        final session = _FakeCameraSession(capturePath: sampleImage1);
        await tester.pumpWidget(
          wrapApp(
            engine: engine,
            cameraBackend: _FakeCameraBackend(sessionFactory: () => session),
            home: const CameraScreen(minDetectInterval: Duration.zero),
          ),
        );
        await tester.pumpAndSettle();
        final baseline = session.previewBuilds;
        expect(baseline, greaterThan(0));
        session.emitFrame();
        await tester.pump();
        await tester.pump();
        expect(find.text('Hold still'), findsOneWidget);
        engine.detection = null;
        session.emitFrame();
        await tester.pump();
        await tester.pump();
        expect(find.text('Point at a document'), findsOneWidget);
        expect(session.previewBuilds, baseline);
        expect(session.takePictureCalls, 0);
      },
    );

    for (final trial in ['matching', 'different', 'jump', 'single', 'stale']) {
      testWidgets('quick manual shutter with $trial live edges', (t) async {
        final still = FakeScanEngine().detection!;
        final matching = ScanDetection(
          quad: mapSensorQuadToUpright(still.quad, 270),
          confidence: .95,
        );
        const other = ScanDetection(
          quad: ScanQuad(
            tl: ScanPoint(x: .2, y: .2),
            tr: ScanPoint(x: .8, y: .2),
            br: ScanPoint(x: .8, y: .8),
            bl: ScanPoint(x: .2, y: .8),
          ),
          confidence: .95,
        );
        var now = DateTime.utc(2026);
        var index = 0;
        final session = _FakeCameraSession(capturePath: sampleImage1);
        final engine = _UnstablePreview(() async {
          if (trial == 'different' || (trial == 'jump' && index == 0)) {
            return other;
          }
          return matching;
        });
        List<PageDraft>? pages;
        await t.pumpWidget(
          wrapApp(
            engine: engine,
            cameraBackend: _FakeCameraBackend(sessionFactory: () => session),
            home: cameraLauncher(
              CameraScreen(clock: () => now),
              (result) => pages = result,
            ),
          ),
        );
        await t.tap(find.text('Scan'));
        await t.pumpAndSettle();
        for (; index < (trial == 'single' ? 1 : 4); index++) {
          session.emitFrame();
          await t.pump();
          now = now.add(const Duration(milliseconds: 170));
        }
        if (trial == 'stale') now = now.add(const Duration(seconds: 1));
        expect(session.takePictureCalls, 0);
        await t.tap(find.byTooltip('Capture page'));
        await flushIoAndSettle(t);
        await t.tap(find.text('Review (1)'));
        await t.pumpAndSettle();
        expect(
          pages!.single.toRecipe().quad,
          trial == 'matching' ? still.quad : null,
        );
      });
    }

    testWidgets('manual shutter captures page and Review returns drafts', (
      tester,
    ) async {
      final engine = FakeScanEngine();
      final backend = _FakeCameraBackend(
        sessionFactory: () => _FakeCameraSession(capturePath: sampleImage1),
      );
      List<PageDraft>? result;

      await tester.pumpWidget(
        wrapApp(
          engine: engine,
          cameraBackend: backend,
          home: cameraLauncher(const CameraScreen(), (pages) => result = pages),
        ),
      );

      await tester.tap(find.text('Scan'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('fake_camera_preview')), findsOneWidget);

      await tester.tap(find.byTooltip('Capture page'));
      await flushIoAndSettle(tester);

      expect(engine.calls, contains('importImage'));
      expect(engine.calls, contains('detectDocument'));
      expect(find.text('Review (1)'), findsOneWidget);

      await tester.tap(find.text('Review (1)'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result, hasLength(1));
      expect(result!.first.quad, engine.detection!.quad);
      expect(result!.first.cropReview, CropReview.automatic);
    });

    testWidgets(
      'a stalled still fit releases the shutter with the full photo',
      (t) async {
        final engine = _DelayedStill();
        final session = _TemporaryCameraSession(capturePath: sampleImage1);
        final original = File(sampleImage1);
        List<PageDraft>? scans;
        await t.pumpWidget(
          wrapApp(
            engine: engine,
            cameraBackend: _FakeCameraBackend(sessionFactory: () => session),
            home: cameraLauncher(
              const CameraScreen(),
              (pages) => scans = pages,
            ),
          ),
        );
        await t.tap(find.text('Scan'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Capture page'));
        await flushIoAndSettle(t, ready: () => engine.started);
        expect(original.existsSync(), isTrue, reason: 'fit still pending');
        await t.pump(const Duration(seconds: 6));
        await t.pump();
        expect(find.text('Review (1)').hitTestable(), findsOneWidget);
        await flushIoAndSettle(t, ready: () => !original.existsSync());
        expect(original.existsSync(), isFalse);
        engine.pending.complete(engine.detection);
        await t.pump();
        await t.tap(find.text('Review (1)'));
        await t.pumpAndSettle();
        expect(scans!.single.toRecipe().quad, isNull);
        expect(scans!.single.cropReview, CropReview.fullImage);
        expect(File(scans!.single.sourcePath).existsSync(), isTrue);
        expect(session.takePictureCalls, 1);
      },
    );

    for (final recover in [true, false]) {
      testWidgets(
        'interrupted import keeps the shot until ${recover ? 'retry' : 'discard'}',
        (t) async {
          final engine = _InterruptedImport();
          final original = File(sampleImage1);
          final session = _TemporaryCameraSession(capturePath: sampleImage1);
          List<PageDraft>? scans;
          await t.pumpWidget(
            wrapApp(
              engine: engine,
              cameraBackend: _FakeCameraBackend(sessionFactory: () => session),
              home: cameraLauncher(
                const CameraScreen(),
                (pages) => scans = pages,
              ),
            ),
          );
          await t.tap(find.text('Scan'));
          await t.pumpAndSettle();
          await t.tap(find.byTooltip('Capture page'));
          final dialog = find.byType(AlertDialog);
          await flushIoAndSettle(
            t,
            ready: () =>
                dialog.evaluate().isNotEmpty ||
                find
                    .text('Capture failed. Please try again.')
                    .evaluate()
                    .isNotEmpty,
          );
          expect(original.existsSync(), isTrue);
          expect(engine.partials.single.existsSync(), isFalse);
          await t.binding.handlePopRoute();
          await t.pump(const Duration(milliseconds: 400));
          expect(dialog, findsOneWidget);
          expect(original.readAsBytesSync(), FakeScanEngine.tinyJpeg);
          if (recover) {
            await t.tap(find.text('Try again').hitTestable());
            await flushIoAndSettle(
              t,
              ready: () =>
                  engine.inputs.length == 2 && dialog.evaluate().isNotEmpty,
            );
            expect(engine.partials.last.existsSync(), isFalse);
            expect(original.existsSync(), isTrue);
            engine.fail = false;
          }
          await t.tap(
            find.text(recover ? 'Try again' : 'Discard').hitTestable(),
          );
          await flushIoAndSettle(t, ready: () => !original.existsSync());
          await t.pumpAndSettle();
          expect(dialog, findsNothing);
          expect(session.takePictureCalls, 1);
          expect(engine.inputs, List.filled(recover ? 3 : 1, sampleImage1));
          expect(find.text('Manual'), findsOneWidget);
          expect(find.text('Capture failed. Please try again.'), findsNothing);
          if (recover) {
            await t.tap(find.text('Review (1)'));
            await t.pumpAndSettle();
            expect(
              File(scans!.single.sourcePath).readAsBytesSync(),
              FakeScanEngine.tinyJpeg,
            );
          } else {
            expect(find.text('Review (1)'), findsNothing);
            expect(engine.calls, isNot(contains('detectDocument')));
          }
        },
      );
    }

    testWidgets(
      'disables shutter while saving so rapid taps do not double capture',
      (tester) async {
        final engine = FakeScanEngine();
        final completer = Completer<String>();
        final session = _FakeCameraSession(
          capturePath: sampleImage1,
          pictureCompleter: completer,
        );
        final backend = _FakeCameraBackend(sessionFactory: () => session);

        await tester.pumpWidget(
          wrapApp(
            engine: engine,
            cameraBackend: backend,
            home: const CameraScreen(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Capture page'));
        await tester.pump();
        expect(session.takePictureCalls, 1);

        // Tapping again while saving is ignored.
        await tester.tap(find.byTooltip('Capture page'));
        await tester.pump();
        expect(session.takePictureCalls, 1);

        completer.complete(sampleImage1);
        await flushIoAndSettle(tester);
        expect(find.text('Review (1)'), findsOneWidget);
      },
    );

    testWidgets('live detection triggers auto capture once when stable', (
      tester,
    ) async {
      final engine = FakeScanEngine();
      final session = _FakeCameraSession(capturePath: sampleImage1);
      final backend = _FakeCameraBackend(sessionFactory: () => session);
      var now = DateTime(2026, 12, 5, 12, 0, 0);

      await tester.pumpWidget(
        wrapApp(
          engine: engine,
          cameraBackend: backend,
          home: CameraScreen(
            clock: () => now,
            minDetectInterval: const Duration(milliseconds: 165),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Emit first frame at t=0.
      session.emitFrame();
      await tester.pump();
      expect(engine.calls.where((c) => c == 'detectDocumentLuma').length, 1);

      // Frame 50ms later is dropped by throttling.
      now = now.add(const Duration(milliseconds: 50));
      session.emitFrame();
      await tester.pump();
      expect(engine.calls.where((c) => c == 'detectDocumentLuma').length, 1);

      // Frame at t=1100ms completes stability window -> auto capture fires once.
      now = now.add(const Duration(milliseconds: 1050));
      session.emitFrame();
      await flushIoAndSettle(tester);

      expect(session.takePictureCalls, 1);
      expect(find.text('Review (1)'), findsOneWidget);
    });

    testWidgets('resume does not overlap an unfinished live fit', (t) async {
      final first = Completer<ScanDetection?>();
      var attempts = 0;
      final engine = _UnstablePreview(() async {
        attempts++;
        return attempts == 1 ? first.future : null;
      });
      final backend = _FakeCameraBackend(
        sessionFactory: () => _FakeCameraSession(capturePath: sampleImage1),
      );
      var now = DateTime.utc(2026);
      await t.pumpWidget(
        wrapApp(
          engine: engine,
          cameraBackend: backend,
          home: CameraScreen(clock: () => now),
        ),
      );
      await t.pumpAndSettle();
      backend.sessions.single.emitFrame();
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(backend.sessions, hasLength(2));
      now = now.add(const Duration(seconds: 2));
      backend.sessions.last.emitFrame();
      await t.pump();
      expect(attempts, 1);
      first.complete(engine.detection);
      await t.pumpAndSettle();
      expect(find.text('Hold still'), findsNothing);
      now = now.add(const Duration(milliseconds: 200));
      backend.sessions.last.emitFrame();
      await t.pump();
      expect(attempts, 2);
    });

    for (final interruption in ['resume', 'frame timeout', 'failed retry']) {
      testWidgets(
        '$interruption compares against the last shot, not the first frame back',
        (t) async {
          var now = DateTime.utc(2026);
          final backend = _FakeCameraBackend(
            sessionFactory: () => _FakeCameraSession(capturePath: sampleImage1),
          );
          await t.pumpWidget(
            wrapApp(
              engine: FakeScanEngine(),
              cameraBackend: backend,
              home: CameraScreen(clock: () => now),
            ),
          );
          await t.pumpAndSettle();
          Future<void> showPage(int page, int frames) async {
            final bytes = Uint8List(256 * 192)..fillRange(0, 256 * 192, 222);
            for (var y = 29; y < 165; y++) {
              if (y % (page == 1 ? 9 : 13) == 0) {
                bytes.fillRange(
                  y * 256 + 37,
                  y * 256 + (page == 1 ? 215 : 160),
                  38,
                );
              }
            }
            final frame = CameraLumaFrame(
              luma: bytes,
              width: 256,
              height: 192,
              rowStride: 256,
              sensorOrientation: 90,
            );
            for (var i = 0; i < frames; i++) {
              backend.sessions.last.frameCallback!(frame);
              await t.pump();
              now = now.add(const Duration(milliseconds: 200));
            }
          }

          Future<void> interrupt() async {
            now = now.add(const Duration(seconds: 5));
            if (interruption == 'resume') {
              t.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.inactive,
              );
              await t.pumpAndSettle();
              t.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
              await t.pumpAndSettle();
            } else {
              await t.pump(const Duration(seconds: 5));
            }
          }

          int shots() =>
              backend.sessions.fold(0, (n, s) => n + s.takePictureCalls);
          await showPage(1, 6);
          await flushIoAndSettle(t);
          expect(find.text('Review (1)'), findsOneWidget);
          if (interruption == 'failed retry') {
            final session = backend.sessions.single;
            final failure = session.pictureCompleter = Completer<String>();
            await showPage(2, 8);
            expect(shots(), 2);
            failure.completeError(StateError('camera unavailable'));
            await t.pumpAndSettle();
            session.pictureCompleter = null;
            await t.tap(find.text('Manual'));
            await t.pump();
            await showPage(1, 9);
            expect(shots(), 2, reason: 'the first page was already saved');
            await showPage(2, 9);
            await flushIoAndSettle(t);
            expect(shots(), 3);
            expect(find.text('Review (2)'), findsOneWidget);
            return;
          }
          await interrupt();
          await showPage(1, 9);
          expect(shots(), 1);
          await showPage(2, 4);
          await interrupt();
          await showPage(2, 4);
          expect(shots(), 1, reason: 'a partial hold must not survive the gap');
          await showPage(2, 5);
          await flushIoAndSettle(t);
          expect(shots(), 2);
          expect(find.text('Review (2)'), findsOneWidget);
        },
      );
    }

    testWidgets(
      'a failed automatic shot stops retrying but manual retry still works',
      (t) async {
        final failure = Completer<String>();
        final session = _FakeCameraSession(
          capturePath: sampleImage1,
          pictureCompleter: failure,
        );
        var now = DateTime.utc(2026);
        await t.pumpWidget(
          wrapApp(
            engine: FakeScanEngine(),
            cameraBackend: _FakeCameraBackend(sessionFactory: () => session),
            home: CameraScreen(clock: () => now),
          ),
        );
        await t.pumpAndSettle();
        for (var i = 0; i < 32; i++) {
          session.emitFrame();
          await t.pump();
          if (i == 5) {
            expect(session.takePictureCalls, 1);
            failure.completeError(StateError('camera unavailable'));
            await t.pump();
            expect(
              find.text('Capture failed. Please try again.'),
              findsOneWidget,
            );
          }
          now = now.add(const Duration(milliseconds: 200));
        }
        expect(session.takePictureCalls, 1);
        session.pictureCompleter = null;
        await t.tap(find.byTooltip('Capture page'));
        await flushIoAndSettle(t);
        expect(find.text('Review (1)'), findsOneWidget);
        expect(session.takePictureCalls, 2);
      },
    );

    testWidgets('shows permission denied message cleanly', (tester) async {
      final engine = FakeScanEngine();
      final backend = _FakeCameraBackend(
        error: const CameraAccessException(CameraErrorKind.permissionDenied),
      );

      await tester.pumpWidget(
        wrapApp(
          engine: engine,
          cameraBackend: backend,
          home: const CameraScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Camera permission needed'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('cycles flash mode and toggles auto/manual capture', (
      tester,
    ) async {
      final engine = FakeScanEngine();
      final session = _FakeCameraSession(capturePath: sampleImage1);
      final backend = _FakeCameraBackend(sessionFactory: () => session);

      await tester.pumpWidget(
        wrapApp(
          engine: engine,
          cameraBackend: backend,
          home: const CameraScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(session.flashMode, CaptureFlashMode.off);
      await tester.tap(find.byTooltip('Flash off'));
      await tester.pump();
      expect(session.flashMode, CaptureFlashMode.auto);

      await tester.tap(find.byTooltip('Flash auto'));
      await tester.pump();
      expect(session.flashMode, CaptureFlashMode.torch);

      await tester.tap(find.byTooltip('Torch on'));
      await tester.pump();
      expect(session.flashMode, CaptureFlashMode.off);

      expect(find.text('Auto'), findsOneWidget);
      await tester.tap(find.text('Auto'));
      await tester.pump();
      expect(find.text('Manual'), findsOneWidget);
    });

    for (final granted in [true, false]) {
      testWidgets(
        'permission dialog: ${granted ? "allow" : "deny"} without a spurious reopen',
        (tester) async {
          final authorization = Completer<bool>();
          final backend = _FakeCameraBackend(
            authorization: authorization,
            sessionFactory: () => _FakeCameraSession(capturePath: sampleImage1),
          );
          await tester.pumpWidget(
            wrapApp(
              engine: FakeScanEngine(),
              cameraBackend: backend,
              home: const CameraScreen(),
            ),
          );
          await tester.pump();
          expect(backend.openCount, 1);
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          if (!granted) {
            // Some hosts report a full pause before returning the permission result.
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.paused,
            );
          }
          await tester.pump();
          expect(find.text('Could not open camera'), findsNothing);
          expect(find.text('Camera permission needed'), findsNothing);
          authorization.complete(granted);
          await tester.pump();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pumpAndSettle();
          expect(backend.openCount, 1);
          if (granted) {
            expect(backend.sessions.single.disposed, false);
            expect(
              find.byKey(const ValueKey('fake_camera_preview')),
              findsOneWidget,
            );
          } else {
            expect(find.text('Camera permission needed'), findsOneWidget);
            expect(backend.sessions, isEmpty);
          }
        },
      );
    }

    testWidgets(
      'permission granted in the background is released before reopening on resume',
      (tester) async {
        final authorization = Completer<bool>();
        final backend = _FakeCameraBackend(
          authorization: authorization,
          sessionFactory: () => _FakeCameraSession(capturePath: sampleImage1),
        );
        await tester.pumpWidget(
          wrapApp(
            engine: FakeScanEngine(),
            cameraBackend: backend,
            home: const CameraScreen(),
          ),
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        authorization.complete(true);
        await tester.pump();
        expect(backend.sessions.single.disposed, true);
        expect(find.text('Could not open camera'), findsNothing);
        expect(find.byKey(const ValueKey('fake_camera_preview')), findsNothing);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(backend.sessions.length, 2);
        expect(backend.sessions.last.disposed, false);
      },
    );

    testWidgets(
      'focus loss explains the paused preview and resume restores it',
      (tester) async {
        final engine = FakeScanEngine();
        final backend = _FakeCameraBackend(
          sessionFactory: () => _FakeCameraSession(capturePath: sampleImage1),
        );

        await tester.pumpWidget(
          wrapApp(
            engine: engine,
            cameraBackend: backend,
            home: const CameraScreen(),
          ),
        );
        await tester.pumpAndSettle();
        expect(backend.openCount, 1);
        expect(backend.sessions.first.disposed, isFalse);

        final paused = find.text('Camera paused. Return to the app to resume.');
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pumpAndSettle();
        expect(paused, findsOneWidget);
        expect(find.byKey(const ValueKey('fake_camera_preview')), findsNothing);
        expect(find.text('Could not open camera'), findsNothing);
        expect(backend.sessions.first.disposed, isTrue);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pumpAndSettle();
        expect(backend.openCount, 1);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(backend.openCount, 2);
        expect(backend.sessions.last.disposed, isFalse);
        expect(paused, findsNothing);
        expect(
          find.byKey(const ValueKey('fake_camera_preview')),
          findsOneWidget,
        );
      },
    );
    testWidgets('releases camera on pause and re-opens on resume', (
      tester,
    ) async {
      final engine = FakeScanEngine();
      final backend = _FakeCameraBackend(
        sessionFactory: () => _FakeCameraSession(capturePath: sampleImage1),
      );

      await tester.pumpWidget(
        wrapApp(
          engine: engine,
          cameraBackend: backend,
          home: const CameraScreen(),
        ),
      );
      await tester.pumpAndSettle();
      expect(backend.openCount, 1);
      expect(backend.sessions.first.disposed, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(backend.sessions.first.disposed, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(backend.openCount, 2);
      expect(backend.sessions.last.disposed, isFalse);
    });
  });

  group('scan_flow entry points', () {
    testWidgets('a tilted page keeps its corners for a confirmed paper ratio', (
      t,
    ) async {
      const q = ScanQuad(
        tl: ScanPoint(x: .185, y: .226),
        tr: ScanPoint(x: .815, y: .226),
        br: ScanPoint(x: .700, y: .674),
        bl: ScanPoint(x: .300, y: .674),
      );
      final engine = FakeScanEngine(
        detection: const ScanDetection(quad: q, confidence: 1),
      );
      List<PageDraft>? result;
      await t.pumpWidget(
        wrapApp(
          engine: engine,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await startImportFlow(context, [sampleImage1]);
                },
                child: const Text('Import'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Import'));
      await flushIoAndSettle(t);
      final notice = find.text('Full image kept. Tap to set proportions.');
      expect(notice.hitTestable(), findsOneWidget);
      await t.tap(notice);
      await t.pumpAndSettle();
      final crop = find.byType(CropScreen);
      expect(t.widget<CropScreen>(crop).initialQuad, q);
      await t.tap(find.byTooltip('Cancel'));
      await t.pumpAndSettle();
      await t.tap(notice);
      await t.pumpAndSettle();
      expect(t.widget<CropScreen>(crop).initialQuad, q);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(find.text('Use estimate').hitTestable(), findsOneWidget);
      await t.tap(find.text('Back to crop'));
      await t.pumpAndSettle();
      await t.tap(find.byType(DropdownButton<CropPaper>));
      await t.pumpAndSettle();
      await t.tap(find.text('A4 · portrait').hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('Done'));
      await flushIoAndSettle(t);
      expect(notice, findsNothing);
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(result!.single.toRecipe().quad, q);
      expect(result!.single.toRecipe().aspectRatio, 210 / 297);
      expect(engine.calls.where((c) => c == 'detectDocument'), hasLength(1));
    });

    testWidgets('startImportFlow detects pages and returns reviewed drafts', (
      tester,
    ) async {
      final engine = FakeScanEngine();
      List<PageDraft>? imported;

      await tester.pumpWidget(
        wrapApp(
          engine: engine,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  imported = await startImportFlow(context, [
                    sampleImage1,
                    sampleImage2,
                  ]);
                },
                child: const Text('Import'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Import'));
      await tester.pump(const Duration(milliseconds: 350));
      await flushIoAndSettle(tester);

      expect(engine.calls.where((c) => c == 'detectDocument').length, 2);
      expect(find.text('1 / 2'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(imported, isNotNull);
      expect(imported, hasLength(2));
      expect(imported![0].sourcePath, sampleImage1);
      expect(imported![1].sourcePath, sampleImage2);
      expect(imported![0].quad, engine.detection!.quad);
    });

    testWidgets('editPageFlow returns updated single draft', (tester) async {
      final engine = FakeScanEngine();
      PageDraft? edited;

      await tester.pumpWidget(
        wrapApp(
          engine: engine,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  edited = await editPageFlow(
                    context,
                    PageDraft(
                      sourcePath: sampleImage1,
                      filter: ScanFilter.original,
                    ),
                  );
                },
                child: const Text('Edit'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Edit'));
      await tester.pump(const Duration(milliseconds: 350));
      await flushIoAndSettle(tester);

      await tester.tap(find.text('Rotate'));
      await flushIoAndSettle(tester);
      await tester.tap(find.text('Lighten'));
      await flushIoAndSettle(tester);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(edited, isNotNull);
      expect(edited!.rotation, ScanRotation.deg90);
      expect(edited!.filter, ScanFilter.lighten);
    });

    testWidgets(
      'CameraScreen applies settings.defaultFilter to captured drafts',
      (tester) async {
        final engine = FakeScanEngine();
        final backend = _FakeCameraBackend(
          sessionFactory: () => _FakeCameraSession(capturePath: sampleImage1),
        );
        List<PageDraft>? result;

        await tester.pumpWidget(
          wrapApp(
            engine: engine,
            cameraBackend: backend,
            settings: const AppSettings(defaultFilter: ScanFilter.blackWhite),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await Navigator.of(context).push<List<PageDraft>>(
                      MaterialPageRoute(builder: (_) => const CameraScreen()),
                    );
                  },
                  child: const Text('Scan'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Scan'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Capture page'));
        await flushIoAndSettle(tester);

        await tester.tap(find.text('Review (1)'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result, hasLength(1));
        expect(result!.first.filter, ScanFilter.blackWhite);
      },
    );

    testWidgets(
      'startImportFlow applies settings.defaultFilter to imported drafts',
      (tester) async {
        final engine = FakeScanEngine();
        List<PageDraft>? imported;

        await tester.pumpWidget(
          wrapApp(
            engine: engine,
            settings: const AppSettings(defaultFilter: ScanFilter.grayscale),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    imported = await startImportFlow(context, [
                      sampleImage1,
                      sampleImage2,
                    ]);
                  },
                  child: const Text('Import'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Import'));
        await tester.pump(const Duration(milliseconds: 350));
        await flushIoAndSettle(tester);

        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(imported, isNotNull);
        expect(imported, hasLength(2));
        expect(imported![0].filter, ScanFilter.grayscale);
        expect(imported![1].filter, ScanFilter.grayscale);
      },
    );
  });

  group('CaptureResolution mapping and CameraScreen wiring', () {
    test('maps every CaptureResolution preset to ordered ResolutionPreset fallbacks', () {
      expect(cameraResolutionFallbackChain(CaptureResolution.compact), [
        ResolutionPreset.high,
        ResolutionPreset.medium,
      ]);
      expect(cameraResolutionFallbackChain(CaptureResolution.standard), [
        ResolutionPreset.veryHigh,
        ResolutionPreset.high,
      ]);
      expect(cameraResolutionFallbackChain(CaptureResolution.high), [
        ResolutionPreset.ultraHigh,
        ResolutionPreset.veryHigh,
        ResolutionPreset.high,
      ]);
    });

    testWidgets(
      'CameraScreen passes configured CaptureResolution to CameraBackend.open',
      (tester) async {
        for (final resolution in CaptureResolution.values) {
          final engine = FakeScanEngine();
          final backend = _FakeCameraBackend(
            sessionFactory: () => _FakeCameraSession(capturePath: sampleImage1),
          );

          await tester.pumpWidget(
            wrapApp(
              engine: engine,
              cameraBackend: backend,
              settings: AppSettings(captureResolution: resolution),
              home: const CameraScreen(),
            ),
          );
          await tester.pumpAndSettle();

          expect(backend.openCount, 1);
          expect(backend.lastResolution, resolution);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        }
      },
    );
  });
}
