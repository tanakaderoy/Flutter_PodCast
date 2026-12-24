import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';

/// Captures what a queue snackbar needs before an await or a closing sheet.
/// Returns a function that shows [message], with Undo when [onUndo] is given.
void Function(String message, {Future<void> Function()? onUndo}) queueSnackbar(
  BuildContext context,
) {
  final messenger = ScaffoldMessenger.of(context);
  final accessible = MediaQuery.accessibleNavigationOf(context);
  final bottomOffset = AppSnackBarScope.readBottomOffset(context);
  final undoLabel = context.l10n.queueUndo;
  return (message, {onUndo}) {
    messenger.hideCurrentSnackBar();
    showAppSnackBar(
      messenger,
      message,
      accessible: accessible,
      bottomOffset: bottomOffset,
      persist: accessible,
      action: onUndo == null
          ? null
          : SnackBarAction(
              label: undoLabel,
              onPressed: () => unawaited(onUndo()),
            ),
    );
  };
}
