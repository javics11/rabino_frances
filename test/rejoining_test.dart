import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';

Game rejoiningGame(List<int> scores) {
  final players = [for (int index = 0; index < scores.length; index++) Player('P$index')];
  final game = Game(deck: Deck(), players: players)..hasDrawnThisTurn = true;
  for (int index = 0; index < scores.length; index++) {
    players[index].accumulatedPoints = scores[index];
  }
  players[0]
    ..hasOpened = true
    ..openingState = OpeningState.completed
    ..hand.addAll(const [
      CardModel(id: 800, rank: 4, suit: SpanishSuit.bastos),
      CardModel(id: 801, rank: 5, suit: SpanishSuit.bastos),
      CardModel(id: 802, rank: 6, suit: SpanishSuit.bastos),
    ]);
  return game;
}

void closeMatch(Game game) {
  expect(game.createMeld([0, 1, 2]), isTrue);
  expect(game.matchHistory, hasLength(1));
}

void main() {
  test('eligible AI players rejoin from the same safe-player snapshot', () {
    final game = rejoiningGame([100, 120, 160, 180]);

    closeMatch(game);

    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.players[2].accumulatedPoints, 120);
    expect(game.players[3].accumulatedPoints, 120);
    expect(game.players[2].rejoiningCount, 1);
    expect(game.players[3].rejoiningCount, 1);
    expect(game.rejoiningHistory, hasLength(2));
    expect(game.rejoiningHistory.map((event) => event.playerIndex), [2, 3]);
    expect(game.matchHistory.single.accumulatedPoints, {0: 100, 1: 120, 2: 160, 3: 180});
    expect(game.resolveCompletedMatch(), isFalse);
  });

  test('eligible human waits and can accept rejoining', () {
    final game = rejoiningGame([160, 100, 120]);

    closeMatch(game);

    expect(game.phase, GamePhase.awaitingRejoinDecision);
    expect(game.resolveHumanRejoining(true), isTrue);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.players[0].isParticipating, isTrue);
    expect(game.players[0].accumulatedPoints, 120);
    expect(game.players[0].rejoiningCount, 1);
    expect(game.rejoiningHistory.single.playerIndex, 0);
  });

  test('human decline ends the game without a rejoining event', () {
    final game = rejoiningGame([160, 100, 120]);

    closeMatch(game);

    expect(game.resolveHumanRejoining(false), isTrue);
    expect(game.phase, GamePhase.gameFinished);
    expect(game.players[0].isParticipating, isFalse);
    expect(game.rejoiningHistory, isEmpty);
    expect(game.winnerIndex, isNull);
  });

  test('a candidate with fewer than two safe others is eliminated', () {
    final game = rejoiningGame([160, 100]);

    closeMatch(game);

    expect(game.phase, GamePhase.gameFinished);
    expect(game.players[0].isParticipating, isFalse);
    expect(game.rejoiningHistory, isEmpty);
    expect(game.winnerIndex, 1);
  });

  test('two-player elimination threshold is strictly greater than 150', () {
    for (final score in [149, 150]) {
      final game = rejoiningGame([score, 0]);
      closeMatch(game);
      expect(game.phase, GamePhase.readyForNextMatch);
      expect(game.players[0].isParticipating, isTrue);
    }

    final eliminated = rejoiningGame([151, 0]);
    closeMatch(eliminated);
    expect(eliminated.phase, GamePhase.gameFinished);
    expect(eliminated.players[0].isParticipating, isFalse);
    expect(eliminated.winnerIndex, 1);
  });
}
