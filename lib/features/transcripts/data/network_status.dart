import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether background fetches may use the current connection.
abstract interface class NetworkStatus {
  /// On Wi-Fi or a wired network.
  Future<bool> isUnmetered();

  /// Fires when the connection changes.
  Stream<void> get changes;
}

final class ConnectivityNetworkStatus implements NetworkStatus {
  static bool _unmetered(List<ConnectivityResult> results) =>
      results.contains(ConnectivityResult.wifi) ||
      results.contains(ConnectivityResult.ethernet);

  @override
  Future<bool> isUnmetered() async =>
      _unmetered(await Connectivity().checkConnectivity());

  @override
  Stream<void> get changes => Connectivity().onConnectivityChanged;
}

final networkStatusProvider = Provider<NetworkStatus>(
  (ref) => ConnectivityNetworkStatus(),
);
