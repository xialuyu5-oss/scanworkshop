import 'dart:async';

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
  final _fileNameFocus = FocusNode();
  final _optionsScroll = ScrollController();

  ExportFormat _format = ExportFormat.pdf;
  ExportCompression _compression = ExportCompression.original;
  bool _includeTextLayer = true;
  late PdfPageSize _pageSize;
  bool _busy = false;
  bool _fileNameInvalid = false;
  OcrProgress? _ocrProgress;
  ({ExportResult file, bool saved})? _result;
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
    _fileNameFocus.dispose();
    _optionsScroll.dispose();
    super.dispose();
  }

  void _changeOptions(VoidCallback change) {
    setState(() {
      change();
      _result = null;
      _error = null;
    });
  }

  void _showStatus() {
    if (_optionsScroll.hasClients && _optionsScroll.offset > 0) {
      _optionsScroll.jumpTo(0);
    }
  }

  Future<void> _runExport({required bool share}) async {
    if (_busy) return;
    final fileName = _fileNameController.text.trim();
    if (fileName.isEmpty) {
      _changeOptions(() => _fileNameInvalid = true);
      _showStatus();
      _fileNameFocus.requestFocus();
      return;
    }

    _fileNameFocus.unfocus();
    _showStatus();
    _changeOptions(() {
      _busy = true;
      _fileNameInvalid = false;
      _ocrProgress = null;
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

      if (!mounted) {
        await result.workspace?.release();
        return;
      }
      setState(() => _ocrProgress = null);
      final delivered = await deliverExport(ref, result, share: share);
      if (mounted && delivered) {
        setState(() => _result = (file: result, saved: !share));
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) {
        if (_result != null || _error != null) _showStatus();
        setState(() {
          _busy = false;
          _ocrProgress = null;
        });
      }
    }
  }

  String _compressionDescription(AppLocalizations l10n) {
    if (_format == ExportFormat.png) {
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
  Widget build(BuildContext context) => Theme(
    // Desktop compact density subtracts 8 px even from explicit button minima.
    data: Theme.of(context).copyWith(
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
    ),
    child: Builder(builder: _buildSheet),
  );

  Widget _buildSheet(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          SwSpace.s16,
          SwSpace.s4,
          SwSpace.s16,
          SwSpace.s8,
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
              return SingleChildScrollView(
                child: Column(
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
                ),
              );
            }

            final options = SingleChildScrollView(
              controller: _optionsScroll,
              padding: const EdgeInsets.only(bottom: SwSpace.s8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SheetHeader(
                    title: l10n.exportTitle,
                    details:
                        '${l10n.exportPageCount(document.pages.length)} · ${l10n.exportNoWatermark}',
                  ),
                  if (_busy || _result != null || _error != null) _status(l10n),
                  const SizedBox(height: SwSpace.s8),
                  TextField(
                    key: const Key('export_file_name_field'),
                    controller: _fileNameController,
                    focusNode: _fileNameFocus,
                    enabled: !_busy,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: l10n.exportFileName,
                      hintText: l10n.exportFileNameHint,
                      errorText: _fileNameInvalid
                          ? l10n.exportInvalidFileName
                          : null,
                    ),
                    onChanged: (value) {
                      if (_result != null ||
                          _error != null ||
                          (_fileNameInvalid && value.trim().isNotEmpty)) {
                        _changeOptions(() => _fileNameInvalid = false);
                      }
                    },
                  ),
                  const SizedBox(height: SwSpace.s12),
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
                        : (selection) =>
                              _changeOptions(() => _format = selection.first),
                  ),
                  const SizedBox(height: SwSpace.s8),
                  Text(switch (_format) {
                    ExportFormat.pdf => l10n.exportFormatPdfDesc,
                    ExportFormat.jpg => l10n.exportFormatJpgDesc,
                    ExportFormat.png => l10n.exportFormatPngDesc,
                  }, style: textTheme.bodySmall),
                  const SizedBox(height: SwSpace.s12),
                  Text(l10n.exportCompression, style: textTheme.labelLarge),
                  const SizedBox(height: SwSpace.s8),
                  LayoutBuilder(
                    builder: (context, bounds) {
                      final labelSize = textTheme.labelLarge!.fontSize!;
                      final size = MediaQuery.textScalerOf(context)
                          .scale(labelSize);
                      return SegmentedButton<ExportCompression>(
                        key: const Key('export_compression_selector'),
                        direction: bounds.maxWidth < 18 * size
                            ? Axis.vertical
                            : Axis.horizontal,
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
                            : (selection) => _changeOptions(
                                () => _compression = selection.first,
                              ),
                      );
                    },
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
                                _changeOptions(() => _includeTextLayer = value),
                    ),
                    const SizedBox(height: SwSpace.s4),
                    DropdownButtonFormField<PdfPageSize>(
                      key: const Key('export_page_size_dropdown'),
                      initialValue: _pageSize,
                      isExpanded: true,
                      itemHeight: null,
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
                                _changeOptions(() => _pageSize = value);
                              }
                            },
                    ),
                  ],
                ],
              ),
            );
            final canSave =
                !usesMobileFilePicker ||
                _format == ExportFormat.pdf ||
                document.pages.length == 1;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(child: options),
                Divider(color: c.borderSubtle, height: SwSpace.s16),
                _actions(l10n, canSave: canSave),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _status(AppLocalizations l10n) {
    final c = context.sw;
    final text = Theme.of(context).textTheme;
    final result = _result;
    final progress = _ocrProgress;
    final Widget message;
    if (_error != null) {
      message = Text(
        _error is OcrModelsMissingException
            ? l10n.ocrNoModelsBody
            : l10n.exportFailed,
        key: const Key('export_error_text'),
        style: text.bodyMedium?.copyWith(color: c.statusDanger),
      );
    } else if (result != null) {
      final name = result.saved
          ? result.file.workspace?.savedDisplayName
          : null;
      final style = text.bodyMedium?.copyWith(color: c.accentOnContainer);
      message = Container(
        key: const Key('export_result_summary'),
        padding: const EdgeInsets.all(SwSpace.s12),
        decoration: BoxDecoration(
          color: c.accentContainer,
          borderRadius: BorderRadius.circular(SwRadius.md),
        ),
        child: Row(
          children: [
            Icon(
              result.saved ? LucideIcons.circleCheck : LucideIcons.share2,
              size: 18,
              color: c.accentOnContainer,
            ),
            const SizedBox(width: SwSpace.s8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      if (result.saved) l10n.exportSaved,
                      l10n.exportResultSummary(
                        result.file.pageCount,
                        formatBytes(result.file.sizeBytes),
                      ),
                    ].join(' · '),
                    style: style,
                  ),
                  if (name != null && name.isNotEmpty)
                    Tooltip(
                      message: name,
                      child: Text(
                        name,
                        style: style,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    } else {
      message = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LinearProgressIndicator(value: progress?.fraction),
          const SizedBox(height: SwSpace.s8),
          Text(
            progress == null
                ? l10n.exportWorking
                : l10n.exportRecognising(progress.completed, progress.total),
            style: text.bodySmall,
          ),
        ],
      );
    }
    return Semantics(liveRegion: true, child: message);
  }

  Widget _actions(AppLocalizations l10n, {required bool canSave}) {
    final labelSize = Theme.of(context).textTheme.labelLarge!.fontSize!;
    final scale = MediaQuery.textScalerOf(context).scale(labelSize);
    final cancel = _busy ? null : () => Navigator.of(context).maybePop();
    final share = _busy ? null : () => _runExport(share: true);
    const padding = EdgeInsets.symmetric(horizontal: SwSpace.s8);
    const target = Size(44, 44);
    return LayoutBuilder(
      builder: (context, box) {
        // Keep the save label readable even if secondary actions need icons.
        final compact = box.maxWidth < 18 * scale;
        return Row(
          spacing: SwSpace.s8,
          children: [
            if (compact)
              IconButton(
                tooltip: l10n.commonCancel,
                style: IconButton.styleFrom(minimumSize: target),
                onPressed: cancel,
                icon: const Icon(LucideIcons.x),
              )
            else
              TextButton(
                onPressed: cancel,
                style: TextButton.styleFrom(
                  padding: padding,
                  minimumSize: target,
                ),
                child: Text(l10n.commonCancel),
              ),
            Expanded(
              child: FilledButton(
                key: Key(
                  canSave ? 'export_save_button' : 'export_share_button',
                ),
                style: FilledButton.styleFrom(padding: padding),
                onPressed: canSave
                    ? (_busy ? null : () => _runExport(share: false))
                    : share,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!compact) ...[
                      Icon(
                        canSave ? LucideIcons.save : LucideIcons.share2,
                        size: 18,
                      ),
                      const SizedBox(width: SwSpace.s8),
                    ],
                    Flexible(
                      child: Text(
                        canSave ? l10n.exportSaveToFile : l10n.exportShare,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (canSave && compact)
              IconButton(
                key: const Key('export_share_button'),
                tooltip: l10n.exportShare,
                style: IconButton.styleFrom(minimumSize: target),
                onPressed: share,
                icon: const Icon(LucideIcons.share2),
              )
            else if (canSave)
              TextButton.icon(
                key: const Key('export_share_button'),
                onPressed: share,
                style: TextButton.styleFrom(
                  padding: padding,
                  minimumSize: target,
                ),
                icon: const Icon(LucideIcons.share2, size: 18),
                label: Text(l10n.exportShare),
              ),
          ],
        );
      },
    );
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.title, this.details});

  final String title;
  final String? details;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: SwSpace.s12,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (details != null)
                Text(details!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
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
