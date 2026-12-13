import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/dealer_selection.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/screens/dealer_selection_screen.dart';
import 'package:rabino_frances/screens/game_screen.dart';
import 'package:rabino_frances/screens/home_screen.dart';
import 'package:rabino_frances/services/game_persistence.dart';
import 'package:rabino_frances/widgets/card_widget.dart';

Game _selectionGame({int playerCount = 2}) {
  return Game(
    deck: Deck(),
    players: [
      for (int index = 0; index < playerCount; index++)
        Player(index == 0 ? 'You' : 'AI $index'),
    ],
  )
    ..phase = GamePhase.dealerSelection
    ..dealerSelection = DealerSelectionState(
      remainingCards: [
        for (int index = 0; index < playerCount; index++)
          CardModel(
            id: index + 1,
            rank: index + 1,
            suit: SpanishSuit.oros,
          ),
      ],
      eligiblePlayerIndices: [
        for (int index = 0; index < playerCount; index++) index,
      ],
    );
}

void main() {
  testWidgets('human chooses a face-down card and cannot choose twice', (
    tester,
  ) async {
    final game = _selectionGame();
    await tester.pumpWidget(
      MaterialApp(
        home: DealerSelectionScreen(
          game: game,
          persistence: InMemoryGamePersistence(),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('dealer-selection-pile')), findsOneWidget);
    expect(
      find.text('Elige una carta para decidir qui\u00e9n reparte.'),
      findsOneWidget,
    );
    expect(find.text('Ronda de elecci\u00f3n 1'), findsNothing);
    expect(find.text('Toca el mazo para sacar una carta'), findsNothing);
    expect(find.byType(CardWidget), findsNothing);
    await tester.tap(find.byKey(const ValueKey('dealer-selection-pile')));
    await tester.pump();

    expect(game.dealerSelection!.currentRoundDraws.containsKey(0), isTrue);
    final remainingCards = game.dealerSelection!.remainingCards.length;
    final selectedCardId = game.dealerSelection!.currentRoundDraws[0]!.id;
    expect(find.byKey(const ValueKey('dealer-selection-pile')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dealer-selection-pile')));
    await tester.pump();
    expect(game.dealerSelection!.remainingCards.length, remainingCards);
    expect(game.dealerSelection!.currentRoundDraws[0]!.id, selectedCardId);
  });

  testWidgets('completed selection reveals cards and announces dealer', (
    tester,
  ) async {
    final game = _selectionGame(playerCount: 4);
    await tester.pumpWidget(
      MaterialApp(
        home: DealerSelectionScreen(
          game: game,
          persistence: InMemoryGamePersistence(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('dealer-selection-pile')));
    await tester.pump();
    expect(find.byType(CardWidget), findsNWidgets(1));
    expect(game.dealerSelection!.currentRoundDraws, hasLength(1));
    await tester.pump(const Duration(milliseconds: 999));
    expect(find.byType(CardWidget), findsNWidgets(1));
    expect(game.dealerSelection!.currentRoundDraws, hasLength(1));
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.byType(CardWidget), findsNWidgets(2));
    expect(game.dealerSelection!.currentRoundDraws, hasLength(2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CardWidget), findsNWidgets(3));
    expect(game.dealerSelection!.currentRoundDraws, hasLength(3));
    await tester.pump(const Duration(seconds: 1));

    expect(game.phase, GamePhase.readyForNextMatch);
    expect(find.byType(CardWidget), findsNWidgets(4));
    final dealerIndex = game.dealerIndex!;
    final startingPlayerIndex = game.startingPlayerIndex!;
    expect(
      find.text(
        '¡${game.players[dealerIndex].name} ser\u00e1 el repartidor!',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Repartidor seleccionado. La partida est\u00e1 lista para comenzar.'),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('dealer-selection-home-button')),
        findsOneWidget);

    await tester.pump(const Duration(milliseconds: 2999));
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(game.phase, GamePhase.playing);
    expect(game.players[startingPlayerIndex].hand, hasLength(15));
    for (int index = 0; index < game.players.length; index++) {
      if (index != startingPlayerIndex) {
        expect(game.players[index].hand, hasLength(14));
      }
    }
  });

  testWidgets('resuming after the human draw resumes AI timing', (tester) async {
    final game = _selectionGame(playerCount: 4);
    final persistence = InMemoryGamePersistence();
    expect(game.drawDealerSelectionCard(0, cardIndex: 0), isTrue);
    await persistence.saveGame(game);

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          persistence: persistence,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('continue-game-button')));
    await tester.pump();
    await tester.pump();

    final restored = tester.widget<DealerSelectionScreen>(
      find.byType(DealerSelectionScreen),
    ).game;
    expect(restored.dealerSelection!.currentRoundDraws, hasLength(1));
    await tester.pump(const Duration(milliseconds: 999));
    expect(restored.dealerSelection!.currentRoundDraws, hasLength(1));
    await tester.pump(const Duration(milliseconds: 2));
    expect(restored.dealerSelection!.currentRoundDraws, hasLength(2));
  });
}
