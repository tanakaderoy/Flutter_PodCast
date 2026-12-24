import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';

/// Followed shows (#4).
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return TopLevelScaffold(
      branch: 3,
      title: 'Library',
      body: (context, controller) => EmptyState(
        icon: Icons.library_music_rounded,
        title: 'No shows yet',
        message: 'Follow a podcast and it will show up here.',
        actionLabel: 'Discover podcasts',
        onAction: () => context.go(Routes.home),
      ),
    );
  }
}
