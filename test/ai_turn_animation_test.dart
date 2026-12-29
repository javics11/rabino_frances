import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/screens/game_screen.dart';
import 'package:rabino_frances/services/ai_service.dart';
import 'package:rabino_frances/services/game_persistence.dart';
import 'package:rabino_frances/widgets/card_back_widget.dart';
import 'package:rabino_frances/widgets/card_widget.dart';
import 'package:rabino_frances/widgets/meld_orientation.dart';

CardModel _card(int id, int rank, SpanishSuit suit) =>
    CardModel(id: id, rank: rank, suit: suit);

Game _extensionGame({bool closesRound = false}) {
  final deck = Deck()..cards.clear();
  final players = [Player('Human'), Player('AI')];
  final game = Game(deck: deck, players: players)
    ..currentPlayerIndex = 1
    ..firstTurnOfRound = false
    ..hasDrawnThisTurn = true;
  players[1]
    ..hasOpened = true
    ..openingState = OpeningState.completed;
  players[0].melds.add(Meld(cards: [
    _card(90, 5, SpanishSuit.oros),
    _card(91, 6, SpanishSuit.oros),
    _card(92, 7, SpanishSuit.oros),
  ]));
  players[1].hand.addAll([
    _card(100, 8, SpanishSuit.oros),
    if (!closesRound) _card(101, 2, SpanishSuit.copas),
    if (!closesRound) _card(102, 3, SpanishSuit.bastos),
  ]);
  return game;
}

Game _newMeldGame() {
  final deck = Deck()..cards.clear();
  final players = [Player('Human'), Player('AI')];
  final game = Game(deck: deck, players: players)
    ..currentPlayerIndex = 1
    ..firstTurnOfRound = false
    ..hasDrawnThisTurn = true;
  players[1]
    ..hasOpened = true
    ..openingState = OpeningState.completed
    ..hand.addAll([
      _card(110, 11, SpanishSuit.espadas),
      _card(111, 12, SpanishSuit.espadas),
      _card(112, 13, SpanishSuit.espadas),
      _card(113, 2, SpanishSuit.copas),
      _card(114, 3, SpanishSuit.bastos),
    ]);
  return game;
}

Game _stockDrawThenMeldGame() {
  final deck = Deck()..cards.clear();
  deck.cards.add(_card(202, 6, SpanishSuit.oros));
  final players = [Player('Human'), Player('AI')];
  final game = Game(deck: deck, players: players)
    ..currentPlayerIndex = 1
    ..firstTurnOfRound = false
    ..hasDrawnThisTurn = false;
  players[1]
    ..hasOpened = true
    ..openingState = OpeningState.completed
    ..hand.addAll([
      _card(200, 4, SpanishSuit.oros),
      _card(201, 5, SpanishSuit.oros),
      _card(203, 2, SpanishSuit.copas),
    ]);
  return game;
}

Game _discardDrawThenMeldGame() {
  final deck = Deck()..cards.clear();
  final players = [Player('Human'), Player('AI')];
  final game = Game(deck: deck, players: players)
    ..currentPlayerIndex = 1
    ..firstTurnOfRound = false
    ..hasDrawnThisTurn = false
    ..discardPile.addAll([
      _card(300, 3, SpanishSuit.bastos),
      _card(302, 6, SpanishSuit.oros),
    ]);
  players[1]
    ..hasOpened = true
    ..openingState = OpeningState.completed
    ..hand.addAll([
      _card(303, 4, SpanishSuit.oros),
      _card(304, 5, SpanishSuit.oros),
      _card(305, 2, SpanishSuit.copas),
      _card(306, 3, SpanishSuit.copas),
    ]);
  return game;
}

Game _sideMeldAnimationGame({
  required bool extension,
  int playerIndex = 1,
}) {
  final deck = Deck()..cards.clear();
  final players = [
    Player('Human'),
    Player('Right AI'),
    Player('Top'),
    Player('Left AI'),
  ];
  final game = Game(deck: deck, players: players)
    ..currentPlayerIndex = playerIndex
    ..firstTurnOfRound = false
    ..hasDrawnThisTurn = true;
  final ai = players[playerIndex]
    ..hasOpened = true
    ..openingState = OpeningState.completed;
  if (extension) {
    ai.melds.add(Meld(cards: [
      _card(810, 5, SpanishSuit.oros),
      _card(811, 6, SpanishSuit.oros),
      _card(812, 7, SpanishSuit.oros),
    ]));
    ai.hand.addAll([
      _card(813, 8, SpanishSuit.oros),
      _card(814, 2, SpanishSuit.copas),
      _card(815, 3, SpanishSuit.bastos),
    ]);
  } else {
    ai.hand.addAll([
      _card(820, 11, SpanishSuit.espadas),
      _card(821, 12, SpanishSuit.espadas),
      _card(822, 13, SpanishSuit.espadas),
      _card(823, 2, SpanishSuit.copas),
      _card(824, 3, SpanishSuit.bastos),
    ]);
  }
  return game;
}

Game _jokerRecoveryAnimationGame() {
  final deck = Deck()..cards.clear();
  final players = [Player('Human'), Player('AI')];
  final game = Game(deck: deck, players: players)
    ..currentPlayerIndex = 1
    ..firstTurnOfRound = false
    ..hasDrawnThisTurn = true;
  final joker = CardModel(id: 1203, isJoker: true);
  players[1]
    ..hasOpened = true
    ..openingState = OpeningState.completed
    ..melds.add(Meld(
      cards: [
        _card(1200, 10, SpanishSuit.bastos),
        _card(1201, 10, SpanishSuit.copas),
        _card(1202, 10, SpanishSuit.oros),
        joker,
      ],
      jokerAssignments: {
        joker.id: const JokerAssignment(
          jokerId: 1203,
          rank: 10,
          suit: SpanishSuit.espadas,
        ),
      },
    ))
    ..hand.addAll([
      _card(1204, 10, SpanishSuit.espadas),
      _card(1205, 9, SpanishSuit.bastos),
      _card(1206, 8, SpanishSuit.copas),
    ]);
  return game;
}

Game _sideJokerRecoveryAnimationGame(int ownerIndex) {
  final deck = Deck()..cards.clear();
  final players = [
    Player('Human'),
    Player('Right AI'),
    Player('Top'),
    Player('Left AI'),
  ];
  final game = Game(deck: deck, players: players)
    ..currentPlayerIndex = ownerIndex
    ..firstTurnOfRound = false
    ..hasDrawnThisTurn = true;
  final meldOwnerIndex = ownerIndex == 1 ? 3 : 1;
  final joker = CardModel(id: 1203, isJoker: true);
  players[meldOwnerIndex].melds.add(Meld(
      cards: [
        _card(1200, 10, SpanishSuit.bastos),
        _card(1201, 10, SpanishSuit.copas),
        _card(1202, 10, SpanishSuit.oros),
        joker,
      ],
      jokerAssignments: {
        joker.id: const JokerAssignment(
          jokerId: 1203,
          rank: 10,
          suit: SpanishSuit.espadas,
        ),
      },
    ));
  players[ownerIndex]
    ..hasOpened = true
    ..openingState = OpeningState.completed
    ..hand.addAll([
      _card(1204, 10, SpanishSuit.espadas),
      _card(1205, 9, SpanishSuit.bastos),
      _card(1206, 8, SpanishSuit.copas),
    ]);
  return game;
}

Set<int> _allIds(Game game) => [
      ...game.deck.cards,
      ...game.discardPile,
      ...game.players.expand((player) => player.hand),
      ...game.players.expand((player) => player.melds).expand((meld) => meld.cards),
    ].map((card) => card.id).toSet();

void _expectConserved(Game game, Set<int> expectedIds) {
  final cards = [
    ...game.deck.cards,
    ...game.discardPile,
    ...game.players.expand((player) => player.hand),
    ...game.players.expand((player) => player.melds).expand((meld) => meld.cards),
  ];
  final ids = cards.map((card) => card.id).toList();
  expect(ids, hasLength(expectedIds.length));
  expect(ids.toSet(), expectedIds);
  expect(ids.toSet(), hasLength(ids.length));
}

void _expectSameGameState(Game actual, Game expected) {
  expect(actual.phase, expected.phase);
  expect(actual.currentPlayerIndex, expected.currentPlayerIndex);
  expect(actual.turnId, expected.turnId);
  expect(actual.hasDrawnThisTurn, expected.hasDrawnThisTurn);
  expect(actual.deck.cards.map((card) => card.id),
      expected.deck.cards.map((card) => card.id));
  expect(actual.discardPile.map((card) => card.id),
      expected.discardPile.map((card) => card.id));
  expect(actual.matchHistory.length, expected.matchHistory.length);
  for (var index = 0; index < actual.players.length; index++) {
    final actualPlayer = actual.players[index];
    final expectedPlayer = expected.players[index];
    expect(actualPlayer.hand.map((card) => card.id),
        expectedPlayer.hand.map((card) => card.id));
    expect(actualPlayer.hasOpened, expectedPlayer.hasOpened);
    expect(actualPlayer.openingPoints, expectedPlayer.openingPoints);
    expect(actualPlayer.melds.length, expectedPlayer.melds.length);
    for (var meldIndex = 0; meldIndex < actualPlayer.melds.length; meldIndex++) {
      expect(actualPlayer.melds[meldIndex].cards.map((card) => card.id),
          expectedPlayer.melds[meldIndex].cards.map((card) => card.id));
      expect(actualPlayer.melds[meldIndex].jokerAssignments,
          expectedPlayer.melds[meldIndex].jokerAssignments);
    }
  }
}

bool _actionIsApplied(
  Game game,
  Game beforeAction,
  AiTurnAction action,
) {
  if (action.kind == AiTurnActionKind.draw) {
    final owner = action.ownerPlayerIndex;
    return owner != null &&
        game.players[owner].hand.any((card) => card.id == action.cardIds.single);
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
  final ownerIndex = action.ownerPlayerIndex;
  final meldIndex = action.meldIndex;
  if (ownerIndex == null || meldIndex == null) return false;
  final player = game.players[ownerIndex];
  if (meldIndex >= player.melds.length) return false;
  final beforeMeldIds = meldIndex < beforeAction.players[ownerIndex].melds.length
      ? beforeAction.players[ownerIndex].melds[meldIndex].cards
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
  final meldIds = player.melds[meldIndex].cards.map((card) => card.id).toSet();
  final actingPlayer = game.players[game.currentPlayerIndex];
  return action.cardIds.every(meldIds.contains) &&
      action.recoveredJokerIds.every(
        (id) => actingPlayer.hand.any((card) => card.id == id),
      );
}

Future<void> _pumpUntilAiAnimationStarts(
  WidgetTester tester,
  Game game,
  Game beforeAction,
  AiTurnAction action,
) async {
  final movingCard = find.byKey(
    ValueKey('ai-moving-card-${action.cardIds.first}'),
  );
  for (var tick = 0;
      tick < 15 && !_actionIsApplied(game, beforeAction, action);
      tick++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(
    _actionIsApplied(game, beforeAction, action),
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
}

class _CountingPersistence implements GamePersistence {
  int saves = 0;
  Game? savedGame;

  @override
  Future<bool> hasSavedGame() async => savedGame != null;

  @override
  Future<void> saveGame(Game game) async {
    saves++;
    savedGame = game.deepCopy();
  }

  @override
  Future<Game?> loadGame() async => savedGame?.deepCopy();

  @override
  Future<void> deleteSavedGame() async => savedGame = null;
}

void main() {
  test('AI action duration has one 500 ms default', () {
    expect(aiActionAnimationDuration, const Duration(milliseconds: 500));
  });

  test('AI turn plans preserve new meld action before discard', () {
    final game = _newMeldGame();
    final expected = game.deepCopy();
    AiService(game: expected).playTurn();
    final handBefore = game.players[1].hand.map((card) => card.id).toList();
    final plan = AiService(game: game).planTurn();

    expect(plan.stateBeforeActions, isNotNull);
    expect(plan.actions.map((action) => action.kind), [
      AiTurnActionKind.newMeld,
      AiTurnActionKind.discard,
    ]);
    expect(plan.actions.first.cardIds.toSet(), {110, 111, 112});
    expect(game.players[1].hand.map((card) => card.id).toList(), handBefore);
    expect(game.players[1].melds, isEmpty);
    _expectSameGameState(plan.finalState, expected);
  });

  test('AI plan records a recovered Joker as a separate movement', () {
    final game = Game(
      deck: Deck()..cards.clear(),
      players: [Player('Human'), Player('AI')],
    )
      ..currentPlayerIndex = 1
      ..firstTurnOfRound = false
      ..hasDrawnThisTurn = true;
    final joker = CardModel(id: 1203, isJoker: true);
    game.players[0].melds.add(Meld(
      cards: [
        _card(1200, 10, SpanishSuit.bastos),
        _card(1201, 10, SpanishSuit.copas),
        _card(1202, 10, SpanishSuit.oros),
        joker,
      ],
      jokerAssignments: {
        joker.id: const JokerAssignment(
          jokerId: 1203,
          rank: 10,
          suit: SpanishSuit.espadas,
        ),
      },
    ));
    game.players[1]
      ..hasOpened = true
      ..openingState = OpeningState.completed
      ..hand.addAll([
        _card(1204, 10, SpanishSuit.espadas),
        _card(1205, 9, SpanishSuit.bastos),
        _card(1206, 9, SpanishSuit.copas),
      ]);

    final plan = AiService(game: game).planTurn();
    expect(plan.actions.first.kind, AiTurnActionKind.meldExtension);
    expect(plan.actions.first.recoveredJokerIds, [1203]);
    expect(plan.actions.first.stateAfter.players[1].hand.map((card) => card.id),
        contains(1203));
    expect(game.players[0].melds.single.cards, contains(joker));
    expect(game.players[1].hand.map((card) => card.id), [1204, 1205, 1206]);
  });

  testWidgets('recovered Joker animates from its meld slot to its own hand slot', (
    tester,
  ) async {
    final game = _jokerRecoveryAnimationGame();
    final expectedIds = _allIds(game);
    final plan = AiService(game: game).planTurn();
    final extension = plan.actions.first;
    expect(extension.kind, AiTurnActionKind.meldExtension);
    expect(extension.recoveredJokerIds, [1203]);
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(
        game: game,
        persistence: _CountingPersistence(),
        aiActionDuration: const Duration(milliseconds: 300),
      ),
    ));

    final jokerOnTable = find.byWidgetPredicate(
      (widget) => widget is CardWidget && widget.card.id == 1203,
    );
    expect(jokerOnTable, findsOneWidget);
    final sourceRect = tester.getRect(jokerOnTable);
    await _pumpUntilAiAnimationStarts(
      tester,
      game,
      plan.stateBeforeActions!,
      extension,
    );

    final movingJoker = find.byKey(const ValueKey('ai-moving-card-1203'));
    expect(movingJoker, findsOneWidget);
    final movementStart = tester.getRect(movingJoker);
    expect(movementStart.center.dx, closeTo(sourceRect.center.dx, 1));
    expect(movementStart.center.dy, closeTo(sourceRect.center.dy, 1));
    final handSlot = find.byKey(const ValueKey('player-hand-card-1203'));
    expect(handSlot, findsOneWidget);
    final handSlotRect = tester.getRect(handSlot);

    await tester.pump(); // Establish the movement ticker's initial frame.
    await tester.pump(const Duration(milliseconds: 299));
    final movementEnd = tester.getRect(movingJoker);
    expect(movementEnd.center.dx, closeTo(handSlotRect.center.dx, 1));
    expect(movementEnd.center.dy, closeTo(handSlotRect.center.dy, 1));
    expect(movementEnd.width, closeTo(handSlotRect.width, .01));
    expect(movementEnd.height, closeTo(handSlotRect.height, .01));
    expect(game.players[1].hand.map((card) => card.id), contains(1203));
    _expectConserved(game, expectedIds);

    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump();
    expect(movingJoker, findsNothing);
    expect(game.players[1].hand.map((card) => card.id), contains(1203));
    _expectConserved(game, expectedIds);
  });

  testWidgets('Joker recovery targets the correct slot for both side seats', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final orientation in MeldOrientation.values) {
      for (final ownerIndex in [1, 3]) {
        final game = _sideJokerRecoveryAnimationGame(ownerIndex);
        final expectedIds = _allIds(game);
        final plan = AiService(game: game).planTurn();
        final action = plan.actions.first;
        expect(action.kind, AiTurnActionKind.meldExtension);
        expect(action.ownerPlayerIndex, ownerIndex == 1 ? 3 : 1);
        expect(action.recoveredJokerIds, [1203]);
        await tester.pumpWidget(MaterialApp(
          home: GameScreen(
            key: ValueKey('side-joker-$orientation-$ownerIndex'),
            game: game,
            persistence: _CountingPersistence(),
            initialMeldOrientation: orientation,
            aiActionDuration: const Duration(milliseconds: 300),
          ),
        ));
        await tester.tap(find.byKey(const ValueKey('options-menu')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final revealOption = find.byKey(
          const ValueKey('toggle-opponent-cards-menu-item'),
        );
        expect(revealOption, findsOneWidget);
        await tester.tap(revealOption);
        await tester.pumpAndSettle();

        final jokerOnTable = find.byWidgetPredicate(
          (widget) => widget is CardWidget && widget.card.id == 1203,
        );
        expect(jokerOnTable, findsOneWidget);
        final sourceRect = tester.getRect(jokerOnTable);
        await tester.pump(const Duration(milliseconds: 400));
        await _pumpUntilAiAnimationStarts(
          tester,
          game,
          plan.stateBeforeActions!,
          action,
        );

        final movingJoker = find.byKey(const ValueKey('ai-moving-card-1203'));
        expect(movingJoker, findsOneWidget);
        final startRect = tester.getRect(movingJoker);
        expect(startRect.center.dx, closeTo(sourceRect.center.dx, 1));
        expect(startRect.center.dy, closeTo(sourceRect.center.dy, 1));
        expect(startRect.width, closeTo(sourceRect.width, .01));
        expect(startRect.height, closeTo(sourceRect.height, .01));
        final seatName = ownerIndex == 1 ? 'right' : 'left';
        final handSlot = find.byKey(
          ValueKey('debug-opponent-card-$seatName-1203'),
        );
        expect(handSlot, findsOneWidget);
        final destination = tester.getRect(handSlot);

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 299));
        final endRect = tester.getRect(movingJoker);
        expect(endRect.center.dx, closeTo(destination.center.dx, 1));
        expect(endRect.center.dy, closeTo(destination.center.dy, 1));
        expect(endRect.width, closeTo(destination.width, .01));
        expect(endRect.height, closeTo(destination.height, .01));
        expect(game.players[ownerIndex].hand.map((card) => card.id), contains(1203));
        _expectConserved(game, expectedIds);

        await tester.pump(const Duration(milliseconds: 2));
        await tester.pump();
        expect(movingJoker, findsNothing);
        expect(handSlot, findsOneWidget);
        _expectConserved(game, expectedIds);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    }
  });

  testWidgets('stock draw animates face down before the AI meld', (tester) async {
    final game = _stockDrawThenMeldGame();
    final initialTurnId = game.turnId;
    final beforePlan = game.deepCopy();
    final expectedIds = _allIds(game);
    final plan = AiService(game: game).planTurn();
    _expectSameGameState(game, beforePlan);
    expect(plan.actions.map((action) => action.kind), [
      AiTurnActionKind.draw,
      AiTurnActionKind.newMeld,
      AiTurnActionKind.discard,
    ]);
    expect(plan.actions.first.cardIds, [202]);
    expect(plan.actions.first.drawSource, AiDrawSource.stock);
    final persistence = _CountingPersistence();
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(
        game: game,
        persistence: persistence,
        aiActionDuration: const Duration(milliseconds: 300),
      ),
    ));

    await _pumpUntilAiAnimationStarts(
      tester,
      game,
      plan.stateBeforeActions!,
      plan.actions.first,
    );
    final drawnCardMovement = find.byKey(
      const ValueKey('ai-moving-card-202'),
    );
    expect(
      find.descendant(
        of: drawnCardMovement,
        matching: find.byType(CardBackWidget),
      ),
      findsOneWidget,
      reason: 'Stock cards stay face down while moving to the AI hand.',
    );
    expect(game.players[1].hand.where((card) => card.id == 202), hasLength(1));
    expect(game.deck.cards, isEmpty);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pump();
    final meldMovement = find.byKey(const ValueKey('ai-moving-card-200'));
    for (var frame = 0; frame < 8 && meldMovement.evaluate().isEmpty; frame++) {
      await tester.pump();
    }
    expect(meldMovement, findsOneWidget,
        reason: 'The meld movement starts only after the stock draw completes.');
    expect(
      game.players[1].melds,
      hasLength(1),
      reason: 'The meld action is applied after the stock draw animation.',
    );
    expect(
      game.players[1].melds.single.cards.map((card) => card.id).toSet(),
      {200, 201, 202},
    );
    expect(
      find.byKey(const ValueKey('ai-moving-card-202')),
      findsOneWidget,
      reason: 'Card 202 moves again because it belongs to the new meld.',
    );
    expect(
      find.descendant(
        of: meldMovement,
        matching: find.byType(CardBackWidget),
      ),
      findsOneWidget,
      reason: 'Meld cards retain their face-down presentation at movement start.',
    );
    await tester.pump(); // Establish the meld AnimationController ticker.
    await tester.pump(const Duration(milliseconds: 240));
    expect(
      find.descendant(of: meldMovement, matching: find.byType(CardWidget)),
      findsOneWidget,
      reason: 'Meld cards reveal as they approach their destination.',
    );
    await tester.pump(const Duration(milliseconds: 61));
    await tester.pump();
    expect(meldMovement, findsNothing,
        reason: 'The meld movement finishes before the discard begins.');

    final discardAction = plan.actions[2];
    final discardMovement =
        find.byKey(ValueKey('ai-moving-card-${discardAction.cardIds.single}'));
    for (var frame = 0;
        frame < 8 && discardMovement.evaluate().isEmpty;
        frame++) {
      await tester.pump();
    }
    expect(discardMovement, findsOneWidget,
        reason: 'The final discard movement starts after the meld completes.');
    expect(game.discardPile, hasLength(1));
    expect(game.discardPile.single.id, discardAction.cardIds.single);
    void expectCompletedRound() {
      expect(game.phase, GamePhase.readyForNextMatch);
      expect(game.currentPlayerIndex, 1,
          reason: 'A closing discard does not rotate to another player.');
      expect(game.turnId, initialTurnId,
          reason: 'Round completion does not advance the turn ID.');
      expect(game.players[1].hand, isEmpty);
      expect(game.matchHistory, hasLength(1));
      expect(game.matchHistory.single.closingPlayerIndex, 1);
      expect(game.discardPile.single.id, discardAction.cardIds.single);
    }

    expectCompletedRound();
    expect(
      find.byKey(const ValueKey('scoreboard-next-match-button')),
      findsNothing,
      reason: 'The scoreboard waits for the final discard animation.',
    );

    await tester.pump(); // Establish the discard AnimationController ticker.
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pump();
    await tester.pump(); // Present the scoreboard after the sequence completes.
    expectCompletedRound();
    expect(
      find.byKey(const ValueKey('scoreboard-next-match-button')),
      findsOneWidget,
    );
    expect(persistence.saves, 1);
    _expectConserved(game, expectedIds);
  });

  testWidgets('discard pickup animates the selected card before revealing the next discard', (
    tester,
  ) async {
    final game = _discardDrawThenMeldGame();
    final beforePlan = game.deepCopy();
    final expectedIds = _allIds(game);
    final plan = AiService(game: game).planTurn();
    _expectSameGameState(game, beforePlan);
    expect(plan.actions.first.kind, AiTurnActionKind.draw);
    expect(plan.actions.first.cardIds, [302]);
    expect(plan.actions.first.drawSource, AiDrawSource.discard);
    final persistence = _CountingPersistence();
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(
        game: game,
        persistence: persistence,
        aiActionDuration: const Duration(milliseconds: 300),
      ),
    ));

    await _pumpUntilAiAnimationStarts(
      tester,
      game,
      plan.stateBeforeActions!,
      plan.actions.first,
    );
    final drawMovement = find.byKey(const ValueKey('ai-moving-card-302'));
    expect(
      find.descendant(of: drawMovement, matching: find.byType(CardWidget)),
      findsOneWidget,
      reason: 'A picked-up discard remains face up during its movement.',
    );
    final movingRank = find.descendant(
      of: drawMovement,
      matching: find.byKey(const ValueKey('card-corner-rank')),
    );
    expect(movingRank, findsOneWidget);
    expect(
      DefaultTextStyle.of(tester.element(movingRank)).style.color,
      Colors.black,
    );
    expect(game.discardPile.map((card) => card.id), [300]);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is CardWidget && widget.card.id == 300,
      ),
      findsNothing,
      reason: 'The next discard is held visually until pickup completes.',
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pump();
    expect(game.discardPile.map((card) => card.id), [300]);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is CardWidget && widget.card.id == 300,
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ai-moving-card-303')).evaluate().isNotEmpty ||
          find.byKey(const ValueKey('ai-moving-card-304')).evaluate().isNotEmpty,
      isTrue,
      reason: 'The meld action follows the completed discard pickup.',
    );
    _expectConserved(game, expectedIds);
  });

  testWidgets('previous top discard stays visible until the incoming discard arrives', (
    tester,
  ) async {
    final game = _extensionGame()
      ..discardPile.add(_card(93, 4, SpanishSuit.espadas));
    final expectedIds = _allIds(game);
    final plan = AiService(game: game).planTurn();
    expect(plan.actions.last.kind, AiTurnActionKind.discard);
    final incomingId = plan.actions.last.cardIds.single;
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(
        game: game,
        persistence: _CountingPersistence(),
        aiActionDuration: const Duration(milliseconds: 300),
      ),
    ));

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await _pumpUntilAiAnimationStarts(
      tester,
      game,
      plan.stateBeforeActions!,
      plan.actions.first,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pump();
    final incomingMovement = find.byKey(ValueKey('ai-moving-card-$incomingId'));
    for (var frame = 0;
        frame < 8 && incomingMovement.evaluate().isEmpty;
        frame++) {
      await tester.pump();
    }
    expect(incomingMovement, findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is CardWidget && widget.card.id == 93,
      ),
      findsOneWidget,
      reason: 'The prior top discard remains visible while the new card moves.',
    );
    expect(game.discardPile.last.id, incomingId);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.byWidgetPredicate(
        (widget) => widget is CardWidget && widget.card.id == incomingId,
      ),
      findsOneWidget,
      reason: 'The incoming card is rendered once in the movement overlay.',
    );
    expect(
      find.byWidgetPredicate(
        (widget) => widget is CardWidget && widget.card.id == 93,
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 51));
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is CardWidget && widget.card.id == 93,
      ),
      findsNothing,
    );
    expect(
      find.byWidgetPredicate(
        (widget) => widget is CardWidget && widget.card.id == incomingId,
      ),
      findsOneWidget,
    );
    _expectConserved(game, expectedIds);
  });

  testWidgets('new AI meld is placed once and then its discard follows', (
    tester,
  ) async {
    final game = _newMeldGame();
    final beforePlan = game.deepCopy();
    final plan = AiService(game: game).planTurn();
    expect(plan.stateBeforeActions, isNotNull);
    final normalTurn = game.deepCopy();
    AiService(game: normalTurn).playTurn();
    _expectSameGameState(game, beforePlan);
    _expectSameGameState(plan.finalState, normalTurn);
    final expectedIds = _allIds(game);
    final persistence = _CountingPersistence();
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(
        game: game,
        persistence: persistence,
        aiActionDuration: const Duration(milliseconds: 300),
      ),
    ));

    expect(plan.actions, hasLength(2));
    expect(plan.actions.first.kind, AiTurnActionKind.newMeld);
    expect(game.players[1].melds, isEmpty,
        reason: 'The new meld must not exist before the first AI action.');
    final screenGame = tester.widget<GameScreen>(find.byType(GameScreen)).game;
    expect(
      screenGame,
      same(game),
      reason: 'GameScreen must retain the test fixture Game instance.',
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(game.players[1].melds, hasLength(1));
    expect(game.players[1].melds.single.cards.map((card) => card.id).toSet(),
        {110, 111, 112});
    expect(find.byKey(const ValueKey('ai-moving-card-110')), findsOneWidget);
    expect(game.discardPile, isEmpty);
    final meldArea = find.byKey(const ValueKey('opponent-meld-area'));
    final targetCard = find.descendant(
      of: meldArea,
      matching: find.byWidgetPredicate(
        (widget) => widget is CardWidget && widget.card.id == 110,
      ),
    );
    final targetRect = tester.getRect(targetCard);

    // Let the AnimationController ticker receive its starting frame before
    // checking the animated card's inherited rank text colour.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    final movingRank = find.descendant(
      of: find.byKey(const ValueKey('ai-moving-card-110')),
      matching: find.byKey(const ValueKey('card-corner-rank')),
    );
    expect(movingRank, findsOneWidget);
    expect(
      DefaultTextStyle.of(tester.element(movingRank)).style.color,
      Colors.black,
    );
    await tester.pump(const Duration(milliseconds: 48));
    final movingRect = tester.getRect(
      find.byKey(const ValueKey('ai-moving-card-110')),
    );
    expect(movingRect.center.dx, closeTo(targetRect.center.dx, 1));
    expect(movingRect.center.dy, closeTo(targetRect.center.dy, 1));
    expect(movingRect.width, closeTo(targetRect.width, 1));
    expect(movingRect.height, closeTo(targetRect.height, 1));
    await tester.pump(const Duration(milliseconds: 51));
    await tester.pump();
    expect(game.discardPile, hasLength(1));
    expect(game.players[1].melds, hasLength(1));
    expect(game.players[1].hand, hasLength(1));
    final discardAction = plan.actions[1];
    expect(discardAction.kind, AiTurnActionKind.discard);
    expect(game.discardPile.last.id, discardAction.cardIds.single);
    await tester.pump();
    expect(
      find.byKey(ValueKey('ai-moving-card-${discardAction.cardIds.single}')),
      findsOneWidget,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pump();
    expect(game.currentPlayerIndex, 0);
    expect(persistence.saves, 1);
    _expectConserved(game, expectedIds);
  });

  testWidgets('AI extension and discard animate sequentially at configured duration', (
    tester,
  ) async {
    final game = _extensionGame();
    final expectedFinal = game.deepCopy();
    AiService(game: expectedFinal).playTurn();
    final expectedIds = _allIds(game);
    final persistence = _CountingPersistence();
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(
        game: game,
        persistence: persistence,
        aiActionDuration: const Duration(milliseconds: 300),
      ),
    ));

    final plan = AiService(game: game).planTurn();
    expect(plan.actions, isNotEmpty);
    await _pumpUntilAiAnimationStarts(
      tester,
      game,
      plan.stateBeforeActions!,
      plan.actions.first,
    );
    await tester.pump(); // Start the extension ticker at t=0.
    expect(game.players[0].melds.single.cards.map((card) => card.id).toSet(),
        {90, 91, 92, 100});
    expect(game.discardPile, isEmpty);
    expect(find.byKey(const ValueKey('ai-moving-card-100')), findsOneWidget);
    final extensionTarget = find.descendant(
      of: find.byKey(const ValueKey('human-meld-area')),
      matching: find.byWidgetPredicate(
        (widget) => widget is CardWidget && widget.card.id == 100,
      ),
    );
    final extensionTargetRect = tester.getRect(extensionTarget);

    await tester.pump(const Duration(milliseconds: 299));
    expect(game.discardPile, isEmpty);
    expect(game.currentPlayerIndex, 1);
    final extensionMovementRect = tester.getRect(
      find.byKey(const ValueKey('ai-moving-card-100')),
    );
    expect(extensionMovementRect.center.dx,
        closeTo(extensionTargetRect.center.dx, 1));
    expect(extensionMovementRect.center.dy,
        closeTo(extensionTargetRect.center.dy, 1));
    expect(extensionMovementRect.width,
        closeTo(extensionTargetRect.width, .01));
    expect(extensionMovementRect.height,
        closeTo(extensionTargetRect.height, .01));

    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump();
    await tester.pump(); // Build the discard overlay and establish its ticker.
    expect(game.discardPile, hasLength(1));
    expect(game.currentPlayerIndex, 0);
    expect(game.players[1].hand, hasLength(1));
    expect(find.byKey(const ValueKey('ai-moving-card-100')), findsNothing);
    expect(persistence.saves, 0);
    expect(
      find.byKey(const ValueKey('ai-moving-card-101')).evaluate().isNotEmpty ||
          find.byKey(const ValueKey('ai-moving-card-102')).evaluate().isNotEmpty,
      isTrue,
      reason: 'The discard action must begin after the extension animation ends',
    );
    _expectConserved(game, expectedIds);

    await tester.pump(); // Start the discard ticker at t=0.
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pump();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(game.turnId, 1);
    expect(persistence.saves, 1);
    _expectConserved(game, expectedIds);
    _expectSameGameState(game, expectedFinal);
  });

  testWidgets('new and extended side meld animations reach rotated card slots', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final orientation in MeldOrientation.values) {
      for (final ownerIndex in [1, 3]) {
        for (final extension in [false, true]) {
          final game = _sideMeldAnimationGame(
            extension: extension,
            playerIndex: ownerIndex,
          );
          final expectedIds = _allIds(game);
          final plan = AiService(game: game).planTurn();
          final action = plan.actions.first;
          expect(action.kind, extension
              ? AiTurnActionKind.meldExtension
              : AiTurnActionKind.newMeld);
          final movingId = action.cardIds.first;
          final persistence = _CountingPersistence();
          await tester.pumpWidget(
            MaterialApp(
              home: GameScreen(
                key: ValueKey(
                  'side-animation-$orientation-$ownerIndex-$extension',
                ),
                game: game,
                persistence: persistence,
                initialMeldOrientation: orientation,
                aiActionDuration: const Duration(milliseconds: 300),
              ),
            ),
          );
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(Duration.zero);

          final movingCard = find.byKey(ValueKey('ai-moving-card-$movingId'));
          for (var frame = 0;
              frame < 8 && movingCard.evaluate().isEmpty;
              frame++) {
            await tester.pump(Duration.zero);
          }
          expect(movingCard, findsOneWidget,
              reason: '$orientation ${action.kind} movement is rendered');
          expect(
            _actionIsApplied(game, plan.stateBeforeActions!, action),
            isTrue,
          );
          _expectConserved(game, expectedIds);
          final targetAreaKey = ownerIndex == 1
              ? const ValueKey('right-meld-area')
              : const ValueKey('left-meld-area');
          final targetCard = find.descendant(
            of: find.byKey(targetAreaKey),
            matching: find.byWidgetPredicate(
              (widget) => widget is CardWidget && widget.card.id == movingId,
            ),
          );
          expect(targetCard, findsOneWidget);
          final targetRect = tester.getRect(targetCard);

          await tester.pump(Duration.zero);
          await tester.pump(const Duration(milliseconds: 299));
          final movingRect = tester.getRect(movingCard);
          expect(movingRect.center.dx, closeTo(targetRect.center.dx, 1),
              reason: '$orientation ${action.kind} reaches the card center');
          expect(movingRect.center.dy, closeTo(targetRect.center.dy, 1),
              reason: '$orientation ${action.kind} reaches the card center');
          expect(movingRect.width, closeTo(targetRect.width, .01),
              reason:
                  '$orientation ${action.kind} matches the rotated card width');
          expect(movingRect.height, closeTo(targetRect.height, .01),
              reason:
                  '$orientation ${action.kind} matches the rotated card height');
          expect(persistence.saves, 0,
              reason: 'Persistence waits for the full AI action sequence.');

          await tester.pump(const Duration(milliseconds: 2));
          await tester.pump(Duration.zero);
          expect(movingCard, findsNothing,
              reason: '$orientation ${action.kind} hands off to the meld card');
          final targetOpacity = tester.widget<Opacity>(find.ancestor(
            of: targetCard,
            matching: find.byType(Opacity),
          ).first);
          expect(targetOpacity.opacity, 1,
              reason: '$orientation ${action.kind} destination is visible');
          _expectConserved(game, expectedIds);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        }
      }
    }
  });

  testWidgets('AI final meld closes round once without a discard', (tester) async {
    final game = _extensionGame(closesRound: true);
    final expectedIds = _allIds(game);
    final persistence = _CountingPersistence();
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(
        game: game,
        persistence: persistence,
        aiActionDuration: const Duration(milliseconds: 300),
      ),
    ));

    final plan = AiService(game: game).planTurn();
    expect(plan.actions, isNotEmpty);
    await _pumpUntilAiAnimationStarts(
      tester,
      game,
      plan.stateBeforeActions!,
      plan.actions.first,
    );
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.players[1].hand, isEmpty);
    expect(game.matchHistory, hasLength(1));
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    expect(game.players[0].accumulatedPoints, 0);
    expect(game.players[1].accumulatedPoints, 0);
    expect(game.discardPile, isEmpty);
    expect(find.byKey(const ValueKey('ai-moving-card-100')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('scoreboard-next-match-button')),
      findsNothing,
      reason: 'Scoreboard presentation waits for the closing animation.',
    );

    await tester.pump(); // Start the closing meld ticker at t=0.
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pump();
    await tester.pump(); // Build the scoreboard after its post-frame request.
    expect(game.matchHistory, hasLength(1));
    expect(persistence.saves, 1);
    expect(find.byKey(const ValueKey('scoreboard-next-match-button')),
        findsOneWidget);
    _expectConserved(game, expectedIds);
  });

  testWidgets('disposing during an AI action cancels remaining actions', (
    tester,
  ) async {
    final game = _extensionGame();
    final originalIds = _allIds(game);
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(
        game: game,
        persistence: _CountingPersistence(),
        aiActionDuration: const Duration(milliseconds: 700),
      ),
    ));

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(game.players[0].melds.single.cards, hasLength(4));
    expect(game.discardPile, isEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump(const Duration(seconds: 2));

    expect(game.discardPile, isEmpty);
    expect(game.players[1].hand, hasLength(2));
    _expectConserved(game, originalIds);
  });

  testWidgets('reduced motion skips movement and completes the AI turn', (
    tester,
  ) async {
    final game = _extensionGame();
    final persistence = _CountingPersistence();
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: GameScreen(game: game, persistence: persistence),
      ),
    ));

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();
    expect(game.currentPlayerIndex, 0);
    expect(game.players[0].melds.single.cards, hasLength(4));
    expect(game.discardPile, hasLength(1));
    expect(find.byKey(const ValueKey('ai-moving-card-100')), findsNothing);
    expect(persistence.saves, 1);
  });
}
