import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'app/app.dart';
import 'data/database.dart';
import 'data/settings.dart';
import 'features/export/export_workspace.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LucideIcons.forceCompileTimeTreeShaking();
  await RustLib.init();
  unawaited(ExportWorkspace.expireOldShares());

  final db = AppDatabase();
  final initialSettings = await readSettingsFromDb(db);

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWith((ref) {
          ref.onDispose(db.close);
          return db;
        }),
        initialSettingsProvider.overrideWithValue(initialSettings),
      ],
      child: const ScanWorkshopApp(),
    ),
  );
}
