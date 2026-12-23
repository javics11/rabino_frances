import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/screens/game_screen.dart';

Game completedGame({required int closingPlayerIndex}) {
  final game = Game(
    deck: Deck(),
    players: [Player('You'), Player('Esperanza')],
  )
    ..phase = GamePhase.matchFinished
    ..currentPlayerIndex = closingPlayerIndex;
  game.matchHistory.add(
    MatchResult(
      matchNumber: 1,
      dealerIndex: 1,
      startingPlayerIndex: 0,
      closingPlayerIndex: closingPlayerIndex,
      penaltyPoints: const {},
      accumulatedPoints: const {},
    ),
  );
  return game;
}

void main() {
  testWidgets('human completion overlay identifies the human closer', (
    tester,
  ) async {
    final game = completedGame(closingPlayerIndex: 0);
    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.pump();
    await tester.pump();

    expect(find.text('¡Ronda terminada!'), findsOneWidget);
    expect(find.text('¡Has cerrado la ronda!'), findsOneWidget);
    expect(find.byKey(const ValueKey('scoreboard-next-match-button')), findsOneWidget);
    expect(find.text('Continuar'), findsNothing);
    expect(find.byType(GameScreen), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byKey(const ValueKey('undo-button')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('AI completion overlay identifies the AI closer', (tester) async {
    final game = completedGame(closingPlayerIndex: 1);
    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.pump();
    await tester.pump();

    expect(find.text('¡Ronda terminada!'), findsOneWidget);
    expect(find.text('Esperanza ha cerrado la ronda.'), findsOneWidget);
    expect(find.text('¡Has cerrado la ronda!'), findsNothing);
    expect(find.byKey(const ValueKey('scoreboard-next-match-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('match-finished-continue-button')), findsNothing);
    expect(game.matchHistory, hasLength(1));
  });

  testWidgets('completed round scoreboard starts the next round directly',
      (tester) async {
    final game = completedGame(closingPlayerIndex: 0);
    game.dealerIndex = 1;
    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('scoreboard-next-match-button')), findsOneWidget);
    expect(find.text('Siguiente ronda'), findsOneWidget);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.matchHistory, hasLength(1));
    expect(game.rejoiningHistory, isEmpty);

    await tester.tap(find.byKey(const ValueKey('scoreboard-next-match-button')));
    await tester.pump();

    expect(game.phase, GamePhase.playing);
    expect(game.matchNumber, 2);
    expect(game.dealerIndex, 0);
    expect(game.startingPlayerIndex, 1);
    expect(find.byKey(const ValueKey('scoreboard-next-match-button')), findsNothing);
  });

  testWidgets('final scoreboard handles a game without a winner', (tester) async {
    final game = completedGame(closingPlayerIndex: 0)
      ..phase = GamePhase.gameFinished
      ..winnerIndex = null;

    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.pump();

    expect(find.text('¡Partida terminada!'), findsOneWidget);
    expect(find.text('Partida terminada sin ganador.'), findsOneWidget);
    expect(find.byKey(const ValueKey('scoreboard-finished-menu-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('scoreboard-next-match-button')), findsNothing);
  });
}
