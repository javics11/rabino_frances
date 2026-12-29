import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/screens/game_screen.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/services/ai_service.dart';

Game pendingRejoiningGame() {
  final game = Game(
    deck: Deck(),
    players: [Player('You'), Player('Evaristo'), Player('Esperanza')],
  )
    ..phase = GamePhase.awaitingRejoinDecision
    ..matchNumber = 2;
  game.matchHistory.add(MatchResult(
    matchNumber: 2,
    dealerIndex: 1,
    startingPlayerIndex: 2,
    closingPlayerIndex: 1,
    penaltyPoints: const {0: 160, 1: 0, 2: 140},
    accumulatedPoints: const {0: 160, 1: 100, 2: 140},
  ));
  game.players[0].accumulatedPoints = 160;
  game.players[1].accumulatedPoints = 100;
  game.players[2].accumulatedPoints = 140;
  return game;
}

void main() {
  testWidgets('pending human rejoining decision is visible with model score',
      (tester) async {
    final game = pendingRejoiningGame();

    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));

    expect(find.byKey(const ValueKey('human-rejoining-title')), findsOneWidget);
    expect(find.text('¿Quieres reengancharte?'), findsOneWidget);
    expect(find.text('Tu puntuación actual: 160 puntos'), findsOneWidget);
    expect(find.text('Puntuación al reengancharte: 140 puntos'), findsOneWidget);
    expect(find.text('Sí'), findsOneWidget);
    expect(find.text('No'), findsOneWidget);
    expect(find.byKey(const ValueKey('accept-human-rejoining')), findsOneWidget);
    expect(find.byKey(const ValueKey('decline-human-rejoining')), findsOneWidget);
  });

  testWidgets('rejoining dialog fits a narrow mobile viewport with larger text',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    final game = pendingRejoiningGame();

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: GameScreen(game: game),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Tu puntuación actual: 160 puntos'), findsOneWidget);
    expect(find.text('Puntuación al reengancharte: 140 puntos'), findsOneWidget);

    final accept = find.byKey(const ValueKey('accept-human-rejoining'));
    final decline = find.byKey(const ValueKey('decline-human-rejoining'));
    expect(accept, findsOneWidget);
    expect(decline, findsOneWidget);
    await tester.ensureVisible(accept);
    await tester.pump();
    expect(accept.hitTestable(), findsOneWidget);
    await tester.ensureVisible(decline);
    await tester.pump();
    expect(decline.hitTestable(), findsOneWidget);

    await tester.tap(accept);
    await tester.pump();
    expect(game.players.first.isParticipating, isTrue);
    expect(game.players.first.rejoiningCount, 1);
    expect(find.byKey(const ValueKey('human-rejoining-title')), findsNothing);
  });

  testWidgets('rejoining dialog fits a narrow mobile viewport at normal text',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;

    await tester.pumpWidget(
      MaterialApp(home: GameScreen(game: pendingRejoiningGame())),
    );

    expect(
      tester.takeException(),
      isNull,
      reason: 'Unexpected error in narrow normal-text rejoining layout:\n'
          'see the captured Flutter test output for details',
    );
    final accept = find.byKey(const ValueKey('accept-human-rejoining'));
    final decline = find.byKey(const ValueKey('decline-human-rejoining'));
    expect(accept.hitTestable(), findsOneWidget);
    expect(decline.hitTestable(), findsOneWidget);
  });

  testWidgets('rejoining dialog keeps both actions side by side on a typical phone',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final game = pendingRejoiningGame();

    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));

    final acceptRect = tester.getRect(
      find.byKey(const ValueKey('accept-human-rejoining')),
    );
    final declineRect = tester.getRect(
      find.byKey(const ValueKey('decline-human-rejoining')),
    );
    expect(acceptRect.center.dy, closeTo(declineRect.center.dy, 0.1));
    expect(acceptRect.left, greaterThanOrEqualTo(0));
    expect(declineRect.right, lessThanOrEqualTo(390));
    expect(tester.takeException(), isNull);
  });

  testWidgets('accepting rejoining uses the existing model transition once',
      (tester) async {
    final game = pendingRejoiningGame();
    final historicalResult = game.matchHistory.single;

    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.tap(find.byKey(const ValueKey('accept-human-rejoining')));
    await tester.pump();

    expect(game.players.first.isParticipating, isTrue);
    expect(game.players.first.accumulatedPoints, 140);
    expect(game.players.first.rejoiningCount, 1);
    expect(game.rejoiningHistory, hasLength(1));
    expect(game.rejoiningHistory.single.playerIndex, 0);
    expect(game.rejoiningHistory.single.matchNumber, 2);
    expect(game.rejoiningHistory.single.adjustedScore, 140);
    expect(game.matchHistory.single, same(historicalResult));
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(find.byKey(const ValueKey('human-rejoining-title')), findsNothing);
  });

  testWidgets('a later human rejoining decision is enabled on the same screen',
      (tester) async {
    final game = pendingRejoiningGame()..dealerIndex = 2;

    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.tap(find.byKey(const ValueKey('accept-human-rejoining')));
    await tester.pump();

    expect(game.phase, GamePhase.playing);
    expect(find.byType(GameScreen), findsOneWidget);

    // Prepare the AI starter's hand for a deterministic real AI closing turn.
    // The screen instance is intentionally retained.
    game.players.first.accumulatedPoints = 160;
    game.players[1].accumulatedPoints = 0;
    game.players[2].accumulatedPoints = 0;
    game.players[1].hasOpened = true;
    game.players[1].hand
      ..clear()
      ..add(const CardModel(id: 900, rank: 2, suit: SpanishSuit.bastos));
    game.hasDrawnThisTurn = true;
    final aiPlan = AiService(game: game).planTurn();
    expect(aiPlan.actions, hasLength(1));
    final movingCard = find.byKey(
      ValueKey('ai-moving-card-${aiPlan.actions.single.cardIds.first}'),
    );
    for (var tick = 0;
        tick < 15 && game.phase != GamePhase.awaitingRejoinDecision;
        tick++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(game.phase, GamePhase.awaitingRejoinDecision);
    for (var frame = 0; frame < 8 && movingCard.evaluate().isEmpty; frame++) {
      await tester.pump();
    }
    expect(movingCard, findsOneWidget);
    expect(
      find.byKey(const ValueKey('human-rejoining-title')),
      findsNothing,
      reason: 'The rejoining decision waits for the closing animation.',
    );
    await tester.pump(); // Start the closing-action ticker at t=0.
    await tester.pump(
      aiActionAnimationDuration + const Duration(milliseconds: 1),
    );
    await tester.pump();

    expect(game.phase, GamePhase.awaitingRejoinDecision);
    expect(find.byKey(const ValueKey('human-rejoining-title')), findsOneWidget);

    final acceptFinder = find.byKey(
      const ValueKey('accept-human-rejoining'),
    );
    for (var frame = 0;
        frame < 8 && acceptFinder.hitTestable().evaluate().isEmpty;
        frame++) {
      await tester.pump();
    }
    final acceptButton = tester.widget<ElevatedButton>(
      acceptFinder,
    );
    expect(acceptButton.onPressed, isNotNull);
    expect(acceptFinder.hitTestable(), findsOneWidget);

    final completedRoundNumber = game.matchNumber;
    await tester.tap(acceptFinder);
    await tester.pump();

    expect(game.players.first.rejoiningCount, 2);
    expect(game.rejoiningHistory, hasLength(2));
    expect(game.rejoiningHistory.last.matchNumber, completedRoundNumber);
    expect(
      game.rejoiningHistory.map((event) => event.matchNumber).toSet(),
      hasLength(2),
    );
  });

  testWidgets('declining rejoining eliminates the human', (tester) async {
    final game = pendingRejoiningGame();

    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.tap(find.byKey(const ValueKey('decline-human-rejoining')));
    await tester.pump();

    expect(game.players.first.isParticipating, isFalse);
    expect(game.rejoiningHistory, isEmpty);
    expect(game.phase, GamePhase.gameFinished);
    expect(find.byKey(const ValueKey('human-rejoining-title')), findsNothing);
  });

  testWidgets('ordinary gameplay does not show rejoining decision', (tester) async {
    final game = pendingRejoiningGame()..phase = GamePhase.playing;
    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));

    expect(find.byKey(const ValueKey('human-rejoining-title')), findsNothing);
  });
}
