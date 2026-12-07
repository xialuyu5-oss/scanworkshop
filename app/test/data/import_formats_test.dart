import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:scanworkshop/app/file_type_groups.dart';
import 'package:scanworkshop/data/import_service.dart';
import 'package:scanworkshop/engine/fake_scan_engine.dart';

void main() {
  test('picker type group shares the single supported format capability manifest', () {
    final group = scanImageTypeGroup('Images');

    expect(group.extensions, orderedEquals(supportedImageExtensions.toList()));
    expect(group.mimeTypes, orderedEquals(supportedImageMimeTypes));
    expect(group.uniformTypeIdentifiers, orderedEquals(supportedImageUtis));

    // Every declared supported format is included; HEIC/HEIF is honestly excluded.
    expect(
      supportedImageExtensions,
      containsAll(['jpg', 'jpeg', 'png', 'webp', 'bmp', 'tif', 'tiff', 'gif']),
    );
    expect(supportedImageExtensions, isNot(contains('heic')));
    expect(supportedImageExtensions, isNot(contains('heif')));
    expect(supportedImageMimeTypes, isNot(contains('image/heic')));
    expect(supportedImageMimeTypes, isNot(contains('image/heif')));
    expect(supportedImageUtis, isNot(contains('public.heic')));
    expect(supportedImageUtis, isNot(contains('public.heif')));
    expect(supportedImageFormatsLabel(), 'JPG / PNG / WebP / BMP / TIFF / GIF');
  });

  test('importImageFiles accepts all supported extensions and rejects HEIC/HEIF cleanly', () async {
    final tempDir = await Directory.systemTemp.createTemp('sw_import_formats_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final engine = FakeScanEngine();
    final inputs = <String>[];
    for (final ext in supportedImageExtensions) {
      final file = File(p.join(tempDir.path, 'sample.$ext'));
      await file.writeAsBytes(FakeScanEngine.tinyJpeg);
      inputs.add(file.path);
    }
    final heicFile = File(p.join(tempDir.path, 'iphone.heic'));
    await heicFile.writeAsBytes(const [0, 0, 0, 24, 102, 116, 121, 112]);
    final heifFile = File(p.join(tempDir.path, 'photo.HEIF'));
    await heifFile.writeAsBytes(const [0, 0, 0, 24, 102, 116, 121, 112]);
    inputs.addAll([heicFile.path, heifFile.path]);

    final result = await importImageFiles(
      engine: engine,
      inputPaths: inputs,
      tempDirProvider: () async => tempDir,
    );

    expect(result.cancelled, isFalse);
    expect(result.items, hasLength(supportedImageExtensions.length));
    expect(result.failedFiles, ['iphone.heic', 'photo.HEIF']);
    expect(result.unsupportedHeicFiles, ['iphone.heic', 'photo.HEIF']);
    expect(
      engine.calls.where((c) => c == 'importImage'),
      hasLength(supportedImageExtensions.length),
    );
  });
}
