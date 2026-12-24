import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// One request to open or close the player panel. [serial] makes repeated
/// requests distinct; [at] lets the panel ignore stale ones.
typedef PlayerPanelRequest = ({bool expanded, int serial, DateTime at});

/// Requests to expand or collapse the player panel from outside the shell
/// (play buttons with `openPlayer`, the `/player` deep link).
final playerPanelProvider =
    NotifierProvider<PlayerPanelRequests, PlayerPanelRequest>(
      PlayerPanelRequests.new,
    );

class PlayerPanelRequests extends Notifier<PlayerPanelRequest> {
  @override
  PlayerPanelRequest build() => (expanded: false, serial: 0, at: DateTime(0));

  /// Opens Now Playing (as soon as an episode is loaded).
  void expand() =>
      state = (expanded: true, serial: state.serial + 1, at: DateTime.now());

  /// Collapses Now Playing into the mini-player.
  void collapse() =>
      state = (expanded: false, serial: state.serial + 1, at: DateTime.now());
}

/// What the panel's children (mini-player, Now Playing) can do with it.
abstract interface class PlayerPanelHandle {
  void expand();
  void collapse();

  /// Moves the panel with a vertical drag of [dy] logical pixels (negative
  /// is up, toward expanded).
  void dragBy(double dy);

  /// Ends a drag with a vertical [velocity] in logical pixels per second.
  void dragEnd(double velocity);

  /// Aborts a drag and returns to the state it started from.
  void dragCancel();
}

/// Exposes the player panel to its children.
class PlayerPanelScope extends InheritedWidget {
  const PlayerPanelScope({
    super.key,
    required this.handle,
    required this.expanded,
    required this.coversPages,
    required super.child,
  });

  final PlayerPanelHandle handle;

  /// Fully expanded and at rest.
  final bool expanded;

  /// The pages under the panel must not take back: the panel is open or
  /// opening, or another page is on top of the shell.
  final bool coversPages;

  static PlayerPanelScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerPanelScope>();

  @override
  bool updateShouldNotify(PlayerPanelScope old) =>
      expanded != old.expanded ||
      coversPages != old.coversPages ||
      handle != old.handle;
}
