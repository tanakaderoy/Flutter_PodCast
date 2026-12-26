import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/layout/panes.dart';
import 'package:pod_cast_app/features/player/presentation/player_panel_controller.dart';

/// Opens the podcast or episode at [location] from a list. Beside the list it
/// takes the place of what was open there, so back always returns to the list
/// alone; otherwise it is pushed like any page.
void openDetail(BuildContext context, String location, {Object? extra}) {
  if (!PaneScope.inListPane(context)) {
    context.push(location, extra: extra);
    return;
  }
  // The player may be open over the detail pane.
  PlayerPanelScope.maybeOf(context)?.handle.collapse();
  // The list stays under the detail with the location's parameters: keep the
  // search it shows.
  final query = GoRouterState.of(context).uri.queryParameters['q'];
  final uri = Uri.parse(location);
  context.go(
    query == null
        ? location
        : uri
              .replace(queryParameters: {...uri.queryParameters, 'q': query})
              .toString(),
    extra: extra,
  );
}
