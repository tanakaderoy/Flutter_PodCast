import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/library/presentation/opml_settings_section.dart';
import 'package:pod_cast_app/features/settings/presentation/about_section.dart';
import 'package:pod_cast_app/features/settings/presentation/accessibility_section.dart';
import 'package:pod_cast_app/features/settings/presentation/account_section.dart';
import 'package:pod_cast_app/features/settings/presentation/appearance_section.dart';
import 'package:pod_cast_app/features/settings/presentation/downloads_storage_section.dart';
import 'package:pod_cast_app/features/settings/presentation/notifications_section.dart';
import 'package:pod_cast_app/features/settings/presentation/playback_section.dart';

/// Categories shown in the wide list-detail Settings layout.
enum SettingsCategory {
  account,
  appearance,
  playback,
  downloads,
  notifications,
  library,
  accessibility,
  about,
}

/// Settings screen (#12) with adaptive compact list and wide list-detail
/// layouts (DESIGN_SYSTEM 11.10).
///
/// Future tickets extend this screen cleanly:
/// - #7 / #10 / #11 extend [PlaybackSection]
/// - #13 extends [DownloadsStorageSection]
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  SettingsCategory _selected = SettingsCategory.account;

  Widget _buildSection(
    SettingsCategory category, {
    required bool compact,
  }) => switch (category) {
    SettingsCategory.account => AccountSection(compact: compact),
    SettingsCategory.appearance => AppearanceSection(compact: compact),
    SettingsCategory.playback => PlaybackSection(compact: compact),
    SettingsCategory.downloads => DownloadsStorageSection(compact: compact),
    SettingsCategory.notifications => NotificationsSection(compact: compact),
    SettingsCategory.library => OpmlSettingsSection(compact: compact),
    SettingsCategory.accessibility => AccessibilitySection(compact: compact),
    SettingsCategory.about => AboutSection(compact: compact),
  };

  String _categoryLabel(AppLocalizations l10n, SettingsCategory category) =>
      switch (category) {
        SettingsCategory.account => l10n.settingsAccountTitle,
        SettingsCategory.appearance => l10n.settingsSectionAppearance,
        SettingsCategory.playback => l10n.settingsSectionPlayback,
        SettingsCategory.downloads => l10n.settingsSectionDownloads,
        SettingsCategory.notifications => l10n.settingsSectionNotifications,
        SettingsCategory.library => l10n.navLibrary,
        SettingsCategory.accessibility => l10n.settingsSectionAccessibility,
        SettingsCategory.about => l10n.settingsSectionAbout,
      };

  IconData _categoryIcon(SettingsCategory category) => switch (category) {
    SettingsCategory.account => Icons.account_circle_outlined,
    SettingsCategory.appearance => Icons.palette_outlined,
    SettingsCategory.playback => Icons.play_circle_outline_rounded,
    SettingsCategory.downloads => Icons.download_for_offline_outlined,
    SettingsCategory.notifications => Icons.notifications_outlined,
    SettingsCategory.library => Icons.library_music_outlined,
    SettingsCategory.accessibility => Icons.accessibility_new_rounded,
    SettingsCategory.about => Icons.info_outline_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.medium;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: SafeArea(
        top: false,
        child: wide ? _buildWideBody(context, l10n) : _buildCompactBody(),
      ),
    );
  }

  Widget _buildCompactBody() => ListView(
    padding: const EdgeInsets.only(bottom: Space.xxl),
    children: [
      for (final category in SettingsCategory.values)
        _buildSection(category, compact: true),
    ],
  );

  Widget _buildWideBody(BuildContext context, AppLocalizations l10n) {
    final colors = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 240,
          child: ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.md,
              vertical: Space.sm,
            ),
            children: [
              for (final category in SettingsCategory.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.xs),
                  child: Semantics(
                    selected: category == _selected,
                    child: ListTile(
                      selected: category == _selected,
                      selectedTileColor: colors.secondaryContainer,
                      selectedColor: colors.onSecondaryContainer,
                      shape: const StadiumBorder(),
                      leading: Icon(_categoryIcon(category)),
                      title: Text(_categoryLabel(l10n, category)),
                      onTap: () => setState(() => _selected = category),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: Sizes.maxContentWidth,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(Space.xl),
                child: AnimatedSwitcher(
                  duration: context.motion(Durations.short4),
                  child: KeyedSubtree(
                    key: ValueKey(_selected),
                    child: _buildSection(_selected, compact: false),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
