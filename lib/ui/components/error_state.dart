import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/failure_l10n.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:podcast_core/podcast_core.dart';

/// Full-region error with a Retry action (DESIGN_SYSTEM 8.12).
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final offline = error is NetworkFailure;
    final l10n = context.l10n;
    final message = switch (error) {
      final Failure f => failureMessage(l10n, f),
      _ => l10n.errorGenericMessage,
    };
    return Semantics(
      liveRegion: true,
      child: EmptyState(
        icon: offline ? Icons.cloud_off_rounded : Icons.error_outline_rounded,
        title: offline ? l10n.errorOfflineTitle : l10n.errorGenericTitle,
        message: message,
        actionLabel: onRetry == null ? null : l10n.commonRetry,
        onAction: onRetry,
        isError: true,
      ),
    );
  }
}
