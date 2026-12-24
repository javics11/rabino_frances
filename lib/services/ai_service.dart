import 'dart:math';

import '../models/game.dart';
import '../models/game_state.dart';
import '../models/meld.dart';
import '../models/player.dart';
import '../rules/meld_search.dart';
import '../rules/rabino_rules.dart';

class AiService {
  final Game game;

  AiService({required this.game});

  void playTurn() {
    if (game.phase != GamePhase.playing) return;
    final playerIndex = game.currentPlayerIndex;
    final player = game.currentPlayer;

    if (!game.hasDrawnThisTurn) {
      var drewFromDiscard = false;
      if (game.canDraw() &&
          game.discardPile.isNotEmpty &&
          (!player.hasOpened || _topDiscardCanHelpOpenedPlayer())) {
        drewFromDiscard = game.tryDrawFromDiscard() ==
            DiscardPickupResult.pickedUp;
      }
      if (!drewFromDiscard && !game.drawCard()) return;
    }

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

    final random = Random();
    final index = random.nextInt(game.currentPlayer.hand.length);

    game.discardCard(index);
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

    return game.createMeldWithArrangement(
      indexes,
      Meld(
        cards: candidate.cards,
        jokerAssignments: candidate.jokerAssignments,
      ),
      selectedPoints: candidate.points,
    ).success;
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

  bool _applyExtension(_AiExtensionMove move) => game.applyTableMeldAddition(
        move.target,
        move.handIndexes,
        move.alternative,
      );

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

  bool _topDiscardCanHelpOpenedPlayer() {
    if (!game.canDraw() || game.discardPile.isEmpty) return false;
    final player = game.currentPlayer;
    final discard = game.discardPile.last;

    // A new meld must contain the discard and at least two cards from hand.
    for (var first = 0; first < player.hand.length; first++) {
      for (var second = first + 1; second < player.hand.length; second++) {
        final arrangement = RabinoRules.arrangeNewMeld([
          player.hand[first],
          player.hand[second],
          discard,
        ]);
        if (arrangement.isUnique) return true;
      }
    }

    for (final owner in game.players) {
      if (!owner.isParticipating) continue;
      for (final meld in owner.melds) {
        if (RabinoRules.resolveAddCardsToMeld(meld, [discard]).isValid) {
          return true;
        }
      }
    }
    return false;
  }

  void _openIfPossible(int playerIndex) {
    final player = game.players[playerIndex];
    if (player.hasOpened || game.phase != GamePhase.playing) return;

    final opening = MeldSearch.findOpening(player.hand);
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
