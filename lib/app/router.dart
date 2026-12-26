import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/app_shell.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/panes.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/features/account/presentation/account_screen.dart';
import 'package:pod_cast_app/features/discover/presentation/home_screen.dart';
import 'package:pod_cast_app/features/discover/presentation/search_screen.dart';
import 'package:pod_cast_app/features/downloads/presentation/downloads_screen.dart';
import 'package:pod_cast_app/features/inbox/presentation/inbox_screen.dart';
import 'package:pod_cast_app/features/library/presentation/library_screen.dart';
import 'package:pod_cast_app/features/onboarding/presentation/welcome_screen.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_screen.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_screen.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_screen.dart';
import 'package:pod_cast_app/features/settings/presentation/auto_download_settings_screen.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_screen.dart';
import 'package:pod_cast_app/features/settings/presentation/storage_breakdown_screen.dart';
import 'package:podcast_core/podcast_core.dart';

/// Route paths and builders.
abstract final class Routes {
  static const welcome = '/welcome';
  static const home = '/home';
  static const search = '/search';
  static const inbox = '/inbox';
  static const library = '/library';
  static const settings = '/settings';
  static const account = '/settings/account';
  static const autoDownloadSettings = '/settings/auto-download';
  static const storageSettings = '/settings/storage';
  static const podcastPath = '/podcast';
  static const episodePath = '/episode';
  static const player = '/player';
  static const queue = '/queue';
  static const downloads = '/downloads';

  /// Base of the podcast and episode pages that open over a root page (such
  /// as Storage), so back returns to it. The tabs are already
  /// in the stack under those pages, and cannot be there twice.
  static const root = '';

  /// `<base>/podcast?feedUrl=<encoded>`. [base] is the tab the detail opens
  /// in (see [branchOf]) so it renders inside the shell with that tab's stack.
  static String podcast(
    String feedUrl, {
    int? itunesId,
    String base = home,
    String? heroTag,
  }) => Uri(
    path: '$base$podcastPath',
    queryParameters: {
      'feedUrl': SafeUrl.canonicalFeedUrl(feedUrl),
      if (itunesId != null) 'itunesId': '$itunesId',
      'heroTag': ?heroTag,
    },
  ).toString();

  /// `<base>/episode?id=<encoded>`.
  static String episode(String id, {String base = home}) =>
      Uri(path: '$base$episodePath', queryParameters: {'id': id}).toString();

  /// The tab path ([home], [search], ...) that [context] is currently in, or
  /// [root] on a page over the tabs.
  static String branchOf(BuildContext context) {
    final segments = GoRouterState.of(context).uri.pathSegments;
    if (segments.isEmpty) return root;
    final base = '/${segments.first}';
    return shellDestinations.any((d) => d.path == base) ? base : root;
  }
}

/// One bottom-navigation destination.
final class ShellDestination {
  const ShellDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.path,
  });

  final String Function(AppLocalizations l10n) label;
  final IconData icon;
  final IconData selectedIcon;
  final String path;
}

final shellDestinations = [
  ShellDestination(
    label: (l10n) => l10n.navHome,
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
    path: Routes.home,
  ),
  ShellDestination(
    label: (l10n) => l10n.navSearch,
    icon: Icons.search_rounded,
    selectedIcon: Icons.saved_search_rounded,
    path: Routes.search,
  ),
  ShellDestination(
    label: (l10n) => l10n.navInbox,
    icon: Icons.inbox_outlined,
    selectedIcon: Icons.inbox_rounded,
    path: Routes.inbox,
  ),
  ShellDestination(
    label: (l10n) => l10n.navLibrary,
    icon: Icons.library_music_outlined,
    selectedIcon: Icons.library_music_rounded,
    path: Routes.library,
  ),
];

/// Extra root-level routes: the player deep link, queue, downloads, and the
/// podcast and episode pages opened from pages over the tabs.
/// Kept in one list so the route tree stays readable.
List<RouteBase> _rootRoutes(
  GlobalKey<NavigatorState> rootNavigatorKey, {
  required VoidCallback openPanel,
}) => [
  // Now Playing is the shell's expanding panel, not a page. Navigation to
  // the deep link is normally intercepted by [_showPlayerPanel]; this only
  // handles it as the very first location (nothing to stay on yet).
  GoRoute(
    path: Routes.player,
    redirect: (context, state) {
      scheduleMicrotask(openPanel);
      return Routes.home;
    },
  ),
  GoRoute(
    path: Routes.queue,
    parentNavigatorKey: rootNavigatorKey,
    builder: (context, state) => const FoldSafe(child: QueueScreen()),
  ),
  GoRoute(
    path: Routes.downloads,
    parentNavigatorKey: rootNavigatorKey,
    builder: (context, state) => const FoldSafe(child: DownloadsScreen()),
  ),
  GoRoute(
    path: Routes.podcastPath,
    parentNavigatorKey: rootNavigatorKey,
    builder: (context, state) => _overTabs(context, _podcastScreen(state)),
  ),
  GoRoute(
    path: Routes.episodePath,
    parentNavigatorKey: rootNavigatorKey,
    builder: (context, state) => _overTabs(context, _episodeScreen(state)),
  ),
];

/// A tab: its first page, and under it podcast and episode detail. They are
/// all inside the tab's shell branch, so they render inside the shell
/// (navigation + mini-player) and each tab keeps its own back stack. The shell
/// decides whether a detail covers the list or opens beside it ([PanePage]).
StatefulShellBranch _tab(
  String path,
  Widget Function(GoRouterState state) list,
) => StatefulShellBranch(
  routes: [
    GoRoute(
      path: path,
      pageBuilder: (context, state) =>
          _panePage(state, PaneRole.list, list(state)),
      routes: _detailRoutes(),
    ),
  ],
);

PanePage<void> _panePage(
  GoRouterState state,
  PaneRole role,
  Widget child, {
  bool spansFold = false,
}) => PanePage(
  key: state.pageKey,
  name: state.name ?? state.path,
  arguments: {...state.pathParameters, ...state.uri.queryParameters},
  restorationId: state.pageKey.value,
  role: role,
  spansFold: spansFold,
  child: child,
);

/// These screens leave the bottom of the window to the shell; without it they
/// have to stay clear of the system bar themselves.
Widget _overTabs(BuildContext context, Widget screen) => FoldSafe(
  child: ColoredBox(
    color: context.colors.surface,
    child: SafeArea(top: false, child: screen),
  ),
);

Widget _podcastScreen(GoRouterState state) => PodcastScreen(
  key: ValueKey(state.uri.queryParameters['feedUrl']),
  feedUrl: SafeUrl.canonicalFeedUrl(state.uri.queryParameters['feedUrl'] ?? ''),
  hint: state.extra is PodcastSearchResult
      ? state.extra! as PodcastSearchResult
      : null,
  heroTag: state.uri.queryParameters['heroTag'],
);

Widget _episodeScreen(GoRouterState state) => EpisodeScreen(
  key: ValueKey(state.uri.queryParameters['id']),
  episodeId: state.uri.queryParameters['id'] ?? '',
);

/// The screens are keyed by what they show: opening another show beside the
/// list updates the same page.
List<RouteBase> _detailRoutes() => [
  GoRoute(
    path: Routes.podcastPath.substring(1),
    pageBuilder: (context, state) => _panePage(
      state,
      PaneRole.detail,
      spansFold: true,
      BranchPage(child: _podcastScreen(state)),
    ),
  ),
  GoRoute(
    path: Routes.episodePath.substring(1),
    pageBuilder: (context, state) => _panePage(
      state,
      PaneRole.detail,
      BranchPage(child: _episodeScreen(state)),
    ),
  ),
];

final routerProvider = Provider<GoRouter>((ref) {
  final prefs = ref.read(appPreferencesProvider);
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Routes.home,
    onEnter: (context, current, next, router) {
      if (next.uri.path != Routes.player ||
          !prefs.onboardingDone ||
          router.routerDelegate.currentConfiguration.isEmpty) {
        return const Allow();
      }
      // Stay on the current page (keeping its `extra` and stacks) and expand
      // the panel over it.
      return Block.then(
        () => _showPlayerPanel(
          router,
          () => ref.read(playerPanelProvider.notifier).expand(),
        ),
      );
    },
    redirect: (context, state) {
      final atWelcome = state.matchedLocation == Routes.welcome;
      if (!prefs.onboardingDone && !atWelcome) return Routes.welcome;
      return null;
    },
    routes: [
      GoRoute(
        path: Routes.welcome,
        builder: (context, state) => const FoldSafe(child: WelcomeScreen()),
      ),
      StatefulShellRoute(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        navigatorContainerBuilder: (context, navigationShell, children) =>
            FadeThroughBranches(
              currentIndex: navigationShell.currentIndex,
              children: children,
            ),
        branches: [
          _tab(Routes.home, (state) => const HomeScreen()),
          _tab(
            Routes.search,
            (state) =>
                SearchScreen(initialQuery: state.uri.queryParameters['q']),
          ),
          _tab(Routes.inbox, (state) => const InboxScreen()),
          _tab(Routes.library, (state) => const LibraryScreen()),
        ],
      ),
      GoRoute(
        path: Routes.settings,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            const FoldSafe(spansHinge: true, child: SettingsScreen()),
        routes: [
          GoRoute(
            path: 'account',
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => const FoldSafe(child: AccountScreen()),
          ),
          GoRoute(
            path: 'auto-download',
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                const FoldSafe(child: AutoDownloadSettingsScreen()),
          ),
          GoRoute(
            path: 'storage',
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                const FoldSafe(child: StorageBreakdownScreen()),
          ),
        ],
      ),
      ..._rootRoutes(
        rootNavigatorKey,
        openPanel: () => ref.read(playerPanelProvider.notifier).expand(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// Makes the shell (and its player panel) visible, then expands the panel:
/// pages pushed over the shell on the root navigator (settings, queue) are
/// dropped; if the shell is not in the stack at all, goes home.
void _showPlayerPanel(GoRouter router, VoidCallback openPanel) {
  final current = router.routerDelegate.currentConfiguration;
  if (current.matches.isEmpty || current.matches.first is! ShellRouteMatch) {
    router.go(Routes.home);
  } else {
    var shell = current;
    while (shell.matches.length > 1) {
      shell = shell.remove(shell.matches.last);
    }
    // A new navigation (not a Navigator pop), so it supersedes the blocked
    // one that restores the current stack.
    if (shell.matches.length != current.matches.length) router.restore(shell);
  }
  openPanel();
}

/// Bumped when the active destination is reselected; screens scroll to top.
final tabReselectProvider = NotifierProvider<TabReselect, (int, int)>(
  TabReselect.new,
);

class TabReselect extends Notifier<(int, int)> {
  @override
  (int, int) build() => (-1, 0);

  void reselect(int branch) => state = (branch, state.$2 + 1);
}
