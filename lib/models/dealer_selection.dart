import 'card.dart';

class DealerSelectionDraw {
  final int playerIndex;
  final int roundNumber;
  final CardModel card;

  const DealerSelectionDraw({
    required this.playerIndex,
    required this.roundNumber,
    required this.card,
  });
}

class DealerSelectionState {
  final List<CardModel> remainingCards;
  List<int> eligiblePlayerIndices;
  final Map<int, CardModel> currentRoundDraws;
  final List<DealerSelectionDraw> draws;
  int roundNumber;
  bool completed;

  DealerSelectionState({
    required List<CardModel> remainingCards,
    required List<int> eligiblePlayerIndices,
    Map<int, CardModel>? currentRoundDraws,
    List<DealerSelectionDraw>? draws,
    this.roundNumber = 1,
    this.completed = false,
  })  : remainingCards = List.of(remainingCards),
        eligiblePlayerIndices = List.of(eligiblePlayerIndices),
        currentRoundDraws = Map.of(currentRoundDraws ?? {}),
        draws = List.of(draws ?? []);

  bool get currentRoundComplete =>
      currentRoundDraws.length == eligiblePlayerIndices.length;

  DealerSelectionState copy() => DealerSelectionState(
        remainingCards: remainingCards,
        eligiblePlayerIndices: eligiblePlayerIndices,
        currentRoundDraws: currentRoundDraws,
        draws: draws,
        roundNumber: roundNumber,
        completed: completed,
      );
}

int dealerSelectionValue(CardModel card) {
  if (card.isJoker) return 1;
  final rank = card.rank;
  if (rank == null) return 1;
  return rank;
}
