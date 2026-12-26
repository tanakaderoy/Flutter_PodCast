import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/failure_l10n.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/library/data/opml_providers.dart';
import 'package:pod_cast_app/features/library/domain/opml_service.dart';
import 'package:podcast_core/podcast_core.dart';

/// Default file name used when sharing exported subscriptions.
const String kOpmlExportFileName = 'podcasts.opml';

/// Picks an OPML file, imports subscriptions with a progress dialog, and shows
/// a summary dialog. Canceling the file picker is silent.
///
/// The added feeds are fetched in the background; if any cannot be loaded, a
/// snackbar says so once the summary is closed.
Future<void> importOpmlWithUi(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final accessible = MediaQuery.accessibleNavigationOf(context);
  final bottomOffset = AppSnackBarScope.readBottomOffset(context);
  final l10n = context.l10n;
  final navigator = Navigator.of(context, rootNavigator: true);
  final gateway = ref.read(opmlFileGatewayProvider);
  final service = ref.read(opmlServiceProvider);
  final refresher = ref.read(importedFeedRefresherProvider);

  final pickResult = await gateway.pickOpmlContent();
  if (pickResult == null) return;

  final String xml;
  switch (pickResult) {
    case Err(:final failure):
      showAppSnackBar(
        messenger,
        _opmlFailureMessage(l10n, failure),
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
      return;
    case Ok(:final value):
      xml = value;
  }

  // The tile that started this may be gone by now (a resize across 600dp
  // rebuilds Settings), so dialogs go on the navigator.
  if (!navigator.mounted) return;

  final progress = ValueNotifier<OpmlImportProgress?>(null);
  final dialogRoute = DialogRoute<void>(
    context: navigator.context,
    anchorPoint: foldAnchorPoint,
    barrierDismissible: false,
    builder: (dialogContext) => _OpmlProgressDialog(progress: progress),
  );
  unawaited(navigator.push(dialogRoute));
  // push() completes as soon as the route is popped, while the dialog is still
  // animating out; `completed` waits for the animation, so dispose then.
  unawaited(dialogRoute.completed.whenComplete(progress.dispose));

  Result<OpmlImportSummary>? importResult;
  Future<int>? refreshFailures;
  try {
    importResult = await service.importOpml(
      xml,
      onProgress: (p) {
        if (dialogRoute.isActive) progress.value = p;
      },
      onAdded: (feedUrls) => refreshFailures = refresher.refresh(feedUrls),
    );
  } finally {
    if (navigator.mounted && dialogRoute.isActive) {
      if (dialogRoute.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(dialogRoute);
      }
    }
  }

  switch (importResult) {
    case Err(:final failure):
      showAppSnackBar(
        messenger,
        _opmlFailureMessage(l10n, failure),
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
    case Ok(:final value):
      if (navigator.mounted) {
        await showDialog<void>(
          context: navigator.context,
          anchorPoint: foldAnchorPoint,
          builder: (dialogContext) => _OpmlImportSummaryDialog(summary: value),
        );
      }
  }

  final failures = await refreshFailures ?? 0;
  if (failures > 0 && messenger.mounted) {
    showAppSnackBar(
      messenger,
      l10n.opmlImportRefreshFailed(failures),
      accessible: accessible,
      bottomOffset: bottomOffset,
    );
  }
}

/// Exports current subscriptions as an OPML 2.0 file and opens the share sheet.
Future<void> exportOpmlWithUi(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final accessible = MediaQuery.accessibleNavigationOf(context);
  final bottomOffset = AppSnackBarScope.readBottomOffset(context);
  final l10n = context.l10n;
  final library = ref.read(libraryRepositoryProvider);
  final service = ref.read(opmlServiceProvider);
  final gateway = ref.read(opmlFileGatewayProvider);

  final subsResult = await guardAsync(() => library.watchSubscriptions().first);
  switch (subsResult) {
    case Err(:final failure):
      showAppSnackBar(
        messenger,
        _opmlFailureMessage(l10n, failure),
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
      return;
    case Ok(:final value) when value.isEmpty:
      showAppSnackBar(
        messenger,
        l10n.opmlExportEmpty,
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
      return;
    case Ok():
      break;
  }

  final exportResult = await service.exportOpml();
  final String xml;
  switch (exportResult) {
    case Err(:final failure):
      showAppSnackBar(
        messenger,
        _opmlFailureMessage(l10n, failure),
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
      return;
    case Ok(:final value):
      xml = value;
  }

  final shareResult = await gateway.shareOpmlFile(
    xml,
    fileName: kOpmlExportFileName,
    subject: l10n.opmlExportSubject,
  );
  if (shareResult case Err(:final failure)) {
    showAppSnackBar(
      messenger,
      _opmlFailureMessage(l10n, failure),
      accessible: accessible,
      bottomOffset: bottomOffset,
    );
  }
}

String _opmlFailureMessage(AppLocalizations l10n, Failure failure) =>
    switch (failure) {
      ParseFailure() => l10n.opmlInvalidFile,
      ResponseTooLargeFailure() => l10n.opmlFileTooLarge,
      _ => failureMessage(l10n, failure),
    };

class _OpmlProgressDialog extends StatelessWidget {
  const _OpmlProgressDialog({required this.progress});

  final ValueNotifier<OpmlImportProgress?> progress;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Semantics(header: true, child: Text(l10n.opmlImportingTitle)),
        content: ValueListenableBuilder<OpmlImportProgress?>(
          valueListenable: progress,
          builder: (context, value, _) {
            final double? indicatorValue = switch (value) {
              null => null,
              OpmlImportProgress(total: 0) => 1,
              OpmlImportProgress(:final processed, :final total) =>
                processed / total,
            };
            final label = switch (value) {
              null => l10n.opmlImportingMessage,
              OpmlImportProgress(:final processed, :final total) =>
                l10n.opmlImportProgress(processed, total),
            };
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LinearProgressIndicator(
                  value: indicatorValue,
                  semanticsLabel: l10n.opmlImportingTitle,
                ),
                const SizedBox(height: Space.md),
                Text(label, style: context.text.bodyMedium),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _OpmlImportSummaryDialog extends StatefulWidget {
  const _OpmlImportSummaryDialog({required this.summary});

  final OpmlImportSummary summary;

  @override
  State<_OpmlImportSummaryDialog> createState() =>
      _OpmlImportSummaryDialogState();
}

class _OpmlImportSummaryDialogState extends State<_OpmlImportSummaryDialog> {
  bool _showFailed = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final summary = widget.summary;
    final emptyFile =
        summary.added == 0 &&
        summary.alreadySubscribed == 0 &&
        summary.failed.isEmpty &&
        !summary.truncated;

    return AlertDialog(
      title: Semantics(header: true, child: Text(l10n.opmlImportCompleteTitle)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (emptyFile)
              Text(l10n.opmlImportNoFeeds, style: context.text.bodyMedium)
            else ...[
              Text(
                l10n.opmlImportAddedCount(summary.added),
                style: context.text.bodyLarge,
              ),
              if (summary.alreadySubscribed > 0) ...[
                const SizedBox(height: Space.xs),
                Text(
                  l10n.opmlImportAlreadySubscribedCount(
                    summary.alreadySubscribed,
                  ),
                  style: context.text.bodyMedium?.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (summary.truncated) ...[
                const SizedBox(height: Space.xs),
                Text(
                  l10n.opmlImportTruncated,
                  style: context.text.bodyMedium?.copyWith(
                    color: context.colors.error,
                  ),
                ),
              ],
              if (summary.failed.isNotEmpty) ...[
                const SizedBox(height: Space.xs),
                Text(
                  l10n.opmlImportFailedCount(summary.failed.length),
                  style: context.text.bodyMedium?.copyWith(
                    color: context.colors.error,
                  ),
                ),
                const SizedBox(height: Space.sm),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, Sizes.minTouch),
                    padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                  ),
                  onPressed: () => setState(() => _showFailed = !_showFailed),
                  icon: Icon(
                    _showFailed
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                  ),
                  label: Text(
                    _showFailed
                        ? l10n.opmlImportHideFailed
                        : l10n.opmlImportViewFailed,
                  ),
                ),
                if (_showFailed) ...[
                  const SizedBox(height: Space.xs),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final failure in summary.failed)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: Space.xs,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    failure.label,
                                    style: context.text.bodyMedium,
                                  ),
                                  if (failure.label != failure.url)
                                    Text(
                                      failure.url,
                                      style: context.text.bodySmall?.copyWith(
                                        color: context.colors.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(Sizes.minTouch, Sizes.minTouch),
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.opmlDone),
        ),
      ],
    );
  }
}
