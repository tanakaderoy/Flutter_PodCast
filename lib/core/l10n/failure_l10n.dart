import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:podcast_core/podcast_core.dart';

/// User-facing text for an expected [Failure]. `podcast_core` stays free of
/// UI strings; this is the single place that maps failures to l10n keys.
String failureMessage(AppLocalizations l10n, Failure failure) =>
    switch (failure) {
      NetworkFailure() => l10n.failureNetwork,
      HttpStatusFailure(:final statusCode) => l10n.failureHttpStatus(
        statusCode,
      ),
      ParseFailure() => l10n.failureParse,
      ResponseTooLargeFailure() => l10n.failureTooLarge,
      NotFoundFailure(what: 'Podcast') => l10n.failureNotFoundPodcast,
      NotFoundFailure() => l10n.failureNotFound,
      CanceledFailure() => l10n.failureCanceled,
      UnexpectedFailure() => l10n.errorGenericMessage,
    };
