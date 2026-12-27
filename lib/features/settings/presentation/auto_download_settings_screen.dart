import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/podcast_download_settings.dart';
import 'package:pod_cast_app/features/downloads/presentation/podcast_download_settings_sheet.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';
import 'package:pod_cast_app/ui/components/skeleton.dart';
import 'package:podcast_core/podcast_core.dart';

/// Global default and per-podcast auto-download and keep-latest settings (#13).
class AutoDownloadSettingsScreen extends ConsumerWidget {
  const AutoDownloadSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final globalAuto = ref.watch(autoDownloadDefaultProvider);
    final globalKeep = ref.watch(keepLatestDownloadsProvider);
    final subsAsync = ref.watch(subscriptionsProvider);
    final settingsMap =
        ref.watch(podcastSettingsMapProvider).value ??
        const <String, PodcastDownloadSettings>{};
    final compact = MediaQuery.sizeOf(context).width < Breakpoints.medium;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.autoDownloadScreenTitle)),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Sizes.maxContentWidth),
            child: ListView(
              padding: EdgeInsets.only(
                top: compact ? Space.sm : Space.xl,
                bottom: Space.xxl,
              ),
              children: [
                SettingsSectionCard(
                  compact: compact,
                  children: [
                    HapticSwitchListTile(
                      secondary: const Icon(Icons.downloading_rounded),
                      title: Text(l10n.autoDownloadDefaultTitle),
                      subtitle: Text(l10n.autoDownloadDefaultSubtitle),
                      value: globalAuto,
                      onChanged: (value) {
                        unawaited(
                          ref
                              .read(autoDownloadDefaultProvider.notifier)
                              .set(value),
                        );
                      },
                    ),
                  ],
                ),
                AsyncValueView<List<Podcast>>(
                  value: subsAsync,
                  loading: const SizedBox(
                    height: 320,
                    child: LoadingSkeleton(),
                  ),
                  onRetry: () => ref.invalidate(subscriptionsProvider),
                  data: (shows) {
                    if (shows.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.only(top: Space.xl),
                        child: EmptyState(
                          icon: Icons.podcasts_rounded,
                          title: l10n.autoDownloadEmptyTitle,
                          message: l10n.autoDownloadEmptyMessage,
                        ),
                      );
                    }
                    return SettingsSectionCard(
                      title: l10n.autoDownloadPerShowSection,
                      compact: compact,
                      children: [
                        for (final show in shows)
                          _ShowRuleTile(
                            show: show,
                            podcastSettings: settingsMap[show.feedUrl],
                            globalAuto: globalAuto,
                            globalKeep: globalKeep,
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShowRuleTile extends StatelessWidget {
  const _ShowRuleTile({
    required this.show,
    required this.podcastSettings,
    required this.globalAuto,
    required this.globalKeep,
  });

  final Podcast show;
  final PodcastDownloadSettings? podcastSettings;
  final bool globalAuto;
  final KeepLatestSetting globalKeep;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final autoLabel = switch (podcastSettings?.autoDownload) {
      null => l10n.autoDownloadRuleDefault(globalAuto.toString()),
      true => l10n.autoDownloadRuleOn,
      false => l10n.autoDownloadRuleOff,
    };
    final effectiveKeep = podcastSettings?.keepLatest ?? globalKeep;
    final keepLabel = formatKeepLatestShort(l10n, effectiveKeep);

    return ListTile(
      leading: ExcludeSemantics(
        child: ArtworkImage(url: show.artworkUrl, size: Sizes.artRow),
      ),
      title: Text(show.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(l10n.autoDownloadShowSummary(autoLabel, keepLabel)),
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: context.colors.onSurfaceVariant,
      ),
      onTap: () => unawaited(showPodcastDownloadSettingsSheet(context, show)),
    );
  }
}
