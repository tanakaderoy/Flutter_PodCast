import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/settings/data/settings_providers.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';
import 'package:pod_cast_app/ui/components/brand_mark.dart';
import 'package:podcast_core/podcast_core.dart';

/// Public source repository link shown in Settings > About.
const kSourceRepoUrl = 'https://github.com/tanakaderoy/Flutter_PodCast';

/// App version, open-source licenses, and source repository link.
class AboutSection extends ConsumerWidget {
  const AboutSection({super.key, this.compact = true});

  final bool compact;

  Future<void> _openSourceRepo(BuildContext context, WidgetRef ref) async {
    final uri = SafeUrl.parseHttps(kSourceRepoUrl);
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);
    final l10n = context.l10n;
    var opened = false;
    if (uri != null) {
      try {
        opened = await ref.read(openUrlProvider)(uri);
      } on Object {
        opened = false;
      }
    }
    if (!opened) {
      showAppSnackBar(
        messenger,
        l10n.linkOpenFailed,
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final version = ref.watch(appVersionProvider).value;

    return SettingsSectionCard(
      title: l10n.settingsSectionAbout,
      compact: compact,
      children: [
        ListTile(
          leading: const TanakaCastMark.badge(size: 44),
          title: Text(l10n.appTitle),
          subtitle: Text(l10n.aboutTagline),
        ),
        ListTile(
          leading: const Icon(Icons.info_outline_rounded),
          title: Text(l10n.settingsVersionTitle),
          subtitle: Text(
            version ?? l10n.commonLoading,
            style: const TextStyle(fontFeatures: tabular),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: Text(l10n.settingsLicensesTitle),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => showLicensePage(
            context: context,
            applicationName: l10n.appTitle,
            applicationVersion: version,
            applicationIcon: const Padding(
              padding: EdgeInsets.all(Space.md),
              child: TanakaCastMark.badge(size: 56),
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.code_rounded),
          title: Text(l10n.settingsSourceRepoTitle),
          subtitle: Text(l10n.settingsSourceRepoSubtitle),
          trailing: const Icon(Icons.open_in_new_rounded),
          onTap: () => unawaited(_openSourceRepo(context, ref)),
        ),
      ],
    );
  }
}
