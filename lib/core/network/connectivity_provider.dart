import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:podcast_core/podcast_core.dart';

/// Tracks whether recent network requests failed with [NetworkFailure]
/// (DESIGN_SYSTEM 8.12).
final isOfflineProvider = NotifierProvider<OfflineStatusNotifier, bool>(
  OfflineStatusNotifier.new,
);

class OfflineStatusNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void markOffline() {
    if (!state) state = true;
  }

  void markOnline() {
    if (state) state = false;
  }

  void reportFailure(Object? error) {
    if (error is NetworkFailure) markOffline();
  }

  void reportResult(Result<Object?> result) {
    switch (result) {
      case Ok():
        markOnline();
      case Err(:final failure):
        reportFailure(failure);
    }
  }
}
