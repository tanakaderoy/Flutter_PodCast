import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the system share sheet; faked in tests.
abstract interface class ShareService {
  Future<void> share(String text, {String? subject});
}

final class SystemShareService implements ShareService {
  const SystemShareService();

  @override
  Future<void> share(String text, {String? subject}) async {
    await SharePlus.instance.share(ShareParams(text: text, subject: subject));
  }
}

final shareServiceProvider = Provider<ShareService>(
  (ref) => const SystemShareService(),
);
