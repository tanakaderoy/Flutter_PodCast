import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/network/connectivity_provider.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';

/// MaterialBanner-style strip shown under the app bar while offline
/// (DESIGN_SYSTEM 8.12).
class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({super.key, this.showDownloadsAction = true});

  final bool showDownloadsAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(isOfflineProvider);
    if (!offline) return const SizedBox.shrink();
    final l10n = context.l10n;
    final colors = context.colors;
    final largeText = MediaQuery.textScalerOf(context).scale(1.0) > 1.3;

    void openDownloads() {
      ref.read(libraryTabProvider.notifier).select(LibraryTab.downloads);
      context.go(Routes.library);
    }

    return Semantics(
      container: true,
      child: Material(
        color: colors.surfaceContainerHighest,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stackAction =
                showDownloadsAction &&
                (constraints.maxWidth < 360 || largeText);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.lg,
                    Space.xs,
                    Space.sm,
                    Space.xs,
                  ),
                  child: Row(
                    crossAxisAlignment: stackAction
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(
                          top: stackAction ? Space.xs : 0,
                        ),
                        child: Icon(
                          Icons.cloud_off_rounded,
                          size: 20,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l10n.offlineBannerMessage,
                              style: context.text.bodyMedium,
                            ),
                            if (stackAction)
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: TextButton(
                                  onPressed: openDownloads,
                                  child: Text(l10n.downloadsTitle),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (showDownloadsAction && !stackAction)
                        TextButton(
                          onPressed: openDownloads,
                          child: Text(l10n.downloadsTitle),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
              ],
            );
          },
        ),
      ),
    );
  }
}
