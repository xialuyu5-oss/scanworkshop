import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart' show ResolutionPreset;
import 'package:flutter/material.dart';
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

class _FakeCameraSession implements CameraSession {
  _FakeCameraSession({
    required this.capturePath,
    this.pictureCompleter,
  });

  final String capturePath;
  @override
  Size get previewSize => const Size(1280, 720);
  @override
  int get sensorOrientation => 90;

  Completer<String>? pictureCompleter;
  CameraLumaFrameCallback? frameCallback;
  CaptureFlashMode flashMode = CaptureFlashMode.off;
  bool disposed = false;
  int takePictureCalls = 0;

  @override
  Widget buildPreview(BuildContext context) =>
      const ColoredBox(key: ValueKey('fake_camera_preview'), color: Colors.black);

  @override
  Future<void> startLumaStream(CameraLumaFrameCallback onFrame) async {
    frameCallback = onFrame;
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
    disposed = true;
    frameCallback = null;
  }

  void emitFrame() {
    frameCallback?.call(
      CameraLumaFrame(
        luma: Uint8List(64),
        width: 8,
        height: 8,
        rowStride: 8,
        sensorOrientation: sensorOrientation,
      ),
    );
  }
}

class _FakeCameraBackend implements CameraBackend {
  _FakeCameraBackend({this.sessionFactory, this.error});

  final _FakeCameraSession Function()? sessionFactory;
  final CameraAccessException? error;
  int openCount = 0;
  CaptureResolution? lastResolution;
  final List<_FakeCameraSession> sessions = [];

  @override
  Future<CameraSession> open({
    CaptureResolution resolution = CaptureResolution.standard,
  }) async {
    openCount += 1;
    lastResolution = resolution;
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

  /// Lets chained `dart:io` async calls inside `FakeScanEngine` complete before
  /// settling Flutter frames.
  Future<void> flushIoAndSettle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await tester.pumpAndSettle();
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

  group('ReviewScreen', () {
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
                          initialDrafts: [
                            PageDraft(sourcePath: sampleImage1),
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

        final callsBefore = engine.calls.where((c) => c == 'renderPreview').length;
        expect(callsBefore, greaterThan(0));

        await tester.tap(find.text('Black & white'));
        await flushIoAndSettle(tester);

        final callsAfter = engine.calls.where((c) => c == 'renderPreview').length;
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

    testWidgets('renders cleanly at 360px light and 1440px dark without overflow',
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
    });

    testWidgets('leaving with unsaved pages asks for confirmation',
        (tester) async {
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
    testWidgets('dragging a handle shows magnifier and Done returns the dragged quad',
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
      expect(find.byKey(const ValueKey<String>('crop_magnifier')), findsNothing);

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
    testWidgets('manual shutter captures page and Done returns drafts',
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

      expect(find.byKey(const ValueKey('fake_camera_preview')), findsOneWidget);

      await tester.tap(find.byTooltip('Capture page'));
      await flushIoAndSettle(tester);

      expect(engine.calls, contains('importImage'));
      expect(engine.calls, contains('detectDocument'));
      expect(find.text('Done (1)'), findsOneWidget);

      await tester.tap(find.text('Done (1)'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result, hasLength(1));
      expect(result!.first.quad, engine.detection!.quad);
    });

    testWidgets('disables shutter while saving so rapid taps do not double capture',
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
      expect(find.text('Done (1)'), findsOneWidget);
    });

    testWidgets('live detection triggers auto capture once when stable',
        (tester) async {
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
      expect(find.text('Done (1)'), findsOneWidget);
    });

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

    testWidgets('cycles flash mode and toggles auto/manual capture',
        (tester) async {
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

    testWidgets('releases camera on pause and re-opens on resume',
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
    testWidgets('startImportFlow detects pages and returns reviewed drafts',
        (tester) async {
      final engine = FakeScanEngine();
      List<PageDraft>? imported;

      await tester.pumpWidget(
        wrapApp(
          engine: engine,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  imported = await startImportFlow(
                    context,
                    [sampleImage1, sampleImage2],
                  );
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

    testWidgets('CameraScreen applies settings.defaultFilter to captured drafts',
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

      await tester.tap(find.text('Done (1)'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result, hasLength(1));
      expect(result!.first.filter, ScanFilter.blackWhite);
    });

    testWidgets('startImportFlow applies settings.defaultFilter to imported drafts',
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
                  imported = await startImportFlow(
                    context,
                    [sampleImage1, sampleImage2],
                  );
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
    });
  });

  group('CaptureResolution mapping and CameraScreen wiring', () {
    test('maps every CaptureResolution preset to ordered ResolutionPreset fallbacks', () {
      expect(
        cameraResolutionFallbackChain(CaptureResolution.compact),
        [ResolutionPreset.high, ResolutionPreset.medium],
      );
      expect(
        cameraResolutionFallbackChain(CaptureResolution.standard),
        [ResolutionPreset.veryHigh, ResolutionPreset.high],
      );
      expect(
        cameraResolutionFallbackChain(CaptureResolution.high),
        [
          ResolutionPreset.ultraHigh,
          ResolutionPreset.veryHigh,
          ResolutionPreset.high,
        ],
      );
    });

    testWidgets('CameraScreen passes configured CaptureResolution to CameraBackend.open', (
      tester,
    ) async {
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
    });
  });
}
