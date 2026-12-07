import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/formatters.dart';
import '../../data/document_repository.dart';
import '../../data/settings.dart';
import '../../engine/scan_engine.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/tokens.dart';
import '../ocr/ocr_service.dart';
import 'export_actions.dart';
import 'export_service.dart';

/// Export options sheet content for one document.
class ExportSheet extends ConsumerStatefulWidget {
  const ExportSheet({super.key, required this.documentId});

  final int documentId;

  @override
  ConsumerState<ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends ConsumerState<ExportSheet> {
  late final Future<DocumentDetail?> _documentFuture;
  final TextEditingController _fileNameController = TextEditingController();

  ExportFormat _format = ExportFormat.pdf;
  ExportCompression _compression = ExportCompression.original;
  bool _includeTextLayer = true;
  late PdfPageSize _pageSize;
  bool _busy = false;
  bool _fileNameInvalid = false;
  OcrProgress? _ocrProgress;
  ExportResult? _result;
  Object? _error;

  static const _pageSizeOrder = [
    PdfPageSize.fitImage,
    PdfPageSize.a4,
    PdfPageSize.letter,
    PdfPageSize.a3,
    PdfPageSize.a5,
    PdfPageSize.b5,
    PdfPageSize.legal,
  ];

  @override
  void initState() {
    super.initState();
    _pageSize = ref.read(settingsProvider).defaultPdfPageSize;
    _documentFuture = ref
        .read(documentRepositoryProvider)
        .getDocument(widget.documentId);
    unawaited(_primeFileName());
  }

  Future<void> _primeFileName() async {
    DocumentDetail? document;
    try {
      document = await _documentFuture;
    } catch (_) {
      return;
    }
    final loaded = document;
    if (!mounted || loaded == null) return;
    if (_fileNameController.text.trim().isEmpty) {
      setState(() {
        _fileNameController.text = sanitizeExportFileName(loaded.title);
      });
    }
  }

  @override
  void dispose() {
    _fileNameController.dispose();
    super.dispose();
  }

  Future<void> _runExport({required bool share}) async {
    if (_busy) return;
    final fileName = _fileNameController.text.trim();
    if (fileName.isEmpty) {
      setState(() => _fileNameInvalid = true);
      return;
    }

    setState(() {
      _busy = true;
      _fileNameInvalid = false;
      _ocrProgress = null;
      _result = null;
      _error = null;
    });

    try {
      final service = ref.read(exportServiceProvider);
      void onProgress(OcrProgress progress) {
        if (mounted) setState(() => _ocrProgress = progress);
      }

      final result = switch (_format) {
        ExportFormat.pdf => await service.exportPdf(
          documentId: widget.documentId,
          fileName: fileName,
          pageSize: _pageSize,
          includeTextLayer: _includeTextLayer,
          compression: _compression,
          onProgress: onProgress,
        ),
        ExportFormat.jpg => await service.exportJpg(
          documentId: widget.documentId,
          fileName: fileName,
          compression: _compression,
        ),
        ExportFormat.png => await service.exportPng(
          documentId: widget.documentId,
          fileName: fileName,
          compression: _compression,
        ),
      };

      final delivered = share
          ? await ref.read(exportShareHandlerProvider)(result)
          : await ref.read(exportSaveHandlerProvider)(result);
      if (!mounted) return;
      setState(() {
        _result = result;
        if (!delivered) {
          // The generated files are still shown; cancelling the platform sheet
          // or save dialog is not an export failure.
          _error = null;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _ocrProgress = null;
        });
      }
    }
  }

  String _compressionDescription(AppLocalizations l10n) {
    final isLosslessPng =
        _format == ExportFormat.png
        ;
    if (isLosslessPng) {
      return switch (_compression) {
        ExportCompression.original => l10n.exportCompressionOriginalPngDesc,
        ExportCompression.balanced => l10n.exportCompressionBalancedPngDesc,
        ExportCompression.compact => l10n.exportCompressionCompactPngDesc,
      };
    }
    return switch (_compression) {
      ExportCompression.original => l10n.exportCompressionOriginalDesc,
      ExportCompression.balanced => l10n.exportCompressionBalancedDesc,
      ExportCompression.compact => l10n.exportCompressionCompactDesc,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;
    final isPhone = Platform.isAndroid || Platform.isIOS;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          SwSpace.s20,
          SwSpace.s12,
          SwSpace.s20,
          SwSpace.s20,
        ),
        child: FutureBuilder<DocumentDetail?>(
          future: _documentFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 160,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final document = snapshot.data;
            if (document == null) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SheetHeader(title: l10n.exportTitle),
                  const SizedBox(height: SwSpace.s24),
                  Text(l10n.documentNotFound, textAlign: TextAlign.center),
                  const SizedBox(height: SwSpace.s16),
                  TextButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Text(l10n.commonClose),
                  ),
                ],
              );
            }

            final progress = _ocrProgress;
            final result = _result;
            final error = _error;

            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SheetHeader(title: l10n.exportTitle),
                  const SizedBox(height: SwSpace.s8),
                  Row(
                    children: [
                      Icon(
                        LucideIcons.fileText,
                        size: 18,
                        color: c.contentSecondary,
                      ),
                      const SizedBox(width: SwSpace.s8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              document.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium,
                            ),
                            Text(
                              '${l10n.exportPageCount(document.pages.length)} · ${l10n.exportNoWatermark}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: SwSpace.s20),
                  Text(l10n.exportFormat, style: textTheme.labelLarge),
                  const SizedBox(height: SwSpace.s8),
                  SegmentedButton<ExportFormat>(
                    key: const Key('export_format_selector'),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: ExportFormat.pdf,
                        label: Text(l10n.exportFormatPdf),
                      ),
                      ButtonSegment(
                        value: ExportFormat.jpg,
                        label: Text(l10n.exportFormatJpg),
                      ),
                      ButtonSegment(
                        value: ExportFormat.png,
                        label: Text(l10n.exportFormatPng),
                      ),
                    ],
                    selected: {_format},
                    onSelectionChanged: _busy
                        ? null
                        : (selection) => setState(() {
                            _format = selection.first;
                            _result = null;
                            _error = null;
                          }),
                  ),
                  const SizedBox(height: SwSpace.s8),
                  Text(switch (_format) {
                    ExportFormat.pdf => l10n.exportFormatPdfDesc,
                    ExportFormat.jpg => l10n.exportFormatJpgDesc,
                    ExportFormat.png => l10n.exportFormatPngDesc,
                  }, style: textTheme.bodySmall),
                    const SizedBox(height: SwSpace.s16),
                    Text(l10n.exportCompression, style: textTheme.labelLarge),
                    const SizedBox(height: SwSpace.s8),
                    SegmentedButton<ExportCompression>(
                      key: const Key('export_compression_selector'),
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: ExportCompression.original,
                          label: Text(l10n.exportCompressionOriginal),
                        ),
                        ButtonSegment(
                          value: ExportCompression.balanced,
                          label: Text(l10n.exportCompressionBalanced),
                        ),
                        ButtonSegment(
                          value: ExportCompression.compact,
                          label: Text(l10n.exportCompressionCompact),
                        ),
                      ],
                      selected: {_compression},
                      onSelectionChanged: _busy
                          ? null
                          : (selection) => setState(() {
                              _compression = selection.first;
                              _result = null;
                              _error = null;
                            }),
                    ),
                    const SizedBox(height: SwSpace.s8),
                    Text(
                      _compressionDescription(l10n),
                      key: const Key('export_compression_desc'),
                      style: textTheme.bodySmall,
                    ),
                  if (_format == ExportFormat.pdf) ...[
                    const SizedBox(height: SwSpace.s12),
                    SwitchListTile(
                      key: const Key('export_text_layer_switch'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(l10n.exportIncludeTextLayer),
                      subtitle: Text(l10n.exportTextLayerHint),
                      value: _includeTextLayer,
                      onChanged: _busy
                          ? null
                          : (value) =>
                                setState(() => _includeTextLayer = value),
                    ),
                    const SizedBox(height: SwSpace.s4),
                    DropdownButtonFormField<PdfPageSize>(
                      key: const Key('export_page_size_dropdown'),
                      initialValue: _pageSize,
                      decoration: InputDecoration(
                        labelText: l10n.exportPageSize,
                      ),
                      items: [
                        for (final size in _pageSizeOrder)
                          DropdownMenuItem(
                            value: size,
                            child: Text(localizedPdfPageSize(l10n, size)),
                          ),
                      ],
                      onChanged: _busy
                          ? null
                          : (value) {
                              if (value != null) {
                                setState(() => _pageSize = value);
                              }
                            },
                    ),
                  ],
                  const SizedBox(height: SwSpace.s16),
                  TextField(
                    key: const Key('export_file_name_field'),
                    controller: _fileNameController,
                    enabled: !_busy,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: l10n.exportFileName,
                      hintText: l10n.exportFileNameHint,
                      errorText: _fileNameInvalid
                          ? l10n.exportInvalidFileName
                          : null,
                    ),
                    onChanged: (_) {
                      if (_fileNameInvalid) {
                        setState(() => _fileNameInvalid = false);
                      }
                    },
                  ),
                  if (progress != null) ...[
                    const SizedBox(height: SwSpace.s16),
                    LinearProgressIndicator(value: progress.fraction),
                    const SizedBox(height: SwSpace.s8),
                    Text(
                      l10n.exportRecognising(
                        progress.completed,
                        progress.total,
                      ),
                      style: textTheme.bodySmall,
                    ),
                  ] else if (_busy) ...[
                    const SizedBox(height: SwSpace.s16),
                    const LinearProgressIndicator(),
                    const SizedBox(height: SwSpace.s8),
                    Text(l10n.exportWorking, style: textTheme.bodySmall),
                  ],
                  if (result != null) ...[
                    const SizedBox(height: SwSpace.s16),
                    Container(
                      key: const Key('export_result_summary'),
                      padding: const EdgeInsets.all(SwSpace.s12),
                      decoration: BoxDecoration(
                        color: c.accentContainer,
                        borderRadius: BorderRadius.circular(SwRadius.md),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            LucideIcons.circleCheck,
                            size: 18,
                            color: c.accentOnContainer,
                          ),
                          const SizedBox(width: SwSpace.s8),
                          Expanded(
                            child: Text(
                              l10n.exportResultSummary(
                                result.pageCount,
                                formatBytes(result.sizeBytes),
                              ),
                              style: textTheme.bodyMedium?.copyWith(
                                color: c.accentOnContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: SwSpace.s16),
                    Text(
                      error is OcrModelsMissingException
                          ? l10n.ocrNoModelsBody
                          : l10n.exportFailed,
                      key: const Key('export_error_text'),
                      style: textTheme.bodySmall?.copyWith(
                        color: c.statusDanger,
                      ),
                    ),
                  ],
                  const SizedBox(height: SwSpace.s20),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: SwSpace.s8,
                    runSpacing: SwSpace.s8,
                    children: [
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => Navigator.of(context).maybePop(),
                        child: Text(l10n.commonCancel),
                      ),
                      if (!isPhone)
                        OutlinedButton.icon(
                          key: const Key('export_save_button'),
                          onPressed: _busy
                              ? null
                              : () => _runExport(share: false),
                          icon: const Icon(LucideIcons.save, size: 18),
                          label: Text(l10n.exportSaveToFile),
                        ),
                      FilledButton.icon(
                        key: const Key('export_share_button'),
                        onPressed: _busy ? null : () => _runExport(share: true),
                        icon: const Icon(LucideIcons.share2, size: 18),
                        label: Text(l10n.exportShare),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        IconButton(
          tooltip: l10n.commonClose,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: const Icon(LucideIcons.x, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}
