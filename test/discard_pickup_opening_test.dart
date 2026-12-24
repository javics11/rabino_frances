import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/opening_attempt_snapshot.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/services/game_service.dart';
import 'package:rabino_frances/services/game_persistence.dart';
import 'package:rabino_frances/screens/game_screen.dart';
import 'package:rabino_frances/rules/meld_search.dart';

class _MemoryPersistence implements GamePersistence {
  @override
  Future<bool> hasSavedGame() async => false;

  @override
  Future<Game?> loadGame() async => null;

  @override
  Future<void> deleteSavedGame() async {}

  @override
  Future<void> saveGame(Game game) async {}
}

CardModel _card(int id, int rank, SpanishSuit suit) =>
    CardModel(id: id, rank: rank, suit: suit);

void _addFiftyOnePointOpening(Game game) {
  game.currentPlayer.hand.addAll([
    _card(8101, 13, SpanishSuit.bastos),
    _card(8102, 13, SpanishSuit.copas),
    _card(8103, 13, SpanishSuit.oros),
    _card(8104, 7, SpanishSuit.bastos),
    _card(8105, 7, SpanishSuit.copas),
    _card(8106, 7, SpanishSuit.oros),
  ]);
}

void main() {
  test('unopened player cannot directly pick up an insufficient discard', () {
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')])
      ..firstTurnOfRound = false;
    game.currentPlayer.hand.add(_card(8110, 7, SpanishSuit.bastos));
    final topDiscard = _card(8111, 8, SpanishSuit.copas);
    game.discardPile.add(topDiscard);
    final handBefore = List<CardModel>.of(game.currentPlayer.hand);
    final discardBefore = List<CardModel>.of(game.discardPile);

    expect(game.canDrawFromDiscard(), isFalse);
    game.drawFromDiscard();

    expect(game.currentPlayer.hand, handBefore);
    expect(game.discardPile, discardBefore);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(game.currentPlayer.openingState, OpeningState.notStarted);
    expect(game.currentPlayer.openingPoints, 0);
    expect(game.currentPlayer.openingMeldCardIds, isEmpty);
    expect(game.openingAttemptSnapshot, isNull);
    expect(game.currentPlayerIndex, 0);
    expect(game.turnId, 0);
    expect(game.firstTurnOfRound, isFalse);
  });

  test('service rejects an invalid pickup without history or notification', () {
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')])
      ..firstTurnOfRound = false;
    game.currentPlayer.hand.add(_card(8120, 2, SpanishSuit.bastos));
    game.discardPile.add(_card(8121, 3, SpanishSuit.copas));
    var changed = 0;
    final service = GameService(game: game, onChanged: () => changed++);
    final handBefore = List<CardModel>.of(game.currentPlayer.hand);
    final discardBefore = List<CardModel>.of(game.discardPile);

    expect(service.drawFromDiscard(), isFalse);

    expect(
      service.lastDiscardPickupResult,
      DiscardPickupResult.openingUnavailable,
    );
    expect(service.canUndo, isFalse);
    expect(service.undoHistoryLength, 0);
    expect(changed, 0);
    expect(game.currentPlayer.hand, handBefore);
    expect(game.discardPile, discardBefore);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(game.openingAttemptSnapshot, isNull);
  });

  test('discard can complete exactly 51 and pickup becomes mandatory opening', () {
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')])
      ..firstTurnOfRound = false;
    game.currentPlayer.hand.addAll([
      _card(8130, 13, SpanishSuit.bastos),
      _card(8131, 13, SpanishSuit.copas),
      _card(8132, 7, SpanishSuit.bastos),
      _card(8133, 7, SpanishSuit.copas),
      _card(8135, 7, SpanishSuit.oros),
    ]);
    final topDiscard = _card(8134, 13, SpanishSuit.oros);
    game.discardPile.add(topDiscard);
    var changed = 0;
    final service = GameService(game: game, onChanged: () => changed++);

    final opening = MeldSearch.findOpening([
      ...game.currentPlayer.hand,
      topDiscard,
    ]);
    expect(opening.openingPossible, isTrue);
    expect(opening.totalPoints, 51);
    expect(service.drawFromDiscard(), isTrue);
    expect(changed, 1);
    expect(game.currentPlayer.hand.last, same(topDiscard));
    expect(
      game.currentPlayer.hand.where((card) => card.id == topDiscard.id),
      hasLength(1),
    );
    expect(game.discardPile, isEmpty);
    expect(game.currentPlayer.openingState, OpeningState.inProgress);
    expect(game.openingAttemptSnapshot!.drawSource, OpeningDrawSource.discard);
    expect(game.canDiscard(), isFalse);
    expect(game.endTurn(), isFalse);
  });

  test('hand can open without using the unrelated top discard', () {
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')])
      ..firstTurnOfRound = false;
    _addFiftyOnePointOpening(game);
    final unrelatedDiscard = _card(8140, 2, SpanishSuit.espadas);
    game.discardPile.add(unrelatedDiscard);

    expect(game.canDrawFromDiscard(), isTrue);
    expect(
      game.tryDrawFromDiscard(),
      DiscardPickupResult.pickedUp,
    );
    expect(game.currentPlayer.hand.last, same(unrelatedDiscard));
    expect(game.currentPlayer.hand.where((card) => card.id == 8140), hasLength(1));
  });

  test('pickup may enable an opening above 51 with a contextual Joker', () {
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')])
      ..firstTurnOfRound = false;
    game.currentPlayer.hand.addAll([
      _card(8190, 13, SpanishSuit.bastos),
      _card(8191, 13, SpanishSuit.copas),
      _card(8192, 7, SpanishSuit.oros),
      _card(8193, 8, SpanishSuit.oros),
      const CardModel(id: 8194, isJoker: true),
    ]);
    game.discardPile.add(_card(8195, 13, SpanishSuit.oros));

    final opening = MeldSearch.findOpening([
      ...game.currentPlayer.hand,
      game.discardPile.last,
    ]);
    expect(opening.openingPossible, isTrue);
    expect(opening.totalPoints, 54);
    game.drawFromDiscard();
    expect(game.hasDrawnThisTurn, isTrue);
  });

  test('pickup can complete an Ace group using its legal opening value', () {
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')])
      ..firstTurnOfRound = false;
    game.currentPlayer.hand.addAll([
      _card(8200, 13, SpanishSuit.bastos),
      _card(8201, 13, SpanishSuit.copas),
      _card(8202, 13, SpanishSuit.oros),
      _card(8203, 1, SpanishSuit.bastos),
      _card(8204, 1, SpanishSuit.copas),
    ]);
    game.discardPile.add(_card(8205, 1, SpanishSuit.oros));

    final opening = MeldSearch.findOpening([
      ...game.currentPlayer.hand,
      game.discardPile.last,
    ]);
    expect(opening.openingPossible, isTrue);
    expect(opening.totalPoints, 63);
    game.drawFromDiscard();
    expect(game.hasDrawnThisTurn, isTrue);
  });

  test('opened player pickup skips opening check but keeps draw restrictions', () {
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')])
      ..firstTurnOfRound = false;
    game.currentPlayer
      ..hasOpened = true
      ..openingState = OpeningState.completed;
    game.discardPile.add(_card(8150, 2, SpanishSuit.oros));

    expect(game.canDrawFromDiscard(), isTrue);
    game.drawFromDiscard(); // Existing void model API remains callable.
    expect(game.hasDrawnThisTurn, isTrue);
    expect(game.currentPlayer.openingState, OpeningState.completed);
    expect(game.openingAttemptSnapshot, isNull);
    expect(game.canDrawFromDiscard(), isFalse);
  });

  test('duplicate physical card IDs cannot satisfy opening twice', () {
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')])
      ..firstTurnOfRound = false;
    game.currentPlayer.hand.addAll([
      _card(8160, 13, SpanishSuit.bastos),
      _card(8161, 13, SpanishSuit.copas),
      _card(8160, 13, SpanishSuit.oros),
      _card(8162, 7, SpanishSuit.bastos),
      _card(8163, 7, SpanishSuit.copas),
    ]);
    game.discardPile.add(_card(8164, 7, SpanishSuit.oros));

    expect(game.canDrawFromDiscard(), isFalse);
  });

  testWidgets('invalid human pickup warns and stock draw remains available', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')])
      ..firstTurnOfRound = false;
    game.currentPlayer.hand.add(_card(8170, 2, SpanishSuit.bastos));
    final discard = _card(8171, 3, SpanishSuit.copas);
    game.discardPile.add(discard);
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(game: game, persistence: _MemoryPersistence()),
    ));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('discard-pile-hit-area')));
    await tester.pump();

    expect(
      find.text(
        'No puedes recoger el descarte porque no alcanzas los 51 puntos para abrir.',
      ),
      findsOneWidget,
    );
    expect(game.currentPlayer.hand, hasLength(1));
    expect(game.discardPile, [discard]);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(game.openingAttemptSnapshot, isNull);

    await tester.tap(find.byKey(const ValueKey('draw-pile')));
    await tester.pump();
    expect(game.hasDrawnThisTurn, isTrue);
    expect(game.currentPlayer.hand, hasLength(2));
  });

  testWidgets('valid human discard pickup still works', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final game = Game(deck: Deck(), players: [Player('You'), Player('AI')])
      ..firstTurnOfRound = false;
    _addFiftyOnePointOpening(game);
    final discard = _card(8180, 2, SpanishSuit.espadas);
    game.discardPile.add(discard);
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(game: game, persistence: _MemoryPersistence()),
    ));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('discard-pile-hit-area')));
    await tester.pump();

    expect(game.currentPlayer.hand.last, same(discard));
    expect(game.discardPile, isEmpty);
    expect(game.hasDrawnThisTurn, isTrue);
    expect(game.currentPlayer.openingState, OpeningState.inProgress);
  });
}
