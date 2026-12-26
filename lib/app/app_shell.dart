import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/ui/components/brand_mark.dart';

/// Hosts the destinations, the navigation bar/rail and the player panel.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  void _onSelect(int index) {
    unawaited(AppHaptics.tick());
    final navigationShell = widget.navigationShell;
    // A destination tap (rail layouts keep the rail usable) collapses the
    // player panel.
    ref.read(playerPanelProvider.notifier).collapse();
    if (index == navigationShell.currentIndex) {
      ref.read(tabReselectProvider.notifier).reselect(index);
    }
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    // Size class and posture, re-evaluated on every resize (fold/unfold,
    // multi-window). One tree for both layouts: the branch navigators keep
    // their state because the content subtree is keyed and never re-parented.
    final window = WindowLayout.of(context);
    final wide = window.usesRail;
    final newCount = ref.watch(newEpisodeCountProvider).value ?? 0;
    Widget icon(ShellDestination d, IconData data) =>
        d.path == Routes.inbox ? _InboxIcon(data, count: newCount) : Icon(data);
    return PlayerPanelHost(
      content: navigationShell,
      rail: wide
          ? NavigationRail(
              key: const ValueKey('rail'),
              // Short windows and an open keyboard leave less room than the
              // destinations need.
              scrollable: true,
              leading: window.isSmall
                  ? null
                  : const Padding(
                      padding: EdgeInsets.symmetric(vertical: Space.md),
                      child: TanakaCastMark.badge(size: 36),
                    ),
              selectedIndex: navigationShell.currentIndex,
              onDestinationSelected: _onSelect,
              destinations: [
                for (final d in shellDestinations)
                  NavigationRailDestination(
                    icon: icon(d, d.icon),
                    selectedIcon: icon(d, d.selectedIcon),
                    label: Text(d.label(context.l10n)),
                  ),
              ],
            )
          : null,
      navigationBar: wide
          ? null
          : NavigationBar(
              labelBehavior: window.isSmall
                  ? NavigationDestinationLabelBehavior.onlyShowSelected
                  : null,
              selectedIndex: navigationShell.currentIndex,
              onDestinationSelected: _onSelect,
              destinations: [
                for (final d in shellDestinations)
                  NavigationDestination(
                    icon: icon(d, d.icon),
                    selectedIcon: icon(d, d.selectedIcon),
                    label: d.label(context.l10n),
                  ),
              ],
            ),
    );
  }
}

/// The Inbox icon with the number of new episodes (DESIGN_SYSTEM 7).
class _InboxIcon extends StatelessWidget {
  const _InboxIcon(this.icon, {required this.count});

  final IconData icon;
  final int count;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return Icon(icon);
    return Semantics(
      label: context.l10n.inboxNewEpisodesCount(count),
      child: ExcludeSemantics(
        child: Badge.count(count: count, maxCount: 99, child: Icon(icon)),
      ),
    );
  }
}

/// A page stacked inside a tab. The system back gesture reaches every
/// navigator's top page at once, seen or not, so a page takes it only while
/// its tab is showing and nothing (player panel, root page) covers it.
class BranchPage extends StatelessWidget {
  const BranchPage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final covered = PlayerPanelScope.maybeOf(context)?.coversPages ?? false;
    // FadeThroughBranches disables tickers in the tabs that are not showing.
    final showing = TickerMode.valuesOf(context).enabled;
    return PopScope(canPop: showing && !covered, child: child);
  }
}

/// Keeps every branch alive (Offstage + TickerMode) and fades/scales the
/// incoming one in (DESIGN_SYSTEM 9.2 fade-through). Instant with reduced
/// motion.
class FadeThroughBranches extends StatefulWidget {
  const FadeThroughBranches({
    super.key,
    required this.currentIndex,
    required this.children,
  });

  final int currentIndex;
  final List<Widget> children;

  @override
  State<FadeThroughBranches> createState() => _FadeThroughBranchesState();
}

class _FadeThroughBranchesState extends State<FadeThroughBranches>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 210),
    value: 1,
  );
  late final CurvedAnimation curved = CurvedAnimation(
    parent: _c,
    curve: Easing.emphasizedDecelerate,
  );
  late final Animation<double> scale = Tween<double>(
    begin: 0.92,
    end: 1,
  ).animate(curved);

  bool _lastReduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = context.reduceMotion;
    if (reduce && !_lastReduceMotion && _c.isAnimating) {
      _c.value = 1;
    }
    _lastReduceMotion = reduce;
  }

  @override
  void didUpdateWidget(FadeThroughBranches old) {
    super.didUpdateWidget(old);
    if (old.currentIndex != widget.currentIndex) {
      if (context.reduceMotion) {
        _c.value = 1;
      } else {
        _c.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    curved.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Same structure for every branch so their state survives switches.
        for (var i = 0; i < widget.children.length; i++)
          Offstage(
            key: ValueKey(i),
            offstage: i != widget.currentIndex,
            child: ExcludeFocus(
              excluding: i != widget.currentIndex,
              child: TickerMode(
                enabled: i == widget.currentIndex,
                child: FadeTransition(
                  opacity: i == widget.currentIndex
                      ? curved
                      : kAlwaysCompleteAnimation,
                  child: ScaleTransition(
                    scale: i == widget.currentIndex
                        ? scale
                        : kAlwaysCompleteAnimation,
                    // The same show can be open in one tab and listed in
                    // another: a page over the shell must not see both.
                    child: HeroMode(
                      enabled: i == widget.currentIndex,
                      child: widget.children[i],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
