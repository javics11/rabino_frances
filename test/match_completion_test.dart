import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/services/game_service.dart';

CardModel card(int id, int rank) =>
    CardModel(id: id, rank: rank, suit: SpanishSuit.bastos);

Game openedGame() {
  final game = Game(deck: Deck(), players: [Player('P'), Player('A')]);
  game.currentPlayer.hasOpened = true;
  game.currentPlayer.openingState = OpeningState.completed;
  game.hasDrawnThisTurn = true;
  return game;
}

void expectFinished(Game game) {
  expect(game.phase, anyOf(GamePhase.readyForNextMatch, GamePhase.gameFinished));
  expect(game.matchHistory, hasLength(1));
  expect(game.matchHistory.single.closingPlayerIndex, game.currentPlayerIndex);
  expect(game.matchHistory.single.dealerIndex, game.dealerIndex);
  expect(game.matchHistory.single.startingPlayerIndex, game.startingPlayerIndex);
  expect(game.matchHistory.single.penaltyPoints.keys, containsAll([0, 1]));
  expect(game.matchHistory.single.accumulatedPoints.keys, containsAll([0, 1]));
}

void main() {
  test('creating a valid meld finishes the match exactly once', () {
    final game = openedGame();
    game.currentPlayer.hand.addAll([card(1, 4), card(2, 5), card(3, 6)]);

    expect(game.createMeld([0, 1, 2]), isTrue);
    expectFinished(game);
    expect(game.createMeld([0, 1, 2]), isFalse);
    expect(game.matchHistory, hasLength(1));
  });

  test('adding cards to an existing meld finishes the match', () {
    final game = openedGame();
    game.currentPlayer.melds.add(
      Meld(cards: [card(10, 6), card(11, 5), card(12, 4)]),
    );
    game.currentPlayer.hand.add(card(13, 7));

    expect(
      game.addCardsToMeld(0, [0], insertionIndex: 0),
      isTrue,
    );
    expectFinished(game);
  });

  test('applying a unique meld alternative finishes the match', () {
    final game = openedGame();
    game.currentPlayer.melds.add(
      Meld(cards: [card(20, 6), card(21, 5), card(22, 4)]),
    );
    game.currentPlayer.hand.add(card(23, 7));
    final result = game.resolveAddCardsToMeld(0, [0]);
    expect(result, isNotNull);

    expect(game.applyMeldAddition(0, [0], result!.alternatives.single), isTrue);
    expectFinished(game);
  });

  test('extending another player meld with the final card finishes the match', () {
    final game = openedGame();
    game.players[1].melds.add(
      Meld(cards: [card(24, 7), card(25, 6), card(26, 5)]),
    );
    game.currentPlayer.hand.add(card(27, 8));
    final target = const MeldTarget(ownerPlayerIndex: 1, meldIndex: 0);
    final result = game.resolveTableMeldAddition(target, [0]);
    expect(result, isNotNull);

    expect(
      game.applyTableMeldAddition(target, [0], result!.alternatives.single),
      isTrue,
    );
    expectFinished(game);
    expect(game.players[1].melds.single.cards, hasLength(4));
  });

  test('discarding the final card finishes without advancing the turn', () {
    final game = openedGame();
    game.currentPlayer.hand.add(card(30, 9));
    final turnId = game.turnId;

    game.discardCard(0);

    expectFinished(game);
    expect(game.currentPlayerIndex, 0);
    expect(game.turnId, turnId);
    expect(game.discardPile.single.id, 30);
  });

  test('an incomplete opening cannot finish with an empty hand', () {
    final game = Game(deck: Deck(), players: [Player('P'), Player('A')]);
    game.hasDrawnThisTurn = true;
    game.currentPlayer.openingState = OpeningState.inProgress;
    game.currentPlayer.hand.addAll([card(40, 4), card(41, 5), card(42, 6)]);

    expect(game.createMeld([0, 1, 2]), isTrue);
    expect(game.phase, GamePhase.playing);
    expect(game.matchHistory, isEmpty);
  });

  test('an opening below 51 cannot finish with an empty hand', () {
    final game = Game(deck: Deck(), players: [Player('P'), Player('A')]);
    game.hasDrawnThisTurn = true;
    game.currentPlayer.hand.addAll([card(60, 4), card(61, 5), card(62, 6)]);

    expect(game.createMeld([0, 1, 2]), isTrue);
    expect(game.currentPlayer.openingPoints, 15);
    expect(game.phase, GamePhase.playing);
    expect(game.matchHistory, isEmpty);
  });

  test('an opening reaching 51 can finish with an empty hand', () {
    final game = Game(deck: Deck(), players: [Player('P'), Player('A')]);
    game.hasDrawnThisTurn = true;
    game.currentPlayer.hand.addAll([
      card(70, 10),
      card(71, 11),
      card(72, 12),
      card(73, 13),
      card(74, 1),
    ]);

    expect(game.createMeld([0, 1, 2, 3, 4]), isTrue);
    expect(game.currentPlayer.hasOpened, isTrue);
    expect(game.currentPlayer.openingPoints, 51);
    expectFinished(game);
  });

  test('gameplay mutations are rejected after match completion', () {
    final game = openedGame();
    game.currentPlayer.hand.addAll([card(50, 4), card(51, 5), card(52, 6)]);
    expect(game.createMeld([0, 1, 2]), isTrue);
    final discardCount = game.discardPile.length;

    game.hasDrawnThisTurn = true;
    expect(game.endTurn(), isFalse);
    game.discardCard(0);

    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.matchHistory, hasLength(1));
    expect(game.discardPile.length, discardCount);
  });

  test('GameService cannot undo after a closing action', () {
    final game = openedGame();
    game.currentPlayer.hand.addAll([card(80, 4), card(81, 5), card(82, 6)]);
    final service = GameService(game: game);

    expect(service.createMeld([0, 1, 2]), isTrue);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(service.canUndo, isFalse);
    expect(service.undo(), isFalse);
    expect(game.matchHistory, hasLength(1));
    expect(game.currentPlayer.hand, isEmpty);
  });

  test('GameService cannot undo in any post-round phase', () {
    for (final phase in [
      GamePhase.matchFinished,
      GamePhase.awaitingRejoinDecision,
      GamePhase.readyForNextMatch,
      GamePhase.gameFinished,
    ]) {
      final game = openedGame()..phase = phase;
      final service = GameService(game: game);
      expect(service.canUndo, isFalse);
      expect(service.undo(), isFalse);
    }
  });
}
