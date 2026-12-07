import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings.dart';
import '../../engine/engine_provider.dart';
import '../../engine/page_draft.dart';
import '../../engine/scan_engine.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/tokens.dart';
import 'camera_screen.dart';
import 'review_screen.dart';

/// Entry points of the capture / crop / filter flow. The rest of the app only
/// talks to this file. Signatures are a contract; do not change them.

/// Whether this device scans with a camera (phones and tablets). Desktop
/// platforms import files instead.
bool get cameraCaptureSupported => Platform.isAndroid || Platform.isIOS;

/// Opens the camera, lets the user capture one or more pages, review crop and
/// filter, and returns the pages in capture order. `null` when cancelled.
Future<List<PageDraft>?> startCameraFlow(BuildContext context) async {
  final navigator = Navigator.of(context);
  final captured = await navigator.push<List<PageDraft>>(
    MaterialPageRoute<List<PageDraft>>(
      builder: (_) => const CameraScreen(),
    ),
  );
  if (captured == null || captured.isEmpty || !context.mounted) {
    return null;
  }

  return navigator.push<List<PageDraft>>(
    MaterialPageRoute<List<PageDraft>>(
      builder: (_) => ReviewScreen(
        initialDrafts: captured,
        allowRetake: true,
        onRetake: _captureSinglePageForRetake,
      ),
    ),
  );
}

/// Runs page detection on the given image files (already normalised JPEGs),
/// lets the user review crop and filter, and returns the pages in the given
/// order. `null` when cancelled.
Future<List<PageDraft>?> startImportFlow(
  BuildContext context,
  List<String> imagePaths,
) async {
  if (imagePaths.isEmpty) return null;
  return Navigator.of(context).push<List<PageDraft>>(
    MaterialPageRoute<List<PageDraft>>(
      builder: (_) => _ImportFlowScreen(imagePaths: imagePaths),
    ),
  );
}

/// Re-opens crop and filter for one existing page. `null` when cancelled.
Future<PageDraft?> editPageFlow(BuildContext context, PageDraft page) async {
  final result = await Navigator.of(context).push<List<PageDraft>>(
    MaterialPageRoute<List<PageDraft>>(
      builder: (_) => ReviewScreen(
        initialDrafts: [page],
        singlePageMode: true,
      ),
    ),
  );
  if (result == null || result.isEmpty) return null;
  return result.first;
}

Future<PageDraft?> _captureSinglePageForRetake(BuildContext context) async {
  final captured = await Navigator.of(context).push<List<PageDraft>>(
    MaterialPageRoute<List<PageDraft>>(
      builder: (_) => const CameraScreen(singleShot: true),
    ),
  );
  if (captured == null || captured.isEmpty) return null;
  return captured.first;
}

class _ImportFlowScreen extends ConsumerStatefulWidget {
  const _ImportFlowScreen({required this.imagePaths});

  final List<String> imagePaths;

  @override
  ConsumerState<_ImportFlowScreen> createState() => _ImportFlowScreenState();
}

class _ImportFlowScreenState extends ConsumerState<_ImportFlowScreen> {
  List<PageDraft>? _drafts;
  int _completed = 0;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    unawaited(_detectAll());
  }

  Future<void> _detectAll() async {
    final engine = ref.read(scanEngineProvider);
    final defaultFilter = ref.read(settingsProvider).defaultFilter;
    final drafts = <PageDraft>[];
    for (final path in widget.imagePaths) {
      if (_cancelled || !mounted) return;
      ScanDetection? detection;
      try {
        detection = await engine.detectDocument(path);
      } catch (_) {
        detection = null;
      }
      if (_cancelled || !mounted) return;
      drafts.add(
        PageDraft(
          sourcePath: path,
          quad: detection?.quad ?? fullQuad,
          filter: defaultFilter,
        ),
      );
      setState(() => _completed = drafts.length);
    }
    if (_cancelled || !mounted) return;
    setState(() => _drafts = drafts);
  }

  void _cancel() {
    _cancelled = true;
    Navigator.of(context).pop<List<PageDraft>?>(null);
  }

  @override
  Widget build(BuildContext context) {
    final drafts = _drafts;
    if (drafts != null) {
      return ReviewScreen(
        initialDrafts: drafts,
        allowRetake: false,
      );
    }

    final sw = context.sw;
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final total = widget.imagePaths.length;
    final current = (_completed + 1).clamp(1, total);

    return Scaffold(
      backgroundColor: sw.bgCanvas,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(l10n.captureImportingTitle),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(SwSpace.s24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.captureImportingProgress(current, total),
                  style: textTheme.titleSmall,
                ),
                const SizedBox(height: SwSpace.s16),
                LinearProgressIndicator(
                  value: total > 0 ? _completed / total : null,
                ),
                const SizedBox(height: SwSpace.s24),
                OutlinedButton(
                  onPressed: _cancel,
                  child: Text(l10n.commonCancel),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
