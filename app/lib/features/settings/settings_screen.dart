import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/formatters.dart';
import '../../data/document_repository.dart';
import '../../data/settings.dart';
import '../../engine/scan_engine.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/tokens.dart';

/// Application version displayed in Settings and open-source licences.
const String appVersionString = '1.0.0';

final _storageBytesProvider = FutureProvider.autoDispose<int>((ref) {
  return ref.watch(documentRepositoryProvider).storageBytes();
});

/// Preferences, privacy notice, storage usage, licences, and version screen.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;
    final isNarrow = MediaQuery.sizeOf(context).width < SwBreakpoints.medium;

    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final storageAsync = ref.watch(_storageBytesProvider);

    return Scaffold(
      appBar: AppBar(
        leading: isNarrow
            ? IconButton(
                tooltip: l10n.commonBack,
                constraints:
                    const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: const Icon(LucideIcons.arrowLeft),
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/'),
              )
            : null,
        title: Text(l10n.settingsTitle),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              SwSpace.s16,
              SwSpace.s8,
              SwSpace.s16,
              SwSpace.s32,
            ),
            children: [
              _SectionTitle(title: l10n.settingsSectionGeneral),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      minTileHeight: 56,
                      leading: const Icon(LucideIcons.languages),
                      title: Text(l10n.settingsLanguage),
                      subtitle: Text(_languageLabel(l10n, settings.language)),
                      trailing: const Icon(LucideIcons.chevronRight, size: 18),
                      onTap: () => _pickOption<AppLanguage>(
                        context: context,
                        title: l10n.settingsLanguage,
                        current: settings.language,
                        values: AppLanguage.values,
                        labelOf: (v) => _languageLabel(l10n, v),
                        onSelected: notifier.setLanguage,
                      ),
                    ),
                    const Divider(indent: 56),
                    ListTile(
                      minTileHeight: 56,
                      leading: const Icon(LucideIcons.sunMoon),
                      title: Text(l10n.settingsTheme),
                      subtitle: Text(_themeLabel(l10n, settings.themeMode)),
                      trailing: const Icon(LucideIcons.chevronRight, size: 18),
                      onTap: () => _pickOption<ThemeMode>(
                        context: context,
                        title: l10n.settingsTheme,
                        current: settings.themeMode,
                        values: ThemeMode.values,
                        labelOf: (v) => _themeLabel(l10n, v),
                        onSelected: notifier.setThemeMode,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: SwSpace.s24),
              _SectionTitle(title: l10n.settingsSectionScan),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      minTileHeight: 56,
                      leading: const Icon(LucideIcons.slidersHorizontal),
                      title: Text(l10n.settingsDefaultFilter),
                      subtitle: Text(
                        localizedFilterName(l10n, settings.defaultFilter),
                      ),
                      trailing: const Icon(LucideIcons.chevronRight, size: 18),
                      onTap: () => _pickOption<ScanFilter>(
                        context: context,
                        title: l10n.settingsDefaultFilter,
                        current: settings.defaultFilter,
                        values: ScanFilter.values,
                        labelOf: (v) => localizedFilterName(l10n, v),
                        onSelected: notifier.setDefaultFilter,
                      ),
                    ),
                    const Divider(indent: 56),
                    ListTile(
                      key: const Key('settings_capture_resolution_tile'),
                      minTileHeight: 56,
                      leading: const Icon(LucideIcons.camera),
                      title: Text(l10n.settingsCaptureResolution),
                      subtitle: Text(
                        _captureResolutionLabel(
                          l10n,
                          settings.captureResolution,
                        ),
                      ),
                      trailing: const Icon(LucideIcons.chevronRight, size: 18),
                      onTap: () => _pickOption<CaptureResolution>(
                        context: context,
                        title: l10n.settingsCaptureResolution,
                        current: settings.captureResolution,
                        values: CaptureResolution.values,
                        labelOf: (v) => _captureResolutionLabel(l10n, v),
                        onSelected: notifier.setCaptureResolution,
                      ),
                    ),
                    const Divider(indent: 56),
                    ListTile(
                      key: const Key('settings_jpeg_quality_tile'),
                      minTileHeight: 56,
                      leading: const Icon(LucideIcons.image),
                      title: Text(l10n.settingsJpegQuality),
                      subtitle: Text(
                        _qualityLabel(l10n, settings.jpegQuality),
                      ),
                      trailing: const Icon(LucideIcons.chevronRight, size: 18),
                      onTap: () => _pickOption<PageJpegQuality>(
                        context: context,
                        title: l10n.settingsJpegQuality,
                        current: settings.jpegQuality,
                        values: PageJpegQuality.values,
                        labelOf: (v) => _qualityLabel(l10n, v),
                        onSelected: notifier.setJpegQuality,
                      ),
                    ),
                    const Divider(indent: 56),
                    ListTile(
                      minTileHeight: 56,
                      leading: const Icon(LucideIcons.fileText),
                      title: Text(l10n.settingsDefaultPdfPageSize),
                      subtitle: Text(
                        localizedPdfPageSize(
                          l10n,
                          settings.defaultPdfPageSize,
                        ),
                      ),
                      trailing: const Icon(LucideIcons.chevronRight, size: 18),
                      onTap: () => _pickOption<PdfPageSize>(
                        context: context,
                        title: l10n.settingsDefaultPdfPageSize,
                        current: settings.defaultPdfPageSize,
                        values: PdfPageSize.values,
                        labelOf: (v) => localizedPdfPageSize(l10n, v),
                        onSelected: notifier.setDefaultPdfPageSize,
                      ),
                    ),
                    const Divider(indent: 56),
                    SwitchListTile(
                      secondary: const Icon(LucideIcons.scanText),
                      title: Text(l10n.settingsAutoOcr),
                      subtitle: Text(l10n.settingsAutoOcrSubtitle),
                      value: settings.autoRecognizeText,
                      onChanged: notifier.setAutoRecognizeText,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: SwSpace.s24),
              _SectionTitle(title: l10n.settingsSectionPrivacy),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(SwSpace.s16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: c.accentContainer,
                          borderRadius: BorderRadius.circular(SwRadius.md),
                        ),
                        child: Icon(
                          LucideIcons.shieldCheck,
                          size: 20,
                          color: c.statusSuccess,
                        ),
                      ),
                      const SizedBox(width: SwSpace.s12),
                      Expanded(
                        child: Text(
                          l10n.settingsPrivacyBody,
                          style: textTheme.bodyMedium?.copyWith(
                            color: c.contentPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: SwSpace.s24),
              _SectionTitle(title: l10n.settingsSectionStorage),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      minTileHeight: 56,
                      leading: const Icon(LucideIcons.hardDrive),
                      title: Text(l10n.settingsStorageUsed),
                      trailing: Text(
                        storageAsync.when(
                          data: formatBytes,
                          loading: () => '...',
                          error: (_, _) => '0 B',
                        ),
                        style: textTheme.bodyMedium?.copyWith(
                          color: c.contentSecondary,
                        ),
                      ),
                    ),
                    const Divider(indent: 56),
                    ListTile(
                      minTileHeight: 56,
                      leading: const Icon(LucideIcons.scale),
                      title: Text(l10n.settingsLicenses),
                      trailing: const Icon(LucideIcons.chevronRight, size: 18),
                      onTap: () => showLicensePage(
                        context: context,
                        applicationName: l10n.appName,
                        applicationVersion: appVersionString,
                      ),
                    ),
                    const Divider(indent: 56),
                    ListTile(
                      minTileHeight: 56,
                      leading: const Icon(LucideIcons.info),
                      title: Text(l10n.settingsVersion),
                      trailing: Text(
                        appVersionString,
                        style: textTheme.bodyMedium?.copyWith(
                          color: c.contentSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _languageLabel(AppLocalizations l10n, AppLanguage value) =>
      switch (value) {
        AppLanguage.system => l10n.settingsLanguageSystem,
        AppLanguage.zh => l10n.settingsLanguageZh,
        AppLanguage.en => l10n.settingsLanguageEn,
        AppLanguage.ja => l10n.settingsLanguageJa,
      };

  String _themeLabel(AppLocalizations l10n, ThemeMode value) => switch (value) {
        ThemeMode.system => l10n.settingsThemeSystem,
        ThemeMode.light => l10n.settingsThemeLight,
        ThemeMode.dark => l10n.settingsThemeDark,
      };

  String _captureResolutionLabel(
    AppLocalizations l10n,
    CaptureResolution value,
  ) => switch (value) {
    CaptureResolution.compact => l10n.settingsCaptureResolutionCompact,
    CaptureResolution.standard => l10n.settingsCaptureResolutionStandard,
    CaptureResolution.high => l10n.settingsCaptureResolutionHigh,
  };

  String _qualityLabel(AppLocalizations l10n, PageJpegQuality value) =>
      switch (value) {
        PageJpegQuality.high => l10n.settingsQualityHigh,
        PageJpegQuality.standard => l10n.settingsQualityStandard,
        PageJpegQuality.small => l10n.settingsQualitySmall,
      };

  Future<void> _pickOption<T>({
    required BuildContext context,
    required String title,
    required T current,
    required List<T> values,
    required String Function(T) labelOf,
    required Future<void> Function(T) onSelected,
  }) async {
    final chosen = await showModalBottomSheet<T>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SwSpace.s20,
                SwSpace.s4,
                SwSpace.s20,
                SwSpace.s8,
              ),
              child: Text(
                title,
                style: Theme.of(sheetContext).textTheme.titleSmall,
              ),
            ),
            for (final item in values)
              ListTile(
                minTileHeight: 48,
                title: Text(labelOf(item)),
                trailing: item == current
                    ? Icon(
                        LucideIcons.check,
                        size: 18,
                        color: sheetContext.sw.accentPrimary,
                      )
                    : null,
                onTap: () => Navigator.of(sheetContext).pop(item),
              ),
            const SizedBox(height: SwSpace.s8),
          ],
        ),
      ),
    );
    if (chosen != null) {
      await onSelected(chosen);
    }
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        left: SwSpace.s4,
        bottom: SwSpace.s8,
      ),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: context.sw.contentSecondary,
            ),
      ),
    );
  }
}
