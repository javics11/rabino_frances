import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/rules/rabino_rules.dart';
import 'package:rabino_frances/screens/game_screen.dart';
import 'package:rabino_frances/services/game_service.dart';
import 'package:rabino_frances/widgets/meld_area_widget.dart';
import 'package:rabino_frances/widgets/player_hand_widget.dart';

CardModel natural(int id, int rank, [SpanishSuit suit = SpanishSuit.bastos]) =>
    CardModel(id: id, rank: rank, suit: suit);

CardModel joker(int id) => CardModel(id: id, isJoker: true);

Meld jokerStraight(int jokerId) => Meld(
      cards: [natural(10 + jokerId, 5), joker(jokerId), natural(20 + jokerId, 7)],
      jokerAssignments: {
        jokerId: JokerAssignment(
          jokerId: jokerId,
          rank: 6,
          suit: SpanishSuit.bastos,
        ),
      },
    );

void trackOpening(Player player, Meld meld) {
  player.recordOpeningMeld(meld, RabinoRules.meldPoints(meld)!);
}

void main() {
  test('a straight Joker cannot be retrieved before opening', () {
    final game = Game(deck: Deck(), players: [Player('Player'), Player('AI')])
      ..hasDrawnThisTurn = true;
    final player = game.currentPlayer;
    final meld = jokerStraight(100);
    player.melds.add(meld);
    trackOpening(player, meld);
    final naturalSix = natural(101, 6);
    player.hand.add(naturalSix);
    final openingPointsBefore = player.openingPoints;
    final trackedIdsBefore = player.openingMeldCardIds
        .map(List<int>.of)
        .toList();
    final meldIdsBefore = meld.cards.map((card) => card.id).toList();

    expect(player.hasOpened, isFalse);
    expect(game.wouldRetrieveJokerBeforeOpening(0, [0]), isTrue);
    expect(game.resolveAddCardsToMeld(0, [0])!.alternatives, isEmpty);
    expect(game.addCardsToMeld(0, [0]), isFalse);

    expect(player.hand, [naturalSix]);
    expect(meld.cards.map((card) => card.id), meldIdsBefore);
    expect(meld.jokerAssignments.keys, [100]);
    expect(player.openingPoints, openingPointsBefore);
    expect(player.openingMeldCardIds, trackedIdsBefore);
  });

  test('a group Joker cannot be retrieved before opening through service', () {
    final game = Game(deck: Deck(), players: [Player('Player'), Player('AI')])
      ..hasDrawnThisTurn = true;
    final player = game.currentPlayer;
    final meld = Meld(
      cards: [
        natural(200, 12, SpanishSuit.oros),
        natural(201, 12, SpanishSuit.copas),
        joker(202),
      ],
      jokerAssignments: {202: const JokerAssignment(jokerId: 202, rank: 12)},
    );
    player.melds.add(meld);
    trackOpening(player, meld);
    player.hand.addAll([
      natural(203, 12, SpanishSuit.espadas),
      natural(204, 12, SpanishSuit.bastos),
    ]);
    var saveCalls = 0;
    final service = GameService(game: game, onChanged: () => saveCalls++);
    final rawAlternative = RabinoRules.resolveAddCardsToMeld(meld, [
      player.hand[0],
      player.hand[1],
    ]).alternatives.single;
    final handBefore = List<CardModel>.of(player.hand);
    final meldIdsBefore = meld.cards.map((card) => card.id).toList();
    final pointsBefore = player.openingPoints;
    final trackedBefore = player.openingMeldCardIds.map(List<int>.of).toList();

    expect(rawAlternative.retrievedJokers.map((card) => card.id), [202]);
    expect(service.resolveAddCardsToMeld(0, [0, 1])!.alternatives, isEmpty);
    expect(service.addCardsToMeld(0, [0, 1]), isFalse);
    expect(service.applyMeldAddition(0, [0, 1], rawAlternative), isFalse);

    expect(player.hand, handBefore);
    expect(meld.cards.map((card) => card.id), meldIdsBefore);
    expect(player.openingPoints, pointsBefore);
    expect(player.openingMeldCardIds, trackedBefore);
    expect(service.undoHistoryLength, 0);
    expect(saveCalls, 0);
  });

  test('a legal non-Joker opening extension updates tracked points', () {
    final game = Game(deck: Deck(), players: [Player('Player'), Player('AI')])
      ..hasDrawnThisTurn = true;
    final player = game.currentPlayer;
    final meld = Meld(cards: [natural(300, 5), natural(301, 6), natural(302, 7)]);
    player.melds.add(meld);
    trackOpening(player, meld);
    player.hand.addAll([natural(303, 8), natural(304, 9)]);
    expect(
      game.resolveAddCardsToMeld(0, [0])!.alternatives.single.retrievedJokers,
      isEmpty,
    );

    expect(game.addCardsToMeld(0, [0], insertionIndex: 3), isTrue);
    expect(player.hand.map((card) => card.id), [304]);
    expect(meld.cards.map((card) => card.rank), [5, 6, 7, 8]);
    expect(player.openingPoints, 26);
    expect(player.openingMeldCardIds.single,
        meld.cards.map((card) => card.id).toList());
    expect(player.hasOpened, isFalse);
    expect(player.openingState, OpeningState.inProgress);

    expect(game.addCardsToMeld(0, [0], insertionIndex: 4), isTrue);
    expect(player.openingPoints, 35);
    expect(meld.cards.map((card) => card.rank), [5, 6, 7, 8, 9]);
    expect(player.openingState, OpeningState.inProgress);
  });

  test('retrieval is allowed in the same turn after exactly 51 opening points', () {
    final game = Game(deck: Deck(), players: [Player('Player'), Player('AI')])
      ..hasDrawnThisTurn = true;
    final player = game.currentPlayer;
    final turnId = game.turnId;
    player.hand.addAll([
      natural(400, 10),
      joker(401),
      natural(402, 12),
      natural(403, 6),
      natural(404, 7),
      natural(405, 8),
      natural(406, 11),
    ]);

    expect(game.createMeldResult([0, 1, 2]).success, isTrue);
    expect(game.createMeldResult([0, 1, 2]).success, isTrue);
    expect(player.openingPoints, 51);
    expect(player.hasOpened, isTrue);
    expect(player.openingState, OpeningState.completed);

    expect(game.wouldRetrieveJokerBeforeOpening(0, [0]), isFalse);
    final result = game.resolveAddCardsToMeld(0, [0])!;
    expect(result.alternatives, hasLength(1));
    expect(result.alternatives.single.retrievedJokers.map((card) => card.id), [401]);
    expect(game.addCardsToMeld(0, [0], insertionIndex: 2), isTrue);
    expect(player.hand.map((card) => card.id), [401]);
    expect(player.melds.first.cards.map((card) => card.rank), [12, 11, 10]);
    expect(game.currentPlayerIndex, 0);
    expect(game.turnId, turnId);
    expect(game.hasDrawnThisTurn, isTrue);
  });

  test('an opening below 51 does not preview retrieval', () {
    final game = Game(deck: Deck(), players: [Player('Player'), Player('AI')])
      ..hasDrawnThisTurn = true;
    final player = game.currentPlayer;
    final meld = jokerStraight(500);
    player.melds.add(meld);
    trackOpening(player, meld);
    player.hand.add(natural(501, 6));

    expect(player.openingPoints, lessThan(51));
    expect(game.wouldRetrieveJokerBeforeOpening(0, [0]), isTrue);
    expect(game.resolveAddCardsToMeld(0, [0])!.alternatives, isEmpty);
  });

  test('a prohibited preview alternative cannot be applied', () {
    final game = Game(deck: Deck(), players: [Player('Player'), Player('AI')])
      ..hasDrawnThisTurn = true;
    final player = game.currentPlayer;
    final meld = jokerStraight(600);
    player.melds.add(meld);
    trackOpening(player, meld);
    player.hand.add(natural(601, 6));
    final rawAlternative = RabinoRules.resolveAddCardsToMeld(meld, [
      player.hand.single,
    ]).alternatives.single;
    final gameBefore = game.deepCopy();
    final service = GameService(game: game);

    expect(rawAlternative.retrievedJokers, hasLength(1));
    expect(game.applyMeldAddition(0, [0], rawAlternative), isFalse);
    expect(game.currentPlayer.hand.map((card) => card.id),
        gameBefore.currentPlayer.hand.map((card) => card.id));
    expect(game.currentPlayer.melds.single.cards.map((card) => card.id),
        gameBefore.currentPlayer.melds.single.cards.map((card) => card.id));
    expect(service.undoHistoryLength, 0);
  });

  test('Cancel Opening restores an incomplete extended opening', () {
    final deck = Deck();
    deck.cards
      ..clear()
      ..add(natural(700, 2));
    final game = Game(deck: deck, players: [Player('Player'), Player('AI')]);
    final player = game.currentPlayer;
    player.hand.addAll([
      natural(701, 5),
      natural(702, 6),
      natural(703, 7),
      natural(704, 8),
    ]);
    final expectedIds = [701, 702, 703, 704, 700]..sort();
    expect(game.drawCard(), isTrue);
    final postDrawHandIds = player.hand.map((card) => card.id).toList();

    expect(game.createMeldResult([0, 1, 2]).success, isTrue);
    expect(game.addCardsToMeld(0, [0], insertionIndex: 0), isTrue);
    expect(player.openingPoints, 26);
    expect(player.openingMeldCardIds, hasLength(1));
    expect(game.canCancelOpening(), isTrue);

    expect(game.cancelOpening(), isTrue);
    expect(player.hand.map((card) => card.id), postDrawHandIds);
    expect(player.melds, isEmpty);
    expect(player.openingState, OpeningState.notStarted);
    expect(player.openingPoints, 0);
    expect(player.openingMeldCardIds, isEmpty);
    expect(game.openingAttemptSnapshot, isNull);
    expect(game.hasDrawnThisTurn, isTrue);
    final restoredIds = [...player.hand.map((card) => card.id),
      ...game.deck.cards.map((card) => card.id),
      ...game.discardPile.map((card) => card.id)]..sort();
    expect(restoredIds, expectedIds);
  });

  testWidgets('opening Joker retrieval is rejected with a clear warning', (
    tester,
  ) async {
    final game = Game(deck: Deck(), players: [Player('Player'), Player('AI')])
      ..hasDrawnThisTurn = true;
    final player = game.currentPlayer;
    final meld = jokerStraight(800);
    player.melds.add(meld);
    trackOpening(player, meld);
    player.hand.add(natural(801, 6));
    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.pump();

    final hand = tester.widget<PlayerHandWidget>(
      find.byKey(const ValueKey('human-hand-group')),
    );
    hand.onCardTapped!(0);
    await tester.pump();
    final meldArea = tester.widget<MeldAreaWidget>(
      find.byKey(const ValueKey('human-meld-area')),
    );
    meldArea.onMeldTapped!(0, tester.getRect(find.byKey(
      const ValueKey('human-meld-area'),
    )).center);
    await tester.pump();

    expect(
      find.text(
        'Completa primero tu apertura de 51 puntos para recuperar un Joker.',
      ),
      findsOneWidget,
    );
    expect(player.hand.single.id, 801);
    expect(player.melds.single.cards.map((card) => card.id), [810, 800, 820]);
  });
}
