import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/rules/meld_search.dart';
import 'package:rabino_frances/rules/rabino_rules.dart';
import 'package:rabino_frances/services/ai_service.dart';

CardModel _card(int id, int rank, SpanishSuit suit) =>
    CardModel(id: id, rank: rank, suit: suit);

Game _aiGame({bool opened = false, bool emptyStock = false}) {
  final players = [Player('You'), Player('AI')];
  final deck = Deck();
  if (emptyStock) deck.cards.clear();
  final game = Game(deck: deck, players: players)
    ..currentPlayerIndex = 1
    ..firstTurnOfRound = false;
  players[1]
    ..hasOpened = opened
    ..openingState = opened ? OpeningState.completed : OpeningState.notStarted;
  return game;
}

void _setStock(Game game, List<CardModel> cards) {
  game.deck.cards
    ..clear()
    ..addAll(cards);
}

List<CardModel> _allCards(Game game) => [
      ...game.deck.cards,
      ...game.discardPile,
      ...game.players.expand((player) => player.hand),
      ...game.players.expand((player) => player.melds).expand((meld) => meld.cards),
    ];

void _expectCardConservation(Game game, Set<int> expectedIds) {
  final cards = _allCards(game);
  final actualIds = cards.map((card) => card.id).toList();
  expect(actualIds, hasLength(expectedIds.length));
  expect(actualIds.toSet(), expectedIds);
  expect(actualIds.toSet(), hasLength(actualIds.length));
}

Meld _naturalRun(List<CardModel> cards) => Meld(cards: cards);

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

  test('opened AI can draw a discard useful for another player meld', () {
    final game = _aiGame(opened: true)..hasDrawnThisTurn = false;
    final ownerMeld = Meld(cards: [
      _card(900, 7, SpanishSuit.espadas),
      _card(901, 6, SpanishSuit.espadas),
      _card(902, 5, SpanishSuit.espadas),
    ]);
    final usefulDiscard = _card(903, 8, SpanishSuit.espadas);
    final filler = _card(904, 2, SpanishSuit.copas);
    final knownStockCard = _card(905, 9, SpanishSuit.oros);
    game.players[0].melds.add(ownerMeld);
    game.players[1].hand.add(filler);
    game.discardPile.add(usefulDiscard);
    _setStock(game, [knownStockCard]);
    final expectedIds = _allCards(game).map((card) => card.id).toSet();

    AiService(game: game).playTurn();

    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.currentPlayerIndex, 1);
    expect(game.hasDrawnThisTurn, isTrue);
    expect(game.matchHistory, hasLength(1));
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    expect(game.players[0].melds.single.cards, contains(usefulDiscard));
    expect(game.discardPile, [filler]);
    expect(game.deck.cards.map((card) => card.id), [905]);
    _expectCardConservation(game, expectedIds);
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

  test('unopened AI takes a discard that enables exactly 51 points', () {
    final game = _aiGame();
    final cards = [
      _card(1001, 13, SpanishSuit.bastos),
      _card(1002, 13, SpanishSuit.copas),
      _card(1003, 7, SpanishSuit.bastos),
      _card(1004, 7, SpanishSuit.copas),
      _card(1005, 7, SpanishSuit.oros),
      _card(1006, 2, SpanishSuit.espadas),
      _card(1007, 3, SpanishSuit.espadas),
    ];
    game.currentPlayer.hand.addAll(cards);
    final pickedUp = _card(1008, 13, SpanishSuit.oros);
    game.discardPile.add(pickedUp);
    final stockCard = _card(1009, 8, SpanishSuit.espadas);
    _setStock(game, [stockCard]);

    AiService(game: game).playTurn();

    final ai = game.players[1];
    expect(ai.hasOpened, isTrue);
    expect(ai.melds, hasLength(2));
    expect(ai.openingPoints, 51);
    expect(
      ai.melds.fold<int>(0, (points, meld) => points + RabinoRules.meldPoints(meld)!),
      51,
    );
    expect(game.deck.cards, [stockCard]);
    expect(game.currentPlayerIndex, 0);
    expect(_allCards(game).map((card) => card.id).toSet(),
        cards.map((card) => card.id).toSet()..add(pickedUp.id)..add(stockCard.id));
    expect(_allCards(game).map((card) => card.id).length,
        _allCards(game).map((card) => card.id).toSet().length);
  });

  test('unopened AI takes a discard enabling more than 51 with a Joker', () {
    final game = _aiGame();
    final ai = game.currentPlayer;
    final initialHand = [
      _card(1010, 13, SpanishSuit.bastos),
      _card(1011, 13, SpanishSuit.copas),
      _card(1012, 7, SpanishSuit.oros),
      const CardModel(id: 1014, isJoker: true),
      _card(1013, 8, SpanishSuit.oros),
      _card(1015, 2, SpanishSuit.bastos),
      _card(1016, 4, SpanishSuit.copas),
      _card(1017, 10, SpanishSuit.espadas),
    ];
    ai.hand.addAll(initialHand);
    final pickedUp = _card(1018, 13, SpanishSuit.oros);
    game.discardPile.add(pickedUp);
    final stockCard = _card(1019, 9, SpanishSuit.espadas);
    _setStock(game, [stockCard]);
    final expectedCardIds = {
      ...initialHand.map((card) => card.id),
      pickedUp.id,
      stockCard.id,
    };

    AiService(game: game).playTurn();

    expect(ai.hasOpened, isTrue);
    expect(ai.openingPoints, 54);
    expect(ai.melds.length, greaterThanOrEqualTo(2));
    final jokerMeld = ai.melds.firstWhere(
      (meld) => meld.cards.any((card) => card.id == 1014),
    );
    expect(jokerMeld.jokerAssignments[1014]!.rank, 9);
    expect(jokerMeld.jokerAssignments[1014]!.suit, SpanishSuit.oros);
    expect(RabinoRules.meldPoints(jokerMeld), 24);
    expect(game.currentPlayerIndex, 0);
    expect(game.deck.cards, hasLength(1));
    final allCardIds = _allCards(game).map((card) => card.id).toList();
    expect(allCardIds, hasLength(expectedCardIds.length));
    expect(allCardIds.toSet(), expectedCardIds);
    expect(allCardIds.toSet(), hasLength(allCardIds.length));
  });

  test('AI commits the searched Ace group opening and closes the round', () {
    final game = _aiGame();
    final ai = game.players[1];
    ai.hand.addAll([
      _card(1200, 13, SpanishSuit.bastos),
      _card(1201, 13, SpanishSuit.copas),
      _card(1202, 13, SpanishSuit.oros),
      _card(1203, 1, SpanishSuit.espadas),
      CardModel(id: 1204, isJoker: true, deck: CardDeck.red),
      CardModel(id: 1205, isJoker: true, deck: CardDeck.blue),
    ]);
    final expectedIds = {...ai.hand.map((card) => card.id), 1206};
    final search = MeldSearch.findOpening(ai.hand);
    final stockCard = _card(1206, 8, SpanishSuit.bastos);
    _setStock(game, [stockCard]);

    expect(search.openingPossible, isTrue);
    expect(search.totalPoints, 63);

    AiService(game: game).playTurn();

    expect(ai.hasOpened, isTrue);
    expect(ai.openingPoints, search.totalPoints);
    expect(ai.melds, hasLength(2));
    final committedPoints = ai.melds.fold<int>(
      0,
      (total, meld) => total + RabinoRules.meldPoints(meld)!,
    );
    expect(committedPoints, search.totalPoints);
    final aceGroup = ai.melds.singleWhere(
      (meld) => meld.cards.any((card) => card.id == 1203),
    );
    expect(RabinoRules.groupMeldPoints(aceGroup), 33);
    expect(aceGroup.jokerAssignments.keys.toSet(), {1204, 1205});
    expect(aceGroup.jokerAssignments.values.map((assignment) => assignment.rank),
        everyElement(1));
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.currentPlayerIndex, 1);
    expect(game.hasDrawnThisTurn, isTrue);
    expect(game.matchHistory, hasLength(1));
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    expect(game.discardPile, [stockCard]);
    expect(game.hasDrawnThisTurn, isTrue);

    final cardIds = _allCards(game).map((card) => card.id).toList();
    expect(cardIds, hasLength(expectedIds.length));
    expect(cardIds.toSet(), expectedIds);
    expect(cardIds.toSet(), hasLength(cardIds.length));
  });

  test('AI rotates normally after the same opening with a card left in hand', () {
    final game = _aiGame();
    final ai = game.players[1];
    ai.hand.addAll([
      _card(1220, 13, SpanishSuit.bastos),
      _card(1221, 13, SpanishSuit.copas),
      _card(1222, 13, SpanishSuit.oros),
      _card(1223, 1, SpanishSuit.espadas),
      CardModel(id: 1224, isJoker: true, deck: CardDeck.red),
      CardModel(id: 1225, isJoker: true, deck: CardDeck.blue),
      _card(1226, 2, SpanishSuit.copas),
    ]);
    final stockCard = _card(1227, 8, SpanishSuit.bastos);
    final expectedIds = {...ai.hand.map((card) => card.id), stockCard.id};
    _setStock(game, [stockCard]);

    AiService(game: game).playTurn();

    expect(ai.hasOpened, isTrue);
    expect(ai.openingPoints, 63);
    expect(ai.hand, hasLength(1));
    expect(game.phase, GamePhase.playing);
    expect(game.currentPlayerIndex, 0);
    expect(game.matchHistory, isEmpty);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(game.discardPile, hasLength(1));

    final cardIds = _allCards(game).map((card) => card.id).toList();
    expect(cardIds, hasLength(expectedIds.length));
    expect(cardIds.toSet(), expectedIds);
    expect(cardIds.toSet(), hasLength(cardIds.length));
  });

  test('model rejects a search arrangement with a mismatched point value', () {
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    final ace = _card(1210, 1, SpanishSuit.oros);
    final firstJoker = CardModel(id: 1211, isJoker: true);
    final secondJoker = CardModel(id: 1212, isJoker: true);
    game.currentPlayer.hand.addAll([ace, firstJoker, secondJoker]);
    final beforeIds = game.currentPlayer.hand.map((card) => card.id).toList();

    final result = game.createMeldWithArrangement(
      [0, 1, 2],
      Meld(
        cards: [ace, firstJoker, secondJoker],
        jokerAssignments: {
          firstJoker.id: JokerAssignment(
            jokerId: firstJoker.id,
            rank: 2,
            suit: SpanishSuit.oros,
          ),
          secondJoker.id: JokerAssignment(
            jokerId: secondJoker.id,
            rank: 3,
            suit: SpanishSuit.oros,
          ),
        },
      ),
      selectedPoints: 33,
    );

    expect(result.success, isFalse);
    expect(game.currentPlayer.hand.map((card) => card.id), beforeIds);
    expect(game.currentPlayer.melds, isEmpty);
    expect(game.currentPlayer.openingPoints, 0);
  });

  test('AI uses the legal Ace value when the discard enables 63 points', () {
    final game = _aiGame();
    game.currentPlayer.hand.addAll([
      _card(1120, 13, SpanishSuit.bastos),
      _card(1121, 13, SpanishSuit.copas),
      _card(1122, 13, SpanishSuit.oros),
      _card(1123, 1, SpanishSuit.bastos),
      _card(1124, 1, SpanishSuit.copas),
      _card(1125, 2, SpanishSuit.espadas),
      _card(1126, 3, SpanishSuit.espadas),
    ]);
    game.discardPile.add(_card(1127, 1, SpanishSuit.oros));
    final stockCard = _card(1128, 8, SpanishSuit.bastos);
    _setStock(game, [stockCard]);

    AiService(game: game).playTurn();

    expect(game.players[1].hasOpened, isTrue);
    expect(game.players[1].openingPoints, 63);
    expect(game.players[1].melds, hasLength(2));
    expect(game.deck.cards, [stockCard]);
    expect(game.currentPlayerIndex, 0);
    expect(_allCards(game).map((card) => card.id).toSet(), hasLength(9));
  });

  test('unopened AI rejects an insufficient discard and draws from stock', () {
    final game = _aiGame();
    game.currentPlayer.hand.addAll([
      _card(1020, 2, SpanishSuit.bastos),
      _card(1021, 10, SpanishSuit.copas),
    ]);
    final discard = _card(1022, 4, SpanishSuit.espadas);
    game.discardPile.add(discard);
    final stockCard = _card(1023, 9, SpanishSuit.oros);
    _setStock(game, [stockCard]);

    AiService(game: game).playTurn();

    expect(game.players[1].hasOpened, isFalse);
    expect(game.players[1].openingState, OpeningState.notStarted);
    expect(game.discardPile, contains(discard));
    expect(game.deck.cards, isEmpty);
    expect(game.currentPlayerIndex, 0);
    expect(_allCards(game).map((card) => card.id).toSet(),
        {1020, 1021, 1022, 1023});
    expect(_allCards(game).map((card) => card.id).length, 4);
  });

  test('AI opens after stock draw reaches exactly 51', () {
    final game = _aiGame();
    game.currentPlayer.hand.addAll([
      _card(1030, 13, SpanishSuit.bastos),
      _card(1031, 13, SpanishSuit.copas),
      _card(1032, 7, SpanishSuit.bastos),
      _card(1033, 7, SpanishSuit.copas),
      _card(1034, 7, SpanishSuit.oros),
      _card(1035, 2, SpanishSuit.espadas),
      _card(1036, 3, SpanishSuit.espadas),
    ]);
    _setStock(game, [_card(1037, 13, SpanishSuit.oros)]);

    AiService(game: game).playTurn();

    expect(game.players[1].hasOpened, isTrue);
    expect(game.players[1].openingPoints, 51);
    expect(game.players[1].melds, hasLength(2));
    expect(game.deck.cards, isEmpty);
    expect(game.currentPlayerIndex, 0);
    expect(_allCards(game).map((card) => card.id).toSet(), hasLength(8));
  });

  test('AI checks the starter initial 15-card hand without drawing again', () {
    final game = _aiGame()
      ..firstTurnOfRound = true
      ..startingPlayerIndex = 1
      ..hasDrawnThisTurn = true;
    final ai = game.currentPlayer;
    ai.hand.addAll([
      _card(1040, 13, SpanishSuit.bastos),
      _card(1041, 13, SpanishSuit.copas),
      _card(1042, 13, SpanishSuit.oros),
      _card(1043, 7, SpanishSuit.bastos),
      _card(1044, 7, SpanishSuit.copas),
      _card(1045, 7, SpanishSuit.oros),
      for (var index = 0; index < 9; index++)
        _card(1050 + index, index + 2, SpanishSuit.espadas),
    ]);
    final stockCard = _card(1060, 10, SpanishSuit.bastos);
    _setStock(game, [stockCard]);

    AiService(game: game).playTurn();

    expect(ai.hasOpened, isTrue);
    expect(game.deck.cards, [stockCard]);
    if (game.phase == GamePhase.playing) {
      expect(game.currentPlayerIndex, 0);
    } else {
      expect(game.phase, GamePhase.readyForNextMatch);
      expect(game.currentPlayerIndex, 1);
    }
    expect(_allCards(game).map((card) => card.id).toSet(), hasLength(16));
    expect(_allCards(game).map((card) => card.id).length, 16);
  });

  test('AI below 51 does not open and completes its turn', () {
    final game = _aiGame();
    game.currentPlayer.hand.addAll([
      _card(1070, 2, SpanishSuit.bastos),
      _card(1071, 5, SpanishSuit.copas),
      _card(1072, 9, SpanishSuit.espadas),
    ]);
    _setStock(game, [_card(1073, 12, SpanishSuit.oros)]);

    AiService(game: game).playTurn();

    expect(game.currentPlayerIndex, 0);
    expect(game.players[1].hasOpened, isFalse);
    expect(game.players[1].openingState, OpeningState.notStarted);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(_allCards(game).map((card) => card.id).toSet(), hasLength(4));
  });

  test('already-opened AI takes a discard that creates a legal meld', () {
    final game = _aiGame(opened: true);
    final five = _card(1080, 5, SpanishSuit.oros);
    final six = _card(1081, 6, SpanishSuit.oros);
    final filler = _card(1082, 2, SpanishSuit.bastos);
    game.currentPlayer.hand.addAll([
      five,
      six,
      filler,
    ]);
    final usefulDiscard = _card(1083, 7, SpanishSuit.oros);
    game.discardPile.add(usefulDiscard);
    final stockCard = _card(1084, 11, SpanishSuit.espadas);
    _setStock(game, [stockCard]);
    final expectedIds = {five.id, six.id, filler.id, usefulDiscard.id, stockCard.id};

    AiService(game: game).playTurn();

    expect(game.deck.cards, [stockCard]);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.currentPlayerIndex, 1);
    expect(game.hasDrawnThisTurn, isTrue);
    expect(game.matchHistory, hasLength(1));
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    expect(game.players[1].hasOpened, isTrue);
    expect(game.players[1].melds.single.cards.map((card) => card.id).toSet(),
        {five.id, six.id, usefulDiscard.id});
    expect(game.discardPile, [filler]);
    _expectCardConservation(game, expectedIds);
  });

  test('already-opened AI leaves a useless discard and draws stock', () {
    final game = _aiGame(opened: true);
    game.currentPlayer.hand.addAll([
      _card(1090, 2, SpanishSuit.bastos),
      _card(1091, 10, SpanishSuit.copas),
    ]);
    final uselessDiscard = _card(1092, 7, SpanishSuit.espadas);
    game.discardPile.add(uselessDiscard);
    _setStock(game, [_card(1093, 9, SpanishSuit.oros)]);

    AiService(game: game).playTurn();

    expect(game.deck.cards, isEmpty);
    expect(game.discardPile, contains(uselessDiscard));
    expect(game.currentPlayerIndex, 0);
    expect(_allCards(game).map((card) => card.id).toSet(), hasLength(4));
  });

  test('already-opened AI takes a discard that can extend its table meld', () {
    final game = _aiGame(opened: true);
    game.currentPlayer.hand.addAll([
      _card(1110, 2, SpanishSuit.bastos),
      _card(1111, 10, SpanishSuit.copas),
    ]);
    game.currentPlayer.melds.add(Meld(cards: [
      _card(1112, 5, SpanishSuit.oros),
      _card(1113, 6, SpanishSuit.oros),
      _card(1114, 7, SpanishSuit.oros),
    ]));
    game.discardPile.add(_card(1115, 8, SpanishSuit.oros));
    final stockCard = _card(1116, 12, SpanishSuit.espadas);
    _setStock(game, [stockCard]);

    AiService(game: game).playTurn();

    expect(game.deck.cards, [stockCard]);
    expect(game.currentPlayerIndex, 0);
    expect(game.players[1].melds.single.cards, hasLength(4));
    expect(game.players[1].melds.single.cards.map((card) => card.id), contains(1115));
    expect(_allCards(game).map((card) => card.id).toSet(), hasLength(7));
  });

  test('AI stops immediately when opening melds finish the round', () {
    final game = _aiGame(emptyStock: true)
      ..hasDrawnThisTurn = true;
    game.currentPlayer.hand.addAll([
      _card(1100, 13, SpanishSuit.bastos),
      _card(1101, 13, SpanishSuit.copas),
      _card(1102, 13, SpanishSuit.oros),
      _card(1103, 7, SpanishSuit.bastos),
      _card(1104, 7, SpanishSuit.copas),
      _card(1105, 7, SpanishSuit.oros),
    ]);

    AiService(game: game).playTurn();

    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.matchHistory, hasLength(1));
    expect(game.players[1].hasOpened, isTrue);
    expect(game.players[1].hand, isEmpty);
    expect(game.players[1].melds, hasLength(2));
    expect(game.currentPlayerIndex, 1);
  });

  test('opened AI creates a new meld and wins without discarding', () {
    final game = _aiGame(opened: true, emptyStock: true)..hasDrawnThisTurn = true;
    final meldCards = [
      _card(1300, 5, SpanishSuit.oros),
      _card(1301, 6, SpanishSuit.oros),
      _card(1302, 7, SpanishSuit.oros),
    ];
    game.currentPlayer.hand.addAll(meldCards);
    final expectedIds = meldCards.map((card) => card.id).toSet();

    AiService(game: game).playTurn();

    expect(game.players[1].melds, hasLength(1));
    expect(game.players[1].melds.single.cards.map((card) => card.id).toSet(),
        expectedIds);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.matchHistory, hasLength(1));
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    expect(game.discardPile, isEmpty);
    _expectCardConservation(game, expectedIds);
  });

  test('opened AI takes a useful discard and plays the resulting meld', () {
    final game = _aiGame(opened: true);
    final six = _card(1310, 6, SpanishSuit.espadas);
    final seven = _card(1311, 7, SpanishSuit.espadas);
    final filler = _card(1312, 2, SpanishSuit.copas);
    final usefulDiscard = _card(1313, 8, SpanishSuit.espadas);
    final stockCard = _card(1314, 10, SpanishSuit.bastos);
    game.currentPlayer.hand.addAll([six, seven, filler]);
    game.discardPile.add(usefulDiscard);
    _setStock(game, [stockCard]);
    final expectedIds = {six.id, seven.id, filler.id, usefulDiscard.id, stockCard.id};

    AiService(game: game).playTurn();

    expect(game.players[1].melds, hasLength(1));
    expect(game.players[1].melds.single.cards.map((card) => card.id).toSet(),
        {six.id, seven.id, usefulDiscard.id});
    expect(game.deck.cards, [stockCard]);
    expect(game.discardPile, [filler]);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    _expectCardConservation(game, expectedIds);
  });

  test('opened AI extends its own meld', () {
    final game = _aiGame(opened: true, emptyStock: true)..hasDrawnThisTurn = true;
    final meld = _naturalRun([
      _card(1320, 7, SpanishSuit.oros),
      _card(1321, 6, SpanishSuit.oros),
      _card(1322, 5, SpanishSuit.oros),
    ]);
    final addedCard = _card(1323, 4, SpanishSuit.oros);
    game.currentPlayer.melds.add(meld);
    game.currentPlayer.hand.add(addedCard);
    final expectedIds = {1320, 1321, 1322, 1323};

    AiService(game: game).playTurn();

    expect(game.players[1].melds.single.cards.map((card) => card.id),
        contains(addedCard.id));
    expect(game.players[1].hand, isEmpty);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    _expectCardConservation(game, expectedIds);
  });

  test('opened AI can extend one straight with multiple cards at once', () {
    final game = _aiGame(opened: true, emptyStock: true)..hasDrawnThisTurn = true;
    final meld = _naturalRun([
      _card(1325, 7, SpanishSuit.espadas),
      _card(1326, 6, SpanishSuit.espadas),
      _card(1327, 5, SpanishSuit.espadas),
    ]);
    final additions = [
      _card(1328, 4, SpanishSuit.espadas),
      _card(1329, 3, SpanishSuit.espadas),
    ];
    game.players[0].melds.add(meld);
    game.players[1].hand.addAll(additions);
    final expectedIds = {1325, 1326, 1327, 1328, 1329};

    AiService(game: game).playTurn();

    expect(game.players[0].melds.single.cards, hasLength(5));
    expect(game.players[0].melds.single.cards.map((card) => card.id).toSet(),
        expectedIds);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    _expectCardConservation(game, expectedIds);
  });

  test('opened AI extends a human meld while preserving its owner', () {
    final game = _aiGame(opened: true, emptyStock: true)..hasDrawnThisTurn = true;
    final humanMeld = _naturalRun([
      _card(1330, 7, SpanishSuit.bastos),
      _card(1331, 6, SpanishSuit.bastos),
      _card(1332, 5, SpanishSuit.bastos),
    ]);
    final addedCard = _card(1333, 4, SpanishSuit.bastos);
    game.players[0].melds.add(humanMeld);
    game.players[1].hand.add(addedCard);
    final expectedIds = {1330, 1331, 1332, 1333};

    AiService(game: game).playTurn();

    expect(game.players[0].melds, hasLength(1));
    expect(game.players[0].melds.single.cards.map((card) => card.id),
        contains(addedCard.id));
    expect(game.players[1].melds, isEmpty);
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    _expectCardConservation(game, expectedIds);
  });

  test('opened AI extends another AI player meld', () {
    final players = [Player('You'), Player('AI 1'), Player('AI 2')];
    players[1]
      ..hasOpened = true
      ..openingState = OpeningState.completed;
    players[2]
      ..hasOpened = true
      ..openingState = OpeningState.completed
      ..hand.add(_card(1343, 4, SpanishSuit.copas));
    final deck = Deck()..cards.clear();
    final game = Game(deck: deck, players: players)
      ..currentPlayerIndex = 2
      ..hasDrawnThisTurn = true
      ..firstTurnOfRound = false;
    players[1].melds.add(_naturalRun([
      _card(1340, 7, SpanishSuit.copas),
      _card(1341, 6, SpanishSuit.copas),
      _card(1342, 5, SpanishSuit.copas),
    ]));
    final expectedIds = {1340, 1341, 1342, 1343};

    AiService(game: game).playTurn();

    expect(players[1].melds.single.cards.map((card) => card.id), contains(1343));
    expect(players[2].melds, isEmpty);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.matchHistory.single.closingPlayerIndex, 2);
    _expectCardConservation(game, expectedIds);
  });

  test('opened AI makes a table extension and a new meld in one turn', () {
    final game = _aiGame(opened: true, emptyStock: true)..hasDrawnThisTurn = true;
    final existing = _naturalRun([
      _card(1350, 7, SpanishSuit.oros),
      _card(1351, 6, SpanishSuit.oros),
      _card(1352, 5, SpanishSuit.oros),
    ]);
    final addedCard = _card(1353, 4, SpanishSuit.oros);
    final newMeldCards = [
      _card(1354, 10, SpanishSuit.bastos),
      _card(1355, 10, SpanishSuit.copas),
      _card(1356, 10, SpanishSuit.espadas),
    ];
    game.currentPlayer.melds.add(existing);
    game.currentPlayer.hand.addAll([addedCard, ...newMeldCards]);
    final expectedIds = {1350, 1351, 1352, 1353, 1354, 1355, 1356};

    AiService(game: game).playTurn();

    expect(game.players[1].melds, hasLength(2));
    expect(game.players[1].melds.first.cards.map((card) => card.id),
        contains(addedCard.id));
    expect(game.players[1].melds.last.cards.map((card) => card.id).toSet(),
        newMeldCards.map((card) => card.id).toSet());
    expect(game.phase, GamePhase.readyForNextMatch);
    _expectCardConservation(game, expectedIds);
  });

  test('recovered Joker is reused in a new legal meld', () {
    final game = _aiGame(opened: true, emptyStock: true)..hasDrawnThisTurn = true;
    final sourceJoker = CardModel(id: 1363, isJoker: true);
    final sourceGroup = Meld(
      cards: [
        _card(1360, 10, SpanishSuit.bastos),
        _card(1361, 10, SpanishSuit.copas),
        _card(1362, 10, SpanishSuit.oros),
        sourceJoker,
      ],
      jokerAssignments: {
        sourceJoker.id: const JokerAssignment(
          jokerId: 1363,
          rank: 10,
          suit: SpanishSuit.espadas,
        ),
      },
    );
    final replacement = _card(1364, 10, SpanishSuit.espadas);
    final pair = [
      _card(1365, 9, SpanishSuit.bastos),
      _card(1366, 9, SpanishSuit.copas),
    ];
    game.players[0].melds.add(sourceGroup);
    game.players[1].hand.addAll([replacement, ...pair]);
    final expectedIds = {1360, 1361, 1362, 1363, 1364, 1365, 1366};

    AiService(game: game).playTurn();

    expect(game.players[0].melds.single.cards, isNot(contains(sourceJoker)));
    final reusedJokerMeld = game.players[1].melds.single;
    expect(reusedJokerMeld.cards.map((card) => card.id).toSet(),
        {1363, 1365, 1366});
    expect(reusedJokerMeld.jokerAssignments[1363]!.rank, 9);
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    _expectCardConservation(game, expectedIds);
  });

  test('recovered Joker can extend another existing meld', () {
    final game = _aiGame(opened: true, emptyStock: true)..hasDrawnThisTurn = true;
    final sourceJoker = CardModel(id: 1373, isJoker: true);
    game.players[0].melds.add(Meld(
      cards: [
        _card(1370, 10, SpanishSuit.bastos),
        _card(1371, 10, SpanishSuit.copas),
        _card(1372, 10, SpanishSuit.oros),
        sourceJoker,
      ],
      jokerAssignments: {
        sourceJoker.id: const JokerAssignment(
          jokerId: 1373,
          rank: 10,
          suit: SpanishSuit.espadas,
        ),
      },
    ));
    final targetRun = _naturalRun([
      _card(1374, 5, SpanishSuit.espadas),
      _card(1375, 4, SpanishSuit.espadas),
      _card(1376, 3, SpanishSuit.espadas),
    ]);
    game.players[0].melds.add(targetRun);
    final replacement = _card(1377, 10, SpanishSuit.espadas);
    game.players[1].hand.add(replacement);
    final expectedIds = {1370, 1371, 1372, 1373, 1374, 1375, 1376, 1377};

    AiService(game: game).playTurn();

    expect(game.players[0].melds[0].cards, isNot(contains(sourceJoker)));
    expect(game.players[0].melds[1].cards, contains(sourceJoker));
    expect(game.players[0].melds[1].jokerAssignments[sourceJoker.id]!.rank, 2);
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    _expectCardConservation(game, expectedIds);
  });

  test('recovered Joker with no legal table use is conserved', () {
    final game = _aiGame(opened: true, emptyStock: true)..hasDrawnThisTurn = true;
    final sourceJoker = CardModel(id: 1383, isJoker: true);
    game.players[0].melds.add(Meld(
      cards: [
        _card(1380, 10, SpanishSuit.bastos),
        _card(1381, 10, SpanishSuit.copas),
        _card(1382, 10, SpanishSuit.oros),
        sourceJoker,
      ],
      jokerAssignments: {
        sourceJoker.id: const JokerAssignment(
          jokerId: 1383,
          rank: 10,
          suit: SpanishSuit.espadas,
        ),
      },
    ));
    final replacement = _card(1384, 10, SpanishSuit.espadas);
    game.players[1].hand.add(replacement);
    final expectedIds = {1380, 1381, 1382, 1383, 1384};

    AiService(game: game).playTurn();

    expect(game.players[0].melds.single.cards, isNot(contains(sourceJoker)));
    expect(game.players[0].melds.single.cards, contains(replacement));
    expect(game.discardPile, [sourceJoker]);
    expect(game.phase, GamePhase.readyForNextMatch);
    _expectCardConservation(game, expectedIds);
  });

  test('AI cannot extend another player meld before opening', () {
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    final joker = CardModel(id: 1393, isJoker: true);
    final humanMeld = Meld(
      cards: [
        _card(1390, 10, SpanishSuit.bastos),
        _card(1391, 10, SpanishSuit.copas),
        _card(1392, 10, SpanishSuit.oros),
        joker,
      ],
      jokerAssignments: {
        joker.id: const JokerAssignment(
          jokerId: 1393,
          rank: 10,
          suit: SpanishSuit.espadas,
        ),
      },
    );
    game.players[0].melds.add(humanMeld);
    game.players[1].hand.addAll([
      _card(1394, 10, SpanishSuit.espadas),
      _card(1395, 2, SpanishSuit.copas),
    ]);
    final tableIds = game.players[0].melds.single.cards.map((card) => card.id).toList();
    final jokerAssignments = Map<int, JokerAssignment>.of(humanMeld.jokerAssignments);
    final expectedIds = {1390, 1391, 1392, 1393, 1394, 1395};

    AiService(game: game).playTurn();

    expect(game.players[1].hasOpened, isFalse);
    expect(game.players[0].melds.single.cards.map((card) => card.id), tableIds);
    expect(game.players[0].melds.single.jokerAssignments, jokerAssignments);
    expect(game.phase, GamePhase.playing);
    expect(game.currentPlayerIndex, 0);
    _expectCardConservation(game, expectedIds);
  });

  test('AI stops when no meld placement exists and rotates normally', () {
    final game = _aiGame(opened: true, emptyStock: true)..hasDrawnThisTurn = true;
    final existing = _naturalRun([
      _card(1400, 7, SpanishSuit.espadas),
      _card(1401, 6, SpanishSuit.espadas),
      _card(1402, 5, SpanishSuit.espadas),
    ]);
    game.players[0].melds.add(existing);
    game.players[1].hand.addAll([
      _card(1403, 2, SpanishSuit.copas),
      _card(1404, 10, SpanishSuit.bastos),
    ]);
    final expectedIds = {1400, 1401, 1402, 1403, 1404};

    AiService(game: game).playTurn();

    expect(game.phase, GamePhase.playing);
    expect(game.currentPlayerIndex, 0);
    expect(game.hasDrawnThisTurn, isFalse);
    expect(game.players[1].hand, hasLength(1));
    expect(game.players[0].melds.single.cards.map((card) => card.id),
        [1400, 1401, 1402]);
    _expectCardConservation(game, expectedIds);
  });
}
