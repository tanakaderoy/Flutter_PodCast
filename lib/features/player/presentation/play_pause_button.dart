import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/ui/components/press_scale.dart';

/// Play/pause with the built-in morphing icon (DESIGN_SYSTEM 9.4); shows a
/// spinner while buffering.
class PlayPauseButton extends ConsumerStatefulWidget {
  const PlayPauseButton({super.key, this.size = 48, this.large = false});

  final double size;

  /// Filled primary style for Now Playing.
  final bool large;

  @override
  ConsumerState<PlayPauseButton> createState() => _PlayPauseButtonState();
}

class _PlayPauseButtonState extends ConsumerState<PlayPauseButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _icon = AnimationController(
    vsync: this,
    duration: Durations.short4,
  );
  bool? _lastPlaying;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(playerSnapshotProvider).value?.playing ?? false;
    _lastPlaying = initial;
    _icon.value = initial ? 1.0 : 0.0;
  }

  @override
  void dispose() {
    _icon.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playerSnapshotProvider, (_, next) {
      final playing = next.value?.playing ?? false;
      if (playing == _lastPlaying) return;
      _lastPlaying = playing;
      final target = playing ? 1.0 : 0.0;
      if (context.reduceMotion) {
        _icon.value = target;
      } else {
        _icon.animateTo(target, curve: Curves.easeInOutCubicEmphasized);
      }
    });

    final snapshot = ref.watch(playerSnapshotProvider).value;
    final playing = snapshot?.playing ?? false;
    final buffering = snapshot?.isBuffering ?? false;
    final colors = Theme.of(context).colorScheme;
    final iconColor = widget.large
        ? colors.onPrimary
        : colors.onSecondaryContainer;
    final tooltip = buffering
        ? (playing
              ? context.l10n.playerPauseBufferingTooltip
              : context.l10n.playerBufferingTooltip)
        : (playing
              ? context.l10n.playerPauseTooltip
              : context.l10n.playerPlayTooltip);
    final Widget icon = buffering
        ? ExcludeSemantics(
            child: SizedBox.square(
              dimension: widget.size * 0.4,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: iconColor,
              ),
            ),
          )
        : AnimatedIcon(
            icon: AnimatedIcons.play_pause,
            progress: _icon,
            size: widget.size * (widget.large ? 0.45 : 0.5),
            color: iconColor,
          );
    void onPressed() {
      unawaited(AppHaptics.lightImpact());
      unawaited(ref.read(playerControllerProvider.notifier).toggle());
    }

    final button = widget.large
        ? IconButton.filled(
            tooltip: tooltip,
            iconSize: widget.size * 0.45,
            style: IconButton.styleFrom(
              minimumSize: Size.square(widget.size),
              backgroundColor: colors.primary,
            ),
            onPressed: onPressed,
            icon: icon,
          )
        : IconButton.filledTonal(
            tooltip: tooltip,
            style: IconButton.styleFrom(minimumSize: Size.square(widget.size)),
            onPressed: onPressed,
            icon: icon,
          );
    return PressScale(child: button);
  }
}
