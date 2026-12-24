import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';

/// User-facing explanation of why a download failed.
String downloadErrorMessage(AppLocalizations l10n, DownloadErrorKind? kind) =>
    switch (kind) {
      DownloadErrorKind.network => l10n.downloadErrorNetwork,
      DownloadErrorKind.storage => l10n.downloadErrorStorage,
      DownloadErrorKind.http => l10n.downloadErrorHttp,
      DownloadErrorKind.unknown || null => l10n.downloadErrorUnknown,
    };
