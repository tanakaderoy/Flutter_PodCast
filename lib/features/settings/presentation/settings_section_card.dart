import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// Shared grouped section container matching DESIGN_SYSTEM 11.10:
/// a `titleSmall` primary header over a `surfaceContainerLow` rounded card
/// with 2dp surface gaps between rows.
class SettingsSectionCard extends StatelessWidget {
  const SettingsSectionCard({
    super.key,
    required this.children,
    this.title,
    this.compact = true,
  });

  final String? title;
  final List<Widget> children;

  /// When `true` (compact layouts < 600dp), keeps horizontal inset inside the
  /// card + screen edge equal to [Space.lg] (4dp outer + 12dp inner) so rows
  /// and full-width controls align at 16dp.
  final bool compact;

  /// Horizontal inset applied inside the card for compact or wide layouts.
  static double innerHorizontalPadding({required bool compact}) =>
      compact ? Space.md : Space.lg;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final horizontal = innerHorizontalPadding(compact: compact);
    final headerPadding = compact
        ? const EdgeInsets.fromLTRB(Space.lg, Space.xl, Space.lg, Space.sm)
        : const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.sm);

    final spaced = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        spaced.add(
          Divider(
            height: Space.xxs,
            thickness: Space.xxs,
            color: colors.surface,
          ),
        );
      }
      spaced.add(children[i]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title case final sectionTitle?)
          Padding(
            padding: headerPadding,
            child: Semantics(
              header: true,
              child: Text(
                sectionTitle,
                style: context.text.titleSmall?.copyWith(color: colors.primary),
              ),
            ),
          ),
        Card(
          margin: EdgeInsets.symmetric(horizontal: compact ? Space.xs : 0),
          color: colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.lg),
          ),
          child: ListTileTheme.merge(
            contentPadding: EdgeInsets.symmetric(horizontal: horizontal),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: spaced,
            ),
          ),
        ),
      ],
    );
  }
}
