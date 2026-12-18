import 'dart:convert';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:scanworkshop/engine/rust_scan_engine.dart';
import 'package:scanworkshop/engine/scan_engine.dart';
import 'package:scanworkshop/features/capture/page_crop.dart';
import 'package:scanworkshop/src/rust/frb_generated.dart';

void main() {
  test('known dimensions and automatic policy on 24 labelled pages', () async {
    await RustLib.init(
      externalLibrary: ExternalLibrary.open(
        Platform.environment['SCANWORKSHOP_TEST_LIB']!,
      ),
    );
    addTearDown(RustLib.dispose);
    final temp = await Directory.systemTemp.createTemp('sw_crop_eval_');
    addTearDown(() => temp.delete(recursive: true));
    final dir = Directory(
      Platform.environment['SCANWORKSHOP_EVAL_DIR'] ?? '../.agent-logs/eval',
    );
    final samples = await dir
        .list()
        .where((f) => RegExp(r'^\d\d_.*\.json$').hasMatch(p.basename(f.path)))
        .toList();
    expect(samples.length, 24);
    const engine = RustScanEngine();
    final auto = <double>[];
    final locked = <double>[];
    final accepted = <double>[];
    final working = p.join(temp.path, 'working.jpg');
    for (final sample in samples) {
      final truth = jsonDecode(await File(sample.path).readAsString());
      final image = p.join(dir.path, truth['image'] as String);
      final detected = (await engine.detectDocument(image))!;
      final receipt = truth['scene']['document'] == 'receipt';
      // Original raster sizes in tools/eval/make_samples.py.
      final reference = receipt ? 620 / 1370 : 1240 / 1754;
      for (final lock in [false, true]) {
        final rendered = await engine.renderPage(
          inputPath: image,
          outputPath: p.join(temp.path, 'rectified.jpg'),
          recipe: PageRecipe(
            quad: detected.quad,
            filter: ScanFilter.original,
            rotation: ScanRotation.deg0,
            aspectRatio: lock ? (receipt ? reference : 210 / 297) : null,
            brightness: 0,
            contrast: 0,
            sharpen: 0,
          ),
        );
        final error =
            (rendered.width / rendered.height / reference - 1).abs() * 100;
        (lock ? locked : auto).add(error);
        if (lock) expect(error, lessThan(1), reason: p.basename(sample.path));
      }
      // The app fits the orientation-normalised working JPEG, not the input.
      final source = await engine.importImage(
        inputPath: image,
        outputPath: working,
      );
      final draft = await draftFromStill(engine, working, ScanFilter.original);
      final output = await engine.renderPage(
        inputPath: working,
        outputPath: p.join(temp.path, 'policy.jpg'),
        recipe: draft.toRecipe(),
      );
      final action = draft.suggestedCrop != null
          ? 'suggested'
          : draft.cropReview!.name;
      double? error;
      if (draft.quad == fullQuad) {
        expect(draft.toRecipe().quad, isNull);
        expect((output.width, output.height), (source.width, source.height));
      } else {
        error = (output.width / output.height / reference - 1).abs() * 100;
        accepted.add(error);
        expect(error, lessThanOrEqualTo(2), reason: p.basename(sample.path));
      }
      // ignore: avoid_print
      print(
        'policy ${p.basename(sample.path).substring(0, 2)} $action ${error ?? '-'}',
      );
    }
    expect(
      accepted,
      isNotEmpty,
      reason: 'Keeping every full frame is not correction.',
    );
    for (final result in [
      ('direct', auto),
      ('locked', locked),
      ('policy', accepted),
    ]) {
      final sorted = result.$2..sort();
      final mean = sorted.reduce((a, b) => a + b) / sorted.length;
      // ignore: avoid_print
      print(
        '${result.$1} n=${sorted.length} mean=${mean.toStringAsFixed(3)}% worst=${sorted.last.toStringAsFixed(3)}%',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
