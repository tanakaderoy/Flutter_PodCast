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

  @override
  void dispose() {
    _icon.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(playerSnapshotProvider).value;
    final playing = snapshot?.playing ?? false;
    final buffering = snapshot?.isBuffering ?? false;
    final target = playing ? 1.0 : 0.0;
    if (_icon.value != target) {
      if (context.reduceMotion) {
        _icon.value = target;
      } else {
        _icon.animateTo(target, curve: Curves.easeInOutCubicEmphasized);
      }
    }
    final colors = Theme.of(context).colorScheme;
    final iconColor = widget.large
        ? colors.onPrimary
        : colors.onSecondaryContainer;
    final Widget icon = buffering && playing
        ? SizedBox.square(
            dimension: widget.size * 0.4,
            child: CircularProgressIndicator(strokeWidth: 3, color: iconColor),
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
            tooltip: playing
                ? context.l10n.playerPauseTooltip
                : context.l10n.playerPlayTooltip,
            iconSize: widget.size * 0.45,
            style: IconButton.styleFrom(
              minimumSize: Size.square(widget.size),
              backgroundColor: colors.primary,
            ),
            onPressed: onPressed,
            icon: icon,
          )
        : IconButton.filledTonal(
            tooltip: playing
                ? context.l10n.playerPauseTooltip
                : context.l10n.playerPlayTooltip,
            style: IconButton.styleFrom(minimumSize: Size.square(widget.size)),
            onPressed: onPressed,
            icon: icon,
          );
    return PressScale(child: button);
  }
}
