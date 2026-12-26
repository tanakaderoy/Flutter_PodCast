import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/panes.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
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
  bool? _wide;

  /// Set by picking a category: the single list opens on it after folding.
  bool _picked = false;
  final _sections = {
    for (final category in SettingsCategory.values) category: GlobalKey(),
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wide = WindowLayout.of(context).size.width >= Breakpoints.medium;
    if ((_wide ?? false) && !wide && _picked) {
      _picked = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final section = _sections[_selected]!.currentContext;
        if (section != null) unawaited(Scrollable.ensureVisible(section));
      });
    }
    _wide = wide;
  }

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
    final window = WindowLayout.of(context);
    final wide = window.size.width >= Breakpoints.medium;
    if (window.isBook) {
      final fold = window.fold.bounds!;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _pane(
            context,
            Rect.fromLTWH(0, 0, fold.left, window.size.height),
            Scaffold(
              appBar: AppBar(title: Text(l10n.settingsTitle)),
              body: SafeArea(top: false, child: _categories(context, l10n)),
            ),
          ),
          SizedBox(width: fold.width),
          _pane(
            context,
            Rect.fromLTRB(fold.right, 0, window.size.width, window.size.height),
            Scaffold(body: SafeArea(child: _detail(context))),
          ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: SafeArea(
        top: false,
        child: wide ? _buildWideBody(context, l10n) : _buildCompactBody(),
      ),
    );
  }

  /// One side of the hinge.
  Widget _pane(BuildContext context, Rect rect, Widget child) => SizedBox(
    width: rect.width,
    child: MediaQuery(
      data: paneMediaQuery(
        MediaQuery.of(context),
        MediaQuery.sizeOf(context),
        rect,
      ),
      child: child,
    ),
  );

  // Not lazy, so folding can scroll to any section.
  Widget _buildCompactBody() => SingleChildScrollView(
    key: const PageStorageKey('settings'),
    padding: const EdgeInsets.only(bottom: Space.xxl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final category in SettingsCategory.values)
          KeyedSubtree(
            key: _sections[category],
            child: _buildSection(category, compact: true),
          ),
      ],
    ),
  );

  Widget _buildWideBody(BuildContext context, AppLocalizations l10n) {
    // The divider moves onto the crease of an open foldable.
    final crease = WindowLayout.of(context).creaseForDivider;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: crease == null
              ? 240
              : crease.left - MediaQuery.paddingOf(context).left,
          child: _categories(context, l10n),
        ),
        const VerticalDivider(width: 1),
        Expanded(child: _detail(context)),
      ],
    );
  }

  Widget _categories(BuildContext context, AppLocalizations l10n) {
    final colors = context.colors;
    return ListView(
      key: const PageStorageKey('settings-categories'),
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
                onTap: () => setState(() {
                  _selected = category;
                  _picked = true;
                }),
              ),
            ),
          ),
      ],
    );
  }

  Widget _detail(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Sizes.maxContentWidth),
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
  );
}
