import 'card.dart';
import 'meld.dart';

enum OpeningState { notStarted, inProgress, completed }

class Player {
  final String name;
  final List<CardModel> hand = [];
  final List<Meld> melds = [];

  bool hasOpened = false;

  int accumulatedPoints = 0;
  int rejoiningCount = 0;
  bool isParticipating = true;

  OpeningState openingState = OpeningState.notStarted;
  int openingPoints = 0;
  final List<List<int>> openingMeldCardIds = [];

  Player(this.name);

  void recordOpeningMeld(Meld meld, int points) {
    if (hasOpened || openingState == OpeningState.completed) return;
    openingState = OpeningState.inProgress;
    openingPoints += points;
    openingMeldCardIds.add(meld.cards.map((card) => card.id).toList());
    if (openingPoints >= 51) {
      hasOpened = true;
      openingState = OpeningState.completed;
      openingMeldCardIds.clear();
    }
  }

  void resetOpeningAttempt() {
    if (openingState != OpeningState.inProgress) return;
    openingState = OpeningState.notStarted;
    openingPoints = 0;
    openingMeldCardIds.clear();
  }

  bool isOpeningMeld(Meld meld) {
    final ids = meld.cards.map((card) => card.id).toSet();
    return openingMeldCardIds.any(
      (openingIds) => openingIds.every(ids.contains),
    );
  }

  void recordOpeningExtension(Meld meld, int additionalPoints) {
    if (hasOpened || openingState != OpeningState.inProgress) return;
    final ids = meld.cards.map((card) => card.id).toList();
    final tracked = openingMeldCardIds.indexWhere(
      (openingIds) => openingIds.every(ids.contains),
    );
    if (tracked == -1) return;
    openingMeldCardIds[tracked] = ids;
    openingPoints += additionalPoints;
    if (openingPoints >= 51) {
      hasOpened = true;
      openingState = OpeningState.completed;
      openingMeldCardIds.clear();
    }
  }

  @override
  String toString() {
    return '$name (${hand.length} cards)';
  }
}
