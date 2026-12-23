import 'dart:async';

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
import 'package:rabino_frances/models/game.dart';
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

  testWidgets(
    'difficulty selector defaults to Fácil and disables future options',
    (tester) async {
      await pumpHome(tester);

      final selectorFinder = find.byKey(const ValueKey('difficulty-selector'));
      expect(selectorFinder, findsOneWidget);
      final selector = tester.widget<SegmentedButton<GameDifficulty>>(
        selectorFinder,
      );
      expect(selector.selected, {GameDifficulty.easy});
      expect(find.text('Fácil'), findsOneWidget);
      expect(find.text('Normal'), findsOneWidget);
      expect(find.text('Maestro'), findsOneWidget);
      expect(selector.segments.map((segment) => segment.value), [
        GameDifficulty.easy,
        GameDifficulty.normal,
        GameDifficulty.master,
      ]);
      expect(
        selector.segments.map((segment) => segment.enabled),
        [true, false, false],
      );

      await tester.tap(find.text('Normal'));
      await tester.pump();
      await tester.tap(find.text('Maestro'));
      await tester.pump();

      expect(
        tester
            .widget<SegmentedButton<GameDifficulty>>(selectorFinder)
            .selected,
        {GameDifficulty.easy},
      );
    },
  );

  Future<void> pumpUntilLoadStarts(
    WidgetTester tester,
    _ControlledGamePersistence persistence,
  ) async {
    for (var index = 0; index < 5 && persistence.loadCalls == 0; index++) {
      await tester.pump();
    }
    expect(
      persistence.loadCalls,
      1,
      reason: 'Continue did not start one bounded load operation.',
    );
  }

  Future<void> pumpUntilSaveStarts(
    WidgetTester tester,
    _ControlledGamePersistence persistence,
  ) async {
    for (var index = 0; index < 5 && persistence.saveCalls == 0; index++) {
      await tester.pump();
    }
    expect(
      persistence.saveCalls,
      1,
      reason: 'New Game did not start one bounded save operation.',
    );
  }

  testWidgets('new game without a saved game starts without confirmation', (
    tester,
  ) async {
    final persistence = _ControlledGamePersistence();
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<SegmentedButton<GameDifficulty>>(
            find.byKey(const ValueKey('difficulty-selector')),
          )
          .selected,
      {GameDifficulty.easy},
    );
    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();

    expect(find.text('¿Empezar una nueva partida?'), findsNothing);
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(
      tester
          .widget<DealerSelectionScreen>(find.byType(DealerSelectionScreen))
          .game
          .players,
      hasLength(2),
    );
    expect(persistence.saveCalls, 1);
  });

  testWidgets('saved game prompts before starting a new game', (tester) async {
    final persistence = _ControlledGamePersistence(
      savedGame: GameFactory.createNewGame(playerCount: 2),
    );
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();

    expect(find.text('¿Empezar una nueva partida?'), findsOneWidget);
    expect(find.text(
      'Ya tienes una partida guardada. Si empiezas una nueva, '
      'perderás el progreso de la partida anterior.',
    ), findsOneWidget);
    expect(find.text('Cancelar'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Nueva partida'),
      findsOneWidget,
    );
    expect(persistence.saveCalls, 0);
  });

  testWidgets('cancel keeps the saved game available to Continue', (tester) async {
    final oldGame = GameFactory.createNewGame(playerCount: 2);
    final persistence = _ControlledGamePersistence(savedGame: oldGame);
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SegmentedButton<GameDifficulty>>(
            find.byKey(const ValueKey('difficulty-selector')),
          )
          .selected,
      {GameDifficulty.easy},
    );
    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('¿Empezar una nueva partida?'), findsNothing);
    expect(persistence.saveCalls, 0);
    expect((await persistence.loadGame())!.phase, oldGame.phase);
    expect(find.byKey(const ValueKey('continue-game-button')), findsOneWidget);
    expect(
      tester
          .widget<SegmentedButton<GameDifficulty>>(
            find.byKey(const ValueKey('difficulty-selector')),
          )
          .selected,
      {GameDifficulty.easy},
    );
    await tester.tap(find.byKey(const ValueKey('continue-game-button')));
    await tester.pumpAndSettle();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(tester.widget<GameScreen>(find.byType(GameScreen)).game.phase,
        oldGame.phase);
  });

  testWidgets('confirm replaces the saved game with one new game', (tester) async {
    final oldGame = GameFactory.createNewGame(playerCount: 2);
    final persistence = _ControlledGamePersistence(savedGame: oldGame);
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Nueva partida'));
    await tester.pumpAndSettle();

    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(persistence.saveCalls, 1);
    final replacement = await persistence.loadGame();
    expect(replacement, isNotNull);
    expect(replacement!.phase, GamePhase.dealerSelection);
    expect(identical(replacement, oldGame), isFalse);
  });

  testWidgets('repeated New Game taps open one dialog and save once', (
    tester,
  ) async {
    final persistence = _ControlledGamePersistence(
      savedGame: GameFactory.createNewGame(playerCount: 2),
    );
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();
    final hasSavedGate = Completer<bool>();
    persistence.hasSavedGate = hasSavedGate;
    final newGameButton = find.byKey(const ValueKey('new-game-button'));
    await tester.tap(newGameButton);
    await tester.pump();

    expect(
      tester.widget<ElevatedButton>(newGameButton).onPressed,
      isNull,
    );
    expect(find.text('¿Empezar una nueva partida?'), findsNothing);
    hasSavedGate.complete(true);
    await tester.pumpAndSettle();

    expect(find.text('¿Empezar una nueva partida?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Nueva partida'));
    await tester.pumpAndSettle();
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(persistence.saveCalls, 1);
    expect(persistence.hasSavedCalls, 2);
  });

  testWidgets('repeated Continue requests navigate once and can be reused', (
    tester,
  ) async {
    final savedGame = GameFactory.createNewGame(playerCount: 2);
    expect(savedGame.phase, GamePhase.playing);
    final persistence = _ControlledGamePersistence(savedGame: savedGame);
    final loadGate = Completer<Game?>();
    final routeObserver = _PushCountingObserver();
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [routeObserver],
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();

    persistence.loadGate = loadGate;
    final continueButton = find.byKey(const ValueKey('continue-game-button'));
    await tester.tap(continueButton);
    await tester.pump();
    await pumpUntilLoadStarts(tester, persistence);
    expect(
      tester.widget<ElevatedButton>(continueButton).onPressed,
      isNull,
    );
    expect(
      tester.widget<ElevatedButton>(find.byKey(
        const ValueKey('new-game-button'),
      )).onPressed,
      isNull,
    );
    await tester.tap(continueButton);
    await tester.pump();
    expect(persistence.loadCalls, 1);
    expect(routeObserver.destinationPushes, 0);

    loadGate.complete(savedGame.deepCopy());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(routeObserver.destinationPushes, 1);
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.byType(DealerSelectionScreen), findsNothing);
    final destination = find.byType(GameScreen);
    expect(ModalRoute.of(tester.element(destination))!.isCurrent, isTrue);
    final restoredGame = tester.widget<GameScreen>(destination).game;
    expect(restoredGame.phase, savedGame.phase);
    expect(restoredGame.players.map((player) => player.name),
        savedGame.players.map((player) => player.name));
    expect(
      restoredGame.players
          .map((player) => player.hand.map((card) => card.id).toList()),
      savedGame.players
          .map((player) => player.hand.map((card) => card.id).toList()),
    );
    expect(
      restoredGame.deck.cards.map((card) => card.id),
      savedGame.deck.cards.map((card) => card.id),
    );

    Navigator.of(tester.element(destination)).pop();
    await tester.pump();
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 2),
    );
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(ModalRoute.of(tester.element(find.byType(HomeScreen)))!.isCurrent,
        isTrue);
    expect(
      tester.widget<ElevatedButton>(continueButton).onPressed,
      isNotNull,
    );
    expect(continueButton.hitTestable(), findsOneWidget);
    await tester.tap(continueButton);
    await tester.pump();
    expect(persistence.loadCalls, 2);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(routeObserver.destinationPushes, 2);
    expect(find.byType(GameScreen), findsOneWidget);
    expect(ModalRoute.of(tester.element(find.byType(GameScreen)))!.isCurrent,
        isTrue);
  });

  testWidgets('New Game is disabled while Continue is loading', (tester) async {
    final savedGame = GameFactory.createNewGame(playerCount: 2);
    expect(savedGame.phase, GamePhase.playing);
    final persistence = _ControlledGamePersistence(savedGame: savedGame);
    final loadGate = Completer<Game?>();
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();
    persistence.loadGate = loadGate;

    await tester.tap(find.byKey(const ValueKey('continue-game-button')));
    await tester.pump();
    await pumpUntilLoadStarts(tester, persistence);
    final newGameButton = find.byKey(const ValueKey('new-game-button'));
    expect(tester.widget<ElevatedButton>(newGameButton).onPressed, isNull);
    expect(persistence.saveCalls, 0);
    expect(find.text('Â¿Empezar una nueva partida?'), findsNothing);

    loadGate.complete(savedGame.deepCopy());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(ModalRoute.of(tester.element(find.byType(GameScreen)))!.isCurrent,
        isTrue);
    expect(
      tester.widget<GameScreen>(find.byType(GameScreen)).game.phase,
      savedGame.phase,
    );
    expect(persistence.saveCalls, 0);
  });

  testWidgets('Continue is disabled during New Game confirmation and save', (
    tester,
  ) async {
    final savedGame = GameFactory.createNewGame(playerCount: 2);
    final persistence = _ControlledGamePersistence(savedGame: savedGame);
    final saveGate = Completer<void>();
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();
    final continueButton = find.byKey(const ValueKey('continue-game-button'));
    expect(tester.widget<ElevatedButton>(continueButton).onPressed, isNull);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ElevatedButton>(continueButton).onPressed,
      isNotNull,
    );

    persistence.saveGate = saveGate;
    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Nueva partida'));
    await tester.pump();
    await pumpUntilSaveStarts(tester, persistence);
    expect(tester.widget<ElevatedButton>(continueButton).onPressed, isNull);
    expect(persistence.loadCalls, 0);
    saveGate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(persistence.loadCalls, 0);
    expect(persistence.saveCalls, 1);
  });

  testWidgets('failed Continue remains on Home and can be retried', (
    tester,
  ) async {
    final savedGame = GameFactory.createNewGame(playerCount: 2);
    expect(savedGame.phase, GamePhase.playing);
    final persistence = _ControlledGamePersistence(savedGame: savedGame)
      ..failNextLoad = true;
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('continue-game-button')));
    await tester.pump();
    await tester.pump();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(GameScreen), findsNothing);
    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(find.textContaining('No se pudo cargar la partida guardada'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byKey(
        const ValueKey('continue-game-button'),
      )).onPressed,
      isNotNull,
    );

    await tester.tap(find.byKey(const ValueKey('continue-game-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(persistence.loadCalls, 2);
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(ModalRoute.of(tester.element(find.byType(GameScreen)))!.isCurrent,
        isTrue);
    expect(
      tester.widget<GameScreen>(find.byType(GameScreen)).game.phase,
      savedGame.phase,
    );
  });

  testWidgets('Continue handles a save disappearing after it was enabled', (
    tester,
  ) async {
    final persistence = _ControlledGamePersistence(
      savedGame: GameFactory.createNewGame(playerCount: 2),
    )..returnNullNextLoad = true;
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('continue-game-button')));
    await tester.pump();
    await tester.pump();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('No se pudo cargar la partida guardada.'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byKey(
        const ValueKey('continue-game-button'),
      )).onPressed,
      isNull,
    );
    expect(
      tester.widget<ElevatedButton>(find.byKey(
        const ValueKey('new-game-button'),
      )).onPressed,
      isNotNull,
    );
    expect(persistence.loadCalls, 1);
  });

  testWidgets('failed replacement preserves old save and can be retried', (
    tester,
  ) async {
    final oldGame = GameFactory.createNewGame(playerCount: 2);
    final persistence = _ControlledGamePersistence(savedGame: oldGame)
      ..failNextSave = true;
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();
    Future<void> confirmNewGame() async {
      await tester.tap(find.byKey(const ValueKey('new-game-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Nueva partida'));
      await tester.pumpAndSettle();
    }

    await confirmNewGame();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(find.textContaining('No se pudo guardar la nueva partida'), findsOneWidget);
    expect((await persistence.loadGame())!.phase, oldGame.phase);
    expect(persistence.saveCalls, 1);

    await confirmNewGame();
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(persistence.saveCalls, 2);
    expect((await persistence.loadGame())!.phase, GamePhase.dealerSelection);
  });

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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final newGameItem = find.byKey(const ValueKey('new-game-menu-item'));
    expect(newGameItem, findsOneWidget);
    await tester.tap(newGameItem);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('confirm-new-game-dialog')),
      findsOneWidget,
    );
    final confirmButton = find.byKey(
      const ValueKey('confirm-new-game-button'),
    );
    expect(confirmButton, findsOneWidget);
    await tester.tap(confirmButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    final savedGame = await persistence.loadGame();
    expect(savedGame, isNotNull);
    expect(savedGame!.players.map((player) => player.name), [
      'Javier', 'Esperanza', 'Evaristo',
    ]);

    final newScreen =
        tester.widget<DealerSelectionScreen>(find.byType(DealerSelectionScreen));
    expect(
      ModalRoute.of(tester.element(find.byType(DealerSelectionScreen)))!.isCurrent,
      isTrue,
    );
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
    expect(find.text('¿Empezar una nueva partida?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Nueva partida'));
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

  Future<void> continueBetweenRoundGame(
    WidgetTester tester,
    int playerCount,
  ) async {
    final persistence = InMemoryGamePersistence();
    final game = GameFactory.createNewGame(playerCount: playerCount)
      ..phase = GamePhase.readyForNextMatch
      ..dealerIndex = 0
      ..startingPlayerIndex = 1;
    game.matchHistory.add(MatchResult(
      matchNumber: 1,
      dealerIndex: 0,
      startingPlayerIndex: 1,
      closingPlayerIndex: 1,
      penaltyPoints: {
        for (var index = 0; index < playerCount; index++) index: 0,
      },
      accumulatedPoints: {
        for (var index = 0; index < playerCount; index++) index: 0,
      },
    ));
    await persistence.saveGame(game);

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('continue-game-button')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('continue-game-button')));
    await tester.pumpAndSettle();

    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(find.byKey(const ValueKey('scoreboard-next-match-button')),
        findsOneWidget);
    final restored = tester.widget<GameScreen>(find.byType(GameScreen)).game;
    expect(restored.matchNumber, 1);
    expect(restored.dealerIndex, 0);
    expect(restored.startingPlayerIndex, 1);
  }

  testWidgets('Continue opens the 2-player between-round scoreboard',
      (tester) => continueBetweenRoundGame(tester, 2));

  testWidgets('Continue opens the 3-player between-round scoreboard',
      (tester) => continueBetweenRoundGame(tester, 3));

  testWidgets('Continue opens the 4-player between-round scoreboard',
      (tester) => continueBetweenRoundGame(tester, 4));
}

class _ControlledGamePersistence implements GamePersistence {
  Game? _savedGame;
  int saveCalls = 0;
  int loadCalls = 0;
  int hasSavedCalls = 0;
  bool failNextSave = false;
  bool failNextLoad = false;
  bool returnNullNextLoad = false;
  Completer<bool>? hasSavedGate;
  Completer<Game?>? loadGate;
  Completer<void>? saveGate;

  _ControlledGamePersistence({Game? savedGame})
      : _savedGame = savedGame?.deepCopy();

  @override
  Future<bool> hasSavedGame() async {
    hasSavedCalls++;
    final gate = hasSavedGate;
    if (gate != null) {
      hasSavedGate = null;
      return gate.future;
    }
    return _savedGame != null;
  }

  @override
  Future<void> saveGame(Game game) async {
    saveCalls++;
    if (failNextSave) {
      failNextSave = false;
      throw StateError('controlled save failure');
    }
    final gate = saveGate;
    if (gate != null) await gate.future;
    _savedGame = game.deepCopy();
  }

  @override
  Future<Game?> loadGame() async {
    loadCalls++;
    if (failNextLoad) {
      failNextLoad = false;
      throw StateError('controlled load failure');
    }
    if (returnNullNextLoad) {
      returnNullNextLoad = false;
      return null;
    }
    final gate = loadGate;
    if (gate != null) {
      loadGate = null;
      return (await gate.future)?.deepCopy();
    }
    return _savedGame?.deepCopy();
  }

  @override
  Future<void> deleteSavedGame() async => _savedGame = null;
}

class _PushCountingObserver extends NavigatorObserver {
  int destinationPushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) destinationPushes++;
    super.didPush(route, previousRoute);
  }
}
