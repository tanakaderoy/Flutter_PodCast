import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/app_shell.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/account/presentation/account_screen.dart';
import 'package:pod_cast_app/features/discover/presentation/home_screen.dart';
import 'package:pod_cast_app/features/discover/presentation/search_screen.dart';
import 'package:pod_cast_app/features/downloads/presentation/downloads_screen.dart';
import 'package:pod_cast_app/features/inbox/presentation/inbox_screen.dart';
import 'package:pod_cast_app/features/library/presentation/library_screen.dart';
import 'package:pod_cast_app/features/onboarding/presentation/welcome_screen.dart';
import 'package:pod_cast_app/features/player/presentation/now_playing_screen.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_screen.dart';
import 'package:pod_cast_app/features/podcast/presentation/podcast_screen.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_screen.dart';
import 'package:pod_cast_app/ui/components/placeholder_screen.dart';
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
  static const podcastPath = '/podcast';
  static const episodePath = '/episode';
  static const player = '/player';
  static const queue = '/queue';
  static const downloads = '/downloads';

  /// `<base>/podcast?feedUrl=<encoded>`. [base] is the tab the detail opens
  /// in (see [branchOf]) so it renders inside the shell with that tab's stack.
  static String podcast(String feedUrl, {int? itunesId, String base = home}) =>
      Uri(
        path: '$base$podcastPath',
        queryParameters: {
          'feedUrl': feedUrl,
          if (itunesId != null) 'itunesId': '$itunesId',
        },
      ).toString();

  /// `<base>/episode?id=<encoded>`.
  static String episode(String id, {String base = home}) =>
      Uri(path: '$base$episodePath', queryParameters: {'id': id}).toString();

  /// The tab path ([home], [search], ...) that [context] is currently in.
  static String branchOf(BuildContext context) {
    final segments = GoRouterState.of(context).uri.pathSegments;
    if (segments.isEmpty) return home;
    final base = '/${segments.first}';
    return shellDestinations.any((d) => d.path == base) ? base : home;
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

/// Extra root-level (full-screen) routes: player, queue, downloads.
/// Kept in one list so the route tree stays readable.
List<RouteBase> _rootRoutes(GlobalKey<NavigatorState> rootNavigatorKey) => [
  GoRoute(
    path: Routes.player,
    parentNavigatorKey: rootNavigatorKey,
    pageBuilder: (context, state) {
      final reduce = context.reduceMotion;
      return CustomTransitionPage<void>(
        key: state.pageKey,
        child: const NowPlayingScreen(),
        transitionDuration: reduce ? Durations.short3 : Durations.medium4,
        reverseTransitionDuration: reduce ? Durations.short3 : Durations.short4,
        transitionsBuilder: (context, animation, secondary, child) =>
            context.reduceMotion
            ? FadeTransition(opacity: animation, child: child)
            : SlideTransition(
                position: Tween(begin: const Offset(0, 1), end: Offset.zero)
                    .animate(
                      CurvedAnimation(
                        parent: animation,
                        curve: Easing.emphasizedDecelerate,
                        reverseCurve: Easing.emphasizedAccelerate,
                      ),
                    ),
                child: child,
              ),
      );
    },
  ),
  GoRoute(
    path: Routes.queue,
    parentNavigatorKey: rootNavigatorKey,
    builder: (context, state) =>
        PlaceholderScreen(title: context.l10n.placeholderUpNext),
  ),
  GoRoute(
    path: Routes.downloads,
    parentNavigatorKey: rootNavigatorKey,
    builder: (context, state) => const DownloadsScreen(),
  ),
];

/// Podcast and episode detail for one tab. They are siblings of the tab's
/// root route inside its shell branch, so they render inside the shell
/// (navigation + mini-player) and each tab keeps its own back stack.
List<RouteBase> _detailRoutes(String base) => [
  GoRoute(
    path: '$base${Routes.podcastPath}',
    builder: (context, state) => PodcastScreen(
      feedUrl: state.uri.queryParameters['feedUrl'] ?? '',
      hint: state.extra is PodcastSearchResult
          ? state.extra! as PodcastSearchResult
          : null,
    ),
  ),
  GoRoute(
    path: '$base${Routes.episodePath}',
    builder: (context, state) =>
        EpisodeScreen(episodeId: state.uri.queryParameters['id'] ?? ''),
  ),
];

final routerProvider = Provider<GoRouter>((ref) {
  final prefs = ref.read(appPreferencesProvider);
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Routes.home,
    redirect: (context, state) {
      final atWelcome = state.matchedLocation == Routes.welcome;
      if (!prefs.onboardingDone && !atWelcome) return Routes.welcome;
      return null;
    },
    routes: [
      GoRoute(
        path: Routes.welcome,
        builder: (context, state) => const WelcomeScreen(),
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
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.home,
                builder: (context, state) => const HomeScreen(),
              ),
              ..._detailRoutes(Routes.home),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.search,
                builder: (context, state) =>
                    SearchScreen(initialQuery: state.uri.queryParameters['q']),
              ),
              ..._detailRoutes(Routes.search),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.inbox,
                builder: (context, state) => const InboxScreen(),
              ),
              ..._detailRoutes(Routes.inbox),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.library,
                builder: (context, state) => const LibraryScreen(),
              ),
              ..._detailRoutes(Routes.library),
            ],
          ),
        ],
      ),
      GoRoute(
        path: Routes.settings,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const SettingsScreen(),
        routes: [
          GoRoute(
            path: 'account',
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => const AccountScreen(),
          ),
        ],
      ),
      ..._rootRoutes(rootNavigatorKey),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// Bumped when the active destination is reselected; screens scroll to top.
final tabReselectProvider = NotifierProvider<TabReselect, (int, int)>(
  TabReselect.new,
);

class TabReselect extends Notifier<(int, int)> {
  @override
  (int, int) build() => (-1, 0);

  void reselect(int branch) => state = (branch, state.$2 + 1);
}
