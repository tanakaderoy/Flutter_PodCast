import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  Future<(FakeEpisodeNotifier, InMemoryKeyValueStore)> open(
    WidgetTester tester, {
    bool granted = true,
  }) async {
    final notifier = FakeEpisodeNotifier()..granted = granted;
    final store = InMemoryKeyValueStore(onboardingDone: true);
    await pumpApp(
      tester,
      initialLocation: '/settings',
      notifier: notifier,
      store: store,
    );
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('New episodes'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await settle(tester);
    return (notifier, store);
  }

  testWidgets('off by default; turning on asks for permission', (tester) async {
    final (notifier, store) = await open(tester);
    expect(notifier.permissionRequests, 0);
    expect(store.values['new_episode_notifications'], isNull);

    await tester.tap(find.text('New episodes'));
    await settle(tester);
    expect(notifier.permissionRequests, 1);
    expect(store.values['new_episode_notifications'], isTrue);

    await tester.tap(find.text('New episodes'));
    await settle(tester);
    expect(notifier.permissionRequests, 1);
    expect(store.values['new_episode_notifications'], isFalse);
  });

  testWidgets('stays off when permission is refused', (tester) async {
    final (_, store) = await open(tester, granted: false);

    await tester.tap(find.text('New episodes'));
    await settle(tester);

    expect(store.values['new_episode_notifications'], isNull);
    expect(find.textContaining('Notifications are turned off'), findsOneWidget);
  });

  testWidgets('shows off once the system permission is taken away', (
    tester,
  ) async {
    final (notifier, _) = await open(tester);
    await tester.tap(find.text('New episodes'));
    await settle(tester);
    bool on() => tester
        .widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, 'New episodes'),
        )
        .value;
    expect(on(), isTrue);

    notifier.permitted = false;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(tester);
    expect(on(), isFalse);
  });
}
