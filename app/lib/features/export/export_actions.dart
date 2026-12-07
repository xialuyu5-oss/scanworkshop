import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'export_service.dart';

/// Shares the files of an export and returns whether the user completed it.
typedef ExportShareHandler = Future<bool> Function(ExportResult result);

/// Saves the files of an export and returns whether anything was saved.
typedef ExportSaveHandler = Future<bool> Function(ExportResult result);

/// Share implementation used by the export UI. Tests override it.
final exportShareHandlerProvider = Provider<ExportShareHandler>(
  (ref) => shareExportResult,
);

/// Save implementation used by the export UI. Tests override it.
final exportSaveHandlerProvider = Provider<ExportSaveHandler>(
  (ref) => saveExportResult,
);

/// Shares exported files through the platform share sheet.
Future<bool> shareExportResult(ExportResult result) async {
  if (result.files.isEmpty) return false;
  final files = result.files
      .map(
        (file) =>
            XFile(file.path, mimeType: file.mimeType, name: file.fileName),
      )
      .toList(growable: false);
  await result.verifyBeforeDelivery?.call();
  final shareResult = await SharePlus.instance.share(
    ShareParams(
      files: files,
      fileNameOverrides: result.files.map((file) => file.fileName).toList(),
      title: result.title,
    ),
  );
  return shareResult.status != ShareResultStatus.dismissed;
}

/// Saves exported files with the platform save dialog on desktop platforms.
/// On phones the system share sheet is the supported way to export files.
Future<bool> saveExportResult(ExportResult result) async {
  if (result.files.isEmpty) return false;
  if (Platform.isAndroid || Platform.isIOS) {
    return shareExportResult(result);
  }

  final first = result.files.first;
  final location = await getSaveLocation(
    acceptedTypeGroups: [_typeGroupFor(first)],
    suggestedName: first.fileName,
  );
  if (location == null) return false;
  await result.verifyBeforeDelivery?.call();

  if (result.files.length == 1) {
    await File(first.path).copy(location.path);
    return true;
  }

  final directory = p.dirname(location.path);
  final extension = p.extension(location.path);
  var base = p.basenameWithoutExtension(location.path);
  base = base.replaceAll(RegExp(r'[_-]001$'), '');

  for (var i = 0; i < result.files.length; i++) {
    final source = result.files[i];
    final targetPath = i == 0
        ? location.path
        : _availablePath(
            directory,
            '${base}_${(i + 1).toString().padLeft(3, '0')}$extension',
          );
    await File(source.path).copy(targetPath);
  }
  return true;
}

XTypeGroup _typeGroupFor(ExportFile file) {
  final extension = p.extension(file.fileName).replaceFirst('.', '');
  return XTypeGroup(
    extensions: extension.isEmpty ? null : [extension],
    mimeTypes: [file.mimeType],
  );
}

String _availablePath(String directory, String fileName) {
  var candidate = p.join(directory, fileName);
  if (!File(candidate).existsSync()) return candidate;
  final extension = p.extension(fileName);
  final stem = p.basenameWithoutExtension(fileName);
  for (var i = 2; i < 1000; i++) {
    candidate = p.join(directory, '$stem ($i)$extension');
    if (!File(candidate).existsSync()) return candidate;
  }
  return p.join(
    directory,
    '$stem-${DateTime.now().microsecondsSinceEpoch}$extension',
  );
}
