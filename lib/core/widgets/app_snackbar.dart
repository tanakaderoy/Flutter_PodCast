import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';

/// Supplies bottom clearance (e.g. for the persistent mini-player inside
/// `AppShell`) so floating snackbars render above it without nesting a second
/// [ScaffoldMessenger].
class AppSnackBarScope extends InheritedWidget {
  const AppSnackBarScope({
    super.key,
    required this.bottomOffset,
    required super.child,
  });

  final double bottomOffset;

  /// Reads the current bottom offset without registering a build dependency.
  static double readBottomOffset(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppSnackBarScope>()?.bottomOffset ??
      0;

  @override
  bool updateShouldNotify(AppSnackBarScope old) =>
      bottomOffset != old.bottomOffset;
}

/// Builds a floating snackbar that remains visible until dismissed when
/// accessible navigation (TalkBack/VoiceOver) is active (DESIGN_SYSTEM 8.11).
SnackBar buildAppSnackBar(
  String message, {
  required bool accessible,
  double bottomOffset = 0,
  SnackBarAction? action,
  VoidCallback? onVisible,
  bool? persist,
  double leftInset = 0,
}) => SnackBar(
  onVisible: onVisible,
  // Null keeps the framework default: snackbars with an action stay.
  persist: persist,
  content: Text(message),
  action: action,
  behavior: SnackBarBehavior.floating,
  margin: bottomOffset > 0 || leftInset > 0
      ? EdgeInsets.fromLTRB(
          Space.lg + leftInset,
          0,
          Space.lg,
          Space.sm + bottomOffset,
        )
      : null,
  showCloseIcon: accessible,
  duration: accessible
      ? const Duration(days: 1)
      : (action != null
            ? const Duration(seconds: 6)
            : const Duration(seconds: 4)),
);

/// Shows an accessible floating snackbar on [messenger].
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showAppSnackBar(
  ScaffoldMessengerState messenger,
  String message, {
  required bool accessible,
  double bottomOffset = 0,
  SnackBarAction? action,
  VoidCallback? onVisible,
  bool? persist,
}) {
  // Beside a hinge it shows in the right pane, clear of the player.
  final window = WindowLayout.of(messenger.context);
  return messenger.showSnackBar(
    buildAppSnackBar(
      message,
      accessible: accessible,
      bottomOffset: window.isBook ? 0 : bottomOffset,
      leftInset: window.isBook ? window.fold.bounds!.right : 0,
      action: action,
      onVisible: onVisible,
      persist: persist,
    ),
  );
}
