import 'dart:math';

import '../models/card.dart';
import '../models/game.dart';
import '../models/game_state.dart';
import '../models/meld.dart';
import '../models/player.dart';
import '../rules/meld_search.dart';
import '../rules/natural_pair_matching.dart';
import '../rules/rabino_rules.dart';

/// Change this value to adjust every AI card movement animation.
const Duration aiActionAnimationDuration = Duration(milliseconds: 500);

enum AiTurnActionKind { draw, newMeld, meldExtension, discard }

enum AiDrawSource { stock, discard }

/// One already-validated action from a simulated AI turn.
class AiTurnAction {
  final AiTurnActionKind kind;
  final List<int> cardIds;
  final List<int> recoveredJokerIds;
  final int? ownerPlayerIndex;
  final int? meldIndex;
  final AiDrawSource? drawSource;
  final Game stateAfter;

  AiTurnAction({
    required this.kind,
    required List<int> cardIds,
    List<int> recoveredJokerIds = const [],
    this.ownerPlayerIndex,
    this.meldIndex,
    this.drawSource,
    required this.stateAfter,
  })  : cardIds = List<int>.unmodifiable(cardIds),
        recoveredJokerIds = List<int>.unmodifiable(recoveredJokerIds);
}

class AiTurnPlan {
  final Game? stateBeforeActions;
  final List<AiTurnAction> actions;
  final Game finalState;

  AiTurnPlan({
    required this.stateBeforeActions,
    required List<AiTurnAction> actions,
    required this.finalState,
  }) : actions = List<AiTurnAction>.unmodifiable(actions);
}

class AiService {
  final Game game;
  final void Function(AiTurnAction action)? onAction;
  final void Function(Game state)? onInitialState;

  AiService({
    required this.game,
    this.onAction,
    this.onInitialState,
  });

  /// Runs the normal strategy on a deep copy and returns its ordered actions.
  /// The live game is not mutated while the plan is being computed.
  AiTurnPlan planTurn() {
    final preview = game.deepCopy();
    final actions = <AiTurnAction>[];
    Game? beforeActions;
    AiService(game: preview, onAction: actions.add, onInitialState: (state) {
      beforeActions = state;
    }).playTurn();
    return AiTurnPlan(
      stateBeforeActions: beforeActions,
      actions: actions,
      finalState: preview.deepCopy(),
    );
  }

  void playTurn() {
    if (game.phase != GamePhase.playing) return;
    final playerIndex = game.currentPlayerIndex;

    var initialStateReported = false;
    if (!game.hasDrawnThisTurn) {
      final beforeDraw = game.deepCopy();
      final handIdsBefore = game.currentPlayer.hand.map((card) => card.id).toSet();
      var drewFromDiscard = false;
      if (game.canDraw() &&
          game.discardPile.isNotEmpty &&
          _topDiscardUsedBySelectedPlan(playerIndex)) {
        drewFromDiscard = game.tryDrawFromDiscard() ==
            DiscardPickupResult.pickedUp;
      }
      if (!drewFromDiscard && !game.drawCard()) return;
      onInitialState?.call(beforeDraw);
      initialStateReported = true;
      final drawnCards = game.currentPlayer.hand
          .where((card) => !handIdsBefore.contains(card.id))
          .toList();
      if (drawnCards.length == 1) {
        onAction?.call(AiTurnAction(
          kind: AiTurnActionKind.draw,
          cardIds: [drawnCards.single.id],
          ownerPlayerIndex: playerIndex,
          drawSource: drewFromDiscard ? AiDrawSource.discard : AiDrawSource.stock,
          stateAfter: game.deepCopy(),
        ));
      }
    }

    if (!initialStateReported) onInitialState?.call(game.deepCopy());

    _openIfPossible(playerIndex);
    if (game.phase != GamePhase.playing ||
        game.currentPlayerIndex != playerIndex) {
      return;
    }

    // A discard pickup by an unopened player starts a mandatory opening.
    // Never discard or end that turn if the selected melds could not be laid.
    if (!game.currentPlayer.hasOpened &&
        game.currentPlayer.openingState == OpeningState.inProgress) {
      return;
    }

    _playMeldsUntilBlocked(playerIndex);
    if (game.phase != GamePhase.playing ||
        game.currentPlayerIndex != playerIndex) {
      return;
    }

    if (game.currentPlayer.hand.isEmpty) {
      return;
    }

    final discardIndex = _selectDiscardIndex(playerIndex);
    final discardedCard = game.currentPlayer.hand[discardIndex];
    game.discardCard(discardIndex);
    if (game.discardPile.isNotEmpty &&
        game.discardPile.last.id == discardedCard.id) {
      onAction?.call(AiTurnAction(
        kind: AiTurnActionKind.discard,
        cardIds: [discardedCard.id],
        stateAfter: game.deepCopy(),
      ));
    }
  }

  int _selectDiscardIndex(int playerIndex) {
    final hand = game.players[playerIndex].hand;
    final naturalIndexes = [
      for (var index = 0; index < hand.length; index++)
        if (!hand[index].isJoker) index,
    ];
    if (naturalIndexes.isEmpty) {
      final jokerIndexes = List<int>.generate(hand.length, (index) => index)
        ..sort((first, second) => _compareCardsForTie(hand[first], hand[second]));
      return jokerIndexes.first;
    }

    final completeMelds = hand.length < 3
        ? const <MeldSearchMeld>[]
        : MeldSearch.findOptimalMelds(hand).melds;
    final protectedMeldIds = completeMelds
        .expand((meld) => meld.cards)
        .map((card) => card.id)
        .toSet();
    final outsideMeldIndexes = naturalIndexes
        .where((index) => !protectedMeldIds.contains(hand[index].id))
        .toList();
    final meldSafeIndexes =
        outsideMeldIndexes.isNotEmpty ? outsideMeldIndexes : naturalIndexes;

    // Complete meld preservation takes priority over opponent safety. If a
    // natural card outside a protected meld exists, only those cards can be
    // considered before the final meld-breaking fallback.
    var suitableIndexes = meldSafeIndexes;
    if (!game.players[playerIndex].hasOpened) {
      final opponentSafeIndexes = meldSafeIndexes
          .where((index) => !_discardHelpsOpponent(playerIndex, hand[index]))
          .toList();
      if (opponentSafeIndexes.isNotEmpty) suitableIndexes = opponentSafeIndexes;
    }

    if (outsideMeldIndexes.isEmpty) {
      return _breakCompleteMeld(hand, completeMelds, suitableIndexes);
    }

    final repeatedIndexes = suitableIndexes.where((index) {
      final card = hand[index];
      return naturalIndexes.any((otherIndex) {
        if (otherIndex == index) return false;
        final other = hand[otherIndex];
        return card.id != other.id &&
            card.rank == other.rank &&
            card.suit == other.suit &&
            card.deck != other.deck;
      });
    }).toList();
    if (repeatedIndexes.isNotEmpty) {
      repeatedIndexes.sort((first, second) => _compareDiscardPriority(
            hand[first],
            hand[second],
          ));
      return repeatedIndexes.first;
    }

    final playableIds = _legallyPlayableCardIds(playerIndex);
    final discardableIndexes = suitableIndexes
        .where((index) => !playableIds.contains(hand[index].id))
        .toSet();
    final matching = _bestDisjointNaturalPairs(
      outsideMeldIndexes,
      hand,
      discardableIndexes,
    );
    final unpairedIndexes = matching.unmatchedIndexes
        .where(discardableIndexes.contains)
        .toList()
      ..sort((first, second) => _compareDiscardPriority(
            hand[first],
            hand[second],
          ));
    if (unpairedIndexes.isNotEmpty) {
      return unpairedIndexes.first;
    }

    final pair = _preferredPair(
      matching.pairs,
      hand,
      discardableIndexes,
      game.players[playerIndex].hasOpened,
    );
    if (pair != null) {
      return _higherPriorityCardIndex(pair.availableIndexes, hand);
    }

    // At this point any remaining natural may be playable, but it still has
    // priority over a Joker. The placement loop above should normally have
    // exhausted those opportunities already.
    suitableIndexes.sort((first, second) => _compareDiscardPriority(
          hand[first],
          hand[second],
        ));
    return suitableIndexes.first;
  }

  int _breakCompleteMeld(
    List<CardModel> hand,
    List<MeldSearchMeld> completeMelds,
    List<int> protectedIndexes,
  ) {
    final cardsThatPreserveAMeld = <int>[];
    for (final index in protectedIndexes) {
      final cardId = hand[index].id;
      for (final meld in completeMelds) {
        if (!meld.cards.any((meldCard) => meldCard.id == cardId)) continue;
        final remainingCards = meld.cards
            .where((meldCard) => meldCard.id != cardId)
            .toList();
        if (remainingCards.length < 3) continue;
        final remainingIds = remainingCards.map((card) => card.id).toSet();
        final remainingAssignments = {
          for (final entry in meld.jokerAssignments.entries)
            if (remainingIds.contains(entry.key)) entry.key: entry.value,
        };
        if (RabinoRules.resolveMeld(Meld(
          cards: remainingCards,
          jokerAssignments: remainingAssignments,
        )).isValid) {
          cardsThatPreserveAMeld.add(index);
          break;
        }
      }
    }

    final candidates = cardsThatPreserveAMeld.isNotEmpty
        ? cardsThatPreserveAMeld
        : protectedIndexes;
    candidates.sort((first, second) {
      final value = _scoreboardValue(hand[first])
          .compareTo(_scoreboardValue(hand[second]));
      return value != 0
          ? value
          : _compareCardsForTie(hand[first], hand[second]);
    });
    return candidates.first;
  }

  _PairMatching _bestDisjointNaturalPairs(
    List<int> naturalIndexes,
    List<CardModel> hand,
    Set<int> discardableIndexes,
  ) {
    final result = NaturalPairMatcher.findMaximum(
      naturalIndexes.map((index) => hand[index]),
    );
    final handIndexById = <int, int>{
      for (var index = 0; index < hand.length; index++) hand[index].id: index,
    };
    return _PairMatching(
      pairs: result.pairs.map((pair) {
        final firstIndex = handIndexById[pair.first.id]!;
        final secondIndex = handIndexById[pair.second.id]!;
        return _NaturalPair(
          firstIndex: firstIndex,
          secondIndex: secondIndex,
          value: _scoreboardValue(pair.first) + _scoreboardValue(pair.second),
          availableIndexes: [
            if (discardableIndexes.contains(firstIndex)) firstIndex,
            if (discardableIndexes.contains(secondIndex)) secondIndex,
          ],
        );
      }).toList(),
      unmatchedIndexes: result.unmatchedCards.map(
        (card) => handIndexById[card.id]!,
      ).toList(),
    );
  }

  _NaturalPair? _preferredPair(
    List<_NaturalPair> pairs,
    List<CardModel> hand,
    Set<int> discardableIndexes,
    bool hasOpened,
  ) {
    final candidates = pairs
        .where((pair) => pair.availableIndexes
            .any((index) => discardableIndexes.contains(index)))
        .toList()
      ..sort((first, second) =>
          _comparePairs(first, second, hand, hasOpened));
    return candidates.isEmpty ? null : candidates.first;
  }

  int _comparePairs(
    _NaturalPair first,
    _NaturalPair second,
    List<CardModel> hand,
    bool hasOpened,
  ) {
    final value = hasOpened
        ? second.value.compareTo(first.value)
        : first.value.compareTo(second.value);
    if (value != 0) return value;

    final firstDiscard = _higherPriorityCardIndex(first.availableIndexes, hand);
    final secondDiscard =
        _higherPriorityCardIndex(second.availableIndexes, hand);
    final discard = _compareDiscardPriority(
      hand[firstDiscard],
      hand[secondDiscard],
    );
    if (discard != 0) return discard;

    final firstOther = first.firstIndex == firstDiscard
        ? first.secondIndex
        : first.firstIndex;
    final secondOther = second.firstIndex == secondDiscard
        ? second.secondIndex
        : second.firstIndex;
    return _compareCardsForTie(hand[firstOther], hand[secondOther]);
  }

  int _higherPriorityCardIndex(List<int> indexes, List<CardModel> hand) {
    final available = List<int>.of(indexes)
      ..sort((first, second) => _compareDiscardPriority(
            hand[first],
            hand[second],
          ));
    return available.first;
  }

  bool _discardHelpsOpponent(int playerIndex, CardModel card) {
    for (final ownerIndex in _participatingOwnerIndexes()) {
      if (ownerIndex == playerIndex) continue;
      final owner = game.players[ownerIndex];
      if (!owner.hasOpened) continue;
      for (final meld in owner.melds) {
        if (RabinoRules.resolveAddCardsToMeld(meld, [card]).isValid) return true;
      }
    }
    return false;
  }

  Set<int> _legallyPlayableCardIds(int playerIndex) {
    final player = game.players[playerIndex];
    if (!player.hasOpened) return const {};
    final playableIds = <int>{};
    for (final ownerIndex in _participatingOwnerIndexes()) {
      final owner = game.players[ownerIndex];
      for (var meldIndex = 0; meldIndex < owner.melds.length; meldIndex++) {
        for (var handIndex = 0; handIndex < player.hand.length; handIndex++) {
          if (player.hand[handIndex].isJoker) continue;
          if (game.resolveTableMeldAddition(
                MeldTarget(ownerPlayerIndex: ownerIndex, meldIndex: meldIndex),
                [handIndex],
              )?.isValid ==
              true) {
            playableIds.add(player.hand[handIndex].id);
          }
        }
      }
    }

    for (var first = 0; first < player.hand.length; first++) {
      for (var second = first + 1; second < player.hand.length; second++) {
        for (var third = second + 1; third < player.hand.length; third++) {
          final candidate = [
            player.hand[first],
            player.hand[second],
            player.hand[third],
          ];
          if (MeldSearch.findOptimalMelds(candidate).melds.isNotEmpty) {
            playableIds.addAll(candidate.map((card) => card.id));
          }
        }
      }
    }
    return playableIds;
  }

  int _scoreboardValue(CardModel card) {
    final rank = card.rank ?? 0;
    if (rank == 1) return 11;
    return rank > 10 ? 10 : rank;
  }

  int _compareDiscardPriority(CardModel first, CardModel second) {
    final value = _scoreboardValue(second).compareTo(_scoreboardValue(first));
    return value != 0 ? value : _compareCardsForTie(first, second);
  }

  int _compareCardsForTie(CardModel first, CardModel second) {
    final rank = (second.rank ?? 0).compareTo(first.rank ?? 0);
    if (rank != 0) return rank;
    final suit = (first.suit?.index ?? -1).compareTo(second.suit?.index ?? -1);
    if (suit != 0) return suit;
    final deck = first.deck.index.compareTo(second.deck.index);
    if (deck != 0) return deck;
    return first.id.compareTo(second.id);
  }

  void _playMeldsUntilBlocked(int playerIndex) {
    if (!game.players[playerIndex].hasOpened) return;
    final visitedStates = <String>{_meldPlayState(playerIndex)};

    while (game.phase == GamePhase.playing &&
        game.currentPlayerIndex == playerIndex &&
        game.currentPlayer.hasOpened) {
      final newMeldSearch = _findNewMelds(playerIndex);
      if (newMeldSearch != null && newMeldSearch.remainingCards.isEmpty) {
        if (!_placeSearchMeld(playerIndex, newMeldSearch.melds.first)) return;
        if (game.phase != GamePhase.playing ||
            game.currentPlayerIndex != playerIndex) {
          return;
        }
        if (!visitedStates.add(_meldPlayState(playerIndex))) return;
        continue;
      }

      final extensionMove = _findExtensionMove(playerIndex);
      if (extensionMove?.emptiesHand == true) {
        if (!_applyExtension(extensionMove!)) return;
        if (!visitedStates.add(_meldPlayState(playerIndex))) return;
        continue;
      }

      if (extensionMove != null && !extensionMove.usesJoker) {
        if (!_applyExtension(extensionMove)) return;
        if (!visitedStates.add(_meldPlayState(playerIndex))) return;
        continue;
      }

      if (newMeldSearch != null &&
          _placeSearchMeld(playerIndex, newMeldSearch.melds.first)) {
        if (game.phase != GamePhase.playing ||
            game.currentPlayerIndex != playerIndex) {
          return;
        }
        if (!visitedStates.add(_meldPlayState(playerIndex))) return;
        continue;
      }

      if (extensionMove == null || !_applyExtension(extensionMove)) return;
      if (!visitedStates.add(_meldPlayState(playerIndex))) return;
    }
  }

  MeldSearchResult? _findNewMelds(int playerIndex) {
    final player = game.players[playerIndex];
    if (player.hand.length < 3) return null;
    final search = MeldSearch.findOptimalMelds(player.hand);
    return search.melds.isEmpty ? null : search;
  }

  bool _placeSearchMeld(int playerIndex, MeldSearchMeld candidate) {
    final player = game.players[playerIndex];
    final candidateIds = candidate.cards.map((card) => card.id).toSet();
    final indexes = <int>[];
    for (var index = 0; index < player.hand.length; index++) {
      if (candidateIds.contains(player.hand[index].id)) indexes.add(index);
    }
    if (indexes.length != candidate.cards.length) return false;

    final created = game.createMeldWithArrangement(
      indexes,
      Meld(
        cards: candidate.cards,
        jokerAssignments: candidate.jokerAssignments,
      ),
      selectedPoints: candidate.points,
    ).success;
    if (created) {
      onAction?.call(AiTurnAction(
        kind: AiTurnActionKind.newMeld,
        cardIds: candidate.cards.map((card) => card.id).toList(),
        ownerPlayerIndex: playerIndex,
        meldIndex: player.melds.length - 1,
        stateAfter: game.deepCopy(),
      ));
    }
    return created;
  }

  _AiExtensionMove? _findExtensionMove(int playerIndex) {
    final player = game.players[playerIndex];
    final naturalIndexes = [
      for (var index = 0; index < player.hand.length; index++)
        if (!player.hand[index].isJoker) index,
    ];
    final allIndexes = List<int>.generate(player.hand.length, (index) => index);
    final targets = <_AiTableTarget>[];

    for (final ownerIndex in _participatingOwnerIndexes()) {
      final owner = game.players[ownerIndex];
      for (var meldIndex = 0; meldIndex < owner.melds.length; meldIndex++) {
        final target = MeldTarget(
          ownerPlayerIndex: ownerIndex,
          meldIndex: meldIndex,
        );
        final existing = owner.melds[meldIndex];
        final maxAdditions = _maximumTableAdditions(existing, player.hand.length);
        if (maxAdditions > 0) {
          targets.add(_AiTableTarget(target, maxAdditions));
        }
      }
    }

    // A one-meld win must take priority over a move selected by other
    // preferences. Only the complete hand, with no recovered card left over,
    // can empty the hand through one table extension.
    for (final tableTarget in targets) {
      if (allIndexes.length > tableTarget.maxAdditions) continue;
      final move = _resolveExtension(tableTarget.target, allIndexes, player);
      if (move?.emptiesHand == true) return move;
    }

    for (final tableTarget in targets) {
      final maxNaturalAdditions = min(
        tableTarget.maxAdditions,
        naturalIndexes.length,
      );
      for (var size = 1; size <= maxNaturalAdditions; size++) {
        for (final indexes in _combinations(naturalIndexes, size)) {
          final move = _resolveExtension(tableTarget.target, indexes, player);
          if (move != null) return move;
        }
      }
    }

    if (!player.hand.any((card) => card.isJoker)) return null;
    for (final tableTarget in targets) {
      for (var size = 1; size <= tableTarget.maxAdditions; size++) {
        for (final indexes in _combinations(allIndexes, size)) {
          if (!indexes.any((index) => player.hand[index].isJoker)) continue;
          final move = _resolveExtension(tableTarget.target, indexes, player);
          if (move != null) return move;
        }
      }
    }
    return null;
  }

  int _maximumTableAdditions(Meld existing, int handCount) {
    final existingJokerCount = existing.cards.where((card) => card.isJoker).length;
    final maxGroupAdditions = RabinoRules.resolveGroupMeld(
      existing,
      existingAssignments: existing.jokerAssignments,
    ).isValid
        ? 4 - existing.cards.length + existingJokerCount
        : 0;
    final maxRunAdditions = RabinoRules.resolveRunMeld(
      existing,
      existingAssignments: existing.jokerAssignments,
    ).isValid
        ? 14 - existing.cards.length + existingJokerCount
        : 0;
    final legalMaximum = maxGroupAdditions > maxRunAdditions
        ? maxGroupAdditions
        : maxRunAdditions;
    return legalMaximum < handCount ? legalMaximum : handCount;
  }

  _AiExtensionMove? _resolveExtension(
    MeldTarget target,
    List<int> indexes,
    Player player,
  ) {
    final result = game.resolveTableMeldAddition(target, indexes);
    if (result == null || result.alternatives.isEmpty) return null;
    final alternatives = List<MeldAdditionAlternative>.of(result.alternatives)
      ..sort((first, second) =>
          second.retrievedJokers.length.compareTo(first.retrievedJokers.length));
    _AiExtensionMove? firstJokerRecovery;
    _AiExtensionMove? firstOrdinaryMove;
    for (final alternative in alternatives) {
      final handCountAfter = player.hand.length - indexes.length +
          alternative.retrievedJokers.length;
      final move = _AiExtensionMove(
        target: target,
        handIndexes: List<int>.of(indexes),
        alternative: alternative,
        emptiesHand: handCountAfter == 0,
        usesJoker: indexes.any((index) => player.hand[index].isJoker),
      );
      if (move.emptiesHand) return move;
      if (alternative.retrievedJokers.isNotEmpty) {
        firstJokerRecovery ??= move;
      } else {
        firstOrdinaryMove ??= move;
      }
    }
    return firstJokerRecovery ?? firstOrdinaryMove;
  }

  bool _applyExtension(_AiExtensionMove move) {
    final player = game.players[game.currentPlayerIndex];
    final addedIds = move.handIndexes.map((index) => player.hand[index].id).toList();
    final recoveredIds = move.alternative.retrievedJokers
        .map((card) => card.id)
        .toList();
    final applied = game.applyTableMeldAddition(
      move.target,
      move.handIndexes,
      move.alternative,
    );
    if (applied) {
      onAction?.call(AiTurnAction(
        kind: AiTurnActionKind.meldExtension,
        cardIds: addedIds,
        recoveredJokerIds: recoveredIds,
        ownerPlayerIndex: move.target.ownerPlayerIndex,
        meldIndex: move.target.meldIndex,
        stateAfter: game.deepCopy(),
      ));
    }
    return applied;
  }

  Iterable<int> _participatingOwnerIndexes() sync* {
    for (var index = 0; index < game.players.length; index++) {
      if (game.players[index].isParticipating) yield index;
    }
  }

  Iterable<List<int>> _combinations(List<int> indexes, int count) sync* {
    if (count < 1 || count > indexes.length) return;
    yield* _buildCombinations(indexes, count, 0, <int>[]);
  }

  Iterable<List<int>> _buildCombinations(
    List<int> indexes,
    int count,
    int start,
    List<int> selected,
  ) sync* {
    if (selected.length == count) {
      yield List<int>.of(selected);
      return;
    }
    final remaining = count - selected.length;
    for (var position = start; position <= indexes.length - remaining; position++) {
      selected.add(indexes[position]);
      yield* _buildCombinations(indexes, count, position + 1, selected);
      selected.removeLast();
    }
  }

  String _meldPlayState(int playerIndex) {
    final parts = <String>[
      'phase:${game.phase.index}',
      'player:$playerIndex',
      'hand:${game.players[playerIndex].hand.map((card) => card.id).join(',')}',
    ];
    for (var ownerIndex = 0; ownerIndex < game.players.length; ownerIndex++) {
      final owner = game.players[ownerIndex];
      for (var meldIndex = 0; meldIndex < owner.melds.length; meldIndex++) {
        final meld = owner.melds[meldIndex];
        final assignments = meld.jokerAssignments.entries.toList()
          ..sort((first, second) => first.key.compareTo(second.key));
        parts.add('$ownerIndex/$meldIndex:${meld.cards.map((card) => card.id).join(',')}'
            ':${assignments.map((entry) => '${entry.key}=${entry.value.rank}@${entry.value.suit?.index}').join(',')}');
      }
    }
    return parts.join('|');
  }

  bool _topDiscardUsedBySelectedPlan(int playerIndex) {
    if (!game.canDraw() || game.discardPile.isEmpty) return false;
    final preview = game.deepCopy();
    final discardId = preview.discardPile.last.id;
    if (preview.tryDrawFromDiscard() != DiscardPickupResult.pickedUp) return false;

    final previewAi = AiService(game: preview);
    previewAi._openIfPossible(playerIndex);
    if (preview.players.any((player) =>
        player.melds.any((meld) => meld.cards.any((card) => card.id == discardId)))) {
      return true;
    }
    if (preview.phase != GamePhase.playing ||
        preview.currentPlayerIndex != playerIndex ||
        (!preview.players[playerIndex].hasOpened &&
            preview.players[playerIndex].openingState == OpeningState.inProgress)) {
      return false;
    }
    previewAi._playMeldsUntilBlocked(playerIndex);
    return preview.players.any((player) =>
        player.melds.any((meld) => meld.cards.any((card) => card.id == discardId)));
  }

  void _openIfPossible(int playerIndex) {
    final player = game.players[playerIndex];
    if (player.hasOpened || game.phase != GamePhase.playing) return;

    final opening = MeldSearch.findOpening(
      player.hand,
      pointsAlreadyCommitted: player.openingState == OpeningState.inProgress
          ? player.openingPoints
          : 0,
    );
    if (opening.openingPossible != true) return;

    for (final candidate in opening.melds) {
      if (game.phase != GamePhase.playing ||
          game.currentPlayerIndex != playerIndex) {
        return;
      }
      final cardIds = candidate.cards.map((card) => card.id).toSet();
      final indexes = <int>[];
      for (var index = 0; index < player.hand.length; index++) {
        if (cardIds.contains(player.hand[index].id)) indexes.add(index);
      }
      if (indexes.length != candidate.cards.length) return;

      if (!game.createMeldWithArrangement(
        indexes,
        Meld(
          cards: candidate.cards,
          jokerAssignments: candidate.jokerAssignments,
        ),
        selectedPoints: candidate.points,
      ).success) {
        return;
      }
      onAction?.call(AiTurnAction(
        kind: AiTurnActionKind.newMeld,
        cardIds: candidate.cards.map((card) => card.id).toList(),
        ownerPlayerIndex: playerIndex,
        meldIndex: player.melds.length - 1,
        stateAfter: game.deepCopy(),
      ));
    }
  }
}

class _AiExtensionMove {
  final MeldTarget target;
  final List<int> handIndexes;
  final MeldAdditionAlternative alternative;
  final bool emptiesHand;
  final bool usesJoker;

  const _AiExtensionMove({
    required this.target,
    required this.handIndexes,
    required this.alternative,
    required this.emptiesHand,
    required this.usesJoker,
  });
}

class _AiTableTarget {
  final MeldTarget target;
  final int maxAdditions;

  const _AiTableTarget(this.target, this.maxAdditions);
}

class _NaturalPair {
  final int firstIndex;
  final int secondIndex;
  final int value;
  final List<int> availableIndexes;

  const _NaturalPair({
    required this.firstIndex,
    required this.secondIndex,
    required this.value,
    required this.availableIndexes,
  });
}

class _PairMatching {
  final List<_NaturalPair> pairs;
  final List<int> unmatchedIndexes;

  const _PairMatching({
    required this.pairs,
    required this.unmatchedIndexes,
  });
}
