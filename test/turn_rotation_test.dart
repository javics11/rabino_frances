import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/services/game_service.dart';

void main() {
  Game playableGame() => Game(
        deck: Deck(),
        players: [Player('P0'), Player('P1'), Player('P2'), Player('P3')],
      )..hasDrawnThisTurn = true;

  test('participating players retain normal turn order and wrap around', () {
    final game = playableGame()..currentPlayerIndex = 3;

    expect(game.endTurn(), isTrue);
    expect(game.currentPlayerIndex, 0);
    expect(game.turnId, 1);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(game.firstTurnOfRound, isFalse);

    game.hasDrawnThisTurn = true;
    expect(game.endTurn(), isTrue);
    expect(game.currentPlayerIndex, 1);
    expect(game.turnId, 2);
  });

  test('skips one or more non-participating seats in stable order', () {
    final skippedMeld = Meld(cards: const [
      CardModel(id: 810, rank: 6, suit: SpanishSuit.bastos),
      CardModel(id: 811, rank: 6, suit: SpanishSuit.copas),
      CardModel(id: 812, rank: 6, suit: SpanishSuit.espadas),
    ]);
    final game = playableGame()
      ..players[1].isParticipating = false
      ..players[1].melds.add(skippedMeld)
      ..players[1].hand.add(const CardModel(
        id: 800,
        rank: 4,
        suit: SpanishSuit.bastos,
      ))
      ..currentPlayerIndex = 0;
    final skippedHand = List<CardModel>.of(game.players[1].hand);

    expect(game.endTurn(), isTrue);
    expect(game.currentPlayerIndex, 2);
    expect(game.turnId, 1);
    expect(game.players[1].hand, skippedHand);
    expect(game.players[1].melds.single, same(skippedMeld));

    final multipleSkipped = playableGame()
      ..players[1].isParticipating = false
      ..players[2].isParticipating = false;
    expect(multipleSkipped.endTurn(), isTrue);
    expect(multipleSkipped.currentPlayerIndex, 3);
    expect(multipleSkipped.turnId, 1);
    expect(game.players.map((player) => player.name), ['P0', 'P1', 'P2', 'P3']);
  });

  test('wraps across skipped seats and alternates the only two participants', () {
    final game = playableGame()
      ..players[0].isParticipating = false
      ..players[3].isParticipating = false
      ..currentPlayerIndex = 2;

    expect(game.endTurn(), isTrue);
    expect(game.currentPlayerIndex, 1);
    expect(game.turnId, 1);

    game.hasDrawnThisTurn = true;
    expect(game.endTurn(), isTrue);
    expect(game.currentPlayerIndex, 2);
    expect(game.turnId, 2);
  });

  test('rejects rotation when there is no other participating player', () {
    for (final participatingFlags in [
      [true, false, false, false],
      [false, false, false, false],
    ]) {
      final game = playableGame();
      for (var index = 0; index < game.players.length; index++) {
        game.players[index].isParticipating = participatingFlags[index];
      }
      final before = game.deepCopy();

      expect(game.endTurn(), isFalse);
      expect(game.currentPlayerIndex, before.currentPlayerIndex);
      expect(game.turnId, before.turnId);
      expect(game.firstTurnOfRound, before.firstTurnOfRound);
      expect(game.hasDrawnThisTurn, before.hasDrawnThisTurn);
      expect(game.openingAttemptSnapshot, before.openingAttemptSnapshot);
      expect(game.matchHistory, isEmpty);
    }
  });

  test('discard advances once to the next participating player', () {
    final game = playableGame()
      ..players[1].isParticipating = false
      ..currentPlayerIndex = 0;
    final discarded = const CardModel(
      id: 801,
      rank: 9,
      suit: SpanishSuit.espadas,
    );
    game.currentPlayer.hand.addAll([
      discarded,
      const CardModel(id: 802, rank: 10, suit: SpanishSuit.espadas),
    ]);
    final service = GameService(game: game);

    expect(service.discardCard(discarded), isTrue);
    expect(game.discardPile.map((card) => card.id), [801]);
    expect(game.currentPlayerIndex, 2);
    expect(game.turnId, 1);
    expect(game.players[1].hand, isEmpty);
  });
}
