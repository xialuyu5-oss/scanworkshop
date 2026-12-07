import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/document/document_screen.dart';
import '../features/document/page_viewer_screen.dart';
import '../features/library/library_screen.dart';
import '../features/settings/settings_screen.dart';
import 'shell.dart';

/// Optional initial location override for widget tests.
final initialRouteProvider = Provider<String>((ref) => '/');

/// Application router matching the routes defined in `docs/specs/app-shell.md`.
final routerProvider = Provider<GoRouter>((ref) {
  final initialLocation = ref.watch(initialRouteProvider);
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      ShellRoute(
        builder: (context, state, child) => AppShell(
          location: state.uri.path,
          child: child,
        ),
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: LibraryScreen(),
            ),
          ),
          GoRoute(
            path: '/folder/:id',
            pageBuilder: (context, state) => NoTransitionPage(
              child: LibraryScreen(
                folderId: int.tryParse(state.pathParameters['id'] ?? ''),
              ),
            ),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: SettingsScreen(),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/doc/:id',
        builder: (context, state) {
          final id = int.tryParse(state.pathParameters['id'] ?? '') ?? -1;
          return DocumentScreen(documentId: id);
        },
        routes: [
          GoRoute(
            path: 'page/:pageId',
            builder: (context, state) {
              final docId =
                  int.tryParse(state.pathParameters['id'] ?? '') ?? -1;
              final pageId =
                  int.tryParse(state.pathParameters['pageId'] ?? '') ?? -1;
              return PageViewerScreen(
                documentId: docId,
                pageId: pageId,
              );
            },
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => const LibraryScreen(),
  );
  ref.onDispose(router.dispose);
  return router;
});
