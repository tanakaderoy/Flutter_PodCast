import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/player/presentation/mini_player.dart';

/// Hosts the destinations, the mini-player slot and the navigation bar/rail.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _onSelect(WidgetRef ref, int index) {
    if (index == navigationShell.currentIndex) {
      ref.read(tabReselectProvider.notifier).reselect(index);
    }
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Window size class, re-evaluated on every resize (fold/unfold,
    // multi-window). One tree for both layouts: the branch navigators keep
    // their state because the content subtree is keyed and never re-parented.
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.medium;
    return Scaffold(
      body: Row(
        children: [
          if (wide)
            NavigationRail(
              key: const ValueKey('rail'),
              selectedIndex: navigationShell.currentIndex,
              onDestinationSelected: (i) => _onSelect(ref, i),
              destinations: [
                for (final d in shellDestinations)
                  NavigationRailDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon),
                    label: Text(d.label(context.l10n)),
                  ),
              ],
            ),
          Expanded(
            key: const ValueKey('content'),
            child: Column(
              children: [
                Expanded(child: navigationShell),
                const MiniPlayerSlot(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: navigationShell.currentIndex,
              onDestinationSelected: (i) => _onSelect(ref, i),
              destinations: [
                for (final d in shellDestinations)
                  NavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon),
                    label: d.label(context.l10n),
                  ),
              ],
            ),
    );
  }
}

/// Where the mini-player lives.
class MiniPlayerSlot extends StatelessWidget {
  const MiniPlayerSlot({super.key});

  @override
  Widget build(BuildContext context) => const MiniPlayer();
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
                  child: widget.children[i],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
