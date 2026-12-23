import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/dealer_selection.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/services/game_factory.dart';
import 'package:rabino_frances/services/game_persistence.dart';

CardModel card(int id, int? rank, {bool joker = false}) => CardModel(
      id: id,
      rank: rank,
      isJoker: joker,
    );

Game selectionGame(int playerCount, List<CardModel> cards) {
  final game = Game(
    deck: Deck(),
    players: List.generate(playerCount, (index) => Player('P$index')),
  )
    ..phase = GamePhase.dealerSelection
    ..dealerSelection = DealerSelectionState(
      remainingCards: cards,
      eligiblePlayerIndices: List.generate(playerCount, (index) => index),
    );
  return game;
}

void main() {
  test('dealer selection values use the separate agreed scale', () {
    expect(dealerSelectionValue(card(1, null, joker: true)), 1);
    expect(dealerSelectionValue(card(2, 1)), 1);
    expect(dealerSelectionValue(card(3, 10)), 10);
    expect(dealerSelectionValue(card(4, 11)), 11);
    expect(dealerSelectionValue(card(5, 12)), 12);
    expect(dealerSelectionValue(card(6, 13)), 13);
  });

  test('unique highest card selects the dealer after every player draws', () {
    final game = selectionGame(3, [card(1, 2), card(2, 13), card(3, 7)]);

    expect(game.drawDealerSelectionCard(0, cardIndex: 0), isTrue);
    expect(game.dealerIndex, isNull);
    expect(game.drawDealerSelectionCard(1, cardIndex: 0), isTrue);
    expect(game.drawDealerSelectionCard(2, cardIndex: 0), isTrue);
    expect(game.dealerIndex, 1);
    expect(game.startingPlayerIndex, 2);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.dealerSelection!.completed, isTrue);
  });

  test('only tied highest players draw again', () {
    final game = selectionGame(3, [
      card(1, 10),
      card(2, 10),
      card(3, 2),
      card(4, 7),
      card(5, 13),
    ]);

    expect(game.drawDealerSelectionCard(0, cardIndex: 0), isTrue);
    expect(game.drawDealerSelectionCard(1, cardIndex: 0), isTrue);
    expect(game.drawDealerSelectionCard(2, cardIndex: 0), isTrue);
    expect(game.dealerSelection!.eligiblePlayerIndices, [0, 1]);
    expect(game.dealerSelection!.roundNumber, 2);
    expect(game.drawDealerSelectionCard(0, cardIndex: 0), isTrue);
    expect(game.drawDealerSelectionCard(1, cardIndex: 0), isTrue);
    expect(game.dealerIndex, 1);
    expect(game.dealerSelection!.draws.map((draw) => draw.playerIndex),
        [0, 1, 2, 0, 1]);
  });

  test('lower-value ties do not trigger another round', () {
    final game = selectionGame(4, [
      card(1, 13),
      card(2, 10),
      card(3, 10),
      card(4, 10),
    ]);
    for (int index = 0; index < 4; index++) {
      expect(game.drawDealerSelectionCard(index, cardIndex: 0), isTrue);
    }
    expect(game.dealerIndex, 0);
    expect(game.dealerSelection!.roundNumber, 1);
  });

  test('repeated ties continue without reusing physical cards', () {
    final game = selectionGame(2, [
      card(1, 13),
      card(2, 13),
      card(3, 13),
      card(4, 13),
      card(5, 12),
      card(6, 11),
    ]);
    final drawnIds = <int>[];
    for (final index in [0, 1, 0, 1, 0, 1]) {
      expect(game.drawDealerSelectionCard(index, cardIndex: 0), isTrue);
      drawnIds.add(game.dealerSelection!.draws.last.card.id);
      if (game.dealerIndex != null) break;
    }
    expect(game.dealerIndex, 0);
    expect(drawnIds.toSet(), hasLength(drawnIds.length));
    expect(game.dealerSelection!.remainingCards, isEmpty);
  });

  test('insufficient cards restart the complete selection procedure', () {
    final game = selectionGame(3, [
      card(1, 13),
      card(2, 13),
      card(3, 13),
      card(4, 2),
      card(5, 3),
    ]);

    for (int index = 0; index < 3; index++) {
      expect(game.drawDealerSelectionCard(index, cardIndex: 0), isTrue);
    }

    final selection = game.dealerSelection!;
    expect(selection.eligiblePlayerIndices, [0, 1, 2]);
    expect(selection.remainingCards, hasLength(108));
    expect(selection.currentRoundDraws, isEmpty);
    expect(selection.draws, isEmpty);
    expect(selection.roundNumber, 1);
    expect(selection.completed, isFalse);
    expect(game.dealerIndex, isNull);
    expect(game.startingPlayerIndex, isNull);
    expect(game.phase, GamePhase.dealerSelection);
    expect(selection.remainingCards.map((card) => card.id).toSet(), hasLength(108));
  });

  test('a tie with exactly enough cards continues normally', () {
    final game = selectionGame(3, [
      card(1, 13),
      card(2, 13),
      card(3, 13),
      card(4, 2),
      card(5, 3),
      card(6, 4),
    ]);

    for (int index = 0; index < 3; index++) {
      expect(game.drawDealerSelectionCard(index, cardIndex: 0), isTrue);
    }
    expect(game.dealerSelection!.roundNumber, 2);
    expect(game.dealerSelection!.remainingCards, hasLength(3));
    expect(game.dealerSelection!.eligiblePlayerIndices, [0, 1, 2]);
  });

  test('restarted selection persists as a fresh unfinished selection', () async {
    SharedPreferences.setMockInitialValues({});
    final game = selectionGame(3, [
      card(1, 13),
      card(2, 13),
      card(3, 13),
      card(4, 2),
      card(5, 3),
    ]);
    for (int index = 0; index < 3; index++) {
      game.drawDealerSelectionCard(index, cardIndex: 0);
    }

    await const SharedPreferencesGamePersistence().saveGame(game);
    final restored = await const SharedPreferencesGamePersistence().loadGame();

    expect(restored, isNotNull);
    expect(restored!.phase, GamePhase.dealerSelection);
    expect(restored.dealerSelection!.remainingCards, hasLength(108));
    expect(restored.dealerSelection!.draws, isEmpty);
    expect(restored.dealerSelection!.currentRoundDraws, isEmpty);
    expect(restored.dealerIndex, isNull);
  });

  test('starting player is the next seat for every supported player count', () {
    for (final playerCount in [2, 3, 4]) {
      for (int dealer = 0; dealer < playerCount; dealer++) {
        final cards = List<CardModel>.generate(
          playerCount,
          (index) => card(index, index == dealer ? 13 : 2),
        );
        final game = selectionGame(playerCount, cards);
        for (int index = 0; index < playerCount; index++) {
          expect(game.drawDealerSelectionCard(index, cardIndex: 0), isTrue);
        }
        expect(game.dealerIndex, dealer);
        expect(game.startingPlayerIndex, (dealer + 1) % playerCount);
      }
    }
  });

  test('dealer selection state round-trips without dealing gameplay cards', () async {
    SharedPreferences.setMockInitialValues({});
    final game = GameFactory.createDealerSelectionGame(playerCount: 3);
    final selection = game.dealerSelection!;
    final selected = selection.remainingCards.first;
    expect(game.drawDealerSelectionCard(0, cardIndex: 0), isTrue);

    await const SharedPreferencesGamePersistence().saveGame(game);
    final restored = await const SharedPreferencesGamePersistence().loadGame();

    expect(restored, isNotNull);
    expect(restored!.phase, GamePhase.dealerSelection);
    expect(restored.dealerSelection!.draws.single.card.id, selected.id);
    expect(restored.dealerSelection!.remainingCards, hasLength(107));
    expect(restored.players.every((player) => player.hand.isEmpty), isTrue);
    expect(restored.dealerIndex, isNull);
  });

  test('legacy game creation remains a dealt playable game', () {
    final game = GameFactory.createNewGame(playerCount: 2);

    expect(game.phase, GamePhase.playing);
    expect(game.dealerSelection, isNull);
    expect(game.players.first.hand, hasLength(15));
    expect(game.players[1].hand, hasLength(14));
  });

  test('starting the first match deals every physical card exactly once', () {
    final game = GameFactory.createDealerSelectionGame(playerCount: 4)
      ..dealerIndex = 2
      ..startingPlayerIndex = 3
      ..phase = GamePhase.readyForNextMatch;

    game.startFirstMatch();

    final allCards = [
      ...game.deck.cards,
      ...game.discardPile,
      ...game.players.expand((player) => player.hand),
    ];
    expect(allCards, hasLength(108));
    expect(allCards.map((card) => card.id).toSet(), hasLength(108));
    expect(game.players[3].hand, hasLength(15));
    for (int index = 0; index < game.players.length; index++) {
      if (index != 3) {
        expect(game.players[index].hand, hasLength(14));
      }
    }
    expect(game.currentPlayerIndex, 3);
    expect(game.firstTurnOfRound, isTrue);
    expect(game.hasDrawnThisTurn, isTrue);
    expect(game.phase, GamePhase.playing);
    expect(game.dealerSelection, isNull);
  });

  test('starting the first match is idempotent after the phase changes', () {
    final game = GameFactory.createDealerSelectionGame(playerCount: 2)
      ..dealerIndex = 0
      ..startingPlayerIndex = 1
      ..phase = GamePhase.readyForNextMatch;

    game.startFirstMatch();
    final handIds = [
      for (final player in game.players)
        player.hand.map((card) => card.id).toList(),
    ];
    final deckIds = game.deck.cards.map((card) => card.id).toList();

    game.startFirstMatch();

    expect(game.phase, GamePhase.playing);
    expect(
      [
        for (final player in game.players)
          player.hand.map((card) => card.id).toList(),
      ],
      handIds,
    );
    expect(game.deck.cards.map((card) => card.id).toList(), deckIds);
  });

  test('startFirstMatch rejects a normal between-round game', () {
    final game = GameFactory.createNewGame(playerCount: 2)
      ..phase = GamePhase.readyForNextMatch
      ..dealerIndex = 0;
    game.matchHistory.add(MatchResult(
      matchNumber: 1,
      dealerIndex: 0,
      startingPlayerIndex: 1,
      closingPlayerIndex: 1,
      penaltyPoints: const {0: 0, 1: 0},
      accumulatedPoints: const {0: 0, 1: 0},
    ));
    final before = game.deepCopy();

    game.startFirstMatch();

    expect(game.phase, before.phase);
    expect(game.matchNumber, before.matchNumber);
    expect(game.dealerIndex, before.dealerIndex);
    expect(
      game.players.map((player) => player.hand.map((card) => card.id).toList()).toList(),
      before.players.map((player) => player.hand.map((card) => card.id).toList()).toList(),
    );
  });
}
