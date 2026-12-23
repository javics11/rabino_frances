import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/screens/scoreboard_screen.dart';
import 'package:rabino_frances/services/game_factory.dart';

void main() {
  void addRound(Game game) {
    game.matchHistory.add(MatchResult(
      matchNumber: game.matchHistory.length + 1,
      dealerIndex: 0,
      startingPlayerIndex: 0,
      closingPlayerIndex: 0,
      penaltyPoints: {for (var i = 0; i < game.players.length; i++) i: i},
      accumulatedPoints: {for (var i = 0; i < game.players.length; i++) i: i},
    ));
  }

  testWidgets('empty scoreboard is read-only and shows its empty state',
      (tester) async {
    final game = GameFactory.createInitialGame();
    final phase = game.phase;

    await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: game)));

    expect(find.text('Tabla de puntuaciones'), findsOneWidget);
    expect(find.byKey(const ValueKey('scoreboard-empty')), findsOneWidget);
    expect(find.text('Reenganches'), findsNothing);
    expect(find.byKey(const ValueKey('scoreboard-no-rejoinings')), findsNothing);
    expect(game.phase, phase);
    expect(game.matchHistory, isEmpty);
  });

  testWidgets('scoreboard renders historical values and current statuses',
      (tester) async {
    final game = GameFactory.createInitialGame();
    for (var round = 1; round <= 3; round++) {
      game.matchHistory.add(MatchResult(
        matchNumber: round,
        dealerIndex: 0,
        startingPlayerIndex: 0,
        closingPlayerIndex: 0,
        penaltyPoints: {0: 0, 1: 12 + round},
        accumulatedPoints: {0: 0, 1: 12 + round},
      ));
    }
    game.rejoiningHistory.add(const RejoiningEvent(
      eventId: 1,
      playerIndex: 1,
      matchNumber: 2,
      closingPlayerIndex: 0,
      adjustedScore: 7,
    ));
    game.players[1].isParticipating = false;

    await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: game)));

    expect(find.text('0'), findsWidgets);
    expect(find.text('13'), findsWidgets);
    expect(find.text('14'), findsWidgets);
    expect(find.text('15'), findsWidgets);
    expect(find.text('Evaristo'), findsOneWidget);
    expect(find.textContaining('Eliminado'), findsNothing);
    expect(find.byKey(const ValueKey('scoreboard-rejoining-section-1')), findsNothing);
    expect(find.textContaining('7 puntos'), findsNothing);
    expect(find.text('Reenganches'), findsNothing);
    expect(find.byKey(const ValueKey('scoreboard-no-rejoinings')), findsNothing);
    expect(find.text('Puntuaciones actuales'), findsNothing);

    final order = [
      find.byKey(const ValueKey('scoreboard-round-1')),
      find.byKey(const ValueKey('scoreboard-round-2')),
      find.byKey(const ValueKey('scoreboard-round-3')),
    ].map((finder) => tester.getTopLeft(finder).dy).toList();
    expect(order[0], lessThan(order[1]));
    expect(order[1], lessThan(order[2]));
  });

  testWidgets('scoreboard fits four players with responsive columns', (tester) async {
    final game = GameFactory.createNewGame(playerCount: 4);
    addRound(game);
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: game)));

    final table = tester.getSize(find.byKey(const ValueKey('scoreboard-table')));
    expect(table.width, lessThanOrEqualTo(328));
    expect(tester.takeException(), isNull);
  });

  for (final playerCount in [3, 4]) {
    testWidgets('$playerCount-player scoreboard displays rejoinings section',
        (tester) async {
      final game = GameFactory.createNewGame(playerCount: playerCount);
      addRound(game);
      await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: game)));

      expect(find.text('Reenganches'), findsOneWidget);
      expect(find.byKey(const ValueKey('scoreboard-no-rejoinings')), findsOneWidget);
    });
  }
}
