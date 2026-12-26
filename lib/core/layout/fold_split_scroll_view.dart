import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';

/// A [CustomScrollView] of [header] then [slivers]. In tabletop the header
/// stays above the fold and the rest scrolls below it (DESIGN_SYSTEM 7.1).
class FoldSplitScrollView extends StatefulWidget {
  const FoldSplitScrollView({
    super.key,
    required this.header,
    required this.slivers,
    this.physics,
  });

  final List<Widget> header;
  final List<Widget> slivers;
  final ScrollPhysics? physics;

  @override
  State<FoldSplitScrollView> createState() => _FoldSplitScrollViewState();
}

class _FoldSplitScrollViewState extends State<FoldSplitScrollView> {
  final _scroll = ScrollController();

  /// How far the first of the slivers is from the top, header included.
  double _headerExtent = 0;
  bool? _split;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Keeps the same rows in view when the header leaves or joins the list.
  void _keepPlace(bool split) {
    if (_split != null && _split != split && _scroll.hasClients) {
      final at = _scroll.position.pixels;
      _scroll.position.correctPixels(
        split
            ? math.max(0, at - _headerExtent)
            : (at > 0 ? at + _headerExtent : 0),
      );
    }
    _split = split;
  }

  @override
  Widget build(BuildContext context) {
    final window = WindowLayout.of(context);
    final split = window.isTabletop;
    _keepPlace(split);
    return LayoutBuilder(
      builder: (context, c) {
        final fold = window.fold.bounds;
        final top = split ? math.min(fold!.bottom, c.maxHeight) : 0.0;
        return Stack(
          children: [
            Positioned(
              key: const ValueKey('list'),
              left: 0,
              right: 0,
              top: top,
              bottom: 0,
              child: MediaQuery.removePadding(
                context: context,
                removeTop: split,
                child: CustomScrollView(
                  controller: _scroll,
                  physics: widget.physics,
                  slivers: [
                    if (!split) ...[
                      ...widget.header,
                      SliverLayoutBuilder(
                        builder: (context, constraints) {
                          _headerExtent = constraints.precedingScrollExtent;
                          return const SliverToBoxAdapter();
                        },
                      ),
                    ],
                    ...widget.slivers,
                  ],
                ),
              ),
            ),
            if (split)
              Positioned(
                key: const ValueKey('header'),
                left: 0,
                right: 0,
                top: 0,
                height: math.min(fold!.top, c.maxHeight),
                child: CustomScrollView(primary: false, slivers: widget.header),
              ),
          ],
        );
      },
    );
  }
}
