import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Supplies a writable temporary directory for imported camera captures and
/// review preview proxies. Tests override this to avoid platform channels.
final captureTempDirProvider = Provider<Future<Directory> Function()>(
  (ref) => getTemporaryDirectory,
);

int _fileSequence = 0;

/// Creates a unique `.jpg` path inside a `scanworkshop_capture` subdirectory of
/// [baseDir].
Future<String> createCaptureTempFilePath(
  Directory baseDir, {
  String prefix = 'capture',
}) async {
  final dir = Directory(p.join(baseDir.path, 'scanworkshop_capture'));
  await dir.create(recursive: true);
  _fileSequence += 1;
  final stamp = DateTime.now().microsecondsSinceEpoch;
  return p.join(dir.path, '${prefix}_${stamp}_$_fileSequence.jpg');
}
