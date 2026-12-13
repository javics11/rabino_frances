import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rabino_frances/screens/game_screen.dart';
import 'package:rabino_frances/screens/dealer_selection_screen.dart';
import 'package:rabino_frances/screens/home_screen.dart';
import 'package:rabino_frances/services/game_persistence.dart';
import 'package:rabino_frances/services/game_factory.dart';
import 'package:rabino_frances/services/player_name_settings.dart';
import 'package:rabino_frances/services/game_service.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/widgets/meld_orientation.dart';

void main() {
  Future<void> pumpHome(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          persistence: InMemoryGamePersistence(),
          playerNameSettings: InMemoryPlayerNameSettings(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('starts on the home menu with two players selected', (tester) async {
    await pumpHome(tester);

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Rabino Francés'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.byType(GameScreen), findsNothing);
    expect(
      tester.widget<ElevatedButton>(find.byKey(
        const ValueKey('continue-game-button'),
      )).onPressed,
      isNull,
    );
  });

  testWidgets('player selector exposes and updates 2, 3, and 4', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('player-count-selector')));
    await tester.pumpAndSettle();

    expect(find.text('2'), findsWidgets);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    await tester.tap(find.text('3').last);
    await tester.pumpAndSettle();
    final selector = tester.widget<DropdownButtonFormField<int>>(
      find.byKey(const ValueKey('player-count-selector')),
    );
    expect(selector.initialValue, 3);

    await tester.tap(find.byKey(const ValueKey('player-count-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<int>>(
            find.byKey(const ValueKey('player-count-selector')),
          )
          .initialValue,
      4,
    );
  });

  testWidgets('four-player selection launches a real four-player game', (tester) async {
    final persistence = InMemoryGamePersistence();
    final names = InMemoryPlayerNameSettings();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          persistence: persistence,
          playerNameSettings: names,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('player-count-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();

    final selectionScreen =
        tester.widget<DealerSelectionScreen>(find.byType(DealerSelectionScreen));
    expect(selectionScreen.game.players, hasLength(4));
    expect(selectionScreen.game.players.map((player) => player.name), [
      'You', 'Esperanza', 'Evaristo', 'Carmen',
    ]);
    expect(await persistence.hasSavedGame(), isTrue);
    expect((await persistence.loadGame())!.players, hasLength(4));
  });

  testWidgets('settings opens and back returns to the menu', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('settings-button')));
    await tester.pumpAndSettle();
    expect(find.text('Ajustes'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('two-player new game opens dealer selection', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
  });

  testWidgets('Continue restores an incomplete opening and Cancel Opening', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const persistence = SharedPreferencesGamePersistence();
    final game = GameFactory.createNewGame(playerCount: 2);
    game.firstTurnOfRound = false;
    // The initial 15-card deal counts as the starting player's first draw.
    // This fixture models a later turn that begins with a real stock draw.
    game.hasDrawnThisTurn = false;
    game.currentPlayer.hand
      ..clear()
      ..add(const CardModel(id: 800, rank: 1, suit: SpanishSuit.bastos));
    final service = GameService(game: game);
    expect(service.drawFromDeck(), isTrue);
    final postDrawIds = game.currentPlayer.hand.map((card) => card.id).toList();
    game.currentPlayer.hand.addAll([
      const CardModel(id: 801, rank: 7, suit: SpanishSuit.oros),
      const CardModel(id: 802, rank: 8, suit: SpanishSuit.oros),
      const CardModel(id: 803, rank: 9, suit: SpanishSuit.oros),
    ]);
    expect(service.createMeld([2, 3, 4]), isTrue);
    expect(game.currentPlayer.openingState, OpeningState.inProgress);
    expect(game.openingAttemptSnapshot, isNotNull);
    expect(service.canCancelOpening(), isTrue);
    await persistence.saveGame(game);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          persistence: persistence,
          playerNameSettings: InMemoryPlayerNameSettings(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('continue-game-button')));
    await tester.pumpAndSettle();

    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(find.byType(GameScreen), findsOneWidget);
    await tester.pumpAndSettle();

    final restoredScreen = tester.widget<GameScreen>(find.byType(GameScreen));
    final restored = restoredScreen.game;
    expect(restored.currentPlayer.openingState, OpeningState.inProgress);
    expect(restored.currentPlayer.openingPoints, 24);
    expect(restored.openingAttemptSnapshot, isNotNull);
    expect(restored.openingAttemptSnapshot!.hand.map((card) => card.id), postDrawIds);
    expect(find.byKey(const ValueKey('cancel-opening-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('undo-button')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('cancel-opening-button')));
    await tester.pump();

    expect(restored.currentPlayer.melds, isEmpty);
    expect(restored.currentPlayer.hand.map((card) => card.id), postDrawIds);
    expect(restored.hasDrawnThisTurn, isTrue);
    expect(find.byKey(const ValueKey('cancel-opening-button')), findsNothing);
  });

  testWidgets('selected three-player count reaches game creation', (tester) async {
    final persistence = InMemoryGamePersistence();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          persistence: persistence,
          playerNameSettings: InMemoryPlayerNameSettings(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('player-count-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();

    final selectionScreen =
        tester.widget<DealerSelectionScreen>(find.byType(DealerSelectionScreen));
    expect(selectionScreen.game.players, hasLength(3));
    expect(selectionScreen.game.players.map((player) => player.name), [
      'You', 'Esperanza', 'Evaristo',
    ]);
    expect(await persistence.hasSavedGame(), isTrue);
    expect((await persistence.loadGame())!.players, hasLength(3));
  });

  testWidgets('custom names flow from Home into a new game', (tester) async {
    final names = InMemoryPlayerNameSettings();
    await names.save(const PlayerNameSettings(
      bottom: 'Javier',
      right: 'Esperanza',
      top: 'Evaristo',
      left: 'Carmen',
    ));
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          persistence: InMemoryGamePersistence(),
          playerNameSettings: names,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('player-count-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<DealerSelectionScreen>(find.byType(DealerSelectionScreen))
          .game.players.map(
            (player) => player.name,
          ),
      ['Javier', 'Esperanza', 'Evaristo', 'Carmen'],
    );
  });

  testWidgets('in-game New Game uses current names and preserves orientation', (
    tester,
  ) async {
    final names = InMemoryPlayerNameSettings();
    final persistence = InMemoryGamePersistence();
    await names.save(const PlayerNameSettings(
      bottom: 'Javier',
      right: 'Esperanza',
      top: 'Evaristo',
      left: 'Carmen',
    ));
    expect((await names.load()).bottom, 'Javier');
    final oldGame = GameFactory.createNewGame(playerCount: 3);
    await tester.pumpWidget(
      MaterialApp(
        home: GameScreen(
          game: oldGame,
          initialMeldOrientation: MeldOrientation.horizontal,
          persistence: persistence,
          playerNameSettings: names,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('options-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nueva partida'));
    await tester.pumpAndSettle();

    final savedGame = await persistence.loadGame();
    expect(savedGame, isNotNull);
    expect(savedGame!.players.map((player) => player.name), [
      'Javier', 'Esperanza', 'Evaristo',
    ]);

    final newScreen =
        tester.widget<DealerSelectionScreen>(find.byType(DealerSelectionScreen));
    expect(newScreen.game.players, hasLength(3));
    expect(newScreen.game.players.map((player) => player.name), [
      'Javier', 'Esperanza', 'Evaristo',
    ]);
    expect(identical(newScreen.game, oldGame), isFalse);
    expect(newScreen.initialMeldOrientation, MeldOrientation.horizontal);
  });

  testWidgets('New Game cannot be overwritten by the outgoing route save', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const persistence = SharedPreferencesGamePersistence();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          persistence: persistence,
          playerNameSettings: InMemoryPlayerNameSettings(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();

    final gameA =
        tester.widget<DealerSelectionScreen>(find.byType(DealerSelectionScreen))
            .game;
    gameA.dealerSelection!.currentRoundDraws.clear();
    await persistence.saveGame(gameA);

    await tester.ensureVisible(
      find.byKey(const ValueKey('dealer-selection-home-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dealer-selection-home-button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();
    final gameB =
        tester.widget<DealerSelectionScreen>(find.byType(DealerSelectionScreen))
            .game;
    expect(identical(gameB, gameA), isFalse);
    final gameBPhase = gameB.phase;
    final gameBSelectionIds =
        gameB.dealerSelection!.remainingCards.map((card) => card.id).toList();
    final gameBDeckIds = gameB.deck.cards.map((card) => card.id).toList();
    final gameBDiscardIds = gameB.discardPile.map((card) => card.id).toList();
    final gameBPlayerNames = gameB.players.map((player) => player.name).toList();
    final gameBCurrentPlayerIndex = gameB.currentPlayerIndex;
    final gameBFirstTurnOfRound = gameB.firstTurnOfRound;
    final gameBHasDrawnThisTurn = gameB.hasDrawnThisTurn;
    await tester.ensureVisible(
      find.byKey(const ValueKey('dealer-selection-home-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dealer-selection-home-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('continue-game-button')));
    await tester.pumpAndSettle();

    final restored =
        tester.widget<DealerSelectionScreen>(find.byType(DealerSelectionScreen))
            .game;
    expect(restored.phase, gameBPhase);
    expect(restored.dealerSelection!.remainingCards.map((card) => card.id),
        gameBSelectionIds);
    expect(restored.deck.cards.map((card) => card.id), gameBDeckIds);
    expect(restored.discardPile.map((card) => card.id), gameBDiscardIds);
    expect(restored.players.map((player) => player.name), gameBPlayerNames);
    expect(restored.currentPlayerIndex, gameBCurrentPlayerIndex);
    expect(restored.firstTurnOfRound, gameBFirstTurnOfRound);
    expect(restored.hasDrawnThisTurn, gameBHasDrawnThisTurn);
  });

  testWidgets('Continue resumes completed dealer selection safely', (tester) async {
    final persistence = InMemoryGamePersistence();
    final game = GameFactory.createDealerSelectionGame(playerCount: 2)
      ..dealerIndex = 1
      ..startingPlayerIndex = 0
      ..phase = GamePhase.readyForNextMatch;
    game.dealerSelection!.completed = true;
    await persistence.saveGame(game);

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          persistence: persistence,
          playerNameSettings: InMemoryPlayerNameSettings(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('continue-game-button')));
    await tester.pump();
    await tester.pump();

    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(find.byType(GameScreen), findsNothing);
    final restoredSelection =
        tester.widget<DealerSelectionScreen>(find.byType(DealerSelectionScreen))
            .game;
    expect(
      find.text(
        '¡${restoredSelection.players[restoredSelection.dealerIndex!].name} '
        'será el repartidor!',
      ),
      findsOneWidget,
    );

    await tester.pump(const Duration(milliseconds: 2999));
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump();
    await tester.pumpAndSettle();

    final restored = tester.widget<GameScreen>(find.byType(GameScreen)).game;
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(restored.phase, GamePhase.playing);
    expect(restored.players[0].hand, hasLength(15));
    expect(restored.players[1].hand, hasLength(14));
  });
}
