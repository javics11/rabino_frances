import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/services/game_factory.dart';
import 'package:rabino_frances/services/game_persistence.dart';
import 'package:rabino_frances/services/game_service.dart';

void main() {
  Game readyGame(int playerCount) {
    final game = GameFactory.createNewGame(playerCount: playerCount)
      ..phase = GamePhase.readyForNextMatch
      ..dealerIndex = 0;
    game.matchHistory.add(MatchResult(
      matchNumber: 1,
      dealerIndex: 0,
      startingPlayerIndex: 1,
      closingPlayerIndex: 1,
      penaltyPoints: {for (var i = 0; i < playerCount; i++) i: 0},
      accumulatedPoints: {for (var i = 0; i < playerCount; i++) i: 0},
    ));
    return game;
  }

  test('starts the next round with rotated dealer and starter', () {
    final game = readyGame(4);
    final previousHistory = List.of(game.matchHistory);

    expect(game.startNextMatch(), isTrue);
    expect(game.phase, GamePhase.playing);
    expect(game.dealerIndex, 1);
    expect(game.startingPlayerIndex, 2);
    expect(game.currentPlayerIndex, 2);
    expect(game.matchNumber, 2);
    expect(game.players[2].hand, hasLength(15));
    expect(game.hasDrawnThisTurn, isTrue);
    expect(game.players[0].hand, hasLength(14));
    expect(game.players[3].hand, hasLength(14));
    expect(game.matchHistory.length, previousHistory.length);
  });

  test('skips eliminated players when rotating dealer and starter', () {
    final game = readyGame(4)..players[1].isParticipating = false;

    expect(game.startNextMatch(), isTrue);
    expect(game.dealerIndex, 2);
    expect(game.startingPlayerIndex, 3);
    expect(game.players[1].hand, isEmpty);
    expect(game.players[0].hand, hasLength(14));
    expect(game.players[2].hand, hasLength(14));
    expect(game.players[3].hand, hasLength(15));
  });

  test('rotates from an eliminated previous dealer and wraps around', () {
    final game = readyGame(4)
      ..dealerIndex = 3
      ..players[3].isParticipating = false
      ..players[0].isParticipating = false;

    expect(game.startNextMatch(), isTrue);
    expect(game.dealerIndex, 1);
    expect(game.startingPlayerIndex, 2);
  });

  test('rejects next-round transition outside ready phase without mutation', () {
    final game = readyGame(3)..phase = GamePhase.playing;
    final matchNumber = game.matchNumber;
    final dealer = game.dealerIndex;

    expect(game.startNextMatch(), isFalse);
    expect(game.matchNumber, matchNumber);
    expect(game.dealerIndex, dealer);
  });

  test('rejects all terminal or unresolved phases and too few players', () {
    for (final phase in [
      GamePhase.matchFinished,
      GamePhase.awaitingRejoinDecision,
      GamePhase.gameFinished,
    ]) {
      final game = readyGame(3)..phase = phase;
      final snapshot = game.deepCopy();
      expect(game.startNextMatch(), isFalse);
      expect(game.matchNumber, snapshot.matchNumber);
      expect(game.dealerIndex, snapshot.dealerIndex);
      expect(game.players.map((player) => player.hand.length),
          snapshot.players.map((player) => player.hand.length));
    }

    final game = readyGame(3)
      ..players[1].isParticipating = false
      ..players[2].isParticipating = false;
    expect(game.startNextMatch(), isFalse);
    expect(game.matchNumber, 1);
  });

  test('preserves partida state and creates a complete unique new deal', () {
    final game = readyGame(4)
      ..players[0].accumulatedPoints = 23
      ..players[1].rejoiningCount = 2
      ..players[3].isParticipating = false;
    final names = game.players.map((player) => player.name).toList();
    final history = game.matchHistory.single;

    expect(game.startNextMatch(), isTrue);

    final allCards = [
      ...game.deck.cards,
      ...game.discardPile,
      for (final player in game.players) ...player.hand,
    ];
    expect(allCards, hasLength(108));
    expect(allCards.map((card) => card.id).toSet(), hasLength(108));
    expect(game.deck.cards, hasLength(108 - (14 * 3) - 1));
    expect(game.players.map((player) => player.name), names);
    expect(game.players[0].accumulatedPoints, 23);
    expect(game.players[1].rejoiningCount, 2);
    expect(game.players[3].isParticipating, isFalse);
    expect(game.matchHistory.single, same(history));
    expect(game.players[0].openingState, OpeningState.notStarted);
    expect(game.openingAttemptSnapshot, isNull);
    expect(game.discardPile, isEmpty);
  });

  test('persists the started next round and previous history', () async {
    SharedPreferences.setMockInitialValues({});
    final game = readyGame(3);
    expect(game.startNextMatch(), isTrue);

    const persistence = SharedPreferencesGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();

    expect(restored, isNotNull);
    expect(restored!.matchNumber, 2);
    expect(restored.phase, GamePhase.playing);
    expect(restored.dealerIndex, game.dealerIndex);
    expect(restored.startingPlayerIndex, game.startingPlayerIndex);
    expect(restored.currentPlayerIndex, game.currentPlayerIndex);
    expect(restored.hasDrawnThisTurn, isTrue);
    expect(restored.matchHistory, hasLength(1));
    expect(restored.players.map((player) => player.name),
        game.players.map((player) => player.name));
  });

  test('service starts next round and clears prior undo history', () {
    final game = readyGame(2);
    final service = GameService(game: game);
    expect(service.startNextMatch(), isTrue);
    expect(service.canUndo, isFalse);
    expect(game.phase, GamePhase.playing);
  });
}
