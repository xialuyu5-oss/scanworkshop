import 'dart:convert';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:scanworkshop/engine/rust_scan_engine.dart';
import 'package:scanworkshop/engine/scan_engine.dart';
import 'package:scanworkshop/src/rust/frb_generated.dart';

void main() {
  test('known dimensions rectify all 24 evaluation photos within one percent', () async {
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
    }
    for (final result in [('auto', auto), ('locked', locked)]) {
      final sorted = result.$2..sort();
      final mean = sorted.reduce((a, b) => a + b) / sorted.length;
      // ignore: avoid_print
      print(
        '${result.$1} mean=${mean.toStringAsFixed(3)}% worst=${sorted.last.toStringAsFixed(3)}%',
      );
    }
  });
}
