import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/features/player/presentation/play_actions.dart';
import 'package:pod_cast_app/features/player/presentation/play_pause_button.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/queue/data/queue_providers.dart';
import 'package:pod_cast_app/features/queue/domain/queue_repository.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_snackbar.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';

/// Opens Up next: a full screen on compact windows, a sheet on wider ones.
void openQueue(BuildContext context) {
  // The window, not the pane this was opened from.
  final size = MediaQuery.sizeOf(
    Navigator.of(context, rootNavigator: true).context,
  );
  if (size.width < Breakpoints.medium) {
    unawaited(context.push(Routes.queue));
    return;
  }
  unawaited(
    showModalBottomSheet<void>(
      context: context,
      anchorPoint: foldAnchorPoint,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      clipBehavior: Clip.antiAlias,
      builder: (context) => SizedBox(
        height: size.height * 0.7,
        // Its own messenger, so Undo shows above the sheet's barrier.
        child: const ScaffoldMessenger(child: QueueScreen()),
      ),
    ),
  );
}

/// Up next (DESIGN_SYSTEM 11.7): the loaded episode, then the queue, which
/// can be reordered and swiped away.
class QueueScreen extends ConsumerWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final queue = ref.watch(queueProvider);
    final items = ref.watch(upNextProvider);
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: Text(l10n.queueTitle),
        actions: [
          if (items.isNotEmpty)
            Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(_clear(context, ref)),
                child: Text(l10n.queueClear),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: AsyncValueView(
          value: queue,
          onRetry: () => ref.invalidate(queueProvider),
          data: (_) => _QueueBody(items: items),
        ),
      ),
    );
  }

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final controller = ref.read(queueProvider.notifier);
    final snack = queueSnackbar(context);
    final message = context.l10n.queueCleared;
    final slots = await controller.clear();
    if (slots.isNotEmpty) {
      snack(message, onUndo: () => controller.restore(slots));
    }
  }
}

class _QueueBody extends ConsumerWidget {
  const _QueueBody({required this.items});

  final List<QueuedEpisode> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final now = ref.watch(nowPlayingProvider).value;
    var total = Duration.zero;
    for (final i in items) {
      total += i.remaining ?? Duration.zero;
    }
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (now != null) ...[
          _Heading(l10n.queueNowPlaying),
          _NowPlayingRow(now: now),
        ],
        if (items.isNotEmpty)
          _Heading(
            total >= const Duration(minutes: 1)
                ? l10n.queueNextHeadingTime(
                    items.length,
                    formatMinutes(l10n, total),
                  )
                : l10n.queueNextHeading(items.length),
          ),
      ],
    );
    if (items.isEmpty) {
      return LayoutBuilder(
        builder: (context, c) => ListView(
          children: [
            header,
            ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: now == null ? c.maxHeight : c.maxHeight * 0.7,
              ),
              child: EmptyState(
                icon: Icons.queue_music_rounded,
                title: l10n.queueEmptyTitle,
                message: l10n.queueEmptyMessage,
                actionLabel: l10n.queueEmptyAction,
                onAction: () {
                  final router = GoRouter.of(context);
                  // Now Playing, which may have opened this, would otherwise
                  // still cover the Library.
                  ref.read(playerPanelProvider.notifier).collapse();
                  // Closes this screen or sheet first.
                  unawaited(Navigator.of(context).maybePop());
                  router.go(Routes.library);
                },
              ),
            ),
          ],
        ),
      );
    }
    final ids = [for (final i in items) i.episode.id];
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.only(bottom: Space.xl),
      header: header,
      itemCount: items.length,
      proxyDecorator: _proxy,
      onReorderStart: (_) => unawaited(AppHaptics.mediumImpact()),
      onReorderEnd: (_) => unawaited(AppHaptics.lightImpact()),
      onReorderItem: (from, to) => _move(ref, ids, from, to),
      itemBuilder: (context, i) =>
          _QueueRow(key: ValueKey(ids[i]), item: items[i], index: i, ids: ids),
    );
  }

  static Widget _proxy(Widget child, int index, Animation<double> animation) =>
      AnimatedBuilder(
        animation: animation,
        builder: (context, child) {
          final t = Easing.emphasizedDecelerate.transform(animation.value);
          return Transform.scale(
            scale: lerpDouble(1, 1.03, t),
            child: Material(
              elevation: lerpDouble(0, 6, t)!,
              color: context.colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(Radii.md),
              child: child,
            ),
          );
        },
        child: child,
      );
}

/// Moves the episode at [from] to [to] and saves the new order.
void _move(WidgetRef ref, List<String> ids, int from, int to) {
  final order = [...ids];
  order.insert(to, order.removeAt(from));
  unawaited(ref.read(queueProvider.notifier).reorder(order));
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.xs),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: context.text.labelLarge?.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
    ),
  );
}

class _EpisodeTitles extends StatelessWidget {
  const _EpisodeTitles({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: context.text.titleSmall,
      ),
      if (subtitle.isNotEmpty)
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.bodySmall?.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
    ],
  );
}

class _NowPlayingRow extends StatelessWidget {
  const _NowPlayingRow({required this.now});

  final NowPlaying now;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Space.sm),
    child: Material(
      color: context.podColors.nowPlayingRow,
      borderRadius: BorderRadius.circular(Radii.md),
      child: Padding(
        padding: const EdgeInsets.all(Space.sm),
        child: Row(
          children: [
            ExcludeSemantics(
              child: ArtworkImage(url: now.artworkUrl, size: Sizes.artRow),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: _EpisodeTitles(title: now.title, subtitle: now.subtitle),
            ),
            const PlayPauseButton(size: Sizes.minTouch),
          ],
        ),
      ),
    ),
  );
}

enum _RowAction { top, up, down, remove }

class _QueueRow extends ConsumerWidget {
  const _QueueRow({
    super.key,
    required this.item,
    required this.index,
    required this.ids,
  });

  final QueuedEpisode item;
  final int index;
  final List<String> ids;

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final controller = ref.read(queueProvider.notifier);
    final snack = queueSnackbar(context);
    final message = context.l10n.queueRemoved;
    final slot = await controller.remove(item.episode.id);
    if (slot != null) {
      snack(message, onUndo: () => controller.restore([slot]));
    }
  }

  void _run(BuildContext context, WidgetRef ref, _RowAction action) {
    switch (action) {
      case _RowAction.top:
        _move(ref, ids, index, 0);
      case _RowAction.up:
        _move(ref, ids, index, index - 1);
      case _RowAction.down:
        _move(ref, ids, index, index + 1);
      case _RowAction.remove:
        unawaited(_remove(context, ref));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.colors;
    final episode = item.episode;
    final subtitle = [
      if (item.podcast?.title case final t? when t.isNotEmpty) t,
      if (item.remaining case final d?) formatMinutes(l10n, d),
    ].join(' · ');
    final actions = <_RowAction, String>{
      if (index > 0) _RowAction.top: l10n.queueMoveTop,
      if (index > 0) _RowAction.up: l10n.queueMoveUp,
      if (index < ids.length - 1) _RowAction.down: l10n.queueMoveDown,
      _RowAction.remove: l10n.queueRemove,
    };
    return Dismissible(
      key: ValueKey('dismiss-${episode.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) {
        unawaited(AppHaptics.lightImpact());
        unawaited(_remove(context, ref));
      },
      background: ColoredBox(
        color: colors.errorContainer,
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: Icon(
              Icons.playlist_remove_rounded,
              color: colors.onErrorContainer,
            ),
          ),
        ),
      ),
      child: Semantics(
        container: true,
        customSemanticsActions: {
          for (final MapEntry(:key, :value) in actions.entries)
            CustomSemanticsAction(label: value): () => _run(context, ref, key),
        },
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => unawaited(togglePlayback(context, ref, episode.id)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.sm),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    child: Semantics(
                      label: l10n.queueReorder,
                      child: const SizedBox.square(
                        dimension: Sizes.minTouch,
                        child: Icon(Icons.drag_indicator_rounded),
                      ),
                    ),
                  ),
                  ExcludeSemantics(
                    child: ArtworkImage(
                      url: episode.artworkUrl ?? item.podcast?.artworkUrl,
                      size: Sizes.artRow,
                    ),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: _EpisodeTitles(
                      title: episode.title,
                      subtitle: subtitle,
                    ),
                  ),
                  PopupMenuButton<_RowAction>(
                    tooltip: l10n.queueOptions,
                    onSelected: (a) => _run(context, ref, a),
                    itemBuilder: (context) => [
                      for (final MapEntry(:key, :value) in actions.entries)
                        PopupMenuItem(value: key, child: Text(value)),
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
