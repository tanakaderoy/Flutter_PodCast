import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// "+ Follow" / "✓ Following" toggle (DESIGN_SYSTEM 11.4, 9.5 morph).
class SubscribeButton extends StatelessWidget {
  const SubscribeButton({
    super.key,
    required this.subscribed,
    required this.onPressed,
  });

  final bool subscribed;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final duration = context.motion(Durations.short4);
    final Widget button = subscribed
        ? OutlinedButton.icon(
            key: const ValueKey('following'),
            onPressed: onPressed,
            icon: const Icon(Icons.check_rounded),
            label: Text(context.l10n.podcastFollowingButton),
          )
        : FilledButton.icon(
            key: const ValueKey('follow'),
            onPressed: onPressed,
            icon: const Icon(Icons.add_rounded),
            label: Text(context.l10n.podcastFollowButton),
          );
    return AnimatedSize(
      duration: duration,
      curve: Easing.standard,
      child: AnimatedSwitcher(
        duration: duration,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.9, end: 1).animate(animation),
            child: child,
          ),
        ),
        child: button,
      ),
    );
  }
}
