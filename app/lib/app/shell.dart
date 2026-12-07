import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/models.dart';
import '../l10n/app_localizations.dart';
import '../ui/tokens.dart';
import 'scan_actions.dart';

/// Adaptive navigation shell: bottom navigation bar with raised Scan button
/// below 600 px, left sidebar from 600 px.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  int? get _activeFolderId {
    final match = RegExp(r'^/folder/(\d+)$').firstMatch(location);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  bool get _isDocumentsTab =>
      location == '/' || location.startsWith('/folder/');


  bool get _isSettingsTab => location.startsWith('/settings');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final useSidebar = width >= SwBreakpoints.medium;

    return useSidebar
        ? _SidebarShell(
            location: location,
            activeFolderId: _activeFolderId,
            isAllDocuments: location == '/',
            isSettings: _isSettingsTab,
            onNewScan: () =>
                showScanMenu(context, ref, folderId: _activeFolderId),
            child: child,
          )
        : _BottomBarShell(
            isDocuments: _isDocumentsTab,
            showBottomBar: !_isSettingsTab,
            onDocuments: () => context.go('/'),
            onNewScan: () =>
                showScanMenu(context, ref, folderId: _activeFolderId),
            child: child,
          );
  }
}

class _BottomBarShell extends StatelessWidget {
  const _BottomBarShell({
    required this.isDocuments,
    required this.showBottomBar,
    required this.onDocuments,
    required this.onNewScan,
    required this.child,
  });

  final bool isDocuments;
  final bool showBottomBar;
  final VoidCallback onDocuments;
  final VoidCallback onNewScan;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!showBottomBar) return child;

    final l10n = AppLocalizations.of(context);
    final c = context.sw;

    return Scaffold(
      body: child,
      bottomNavigationBar: Material(
        color: c.bgSurface,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.borderSubtle)),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 68,
              child: Row(
                children: [
                  Expanded(
                    child: _BottomNavTab(
                      key: const Key('bottom_nav_documents'),
                      icon: LucideIcons.fileText,
                      label: l10n.shellNavDocuments,
                      selected: isDocuments,
                      onTap: onDocuments,
                    ),
                  ),
                  SizedBox(
                    width: 80,
                    child: Center(
                      child: Tooltip(
                        message: l10n.shellNewScan,
                        child: Semantics(
                          button: true,
                          label: l10n.shellNewScan,
                          child: Transform.translate(
                            offset: const Offset(0, -10),
                            child: SizedBox(
                              width: 56,
                              height: 56,
                              child: Material(
                                key: const Key('bottom_nav_scan'),
                                color: c.accentPrimary,
                                elevation: 4,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: onNewScan,
                                  child: Icon(
                                    LucideIcons.scanLine,
                                    color: c.contentOnAccent,
                                    size: 26,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      floatingActionButton: null,
      persistentFooterButtons: null,
      drawer: null,
      endDrawer: null,
      backgroundColor: c.bgCanvas,
      resizeToAvoidBottomInset: true,
    );
  }
}

class _BottomNavTab extends StatelessWidget {
  const _BottomNavTab({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.sw;
    final color = selected ? c.contentAccent : c.contentTertiary;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 64,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: SwSpace.s16,
                  vertical: SwSpace.s4,
                ),
                decoration: BoxDecoration(
                  color: selected ? c.accentContainer : Colors.transparent,
                  borderRadius: BorderRadius.circular(SwRadius.full),
                ),
                child: Icon(icon, size: 22, color: color),
              ),
              const SizedBox(height: SwSpace.s2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelSmall?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarShell extends ConsumerWidget {
  const _SidebarShell({
    required this.location,
    required this.activeFolderId,
    required this.isAllDocuments,
    required this.isSettings,
    required this.onNewScan,
    required this.child,
  });

  final String location;
  final int? activeFolderId;
  final bool isAllDocuments;
  final bool isSettings;
  final VoidCallback onNewScan;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;
    final foldersAsync = ref.watch(foldersProvider);

    return Scaffold(
      body: Row(
        children: [
          Container(
            key: const Key('app_sidebar'),
            width: 248,
            decoration: BoxDecoration(
              color: c.bgSurface,
              border: Border(right: BorderSide(color: c.borderSubtle)),
            ),
            child: SafeArea(
              right: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SwSpace.s16,
                      SwSpace.s20,
                      SwSpace.s16,
                      SwSpace.s16,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: c.accentContainer,
                            borderRadius: BorderRadius.circular(SwRadius.md),
                          ),
                          child: Icon(
                            LucideIcons.scanLine,
                            size: 20,
                            color: c.accentPrimary,
                          ),
                        ),
                        const SizedBox(width: SwSpace.s12),
                        Expanded(
                          child: Text(
                            l10n.appName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SwSpace.s16,
                    ),
                    child: FilledButton.icon(
                      key: const Key('sidebar_new_scan'),
                      onPressed: onNewScan,
                      icon: const Icon(LucideIcons.plus, size: 18),
                      label: Text(l10n.shellNewScan),
                    ),
                  ),
                  const SizedBox(height: SwSpace.s16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: SwSpace.s8),
                    child: _SidebarNavItem(
                      key: const Key('sidebar_all_documents'),
                      icon: LucideIcons.files,
                      label: l10n.shellAllDocuments,
                      selected: isAllDocuments,
                      onTap: () => context.go('/'),
                    ),
                  ),
                  const SizedBox(height: SwSpace.s12),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SwSpace.s16,
                      SwSpace.s4,
                      SwSpace.s8,
                      SwSpace.s4,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.shellFoldersHeading,
                            style: textTheme.labelSmall?.copyWith(
                              color: c.contentTertiary,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.shellNewFolder,
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          icon: const Icon(LucideIcons.folderPlus, size: 18),
                          onPressed: () => showCreateFolderDialog(context, ref),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: foldersAsync.when(
                      data: (folders) => ListView.builder(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SwSpace.s8,
                        ),
                        itemCount: folders.length,
                        itemBuilder: (context, index) {
                          final folder = folders[index];
                          final selected = activeFolderId == folder.id;
                          return _SidebarFolderItem(
                            folder: folder,
                            selected: selected,
                            onTap: () => context.go('/folder/${folder.id}'),
                            onRename: () =>
                                showRenameFolderDialog(context, ref, folder),
                            onDelete: () async {
                              final deleted = await showDeleteFolderDialog(
                                context,
                                ref,
                                folder,
                              );
                              if (deleted && selected && context.mounted) {
                                context.go('/');
                              }
                            },
                          );
                        },
                      ),
                      loading: () => const SizedBox.shrink(),
                      error: (_, _) => const SizedBox.shrink(),
                    ),
                  ),
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.all(SwSpace.s8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _SidebarNavItem(
                          key: const Key('sidebar_settings'),
                          icon: LucideIcons.settings,
                          label: l10n.shellNavSettings,
                          selected: isSettings,
                          onTap: () => context.go('/settings'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _SidebarNavItem extends StatelessWidget {
  const _SidebarNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;
    final fg = selected ? c.accentOnContainer : c.contentPrimary;
    final iconColor = selected ? c.accentOnContainer : c.contentSecondary;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? c.accentContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(SwRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(SwRadius.md),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SwSpace.s12,
                vertical: SwSpace.s8,
              ),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: iconColor),
                  const SizedBox(width: SwSpace.s12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelMedium?.copyWith(color: fg),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarFolderItem extends StatelessWidget {
  const _SidebarFolderItem({
    required this.folder,
    required this.selected,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  final Folder folder;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;
    final fg = selected ? c.accentOnContainer : c.contentPrimary;
    final iconColor = selected ? c.accentOnContainer : c.contentSecondary;

    return Semantics(
      button: true,
      selected: selected,
      label: folder.name,
      child: Material(
        color: selected ? c.accentContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(SwRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(SwRadius.md),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.only(
                left: SwSpace.s12,
                right: SwSpace.s4,
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.folder, size: 18, color: iconColor),
                  const SizedBox(width: SwSpace.s12),
                  Expanded(
                    child: Text(
                      folder.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelMedium?.copyWith(color: fg),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: l10n.commonMore,
                    icon: Icon(
                      LucideIcons.ellipsisVertical,
                      size: 16,
                      color: iconColor,
                    ),
                    onSelected: (value) {
                      if (value == 'rename') onRename();
                      if (value == 'delete') onDelete();
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'rename',
                        child: Text(l10n.commonRename),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(l10n.commonDelete),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
