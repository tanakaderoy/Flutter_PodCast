import 'package:material_ui/material_ui.dart';

import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';

/// Podcast search (#2).
class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  Widget build(BuildContext context) {
    return TopLevelScaffold(
      branch: 1,
      title: 'Search',
      body: (context, controller) => const EmptyState(
        icon: Icons.search_rounded,
        title: 'Find a podcast',
        message: 'Search by show name or topic.',
      ),
    );
  }
}
