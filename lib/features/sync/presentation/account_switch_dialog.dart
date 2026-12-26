import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';

/// Asks whether to combine this device's library with the account now signed
/// in. Null if the dialog was removed without an answer.
Future<bool?> showAccountSwitchDialog(BuildContext context, {String? email}) =>
    showDialog<bool>(
      context: context,
      anchorPoint: foldAnchorPoint,
      barrierDismissible: false,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return PopScope(
          canPop: false,
          child: AlertDialog(
            scrollable: true,
            title: Text(l10n.accountSwitchTitle),
            content: Text(
              email == null || email.trim().isEmpty
                  ? l10n.accountSwitchMessage
                  : l10n.accountSwitchMessageWithEmail(email),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.settingsCancelAction),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.accountSwitchConfirm),
              ),
            ],
          ),
        );
      },
    );
