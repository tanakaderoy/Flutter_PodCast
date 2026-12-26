import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/ui/components/account_action.dart';
import 'package:pod_cast_app/ui/components/offline_banner.dart';

/// Scaffold for a destination's root screen: app bar with the account
/// avatar, and scroll-to-top when the destination is reselected.
///
/// [body] receives the [ScrollController] to attach to its main scrollable.
class TopLevelScaffold extends ConsumerStatefulWidget {
  const TopLevelScaffold({
    super.key,
    required this.branch,
    required this.title,
    required this.body,
    this.titleWidget,
    this.actions = const [],
  });

  final int branch;
  final String title;
  final Widget? titleWidget;
  final Widget Function(BuildContext context, ScrollController controller) body;
  final List<Widget> actions;

  @override
  ConsumerState<TopLevelScaffold> createState() => _TopLevelScaffoldState();
}

class _TopLevelScaffoldState extends ConsumerState<TopLevelScaffold> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tabReselectProvider, (_, next) {
      if (next.$1 == widget.branch && _scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: context.motion(Durations.medium4),
          curve: Easing.emphasizedDecelerate,
        );
      }
    });
    final onDownloadsTab =
        widget.branch == 3 &&
        ref.watch(libraryTabProvider) == LibraryTab.downloads;
    return Scaffold(
      appBar: AppBar(
        title: widget.titleWidget ?? Text(widget.title),
        actions: [
          ...widget.actions,
          AccountAction(onPressed: () => context.push(Routes.settings)),
        ],
      ),
      body: Column(
        children: [
          OfflineBanner(showDownloadsAction: !onDownloadsTab),
          Expanded(child: widget.body(context, _scroll)),
        ],
      ),
    );
  }
}
