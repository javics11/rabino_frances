import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/services/game_service.dart';
import 'package:rabino_frances/services/ai_service.dart';
import 'package:rabino_frances/services/game_persistence.dart';

CardModel drawTestCard(int id) => CardModel(id: id, rank: 5);

Game emptyStockGame(List<CardModel> discards) {
  final game = Game(
    deck: Deck()..cards.clear(),
    players: [Player('You'), Player('Evaristo')],
  )
    ..phase = GamePhase.playing
    ..hasDrawnThisTurn = false;
  game.discardPile.addAll(discards);
  return game;
}

Set<int> gameCardIds(Game game) => {
      ...game.deck.cards.map((card) => card.id),
      ...game.discardPile.map((card) => card.id),
      ...game.players.expand((player) => player.hand).map((card) => card.id),
      ...game.players.expand(
        (player) => player.melds.expand((meld) => meld.cards),
      ).map((card) => card.id),
    };

void expectConserved(Game game, Set<int> expectedIds) {
  final ids = [
    ...game.deck.cards.map((card) => card.id),
    ...game.discardPile.map((card) => card.id),
    ...game.players.expand((player) => player.hand).map((card) => card.id),
    ...game.players.expand(
      (player) => player.melds.expand((meld) => meld.cards),
    ).map((card) => card.id),
  ];
  expect(ids, hasLength(expectedIds.length));
  expect(ids.toSet(), expectedIds);
  for (final id in expectedIds) {
    expect(ids.where((cardId) => cardId == id), hasLength(1));
  }
}

void main() {
  test('replenishes stock while preserving the newest discard', () {
    final old = drawTestCard(1);
    final middle = drawTestCard(2);
    final newest = drawTestCard(3);
    final game = emptyStockGame([old, middle, newest]);
    final service = GameService(game: game);

    expect(service.drawFromDeck(), isTrue);
    expect(game.discardPile.map((card) => card.id), [newest.id]);
    expect(game.currentPlayer.hand.single.id, anyOf(old.id, middle.id));
    expect(game.deck.cards, hasLength(1));
    final allIds = [
      ...game.currentPlayer.hand.map((card) => card.id),
      ...game.deck.cards.map((card) => card.id),
      ...game.discardPile.map((card) => card.id),
    ];
    expect(allIds, hasLength(3));
    expect(allIds.toSet(), {1, 2, 3});
    expect(allIds.toSet(), hasLength(allIds.length));
    expect(game.discardPile.last.id, 3);
  });

  test('recycles exactly one older card from two discards', () {
    final game = emptyStockGame([drawTestCard(10), drawTestCard(11)]);
    final service = GameService(game: game);

    expect(service.drawFromDeck(), isTrue);
    expect(game.currentPlayer.hand.single.id, 10);
    expect(game.discardPile.single.id, 11);
  });

  test('does not draw or record undo with fewer than two discards', () {
    for (final discards in [
      <CardModel>[],
      [drawTestCard(20)],
    ]) {
      final game = emptyStockGame(discards);
      final service = GameService(game: game);
      final beforeDiscard = List<int>.of(game.discardPile.map((card) => card.id));

      expect(service.drawFromDeck(), isFalse);
      expect(game.currentPlayer.hand, isEmpty);
      expect(game.discardPile.map((card) => card.id), beforeDiscard);
      expect(game.hasDrawnThisTurn, isFalse);
      expect(service.canUndo, isFalse);
    }
  });

  test('undo restores the exact pre-replenishment piles', () {
    final game = emptyStockGame([
      drawTestCard(30),
      drawTestCard(31),
      drawTestCard(32),
    ]);
    final service = GameService(game: game);
    final beforeDiscard = game.discardPile.map((card) => card.id).toList();
    final beforeDeck = game.deck.cards.map((card) => card.id).toList();

    expect(service.drawFromDeck(), isTrue);
    expect(service.canUndo, isTrue);
    expect(service.undo(), isTrue);
    expect(game.discardPile.map((card) => card.id), beforeDiscard);
    expect(game.deck.cards.map((card) => card.id), beforeDeck);
    expect(game.currentPlayer.hand, isEmpty);
    expect(game.hasDrawnThisTurn, isFalse);
  });

  test('replenishes repeatedly without losing or duplicating cards', () {
    final game = emptyStockGame(
      List.generate(5, (index) => drawTestCard(40 + index)),
    );
    game.players[0].hand.addAll([drawTestCard(100), drawTestCard(101)]);
    game.players[1].hand.addAll([drawTestCard(102), drawTestCard(103)]);
    final service = GameService(game: game);
    final expectedIds = gameCardIds(game);

    // Draw and discard every recycled card so the stock becomes empty again.
    for (var draw = 0; draw < 4; draw++) {
      final retainedDiscardId = game.discardPile.last.id;
      expect(service.drawFromDeck(), isTrue);
      expect(game.discardPile.last.id, retainedDiscardId);
      final drawn = game.currentPlayer.hand.last;
      expect(service.discardCard(drawn), isTrue);
      expectConserved(game, expectedIds);
    }

    expect(game.deck.cards, isEmpty);
    final retainedDiscardId = game.discardPile.last.id;
    expect(service.drawFromDeck(), isTrue);
    expect(game.discardPile.last.id, retainedDiscardId);
    expect(game.currentPlayer.hand, hasLength(3));
    expectConserved(game, expectedIds);
  });

  test('AI turn replenishes stock and then discards normally', () {
    final game = emptyStockGame([drawTestCard(50), drawTestCard(51)]);
    game.players[0].hand.add(drawTestCard(52));
    game.players[1].hand.add(drawTestCard(53));
    game.currentPlayerIndex = 1;
    final expectedIds = gameCardIds(game);
    final retainedDiscardId = game.discardPile.last.id;

    AiService(game: game).playTurn();

    expect(game.players[1].hand, hasLength(1));
    expect(game.currentPlayerIndex, 0);
    expect(game.discardPile.map((card) => card.id), contains(51));
    expect(game.discardPile, hasLength(2));
    expect(game.discardPile.map((card) => card.id), contains(retainedDiscardId));
    expectConserved(game, expectedIds);
  });

  test('save and continue preserves a replenished game state', () async {
    final game = emptyStockGame([drawTestCard(60), drawTestCard(61)]);
    game.currentPlayerIndex = 0;
    final service = GameService(game: game);
    expect(service.drawFromDeck(), isTrue);
    final savedIds = gameCardIds(game);
    final savedDeck = game.deck.cards.map((card) => card.id).toList();
    final savedDiscard = game.discardPile.map((card) => card.id).toList();
    final savedHands = game.players
        .map((player) => player.hand.map((card) => card.id).toList())
        .toList();
    final savedTurn = game.currentPlayerIndex;
    final savedDrawn = game.hasDrawnThisTurn;

    final persistence = InMemoryGamePersistence();
    await persistence.saveGame(game);
    final restored = await persistence.loadGame();

    expect(restored, isNotNull);
    expect(restored!.deck.cards.map((card) => card.id), savedDeck);
    expect(restored.discardPile.map((card) => card.id), savedDiscard);
    expect(restored.players.map((p) => p.hand.map((c) => c.id).toList()), savedHands);
    expect(restored.currentPlayerIndex, savedTurn);
    expect(restored.hasDrawnThisTurn, savedDrawn);
    expectConserved(restored, savedIds);
    expect(GameService(game: restored).discardCard(restored.currentPlayer.hand.first), isTrue);
  });
}
