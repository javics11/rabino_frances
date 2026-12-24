import 'dart:math';

import '../models/game.dart';
import '../models/game_state.dart';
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

    if (game.currentPlayer.hand.isEmpty) {
      return;
    }

    final random = Random();
    final index = random.nextInt(game.currentPlayer.hand.length);

    game.discardCard(index);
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

    for (final meld in player.melds) {
      if (RabinoRules.resolveAddCardsToMeld(meld, [discard]).isValid) {
        return true;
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

      final cardsById = {
        for (final card in player.hand) card.id: card,
      };
      final originalCardsAtIndexes = [
        for (final index in indexes) player.hand[index],
      ];
      final orderedCandidateCards = [
        for (final card in candidate.cards) cardsById[card.id]!,
      ];
      for (var position = 0; position < indexes.length; position++) {
        player.hand[indexes[position]] = orderedCandidateCards[position];
      }

      if (!game.createMeld(indexes)) {
        for (var position = 0; position < indexes.length; position++) {
          player.hand[indexes[position]] = originalCardsAtIndexes[position];
        }
        return;
      }
    }
  }
}
