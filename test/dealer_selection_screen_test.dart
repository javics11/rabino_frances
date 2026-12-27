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
import 'package:rabino_frances/services/player_name_settings.dart';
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

class _RetryPersistence implements GamePersistence {
  _RetryPersistence({this.failFirstSave = false});

  final bool failFirstSave;
  bool _failedFirstSave = false;
  int attempts = 0;
  bool failNextSave = false;
  bool failTransitionOnce = true;
  int failedTransitionWrites = 0;
  int successfulTransitionWrites = 0;
  final List<Game> successful = [];

  @override
  Future<bool> hasSavedGame() async => successful.isNotEmpty;
  @override
  Future<Game?> loadGame() async => successful.isEmpty ? null : successful.last.deepCopy();
  @override
  Future<void> deleteSavedGame() async {}
  @override
  Future<void> saveGame(Game game) async {
    attempts++;
    if (failNextSave) {
      failNextSave = false;
      throw StateError('controlled leave failure');
    }
    if (failFirstSave && !_failedFirstSave) {
      _failedFirstSave = true;
      throw StateError('controlled leave failure');
    }
    final transition =
        game.phase == GamePhase.playing && game.dealerSelection == null;
    if (transition && failTransitionOnce) {
      failedTransitionWrites++;
      failTransitionOnce = false;
      throw StateError('controlled failure');
    }
    if (transition) successfulTransitionWrites++;
    successful.add(game.deepCopy());
  }
}

void main() {
  Future<void> openSelectionFromHost(
    WidgetTester tester, {
    required Game game,
    required GamePersistence persistence,
    required void Function(String message) onPersistenceError,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              key: const ValueKey('open-dealer-selection'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => DealerSelectionScreen(
                  game: game,
                  persistence: persistence,
                  playerNameSettings: InMemoryPlayerNameSettings(),
                  onPersistenceError: onPersistenceError,
                ),
              )),
              child: const Text('Open dealer selection'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('open-dealer-selection')));
    await tester.pumpAndSettle();
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
  }

  Future<void> pumpCurrentGameNavigation(WidgetTester tester) async {
    final gameScreen = find.byType(GameScreen);
    for (var pump = 0;
        pump < 3 && gameScreen.evaluate().isEmpty;
        pump++) {
      await tester.pump();
    }
    expect(gameScreen, findsOneWidget);
    expect(
      ModalRoute.of(tester.element(gameScreen))!.isCurrent,
      isTrue,
      reason: 'GameScreen must be current after its transition save succeeds.',
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(gameScreen, findsOneWidget);
  }

  Game completedSelectionGame() {
    final game = _selectionGame();
    expect(game.drawDealerSelectionCard(0, cardIndex: 0), isTrue);
    expect(game.drawDealerSelectionCard(1, cardIndex: 0), isTrue);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.dealerSelection!.completed, isTrue);
    return game;
  }

  testWidgets('first-round transition begins after the two-second delay', (
    tester,
  ) async {
    expect(dealerSelectionTransitionDelay, const Duration(seconds: 2));
    final game = completedSelectionGame()..startingPlayerIndex = 0;
    final persistence = _RetryPersistence()..failTransitionOnce = false;
    await tester.pumpWidget(MaterialApp(
      home: DealerSelectionScreen(
        game: game,
        persistence: persistence,
        playerNameSettings: InMemoryPlayerNameSettings(),
      ),
    ));

    await tester.pump(dealerSelectionTransitionDelay -
        const Duration(milliseconds: 1));
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.players.every((player) => player.hand.isEmpty), isTrue);
    expect(persistence.successfulTransitionWrites, 0);
    expect(find.byType(DealerSelectionScreen), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(game.phase, GamePhase.playing);
    expect(game.dealerSelection, isNull);
    expect(persistence.successfulTransitionWrites, 1);
    expect(find.byType(GameScreen), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(game.players[0].hand, hasLength(15));
    expect(game.players[1].hand, hasLength(14));
  });

  testWidgets('failed dealer selection leave can be retried', (tester) async {
    final persistenceErrors = <String>[];
    final game = _selectionGame();
    final persistence = _RetryPersistence(failFirstSave: true);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => DealerSelectionScreen(
            game: game,
            persistence: persistence,
            playerNameSettings: InMemoryPlayerNameSettings(),
            onPersistenceError: persistenceErrors.add,
          ),
        )),
        child: const Text('Open selection'),
      ),
    ))));
    await tester.tap(find.text('Open selection'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(find.text('No se pudo guardar la partida.'), findsOneWidget);
    expect(persistenceErrors, [
      'Failed to save dealer selection: Bad state: controlled leave failure',
    ]);
    expect(game.phase, GamePhase.dealerSelection);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(find.text('Open selection'), findsOneWidget);
    expect(persistence.attempts, 2);
  });

  testWidgets('failed leave resumes the pending AI selection', (tester) async {
    final errors = <String>[];
    final game = _selectionGame();
    final persistence = _RetryPersistence();
    await openSelectionFromHost(
      tester,
      game: game,
      persistence: persistence,
      onPersistenceError: errors.add,
    );

    await tester.tap(find.byKey(const ValueKey('dealer-selection-pile')));
    await tester.pump();
    final humanCardId = game.dealerSelection!.currentRoundDraws[0]!.id;
    expect(game.phase, GamePhase.dealerSelection);
    expect(game.dealerSelection!.currentRoundDraws.keys, [0]);
    expect(persistence.attempts, 1);

    persistence.failNextSave = true;
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(find.text('No se pudo guardar la partida.'), findsOneWidget);
    expect(errors, [
      'Failed to save dealer selection: Bad state: controlled leave failure',
    ]);
    expect(game.dealerSelection!.currentRoundDraws[0]!.id, humanCardId);
    expect(game.dealerSelection!.currentRoundDraws.containsKey(1), isFalse);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(game.dealerSelection!.currentRoundDraws.keys, [0, 1]);
    expect(game.dealerSelection!.currentRoundDraws[0]!.id, humanCardId);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(persistence.attempts, 3);
    expect(persistence.successful, hasLength(2));
    expect(
      game.dealerSelection!.currentRoundDraws.values.map((card) => card.id).toSet(),
      hasLength(2),
    );
  });

  testWidgets('failed leave resumes the pending first-match transition', (
    tester,
  ) async {
    final errors = <String>[];
    final game = completedSelectionGame()..startingPlayerIndex = 0;
    final persistence = _RetryPersistence(failFirstSave: true)
      ..failTransitionOnce = false;
    await openSelectionFromHost(
      tester,
      game: game,
      persistence: persistence,
      onPersistenceError: errors.add,
    );
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.players.every((player) => player.hand.isEmpty), isTrue);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(find.text('No se pudo guardar la partida.'), findsOneWidget);
    expect(errors, [
      'Failed to save dealer selection: Bad state: controlled leave failure',
    ]);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.dealerSelection, isNotNull);
    expect(persistence.successfulTransitionWrites, 0);

    await tester.pump(dealerSelectionTransitionDelay);
    await tester.pump();
    expect(persistence.successfulTransitionWrites, 1);
    await pumpCurrentGameNavigation(tester);
    expect(game.phase, GamePhase.playing);
    expect(game.dealerSelection, isNull);
    expect(game.startingPlayerIndex, 0);
    for (var index = 0; index < game.players.length; index++) {
      expect(game.players[index].hand, hasLength(index == 0 ? 15 : 14));
    }
    expect(persistence.successfulTransitionWrites, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(persistence.successfulTransitionWrites, 1);
    expect(game.players[0].hand, hasLength(15));
    expect(game.players[1].hand, hasLength(14));
  });

  testWidgets('failed leave preserves the first-match retry action', (
    tester,
  ) async {
    final errors = <String>[];
    final game = completedSelectionGame()..startingPlayerIndex = 0;
    final persistence = _RetryPersistence();
    await openSelectionFromHost(
      tester,
      game: game,
      persistence: persistence,
      onPersistenceError: errors.add,
    );

    await tester.pump(dealerSelectionTransitionDelay);
    await tester.pump();
    final retryButton = find.byKey(
      const ValueKey('retry-first-match-button'),
    );
    expect(retryButton, findsOneWidget);
    expect(persistence.failedTransitionWrites, 1);
    expect(persistence.successfulTransitionWrites, 0);

    persistence.failNextSave = true;
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(find.text('No se pudo guardar la partida.'), findsOneWidget);
    expect(find.byKey(const ValueKey('retry-first-match-button')), findsOneWidget);
    expect(errors, [
      'Failed to save dealer selection: Bad state: controlled failure',
      'Failed to save dealer selection: Bad state: controlled leave failure',
    ]);

    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(find.byKey(const ValueKey('retry-first-match-button')), findsOneWidget);
    expect(persistence.failedTransitionWrites, 1);
    expect(persistence.successfulTransitionWrites, 0);

    await tester.tap(retryButton);
    await tester.pump();
    await tester.pump(dealerSelectionTransitionDelay);
    await tester.pump();
    expect(persistence.successfulTransitionWrites, 1);
    await pumpCurrentGameNavigation(tester);
    expect(game.phase, GamePhase.playing);
    expect(persistence.failedTransitionWrites, 1);
    expect(persistence.successfulTransitionWrites, 1);
  });

  testWidgets('successful leave does not resume cancelled AI selection', (
    tester,
  ) async {
    final errors = <String>[];
    final game = _selectionGame();
    final persistence = _RetryPersistence();
    await openSelectionFromHost(
      tester,
      game: game,
      persistence: persistence,
      onPersistenceError: errors.add,
    );
    await tester.tap(find.byKey(const ValueKey('dealer-selection-pile')));
    await tester.pump();
    final humanCardId = game.dealerSelection!.currentRoundDraws[0]!.id;
    expect(game.dealerSelection!.currentRoundDraws, hasLength(1));
    expect(persistence.attempts, 1);

    await tester.tap(
      find.byKey(const ValueKey('dealer-selection-home-button')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(find.text('Open dealer selection'), findsOneWidget);
    expect(persistence.attempts, 2);
    expect(errors, isEmpty);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(game.phase, GamePhase.dealerSelection);
    expect(game.dealerSelection!.currentRoundDraws, hasLength(1));
    expect(game.dealerSelection!.currentRoundDraws[0]!.id, humanCardId);
    expect(game.dealerSelection!.currentRoundDraws.containsKey(1), isFalse);
    expect(persistence.attempts, 2);
    expect(persistence.successfulTransitionWrites, 0);
    expect(find.byType(DealerSelectionScreen), findsNothing);
  });

  testWidgets('failed first-round transition restores selection and retries',
      (tester) async {
    final persistenceErrors = <String>[];
    final game = _selectionGame();
    final persistence = _RetryPersistence();
    await tester.pumpWidget(MaterialApp(home: DealerSelectionScreen(
      game: game,
      persistence: persistence,
      playerNameSettings: InMemoryPlayerNameSettings(),
      onPersistenceError: persistenceErrors.add,
    )));
    await tester.tap(find.byKey(const ValueKey('dealer-selection-pile')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(DealerSelectionScreen), findsOneWidget);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.dealerSelection, isNotNull);
    expect(game.players.every((player) => player.hand.isEmpty), isTrue);
    expect(find.text('No se pudo guardar la partida.'), findsOneWidget);
    expect(persistenceErrors, [
      'Failed to save dealer selection: Bad state: controlled failure',
    ]);
    expect(find.text('La partida está lista para comenzar. Vuelve a intentarlo.'),
        findsOneWidget);

    final retryButton = find.byKey(
      const ValueKey('retry-first-match-button'),
    );
    expect(find.byType(GameScreen), findsNothing);
    expect(retryButton, findsOneWidget);
    expect(persistence.failedTransitionWrites, 1);
    await tester.tap(retryButton);
    await tester.pump();
    await tester.pump(dealerSelectionTransitionDelay);
    await tester.pumpAndSettle();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.byType(DealerSelectionScreen), findsNothing);
    expect(game.phase, GamePhase.playing);
    expect(game.dealerSelection, isNull);
    expect(game.startingPlayerIndex, isNotNull);
    for (var index = 0; index < game.players.length; index++) {
      final expectedCount = index == game.startingPlayerIndex ? 15 : 14;
      expect(
        game.players[index].hand.length,
        expectedCount,
        reason: 'Incorrect hand size for player $index',
      );
    }
    expect(
      game.players.fold<int>(0, (total, player) => total + player.hand.length),
      29,
    );
    expect(persistence.failedTransitionWrites, 1);
    expect(persistence.successfulTransitionWrites, 1);
  });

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
