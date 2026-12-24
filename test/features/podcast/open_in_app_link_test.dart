import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/app_theme.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_actions.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  final uri = Uri.parse('https://sponsor.example/x');

  Future<BuildContext> pump(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    return captured;
  }

  testWidgets('opens in the in-app browser first', (tester) async {
    final context = await pump(tester);
    final modes = <LaunchMode>[];
    await openInAppLink(
      context,
      uri,
      launch: (url, {mode = LaunchMode.platformDefault}) async {
        modes.add(mode);
        return true;
      },
    );
    expect(modes, [LaunchMode.inAppBrowserView]);
    await tester.pump();
    expect(find.text("Couldn't open that link."), findsNothing);
  });

  testWidgets('falls back to the external browser', (tester) async {
    final context = await pump(tester);
    final modes = <LaunchMode>[];
    await openInAppLink(
      context,
      uri,
      launch: (url, {mode = LaunchMode.platformDefault}) async {
        modes.add(mode);
        return mode == LaunchMode.externalApplication;
      },
    );
    expect(modes, [
      LaunchMode.inAppBrowserView,
      LaunchMode.externalApplication,
    ]);
    await tester.pump();
    expect(find.text("Couldn't open that link."), findsNothing);
  });

  testWidgets('shows the failure snackbar when nothing can open it', (
    tester,
  ) async {
    final context = await pump(tester);
    await openInAppLink(
      context,
      uri,
      launch: (url, {mode = LaunchMode.platformDefault}) async =>
          throw Exception('no handler'),
    );
    await tester.pump();
    expect(find.text("Couldn't open that link."), findsOneWidget);
  });
}
