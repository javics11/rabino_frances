enum GamePhase {
  dealerSelection,
  playing,
  matchFinished,
  awaitingRejoinDecision,
  readyForNextMatch,
  gameFinished,
}

class MatchResult {
  final int matchNumber;
  final int? dealerIndex;
  final int? startingPlayerIndex;
  final int closingPlayerIndex;
  final Map<int, int> penaltyPoints;
  final Map<int, int> accumulatedPoints;

  MatchResult({
    required this.matchNumber,
    required this.dealerIndex,
    required this.startingPlayerIndex,
    required this.closingPlayerIndex,
    required Map<int, int> penaltyPoints,
    required Map<int, int> accumulatedPoints,
  })  : penaltyPoints = Map.unmodifiable(penaltyPoints),
        accumulatedPoints = Map.unmodifiable(accumulatedPoints);
}

class RejoiningEvent {
  final int eventId;
  final int playerIndex;
  final int matchNumber;
  final int closingPlayerIndex;
  final int adjustedScore;

  const RejoiningEvent({
    required this.eventId,
    required this.playerIndex,
    required this.matchNumber,
    required this.closingPlayerIndex,
    required this.adjustedScore,
  });
}
