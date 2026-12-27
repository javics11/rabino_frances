import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/screens/dealer_selection_screen.dart';
import 'package:rabino_frances/screens/game_screen.dart';
import 'package:rabino_frances/services/game_persistence.dart';
import 'package:rabino_frances/services/ai_service.dart';
import 'package:rabino_frances/services/player_name_settings.dart';

class DelayedPersistence implements GamePersistence {
  final Completer<void> saveGate = Completer<void>();
  final Completer<void> saveStarted = Completer<void>();
  Game? savedGame;
  int saveCount = 0;
  bool failNextSave = false;
  final List<Game> submittedGames = [];

  @override
  Future<bool> hasSavedGame() async => savedGame != null;

  @override
  Future<void> saveGame(Game game) async {
    saveCount++;
    submittedGames.add(game.deepCopy());
    if (!saveStarted.isCompleted) saveStarted.complete();
    await saveGate.future;
    if (failNextSave) {
      failNextSave = false;
      throw StateError('controlled save failure');
    }
    savedGame = game.deepCopy();
  }

  @override
  Future<Game?> loadGame() async => savedGame?.deepCopy();

  @override
  Future<void> deleteSavedGame() async => savedGame = null;
}

class OrderedLeavePersistence implements GamePersistence {
  final Completer<void> firstSaveGate = Completer<void>();
  final Completer<void> leaveSaveGate = Completer<void>();
  final Completer<void> firstSaveStarted = Completer<void>();
  final Completer<void> leaveSaveStarted = Completer<void>();
  final List<Game> submittedGames = [];
  Game? savedGame;

  int get saveCount => submittedGames.length;

  @override
  Future<bool> hasSavedGame() async => savedGame != null;

  @override
  Future<void> saveGame(Game game) async {
    final saveIndex = submittedGames.length;
    submittedGames.add(game.deepCopy());
    if (saveIndex == 0) {
      firstSaveStarted.complete();
      await firstSaveGate.future;
    } else if (saveIndex == 1) {
      leaveSaveStarted.complete();
      await leaveSaveGate.future;
    }
    savedGame = game.deepCopy();
  }

  @override
  Future<Game?> loadGame() async => savedGame?.deepCopy();

  @override
  Future<void> deleteSavedGame() async => savedGame = null;
}

class FailOncePersistence implements GamePersistence {
  Game? savedGame;
  bool failNextSave = false;
  int saveCount = 0;

  @override
  Future<bool> hasSavedGame() async => savedGame != null;

  @override
  Future<void> saveGame(Game game) async {
    saveCount++;
    if (failNextSave) {
      failNextSave = false;
      throw StateError('controlled save failure');
    }
    savedGame = game.deepCopy();
  }

  @override
  Future<Game?> loadGame() async => savedGame?.deepCopy();

  @override
  Future<void> deleteSavedGame() async => savedGame = null;
}

class ReplacementOrderingPersistence implements GamePersistence {
  Game? savedGame;
  int oldGameSaveCount = 0;
  int replacementSaveCount = 0;
  bool blockOldGameSaves = false;
  bool blockReplacementSaves = false;
  bool failNextReplacementSave = false;
  final Completer<void> oldGameSaveGate = Completer<void>();
  final Completer<void> replacementSaveGate = Completer<void>();
  final Completer<void> replacementSaveStarted = Completer<void>();

  bool _isReplacement(Game game) =>
      game.phase == GamePhase.dealerSelection && game.dealerSelection != null;

  @override
  Future<bool> hasSavedGame() async => savedGame != null;

  @override
  Future<void> saveGame(Game game) async {
    if (_isReplacement(game)) {
      replacementSaveCount++;
      if (!replacementSaveStarted.isCompleted) {
        replacementSaveStarted.complete();
      }
      if (failNextReplacementSave) {
        failNextReplacementSave = false;
        throw StateError('controlled replacement failure');
      }
      if (blockReplacementSaves) await replacementSaveGate.future;
    } else {
      oldGameSaveCount++;
      if (blockOldGameSaves) await oldGameSaveGate.future;
    }
    savedGame = game.deepCopy();
  }

  @override
  Future<Game?> loadGame() async => savedGame?.deepCopy();

  @override
  Future<void> deleteSavedGame() async => savedGame = null;
}

class GameHost extends StatefulWidget {
  final Game game;
  final GamePersistence persistence;
  final void Function(String message)? onPersistenceError;
  final PlayerNameSettingsPersistence? playerNameSettings;

  const GameHost({
    required this.game,
    required this.persistence,
    this.onPersistenceError,
    this.playerNameSettings,
    super.key,
  });

  @override
  State<GameHost> createState() => _GameHostState();
}

class _GameHostState extends State<GameHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => GameScreen(
            game: widget.game,
            persistence: widget.persistence,
            playerNameSettings:
                widget.playerNameSettings ?? InMemoryPlayerNameSettings(),
            onPersistenceError: widget.onPersistenceError,
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: SizedBox.shrink(),
      );
}

void main() {
  Future<void> pumpUntilReplacementSaveStarts(
    WidgetTester tester,
    ReplacementOrderingPersistence persistence,
  ) async {
    for (var pump = 0;
        pump < 5 && !persistence.replacementSaveStarted.isCompleted;
        pump++) {
      await tester.pump();
    }
    expect(
      persistence.replacementSaveStarted.isCompleted,
      isTrue,
      reason: 'Replacement save did not start after bounded widget pumps.',
    );
    expect(persistence.replacementSaveCount, 1);
  }

  Future<void> pumpRouteTransition(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  Future<void> pumpHostEntranceBeforeAiDeadline(
    WidgetTester tester, {
    required Game game,
    required GamePersistence persistence,
    void Function(String message)? onPersistenceError,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: GameHost(
        game: game,
        persistence: persistence,
        onPersistenceError: onPersistenceError,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(ModalRoute.of(tester.element(find.byType(GameScreen)))!.isCurrent,
        isTrue);
  }

  Future<void> pumpUntilSaveCount(
    WidgetTester tester,
    int Function() saveCount,
    int expectedCount,
  ) async {
    for (var index = 0; index < 6 && saveCount() < expectedCount; index++) {
      await tester.pump();
    }
    expect(
      saveCount(),
      expectedCount,
      reason: 'Expected save $expectedCount did not start after bounded pumps.',
    );
  }

  Future<void> pumpAiTurnToCompletion(
    WidgetTester tester,
    Game game,
  ) async {
    final plan = AiService(game: game).planTurn();
    final actions = plan.actions;
    expect(actions, isNotEmpty, reason: 'Fixture must produce an AI action.');
    expect(plan.stateBeforeActions, isNotNull);

    bool actionApplied(Game beforeAction, AiTurnAction action) {
      if (action.kind == AiTurnActionKind.draw) {
        return game.players[action.ownerPlayerIndex!]
            .hand
            .any((card) => card.id == action.cardIds.single);
      }
      if (action.kind == AiTurnActionKind.discard) {
        final actorHadCard = beforeAction.players[beforeAction.currentPlayerIndex]
            .hand
            .any((card) => card.id == action.cardIds.single);
        return actorHadCard &&
            !beforeAction.discardPile
                .any((card) => card.id == action.cardIds.single) &&
            game.discardPile.isNotEmpty &&
            game.discardPile.last.id == action.cardIds.single;
      }
      final owner = action.ownerPlayerIndex;
      final meldIndex = action.meldIndex;
      if (owner == null ||
          meldIndex == null ||
          meldIndex >= game.players[owner].melds.length) {
        return false;
      }
      final player = game.players[owner];
      final beforeMeldIds = meldIndex < beforeAction.players[owner].melds.length
          ? beforeAction.players[owner].melds[meldIndex].cards
              .map((card) => card.id)
              .toSet()
          : <int>{};
      final actorHandBefore = beforeAction.players[beforeAction.currentPlayerIndex]
          .hand
          .map((card) => card.id)
          .toSet();
      if (!action.cardIds.every(actorHandBefore.contains) ||
          action.cardIds.any(beforeMeldIds.contains)) {
        return false;
      }
      final ids = player.melds[meldIndex].cards.map((card) => card.id).toSet();
      return action.cardIds.every(ids.contains) &&
          action.recoveredJokerIds.every(
            (id) => player.hand.any((card) => card.id == id),
          );
    }

    for (var index = 0; index < actions.length; index++) {
      final action = actions[index];
      final beforeAction = index == 0
          ? plan.stateBeforeActions!
          : actions[index - 1].stateAfter;
      final movingCard = find.byKey(
        ValueKey('ai-moving-card-${action.cardIds.first}'),
      );
      for (var tick = 0;
          tick < 15 && !actionApplied(beforeAction, action);
          tick++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        actionApplied(beforeAction, action),
        isTrue,
        reason: 'AI ${action.kind} action did not apply after bounded fake-time steps.',
      );
      for (var frame = 0; frame < 8 && movingCard.evaluate().isEmpty; frame++) {
        await tester.pump();
      }
      expect(
        movingCard,
        findsOneWidget,
        reason: 'AI animation for ${action.cardIds.first} did not start after bounded fake-time steps.',
      );
      await tester.pump(); // Start this action's ticker at t=0.
      await tester.pump(
        aiActionAnimationDuration + const Duration(milliseconds: 1),
      );
      await tester.pump();
    }
  }

  Future<void> pumpAiGameDirectly(
    WidgetTester tester, {
    required Game game,
    required GamePersistence persistence,
    PlayerNameSettingsPersistence? playerNameSettings,
    void Function(String message)? onPersistenceError,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(
        game: game,
        persistence: persistence,
        playerNameSettings:
            playerNameSettings ?? InMemoryPlayerNameSettings(),
        onPersistenceError: onPersistenceError,
      ),
    ));
    expect(find.byType(GameScreen), findsOneWidget);
    final menu = find.byKey(const ValueKey('options-menu'));
    expect(menu, findsOneWidget);
    final physicalSize = tester.view.physicalSize;
    final logicalSize = physicalSize / tester.view.devicePixelRatio;
    final rootBounds = Offset.zero & logicalSize;
    expect(
      rootBounds.contains(tester.getRect(menu).center),
      isTrue,
      reason: 'Options menu must be on-screen before it is tapped.',
    );
  }

  Future<void> openNewGameDialog(WidgetTester tester) async {
    final optionsMenu = find.byKey(const ValueKey('options-menu'));
    expect(optionsMenu, findsOneWidget);
    final logicalSize = tester.view.physicalSize / tester.view.devicePixelRatio;
    final rootBounds = Offset.zero & logicalSize;
    expect(
      rootBounds.contains(tester.getRect(optionsMenu).center),
      isTrue,
      reason: 'Options menu must be hit-testable before opening it.',
    );
    await tester.tap(optionsMenu);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    final newGameItem = find.byKey(const ValueKey('new-game-menu-item'));
    expect(newGameItem, findsOneWidget);
    await tester.tap(newGameItem);
    await tester.pump();
    expect(find.byKey(const ValueKey('confirm-new-game-dialog')), findsOneWidget);
  }

  Future<void> confirmNewGame(WidgetTester tester) async {
    final confirmButton = find.byKey(
      const ValueKey('confirm-new-game-button'),
    );
    expect(confirmButton, findsOneWidget);
    await tester.tap(confirmButton);
    await tester.pump();
  }

  Future<void> chooseNewGame(WidgetTester tester) async {
    await openNewGameDialog(tester);
    await confirmNewGame(tester);
  }

  Game aiTurnGame() {
    final game = Game(
      deck: Deck(),
      players: [Player('You'), Player('Esperanza')],
    )
      ..currentPlayerIndex = 1
      ..phase = GamePhase.playing
      ..hasDrawnThisTurn = false;
    game.players[1].hand.addAll(game.deck.cards.take(3));
    game.deck.cards.removeRange(0, 3);
    return game;
  }

  testWidgets('GameScreen New Game opens a confirmation without saving', (
    tester,
  ) async {
    final game = Game(deck: Deck(), players: [Player('You'), Player('Esperanza')]);
    final persistence = ReplacementOrderingPersistence()
      ..savedGame = game.deepCopy();
    await pumpAiGameDirectly(
      tester,
      game: game,
      persistence: persistence,
    );

    await openNewGameDialog(tester);
    expect(find.text('¿Empezar una nueva partida?'), findsOneWidget);
    expect(
      find.text(
        'Si empiezas una nueva partida, perderás el progreso de la '
        'partida actual.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('cancel-new-game-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('confirm-new-game-button')), findsOneWidget);
    expect(find.byType(GameScreen), findsOneWidget);
    expect(persistence.replacementSaveCount, 0);
    expect(persistence.oldGameSaveCount, 0);
    expect(game.phase, GamePhase.playing);
  });

  testWidgets('cancelling New Game preserves the game and allows another request', (
    tester,
  ) async {
    final game = Game(deck: Deck(), players: [Player('You'), Player('Esperanza')]);
    final persistence = ReplacementOrderingPersistence()
      ..savedGame = game.deepCopy();
    await pumpAiGameDirectly(
      tester,
      game: game,
      persistence: persistence,
    );

    await openNewGameDialog(tester);
    await tester.tap(find.byKey(const ValueKey('cancel-new-game-button')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byKey(const ValueKey('confirm-new-game-dialog')), findsNothing);
    expect(find.byType(GameScreen), findsOneWidget);
    expect(game.phase, GamePhase.playing);
    expect(game.currentPlayerIndex, 0);
    expect(persistence.replacementSaveCount, 0);
    expect(persistence.oldGameSaveCount, 0);

    await openNewGameDialog(tester);
    expect(find.byKey(const ValueKey('confirm-new-game-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cancel-new-game-button')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(persistence.replacementSaveCount, 0);
  });

  testWidgets('dismissing New Game confirmation through Back preserves game', (
    tester,
  ) async {
    final game = Game(deck: Deck(), players: [Player('You'), Player('Esperanza')]);
    final persistence = ReplacementOrderingPersistence()
      ..savedGame = game.deepCopy();
    await pumpAiGameDirectly(
      tester,
      game: game,
      persistence: persistence,
    );

    await openNewGameDialog(tester);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byKey(const ValueKey('confirm-new-game-dialog')), findsNothing);
    expect(find.byType(GameScreen), findsOneWidget);
    expect(
      ModalRoute.of(tester.element(find.byType(GameScreen)))!.isCurrent,
      isTrue,
    );
    expect(game.phase, GamePhase.playing);
    expect(persistence.replacementSaveCount, 0);
    expect(persistence.oldGameSaveCount, 0);
  });

  testWidgets('confirmation saves and navigates to one replacement', (
    tester,
  ) async {
    final game = Game(deck: Deck(), players: [Player('You'), Player('Esperanza')]);
    final persistence = ReplacementOrderingPersistence()
      ..savedGame = game.deepCopy();
    final playerNames = InMemoryPlayerNameSettings();
    const expectedNames = PlayerNameSettings(
      bottom: 'Lucia',
      right: 'Mateo',
      top: 'Rosa',
      left: 'Pablo',
    );
    await playerNames.save(expectedNames);
    await pumpAiGameDirectly(
      tester,
      game: game,
      persistence: persistence,
      playerNameSettings: playerNames,
    );

    await openNewGameDialog(tester);
    expect(persistence.replacementSaveCount, 0);
    await confirmNewGame(tester);
    await pumpUntilReplacementSaveStarts(tester, persistence);
    await pumpRouteTransition(tester);

    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    final dealerSelection = tester.widget<DealerSelectionScreen>(
      find.byType(DealerSelectionScreen),
    );
    expect(identical(dealerSelection.playerNameSettings, playerNames), isTrue);
    expect(dealerSelection.game.players.map((player) => player.name),
        [expectedNames.bottom, expectedNames.top]);
    expect(
      ModalRoute.of(tester.element(find.byType(DealerSelectionScreen)))!.isCurrent,
      isTrue,
    );
    expect(find.byType(GameScreen), findsNothing);
    expect(persistence.replacementSaveCount, 1);
    final savedReplacement = await persistence.loadGame();
    expect(savedReplacement!.phase, GamePhase.dealerSelection);
    expect(savedReplacement.players.map((player) => player.name),
        [expectedNames.bottom, expectedNames.top]);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(persistence.oldGameSaveCount, 0);
    expect(persistence.replacementSaveCount, 1);
    expect((await persistence.loadGame())!.phase, GamePhase.dealerSelection);
  });

  testWidgets('cancelling New Game leaves pending AI turn to run once', (
    tester,
  ) async {
    final game = aiTurnGame();
    final persistence = ReplacementOrderingPersistence()
      ..savedGame = game.deepCopy();
    final initialTurnId = game.turnId;
    await pumpAiGameDirectly(
      tester,
      game: game,
      persistence: persistence,
    );
    expect(game.currentPlayerIndex, 1);
    expect(game.turnId, initialTurnId);

    await openNewGameDialog(tester);
    expect(persistence.replacementSaveCount, 0);
    await tester.tap(find.byKey(const ValueKey('cancel-new-game-button')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(persistence.replacementSaveCount, 0);

    await pumpAiTurnToCompletion(tester, game);
    expect(game.currentPlayerIndex, 0);
    expect(game.turnId, initialTurnId + 1);
    expect(persistence.oldGameSaveCount, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(game.currentPlayerIndex, 0);
    expect(game.turnId, initialTurnId + 1);
    expect(persistence.oldGameSaveCount, 1);
    expect(persistence.replacementSaveCount, 0);
  });

  testWidgets('replacement waits for an accepted outgoing save', (tester) async {
    final persistence = ReplacementOrderingPersistence()
      ..blockOldGameSaves = true;
    final game = Game(deck: Deck(), players: [Player('You'), Player('Esperanza')]);
    persistence.savedGame = game.deepCopy();
    expect(game.phase, GamePhase.playing);
    expect(game.currentPlayerIndex, 0);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(game.canDraw(), isTrue);
    expect(game.deck.cards, isNotEmpty);
    addTearDown(() {
      if (!persistence.oldGameSaveGate.isCompleted) {
        persistence.oldGameSaveGate.complete();
      }
    });
    await tester.pumpWidget(MaterialApp(
      home: GameHost(game: game, persistence: persistence),
    ));
    await pumpRouteTransition(tester);

    await tester.tap(find.byKey(const ValueKey('draw-pile')));
    await tester.pump();
    expect(game.currentPlayer.hand, hasLength(1));
    expect(game.hasDrawnThisTurn, isTrue);
    expect(persistence.oldGameSaveCount, 1);
    await chooseNewGame(tester);
    expect(persistence.replacementSaveCount, 0);

    persistence.oldGameSaveGate.complete();
    await pumpUntilReplacementSaveStarts(tester, persistence);
    await pumpRouteTransition(tester);
    expect(persistence.replacementSaveCount, 1);
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(
      ModalRoute.of(tester.element(find.byType(DealerSelectionScreen)))!.isCurrent,
      isTrue,
    );
    expect(find.byType(GameScreen), findsNothing);
    expect((await persistence.loadGame())!.phase, GamePhase.dealerSelection);
  });

  testWidgets('stale AI timer cannot overwrite a pending replacement', (tester) async {
    final persistence = ReplacementOrderingPersistence()
      ..blockReplacementSaves = true;
    addTearDown(() {
      if (!persistence.replacementSaveGate.isCompleted) {
        persistence.replacementSaveGate.complete();
      }
    });
    final game = aiTurnGame();
    persistence.savedGame = game.deepCopy();
    final initialTurnId = game.turnId;
    final initialAiHand = List.of(game.players[1].hand);
    await pumpAiGameDirectly(
      tester,
      game: game,
      persistence: persistence,
    );

    expect(game.currentPlayerIndex, 1);
    expect(game.turnId, initialTurnId);
    expect(game.players[1].hand, initialAiHand);
    expect(persistence.oldGameSaveCount, 0);

    await chooseNewGame(tester);
    expect(game.currentPlayerIndex, 1);
    expect(game.turnId, initialTurnId);
    expect(persistence.oldGameSaveCount, 0);
    await pumpUntilReplacementSaveStarts(tester, persistence);
    await tester.pump(const Duration(seconds: 2));
    expect(game.currentPlayerIndex, 1);
    expect(game.turnId, initialTurnId);
    expect(game.players[1].hand, initialAiHand);
    expect(persistence.oldGameSaveCount, 0);

    persistence.replacementSaveGate.complete();
    await pumpRouteTransition(tester);
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    final replacement = await persistence.loadGame();
    expect(replacement!.phase, GamePhase.dealerSelection);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(persistence.oldGameSaveCount, 0);
    expect(persistence.replacementSaveCount, 1);
    expect((await persistence.loadGame())!.phase, GamePhase.dealerSelection);
  });

  testWidgets('failed replacement resumes AI and can be retried', (tester) async {
    final errors = <String>[];
    final persistence = ReplacementOrderingPersistence()
      ..failNextReplacementSave = true;
    final game = aiTurnGame();
    persistence.savedGame = game.deepCopy();
    final initialTurnId = game.turnId;
    await pumpAiGameDirectly(
      tester,
      game: game,
      persistence: persistence,
      onPersistenceError: errors.add,
    );
    expect(game.currentPlayerIndex, 1);
    expect(game.turnId, initialTurnId);

    await chooseNewGame(tester);
    await tester.pump();
    await tester.pump();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.text('No se pudo iniciar una nueva partida.'), findsOneWidget);
    expect(errors, ['Failed to replace game: Bad state: controlled replacement failure']);
    expect(game.currentPlayerIndex, 1);
    expect(game.turnId, initialTurnId);

    await pumpAiTurnToCompletion(tester, game);
    expect(game.currentPlayerIndex, 0);
    expect(game.turnId, initialTurnId + 1);
    expect(persistence.oldGameSaveCount, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(game.turnId, initialTurnId + 1);
    expect(persistence.oldGameSaveCount, 1);

    await chooseNewGame(tester);
    await pumpRouteTransition(tester);
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(
      ModalRoute.of(tester.element(find.byType(DealerSelectionScreen)))!.isCurrent,
      isTrue,
    );
    expect(find.byType(GameScreen), findsNothing);
    expect(persistence.replacementSaveCount, 2);
    expect((await persistence.loadGame())!.phase, GamePhase.dealerSelection);
  });

  testWidgets('repeated replacement requests produce one save and navigation', (
    tester,
  ) async {
    final persistence = ReplacementOrderingPersistence()
      ..blockReplacementSaves = true;
    addTearDown(() {
      if (!persistence.replacementSaveGate.isCompleted) {
        persistence.replacementSaveGate.complete();
      }
    });
    final game = Game(deck: Deck(), players: [Player('You'), Player('Esperanza')]);
    persistence.savedGame = game.deepCopy();
    await tester.pumpWidget(MaterialApp(
      home: GameHost(game: game, persistence: persistence),
    ));
    await pumpRouteTransition(tester);

    final newGameSelected = tester
        .widget<PopupMenuButton<String>>(
          find.byKey(const ValueKey('options-menu')),
        )
        .onSelected!;
    await chooseNewGame(tester);
    await pumpUntilReplacementSaveStarts(tester, persistence);
    newGameSelected('new_game');
    await tester.pump();
    expect(persistence.replacementSaveCount, 1);
    expect(find.byType(GameScreen), findsOneWidget);

    persistence.replacementSaveGate.complete();
    await pumpRouteTransition(tester);
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(
      ModalRoute.of(tester.element(find.byType(DealerSelectionScreen)))!.isCurrent,
      isTrue,
    );
    expect(persistence.replacementSaveCount, 1);
    expect(find.byType(GameScreen), findsNothing);
  });

  testWidgets('gameplay and replacement are blocked during a pending leave', (
    tester,
  ) async {
    final game = Game(deck: Deck(), players: [Player('You'), Player('Esperanza')]);
    final persistence = DelayedPersistence()..savedGame = game.deepCopy();
    addTearDown(() {
      if (!persistence.saveGate.isCompleted) persistence.saveGate.complete();
    });
    await pumpHostEntranceBeforeAiDeadline(
      tester,
      game: game,
      persistence: persistence,
    );
    final menuSelection = tester
        .widget<PopupMenuButton<String>>(
          find.byKey(const ValueKey('options-menu')),
        )
        .onSelected!;
    final initialDeckCount = game.deck.cards.length;
    final initialHandIds = game.currentPlayer.hand.map((card) => card.id).toList();
    final initialDiscardIds = game.discardPile.map((card) => card.id).toList();
    final initialTurnId = game.turnId;

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(persistence.saveStarted.isCompleted, isTrue);
    expect(persistence.saveCount, 1);

    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('draw-pile'))),
    );
    await tester.binding.handlePopRoute();
    menuSelection('new_game');
    await tester.pump();
    expect(game.deck.cards, hasLength(initialDeckCount));
    expect(game.currentPlayer.hand.map((card) => card.id), initialHandIds);
    expect(game.discardPile.map((card) => card.id), initialDiscardIds);
    expect(game.turnId, initialTurnId);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(persistence.saveCount, 1);
    expect(find.byKey(const ValueKey('confirm-new-game-dialog')), findsNothing);

    persistence.saveGate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(GameScreen), findsNothing);
    expect(ModalRoute.of(tester.element(find.byType(GameHost)))!.isCurrent,
        isTrue);
    final finalSaveCount = persistence.saveCount;
    final savedTurnId = game.turnId;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(persistence.saveCount, finalSaveCount);
    expect(game.turnId, savedTurnId);
  });

  testWidgets('leave save waits for an accepted gameplay save', (tester) async {
    final game = Game(deck: Deck(), players: [Player('You'), Player('Esperanza')]);
    final persistence = OrderedLeavePersistence()..savedGame = game.deepCopy();
    addTearDown(() {
      if (!persistence.firstSaveGate.isCompleted) {
        persistence.firstSaveGate.complete();
      }
      if (!persistence.leaveSaveGate.isCompleted) {
        persistence.leaveSaveGate.complete();
      }
    });
    await pumpHostEntranceBeforeAiDeadline(
      tester,
      game: game,
      persistence: persistence,
    );

    await tester.tap(find.byKey(const ValueKey('draw-pile')));
    await tester.pump();
    await pumpUntilSaveCount(tester, () => persistence.saveCount, 1);
    expect(persistence.firstSaveStarted.isCompleted, isTrue);
    expect(game.currentPlayer.hand, hasLength(1));
    final leaveSnapshot = game.deepCopy();

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(persistence.saveCount, 1);
    expect(persistence.leaveSaveStarted.isCompleted, isFalse);
    expect(find.byType(GameScreen), findsOneWidget);

    persistence.firstSaveGate.complete();
    await pumpUntilSaveCount(tester, () => persistence.saveCount, 2);
    expect(persistence.leaveSaveStarted.isCompleted, isTrue);
    expect(find.byType(GameScreen), findsOneWidget);
    expect(ModalRoute.of(tester.element(find.byType(GameScreen)))!.isCurrent,
        isTrue);
    expect(persistence.submittedGames.last.turnId, leaveSnapshot.turnId);
    expect(
      persistence.submittedGames.last.players.first.hand.map((card) => card.id),
      leaveSnapshot.players.first.hand.map((card) => card.id),
    );

    persistence.leaveSaveGate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(GameScreen), findsNothing);
    expect(ModalRoute.of(tester.element(find.byType(GameHost)))!.isCurrent,
        isTrue);
    expect(persistence.saveCount, 2);
    expect(persistence.savedGame!.turnId, leaveSnapshot.turnId);
    expect(
      persistence.savedGame!.players.first.hand.map((card) => card.id),
      leaveSnapshot.players.first.hand.map((card) => card.id),
    );
  });

  testWidgets('failed leave restores human gameplay and can be retried', (
    tester,
  ) async {
    final errors = <String>[];
    final game = Game(deck: Deck(), players: [Player('You'), Player('Esperanza')]);
    final persistence = FailOncePersistence()..savedGame = game.deepCopy();
    await pumpHostEntranceBeforeAiDeadline(
      tester,
      game: game,
      persistence: persistence,
      onPersistenceError: errors.add,
    );

    persistence.failNextSave = true;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.text('No se pudo guardar la partida.'), findsOneWidget);
    expect(errors, ['Failed to save game: Bad state: controlled save failure']);
    expect(game.currentPlayerIndex, 0);
    expect(game.hasDrawnThisTurn, isFalse);

    final initialHandCount = game.currentPlayer.hand.length;
    await tester.tap(find.byKey(const ValueKey('draw-pile')));
    await tester.pump();
    await tester.pump();
    expect(game.currentPlayer.hand, hasLength(initialHandCount + 1));
    expect(game.hasDrawnThisTurn, isTrue);
    expect(persistence.saveCount, 2);
    expect(persistence.savedGame!.players.first.hand,
        hasLength(initialHandCount + 1));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(GameScreen), findsNothing);
    expect(ModalRoute.of(tester.element(find.byType(GameHost)))!.isCurrent,
        isTrue);
    expect(persistence.saveCount, 3);
    expect(errors, ['Failed to save game: Bad state: controlled save failure']);
  });

  testWidgets('failed leave resumes a pending AI turn exactly once', (
    tester,
  ) async {
    final errors = <String>[];
    final game = aiTurnGame();
    final persistence = DelayedPersistence()
      ..savedGame = game.deepCopy()
      ..failNextSave = true;
    addTearDown(() {
      if (!persistence.saveGate.isCompleted) persistence.saveGate.complete();
    });
    final initialTurnId = game.turnId;
    final initialAiHand = game.players[1].hand.map((card) => card.id).toList();
    await pumpHostEntranceBeforeAiDeadline(
      tester,
      game: game,
      persistence: persistence,
      onPersistenceError: errors.add,
    );
    expect(game.currentPlayerIndex, 1);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(persistence.saveStarted.isCompleted, isTrue);
    expect(persistence.saveCount, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(game.currentPlayerIndex, 1);
    expect(game.turnId, initialTurnId);
    expect(game.players[1].hand.map((card) => card.id), initialAiHand);

    persistence.saveGate.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.text('No se pudo guardar la partida.'), findsOneWidget);
    expect(errors, ['Failed to save game: Bad state: controlled save failure']);
    expect(game.currentPlayerIndex, 1);
    expect(game.turnId, initialTurnId);

    await pumpAiTurnToCompletion(tester, game);
    await pumpUntilSaveCount(tester, () => persistence.saveCount, 2);
    expect(game.currentPlayerIndex, 0);
    expect(game.phase, GamePhase.playing);
    expect(game.turnId, initialTurnId + 1);
    expect(persistence.saveCount, 2);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(game.currentPlayerIndex, 0);
    expect(game.turnId, initialTurnId + 1);
    expect(persistence.saveCount, 2);
  });

  testWidgets('successful leave cancels a pending AI turn', (tester) async {
    final game = aiTurnGame();
    final persistence = DelayedPersistence()..savedGame = game.deepCopy();
    addTearDown(() {
      if (!persistence.saveGate.isCompleted) persistence.saveGate.complete();
    });
    final initialTurnId = game.turnId;
    final initialAiHand = game.players[1].hand.map((card) => card.id).toList();
    await pumpHostEntranceBeforeAiDeadline(
      tester,
      game: game,
      persistence: persistence,
    );
    expect(game.currentPlayerIndex, 1);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(persistence.saveStarted.isCompleted, isTrue);
    expect(persistence.saveCount, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(game.currentPlayerIndex, 1);
    expect(game.turnId, initialTurnId);
    expect(game.players[1].hand.map((card) => card.id), initialAiHand);

    persistence.saveGate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(GameScreen), findsNothing);
    expect(ModalRoute.of(tester.element(find.byType(GameHost)))!.isCurrent,
        isTrue);
    final leaveSnapshot = persistence.savedGame!.deepCopy();
    expect(persistence.saveCount, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(game.currentPlayerIndex, leaveSnapshot.currentPlayerIndex);
    expect(game.turnId, leaveSnapshot.turnId);
    expect(game.players[1].hand.map((card) => card.id),
        leaveSnapshot.players[1].hand.map((card) => card.id));
    expect(persistence.saveCount, 1);
  });

  testWidgets('Back waits for the latest save and ignores repeated Back',
      (tester) async {
    final persistence = DelayedPersistence();
    final game = Game(
      deck: Deck(),
      players: [Player('You'), Player('Esperanza')],
    );
    persistence.savedGame = game.deepCopy();

    await tester.pumpWidget(
      MaterialApp(
        home: GameHost(game: game, persistence: persistence),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(GameScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('draw-pile')));
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.binding.handlePopRoute();
    await tester.pump();

    expect(find.byType(GameScreen), findsOneWidget);
    // One save comes from the draw action; leaving queues the final snapshot.
    // The repeated Back request must not add another leave save.
    expect(persistence.saveCount, 1);

    persistence.saveGate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(GameScreen), findsNothing);
    expect(persistence.saveCount, 2);
    final restored = await persistence.loadGame();
    expect(restored, isNotNull);
    expect(restored!.players.first.hand, hasLength(1));
  });

  testWidgets('failed leave save stays visible and can be retried', (tester) async {
    final persistenceErrors = <String>[];
    final persistence = FailOncePersistence();
    final game = Game(deck: Deck(), players: [Player('You'), Player('Esperanza')]);
    persistence.savedGame = game.deepCopy();

    await tester.pumpWidget(MaterialApp(
      home: GameHost(
        game: game,
        persistence: persistence,
        onPersistenceError: persistenceErrors.add,
      ),
    ));
    await tester.pumpAndSettle();

    persistence.failNextSave = true;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.text('No se pudo guardar la partida.'), findsOneWidget);
    expect(persistenceErrors,
        ['Failed to save game: Bad state: controlled save failure']);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(GameScreen), findsNothing);
    expect(persistence.saveCount, 2);
  });

  testWidgets('failed leave save resumes a pending AI turn once', (tester) async {
    final persistenceErrors = <String>[];
    final persistence = FailOncePersistence()..failNextSave = true;
    final game = Game(
      deck: Deck(),
      players: [Player('You'), Player('Esperanza')],
    )
      ..currentPlayerIndex = 1
      ..phase = GamePhase.playing
      ..hasDrawnThisTurn = false;
    game.players[1].hand.addAll(const [
      CardModel(id: 900, rank: 2, suit: SpanishSuit.bastos),
      CardModel(id: 901, rank: 3, suit: SpanishSuit.bastos),
      CardModel(id: 902, rank: 4, suit: SpanishSuit.bastos),
    ]);
    game.players[0].hand.add(
      const CardModel(id: 903, rank: 5, suit: SpanishSuit.oros),
    );
    final initialAiHandLength = game.players[1].hand.length;
    persistence.savedGame = game.deepCopy();

    await tester.pumpWidget(MaterialApp(
      home: GameHost(
        game: game,
        persistence: persistence,
        onPersistenceError: persistenceErrors.add,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();

    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.text('No se pudo guardar la partida.'), findsOneWidget);
    expect(persistenceErrors,
        ['Failed to save game: Bad state: controlled save failure']);
    await pumpAiTurnToCompletion(tester, game);
    expect(game.currentPlayerIndex, 0);
    expect(game.phase, GamePhase.playing);
    expect(game.players[1].hand, hasLength(initialAiHandLength));
    expect(persistence.saveCount, 2);
  });

  testWidgets('failed leave save resumes an interrupted two-meld AI opening', (
    tester,
  ) async {
    final errors = <String>[];
    final persistence = FailOncePersistence()..failNextSave = true;
    final deck = Deck()..cards.clear();
    final game = Game(
      deck: deck,
      players: [Player('You'), Player('Esperanza')],
    )
      ..currentPlayerIndex = 1
      ..firstTurnOfRound = false
      ..hasDrawnThisTurn = true;
    game.players[1].hand.addAll(const [
      CardModel(id: 940, rank: 13, suit: SpanishSuit.bastos),
      CardModel(id: 941, rank: 13, suit: SpanishSuit.copas),
      CardModel(id: 942, rank: 13, suit: SpanishSuit.oros),
      CardModel(id: 943, rank: 7, suit: SpanishSuit.oros),
      CardModel(id: 944, rank: 8, suit: SpanishSuit.oros),
      CardModel(id: 945, rank: 9, suit: SpanishSuit.oros),
      CardModel(id: 946, rank: 2, suit: SpanishSuit.copas),
      CardModel(id: 947, rank: 3, suit: SpanishSuit.bastos),
    ]);
    final expectedIds = [
      ...game.deck.cards,
      ...game.discardPile,
      ...game.players.expand((player) => player.hand),
      ...game.players.expand((player) => player.melds).expand((meld) => meld.cards),
    ].map((card) => card.id).toSet();
    final initialPlan = AiService(game: game).planTurn();
    expect(initialPlan.actions, hasLength(3));
    expect(initialPlan.actions.first.kind, AiTurnActionKind.newMeld);
    expect(initialPlan.actions.first.stateAfter.players[1].openingPoints,
        lessThan(51));

    await pumpHostEntranceBeforeAiDeadline(
      tester,
      game: game,
      persistence: persistence,
      onPersistenceError: errors.add,
    );
    final firstMeldMovement = find.byKey(ValueKey(
      'ai-moving-card-${initialPlan.actions.first.cardIds.first}',
    ));
    for (var tick = 0;
        tick < 15 && game.players[1].melds.isEmpty;
        tick++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(game.players[1].melds, hasLength(1));
    expect(game.players[1].openingState, OpeningState.inProgress);
    expect(game.players[1].openingPoints, lessThan(51));
    for (var frame = 0;
        frame < 8 && firstMeldMovement.evaluate().isEmpty;
        frame++) {
      await tester.pump();
    }
    expect(firstMeldMovement, findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.text('No se pudo guardar la partida.'), findsOneWidget);
    expect(errors, ['Failed to save game: Bad state: controlled save failure']);
    expect(game.players[1].melds, hasLength(1));
    expect(game.players[1].openingState, OpeningState.inProgress);
    expect(game.players[1].openingPoints, lessThan(51));
    expect(persistence.saveCount, 1);

    await pumpAiTurnToCompletion(tester, game);
    await pumpUntilSaveCount(tester, () => persistence.saveCount, 2);
    expect(game.players[1].hasOpened, isTrue);
    expect(game.players[1].openingState, OpeningState.completed);
    expect(game.players[1].openingPoints, 54);
    expect(game.players[1].openingMeldCardIds, isEmpty);
    expect(game.players[1].melds, hasLength(2));
    expect(game.players[1].hand, hasLength(1));
    expect(game.currentPlayerIndex, 0);
    expect(game.turnId, 1);
    expect(game.matchHistory, isEmpty);
    expect(persistence.saveCount, 2);
    final finalIds = [
      ...game.deck.cards,
      ...game.discardPile,
      ...game.players.expand((player) => player.hand),
      ...game.players.expand((player) => player.melds).expand((meld) => meld.cards),
    ].map((card) => card.id).toList();
    expect(finalIds, hasLength(expectedIds.length));
    expect(finalIds.toSet(), expectedIds);
    expect(finalIds.toSet(), hasLength(finalIds.length));

    await tester.pump(const Duration(seconds: 3));
    expect(game.currentPlayerIndex, 0);
    expect(game.turnId, 1);
    expect(persistence.saveCount, 2);
  });
}
