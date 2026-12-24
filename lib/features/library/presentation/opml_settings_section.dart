import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/library/presentation/opml_actions.dart';
import 'package:pod_cast_app/features/settings/presentation/settings_section_card.dart';

/// Settings tiles for importing and exporting podcast subscriptions as OPML.
class OpmlSettingsSection extends ConsumerWidget {
  const OpmlSettingsSection({super.key, this.compact = true});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SettingsSectionCard(
      title: l10n.navLibrary,
      compact: compact,
      children: [
        ListTile(
          minTileHeight: Sizes.minTouch,
          leading: const Icon(Icons.file_upload_outlined),
          title: Text(l10n.opmlImportTitle),
          subtitle: Text(l10n.opmlImportSubtitle),
          onTap: () => unawaited(importOpmlWithUi(context, ref)),
        ),
        ListTile(
          minTileHeight: Sizes.minTouch,
          leading: const Icon(Icons.file_download_outlined),
          title: Text(l10n.opmlExportTitle),
          subtitle: Text(l10n.opmlExportSubtitle),
          onTap: () => unawaited(exportOpmlWithUi(context, ref)),
        ),
      ],
    );
  }
}
