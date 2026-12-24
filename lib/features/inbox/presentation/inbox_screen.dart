import 'package:material_ui/material_ui.dart';

import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';

/// New episodes from subscriptions (#9). Placeholder in the foundation.
class InboxScreen extends StatelessWidget {
  const InboxScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return TopLevelScaffold(
      branch: 2,
      title: 'Inbox',
      body: (context, controller) => const EmptyState(
        icon: Icons.inbox_rounded,
        title: "You're all caught up",
        message: 'New episodes from shows you follow will land here.',
      ),
    );
  }
}
