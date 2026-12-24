import '../models/card.dart';
import '../models/game.dart';
import '../models/game_state.dart';
import '../rules/rabino_rules.dart';
import 'sort_service.dart';

class GameService {
  static const int maxUndoHistory = 5;
  final Game game;
  final void Function()? onChanged;
  final List<Game> _undoHistory = [];
  DiscardPickupResult? lastDiscardPickupResult;

  GameService({required this.game, this.onChanged});

  bool get canUndo =>
      game.phase == GamePhase.playing && _undoHistory.isNotEmpty;

  int get undoHistoryLength => _undoHistory.length;

  bool undo() {
    if (game.phase != GamePhase.playing || _undoHistory.isEmpty) {
      return false;
    }
    game.restoreFrom(_undoHistory.removeLast());
    onChanged?.call();
    return true;
  }

  bool canCancelOpening() => game.canCancelOpening();

  bool resolveHumanRejoining(bool accept) {
    final success = game.resolveHumanRejoining(accept);
    if (success) onChanged?.call();
    return success;
  }

  bool resolveCompletedMatch() {
    final success = game.resolveCompletedMatch();
    if (success) onChanged?.call();
    return success;
  }

  bool startNextMatch() {
    final success = game.startNextMatch();
    if (success) {
      _undoHistory.clear();
      onChanged?.call();
    }
    return success;
  }

  bool cancelOpening() {
    if (!game.canCancelOpening()) return false;
    final turnId = game.turnId;
    final playerIndex = game.currentPlayerIndex;
    final success = game.cancelOpening();
    if (!success) return false;

    _undoHistory.removeWhere(
      (snapshot) => snapshot.turnId == turnId &&
          snapshot.currentPlayerIndex == playerIndex,
    );
    onChanged?.call();
    return true;
  }

  void _record(Game snapshot) {
    if (_undoHistory.length == maxUndoHistory) _undoHistory.removeAt(0);
    _undoHistory.add(snapshot);
  }

  void _clearHistoryIfMatchFinished() {
    if (game.phase != GamePhase.playing) _undoHistory.clear();
  }

  bool drawFromDeck() {
    if (!game.canDraw()) {
      return false;
    }

    final snapshot = game.deepCopy();
    if (!game.drawCard()) return false;
    _record(snapshot);
    onChanged?.call();

    return true;
  }

  bool drawFromDiscard() {
    if (!game.canDraw()) {
      lastDiscardPickupResult = DiscardPickupResult.drawNotAllowed;
      return false;
    }
    if (game.discardPile.isEmpty) {
      lastDiscardPickupResult = DiscardPickupResult.discardEmpty;
      return false;
    }

    final snapshot = game.deepCopy();
    final result = game.tryDrawFromDiscard();
    lastDiscardPickupResult = result;
    if (result != DiscardPickupResult.pickedUp) return false;
    _record(snapshot);
    onChanged?.call();

    return true;
  }

  bool discardCard(CardModel card) {
    if (!game.canDiscard()) {
      return false;
    }

    final index = game.currentPlayer.hand.indexWhere((c) => c.id == card.id);

    if (index == -1) {
      return false;
    }

    final snapshot = game.deepCopy();
    game.discardCard(index);
    _record(snapshot);
    _clearHistoryIfMatchFinished();
    onChanged?.call();

    return true;
  }

  bool createMeld(List<int> handIndexes, {int? insertionIndex}) {
    if (!game.hasDrawnThisTurn) return false;
    final snapshot = game.deepCopy();
    final success = game.createMeld(handIndexes, insertionIndex: insertionIndex);
    if (success) _record(snapshot);
    _clearHistoryIfMatchFinished();
    if (success) onChanged?.call();
    return success;
  }

  MeldCreationResult createMeldResult(
    List<int> handIndexes, {
    int? insertionIndex,
  }) {
    if (!game.hasDrawnThisTurn) {
      return const MeldCreationResult(MeldArrangementStatus.invalid);
    }
    final snapshot = game.deepCopy();
    final result = game.createMeldResult(
      handIndexes,
      insertionIndex: insertionIndex,
    );
    if (result.success) _record(snapshot);
    _clearHistoryIfMatchFinished();
    if (result.success) onChanged?.call();
    return result;
  }

  bool addCardsToMeld(
    int meldIndex,
    List<int> handIndexes, {
    int? insertionIndex,
  }) {
    return addCardsToTableMeld(
      MeldTarget(ownerPlayerIndex: game.currentPlayerIndex, meldIndex: meldIndex),
      handIndexes,
      insertionIndex: insertionIndex,
    );
  }

  bool addCardsToTableMeld(
    MeldTarget target,
    List<int> handIndexes, {
    int? insertionIndex,
  }) {
    if (!game.hasDrawnThisTurn) return false;
    final snapshot = game.deepCopy();
    final success = game.addCardsToTableMeld(
      target,
      handIndexes,
      insertionIndex: insertionIndex,
    );
    if (success) _record(snapshot);
    _clearHistoryIfMatchFinished();
    if (success) onChanged?.call();
    return success;
  }

  MeldAdditionResult? resolveAddCardsToMeld(
    int meldIndex,
    List<int> handIndexes,
  ) => resolveTableMeldAddition(
    MeldTarget(ownerPlayerIndex: game.currentPlayerIndex, meldIndex: meldIndex),
    handIndexes,
  );

  MeldAdditionResult? resolveTableMeldAddition(
    MeldTarget target,
    List<int> handIndexes,
  ) => game.resolveTableMeldAddition(target, handIndexes);

  bool applyMeldAddition(
    int meldIndex,
    List<int> handIndexes,
    MeldAdditionAlternative alternative,
  ) => applyTableMeldAddition(
    MeldTarget(ownerPlayerIndex: game.currentPlayerIndex, meldIndex: meldIndex),
    handIndexes,
    alternative,
  );

  bool applyTableMeldAddition(
    MeldTarget target,
    List<int> handIndexes,
    MeldAdditionAlternative alternative,
  ) {
    if (!game.hasDrawnThisTurn) return false;
    final snapshot = game.deepCopy();
    final success = game.applyTableMeldAddition(target, handIndexes, alternative);
    if (success) _record(snapshot);
    _clearHistoryIfMatchFinished();
    if (success) onChanged?.call();
    return success;
  }

  MeldAdditionAlternative? selectMeldAdditionAlternative(
    int meldIndex,
    MeldAdditionResult result,
    bool before,
  ) => selectTableMeldAdditionAlternative(
    MeldTarget(ownerPlayerIndex: game.currentPlayerIndex, meldIndex: meldIndex),
    result,
    before,
  );

  MeldAdditionAlternative? selectTableMeldAdditionAlternative(
    MeldTarget target,
    MeldAdditionResult result,
    bool before,
  ) => game.selectTableMeldAdditionAlternative(target, result, before);

  void sortCurrentPlayerByRank() {
    SortService.sortByRank(game.currentPlayer.hand);
  }

  void sortCurrentPlayerBySuit() {
    SortService.sortBySuit(game.currentPlayer.hand);
  }
}
