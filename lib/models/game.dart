import 'card.dart';
import 'deck.dart';
import 'player.dart';
import 'meld.dart';
import 'opening_attempt_snapshot.dart';
import 'game_state.dart';
import 'dealer_selection.dart';
import '../rules/rabino_rules.dart';
import '../rules/meld_search.dart';

enum DiscardPickupResult {
  pickedUp,
  drawNotAllowed,
  discardEmpty,
  openingUnavailable,
}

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
  DealerSelectionState? dealerSelection;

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
      ..dealerSelection = dealerSelection?.copy()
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
    dealerSelection = snapshot.dealerSelection?.copy();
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
    hasDrawnThisTurn = true;
  }

  bool drawDealerSelectionCard(int playerIndex, {int? cardIndex}) {
    final selection = dealerSelection;
    if (phase != GamePhase.dealerSelection ||
        selection == null ||
        selection.completed ||
        !selection.eligiblePlayerIndices.contains(playerIndex) ||
        selection.currentRoundDraws.containsKey(playerIndex) ||
        selection.remainingCards.isEmpty) {
      return false;
    }
    final index = cardIndex ?? selection.remainingCards.length - 1;
    if (index < 0 || index >= selection.remainingCards.length) return false;

    final card = selection.remainingCards.removeAt(index);
    selection.currentRoundDraws[playerIndex] = card;
    selection.draws.add(DealerSelectionDraw(
      playerIndex: playerIndex,
      roundNumber: selection.roundNumber,
      card: card,
    ));
    if (!selection.currentRoundComplete) return true;

    final highest = selection.currentRoundDraws.values
        .map(dealerSelectionValue)
        .reduce((a, b) => a > b ? a : b);
    final tied = selection.currentRoundDraws.entries
        .where((entry) => dealerSelectionValue(entry.value) == highest)
        .map((entry) => entry.key)
        .toList();
    if (tied.length == 1) {
      dealerIndex = tied.single;
      startingPlayerIndex = (dealerIndex! + 1) % players.length;
      selection.completed = true;
      phase = GamePhase.readyForNextMatch;
    } else if (selection.remainingCards.length < tied.length) {
      _restartDealerSelection(selection);
    } else {
      selection.eligiblePlayerIndices = tied;
      selection.currentRoundDraws.clear();
      selection.roundNumber++;
    }
    return true;
  }

  void startFirstMatch() {
    if (phase != GamePhase.readyForNextMatch ||
        dealerIndex == null ||
        dealerSelection == null) {
      return;
    }
    startingPlayerIndex ??= (dealerIndex! + 1) % players.length;
    deck.shuffle();
    for (final player in players) {
      player.hand.clear();
      player.melds.clear();
      player.hasOpened = false;
      player.openingState = OpeningState.notStarted;
      player.openingPoints = 0;
      player.openingMeldCardIds.clear();
    }
    discardPile.clear();
    for (int card = 0; card < 14; card++) {
      for (final player in players) {
        player.hand.add(deck.cards.removeLast());
      }
    }
    players[startingPlayerIndex!].hand.add(deck.cards.removeLast());
    currentPlayerIndex = startingPlayerIndex!;
    firstTurnOfRound = true;
    hasDrawnThisTurn = true;
    turnId = 0;
    openingAttemptSnapshot = null;
    dealerSelection = null;
    phase = GamePhase.playing;
  }

  int? _nextParticipatingIndex(int fromIndex) {
    for (var offset = 1; offset <= players.length; offset++) {
      final index = (fromIndex + offset) % players.length;
      if (players[index].isParticipating) return index;
    }
    return null;
  }

  bool startNextMatch() {
    if (phase != GamePhase.readyForNextMatch ||
        matchHistory.isEmpty ||
        dealerIndex == null ||
        players.where((player) => player.isParticipating).length < 2) {
      return false;
    }

    final nextDealer = _nextParticipatingIndex(dealerIndex!);
    if (nextDealer == null) return false;
    final nextStarter = _nextParticipatingIndex(nextDealer);
    if (nextStarter == null) return false;

    final freshDeck = Deck()..shuffle();
    deck.cards
      ..clear()
      ..addAll(freshDeck.cards);
    discardPile.clear();

    for (final player in players) {
      player.hand.clear();
      player.melds.clear();
      player.hasOpened = false;
      player.openingState = OpeningState.notStarted;
      player.openingPoints = 0;
      player.openingMeldCardIds.clear();
    }

    for (var card = 0; card < 14; card++) {
      for (final player in players) {
        if (player.isParticipating) player.hand.add(deck.cards.removeLast());
      }
    }
    players[nextStarter].hand.add(deck.cards.removeLast());

    dealerIndex = nextDealer;
    startingPlayerIndex = nextStarter;
    currentPlayerIndex = nextStarter;
    matchNumber++;
    firstTurnOfRound = true;
    hasDrawnThisTurn = true;
    turnId = 0;
    openingAttemptSnapshot = null;
    phase = GamePhase.playing;
    return true;
  }

  void _restartDealerSelection(DealerSelectionState selection) {
    final freshDeck = Deck()..shuffle();
    selection.remainingCards
      ..clear()
      ..addAll(freshDeck.cards);
    selection.eligiblePlayerIndices = [
      for (int index = 0; index < players.length; index++)
        if (players[index].isParticipating) index,
    ];
    selection.currentRoundDraws.clear();
    selection.draws.clear();
    selection.roundNumber = 1;
    selection.completed = false;
    dealerIndex = null;
    startingPlayerIndex = null;
    phase = GamePhase.dealerSelection;
  }

  Player get currentPlayer {
    return players[currentPlayerIndex];
  }

  bool canDraw() {
    return phase == GamePhase.playing &&
        !hasDrawnThisTurn &&
        currentPlayer.openingState != OpeningState.inProgress;
  }

  bool canDiscard() {
    return phase == GamePhase.playing &&
        hasDrawnThisTurn &&
        currentPlayer.openingState != OpeningState.inProgress;
  }

  bool drawCard() {
    if (!canDraw()) return false;
    if (deck.cards.isEmpty) {
      if (discardPile.length < 2) return false;
      final latestDiscard = discardPile.removeLast();
      final recycled = List<CardModel>.of(discardPile);
      discardPile
        ..clear()
        ..add(latestDiscard);
      final recycledDeck = Deck()..cards.clear();
      recycledDeck.cards.addAll(recycled);
      recycledDeck.shuffle();
      deck.cards.addAll(recycledDeck.cards);
    }

    currentPlayer.hand.add(deck.cards.removeLast());

    hasDrawnThisTurn = true;
    _captureOpeningAttempt(OpeningDrawSource.stock);
    return true;
  }

  bool canDrawFromDiscard() {
    if (!canDraw() || discardPile.isEmpty) return false;
    if (currentPlayer.hasOpened) return true;
    return MeldSearch.findOpening([
      ...currentPlayer.hand,
      discardPile.last,
    ]).openingPossible == true;
  }

  DiscardPickupResult tryDrawFromDiscard() {
    if (!canDraw()) return DiscardPickupResult.drawNotAllowed;
    if (discardPile.isEmpty) return DiscardPickupResult.discardEmpty;
    if (!currentPlayer.hasOpened && !canDrawFromDiscard()) {
      return DiscardPickupResult.openingUnavailable;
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
    return DiscardPickupResult.pickedUp;
  }

  void drawFromDiscard() {
    tryDrawFromDiscard();
  }

  void discardCard(int handIndex) {
    if (phase != GamePhase.playing || !canDiscard() ||
        handIndex < 0 ||
        handIndex >= currentPlayer.hand.length) {
      return;
    }

    discardPile.add(currentPlayer.hand.removeAt(handIndex));

    if (_finishMatchIfHandEmpty()) return;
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
    if (phase != GamePhase.playing || !hasDrawnThisTurn || handIndexes.isEmpty) {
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
    _finishMatchIfHandEmpty();

    return const MeldCreationResult(MeldArrangementStatus.unique);
  }

  bool addCardsToMeld(
    int meldIndex,
    List<int> handIndexes, {
    int? insertionIndex,
  }) {
    if (phase != GamePhase.playing || !hasDrawnThisTurn || handIndexes.isEmpty) {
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
    if (!player.hasOpened && retrievedIndexes.isNotEmpty) {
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
    _finishMatchIfHandEmpty();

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
    final result = RabinoRules.resolveAddCardsToMeld(
      currentPlayer.melds[meldIndex],
      additions,
    );
    if (currentPlayer.hasOpened) return result;
    return MeldAdditionResult(
      result.alternatives
          .where((alternative) => alternative.retrievedJokers.isEmpty)
          .toList(),
    );
  }

  bool wouldRetrieveJokerBeforeOpening(
    int meldIndex,
    List<int> handIndexes,
  ) {
    final player = currentPlayer;
    if (player.hasOpened ||
        meldIndex < 0 ||
        meldIndex >= player.melds.length ||
        handIndexes.isEmpty) {
      return false;
    }
    final indexes = handIndexes.toList()..sort();
    if (indexes.toSet().length != indexes.length ||
        indexes.any((index) => index < 0 || index >= player.hand.length)) {
      return false;
    }
    final additions = indexes.map((index) => player.hand[index]).toList();
    return RabinoRules.resolveAddCardsToMeld(
      player.melds[meldIndex],
      additions,
    ).alternatives.any((alternative) => alternative.retrievedJokers.isNotEmpty);
  }

  bool applyMeldAddition(
    int meldIndex,
    List<int> handIndexes,
    MeldAdditionAlternative alternative,
  ) {
    if (phase != GamePhase.playing || !hasDrawnThisTurn) return false;
    if (!currentPlayer.hasOpened && alternative.retrievedJokers.isNotEmpty) {
      return false;
    }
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
    _finishMatchIfHandEmpty();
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
    if (phase != GamePhase.playing || !hasDrawnThisTurn ||
        players.isEmpty ||
        currentPlayerIndex < 0 || currentPlayerIndex >= players.length ||
        !currentPlayer.isParticipating ||
        (currentPlayer.openingState == OpeningState.inProgress &&
        !currentPlayer.hasOpened)) {
      return false;
    }

    final nextPlayerIndex = _nextParticipatingIndex(currentPlayerIndex);
    if (nextPlayerIndex == null || nextPlayerIndex == currentPlayerIndex) {
      return false;
    }

    hasDrawnThisTurn = false;
    openingAttemptSnapshot = null;

    firstTurnOfRound = false;
    turnId++;

    currentPlayerIndex = nextPlayerIndex;
    return true;
  }

  bool canCancelOpening() {
    if (phase != GamePhase.playing) return false;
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

  bool _finishMatchIfHandEmpty() {
    if (phase != GamePhase.playing || currentPlayer.hand.isNotEmpty) {
      return false;
    }
    if (!currentPlayer.hasOpened &&
        currentPlayer.openingState == OpeningState.inProgress) {
      return false;
    }

    final penalties = <int, int>{};
    final accumulated = <int, int>{};
    for (int index = 0; index < players.length; index++) {
      final player = players[index];
      if (!player.isParticipating) continue;
      final penalty = index == currentPlayerIndex
          ? 0
          : player.hand.fold(0, (total, card) => total + _cardPenalty(card));
      penalties[index] = penalty;
      player.accumulatedPoints += penalty;
      accumulated[index] = player.accumulatedPoints;
    }

    matchHistory.add(
      MatchResult(
        matchNumber: matchNumber,
        dealerIndex: dealerIndex,
        startingPlayerIndex: startingPlayerIndex,
        closingPlayerIndex: currentPlayerIndex,
        penaltyPoints: penalties,
        accumulatedPoints: accumulated,
      ),
    );
    openingAttemptSnapshot = null;
    phase = GamePhase.matchFinished;
    _resolvePostMatchRejoining();
    return true;
  }

  bool resolveCompletedMatch() {
    if (phase != GamePhase.matchFinished || matchHistory.isEmpty) {
      return false;
    }
    _resolvePostMatchRejoining();
    return true;
  }

  void _resolvePostMatchRejoining() {
    if (phase != GamePhase.matchFinished || matchHistory.isEmpty) return;

    final safeIndices = <int>[
      for (int index = 0; index < players.length; index++)
        if (players[index].isParticipating &&
            players[index].accumulatedPoints <= 150)
          index,
    ];
    final safeScores = [
      for (final index in safeIndices) players[index].accumulatedPoints,
    ];
    final eligibleScore = safeScores.length >= 2
        ? safeScores.reduce((a, b) => a > b ? a : b)
        : null;
    var awaitingHuman = false;

    for (int index = 0; index < players.length; index++) {
      final player = players[index];
      if (!player.isParticipating || player.accumulatedPoints <= 150) continue;

      if (eligibleScore == null) {
        player.isParticipating = false;
        continue;
      }
      if (index == 0) {
        awaitingHuman = true;
        continue;
      }
      _acceptRejoining(index, eligibleScore);
    }

    if (awaitingHuman) {
      phase = GamePhase.awaitingRejoinDecision;
    } else {
      _finishPartidaIfResolved();
    }
  }

  bool resolveHumanRejoining(bool accept) {
    if (phase != GamePhase.awaitingRejoinDecision ||
        !players.first.isParticipating ||
        players.first.accumulatedPoints <= 150) {
      return false;
    }

    if (!accept) {
      players.first.isParticipating = false;
      winnerIndex = null;
      phase = GamePhase.gameFinished;
      return true;
    }

    final safeScores = [
      for (int index = 1; index < players.length; index++)
        if (players[index].isParticipating &&
            players[index].accumulatedPoints <= 150)
          players[index].accumulatedPoints,
    ];
    if (safeScores.length < 2) return false;
    final adjustedScore = safeScores.reduce((a, b) => a > b ? a : b);
    _acceptRejoining(0, adjustedScore);
    phase = GamePhase.matchFinished;
    _finishPartidaIfResolved();
    return true;
  }

  int? get humanRejoiningScore {
    if (phase != GamePhase.awaitingRejoinDecision ||
        !players.first.isParticipating ||
        players.first.accumulatedPoints <= 150) {
      return null;
    }
    final safeScores = [
      for (final player in players)
        if (player.isParticipating && player.accumulatedPoints <= 150)
          player.accumulatedPoints,
    ];
    if (safeScores.length < 2) return null;
    return safeScores.reduce((a, b) => a > b ? a : b);
  }

  void _acceptRejoining(int playerIndex, int adjustedScore) {
    final player = players[playerIndex];
    final previousScore = player.accumulatedPoints;
    player.accumulatedPoints = adjustedScore;
    player.rejoiningCount++;
    rejoiningHistory.add(
      RejoiningEvent(
        eventId: rejoiningHistory.length + 1,
        playerIndex: playerIndex,
        matchNumber: matchNumber,
        closingPlayerIndex: matchHistory.last.closingPlayerIndex,
        adjustedScore: adjustedScore,
      ),
    );
    // Keep the previous value available to the debugger without changing the
    // established RejoiningEvent schema.
    assert(previousScore > 150);
  }

  void _finishPartidaIfResolved() {
    final active = [
      for (int index = 0; index < players.length; index++)
        if (players[index].isParticipating) index,
    ];
    if (active.length <= 1) {
      winnerIndex = active.length == 1 ? active.single : null;
      phase = GamePhase.gameFinished;
    } else {
      phase = GamePhase.readyForNextMatch;
    }
  }

  static int _cardPenalty(CardModel card) {
    if (card.isJoker) return 20;
    final rank = card.rank;
    if (rank == null) return 0;
    if (rank == 1) return 11;
    if (rank >= 11) return 10;
    return rank;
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
