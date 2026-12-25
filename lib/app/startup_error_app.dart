import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';

/// Shown in place of the app while its storage cannot be opened.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Builder(
      builder: (context) => Scaffold(
        body: SafeArea(
          child: EmptyState(
            icon: Icons.error_outline_rounded,
            title: context.l10n.startupFailedTitle,
            message: context.l10n.startupFailedMessage,
            actionLabel: context.l10n.commonRetry,
            isError: true,
            onAction: onRetry,
          ),
        ),
      ),
    ),
  );
}
