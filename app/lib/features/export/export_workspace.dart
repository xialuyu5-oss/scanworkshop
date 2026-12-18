import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const _prefix = 'scanworkshop_export_';
const _marker = '.sw-export-v1';

/// Keep attachments separate from originals, previews and the document library.
Future<Directory> exportTempRoot() async {
  final cache = await getTemporaryDirectory();
  final root = Directory(p.join(cache.path, 'sw_exports'));
  await root.create();
  if (!await _regular(root.path, FileSystemEntityType.directory)) {
    throw const FileSystemException('Invalid export directory');
  }
  return root;
}

Future<bool> _regular(String path, FileSystemEntityType type) async =>
    await FileSystemEntity.type(path, followLinks: false) == type;

/// Staging files owned by one export, not the user's selected destination.
class ExportWorkspace {
  ExportWorkspace._(this.directory);

  final Directory directory;
  File get _manifest => File(p.join(directory.path, _marker));
  bool _readerPending = false;

  /// Name confirmed by the destination after saving. Never the staged path.
  String? savedDisplayName;

  /// The OS may have handed out a URI without reporting a chooser result.
  bool get readerPending => _readerPending;

  /// Never reuse the directory from a previous share.
  static Future<ExportWorkspace> create(Directory root) async =>
      ExportWorkspace._(await root.createTemp(_prefix));

  /// Record ownership before the encoder can leave a partial output.
  Future<String> reserve(String name) async {
    if (!_safeName(name)) throw ArgumentError.value(name, 'name');
    await _manifest.writeAsString('$name\n', mode: FileMode.append);
    return p.join(directory.path, name);
  }

  static bool _safeName(String name) =>
      name.isNotEmpty &&
      name != '.' &&
      name != '..' &&
      name != _marker &&
      !name.contains(RegExp(r'[/\\:\r\n]'));

  /// Some share targets open files after the platform callback.
  Future<void> retainForReader() async {
    _readerPending = true;
    try {
      await _manifest.setLastModified(DateTime.now());
    } on FileSystemException {
      // The system can evict cached files at any time.
    }
  }

  /// Do not follow links or remove other files placed beside the export.
  Future<void> release() async {
    try {
      if (!await _regular(directory.path, FileSystemEntityType.directory)) {
        return;
      }
      if (await _regular(_manifest.path, FileSystemEntityType.file)) {
        for (final name in await _manifest.readAsLines()) {
          if (!_safeName(name)) continue;
          final path = p.join(directory.path, name);
          if (await _regular(path, FileSystemEntityType.file)) {
            await File(path).delete();
          }
        }
        await _manifest.delete();
      }
      if (await directory.list(followLinks: false).isEmpty) {
        await directory.delete();
      }
    } on FileSystemException {
      // Leave a busy attachment for the next startup.
    } on FormatException {
      // An unreadable manifest is not proof of ownership.
    }
  }

  /// Run at startup. Reader copies get a full day before they can expire.
  static Future<void> expireOldShares({Directory? root, DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(const Duration(hours: 24));
    try {
      final cache = root ?? await exportTempRoot();
      await for (final entry in cache.list(followLinks: false)) {
        if (entry is! Directory ||
            !p.basename(entry.path).startsWith(_prefix)) {
          continue;
        }
        final workspace = ExportWorkspace._(entry);
        final manifest = workspace._manifest;
        if (await _regular(manifest.path, FileSystemEntityType.file) &&
            (await manifest.lastModified()).isBefore(cutoff)) {
          await workspace.release();
        }
      }
    } on Exception {
      // Cache maintenance must not block opening the library.
    }
  }
}
