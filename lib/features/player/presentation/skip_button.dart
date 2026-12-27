import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/haptics/app_haptics.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/features/player/presentation/skip_icon.dart';

/// Skip back or forward by [seconds], with its tooltip and haptic.
class SkipButton extends StatelessWidget {
  const SkipButton({
    super.key,
    required this.forward,
    required this.seconds,
    required this.onSkip,
    this.iconSize,
  });

  final bool forward;
  final int seconds;
  final VoidCallback onSkip;
  final double? iconSize;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: forward
        ? context.l10n.playerSkipForwardTooltip(seconds)
        : context.l10n.playerSkipBackTooltip(seconds),
    iconSize: iconSize,
    icon: iconSize == null
        ? skipIcon(forward: forward, seconds: seconds)
        : skipIcon(forward: forward, seconds: seconds, size: iconSize!),
    onPressed: () {
      unawaited(AppHaptics.tap());
      onSkip();
    },
  );
}
