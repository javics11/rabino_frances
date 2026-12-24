import 'package:flutter_test/flutter_test.dart';

import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/models/opening_attempt_snapshot.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/spanish_suit.dart';

import 'package:rabino_frances/services/game_service.dart';
import 'package:rabino_frances/rules/rabino_rules.dart';

void main() {
  CardModel testCard(int id, int rank) =>
      CardModel(id: id, rank: rank, suit: SpanishSuit.bastos);

  void addOpeningPotential(Game game) {
    game.currentPlayer.hand.addAll([
      const CardModel(id: 9001, rank: 13, suit: SpanishSuit.bastos),
      const CardModel(id: 9002, rank: 13, suit: SpanishSuit.copas),
      const CardModel(id: 9003, rank: 13, suit: SpanishSuit.oros),
      const CardModel(id: 9004, rank: 7, suit: SpanishSuit.bastos),
      const CardModel(id: 9005, rank: 7, suit: SpanishSuit.copas),
      const CardModel(id: 9006, rank: 7, suit: SpanishSuit.oros),
    ]);
  }

  late Game game;
  late GameService gameService;

  setUp(() {
    game = Game(deck: Deck(), players: [Player('Player'), Player('AI')]);
    game.currentPlayer.hasOpened = true;
    game.currentPlayer.openingState = OpeningState.completed;

    gameService = GameService(game: game);
  });

  test('Every turn begins with one draw, including the first turn', () {
    final initialHandSize = game.currentPlayer.hand.length;

    final result = gameService.drawFromDeck();

    expect(result, isTrue);
    expect(game.currentPlayer.hand.length, initialHandSize + 1);
    expect(game.hasDrawnThisTurn, isTrue);
    expect(gameService.drawFromDeck(), isFalse);
  });

  test('players start unopened with no opening progress', () {
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    expect(game.players[0].hasOpened, isFalse);
    expect(game.players[0].openingState, OpeningState.notStarted);
    expect(game.players[0].openingPoints, 0);
    expect(game.players[1].openingState, OpeningState.notStarted);
  });

  test('undo restores a deep snapshot including meld assignments', () {
    final joker = CardModel(id: 900, isJoker: true);
    final meld = Meld(
      cards: [testCard(901, 5), joker, testCard(902, 7)],
      jokerAssignments: {
        900: const JokerAssignment(
          jokerId: 900,
          rank: 6,
          suit: SpanishSuit.bastos,
        ),
      },
    );
    game.currentPlayer.melds.add(meld);
    game.currentPlayer.hand.add(testCard(903, 8));
    final snapshot = game.deepCopy();

    game.currentPlayer.hand.clear();
    game.currentPlayer.melds.single.cards.clear();
    game.currentPlayer.melds.single.jokerAssignments.clear();

    expect(snapshot.currentPlayer.hand, hasLength(1));
    expect(snapshot.currentPlayer.melds.single.cards.map((card) => card.id),
        [901, 900, 902]);
    expect(snapshot.currentPlayer.melds.single.jokerAssignments[900]!.rank, 6);
  });

  test('successful actions create at most five undo snapshots', () {
    game.firstTurnOfRound = false;
    for (int action = 0; action < 6; action++) {
      game.hasDrawnThisTurn = false;
      expect(gameService.drawFromDeck(), isTrue);
    }

    expect(gameService.undoHistoryLength, GameService.maxUndoHistory);
    expect(gameService.canUndo, isTrue);
    for (int action = 0; action < GameService.maxUndoHistory; action++) {
      expect(gameService.undo(), isTrue);
    }
    expect(gameService.canUndo, isFalse);
  });

  test('rejected actions do not create undo snapshots', () {
    expect(gameService.createMeld([0, 1, 2]), isFalse);
    expect(gameService.canUndo, isFalse);
  });

  test('mandatory draw rejects all table actions before drawing', () {
    game.hasDrawnThisTurn = false;
    final cards = [testCard(910, 4), testCard(911, 5), testCard(912, 6)];
    game.currentPlayer.hand.addAll(cards);
    game.currentPlayer.melds.add(
      Meld(cards: [testCard(913, 7), testCard(914, 8), testCard(915, 9)]),
    );
    final handBefore = List.of(game.currentPlayer.hand);
    final meldBefore = List.of(game.currentPlayer.melds.single.cards);

    expect(gameService.createMeld([0, 1, 2]), isFalse);
    expect(gameService.addCardsToMeld(0, [0]), isFalse);
    expect(gameService.discardCard(cards.first), isFalse);
    expect(game.endTurn(), isFalse);
    expect(game.currentPlayer.hand, handBefore);
    expect(game.currentPlayer.melds.single.cards, meldBefore);
    expect(game.discardPile, isEmpty);
    expect(game.currentPlayerIndex, 0);
    expect(gameService.canUndo, isFalse);
  });

  test('GameService rejects meld addition before drawing without undo', () {
    final existing = [testCard(916, 6), testCard(917, 5), testCard(918, 4)];
    final addition = testCard(919, 7);
    game.currentPlayer.hasOpened = true;
    game.currentPlayer.melds.add(Meld(cards: List.of(existing)));
    game.currentPlayer.hand.add(addition);
    game.hasDrawnThisTurn = true;
    final result = gameService.resolveAddCardsToMeld(0, [0])!;
    game.hasDrawnThisTurn = false;
    final handBefore = List.of(game.currentPlayer.hand);
    final meldBefore = List.of(game.currentPlayer.melds.single.cards);

    expect(
      gameService.applyMeldAddition(0, [0], result.alternatives.single),
      isFalse,
    );
    expect(game.currentPlayer.hand, handBefore);
    expect(game.currentPlayer.melds.single.cards, meldBefore);
    expect(gameService.canUndo, isFalse);
  });

  test('stock draw captures the post-draw opening baseline', () {
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    game.currentPlayer.hand.add(testCard(960, 2));
    final handBefore = List.of(game.currentPlayer.hand);

    expect(gameService.drawFromDeck(), isTrue);

    final snapshot = game.openingAttemptSnapshot;
    expect(snapshot, isNotNull);
    expect(snapshot!.drawSource, OpeningDrawSource.stock);
    expect(snapshot.playerIndex, game.currentPlayerIndex);
    expect(snapshot.hand, game.currentPlayer.hand);
    expect(snapshot.hand.length, handBefore.length + 1);
    expect(snapshot.hasDrawnThisTurn, isTrue);
    expect(game.hasDrawnThisTurn, isTrue);
  });

  test('discard pickup captures the pre-pickup opening baseline', () {
    addOpeningPotential(game);
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    final pickedUp = testCard(950, 7);
    game.discardPile.add(pickedUp);
    final handBefore = List.of(game.currentPlayer.hand);
    final discardBefore = List.of(game.discardPile);

    expect(gameService.drawFromDiscard(), isTrue);

    final snapshot = game.openingAttemptSnapshot;
    expect(snapshot, isNotNull);
    expect(snapshot!.drawSource, OpeningDrawSource.discard);
    expect(snapshot.pickedUpDiscardCard, pickedUp);
    expect(snapshot.hand, handBefore);
    expect(snapshot.discardPile, discardBefore);
    expect(snapshot.hasDrawnThisTurn, isFalse);
    expect(game.hasDrawnThisTurn, isTrue);
    expect(game.currentPlayer.openingState, OpeningState.inProgress);
    expect(game.currentPlayer.hasOpened, isFalse);
    expect(game.canDiscard(), isFalse);
    expect(game.endTurn(), isFalse);
  });

  test('discard pickup can be cancelled before the first opening meld', () {
    addOpeningPotential(game);
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    final pickedUp = testCard(951, 7);
    game.discardPile.add(pickedUp);
    final handBefore = List.of(game.currentPlayer.hand);
    final discardBefore = List.of(game.discardPile);

    expect(gameService.drawFromDiscard(), isTrue);
    expect(gameService.canCancelOpening(), isTrue);
    expect(gameService.cancelOpening(), isTrue);
    expect(game.currentPlayer.hand, handBefore);
    expect(game.discardPile, discardBefore);
    expect(game.currentPlayer.openingState, OpeningState.notStarted);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(game.canDraw(), isTrue);
  });

  test('discard pickup keeps an incomplete opening from ending the turn', () {
    addOpeningPotential(game);
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    final pickedUp = testCard(952, 7);
    game.discardPile.add(pickedUp);

    expect(gameService.drawFromDiscard(), isTrue);
    game.currentPlayer.hand.addAll([
      testCard(953, 7),
      testCard(954, 8),
      testCard(955, 9),
    ]);
    expect(gameService.createMeld([7, 8, 9]), isTrue);
    expect(game.currentPlayer.openingState, OpeningState.inProgress);
    expect(game.currentPlayer.hasOpened, isFalse);
    expect(game.currentPlayer.openingPoints, 24);
    expect(game.currentPlayer.melds.single.cards, isNot(contains(pickedUp)));
    expect(gameService.discardCard(game.currentPlayer.hand.first), isFalse);
    expect(game.endTurn(), isFalse);
  });

  test('undoing an opening meld after discard pickup keeps opening mandatory', () {
    addOpeningPotential(game);
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    final pickedUp = testCard(957, 7);
    game.discardPile.add(pickedUp);

    expect(gameService.drawFromDiscard(), isTrue);
    game.currentPlayer.hand.addAll([
      testCard(958, 7),
      testCard(959, 8),
      testCard(960, 9),
    ]);
    expect(gameService.createMeld([7, 8, 9]), isTrue);
    expect(game.currentPlayer.openingState, OpeningState.inProgress);
    expect(gameService.undo(), isTrue);
    expect(game.currentPlayer.melds, isEmpty);
    expect(game.currentPlayer.openingState, OpeningState.inProgress);
    expect(game.currentPlayer.hasOpened, isFalse);
    expect(game.canDiscard(), isFalse);
    expect(game.endTurn(), isFalse);
    expect(gameService.canCancelOpening(), isTrue);
  });

  test('opened players can pick up a discard without starting opening', () {
    game.currentPlayer.hasOpened = true;
    game.currentPlayer.openingState = OpeningState.completed;
    game.firstTurnOfRound = false;
    game.discardPile.add(testCard(956, 7));

    expect(gameService.drawFromDiscard(), isTrue);
    expect(game.currentPlayer.openingState, OpeningState.completed);
    expect(game.currentPlayer.hasOpened, isTrue);
    expect(game.openingAttemptSnapshot, isNull);
    expect(game.canDiscard(), isTrue);
  });

  test('an unopened stock draw remains voluntary', () {
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    game.currentPlayer.hand.add(testCard(1002, 2));

    expect(gameService.drawFromDeck(), isTrue);
    expect(game.currentPlayer.openingState, OpeningState.notStarted);
    expect(game.canDiscard(), isTrue);
    expect(gameService.discardCard(game.currentPlayer.hand.first), isTrue);
    expect(game.currentPlayerIndex, 1);
  });

  test('discard pickup opening completes at exactly 51 points', () {
    addOpeningPotential(game);
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    final pickedUp = testCard(961, 4);
    game.discardPile.add(pickedUp);

    expect(gameService.drawFromDiscard(), isTrue);
    game.currentPlayer.hand.addAll([
      testCard(962, 10),
      testCard(963, 11),
      testCard(964, 12),
      testCard(965, 13),
      testCard(966, 1),
    ]);
    expect(gameService.createMeld([7, 8, 9, 10, 11]), isTrue);
    expect(game.currentPlayer.openingPoints, 51);
    expect(game.currentPlayer.openingState, OpeningState.completed);
    expect(game.currentPlayer.hasOpened, isTrue);
    expect(game.canDiscard(), isTrue);
  });

  test('opening snapshot is independent and is not overwritten by melds', () {
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    game.currentPlayer.hand.addAll([
      testCard(960, 7),
      testCard(961, 8),
      testCard(962, 9),
    ]);
    expect(gameService.drawFromDeck(), isTrue);
    final snapshot = game.openingAttemptSnapshot!;
    final baselineHand = List.of(snapshot.hand);

    expect(gameService.createMeld([0, 1, 2]), isTrue);

    expect(game.openingAttemptSnapshot, same(snapshot));
    expect(game.openingAttemptSnapshot!.hand, baselineHand);
    expect(game.openingAttemptSnapshot!.melds, isEmpty);
  });

  test('cancel opening is unavailable before a draw or before opening actions', () {
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;

    expect(gameService.canCancelOpening(), isFalse);
    expect(gameService.drawFromDeck(), isTrue);
    expect(gameService.canCancelOpening(), isFalse);
  });

  test('cancel after stock opening restores the exact post-draw hand', () {
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    expect(gameService.drawFromDeck(), isTrue);
    final baselineHand = List.of(game.currentPlayer.hand);
    final deckAfterDraw = List.of(game.deck.cards);

    game.currentPlayer.hand.addAll([
      testCard(970, 7),
      testCard(971, 8),
      testCard(972, 9),
    ]);
    expect(gameService.createMeld([1, 2, 3]), isTrue);
    expect(gameService.canCancelOpening(), isTrue);

    expect(gameService.cancelOpening(), isTrue);
    expect(game.currentPlayer.hand, baselineHand);
    expect(game.currentPlayer.melds, isEmpty);
    expect(game.deck.cards, deckAfterDraw);
    expect(game.currentPlayer.openingState, OpeningState.notStarted);
    expect(game.currentPlayer.openingPoints, 0);
    expect(game.currentPlayer.openingMeldCardIds, isEmpty);
    expect(game.currentPlayer.hasOpened, isFalse);
    expect(game.hasDrawnThisTurn, isTrue);
    expect(game.openingAttemptSnapshot, isNull);
    expect(game.canDraw(), isFalse);
    expect(game.canDiscard(), isTrue);
  });

  test('cancel after discard pickup restores the pre-pickup state', () {
    addOpeningPotential(game);
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    final pickedUp = testCard(980, 7);
    game.discardPile.addAll([testCard(981, 4), pickedUp]);
    final handBefore = List.of(game.currentPlayer.hand);
    final discardBefore = List.of(game.discardPile);

    expect(gameService.drawFromDiscard(), isTrue);
    expect(gameService.canCancelOpening(), isTrue);
    expect(gameService.cancelOpening(), isTrue);

    expect(game.currentPlayer.hand, handBefore);
    expect(game.discardPile, discardBefore);
    expect(game.currentPlayer.openingState, OpeningState.notStarted);
    expect(game.currentPlayer.openingPoints, 0);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(game.canDraw(), isTrue);
    expect(game.openingAttemptSnapshot, isNull);
  });

  test('stock cancellation can be retried without a second draw', () {
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    expect(gameService.drawFromDeck(), isTrue);
    final deckAfterDraw = List.of(game.deck.cards);

    game.currentPlayer.hand.addAll([
      testCard(990, 7),
      testCard(991, 8),
      testCard(992, 9),
    ]);
    expect(gameService.createMeld([1, 2, 3]), isTrue);
    expect(gameService.cancelOpening(), isTrue);
    expect(game.canDraw(), isFalse);

    game.currentPlayer.hand.addAll([
      testCard(993, 10),
      testCard(994, 11),
      testCard(995, 12),
    ]);
    expect(gameService.createMeld([1, 2, 3]), isTrue);
    expect(gameService.canCancelOpening(), isTrue);
    expect(gameService.cancelOpening(), isTrue);
    expect(game.deck.cards, deckAfterDraw);
    expect(game.hasDrawnThisTurn, isTrue);
  });

  test('cancelled opening actions are removed from the current turn undo history', () {
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.firstTurnOfRound = false;
    expect(gameService.drawFromDeck(), isTrue);
    game.currentPlayer.hand.addAll([
      testCard(996, 7),
      testCard(997, 8),
      testCard(998, 9),
    ]);
    expect(gameService.createMeld([1, 2, 3]), isTrue);
    expect(gameService.cancelOpening(), isTrue);
    expect(gameService.canUndo, isFalse);
  });

  test('Drawing from the deck adds one card', () {
    game.firstTurnOfRound = false;
    final initialHandSize = game.currentPlayer.hand.length;

    final result = gameService.drawFromDeck();

    expect(result, isTrue);
    expect(game.currentPlayer.hand.length, initialHandSize + 1);
    expect(game.hasDrawnThisTurn, isTrue);
  });

  test('Discarding a card moves it to the discard pile and ends the turn', () {
    game.hasDrawnThisTurn = true;
    final card = game.deck.cards.removeLast();
    game.currentPlayer.hand.add(card);
    game.currentPlayer.hand.add(testCard(1001, 2));

    final result = gameService.discardCard(card);

    expect(result, isTrue);
    expect(game.currentPlayer.hand, isEmpty);
    expect(game.discardPile, contains(card));
    expect(game.currentPlayerIndex, 1);
    expect(game.firstTurnOfRound, isFalse);
  });

  test('Creating a meld moves the selected cards out of the hand', () {
    game.hasDrawnThisTurn = true;
    final firstCard = testCard(100, 5);
    final secondCard = testCard(101, 6);
    final thirdCard = testCard(102, 7);

    game.currentPlayer.hand.addAll([firstCard, secondCard, thirdCard]);

    final result = gameService.createMeld([0, 1, 2]);

    expect(result, isTrue);
    expect(game.currentPlayer.hand, isEmpty);
    expect(game.currentPlayer.melds, hasLength(1));
    expect(game.currentPlayer.melds.first.cards, [thirdCard, secondCard, firstCard]);
  });

  test('new melds accumulate opening points until 51', () {
    game.hasDrawnThisTurn = true;
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.currentPlayer.hand.addAll([
      testCard(100, 10),
      testCard(101, 11),
      testCard(102, 12),
      testCard(103, 7),
      testCard(104, 6),
      testCard(105, 5),
    ]);

    expect(gameService.createMeld([0, 1, 2]), isTrue);
    expect(game.currentPlayer.openingState, OpeningState.inProgress);
    expect(game.currentPlayer.openingPoints, 30);
    expect(gameService.createMeld([0, 1, 2]), isTrue);
    expect(game.currentPlayer.openingPoints, 48);
    expect(game.currentPlayer.hasOpened, isFalse);
  });

  test('a new meld reaching exactly 51 opens the player', () {
    game.hasDrawnThisTurn = true;
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.currentPlayer.hand.addAll([
      testCard(110, 10),
      testCard(111, 11),
      testCard(112, 12),
      testCard(113, 13),
      testCard(114, 1),
    ]);

    expect(gameService.createMeld([0, 1, 2, 3, 4]), isTrue);
    expect(game.currentPlayer.openingPoints, 51);
    expect(game.currentPlayer.openingState, OpeningState.completed);
    expect(game.currentPlayer.hasOpened, isTrue);
  });

  test('a single meld above 51 opens and completed opening is not recounted', () {
    game.hasDrawnThisTurn = true;
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.currentPlayer.hand.addAll([
      testCard(131, 1),
      for (int rank = 13; rank >= 2; rank--) testCard(130 + rank, rank),
      testCard(150, 1),
      testCard(154, 4),
    ]);
    expect(gameService.createMeld(List<int>.generate(14, (index) => index)), isTrue);
    expect(game.currentPlayer.openingPoints, 96);
    expect(game.currentPlayer.openingState, OpeningState.completed);

    game.currentPlayer.hand.addAll([
      testCard(151, 7),
      testCard(152, 8),
      testCard(153, 9),
    ]);
    expect(gameService.createMeld([1, 2, 3]), isTrue);
    expect(game.currentPlayer.openingPoints, 96);
  });

  test('opening progress belongs to the active player', () {
    game.hasDrawnThisTurn = true;
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.currentPlayer.hand.addAll([
      testCard(160, 10),
      testCard(161, 11),
      testCard(162, 12),
    ]);
    expect(gameService.createMeld([0, 1, 2]), isTrue);
    expect(game.players[0].openingPoints, 30);
    expect(game.players[1].openingPoints, 0);
    expect(game.players[1].openingState, OpeningState.notStarted);
  });

  test('failed melds and existing meld additions do not affect opening progress', () {
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.currentPlayer.hand.addAll([
      testCard(120, 5),
      testCard(121, 7),
      testCard(122, 9),
    ]);
    expect(gameService.createMeld([0, 1, 2]), isFalse);
    expect(game.currentPlayer.openingState, OpeningState.notStarted);
    expect(game.currentPlayer.openingPoints, 0);

    game.currentPlayer.melds.add(
      Meld(cards: [testCard(123, 5), testCard(124, 6), testCard(125, 7)]),
    );
    game.currentPlayer.hand.add(testCard(126, 8));
    final handBeforeAddition = List.of(game.currentPlayer.hand);
    final meldBeforeAddition = List.of(game.currentPlayer.melds.single.cards);
    expect(gameService.addCardsToMeld(0, [3]), isFalse);
    expect(game.currentPlayer.openingState, OpeningState.notStarted);
    expect(game.currentPlayer.openingPoints, 0);
    expect(game.currentPlayer.hand, handBeforeAddition);
    expect(game.currentPlayer.melds.single.cards, meldBeforeAddition);
  });

  test('an incomplete opening blocks draw, discard, and turn progression', () {
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.hasDrawnThisTurn = true;
    game.currentPlayer.hand.addAll([
      testCard(127, 5),
      testCard(128, 6),
      testCard(129, 7),
    ]);
    expect(gameService.createMeld([0, 1, 2]), isTrue);
    game.currentPlayer.hand.add(testCard(130, 9));
    game.firstTurnOfRound = false;
    game.hasDrawnThisTurn = true;
    final handBefore = List.of(game.currentPlayer.hand);
    final meldsBefore = List.of(game.currentPlayer.melds);

    expect(gameService.drawFromDeck(), isFalse);
    expect(gameService.discardCard(game.currentPlayer.hand.first), isFalse);
    expect(game.endTurn(), isFalse);
    expect(game.currentPlayer.hand, handBefore);
    expect(game.currentPlayer.melds, meldsBefore);
    expect(game.currentPlayer.openingState, OpeningState.inProgress);
    expect(game.currentPlayerIndex, 0);
  });

  test('opening meld extensions add only their incremental points', () {
    game.hasDrawnThisTurn = true;
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.currentPlayer.openingPoints = 0;
    game.currentPlayer.openingMeldCardIds.clear();
    game.currentPlayer.hand.addAll([
      testCard(170, 7),
      testCard(171, 8),
      testCard(172, 9),
      testCard(173, 12),
      testCard(174, 11),
      testCard(175, 10),
    ]);

    expect(gameService.createMeld([0, 1, 2]), isTrue);
    expect(game.currentPlayer.openingPoints, 24);
    expect(gameService.addCardsToMeld(0, [0, 1, 2], insertionIndex: 0), isTrue);
    expect(game.currentPlayer.openingPoints, 54);
    expect(game.currentPlayer.hasOpened, isTrue);
    expect(game.currentPlayer.openingState, OpeningState.completed);
  });

  test('an unregistered meld cannot be extended during opening', () {
    game.hasDrawnThisTurn = true;
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    game.currentPlayer.openingPoints = 0;
    game.currentPlayer.openingMeldCardIds.clear();
    game.currentPlayer.hand.addAll([
      testCard(180, 7),
      testCard(181, 8),
      testCard(182, 9),
      testCard(183, 5),
      testCard(184, 6),
      testCard(185, 7),
    ]);
    expect(gameService.createMeld([0, 1, 2]), isTrue);
    final handBefore = List.of(game.currentPlayer.hand);
    game.currentPlayer.melds.add(
      Meld(cards: [testCard(186, 5), testCard(187, 6), testCard(188, 7)]),
    );

    expect(gameService.addCardsToMeld(1, [0], insertionIndex: 0), isFalse);
    expect(game.currentPlayer.hand, handBefore);
    expect(game.currentPlayer.openingPoints, 24);
    expect(game.currentPlayer.openingState, OpeningState.inProgress);
  });

  test('opened players can add to existing melds normally', () {
    game.hasDrawnThisTurn = true;
    game.currentPlayer.hasOpened = true;
    game.currentPlayer.openingState = OpeningState.completed;
    game.currentPlayer.melds.add(
      Meld(cards: [testCard(140, 5), testCard(141, 6), testCard(142, 7)]),
    );
    game.currentPlayer.hand.add(testCard(143, 8));

    expect(gameService.addCardsToMeld(0, [0]), isTrue);
    expect(game.currentPlayer.hand, isEmpty);
  });

  test('Adding cards to a meld removes them from the hand', () {
    game.hasDrawnThisTurn = true;
    final existingCard = testCard(110, 5);
    final existingCard2 = testCard(111, 6);
    final newCard = testCard(112, 7);

    game.currentPlayer.melds.add(
      // This test checks the transfer operation, not meld validity.
      // Rule validation will be implemented later.
      Meld(cards: [existingCard, existingCard2]),
    );
    game.currentPlayer.hand.add(newCard);

    final result = gameService.addCardsToMeld(0, [0]);

    expect(result, isTrue);
    expect(game.currentPlayer.hand, isEmpty);
    expect(game.currentPlayer.melds.first.cards, [existingCard, existingCard2, newCard]);
  });

  test('Creating a meld with an invalid index does not modify the hand', () {
    final card = game.deck.cards.removeLast();
    game.currentPlayer.hand.add(card);

    expect(gameService.createMeld([99]), isFalse);

    expect(game.currentPlayer.hand, [card]);
    expect(game.currentPlayer.melds, isEmpty);
  });

  test('Creating a meld with duplicate indexes does not duplicate cards', () {
    final card = game.deck.cards.removeLast();
    game.currentPlayer.hand.add(card);

    expect(gameService.createMeld([0, 0]), isFalse);

    expect(game.currentPlayer.hand, [card]);
    expect(game.currentPlayer.melds, isEmpty);
  });

  test(
    'Adding cards to a meld with an invalid hand index does not modify state',
    () {
      final existingCard = game.deck.cards.removeLast();
      final newCard = game.deck.cards.removeLast();

      game.currentPlayer.melds.add(Meld(cards: [existingCard]));
      game.currentPlayer.hand.add(newCard);

      expect(gameService.addCardsToMeld(0, [99]), isFalse);

      expect(game.currentPlayer.hand, [newCard]);
      expect(game.currentPlayer.melds.first.cards, [existingCard]);
    },
  );

  test('Adding cards to a meld rejects duplicate indexes', () {
    final existingCard = game.deck.cards.removeLast();
    final newCard = game.deck.cards.removeLast();

    game.currentPlayer.melds.add(Meld(cards: [existingCard]));
    game.currentPlayer.hand.add(newCard);

    final result = gameService.addCardsToMeld(0, [0, 0]);

    expect(result, isFalse);
    expect(game.currentPlayer.hand, [newCard]);
    expect(game.currentPlayer.melds.first.cards, [existingCard]);
  });

  test('Adding cards to an invalid meld index returns false', () {
    final card = game.deck.cards.removeLast();
    game.currentPlayer.hand.add(card);

    final result = gameService.addCardsToMeld(99, [0]);

    expect(result, isFalse);
    expect(game.currentPlayer.hand, [card]);
    expect(game.currentPlayer.melds, isEmpty);
  });

  test('Drawing from the discard pile moves the top card to the hand', () {
    game.firstTurnOfRound = false;
    game.currentPlayer.hasOpened = false;
    game.currentPlayer.openingState = OpeningState.notStarted;
    addOpeningPotential(game);

    final card = game.deck.cards.removeLast();
    game.discardPile.add(card);

    final initialHandSize = game.currentPlayer.hand.length;

    final result = gameService.drawFromDiscard();

    expect(result, isTrue);
    expect(game.currentPlayer.hand.length, initialHandSize + 1);
    expect(game.currentPlayer.hand.last, card);
    expect(game.discardPile, isEmpty);
    expect(game.hasDrawnThisTurn, isTrue);
  });

  test('A player cannot draw twice in the same turn', () {
    game.firstTurnOfRound = false;

    final card = game.deck.cards.removeLast();
    game.discardPile.add(card);

    final firstResult = gameService.drawFromDeck();

    expect(firstResult, isTrue);

    final handSizeAfterFirstDraw = game.currentPlayer.hand.length;
    final discardSizeAfterFirstDraw = game.discardPile.length;

    final secondResult = gameService.drawFromDiscard();

    expect(secondResult, isFalse);
    expect(game.currentPlayer.hand.length, handSizeAfterFirstDraw);
    expect(game.discardPile.length, discardSizeAfterFirstDraw);
  });

  test('Drawing from an empty discard pile is rejected', () {
    game.firstTurnOfRound = false;

    final initialHandSize = game.currentPlayer.hand.length;

    final result = gameService.drawFromDiscard();

    expect(result, isFalse);
    expect(game.currentPlayer.hand.length, initialHandSize);
    expect(game.discardPile, isEmpty);
    expect(game.hasDrawnThisTurn, isFalse);
  });

  test('Discarding a card that is not in the hand is rejected', () {
    final cardNotInHand = game.deck.cards.removeLast();

    final initialHand = List.of(game.currentPlayer.hand);
    final initialDiscardPile = List.of(game.discardPile);

    final result = gameService.discardCard(cardNotInHand);

    expect(result, isFalse);
    expect(game.currentPlayer.hand, initialHand);
    expect(game.discardPile, initialDiscardPile);
    expect(game.currentPlayerIndex, 0);
  });

  test('Drawing from an empty deck is rejected', () {
    game.firstTurnOfRound = false;
    game.deck.cards.clear();

    final initialHandSize = game.currentPlayer.hand.length;

    final result = gameService.drawFromDeck();

    expect(result, isFalse);
    expect(game.currentPlayer.hand.length, initialHandSize);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(game.currentPlayerIndex, 0);
  });

  test('Discarding with an invalid hand index does not change the game', () {
    final card = game.deck.cards.removeLast();
    game.currentPlayer.hand.add(card);

    final initialHand = List.of(game.currentPlayer.hand);
    final initialDiscardPile = List.of(game.discardPile);

    game.discardCard(99);

    expect(game.currentPlayer.hand, initialHand);
    expect(game.discardPile, initialDiscardPile);
    expect(game.currentPlayerIndex, 0);
  });

  test('Inserting a card at the beginning of a meld', () {
    game.hasDrawnThisTurn = true;
    final firstCard = testCard(120, 6);
    final secondCard = testCard(121, 7);
    final newCard = testCard(122, 5);

    game.currentPlayer.melds.add(Meld(cards: [firstCard, secondCard]));

    game.currentPlayer.hand.add(newCard);

    final result = gameService.addCardsToMeld(0, [0], insertionIndex: 0);

    expect(result, isTrue);
    expect(game.currentPlayer.melds.first.cards, [
      newCard,
      firstCard,
      secondCard,
    ]);
    expect(game.currentPlayer.hand, isEmpty);
  });

  test('Inserting a card in the middle of a meld', () {
    game.hasDrawnThisTurn = true;
    final firstCard = testCard(130, 5);
    final secondCard = testCard(131, 7);
    final newCard = testCard(132, 6);

    game.currentPlayer.melds.add(Meld(cards: [firstCard, secondCard]));

    game.currentPlayer.hand.add(newCard);

    final result = gameService.addCardsToMeld(0, [0], insertionIndex: 1);

    expect(result, isTrue);
    expect(game.currentPlayer.melds.first.cards, [
      firstCard,
      newCard,
      secondCard,
    ]);
    expect(game.currentPlayer.hand, isEmpty);
  });

  test('Invalid insertion index does not change the game', () {
    final existingCard = game.deck.cards.removeLast();
    final newCard = game.deck.cards.removeLast();

    game.currentPlayer.melds.add(Meld(cards: [existingCard]));

    game.currentPlayer.hand.add(newCard);

    final result = gameService.addCardsToMeld(0, [0], insertionIndex: 99);

    expect(result, isFalse);
    expect(game.currentPlayer.hand, [newCard]);
    expect(game.currentPlayer.melds.first.cards, [existingCard]);
  });

  test('Invalid meld creation preserves the hand and creates no meld', () {
    final cards = [testCard(200, 5), testCard(201, 7), testCard(202, 9)];
    game.currentPlayer.hand.addAll(cards);

    expect(gameService.createMeld([0, 1, 2]), isFalse);
    expect(game.currentPlayer.hand, cards);
    expect(game.currentPlayer.melds, isEmpty);
  });

  test('Invalid multi-card insertion is atomic', () {
    final existing = [testCard(210, 5), testCard(211, 6), testCard(212, 7)];
    final additions = [testCard(213, 9), testCard(214, 11)];
    game.currentPlayer.melds.add(Meld(cards: List.of(existing)));
    game.currentPlayer.hand.addAll(additions);

    expect(gameService.addCardsToMeld(0, [0, 1], insertionIndex: 3), isFalse);
    expect(game.currentPlayer.hand, additions);
    expect(game.currentPlayer.melds.first.cards, existing);
  });

  test('Joker creation resolves and persists its assignment', () {
    game.hasDrawnThisTurn = true;
    final cards = [
      testCard(220, 5),
      testCard(221, 6),
      const CardModel(id: 222, isJoker: true),
    ];
    game.currentPlayer.hand.addAll(cards);

    expect(gameService.createMeld([0, 1, 2]), isTrue);
    expect(game.currentPlayer.hand, isEmpty);
    expect(game.currentPlayer.melds.single.jokerAssignments[222]!.rank, 7);
  });

  test('Creates a meld at the requested table position', () {
    game.hasDrawnThisTurn = true;
    final existingFirst = [testCard(230, 5), testCard(231, 6), testCard(232, 7)];
    final existingSecond = [testCard(233, 9), testCard(234, 10), testCard(235, 11)];
    final newCards = [testCard(236, 1), testCard(237, 2), testCard(238, 3)];
    game.currentPlayer.melds.addAll([
      Meld(cards: existingFirst),
      Meld(cards: existingSecond),
    ]);
    game.currentPlayer.hand.addAll(newCards);

    expect(gameService.createMeld([0, 1, 2], insertionIndex: 1), isTrue);
    expect(game.currentPlayer.melds.map((meld) => meld.cards), [
      existingFirst,
      [newCards[2], newCards[1], newCards[0]],
      existingSecond,
    ]);
    expect(game.currentPlayer.hand, isEmpty);
  });

  test('Rejects invalid meld insertion indexes atomically', () {
    final hand = [testCard(240, 1), testCard(241, 2), testCard(242, 3)];
    final existing = Meld(cards: [testCard(243, 5), testCard(244, 6), testCard(245, 7)]);
    game.currentPlayer.melds.add(existing);
    game.currentPlayer.hand.addAll(hand);

    expect(gameService.createMeld([0, 1, 2], insertionIndex: -1), isFalse);
    expect(game.currentPlayer.hand, hand);
    expect(game.currentPlayer.melds, [existing]);
    expect(gameService.createMeld([0, 1, 2], insertionIndex: 2), isFalse);
    expect(game.currentPlayer.hand, hand);
    expect(game.currentPlayer.melds, [existing]);
  });

  test('Retrieves multiple run jokers atomically in one insertion', () {
    game.hasDrawnThisTurn = true;
    const jokerA = CardModel(id: 300, isJoker: true);
    const jokerB = CardModel(id: 301, isJoker: true);
    final run = [
      testCard(302, 8),
      jokerA,
      jokerB,
      testCard(303, 5),
    ];
    final meld = Meld(cards: List.of(run));
    game.currentPlayer.melds.add(meld);
    game.currentPlayer.hand.addAll([testCard(304, 7), testCard(305, 6)]);
    final created = RabinoRules.resolveMeld(meld);
    meld.jokerAssignments.addAll(created.jokerAssignments);

    expect(gameService.addCardsToMeld(0, [0, 1], insertionIndex: 1), isTrue);
    expect(meld.cards.map((card) => card.rank), [8, 7, 6, 5]);
    expect(meld.cards.where((card) => card.isJoker), isEmpty);
    expect(game.currentPlayer.hand.map((card) => card.id), [300, 301]);
  });

  test('Preserves a fixed joker for an ace-high extension', () {
    game.hasDrawnThisTurn = true;
    const joker = CardModel(id: 310, isJoker: true);
    final meld = Meld(cards: [
      testCard(311, 13),
      testCard(312, 12),
      joker,
    ]);
    final initial = RabinoRules.resolveMeld(meld);
    meld.jokerAssignments.addAll(initial.jokerAssignments);
    game.currentPlayer.melds.add(meld);
    game.currentPlayer.hand.add(testCard(313, 1));

    expect(gameService.addCardsToMeld(0, [0], insertionIndex: 0), isTrue);
    expect(meld.cards.map((card) => card.rank), [1, 13, 12, null]);
    expect(meld.jokerAssignments[310]!.rank, 11);
  });

  test('Canonicalises a newly-created run before table insertion', () {
    game.hasDrawnThisTurn = true;
    final cards = [
      testCard(320, 6),
      testCard(321, 4),
      testCard(322, 5),
    ];
    game.currentPlayer.hand.addAll(cards);

    expect(gameService.createMeld([0, 1, 2]), isTrue);
    expect(game.currentPlayer.melds.single.cards, [cards[0], cards[2], cards[1]]);
    expect(game.currentPlayer.hand, isEmpty);
  });

  test('Resolves smart additions without mutating the game', () {
    final existing = [testCard(330, 6), testCard(331, 5), testCard(332, 4)];
    final addition = testCard(333, 3);
    game.currentPlayer.melds.add(Meld(cards: List.of(existing)));
    game.currentPlayer.hand.add(addition);

    final result = gameService.resolveAddCardsToMeld(0, [0]);
    expect(result, isNotNull);
    expect(result!.isUnique, isTrue);
    expect(result.alternatives.single.cards.map((card) => card.rank), [6, 5, 4, 3]);
    expect(game.currentPlayer.hand, [addition]);
    expect(game.currentPlayer.melds.single.cards, existing);
  });

  test('Forwards smart meld resolution and application through GameService', () {
    game.hasDrawnThisTurn = true;
    final existing = [testCard(500, 6), testCard(501, 5), testCard(502, 4)];
    final addition = testCard(503, 7);
    game.currentPlayer.melds.add(Meld(cards: List.of(existing)));
    game.currentPlayer.hand.add(addition);

    final result = gameService.resolveAddCardsToMeld(0, [0]);
    expect(result, isNotNull);
    expect(gameService.applyMeldAddition(0, [0], result!.alternatives.single), isTrue);
    expect(game.currentPlayer.melds.single.cards.map((card) => card.rank), [7, 6, 5, 4]);
    expect(game.currentPlayer.hand, isEmpty);
  });

  test('Smart click pipeline applies a unique result independent of side', () {
    game.hasDrawnThisTurn = true;
    final existing = [testCard(510, 6), testCard(511, 5), testCard(512, 4)];
    final addition = testCard(513, 7);
    game.currentPlayer.melds.add(Meld(cards: List.of(existing)));
    game.currentPlayer.hand.add(addition);

    final result = gameService.resolveAddCardsToMeld(0, [0]);
    expect(result!.isUnique, isTrue);
    expect(gameService.applyMeldAddition(0, [0], result.alternatives.single), isTrue);
    expect(game.currentPlayer.melds.single.cards.map((card) => card.rank), [7, 6, 5, 4]);
  });

  test('Smart click pipeline rejects invalid additions atomically', () {
    final existing = [testCard(520, 6), testCard(521, 5), testCard(522, 4)];
    final invalid = testCard(523, 9);
    game.currentPlayer.melds.add(Meld(cards: List.of(existing)));
    game.currentPlayer.hand.add(invalid);

    final result = gameService.resolveAddCardsToMeld(0, [0]);
    expect(result!.isValid, isFalse);
    expect(game.currentPlayer.hand, [invalid]);
    expect(game.currentPlayer.melds.single.cards, existing);
  });

  test('Positional new-meld creation accepts index zero for an empty table', () {
    game.hasDrawnThisTurn = true;
    final cards = [testCard(530, 6), testCard(531, 4), testCard(532, 5)];
    game.currentPlayer.hand.addAll(cards);

    expect(gameService.createMeld([0, 1, 2], insertionIndex: 0), isTrue);
    expect(game.currentPlayer.melds.single.cards.map((card) => card.rank), [6, 5, 4]);
    expect(game.currentPlayer.hand, isEmpty);
  });
}
