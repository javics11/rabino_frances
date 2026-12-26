import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/screens/game_screen.dart';
import 'package:rabino_frances/screens/scoreboard_screen.dart';
import 'package:rabino_frances/services/game_factory.dart';
import 'package:rabino_frances/services/game_persistence.dart';

Game rejoinedScoreboardGame() {
  final game = Game(
    deck: Deck(),
    players: [Player('Javier'), Player('Evaristo'), Player('Esperanza')],
  )
    ..phase = GamePhase.readyForNextMatch
    ..matchNumber = 5
    ..currentPlayerIndex = 2;
  game.matchHistory.addAll([
    MatchResult(
      matchNumber: 4,
      dealerIndex: 0,
      startingPlayerIndex: 1,
      closingPlayerIndex: 1,
      penaltyPoints: const {0: 111, 1: 0, 2: 16},
      accumulatedPoints: const {0: 251, 1: 55, 2: 16},
    ),
    MatchResult(
      matchNumber: 5,
      dealerIndex: 1,
      startingPlayerIndex: 2,
      closingPlayerIndex: 2,
      penaltyPoints: const {0: 47, 1: 8, 2: 23},
      accumulatedPoints: const {0: 108, 1: 63, 2: 39},
    ),
  ]);
  game.rejoiningHistory.add(const RejoiningEvent(
    eventId: 1,
    playerIndex: 0,
    matchNumber: 4,
    closingPlayerIndex: 1,
    adjustedScore: 61,
  ));
  game.players[0]
    ..accumulatedPoints = 108
    ..rejoiningCount = 1;
  game.players[1].accumulatedPoints = 63;
  game.players[2].accumulatedPoints = 39;
  return game;
}

Game longScoreboardGame({
  required GamePhase phase,
  int playerCount = 4,
}) {
  final players = [
    for (var index = 0; index < playerCount; index++) Player('Jugador $index'),
  ];
  final game = Game(deck: Deck(), players: players)
    ..phase = phase
    ..matchNumber = 30
    ..dealerIndex = 2 % playerCount
    ..currentPlayerIndex = 0;
  game.matchHistory.addAll([
    for (var round = 1; round <= 30; round++)
      MatchResult(
        matchNumber: round,
        dealerIndex: round % playerCount,
        startingPlayerIndex: (round + 1) % playerCount,
        closingPlayerIndex: round % playerCount,
        penaltyPoints: {
          for (var playerIndex = 0; playerIndex < playerCount; playerIndex++)
            playerIndex: (round + playerIndex) % 40,
        },
        accumulatedPoints: {
          for (var playerIndex = 0; playerIndex < playerCount; playerIndex++)
            playerIndex: round * 10 + playerIndex,
        },
      ),
  ]);
  game.rejoiningHistory.addAll([
    for (final (eventId, round, playerIndex) in const [
      (1, 5, 0),
      (2, 17, 2),
      (3, 29, 3),
    ])
      RejoiningEvent(
        eventId: eventId,
        playerIndex: playerIndex % playerCount,
        matchNumber: round,
        closingPlayerIndex: round % playerCount,
        adjustedScore: 40 + eventId,
      ),
  ]);
  return game;
}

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

  testWidgets('rejoining reset is shown between original and next round scores',
      (tester) async {
    final game = rejoinedScoreboardGame();

    await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: game)));

    final resetRow = find.byKey(const ValueKey('scoreboard-rejoining-reset-4'));
    final resetCell = find.byKey(
      const ValueKey('scoreboard-rejoining-reset-player-4-0'),
    );
    expect(find.text('111'), findsOneWidget);
    expect(find.text('251'), findsOneWidget);
    expect(find.text('47'), findsOneWidget);
    expect(find.text('108'), findsOneWidget);
    expect(
      find.descendant(of: resetCell, matching: find.text('')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: resetCell, matching: find.text('61')),
      findsOneWidget,
    );
    expect(find.text('Reenganche'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('scoreboard-table')),
        matching: find.textContaining('Reenganche'),
      ),
      findsNothing,
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('scoreboard-round-4'))).dy,
      lessThan(tester.getTopLeft(resetRow).dy),
    );
    expect(
      tester.getTopLeft(resetRow).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('scoreboard-round-5'))).dy),
    );
    expect(game.matchHistory, hasLength(2));
    expect(game.players.map((player) => player.accumulatedPoints), [108, 63, 39]);
  });

  testWidgets('rejoining separator is thick only under the affected player',
      (tester) async {
    final game = rejoinedScoreboardGame();

    await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: game)));

    final affected = tester.widget<Container>(find.byKey(
      const ValueKey('scoreboard-round-player-4-0'),
    ));
    final unaffected = tester.widget<Container>(find.byKey(
      const ValueKey('scoreboard-round-player-4-1'),
    ));
    expect((affected.decoration! as BoxDecoration).border!.bottom.width, 3);
    expect((unaffected.decoration! as BoxDecoration).border!.bottom.width, 1);
    final resetRow = tester.widget<Container>(find.byKey(
      const ValueKey('scoreboard-rejoining-reset-4'),
    ));
    expect((resetRow.decoration! as BoxDecoration).border!.bottom.width, 1);
  });

  testWidgets('multiple rejoining events share rows and keep their own history',
      (tester) async {
    final game = Game(
      deck: Deck(),
      players: [
        Player('Javier'),
        Player('Evaristo'),
        Player('Esperanza'),
        Player('Lucía'),
      ],
    )..currentPlayerIndex = 3;
    game.matchHistory.addAll([
      for (var round = 1; round <= 3; round++)
        MatchResult(
          matchNumber: round,
          dealerIndex: 0,
          startingPlayerIndex: 1,
          closingPlayerIndex: round == 1 ? 1 : (round == 2 ? 0 : 2),
          penaltyPoints: const {0: 1, 1: 0, 2: 2, 3: 3},
          accumulatedPoints: {0: round, 1: 10 + round, 2: 20 + round, 3: 30 + round},
        ),
    ]);
    game.rejoiningHistory.addAll(const [
      RejoiningEvent(
        eventId: 1,
        playerIndex: 0,
        matchNumber: 1,
        closingPlayerIndex: 1,
        adjustedScore: 51,
      ),
      RejoiningEvent(
        eventId: 2,
        playerIndex: 2,
        matchNumber: 1,
        closingPlayerIndex: 1,
        adjustedScore: 61,
      ),
      RejoiningEvent(
        eventId: 3,
        playerIndex: 3,
        matchNumber: 2,
        closingPlayerIndex: 0,
        adjustedScore: 42,
      ),
      RejoiningEvent(
        eventId: 4,
        playerIndex: 0,
        matchNumber: 3,
        closingPlayerIndex: 2,
        adjustedScore: 25,
      ),
    ]);

    await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: game)));

    expect(find.byKey(const ValueKey('scoreboard-rejoining-reset-1')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('scoreboard-rejoining-reset-3')),
        findsOneWidget);
    expect(find.text('51'), findsOneWidget);
    expect(find.text('61'), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    final otherPlayerResetCell = find.byKey(
      const ValueKey('scoreboard-rejoining-reset-player-1-1'),
    );
    final otherPlayerResetTexts = tester.widgetList<Text>(
      find.descendant(of: otherPlayerResetCell, matching: find.byType(Text)),
    );
    expect(otherPlayerResetTexts, hasLength(2));
    expect(otherPlayerResetTexts.map((text) => text.data), everyElement(isEmpty));
    expect(
      find.text('Ronda 1: Javier se reengancha con 51 puntos tras la ronda cerrada por Evaristo.'),
      findsOneWidget,
    );
    expect(
      find.text('Ronda 1: Esperanza se reengancha con 61 puntos tras la ronda cerrada por Evaristo.'),
      findsOneWidget,
    );
    expect(
      find.text('Ronda 3: Javier se reengancha con 25 puntos tras la ronda cerrada por Esperanza.'),
      findsOneWidget,
    );
    expect(
      find.text('Ronda 2: Lucía se reengancha con 42 puntos tras la ronda cerrada por Javier.'),
      findsOneWidget,
    );
    final roundOneY = tester.getTopLeft(
      find.byKey(const ValueKey('scoreboard-round-1')),
    ).dy;
    final resetOneY = tester.getTopLeft(
      find.byKey(const ValueKey('scoreboard-rejoining-reset-1')),
    ).dy;
    final roundTwoY = tester.getTopLeft(
      find.byKey(const ValueKey('scoreboard-round-2')),
    ).dy;
    expect(roundOneY, lessThan(resetOneY));
    expect(resetOneY, lessThan(roundTwoY));
  });

  testWidgets('unknown historical closer uses the shorter rejoining wording',
      (tester) async {
    final game = GameFactory.createNewGame(playerCount: 3);
    game.rejoiningHistory.add(const RejoiningEvent(
      eventId: 9,
      playerIndex: 0,
      matchNumber: 9,
      closingPlayerIndex: 2,
      adjustedScore: 17,
    ));

    await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: game)));

    expect(
      find.text('Ronda 9: You se reengancha con 17 puntos.'),
      findsOneWidget,
    );
    expect(find.textContaining('cerrada por'), findsNothing);
  });

  testWidgets('saved rejoining history restores one reset display and closer',
      (tester) async {
    final game = rejoinedScoreboardGame();
    final persistence = InMemoryGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();
    expect(restored, isNotNull);

    await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: restored!)));

    expect(find.byKey(const ValueKey('scoreboard-rejoining-reset-4')),
        findsOneWidget);
    expect(find.text('61'), findsOneWidget);
    expect(
      find.text('Ronda 4: Javier se reengancha con 61 puntos tras la ronda cerrada por Evaristo.'),
      findsOneWidget,
    );
    expect(restored.matchHistory, hasLength(2));
    expect(restored.rejoiningHistory, hasLength(1));
    expect(restored.matchHistory.first.penaltyPoints[0], 111);
    expect(restored.matchHistory.first.accumulatedPoints[0], 251);
    expect(restored.matchHistory.last.penaltyPoints[0], 47);
    expect(restored.matchHistory.last.accumulatedPoints[0], 108);
    expect(restored.players[0].accumulatedPoints, 108);
  });

  testWidgets('declined rejoining has no scoreboard reset display', (tester) async {
    final game = GameFactory.createNewGame(playerCount: 3);
    game.matchHistory.add(MatchResult(
      matchNumber: 1,
      dealerIndex: 0,
      startingPlayerIndex: 0,
      closingPlayerIndex: 0,
      penaltyPoints: const {0: 160, 1: 0, 2: 0},
      accumulatedPoints: const {0: 160, 1: 0, 2: 0},
    ));
    game.players[0].isParticipating = false;
    game.players[0].accumulatedPoints = 160;
    game.phase = GamePhase.gameFinished;

    await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: game)));

    expect(find.byKey(const ValueKey('scoreboard-rejoining-reset-1')),
        findsNothing);
    expect(game.rejoiningHistory, isEmpty);
    expect(game.players.map((player) => player.accumulatedPoints), [160, 0, 0]);
  });

  testWidgets('four-player rejoining history fits a narrow mobile viewport',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final game = GameFactory.createNewGame(playerCount: 4);
    game.matchHistory.add(MatchResult(
      matchNumber: 1,
      dealerIndex: 0,
      startingPlayerIndex: 0,
      closingPlayerIndex: 1,
      penaltyPoints: const {0: 12, 1: 0, 2: 17, 3: 21},
      accumulatedPoints: const {0: 12, 1: 0, 2: 17, 3: 21},
    ));
    game.rejoiningHistory.add(const RejoiningEvent(
      eventId: 1,
      playerIndex: 3,
      matchNumber: 1,
      closingPlayerIndex: 1,
      adjustedScore: 61,
    ));

    await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: game)));

    final table = tester.getSize(find.byKey(const ValueKey('scoreboard-table')));
    expect(table.width, lessThanOrEqualTo(288));
    expect(find.textContaining('cerrada por'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('standalone long scoreboard scrolls through rounds and history',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final game = longScoreboardGame(phase: GamePhase.gameFinished);

    await tester.pumpWidget(MaterialApp(home: ScoreboardScreen(game: game)));

    final scrollable = find.descendant(
      of: find.byKey(const ValueKey('scoreboard-scroll-view')),
      matching: find.byType(Scrollable),
    );
    expect(scrollable, findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('scoreboard-round-30')),
      120,
      scrollable: scrollable,
    );
    expect(find.byKey(const ValueKey('scoreboard-round-30')).hitTestable(),
        findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('scoreboard-rejoining-reset-29')),
      120,
      scrollable: scrollable,
    );
    expect(find.byKey(const ValueKey('scoreboard-rejoining-reset-29')),
        findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('scoreboard-rejoining-section-3')),
      120,
      scrollable: scrollable,
    );
    expect(find.byKey(const ValueKey('scoreboard-rejoining-section-3')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long round overlay scrolls while next-round action stays visible',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final game = longScoreboardGame(phase: GamePhase.readyForNextMatch);

    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.pump();
    await tester.pump();

    final scrollable = find.descendant(
      of: find.byKey(const ValueKey('scoreboard-scroll-view')),
      matching: find.byType(Scrollable),
    );
    expect(scrollable, findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('scoreboard-round-30')),
      120,
      scrollable: scrollable,
    );
    final nextRound = find.byKey(const ValueKey('scoreboard-next-match-button'));
    expect(nextRound.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(nextRound);
    await tester.pump();
    expect(game.phase, GamePhase.playing);
    expect(find.byKey(const ValueKey('scoreboard-scroll-view')), findsNothing);
  });

  testWidgets('final long scoreboard keeps menu action outside its scroll area',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final game = longScoreboardGame(phase: GamePhase.gameFinished);

    await tester.pumpWidget(MaterialApp(
      home: GameScreen(
        game: game,
        persistence: InMemoryGamePersistence(),
      ),
    ));
    await tester.pump();

    final scrollable = find.descendant(
      of: find.byKey(const ValueKey('scoreboard-scroll-view')),
      matching: find.byType(Scrollable),
    );
    expect(scrollable, findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('scoreboard-round-30')),
      120,
      scrollable: scrollable,
    );
    expect(
      find.byKey(const ValueKey('scoreboard-finished-menu-button')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('menu scoreboard can be closed after scrolling long history',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final game = longScoreboardGame(phase: GamePhase.playing);

    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.tap(find.byKey(const ValueKey('options-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('scoreboard-menu-item')));
    await tester.pumpAndSettle();

    final scrollable = find.descendant(
      of: find.byKey(const ValueKey('scoreboard-scroll-view')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('scoreboard-round-30')),
      120,
      scrollable: scrollable,
    );
    final close = find.byKey(const ValueKey('scoreboard-close-button'));
    expect(close.hitTestable(), findsOneWidget);
    await tester.tap(close);
    await tester.pump();

    expect(find.byKey(const ValueKey('scoreboard-scroll-view')), findsNothing);
    expect(game.phase, GamePhase.playing);
    expect(tester.takeException(), isNull);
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
