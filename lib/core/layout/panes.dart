import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';

/// How the pages of a tab share the content area.
enum PaneMode {
  /// One page at a time, full size.
  single,

  /// Expanded, flat: a detail page opens beside the list.
  split,

  /// Two panes on either side of a vertical fold, always.
  book,

  /// Pages stay above a horizontal fold unless they lay out both halves.
  tabletop,
}

/// Which part a page of a tab plays.
enum PaneRole { list, detail }

/// Where the shell puts the pages of its tabs. The route stack never depends
/// on it: folding only moves the same pages.
@immutable
class PaneLayout {
  const PaneLayout({
    required this.mode,
    this.listWidth = 0,
    this.gap = 0,
    this.listBottomInset = 0,
    this.topHeight = 0,
    this.detailCovered = false,
  });

  final PaneMode mode;

  /// Width of the list pane when side by side.
  final double listWidth;

  /// Space between the panes: the hinge.
  final double gap;

  /// Room the list pane leaves for the player and navigation bar over it.
  final double listBottomInset;

  /// Height of the part above the fold in tabletop.
  final double topHeight;

  /// The open player lies over the detail pane.
  final bool detailCovered;

  bool get sideBySide => mode == PaneMode.split || mode == PaneMode.book;

  /// A book's list is always in the left half, under the player.
  bool _listAtLeft(TextDirection direction) =>
      mode == PaneMode.book || direction == TextDirection.ltr;

  /// The list pane; [open] (0 to 1) is how far a detail page is in.
  Rect listRect(Size size, TextDirection direction, double open) {
    final full = Offset.zero & size;
    switch (mode) {
      case PaneMode.single:
        return full;
      case PaneMode.tabletop:
        return _top(size);
      case PaneMode.split || PaneMode.book:
        final width = math.min(listWidth, size.width);
        final pane = Rect.fromLTWH(
          _listAtLeft(direction) ? 0 : size.width - width,
          0,
          width,
          math.max(0, size.height - listBottomInset),
        );
        return mode == PaneMode.book ? pane : Rect.lerp(full, pane, open)!;
    }
  }

  Rect detailRect(Size size, TextDirection direction, {bool spans = false}) {
    if (mode == PaneMode.tabletop && !spans) return _top(size);
    if (!sideBySide) return Offset.zero & size;
    final start = math.min(listWidth + gap, size.width);
    return Rect.fromLTWH(
      _listAtLeft(direction) ? start : 0,
      0,
      size.width - start,
      size.height,
    );
  }

  Rect _top(Size size) =>
      Rect.fromLTWH(0, 0, size.width, math.min(topHeight, size.height));

  @override
  bool operator ==(Object other) =>
      other is PaneLayout &&
      mode == other.mode &&
      listWidth == other.listWidth &&
      gap == other.gap &&
      listBottomInset == other.listBottomInset &&
      topHeight == other.topHeight &&
      detailCovered == other.detailCovered;

  @override
  int get hashCode => Object.hash(
    mode,
    listWidth,
    gap,
    listBottomInset,
    topHeight,
    detailCovered,
  );
}

/// Gives the pages of the tabs their [PaneLayout].
class PaneScope extends InheritedWidget {
  const PaneScope({super.key, required this.layout, required super.child});

  final PaneLayout layout;

  static const _none = PaneLayout(mode: PaneMode.single);

  static PaneLayout of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaneScope>()?.layout ?? _none;

  /// [of] without registering a build dependency.
  static PaneLayout read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PaneScope>()?.layout ?? _none;

  /// Whether [context] is in a list that shows its details beside it.
  static bool inListPane(BuildContext context) =>
      read(context).sideBySide &&
      context.getInheritedWidgetOfExactType<_PaneRoleScope>()?.role ==
          PaneRole.list;

  @override
  bool updateShouldNotify(PaneScope old) => layout != old.layout;
}

class _PaneRoleScope extends InheritedWidget {
  const _PaneRoleScope({required this.role, required super.child});

  final PaneRole role;

  @override
  bool updateShouldNotify(_PaneRoleScope old) => role != old.role;
}

/// A tab's page. Beside its list, a detail page is a see-through route that
/// fills only its own pane, so the list under it stays visible and usable;
/// everywhere else it is an ordinary Material page.
class PanePage<T> extends Page<T> {
  const PanePage({
    required this.role,
    required this.child,
    this.spansFold = false,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  final PaneRole role;

  /// The page lays out both halves of a tabletop window itself.
  final bool spansFold;
  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) => _PaneRoute<T>(this);
}

class _PaneRoute<T> extends PageRoute<T> with MaterialRouteTransitionMixin<T> {
  _PaneRoute(PanePage<T> page) : super(settings: page);

  PanePage<T> get _page => settings as PanePage<T>;

  bool _beside(PaneLayout layout) =>
      layout.sideBySide && _page.role == PaneRole.detail;

  PaneLayout get _layout {
    final context = navigator?.context;
    return context == null ? PaneScope._none : PaneScope.read(context);
  }

  @override
  bool get opaque => !_beside(_layout);

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration =>
      _beside(_layout) ? Durations.medium4 : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      _beside(_layout) ? Durations.short4 : super.reverseTransitionDuration;

  /// The panes changed: whether the list shows under this page may have too.
  void layoutChanged() {
    if (!isActive) return;
    if (animation!.isCompleted) overlayEntries.first.opaque = opaque;
    changedInternalState();
  }

  @override
  Widget buildModalBarrier() {
    final barrier = super.buildModalBarrier();
    return Builder(
      builder: (context) =>
          _beside(PaneScope.of(context)) ? const SizedBox.shrink() : barrier,
    );
  }

  @override
  Widget buildContent(BuildContext context) => _PaneSlot(
    route: this,
    role: _page.role,
    spansFold: _page.spansFold,
    child: _page.child,
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (!PaneScope.of(context).sideBySide) {
      return super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    if (_page.role == PaneRole.list) return child;
    // Shared axis from the hinge side (DESIGN_SYSTEM 9.10).
    final curved = animation.drive(
      CurveTween(curve: Easing.emphasizedDecelerate),
    );
    final from = Directionality.of(context) == TextDirection.ltr ? -48.0 : 48.0;
    final reduce = context.reduceMotion;
    return AnimatedBuilder(
      animation: curved,
      builder: (context, child) => Opacity(
        opacity: curved.value.clamp(0, 1),
        child: Transform.translate(
          offset: Offset(reduce ? 0 : from * (1 - curved.value), 0),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// Puts a tab's page in its pane.
class _PaneSlot extends StatefulWidget {
  const _PaneSlot({
    required this.route,
    required this.role,
    required this.spansFold,
    required this.child,
  });

  final _PaneRoute<Object?> route;
  final PaneRole role;
  final bool spansFold;
  final Widget child;

  @override
  State<_PaneSlot> createState() => _PaneSlotState();
}

class _PaneSlotState extends State<_PaneSlot> {
  PaneMode? _mode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mode = PaneScope.of(context).mode;
    if (_mode != null && _mode != mode) {
      // Overlay entries cannot change while the tree builds.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.route.layoutChanged();
      });
    }
    _mode = mode;
  }

  @override
  Widget build(BuildContext context) {
    final layout = PaneScope.of(context);
    final direction = Directionality.of(context);
    final isList = widget.role == PaneRole.list;
    // For a list: the detail page over it. For a detail: the next one.
    final above = widget.route.secondaryAnimation!;
    return _PaneRoleScope(
      role: widget.role,
      child: HeroMode(
        // Both ends of the flight stay on screen side by side.
        enabled: !layout.sideBySide,
        child: AnimatedBuilder(
          animation: above,
          child: widget.child,
          builder: (context, child) {
            final open = above.isForwardOrCompleted;
            final hidden =
                !isList &&
                layout.sideBySide &&
                (above.isCompleted || layout.detailCovered);
            final placed = _PlacedPane(
              arrangement: layout.mode,
              rectOf: isList
                  ? (size) => layout.listRect(
                      size,
                      direction,
                      Easing.emphasizedDecelerate.transform(above.value),
                    )
                  : (size) => layout.detailRect(
                      size,
                      direction,
                      spans: widget.spansFold,
                    ),
              restRectOf: isList
                  ? (size) => layout.listRect(size, direction, open ? 1 : 0)
                  : null,
              avoidsFold:
                  layout.sideBySide ||
                  (layout.mode == PaneMode.tabletop &&
                      (isList || !widget.spansFold)),
              child: child!,
            );
            return Offstage(
              offstage: hidden,
              child: ExcludeFocus(
                excluding: hidden,
                child: TickerMode(
                  enabled: !hidden,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      placed,
                      if (isList &&
                          layout.mode == PaneMode.book &&
                          !layout.detailCovered &&
                          !above.isCompleted)
                        LayoutBuilder(
                          builder: (context, c) => _place(
                            layout.detailRect(c.biggest, direction),
                            c.biggest,
                            const _NothingOpen(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The detail pane of a book before anything is opened.
class _NothingOpen extends StatelessWidget {
  const _NothingOpen();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.surface,
    child: SafeArea(
      child: EmptyState(
        icon: Icons.podcasts_rounded,
        title: context.l10n.paneEmptyTitle,
        message: context.l10n.paneEmptyMessage,
      ),
    ),
  );
}

/// Keeps a page that covers the whole window off the fold: above a horizontal
/// one, right of a vertical one.
class FoldSafe extends StatelessWidget {
  const FoldSafe({super.key, required this.child, this.spansHinge = false});

  final Widget child;

  /// The page lays out both sides of a vertical fold itself.
  final bool spansHinge;

  @override
  Widget build(BuildContext context) {
    final window = WindowLayout.of(context);
    final fold = window.fold.bounds;
    final avoids = window.isTabletop || (window.isBook && !spansHinge);
    return ColoredBox(
      color: context.colors.surface,
      child: _PlacedPane(
        arrangement: avoids ? window.posture : Posture.flat,
        rectOf: (size) => !avoids
            ? Offset.zero & size
            : window.isTabletop
            ? Rect.fromLTRB(0, 0, size.width, math.min(fold!.top, size.height))
            : Rect.fromLTRB(
                math.min(fold!.right, size.width),
                0,
                size.width,
                size.height,
              ),
        avoidsFold: avoids,
        child: child,
      ),
    );
  }
}

/// [data] for a pane at [rect] of an area of [area]: insets only where the
/// pane touches that edge, and no fold.
MediaQueryData paneMediaQuery(MediaQueryData data, Size area, Rect rect) => data
    .removePadding(
      removeLeft: rect.left > 0,
      removeTop: rect.top > 0,
      removeRight: rect.right < area.width,
      removeBottom: rect.bottom < area.height,
    )
    .copyWith(
      size: rect.size,
      displayFeatures: const [],
      viewInsets: data.viewInsets.copyWith(
        bottom: math.max(
          0,
          data.viewInsets.bottom - (area.height - rect.bottom),
        ),
      ),
    );

Widget _place(Rect rect, Size area, Widget child) => Padding(
  padding: EdgeInsets.fromLTRB(
    math.max(0, rect.left),
    math.max(0, rect.top),
    math.max(0, area.width - rect.right),
    math.max(0, area.height - rect.bottom),
  ),
  child: Builder(
    builder: (context) => MediaQuery(
      data: paneMediaQuery(MediaQuery.of(context), area, rect),
      child: child,
    ),
  ),
);

/// Places [child] at a rect of the available area, moving it there when the
/// [arrangement] changes (DESIGN_SYSTEM 9.10). Plain resizes are followed at
/// once. The tree is the same in every arrangement, so the child keeps its
/// state.
class _PlacedPane extends StatefulWidget {
  const _PlacedPane({
    required this.arrangement,
    required this.rectOf,
    required this.avoidsFold,
    required this.child,
    this.restRectOf,
  });

  final Object arrangement;
  final Rect Function(Size area) rectOf;

  /// Where [rectOf] is headed while it animates. The child is told this size,
  /// so it does not rebuild on every frame.
  final Rect Function(Size area)? restRectOf;
  final bool avoidsFold;
  final Widget child;

  @override
  State<_PlacedPane> createState() => _PlacedPaneState();
}

class _PlacedPaneState extends State<_PlacedPane>
    with SingleTickerProviderStateMixin {
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: Durations.medium4,
    value: 1,
  );
  Rect? _from;
  Rect? _shown;

  @override
  void didUpdateWidget(_PlacedPane old) {
    super.didUpdateWidget(old);
    if (old.arrangement == widget.arrangement) return;
    // Hidden pages cannot animate and are already in place when shown.
    if (context.reduceMotion || !TickerMode.valuesOf(context).enabled) {
      _move.value = 1;
      return;
    }
    _from = _shown;
    unawaited(_move.forward(from: 0));
  }

  /// [from] moved inside [area], which may have become smaller, so the page is
  /// not squeezed on the way.
  Rect _within(Size area, Rect from) => from.shift(
    Offset(
      math.min(0, math.max(-from.left, area.width - from.right)),
      math.min(0, math.max(-from.top, area.height - from.bottom)),
    ),
  );

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        final area = c.biggest;
        final target = widget.rectOf(area);
        final rest = widget.restRectOf?.call(area) ?? target;
        return AnimatedBuilder(
          animation: _move,
          child: MediaQuery(
            data: widget.avoidsFold && rest != Offset.zero & area
                ? paneMediaQuery(data, area, rest)
                : data,
            child: widget.child,
          ),
          builder: (context, child) {
            final from = _from;
            final rect = _shown = from == null || _move.isCompleted
                ? target
                : Rect.lerp(
                    _within(area, from),
                    target,
                    Easing.emphasizedDecelerate.transform(_move.value),
                  )!;
            return Padding(
              padding: EdgeInsets.fromLTRB(
                math.max(0, rect.left),
                math.max(0, rect.top),
                math.max(0, area.width - rect.right),
                math.max(0, area.height - rect.bottom),
              ),
              child: child,
            );
          },
        );
      },
    );
  }
}
