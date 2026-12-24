/// An episode that is part-way through, as shown on a Home resume card. A
/// record, so lists of them compare by value.
typedef InProgressEpisode = ({
  String episodeId,
  String title,
  String showTitle,
  String? artworkUrl,
  Duration position,
  Duration? duration,
});

/// Episodes with a saved position that are not marked played.
abstract interface class ContinueListeningRepository {
  /// Most recently listened first, at most [limit].
  ///
  /// [loadedEpisodeId], the episode in the player, stays in the list however
  /// far back it is rewound, unless it is marked played.
  Stream<List<InProgressEpisode>> watchInProgress({
    int limit = 10,
    String? loadedEpisodeId,
  });
}
