import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/rules/rabino_rules.dart';
import 'package:rabino_frances/services/ai_service.dart';
import 'package:rabino_frances/services/game_persistence.dart';
import 'package:rabino_frances/services/game_factory.dart';
import 'package:rabino_frances/services/game_service.dart';

class _FalseWriteStore extends InMemorySharedPreferencesStore {
  _FalseWriteStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async => false;
}

void main() {
  test('saveGame reports a false SharedPreferences write result', () async {
    SharedPreferencesStorePlatform.instance = _FalseWriteStore();
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')]);

    await expectLater(
      const SharedPreferencesGamePersistence().saveGame(game),
      throwsA(isA<StateError>()),
    );
  });

  test('cross-owner meld additions survive Save and Continue', () async {
    SharedPreferences.setMockInitialValues({});
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')])
      ..currentPlayerIndex = 0
      ..hasDrawnThisTurn = true;
    game.players[0]
      ..hasOpened = true
      ..openingState = OpeningState.completed
      ..hand.addAll([
        const CardModel(id: 950, rank: 8, suit: SpanishSuit.espadas),
        const CardModel(id: 954, rank: 2, suit: SpanishSuit.copas),
      ]);
    game.players[1].melds.add(Meld(cards: [
      const CardModel(id: 951, rank: 7, suit: SpanishSuit.espadas),
      const CardModel(id: 952, rank: 6, suit: SpanishSuit.espadas),
      const CardModel(id: 953, rank: 5, suit: SpanishSuit.espadas),
    ]));
    final initialCardIds = [
      ...game.deck.cards,
      ...game.discardPile,
      ...game.players.expand((player) => player.hand),
      ...game.players.expand((player) => player.melds).expand((meld) => meld.cards),
    ].map((card) => card.id).toSet();

    final target = const MeldTarget(ownerPlayerIndex: 1, meldIndex: 0);
    final service = GameService(game: game);
    final result = service.resolveTableMeldAddition(target, [0]);
    expect(result, isNotNull);
    expect(service.applyTableMeldAddition(target, [0], result!.alternatives.single), isTrue);

    const persistence = SharedPreferencesGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();

    expect(restored, isNotNull);
    expect(restored!.players[0].hand.map((card) => card.id), [954]);
    expect(restored.players[0].melds, isEmpty);
    expect(restored.players[1].melds.single.cards.map((card) => card.id), [950, 951, 952, 953]);
    final allIds = [
      ...restored.deck.cards,
      ...restored.discardPile,
      ...restored.players.expand((player) => player.hand),
      ...restored.players.expand((player) => player.melds).expand((meld) => meld.cards),
    ].map((card) => card.id).toList();
    expect(allIds.toSet().length, allIds.length);
    expect(allIds.length, initialCardIds.length);
    expect(allIds.toSet(), initialCardIds);
  });

  test('legacy schema-v1 cards reconstruct physical deck identity', () async {
    SharedPreferences.setMockInitialValues({
      'unfinished_game_v1': jsonEncode({
        'version': 1,
        'deck': [
          {'id': 0, 'rank': 1, 'suit': 'oros', 'isJoker': false},
          {'id': 52, 'rank': 1, 'suit': 'oros', 'isJoker': false},
          {'id': 104, 'rank': null, 'suit': null, 'isJoker': true},
          {'id': 106, 'rank': null, 'suit': null, 'isJoker': true},
        ],
        'players': [
          {
            'name': 'You',
            'hasOpened': false,
            'hand': [],
            'melds': [],
          },
          {
            'name': 'Evaristo',
            'hasOpened': false,
            'hand': [],
            'melds': [],
          },
        ],
        'discardPile': [],
        'currentPlayerIndex': 0,
        'firstTurnOfRound': true,
        'hasDrawnThisTurn': false,
      }),
    });

    final game = await const SharedPreferencesGamePersistence().loadGame();
    expect(game, isNotNull);
    expect(game!.deck.cards[0].deck, CardDeck.red);
    expect(game.deck.cards[1].deck, CardDeck.blue);
    expect(game.deck.cards[2].deck, CardDeck.red);
    expect(game.deck.cards[3].deck, CardDeck.blue);
    expect(game.deck.cards[2].isJoker, isTrue);
    expect(game.deck.cards[3].isJoker, isTrue);
    expect(game.deck.cards[2].rank, isNull);
    expect(game.deck.cards[3].rank, isNull);
    expect(game.deck.cards[2].suit, isNull);
    expect(game.deck.cards[3].suit, isNull);
    expect(game.matchNumber, 1);
    expect(game.phase, GamePhase.playing);
    expect(game.dealerIndex, isNull);
    expect(game.matchHistory, isEmpty);
    expect(game.rejoiningHistory, isEmpty);
    expect(game.players.every((player) => player.isParticipating), isTrue);
  });

  test('current persistence preserves match metadata and score history', () async {
    SharedPreferences.setMockInitialValues({});
    final game = Game(
      deck: Deck(),
      players: [Player('You'), Player('Evaristo')],
    )
      ..matchNumber = 3
      ..dealerIndex = 1
      ..startingPlayerIndex = 0
      ..phase = GamePhase.matchFinished
      ..winnerIndex = 0;
    game.players[0]
      ..accumulatedPoints = 42
      ..rejoiningCount = 1
      ..isParticipating = true;
    game.players[1]
      ..accumulatedPoints = 63
      ..isParticipating = false;
    game.matchHistory.add(MatchResult(
      matchNumber: 2,
      dealerIndex: 0,
      startingPlayerIndex: 1,
      closingPlayerIndex: 1,
      penaltyPoints: {0: 42, 1: 21},
      accumulatedPoints: {0: 42, 1: 63},
    ));
    game.rejoiningHistory.add(const RejoiningEvent(
      eventId: 1,
      playerIndex: 0,
      matchNumber: 2,
      closingPlayerIndex: 1,
      adjustedScore: 42,
    ));

    final persistence = const SharedPreferencesGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();

    expect(restored, isNotNull);
    expect(restored!.matchNumber, 3);
    expect(restored.dealerIndex, 1);
    expect(restored.startingPlayerIndex, 0);
    expect(restored.phase, GamePhase.matchFinished);
    expect(restored.winnerIndex, 0);
    expect(restored.players[0].accumulatedPoints, 42);
    expect(restored.players[0].rejoiningCount, 1);
    expect(restored.players[1].isParticipating, isFalse);
    expect(restored.matchHistory.single.penaltyPoints[0], 42);
    expect(restored.matchHistory.single.closingPlayerIndex, 1);
    expect(restored.rejoiningHistory.single.adjustedScore, 42);
    expect(restored.rejoiningHistory.single.matchNumber, 2);
    expect(restored.rejoiningHistory.single.closingPlayerIndex, 1);
  });

  test('restored participation flags are used for turn rotation', () async {
    SharedPreferences.setMockInitialValues({});
    final game = Game(
      deck: Deck(),
      players: [Player('You'), Player('Out'), Player('AI')],
    )
      ..currentPlayerIndex = 0
      ..hasDrawnThisTurn = true;
    game.players[1].isParticipating = false;

    const persistence = SharedPreferencesGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();

    expect(restored, isNotNull);
    expect(restored!.players.map((player) => player.isParticipating),
        [true, false, true]);
    expect(restored.endTurn(), isTrue);
    expect(restored.currentPlayerIndex, 2);
    expect(restored.turnId, 1);
  });

  test('completed match remains completed after save and load', () async {
    SharedPreferences.setMockInitialValues({});
    final game = Game(
      deck: Deck(),
      players: [Player('You'), Player('Evaristo')],
    )
      ..matchNumber = 4
      ..dealerIndex = 1
      ..startingPlayerIndex = 0
      ..hasDrawnThisTurn = true;
    game.currentPlayer
      ..hasOpened = true
      ..openingState = OpeningState.completed
      ..hand.addAll(const [
        CardModel(id: 700, rank: 4, suit: SpanishSuit.bastos),
        CardModel(id: 701, rank: 5, suit: SpanishSuit.bastos),
        CardModel(id: 702, rank: 6, suit: SpanishSuit.bastos),
      ]);

    expect(game.createMeld([0, 1, 2]), isTrue);
    final persistence = const SharedPreferencesGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();

    expect(restored, isNotNull);
    expect(restored!.phase, GamePhase.readyForNextMatch);
    expect(restored.matchNumber, 4);
    expect(restored.dealerIndex, 1);
    expect(restored.startingPlayerIndex, 0);
    expect(restored.matchHistory, hasLength(1));
    expect(restored.matchHistory.single.closingPlayerIndex, 0);
    expect(restored.matchHistory.single.penaltyPoints, {0: 0, 1: 0});
    expect(restored.matchHistory.single.accumulatedPoints, {0: 0, 1: 0});
    expect(restored.createMeld([0, 1, 2]), isFalse);
  });

  test('current persistence preserves explicit red and blue deck identity', () async {
    SharedPreferences.setMockInitialValues({});
    final game = Game(deck: Deck()..cards.clear(), players: [Player('You'), Player('Evaristo')]);
    game.deck.cards.addAll([
      const CardModel(id: 1, rank: 10, suit: SpanishSuit.oros, deck: CardDeck.red),
      const CardModel(id: 2, rank: 10, suit: SpanishSuit.oros, deck: CardDeck.blue),
    ]);

    final persistence = const SharedPreferencesGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();

    expect(restored!.deck.cards.map((card) => card.deck), [
      CardDeck.red,
      CardDeck.blue,
    ]);
  });

  test('legacy matchFinished save resolves once without rescoring', () async {
    SharedPreferences.setMockInitialValues({});
    final game = Game(
      deck: Deck(),
      players: [Player('You'), Player('Evaristo')],
    )
      ..phase = GamePhase.matchFinished
      ..matchNumber = 3
      ..dealerIndex = 0
      ..startingPlayerIndex = 1;
    game.matchHistory.add(MatchResult(
      matchNumber: 3,
      dealerIndex: 0,
      startingPlayerIndex: 1,
      closingPlayerIndex: 0,
      penaltyPoints: const {0: 0, 1: 20},
      accumulatedPoints: const {0: 0, 1: 20},
    ));
    game.players[0].accumulatedPoints = 0;
    game.players[1].accumulatedPoints = 20;
    game.rejoiningHistory.add(const RejoiningEvent(
      eventId: 7,
      playerIndex: 1,
      matchNumber: 3,
      closingPlayerIndex: 0,
      adjustedScore: 20,
    ));

    const persistence = SharedPreferencesGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();
    expect(restored, isNotNull);
    expect(restored!.phase, GamePhase.matchFinished);
    expect(restored.players.map((player) => player.accumulatedPoints), [0, 20]);
    expect(restored.rejoiningHistory, hasLength(1));
    expect(restored.resolveCompletedMatch(), isTrue);
    expect(restored.phase, GamePhase.readyForNextMatch);
    expect(restored.matchHistory, hasLength(1));
    expect(restored.players.map((player) => player.accumulatedPoints), [0, 20]);
    expect(restored.rejoiningHistory, hasLength(1));
    expect(restored.matchNumber, 3);
    expect(restored.resolveCompletedMatch(), isFalse);
    expect(restored.matchHistory, hasLength(1));
  });

  test('persistence preserves an incomplete stock opening for cancellation', () async {
    SharedPreferences.setMockInitialValues({});
    final game = Game(
      deck: Deck(),
      players: [Player('You'), Player('Evaristo')],
    )
      ..firstTurnOfRound = false
      ..turnId = 4;
    game.currentPlayer.hand.addAll([
      const CardModel(id: 700, rank: 1, suit: SpanishSuit.bastos),
    ]);
    final service = GameService(game: game);
    expect(service.drawFromDeck(), isTrue);
    final postDrawIds = game.currentPlayer.hand.map((card) => card.id).toList();
    game.currentPlayer.hand.addAll([
      const CardModel(id: 703, rank: 7, suit: SpanishSuit.oros),
      const CardModel(id: 704, rank: 8, suit: SpanishSuit.oros),
      const CardModel(id: 705, rank: 9, suit: SpanishSuit.oros),
    ]);
    expect(service.createMeld([2, 3, 4]), isTrue);
    final persistence = const SharedPreferencesGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();

    expect(restored, isNotNull);
    expect(restored!.turnId, 4);
    expect(restored.openingAttemptSnapshot, isNotNull);
    expect(restored.currentPlayer.openingState, OpeningState.inProgress);
    expect(restored.currentPlayer.openingPoints, 24);
    expect(restored.openingAttemptSnapshot!.hand.map((card) => card.id), postDrawIds);

    final restoredService = GameService(game: restored);
    expect(restoredService.canCancelOpening(), isTrue);
    expect(restoredService.cancelOpening(), isTrue);
    expect(restored.currentPlayer.hand.map((card) => card.id), postDrawIds);
    expect(restored.currentPlayer.melds, isEmpty);
    expect(restored.hasDrawnThisTurn, isTrue);
    expect(restored.deck.cards.length, game.deck.cards.length);
  });

  test('AI resumes a two-meld opening interrupted across Save and Continue', () async {
    SharedPreferences.setMockInitialValues({});
    final deck = Deck()..cards.clear();
    final players = [Player('You'), Player('AI')];
    final game = Game(deck: deck, players: players)
      ..currentPlayerIndex = 1
      ..firstTurnOfRound = false
      ..hasDrawnThisTurn = true;
    players[1].hand.addAll(const [
      CardModel(id: 740, rank: 13, suit: SpanishSuit.bastos),
      CardModel(id: 741, rank: 13, suit: SpanishSuit.copas),
      CardModel(id: 742, rank: 13, suit: SpanishSuit.oros),
      CardModel(id: 743, rank: 7, suit: SpanishSuit.oros),
      CardModel(id: 744, rank: 8, suit: SpanishSuit.oros),
      CardModel(id: 745, rank: 9, suit: SpanishSuit.oros),
      CardModel(id: 746, rank: 2, suit: SpanishSuit.copas),
      CardModel(id: 747, rank: 3, suit: SpanishSuit.bastos),
    ]);
    final expectedIds = [
      ...game.deck.cards,
      ...game.discardPile,
      ...game.players.expand((player) => player.hand),
      ...game.players.expand((player) => player.melds).expand((meld) => meld.cards),
    ].map((card) => card.id).toSet();

    final initialPlan = AiService(game: game).planTurn();
    expect(initialPlan.actions, hasLength(3));
    final firstMeldAction = initialPlan.actions.first;
    expect(firstMeldAction.kind, AiTurnActionKind.newMeld);
    expect(initialPlan.actions[1].kind, AiTurnActionKind.newMeld);
    final interrupted = firstMeldAction.stateAfter;
    expect(interrupted.currentPlayer.openingState, OpeningState.inProgress);
    expect(interrupted.currentPlayer.openingPoints, greaterThan(0));
    expect(interrupted.currentPlayer.openingPoints, lessThan(51));
    expect(interrupted.currentPlayer.melds, hasLength(1));
    final secondMeldPoints =
        initialPlan.actions[1].stateAfter.currentPlayer.openingPoints -
            interrupted.currentPlayer.openingPoints;
    expect(secondMeldPoints, greaterThan(0));
    expect(secondMeldPoints, lessThan(51));

    game.restoreFrom(interrupted);
    final persistence = const SharedPreferencesGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();
    expect(restored, isNotNull);
    expect(restored!.currentPlayer.openingState, OpeningState.inProgress);
    expect(restored.currentPlayer.openingPoints, interrupted.currentPlayer.openingPoints);
    expect(restored.currentPlayer.openingMeldCardIds,
        interrupted.currentPlayer.openingMeldCardIds);
    expect(restored.currentPlayer.melds, hasLength(1));

    final resumedPlan = AiService(game: restored).planTurn();
    expect(resumedPlan.actions.first.kind, AiTurnActionKind.newMeld);
    expect(resumedPlan.actions.first.cardIds.toSet(),
        initialPlan.actions[1].cardIds.toSet());
    expect(resumedPlan.finalState.players[1].hasOpened, isTrue);
    expect(resumedPlan.finalState.players[1].openingPoints, 54);
    expect(resumedPlan.actions.last.kind, AiTurnActionKind.discard);

    AiService(game: restored).playTurn();
    expect(restored.players[1].hasOpened, isTrue);
    expect(restored.players[1].openingState, OpeningState.completed);
    expect(restored.players[1].openingPoints, 54);
    expect(restored.players[1].openingMeldCardIds, isEmpty);
    expect(restored.players[1].melds, hasLength(2));
    expect(restored.players[1].hand, hasLength(1));
    expect(restored.currentPlayerIndex, 0);
    expect(restored.turnId, 1);
    expect(restored.phase, GamePhase.playing);
    expect(restored.matchHistory, isEmpty);
    final meldPoints = restored.players[1].melds.fold<int>(
      0,
      (total, meld) => total + RabinoRules.meldPoints(meld)!,
    );
    expect(meldPoints, 54);
    final finalCards = [
      ...restored.deck.cards,
      ...restored.discardPile,
      ...restored.players.expand((player) => player.hand),
      ...restored.players.expand((player) => player.melds).expand((meld) => meld.cards),
    ].map((card) => card.id).toList();
    expect(finalCards, hasLength(expectedIds.length));
    expect(finalCards.toSet(), expectedIds);
    expect(finalCards.toSet(), hasLength(finalCards.length));

    await persistence.saveGame(restored);
    final continued = await persistence.loadGame();
    expect(continued, isNotNull);
    expect(continued!.players[1].openingState, OpeningState.completed);
    expect(continued.players[1].openingPoints, 54);
    expect(continued.players[1].melds, hasLength(2));
    expect(continued.players[1].hand, hasLength(1));
    expect(continued.currentPlayerIndex, 0);
    expect(continued.turnId, 1);
    expect(continued.matchHistory, isEmpty);
  });

  test('persistence preserves an immediate discard pickup for cancellation', () async {
    SharedPreferences.setMockInitialValues({});
    final game = Game(
      deck: Deck(),
      players: [Player('You'), Player('Evaristo')],
    )..firstTurnOfRound = false;
    game.currentPlayer.hand.addAll([
      const CardModel(id: 720, rank: 13, suit: SpanishSuit.bastos),
      const CardModel(id: 721, rank: 13, suit: SpanishSuit.copas),
      const CardModel(id: 722, rank: 13, suit: SpanishSuit.oros),
      const CardModel(id: 723, rank: 7, suit: SpanishSuit.bastos),
      const CardModel(id: 724, rank: 7, suit: SpanishSuit.copas),
      const CardModel(id: 725, rank: 7, suit: SpanishSuit.oros),
    ]);
    final pickedUp = const CardModel(
      id: 710,
      rank: 7,
      suit: SpanishSuit.bastos,
      deck: CardDeck.blue,
    );
    game.discardPile.addAll([
      const CardModel(id: 711, rank: 4, suit: SpanishSuit.oros),
      pickedUp,
    ]);
    final service = GameService(game: game);
    expect(service.drawFromDiscard(), isTrue);

    final persistence = const SharedPreferencesGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();

    expect(restored, isNotNull);
    expect(restored!.openingAttemptSnapshot!.drawSource.name, 'discard');
    expect(restored.openingAttemptSnapshot!.pickedUpDiscardCard!.id, 710);
    expect(restored.currentPlayer.openingState, OpeningState.inProgress);
    expect(restored.currentPlayer.hasOpened, isFalse);
    expect(restored.canDiscard(), isFalse);
    expect(restored.endTurn(), isFalse);
    final restoredService = GameService(game: restored);
    expect(restoredService.canCancelOpening(), isTrue);
    expect(restoredService.cancelOpening(), isTrue);
    expect(
      restored.currentPlayer.hand.map((card) => card.id),
      [720, 721, 722, 723, 724, 725],
    );
    expect(restored.discardPile.map((card) => card.id), [711, 710]);
    expect(restored.hasDrawnThisTurn, isFalse);
    expect(restored.canDraw(), isTrue);
  });

  for (final playerCount in [2, 3, 4]) {
    test('SharedPreferences round-trips $playerCount players', () async {
      SharedPreferences.setMockInitialValues({});
      final game = GameFactory.createNewGame(playerCount: playerCount);
      game.currentPlayerIndex = playerCount - 1;
      game.firstTurnOfRound = false;
      game.hasDrawnThisTurn = true;

      final persistence = const SharedPreferencesGamePersistence();
      await persistence.saveGame(game);
      final restored = await persistence.loadGame();

      expect(restored, isNotNull);
      expect(restored!.players.map((player) => player.name),
          game.players.map((player) => player.name));
      expect(restored.players, hasLength(playerCount));
      expect(restored.currentPlayerIndex, playerCount - 1);
      expect(restored.firstTurnOfRound, isFalse);
      expect(restored.hasDrawnThisTurn, isTrue);
    });
  }

  test('SharedPreferences persistence round-trips JSON game state', () async {
    SharedPreferences.setMockInitialValues({});
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')]);
    final joker = const CardModel(id: 99, isJoker: true);
    game.players[0].hand.add(const CardModel(
      id: 1,
      rank: 7,
      suit: SpanishSuit.bastos,
    ));
    game.players[0].hasOpened = true;
    game.players[0].melds.add(Meld(
      cards: [
        const CardModel(id: 2, rank: 7, suit: SpanishSuit.bastos),
        joker,
        const CardModel(id: 3, rank: 5, suit: SpanishSuit.bastos),
      ],
      jokerAssignments: {
        99: const JokerAssignment(
          jokerId: 99,
          rank: 6,
          suit: SpanishSuit.bastos,
        ),
      },
    ));
    game.discardPile.add(const CardModel(
      id: 5,
      rank: 1,
      suit: SpanishSuit.oros,
    ));
    game.currentPlayerIndex = 1;
    game.firstTurnOfRound = false;
    game.hasDrawnThisTurn = true;

    final persistence = const SharedPreferencesGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();

    expect(restored, isNotNull);
    expect(restored!.deck.cards.map((card) => card.id),
        game.deck.cards.map((card) => card.id));
    expect(restored.players[0].hand.single.id, 1);
    expect(restored.players[0].hasOpened, isTrue);
    expect(restored.players[0].melds.single.cards.map((card) => card.id), [2, 99, 3]);
    expect(restored.players[0].melds.single.cards[1].isJoker, isTrue);
    expect(restored.players[0].melds.single.jokerAssignments[99]!.rank, 6);
    expect(restored.players[0].melds.single.jokerAssignments[99]!.suit,
        SpanishSuit.bastos);
    expect(restored.discardPile.single.id, 5);
    expect(restored.currentPlayerIndex, 1);
    expect(restored.firstTurnOfRound, isFalse);
    expect(restored.hasDrawnThisTurn, isTrue);
  });

  test('corrupt or incompatible saves are unavailable', () async {
    SharedPreferences.setMockInitialValues({
      'unfinished_game_v1': '{"version":999}',
    });
    final persistence = const SharedPreferencesGamePersistence();

    expect(await persistence.hasSavedGame(), isFalse);
    expect(await persistence.loadGame(), isNull);
  });

  test('in-memory persistence restores meaningful game state', () async {
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')]);
    final joker = const CardModel(id: 99, isJoker: true);
    game.players[0].hand.add(
      const CardModel(id: 1, rank: 7, suit: SpanishSuit.bastos),
    );
    game.players[0].melds.add(
      Meld(
        cards: [
          const CardModel(id: 2, rank: 7, suit: SpanishSuit.bastos),
          joker,
          const CardModel(id: 3, rank: 5, suit: SpanishSuit.bastos),
        ],
        jokerAssignments: {
          99: const JokerAssignment(
            jokerId: 99,
            rank: 4,
            suit: SpanishSuit.bastos,
          ),
        },
      ),
    );
    game.discardPile.add(const CardModel(id: 5, rank: 1, suit: SpanishSuit.oros));
    game.currentPlayerIndex = 1;
    game.firstTurnOfRound = false;
    game.hasDrawnThisTurn = true;

    final persistence = InMemoryGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();

    expect(restored, isNotNull);
    expect(restored!.currentPlayerIndex, 1);
    expect(restored.firstTurnOfRound, isFalse);
    expect(restored.hasDrawnThisTurn, isTrue);
    expect(restored.players[0].hand.map((card) => card.id), [1]);
    expect(restored.discardPile.single.id, 5);
    expect(restored.players[0].melds.single.cards.map((card) => card.id), [2, 99, 3]);
    expect(restored.players[0].melds.single.jokerAssignments[99]!.rank, 4);
  });
}
