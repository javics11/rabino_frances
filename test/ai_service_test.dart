import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/services/ai_service.dart';

void main() {
  test('AI plays the current AI player only', () {
    final players = [Player('You'), Player('AI 1'), Player('AI 2'), Player('AI 3')];
    final game = Game(deck: Deck(), players: players)
      ..firstTurnOfRound = false
      ..currentPlayerIndex = 2;
    players[0].hand.add(const CardModel(id: 100, rank: 1));
    players[1].hand.add(const CardModel(id: 101, rank: 2));
    players[2].hand.add(const CardModel(id: 102, rank: 3));
    players[3].hand.add(const CardModel(id: 103, rank: 4));

    AiService(game: game).playTurn();

    expect(game.currentPlayerIndex, 3);
    expect(players[0].hand, hasLength(1));
    expect(players[1].hand, hasLength(1));
    expect(players[2].hand, hasLength(1));
    expect(players[3].hand, hasLength(1));
    expect(game.discardPile, hasLength(1));
  });

  test('AI does nothing after match completion', () {
    final players = [Player('You'), Player('AI')];
    final game = Game(deck: Deck(), players: players)
      ..currentPlayerIndex = 1
      ..phase = GamePhase.matchFinished;
    players[1].hand.add(const CardModel(id: 200, rank: 7));
    final deckBefore = List.of(game.deck.cards);

    AiService(game: game).playTurn();

    expect(players[1].hand, hasLength(1));
    expect(game.currentPlayerIndex, 1);
    expect(game.deck.cards, deckBefore);
    expect(game.discardPile, isEmpty);
    expect(game.phase, GamePhase.matchFinished);
    expect(game.matchHistory, isEmpty);
  });

  test('AI turn skips a non-participating next seat', () {
    final players = [Player('You'), Player('AI 1'), Player('AI 2'), Player('AI 3')]
      ..[2].isParticipating = false;
    final game = Game(deck: Deck(), players: players)
      ..currentPlayerIndex = 1
      ..firstTurnOfRound = false;
    players[1].hand.addAll(const [
      CardModel(id: 301, rank: 3),
      CardModel(id: 302, rank: 4),
    ]);

    AiService(game: game).playTurn();

    expect(game.currentPlayerIndex, 3);
    expect(game.turnId, 1);
    expect(players[1].hand, hasLength(2));
    expect(players[2].hand, isEmpty);
    expect(players[3].hand, isEmpty);
    expect(game.discardPile, hasLength(1));
  });
}
