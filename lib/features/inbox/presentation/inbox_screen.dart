import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';

/// New episodes from subscriptions (#9). Placeholder in the foundation.
class InboxScreen extends StatelessWidget {
  const InboxScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return TopLevelScaffold(
      branch: 2,
      title: context.l10n.inboxTitle,
      body: (context, controller) => EmptyState(
        icon: Icons.inbox_rounded,
        title: context.l10n.inboxEmptyTitle,
        message: context.l10n.inboxEmptyMessage,
      ),
    );
  }
}
