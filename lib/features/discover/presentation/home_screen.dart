import 'package:material_ui/material_ui.dart';

import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';

/// Discover home (#2): featured carousel and top charts.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return TopLevelScaffold(
      branch: 0,
      title: 'Home',
      body: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.all(Space.lg),
        children: const [Text('Top podcasts are on their way.')],
      ),
    );
  }
}
