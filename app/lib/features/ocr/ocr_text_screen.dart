import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/document_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/tokens.dart';
import 'ocr_service.dart';

/// Full-screen view of the recognised text of one document.
class OcrTextScreen extends ConsumerStatefulWidget {
  const OcrTextScreen({
    super.key,
    required this.documentId,
    this.initialPageId,
  });

  final int documentId;
  final int? initialPageId;

  @override
  ConsumerState<OcrTextScreen> createState() => _OcrTextScreenState();
}

class _OcrTextScreenState extends ConsumerState<OcrTextScreen> {
  late final Stream<DocumentDetail?> _documentStream;
  int? _selectedPageId;
  bool _autoStarted = false;
  bool _didInitialScroll = false;
  bool _recognizing = false;
  OcrProgress? _progress;
  Object? _error;
  final Map<int, GlobalKey> _chipKeys = {};

  @override
  void initState() {
    super.initState();
    _selectedPageId = widget.initialPageId;
    _documentStream = ref
        .read(documentRepositoryProvider)
        .watchDocument(widget.documentId);
  }

  void _maybeStartAutomaticRecognition(DocumentDetail document) {
    if (_autoStarted || _recognizing) return;
    if (!document.pages.any((page) => page.ocrText == null)) return;
    _autoStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_recognize());
    });
  }

  Future<void> _recognize({bool force = false}) async {
    if (_recognizing) return;
    setState(() {
      _recognizing = true;
      _progress = null;
      _error = null;
    });
    try {
      await ref
          .read(ocrServiceProvider)
          .recognizeDocument(
            widget.documentId,
            force: force,
            onProgress: (progress) {
              if (mounted) setState(() => _progress = progress);
            },
          );
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) {
        setState(() {
          _recognizing = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _copyText(String text, String confirmation) async {
    if (text.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(confirmation)));
  }


  DocPage? _selectedPage(DocumentDetail document) {
    if (document.pages.isEmpty) return null;
    for (final page in document.pages) {
      if (page.id == _selectedPageId) return page;
    }
    return document.pages.first;
  }

  void _selectPage(DocPage page) {
    setState(() => _selectedPageId = page.id);
  }

  void _scrollInitialChipIntoView(DocumentDetail document) {
    if (_didInitialScroll || widget.initialPageId == null) return;
    if (!document.pages.any((page) => page.id == widget.initialPageId)) return;
    _didInitialScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chipContext = _chipKeys[widget.initialPageId]?.currentContext;
      if (chipContext == null) return;
      Scrollable.ensureVisible(
        chipContext,
        alignment: 0.5,
        duration: const Duration(milliseconds: 150),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;

    return StreamBuilder<DocumentDetail?>(
      stream: _documentStream,
      builder: (context, snapshot) {
        final document = snapshot.data;
        if (document == null) {
          return Scaffold(
            appBar: AppBar(title: Text(l10n.ocrTitle)),
            body: snapshot.connectionState == ConnectionState.waiting
                ? const Center(child: CircularProgressIndicator())
                : Center(child: Text(l10n.documentNotFound)),
          );
        }

        _maybeStartAutomaticRecognition(document);
        final selectedPage = _selectedPage(document);
        if (selectedPage != null && selectedPage.id != _selectedPageId) {
          _selectedPageId = selectedPage.id;
        }
        _scrollInitialChipIntoView(document);

        final selectedText = selectedPage?.ocrText ?? '';
        final allText = document.pages
            .map((page) => page.ocrText ?? '')
            .where((text) => text.trim().isNotEmpty)
            .join('\n\n');
        final busy = _recognizing
            ;
        final progress = _progress;
        final error = _error;

        return Scaffold(
          appBar: AppBar(
            title: Text(l10n.ocrTitle),
            actions: [
              IconButton(
                tooltip: l10n.ocrRecogniseAgain,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: const Icon(LucideIcons.refreshCw, size: 20),
                onPressed: busy
                    ? null
                    : () => unawaited(_recognize(force: true)),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (document.pages.length > 1)
                  SizedBox(
                    height: 56,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SwSpace.s16,
                        vertical: SwSpace.s8,
                      ),
                      scrollDirection: Axis.horizontal,
                      itemCount: document.pages.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(width: SwSpace.s8),
                      itemBuilder: (context, index) {
                        final page = document.pages[index];
                        final key = _chipKeys.putIfAbsent(
                          page.id,
                          () => GlobalKey(),
                        );
                        return ChoiceChip(
                          key: key,
                          label: Text(l10n.ocrPageLabel(index + 1)),
                          selected: page.id == selectedPage?.id,
                          onSelected: busy ? null : (_) => _selectPage(page),
                        );
                      },
                    ),
                  ),
                if (progress != null || busy) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SwSpace.s16,
                      0,
                      SwSpace.s16,
                      SwSpace.s8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LinearProgressIndicator(value: progress?.fraction ?? 0),
                        const SizedBox(height: SwSpace.s8),
                        Text(
                          progress == null
                              ? l10n.exportWorking
                              : l10n.ocrRecognising(
                                  progress.completed,
                                  progress.total,
                                ),
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SwSpace.s16,
                      0,
                      SwSpace.s16,
                      SwSpace.s8,
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(SwSpace.s12),
                      decoration: BoxDecoration(
                        color: c.statusDangerContainer,
                        borderRadius: BorderRadius.circular(SwRadius.md),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            LucideIcons.circleAlert,
                            size: 18,
                            color: c.statusDanger,
                          ),
                          const SizedBox(width: SwSpace.s8),
                          Expanded(
                            child: Text(
                              error is OcrModelsMissingException
                                  ? '${l10n.ocrNoModelsTitle}\n${l10n.ocrNoModelsBody}'
                                  : l10n.ocrFailed,
                              style: textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: selectedPage == null
                      ? Center(child: Text(l10n.documentNoPages))
                      : selectedText.trim().isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(SwSpace.s24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.fileText,
                                  size: 40,
                                  color: c.contentTertiary,
                                ),
                                const SizedBox(height: SwSpace.s12),
                                Text(
                                  l10n.ocrEmptyPage,
                                  textAlign: TextAlign.center,
                                  style: textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(
                            SwSpace.s20,
                            SwSpace.s8,
                            SwSpace.s20,
                            SwSpace.s20,
                          ),
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: SelectableText(
                              selectedText,
                              style: textTheme.bodyLarge?.copyWith(height: 1.6),
                            ),
                          ),
                        ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(SwSpace.s12),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: SwSpace.s8,
                    runSpacing: SwSpace.s8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('ocr_copy_page_button'),
                        onPressed: busy || selectedText.trim().isEmpty
                            ? null
                            : () => unawaited(
                                _copyText(selectedText, l10n.ocrCopiedPage),
                              ),
                        icon: const Icon(LucideIcons.copy, size: 17),
                        label: Text(l10n.ocrCopyPage),
                      ),
                      OutlinedButton.icon(
                        key: const Key('ocr_copy_all_button'),
                        onPressed: busy || allText.trim().isEmpty
                            ? null
                            : () => unawaited(
                                _copyText(allText, l10n.ocrCopiedAll),
                              ),
                        icon: const Icon(LucideIcons.copyPlus, size: 17),
                        label: Text(l10n.ocrCopyAll),
                      ),
                      FilledButton.icon(
                        key: const Key('ocr_recognize_again_button'),
                        onPressed: busy
                            ? null
                            : () => unawaited(_recognize(force: true)),
                        icon: const Icon(LucideIcons.refreshCw, size: 17),
                        label: Text(l10n.ocrRecogniseAgain),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
