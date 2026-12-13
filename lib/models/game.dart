import 'card.dart';
import 'deck.dart';
import 'player.dart';
import 'meld.dart';
import 'opening_attempt_snapshot.dart';
import 'game_state.dart';
import '../rules/rabino_rules.dart';

class MeldCreationResult {
  final MeldArrangementStatus status;

  const MeldCreationResult(this.status);

  bool get success => status == MeldArrangementStatus.unique;
}

class Game {
  final Deck deck;
  final List<Player> players;
  final List<CardModel> discardPile = [];

  int currentPlayerIndex = 0;
  int turnId = 0;

  int matchNumber = 1;
  int? dealerIndex;
  int? startingPlayerIndex;
  GamePhase phase = GamePhase.playing;
  final List<MatchResult> matchHistory = [];
  final List<RejoiningEvent> rejoiningHistory = [];
  int? winnerIndex;

  bool firstTurnOfRound = true;

  bool hasDrawnThisTurn = false;

  OpeningAttemptSnapshot? openingAttemptSnapshot;

  Game({required this.deck, required this.players});

  Game deepCopy() {
    final copiedDeck = Deck()..cards.clear();
    copiedDeck.cards.addAll(deck.cards);
    return Game(
      deck: copiedDeck,
      players: players.map(_copyPlayer).toList(),
    )
      ..discardPile.addAll(discardPile)
      ..currentPlayerIndex = currentPlayerIndex
      ..turnId = turnId
      ..matchNumber = matchNumber
      ..dealerIndex = dealerIndex
      ..startingPlayerIndex = startingPlayerIndex
      ..phase = phase
      ..matchHistory.addAll(matchHistory.map(_copyMatchResult))
      ..rejoiningHistory.addAll(rejoiningHistory)
      ..winnerIndex = winnerIndex
      ..firstTurnOfRound = firstTurnOfRound
      ..hasDrawnThisTurn = hasDrawnThisTurn
      ..openingAttemptSnapshot = openingAttemptSnapshot?.copy();
  }

  void restoreFrom(Game snapshot) {
    deck.cards
      ..clear()
      ..addAll(snapshot.deck.cards);
    players
      ..clear()
      ..addAll(snapshot.players.map(_copyPlayer));
    discardPile
      ..clear()
      ..addAll(snapshot.discardPile);
    currentPlayerIndex = snapshot.currentPlayerIndex;
    turnId = snapshot.turnId;
    matchNumber = snapshot.matchNumber;
    dealerIndex = snapshot.dealerIndex;
    startingPlayerIndex = snapshot.startingPlayerIndex;
    phase = snapshot.phase;
    matchHistory
      ..clear()
      ..addAll(snapshot.matchHistory.map(_copyMatchResult));
    rejoiningHistory
      ..clear()
      ..addAll(snapshot.rejoiningHistory);
    winnerIndex = snapshot.winnerIndex;
    firstTurnOfRound = snapshot.firstTurnOfRound;
    hasDrawnThisTurn = snapshot.hasDrawnThisTurn;
    openingAttemptSnapshot = snapshot.openingAttemptSnapshot?.copy();
  }

  static Player _copyPlayer(Player source) {
    final copy = Player(source.name)
      ..hasOpened = source.hasOpened
      ..accumulatedPoints = source.accumulatedPoints
      ..rejoiningCount = source.rejoiningCount
      ..isParticipating = source.isParticipating
      ..openingState = source.openingState
      ..openingPoints = source.openingPoints
      ..openingMeldCardIds.addAll(
        source.openingMeldCardIds.map((ids) => List<int>.of(ids)),
      );
    copy.hand.addAll(source.hand);
    copy.melds.addAll(source.melds.map((meld) => Meld(
          cards: List.of(meld.cards),
          jokerAssignments: meld.jokerAssignments,
        )));
    return copy;
  }

  void dealCards() {
    for (int i = 0; i < 14; i++) {
      for (final player in players) {
        player.hand.add(deck.cards.removeLast());
      }
    }

    players.first.hand.add(deck.cards.removeLast());
  }

  Player get currentPlayer {
    return players[currentPlayerIndex];
  }

  bool canDraw() {
    return !firstTurnOfRound &&
        !hasDrawnThisTurn &&
        currentPlayer.openingState != OpeningState.inProgress;
  }

  bool canDiscard() {
    return (firstTurnOfRound || hasDrawnThisTurn) &&
        currentPlayer.openingState != OpeningState.inProgress;
  }

  void drawCard() {
    if (!canDraw() || deck.cards.isEmpty) {
      return;
    }

    currentPlayer.hand.add(deck.cards.removeLast());

    hasDrawnThisTurn = true;
    _captureOpeningAttempt(OpeningDrawSource.stock);
  }

  void drawFromDiscard() {
    if (!canDraw() || discardPile.isEmpty) {
      return;
    }

    final pickedUp = discardPile.last;
    _captureOpeningAttempt(
      OpeningDrawSource.discard,
      pickedUpDiscardCard: pickedUp,
    );
    if (!currentPlayer.hasOpened) {
      currentPlayer.openingState = OpeningState.inProgress;
    }
    currentPlayer.hand.add(discardPile.removeLast());

    hasDrawnThisTurn = true;
  }

  void discardCard(int handIndex) {
    if (!canDiscard() ||
        handIndex < 0 ||
        handIndex >= currentPlayer.hand.length) {
      return;
    }

    discardPile.add(currentPlayer.hand.removeAt(handIndex));

    endTurn();
  }

  bool createMeld(List<int> handIndexes, {int? insertionIndex}) {
    return createMeldResult(
      handIndexes,
      insertionIndex: insertionIndex,
    ).success;
  }

  MeldCreationResult createMeldResult(
    List<int> handIndexes, {
    int? insertionIndex,
  }) {
    if (handIndexes.isEmpty) {
      return const MeldCreationResult(MeldArrangementStatus.invalid);
    }

    final player = currentPlayer;

    if (insertionIndex != null &&
        (insertionIndex < 0 || insertionIndex > player.melds.length)) {
      return const MeldCreationResult(MeldArrangementStatus.invalid);
    }
    final indexes = handIndexes.toList()..sort();

    if (indexes.toSet().length != indexes.length) {
      return const MeldCreationResult(MeldArrangementStatus.invalid);
    }

    if (indexes.any((index) => index < 0 || index >= player.hand.length)) {
      return const MeldCreationResult(MeldArrangementStatus.invalid);
    }

    final selectedCards = indexes.map((index) => player.hand[index]).toList();
    final arrangement = RabinoRules.arrangeNewMeld(selectedCards);
    if (!arrangement.isUnique) {
      return MeldCreationResult(arrangement.status);
    }

    if (!player.hasOpened &&
        openingAttemptSnapshot == null &&
        hasDrawnThisTurn) {
      _captureOpeningAttempt(OpeningDrawSource.stock);
    }

    final newMeld = Meld(
      cards: List.of(arrangement.cards),
      jokerAssignments: arrangement.jokerAssignments,
    );
    if (insertionIndex == null) {
      player.melds.add(newMeld);
    } else {
      player.melds.insert(insertionIndex, newMeld);
    }

    for (final index in indexes.reversed) {
      player.hand.removeAt(index);
    }

    if (!player.hasOpened) {
      final points = RabinoRules.meldPoints(newMeld);
      if (points != null) player.recordOpeningMeld(newMeld, points);
    }
    _clearCompletedOpeningAttempt();

    return const MeldCreationResult(MeldArrangementStatus.unique);
  }

  bool addCardsToMeld(
    int meldIndex,
    List<int> handIndexes, {
    int? insertionIndex,
  }) {
    if (handIndexes.isEmpty) {
      return false;
    }

    final player = currentPlayer;

    if (meldIndex < 0 || meldIndex >= player.melds.length) {
      return false;
    }

    if (!player.hasOpened &&
        (player.openingState != OpeningState.inProgress ||
            !player.isOpeningMeld(player.melds[meldIndex]))) {
      return false;
    }

    final meld = player.melds[meldIndex];
    final pointsBefore = !player.hasOpened ? RabinoRules.meldPoints(meld) : null;
    if (!player.hasOpened && pointsBefore == null) return false;
    final targetIndex = insertionIndex ?? meld.cards.length;

    if (targetIndex < 0 || targetIndex > meld.cards.length) {
      return false;
    }

    final indexes = handIndexes.toList()..sort();

    if (indexes.toSet().length != indexes.length) {
      return false;
    }

    if (indexes.any((index) => index < 0 || index >= player.hand.length)) {
      return false;
    }

    final cards = indexes.map((index) => player.hand[index]).toList();
    final candidateCards = List<CardModel>.of(meld.cards)
      ..insertAll(targetIndex, cards);

    final candidate = Meld(cards: candidateCards);
    var resolution = RabinoRules.resolveMeld(
      candidate,
      existingAssignments: meld.jokerAssignments,
    );
    var retrievedIndexes = <int>[];

    final existingJokerIndexes = <int>[];
    for (int index = 0; index < candidateCards.length; index++) {
      if (candidateCards[index].isJoker &&
          meld.jokerAssignments.containsKey(candidateCards[index].id)) {
        existingJokerIndexes.add(index);
      }
    }

    // Search removal sets in stable card order. This permits one operation
    // to retrieve every joker required by the final valid meld.
    if (!resolution.isValid && existingJokerIndexes.isNotEmpty) {
      final combinations = 1 << existingJokerIndexes.length;
      for (int mask = 1; mask < combinations && !resolution.isValid; mask++) {
        final removedIndexes = <int>[];
        for (int bit = 0; bit < existingJokerIndexes.length; bit++) {
          if ((mask & (1 << bit)) != 0) {
            removedIndexes.add(existingJokerIndexes[bit]);
          }
        }
        final reducedCards = List<CardModel>.of(candidateCards);
        final reducedAssignments = Map<int, JokerAssignment>.of(
          meld.jokerAssignments,
        );
        for (final index in removedIndexes.reversed) {
          reducedAssignments.remove(reducedCards[index].id);
          reducedCards.removeAt(index);
        }
        final reduced = RabinoRules.resolveMeld(
          Meld(cards: reducedCards),
          existingAssignments: reducedAssignments,
        );
        if (reduced.isValid) {
          resolution = reduced;
          retrievedIndexes = removedIndexes;
          break;
        }
      }
    }

    if (!resolution.isValid) {
      return false;
    }

    final finalCards = <CardModel>[];
    for (int index = 0; index < candidateCards.length; index++) {
      if (!retrievedIndexes.contains(index)) {
        finalCards.add(candidateCards[index]);
      }
    }
    final updatedMeld = Meld(
      cards: finalCards,
      jokerAssignments: resolution.jokerAssignments,
    );
    final pointsAfter = !player.hasOpened
        ? RabinoRules.meldPoints(updatedMeld)
        : null;
    if (!player.hasOpened && pointsAfter == null) return false;
    final additionalPoints = !player.hasOpened
        ? pointsAfter! - pointsBefore!
        : 0;
    if (!player.hasOpened && additionalPoints < 0) return false;

    for (final index in indexes.reversed) {
      player.hand.removeAt(index);
    }
    meld.cards
      ..clear()
      ..addAll(finalCards);
    meld.jokerAssignments
      ..clear()
      ..addAll(resolution.jokerAssignments);
    for (final index in retrievedIndexes) {
      player.hand.add(candidateCards[index]);
    }

    if (!player.hasOpened) {
      player.recordOpeningExtension(updatedMeld, additionalPoints);
    }
    _clearCompletedOpeningAttempt();

    return true;
  }

  MeldAdditionResult? resolveAddCardsToMeld(
    int meldIndex,
    List<int> handIndexes,
  ) {
    if (meldIndex < 0 || meldIndex >= currentPlayer.melds.length ||
        handIndexes.isEmpty) {
      return null;
    }
    final indexes = handIndexes.toList()..sort();
    if (indexes.toSet().length != indexes.length ||
        indexes.any((index) => index < 0 || index >= currentPlayer.hand.length)) {
      return null;
    }
    final additions = indexes.map((index) => currentPlayer.hand[index]).toList();
    return RabinoRules.resolveAddCardsToMeld(
      currentPlayer.melds[meldIndex],
      additions,
    );
  }

  bool applyMeldAddition(
    int meldIndex,
    List<int> handIndexes,
    MeldAdditionAlternative alternative,
  ) {
    if (!currentPlayer.hasOpened &&
        (currentPlayer.openingState != OpeningState.inProgress ||
            meldIndex < 0 ||
            meldIndex >= currentPlayer.melds.length ||
            !currentPlayer.isOpeningMeld(currentPlayer.melds[meldIndex]))) {
      return false;
    }
    final resolved = resolveAddCardsToMeld(meldIndex, handIndexes);
    if (resolved == null) return false;
    final match = resolved.alternatives.where(
      (candidate) => _sameMeldAddition(candidate, alternative),
    );
    if (match.length != 1) return false;

    final indexes = handIndexes.toList()..sort();
    final player = currentPlayer;
    final meld = player.melds[meldIndex];
    final pointsBefore = !player.hasOpened ? RabinoRules.meldPoints(meld) : null;
    if (!player.hasOpened && pointsBefore == null) return false;
    final updatedMeld = Meld(
      cards: alternative.cards,
      jokerAssignments: alternative.jokerAssignments,
    );
    final pointsAfter = !player.hasOpened
        ? RabinoRules.meldPoints(updatedMeld)
        : null;
    if (!player.hasOpened && pointsAfter == null) return false;
    final additionalPoints = !player.hasOpened
        ? pointsAfter! - pointsBefore!
        : 0;
    if (!player.hasOpened && additionalPoints < 0) return false;
    final addedIds = indexes.map((index) => player.hand[index].id).toSet();
    final retrievedIds = alternative.retrievedJokers.map((card) => card.id).toSet();

    for (final index in indexes.reversed) {
      player.hand.removeAt(index);
    }
    meld.cards
      ..clear()
      ..addAll(alternative.cards);
    meld.jokerAssignments
      ..clear()
      ..addAll(alternative.jokerAssignments);
    for (final card in alternative.retrievedJokers) {
      if (!addedIds.contains(card.id) && retrievedIds.contains(card.id)) {
        player.hand.add(card);
      }
    }
    if (!player.hasOpened) {
      player.recordOpeningExtension(updatedMeld, additionalPoints);
    }
    return true;
  }

  MeldAdditionAlternative? selectMeldAdditionAlternative(
    int meldIndex,
    MeldAdditionResult result,
    bool before,
  ) {
    if (meldIndex < 0 || meldIndex >= currentPlayer.melds.length) return null;
    final existingIds = currentPlayer.melds[meldIndex].cards.map((card) => card.id).toSet();
    final matches = result.alternatives.where((alternative) {
      final retainedPositions = <int>[];
      for (int index = 0; index < alternative.cards.length; index++) {
        if (existingIds.contains(alternative.cards[index].id)) {
          retainedPositions.add(index);
        }
      }
      if (retainedPositions.isEmpty) return false;
      final isLeft = retainedPositions.first > 0;
      final isRight = retainedPositions.last < alternative.cards.length - 1;
      return before ? isLeft && !isRight : isRight && !isLeft;
    }).toList();
    return matches.length == 1 ? matches.single : null;
  }

  bool _sameMeldAddition(
    MeldAdditionAlternative first,
    MeldAdditionAlternative second,
  ) {
    if (!_sameIds(first.cards, second.cards) ||
        !_sameIds(first.retrievedJokers, second.retrievedJokers) ||
        first.jokerAssignments.length != second.jokerAssignments.length) {
      return false;
    }
    for (final entry in first.jokerAssignments.entries) {
      final other = second.jokerAssignments[entry.key];
      if (other == null || other.rank != entry.value.rank || other.suit != entry.value.suit) {
        return false;
      }
    }
    return true;
  }

  bool _sameIds(List<CardModel> first, List<CardModel> second) {
    if (first.length != second.length) return false;
    for (int index = 0; index < first.length; index++) {
      if (first[index].id != second[index].id) return false;
    }
    return true;
  }

  bool endTurn() {
    if (currentPlayer.openingState == OpeningState.inProgress &&
        !currentPlayer.hasOpened) {
      return false;
    }
    hasDrawnThisTurn = false;
    openingAttemptSnapshot = null;

    firstTurnOfRound = false;
    turnId++;

    currentPlayerIndex = (currentPlayerIndex + 1) % players.length;
    return true;
  }

  bool canCancelOpening() {
    final snapshot = openingAttemptSnapshot;
    if (snapshot == null || snapshot.playerIndex != currentPlayerIndex ||
        snapshot.turnId != turnId || currentPlayer.hasOpened ||
        !hasDrawnThisTurn) {
      return false;
    }

    switch (snapshot.drawSource) {
      case OpeningDrawSource.stock:
        return snapshot.hasDrawnThisTurn &&
            snapshot.openingState == OpeningState.notStarted &&
            currentPlayer.openingState == OpeningState.inProgress;
      case OpeningDrawSource.discard:
        final pickedUp = snapshot.pickedUpDiscardCard;
        return !snapshot.hasDrawnThisTurn &&
            snapshot.openingState == OpeningState.notStarted &&
            pickedUp != null && _currentPlayerCardCount(pickedUp.id) == 1;
      case OpeningDrawSource.none:
        return false;
    }
  }

  bool cancelOpening() {
    if (!canCancelOpening()) return false;
    final snapshot = openingAttemptSnapshot!;
    final player = currentPlayer;

    player.hand
      ..clear()
      ..addAll(snapshot.hand);
    player.melds
      ..clear()
      ..addAll(snapshot.melds.map(_copyMeld));
    player.hasOpened = snapshot.hasOpened;
    player.openingState = snapshot.openingState;
    player.openingPoints = snapshot.openingPoints;
    player.openingMeldCardIds
      ..clear()
      ..addAll(snapshot.openingMeldCardIds.map(List<int>.of));

    if (snapshot.drawSource == OpeningDrawSource.discard) {
      discardPile
        ..clear()
        ..addAll(snapshot.discardPile);
    }
    hasDrawnThisTurn = snapshot.drawSource == OpeningDrawSource.stock;
    openingAttemptSnapshot = null;
    return true;
  }

  void _captureOpeningAttempt(
    OpeningDrawSource source, {
    CardModel? pickedUpDiscardCard,
  }) {
    if (currentPlayer.hasOpened || openingAttemptSnapshot != null) return;
    final player = currentPlayer;
    openingAttemptSnapshot = OpeningAttemptSnapshot(
      playerIndex: currentPlayerIndex,
      turnId: turnId,
      hand: player.hand,
      melds: player.melds,
      hasOpened: player.hasOpened,
      openingState: player.openingState,
      openingPoints: player.openingPoints,
      openingMeldCardIds: player.openingMeldCardIds,
      drawSource: source,
      pickedUpDiscardCard: pickedUpDiscardCard,
      discardPile: discardPile,
      hasDrawnThisTurn: hasDrawnThisTurn,
      firstTurnOfRound: firstTurnOfRound,
    );
  }

  void _clearCompletedOpeningAttempt() {
    if (currentPlayer.hasOpened) openingAttemptSnapshot = null;
  }

  int _currentPlayerCardCount(int cardId) {
    final handCount = currentPlayer.hand.where((card) => card.id == cardId).length;
    final meldCount = currentPlayer.melds
        .expand((meld) => meld.cards)
        .where((card) => card.id == cardId)
        .length;
    return handCount + meldCount;
  }

  static Meld _copyMeld(Meld meld) => Meld(
        cards: List<CardModel>.of(meld.cards),
        jokerAssignments: meld.jokerAssignments,
      );

  static MatchResult _copyMatchResult(MatchResult result) => MatchResult(
        matchNumber: result.matchNumber,
        dealerIndex: result.dealerIndex,
        startingPlayerIndex: result.startingPlayerIndex,
        closingPlayerIndex: result.closingPlayerIndex,
        penaltyPoints: result.penaltyPoints,
        accumulatedPoints: result.accumulatedPoints,
      );
}
