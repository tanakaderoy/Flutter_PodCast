import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';

/// The new-episode notification switch (#9). Off until the user turns it on,
/// which is also when permission is asked.
class NotificationsSection extends ConsumerStatefulWidget {
  const NotificationsSection({super.key, this.compact = true});

  final bool compact;

  @override
  ConsumerState<NotificationsSection> createState() =>
      _NotificationsSectionState();
}

class _NotificationsSectionState extends ConsumerState<NotificationsSection> {
  bool _busy = false;

  /// Null until the system has been asked.
  bool? _permitted;

  /// The permission can be taken away in the system settings.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () => unawaited(_checkPermission()),
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
    unawaited(_checkPermission());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _checkPermission() async {
    try {
      final permitted = await ref.read(episodeNotifierProvider).hasPermission();
      if (mounted) setState(() => _permitted = permitted);
    } on Object catch (e) {
      Logger('NotificationsSection').warning('Permission check failed', e);
    }
  }

  Future<void> _set(bool value) async {
    if (_busy) return;
    final prefs = ref.read(appPreferencesProvider);
    final notifier = ref.read(episodeNotifierProvider);
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);
    final denied = context.l10n.settingsNotificationsDenied;
    unawaited(AppHaptics.selectionClick());
    setState(() => _busy = true);
    var allowed = true;
    if (value) {
      try {
        allowed = await notifier.requestPermission();
      } on Object catch (e) {
        Logger('NotificationsSection').warning('Permission request failed', e);
        allowed = false;
      }
    }
    if (allowed) {
      await prefs.setNewEpisodeNotifications(value);
      if (value) _permitted = true;
    } else {
      showAppSnackBar(
        messenger,
        denied,
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final prefs = ref.watch(appPreferencesProvider);
    return SettingsSectionCard(
      title: l10n.settingsSectionNotifications,
      compact: widget.compact,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.notifications_outlined),
          title: Text(l10n.settingsNewEpisodesTitle),
          subtitle: Text(l10n.settingsNewEpisodesSubtitle),
          value: prefs.newEpisodeNotifications && (_permitted ?? true),
          onChanged: _busy ? null : (value) => unawaited(_set(value)),
        ),
      ],
    );
  }
}
