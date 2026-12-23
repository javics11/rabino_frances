import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';

CardModel scoringCard(int id, int rank) =>
    CardModel(id: id, rank: rank, suit: SpanishSuit.oros);

void main() {
  test('scores remaining cards and updates accumulated points once', () {
    final players = [Player('You'), Player('AI')];
    final game = Game(deck: Deck(), players: players)
      ..hasDrawnThisTurn = true
      ..dealerIndex = 1
      ..startingPlayerIndex = 0;
    players[0]
      ..hasOpened = true
      ..openingState = OpeningState.completed
      ..hand.addAll([
        scoringCard(1, 4),
        scoringCard(2, 5),
        scoringCard(3, 6),
      ]);
    players[1]
      ..accumulatedPoints = 10
      ..hand.addAll(const [
        CardModel(id: 4, isJoker: true),
        CardModel(id: 5, rank: 1, suit: SpanishSuit.bastos),
        CardModel(id: 6, rank: 7, suit: SpanishSuit.copas),
      ]);

    expect(game.createMeld([0, 1, 2]), isTrue);

    final result = game.matchHistory.single;
    expect(result.penaltyPoints, {0: 0, 1: 38});
    expect(result.accumulatedPoints, {0: 0, 1: 48});
    expect(players[0].accumulatedPoints, 0);
    expect(players[1].accumulatedPoints, 48);

    game.createMeld([0, 1, 2]);
    expect(game.matchHistory, hasLength(1));
    expect(players[1].accumulatedPoints, 48);
  });

  test('does not score inactive players', () {
    final players = [Player('You'), Player('AI'), Player('Inactive')];
    final game = Game(deck: Deck(), players: players)..hasDrawnThisTurn = true;
    players[0]
      ..hasOpened = true
      ..openingState = OpeningState.completed
      ..hand.addAll([
        scoringCard(10, 4),
        scoringCard(11, 5),
        scoringCard(12, 6),
      ]);
    players[1].hand.add(scoringCard(13, 9));
    players[2]
      ..isParticipating = false
      ..accumulatedPoints = 25
      ..hand.add(scoringCard(14, 10));

    expect(game.createMeld([0, 1, 2]), isTrue);

    expect(game.matchHistory.single.penaltyPoints, {0: 0, 1: 9});
    expect(game.matchHistory.single.accumulatedPoints, {0: 0, 1: 9});
    expect(players[2].accumulatedPoints, 25);
  });
}
