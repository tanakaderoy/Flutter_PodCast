import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';

/// One line saying how current the cloud backup is (DESIGN_SYSTEM 11.11).
class SyncStatusLine extends ConsumerWidget {
  const SyncStatusLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider).value;
    if (status == null || status.phase == SyncPhase.disabled) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final colors = context.colors;
    final muted = colors.onSurfaceVariant;
    final (icon, color, text) = switch (status.phase) {
      SyncPhase.syncing => (Icons.sync_rounded, muted, l10n.syncStatusSyncing),
      SyncPhase.error when status.offline => (
        Icons.cloud_off_rounded,
        muted,
        l10n.syncStatusOffline,
      ),
      SyncPhase.error => (
        Icons.error_outline_rounded,
        colors.error,
        l10n.syncStatusFailed,
      ),
      SyncPhase.confirmAccount => (
        Icons.cloud_off_rounded,
        muted,
        l10n.syncStatusWaiting,
      ),
      SyncPhase.idle || SyncPhase.disabled => (
        Icons.cloud_done_rounded,
        colors.tertiary,
        _syncedAt(l10n, status.lastSyncedAt, ref.read(clockProvider)()),
      ),
    };
    return Row(
      children: [
        _Spin(
          active: status.phase == SyncPhase.syncing,
          child: Icon(icon, size: 16, color: color),
        ),
        const SizedBox(width: Space.sm),
        Flexible(
          child: Text(
            text,
            style: context.text.labelMedium?.copyWith(color: color),
          ),
        ),
      ],
    );
  }

  static String _syncedAt(AppLocalizations l10n, DateTime? at, DateTime now) {
    if (at == null) return l10n.syncStatusWaiting;
    final age = now.difference(at);
    if (age.inMinutes < 1) return l10n.syncStatusJustNow;
    if (age.inHours < 1) return l10n.syncStatusMinutesAgo(age.inMinutes);
    if (age.inDays < 1) return l10n.syncStatusHoursAgo(age.inHours);
    return l10n.syncStatusOnDate(at);
  }
}

/// Turns [child] while [active], unless animations are off.
class _Spin extends StatefulWidget {
  const _Spin({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_Spin> createState() => _SpinState();
}

class _SpinState extends State<_Spin> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );

  void _update() {
    if (widget.active && !MediaQuery.disableAnimationsOf(context)) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.reset();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(_Spin old) {
    super.didUpdateWidget(old);
    _update();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RotationTransition(turns: _controller, child: widget.child);
}
