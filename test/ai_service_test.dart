import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/rules/meld_search.dart';
import 'package:rabino_frances/rules/natural_pair_matching.dart';
import 'package:rabino_frances/rules/rabino_rules.dart';
import 'package:rabino_frances/services/ai_service.dart';

CardModel _card(
  int id,
  int rank,
  SpanishSuit suit, {
  CardDeck deck = CardDeck.red,
}) => CardModel(id: id, rank: rank, suit: suit, deck: deck);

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

Game _openedAiWithHand(List<CardModel> cards) {
  final game = _aiGame(opened: true, emptyStock: true)..hasDrawnThisTurn = true;
  game.currentPlayer.hand.addAll(cards);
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

  test('AI discards a repeated natural before a higher unpaired card', () {
    final repeatedRed = _card(
      1500, 7, SpanishSuit.oros, deck: CardDeck.red,
    );
    final repeatedBlue = _card(
      1501, 7, SpanishSuit.oros, deck: CardDeck.blue,
    );
    final king = _card(1502, 13, SpanishSuit.copas);
    final low = _card(1503, 2, SpanishSuit.espadas);
    final game = _openedAiWithHand([repeatedRed, repeatedBlue, king, low]);
    final expectedIds = {1500, 1501, 1502, 1503};

    AiService(game: game).playTurn();

    expect(game.discardPile, [repeatedRed]);
    _expectCardConservation(game, expectedIds);
  });

  test('same rank in different suits is not a repeated-card priority', () {
    final oros = _card(1510, 7, SpanishSuit.oros);
    final copas = _card(1511, 7, SpanishSuit.copas);
    final king = _card(1512, 13, SpanishSuit.espadas);
    final low = _card(1513, 2, SpanishSuit.bastos);
    final game = _openedAiWithHand([oros, copas, king, low]);
    final expectedIds = {1510, 1511, 1512, 1513};

    AiService(game: game).playTurn();

    expect(game.discardPile, [king]);
    _expectCardConservation(game, expectedIds);
  });

  test('Jokers are not repeated natural cards and tie-break by physical ID', () {
    final firstJoker = CardModel(id: 1520, isJoker: true, deck: CardDeck.red);
    final secondJoker = CardModel(id: 1521, isJoker: true, deck: CardDeck.blue);
    final game = _openedAiWithHand([secondJoker, firstJoker]);
    final expectedIds = {1520, 1521};

    AiService(game: game).playTurn();

    expect(game.discardPile, [firstJoker]);
    expect(game.currentPlayerIndex, 0);
    expect(game.players[1].hand, [secondJoker]);
    _expectCardConservation(game, expectedIds);
  });

  test('highest-value repeated natural is discarded first', () {
    final repeatedSevenRed = _card(
      1530, 7, SpanishSuit.oros, deck: CardDeck.red,
    );
    final repeatedSevenBlue = _card(
      1531, 7, SpanishSuit.oros, deck: CardDeck.blue,
    );
    final repeatedAceRed = _card(
      1532, 1, SpanishSuit.copas, deck: CardDeck.red,
    );
    final repeatedAceBlue = _card(
      1533, 1, SpanishSuit.copas, deck: CardDeck.blue,
    );
    final low = _card(1534, 2, SpanishSuit.espadas);
    final game = _openedAiWithHand([
      repeatedSevenRed,
      repeatedSevenBlue,
      repeatedAceRed,
      repeatedAceBlue,
      low,
    ]);
    final expectedIds = {1530, 1531, 1532, 1533, 1534};

    AiService(game: game).playTurn();

    expect(game.discardPile, [repeatedAceRed]);
    _expectCardConservation(game, expectedIds);
  });

  test('equal-value repeated cards use a stable rank tie-break', () {
    final kingRed = _card(1540, 13, SpanishSuit.oros, deck: CardDeck.red);
    final kingBlue = _card(1541, 13, SpanishSuit.oros, deck: CardDeck.blue);
    final queenRed = _card(1542, 12, SpanishSuit.copas, deck: CardDeck.red);
    final queenBlue = _card(1543, 12, SpanishSuit.copas, deck: CardDeck.blue);
    final low = _card(1544, 2, SpanishSuit.espadas);
    final game = _openedAiWithHand([
      queenRed,
      queenBlue,
      kingRed,
      kingBlue,
      low,
    ]);
    final expectedIds = {1540, 1541, 1542, 1543, 1544};

    AiService(game: game).playTurn();

    expect(game.discardPile, [kingRed]);
    _expectCardConservation(game, expectedIds);
  });

  test('a repeated card played into a meld no longer counts as a duplicate', () {
    final sevenRed = _card(1550, 7, SpanishSuit.oros, deck: CardDeck.red);
    final sevenBlue = _card(1551, 7, SpanishSuit.oros, deck: CardDeck.blue);
    final sevenCopas = _card(1552, 7, SpanishSuit.copas);
    final sevenBastos = _card(1553, 7, SpanishSuit.bastos);
    final king = _card(1554, 13, SpanishSuit.espadas);
    final low = _card(1555, 2, SpanishSuit.espadas);
    final game = _openedAiWithHand([
      sevenRed,
      sevenBlue,
      sevenCopas,
      sevenBastos,
      king,
      low,
    ]);
    final expectedIds = {1550, 1551, 1552, 1553, 1554, 1555};

    AiService(game: game).playTurn();

    expect(game.currentPlayerIndex, 0);
    expect(game.players[1].melds, hasLength(1));
    expect(game.players[1].melds.single.cards.map((card) => card.rank),
        everyElement(7));
    expect(game.players[1].hand.map((card) => card.id), contains(sevenBlue.id));
    expect(game.players[1].hand.where((card) => card.id == sevenRed.id), isEmpty);
    expect(game.discardPile, [king]);
    _expectCardConservation(game, expectedIds);
  });

  test('AI plays a legal table extension before selecting a discard', () {
    final game = _openedAiWithHand([
      _card(1563, 8, SpanishSuit.oros),
      _card(1564, 2, SpanishSuit.bastos),
      _card(1565, 13, SpanishSuit.copas),
    ]);
    game.players[0].melds.add(Meld(cards: [
      _card(1560, 5, SpanishSuit.oros),
      _card(1561, 6, SpanishSuit.oros),
      _card(1562, 7, SpanishSuit.oros),
    ]));
    final expectedIds = {1560, 1561, 1562, 1563, 1564, 1565};

    AiService(game: game).playTurn();

    expect(game.players[0].melds.single.cards.map((card) => card.id).toSet(),
        {1560, 1561, 1562, 1563});
    expect(game.currentPlayerIndex, 0);
    expect(game.discardPile.single.id, 1565);
    expect(game.players[1].hand.map((card) => card.id), [1564]);
    _expectCardConservation(game, expectedIds);
  });

  test('without duplicates, discard the highest unpaired natural', () {
    final game = _openedAiWithHand([
      _card(1570, 5, SpanishSuit.oros),
      _card(1571, 6, SpanishSuit.oros),
      _card(1572, 13, SpanishSuit.espadas),
      _card(1573, 2, SpanishSuit.bastos),
    ]);
    final expectedIds = {1570, 1571, 1572, 1573};

    AiService(game: game).playTurn();

    expect(game.discardPile.single.id, 1572);
    _expectCardConservation(game, expectedIds);
  });

  test('opened AI breaks the highest-value pair and discards its higher card', () {
    final two = _card(1580, 2, SpanishSuit.oros);
    final three = _card(1581, 3, SpanishSuit.oros);
    final sevenBastos = _card(1582, 7, SpanishSuit.bastos);
    final sevenCopas = _card(1583, 7, SpanishSuit.copas);
    final game = _openedAiWithHand([two, three, sevenBastos, sevenCopas]);
    final expectedIds = {1580, 1581, 1582, 1583};

    AiService(game: game).playTurn();

    expect(game.discardPile, [sevenBastos]);
    expect(game.players[1].hand.map((card) => card.id).toSet(),
        {1580, 1581, 1583});
    _expectCardConservation(game, expectedIds);
  });

  test('unopened AI breaks its lowest-value pair and discards the higher card', () {
    final threeCopas = _card(1660, 3, SpanishSuit.copas);
    final fourCopas = _card(1661, 4, SpanishSuit.copas);
    final nineEspadas = _card(1662, 9, SpanishSuit.espadas);
    final jackEspadas = _card(1663, 11, SpanishSuit.espadas);
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    game.players[1].hand.addAll([
      threeCopas,
      fourCopas,
      nineEspadas,
      jackEspadas,
    ]);
    final expectedIds = {1660, 1661, 1662, 1663};

    AiService(game: game).playTurn();

    expect(game.discardPile, [fourCopas]);
    expect(game.players[1].hand.map((card) => card.id).toSet(),
        {threeCopas.id, nineEspadas.id, jackEspadas.id});
    _expectCardConservation(game, expectedIds);
  });

  test('unopened pair priority is stable across alternative maximum matchings', () {
    final threeCopas = _card(1740, 3, SpanishSuit.copas);
    final threeOros = _card(1741, 3, SpanishSuit.oros);
    final fourCopas = _card(1742, 4, SpanishSuit.copas);
    final fourOros = _card(1743, 4, SpanishSuit.oros);
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    game.players[1].hand.addAll([
      threeCopas,
      threeOros,
      fourCopas,
      fourOros,
    ]);
    final expectedIds = {1740, 1741, 1742, 1743};

    AiService(game: game).playTurn();

    expect(game.discardPile, [threeCopas]);
    expect(game.players[1].hand.map((card) => card.id).toSet(),
        {threeOros.id, fourCopas.id, fourOros.id});
    _expectCardConservation(game, expectedIds);
  });

  test('opened pair priority is stable across alternative maximum matchings', () {
    final threeCopas = _card(1750, 3, SpanishSuit.copas);
    final threeOros = _card(1751, 3, SpanishSuit.oros);
    final fourCopas = _card(1752, 4, SpanishSuit.copas);
    final fourOros = _card(1753, 4, SpanishSuit.oros);
    final game = _openedAiWithHand([
      threeCopas,
      threeOros,
      fourCopas,
      fourOros,
    ]);
    final expectedIds = {1750, 1751, 1752, 1753};

    AiService(game: game).playTurn();

    expect(game.discardPile, [fourCopas]);
    expect(game.players[1].hand.map((card) => card.id).toSet(),
        {threeCopas.id, threeOros.id, fourOros.id});
    _expectCardConservation(game, expectedIds);
  });

  test('an unopened AI breaks its complete 3-card meld from the low end', () {
    final threeCopas = _card(1670, 3, SpanishSuit.copas);
    final fourCopas = _card(1671, 4, SpanishSuit.copas);
    final fiveCopas = _card(1672, 5, SpanishSuit.copas);
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    game.players[1].hand.addAll([threeCopas, fourCopas, fiveCopas]);
    final expectedIds = {1670, 1671, 1672};

    AiService(game: game).playTurn();

    expect(game.discardPile, [threeCopas]);
    expect(game.players[1].hand.map((card) => card.id).toSet(),
        {fourCopas.id, fiveCopas.id});
    _expectCardConservation(game, expectedIds);
  });

  test('unopened AI preserves a complete 3-4-5-6 meld when another natural exists', () {
    final threeCopas = _card(1710, 3, SpanishSuit.copas);
    final fourCopas = _card(1711, 4, SpanishSuit.copas);
    final fiveCopas = _card(1712, 5, SpanishSuit.copas);
    final sixCopas = _card(1713, 6, SpanishSuit.copas);
    final queenEspadas = _card(1714, 12, SpanishSuit.espadas);
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    game.players[1].hand.addAll([
      threeCopas,
      fourCopas,
      fiveCopas,
      sixCopas,
      queenEspadas,
    ]);
    final expectedIds = {1710, 1711, 1712, 1713, 1714};

    AiService(game: game).playTurn();

    expect(game.discardPile, [queenEspadas]);
    expect(game.players[1].hand.map((card) => card.id).toSet(),
        {threeCopas.id, fourCopas.id, fiveCopas.id, sixCopas.id});
    _expectCardConservation(game, expectedIds);
  });

  test('unopened AI breaks a complete run only when no outside natural remains', () {
    final threeCopas = _card(1720, 3, SpanishSuit.copas);
    final fourCopas = _card(1721, 4, SpanishSuit.copas);
    final fiveCopas = _card(1722, 5, SpanishSuit.copas);
    final sixCopas = _card(1723, 6, SpanishSuit.copas);
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    game.players[1].hand.addAll([
      threeCopas,
      fourCopas,
      fiveCopas,
      sixCopas,
    ]);
    final expectedIds = {1720, 1721, 1722, 1723};

    AiService(game: game).playTurn();

    expect(game.discardPile, [threeCopas]);
    expect(game.players[1].hand.map((card) => card.id).toSet(),
        {fourCopas.id, fiveCopas.id, sixCopas.id});
    expect(game.phase, GamePhase.playing);
    _expectCardConservation(game, expectedIds);
  });

  test('unopened AI preserves a longer meld instead of breaking a 3-card meld', () {
    final threeCopas = _card(1760, 3, SpanishSuit.copas);
    final fourCopas = _card(1761, 4, SpanishSuit.copas);
    final fiveCopas = _card(1762, 5, SpanishSuit.copas);
    final eightOros = _card(1763, 8, SpanishSuit.oros);
    final nineOros = _card(1764, 9, SpanishSuit.oros);
    final tenOros = _card(1765, 10, SpanishSuit.oros);
    final jackOros = _card(1766, 11, SpanishSuit.oros);
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    game.players[1].hand.addAll([
      threeCopas,
      fourCopas,
      fiveCopas,
      eightOros,
      nineOros,
      tenOros,
      jackOros,
    ]);
    final expectedIds = {1760, 1761, 1762, 1763, 1764, 1765, 1766};

    AiService(game: game).playTurn();

    expect(game.discardPile, [eightOros]);
    final remainingHand = game.players[1].hand;
    expect(remainingHand.map((card) => card.id).toSet(),
        {threeCopas.id, fourCopas.id, fiveCopas.id,
         nineOros.id, tenOros.id, jackOros.id});
    expect(RabinoRules.resolveMeld(Meld(
      cards: [threeCopas, fourCopas, fiveCopas],
    )).isValid, isTrue);
    expect(RabinoRules.resolveMeld(Meld(
      cards: [nineOros, tenOros, jackOros],
    )).isValid, isTrue);
    _expectCardConservation(game, expectedIds);
  });

  test('forced quartet break leaves the remaining three-card group legal', () {
    final bastos = _card(1770, 7, SpanishSuit.bastos);
    final copas = _card(1771, 7, SpanishSuit.copas);
    final espadas = _card(1772, 7, SpanishSuit.espadas);
    final oros = _card(1773, 7, SpanishSuit.oros);
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    game.players[1].hand.addAll([oros, espadas, copas, bastos]);
    final expectedIds = {1770, 1771, 1772, 1773};

    AiService(game: game).playTurn();

    expect(game.discardPile, [bastos]);
    expect(RabinoRules.resolveMeld(Meld(
      cards: game.players[1].hand,
    )).isValid, isTrue);
    _expectCardConservation(game, expectedIds);
  });

  test('an unopened AI keeps a full run separate from a Jack pair', () {
    final kingOros = _card(1730, 13, SpanishSuit.oros);
    final queenOros = _card(1731, 12, SpanishSuit.oros);
    final jackOros = _card(1732, 11, SpanishSuit.oros);
    final jackBastos = _card(1733, 11, SpanishSuit.bastos);
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    game.players[1].hand.addAll([
      kingOros,
      queenOros,
      jackOros,
      jackBastos,
    ]);
    final expectedIds = {1730, 1731, 1732, 1733};

    AiService(game: game).playTurn();

    expect(game.discardPile, [jackBastos]);
    expect(game.players[1].hand, [kingOros, queenOros, jackOros]);
    _expectCardConservation(game, expectedIds);
  });

  test('maximum pair matching handles 40 dense natural cards deterministically', () {
    final cards = [
      for (var rank = 1; rank <= 10; rank++)
        for (final suit in SpanishSuit.values)
          CardModel(
            id: 1700 + (rank * SpanishSuit.values.length) + suit.index,
            rank: rank,
            suit: suit,
          ),
    ];
    final first = NaturalPairMatcher.findMaximum(cards);
    final second = NaturalPairMatcher.findMaximum(cards.reversed);
    final firstIds = [
      ...first.pairs.expand((pair) => [pair.first.id, pair.second.id]),
      ...first.unmatchedCards.map((card) => card.id),
    ];
    final secondSignature = second.pairs
        .map((pair) => [pair.first.id, pair.second.id]..sort())
        .map((ids) => ids.join(':'))
        .toList()
      ..sort();
    final firstSignature = first.pairs
        .map((pair) => [pair.first.id, pair.second.id]..sort())
        .map((ids) => ids.join(':'))
        .toList()
      ..sort();
    final expectedIds = cards.map((card) => card.id).toSet();

    expect(first.pairs, hasLength(20));
    expect(first.unmatchedCards, isEmpty);
    expect(firstIds, hasLength(cards.length));
    expect(firstIds.toSet(), expectedIds);
    expect(firstSignature, secondSignature);
  });

  test('opened AI breaks the highest face-card pair with rank tie-break', () {
    final jackOros = _card(1680, 11, SpanishSuit.oros);
    final queenOros = _card(1681, 12, SpanishSuit.oros);
    final jackCopas = _card(1682, 11, SpanishSuit.copas);
    final kingCopas = _card(1683, 13, SpanishSuit.copas);
    final game = _openedAiWithHand([
      jackOros,
      queenOros,
      jackCopas,
      kingCopas,
    ]);
    final expectedIds = {1680, 1681, 1682, 1683};

    AiService(game: game).playTurn();

    expect(game.discardPile, [kingCopas]);
    expect(game.players[1].hand.map((card) => card.id).toSet(),
        {jackOros.id, queenOros.id, jackCopas.id});
    _expectCardConservation(game, expectedIds);
  });

  test('cards placed in a legal meld cannot form a second overlapping pair', () {
    final kingOros = _card(1690, 13, SpanishSuit.oros);
    final queenOros = _card(1691, 12, SpanishSuit.oros);
    final jackOros = _card(1692, 11, SpanishSuit.oros);
    final jackBastos = _card(1693, 11, SpanishSuit.bastos);
    final game = _openedAiWithHand([
      kingOros,
      queenOros,
      jackOros,
      jackBastos,
    ]);
    final expectedIds = {1690, 1691, 1692, 1693};

    AiService(game: game).playTurn();

    expect(game.players[1].melds, hasLength(1));
    expect(game.players[1].melds.single.cards.map((card) => card.id).toSet(),
        {kingOros.id, queenOros.id, jackOros.id});
    expect(game.discardPile, [jackBastos]);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.matchHistory, hasLength(1));
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    _expectCardConservation(game, expectedIds);
  });

  test('useful natural pair detection includes Ace boundaries and gaps', () {
    expect(
      MeldSearch.naturalCardsFormUsefulPair(
        _card(1590, 1, SpanishSuit.oros),
        _card(1591, 2, SpanishSuit.oros),
      ),
      isTrue,
    );
    expect(
      MeldSearch.naturalCardsFormUsefulPair(
        _card(1592, 13, SpanishSuit.espadas),
        _card(1593, 1, SpanishSuit.espadas),
      ),
      isTrue,
    );
    expect(
      MeldSearch.naturalCardsFormUsefulPair(
        _card(1594, 5, SpanishSuit.copas),
        _card(1595, 7, SpanishSuit.copas),
      ),
      isTrue,
    );
    expect(
      MeldSearch.naturalCardsFormUsefulPair(
        _card(1596, 7, SpanishSuit.oros),
        _card(1597, 7, SpanishSuit.copas),
      ),
      isTrue,
    );
    expect(
      MeldSearch.naturalCardsFormUsefulPair(
        _card(1598, 7, SpanishSuit.oros),
        _card(1599, 7, SpanishSuit.oros, deck: CardDeck.blue),
      ),
      isFalse,
    );
  });

  test('a recovered Joker is protected while a natural discard remains', () {
    final game = _openedAiWithHand([
      _card(1604, 10, SpanishSuit.espadas),
      _card(1605, 13, SpanishSuit.copas),
    ]);
    final recoveredJoker = CardModel(id: 1603, isJoker: true);
    game.players[0].melds.add(Meld(
      cards: [
        _card(1600, 10, SpanishSuit.bastos),
        _card(1601, 10, SpanishSuit.copas),
        _card(1602, 10, SpanishSuit.oros),
        recoveredJoker,
      ],
      jokerAssignments: {
        recoveredJoker.id: const JokerAssignment(
          jokerId: 1603,
          rank: 10,
          suit: SpanishSuit.espadas,
        ),
      },
    ));
    final expectedIds = {1600, 1601, 1602, 1603, 1604, 1605};

    AiService(game: game).playTurn();

    expect(game.players[0].melds.single.cards, isNot(contains(recoveredJoker)));
    expect(game.players[1].hand, [recoveredJoker]);
    expect(game.discardPile.single.id, 1605);
    _expectCardConservation(game, expectedIds);
  });

  test('unopened AI avoids discarding a card that extends an opponent meld', () {
    final sevenOros = _card(1610, 7, SpanishSuit.oros);
    final threeCopas = _card(1611, 3, SpanishSuit.copas);
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    game.players[1].hand.addAll([sevenOros, threeCopas]);
    game.players[0]
      ..hasOpened = true
      ..openingState = OpeningState.completed
      ..melds.add(Meld(cards: [
        _card(1612, 8, SpanishSuit.oros),
        _card(1613, 9, SpanishSuit.oros),
        _card(1614, 10, SpanishSuit.oros),
      ]));
    final expectedIds = {1610, 1611, 1612, 1613, 1614};

    AiService(game: game).playTurn();

    expect(game.discardPile, [threeCopas]);
    expect(game.players[0].melds.single.cards.map((card) => card.id),
        [1612, 1613, 1614]);
    _expectCardConservation(game, expectedIds);
  });

  test('unopened AI uses a deterministic fallback when every natural helps', () {
    final sevenOros = _card(1615, 7, SpanishSuit.oros);
    final jackOros = _card(1616, 11, SpanishSuit.oros);
    final game = _aiGame(emptyStock: true)..hasDrawnThisTurn = true;
    game.players[1].hand.addAll([sevenOros, jackOros]);
    game.players[0]
      ..hasOpened = true
      ..openingState = OpeningState.completed
      ..melds.add(Meld(cards: [
        _card(1617, 8, SpanishSuit.oros),
        _card(1618, 9, SpanishSuit.oros),
        _card(1619, 10, SpanishSuit.oros),
      ]));
    final expectedIds = {1615, 1616, 1617, 1618, 1619};

    AiService(game: game).playTurn();

    expect(game.discardPile, [jackOros]);
    _expectCardConservation(game, expectedIds);
  });

  test('opened AI extends an opponent run before discarding', () {
    final sevenOros = _card(1620, 7, SpanishSuit.oros);
    final threeCopas = _card(1621, 3, SpanishSuit.copas);
    final game = _openedAiWithHand([sevenOros, threeCopas]);
    game.players[0].melds.add(Meld(cards: [
      _card(1622, 8, SpanishSuit.oros),
      _card(1623, 9, SpanishSuit.oros),
      _card(1624, 10, SpanishSuit.oros),
    ]));
    final expectedIds = {1620, 1621, 1622, 1623, 1624};

    AiService(game: game).playTurn();

    expect(game.players[0].melds.single.cards.map((card) => card.id).toSet(),
        {1620, 1622, 1623, 1624});
    expect(game.discardPile, [threeCopas]);
    _expectCardConservation(game, expectedIds);
  });

  test('table meld cards do not make a remaining hand card paired', () {
    final twoOrosInHand = _card(1633, 2, SpanishSuit.oros);
    final fiveBastos = _card(1634, 5, SpanishSuit.bastos);
    final sixBastos = _card(1635, 6, SpanishSuit.bastos);
    final game = _openedAiWithHand([
      twoOrosInHand,
      fiveBastos,
      sixBastos,
    ]);
    game.players[0].melds.add(Meld(cards: [
      _card(1630, 1, SpanishSuit.copas),
      _card(1631, 2, SpanishSuit.copas),
      _card(1632, 3, SpanishSuit.copas),
    ]));
    final expectedIds = {1630, 1631, 1632, 1633, 1634, 1635};

    AiService(game: game).playTurn();

    expect(game.discardPile.single.id, twoOrosInHand.id);
    expect(game.players[1].hand.map((card) => card.id),
        containsAll([fiveBastos.id, sixBastos.id]));
    _expectCardConservation(game, expectedIds);
  });

  test('discard pickup requires the physical discard in the selected opening plan', () {
    final jackCopas = _card(1640, 11, SpanishSuit.copas);
    final stockCard = _card(1641, 2, SpanishSuit.espadas);
    final game = _aiGame();
    game.discardPile.add(jackCopas);
    _setStock(game, [stockCard]);
    game.players[1].hand.addAll([
      _card(1642, 10, SpanishSuit.copas),
      _card(1643, 10, SpanishSuit.bastos),
      _card(1644, 10, SpanishSuit.oros),
      _card(1645, 12, SpanishSuit.copas),
      _card(1646, 12, SpanishSuit.bastos),
      _card(1647, 12, SpanishSuit.oros),
    ]);
    final expectedIds = {1640, 1641, 1642, 1643, 1644, 1645, 1646, 1647};

    expect(game.canDrawFromDiscard(), isTrue);
    AiService(game: game).playTurn();

    expect(game.players[1].hasOpened, isTrue);
    expect(game.players[1].melds, hasLength(2));
    expect(game.players[1].melds.expand((meld) => meld.cards),
        isNot(contains(jackCopas)));
    expect(game.players[1].hand, isEmpty);
    expect(game.deck.cards, isEmpty);
    expect(game.discardPile, [jackCopas, stockCard]);
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.matchHistory, hasLength(1));
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    _expectCardConservation(game, expectedIds);
  });

  test('opened AI rejects a discard whose only meld overlaps its selected plan', () {
    final jackCopas = _card(1650, 11, SpanishSuit.copas);
    final stockCard = _card(1651, 2, SpanishSuit.espadas);
    final game = _aiGame(opened: true);
    game.discardPile.add(jackCopas);
    _setStock(game, [stockCard]);
    game.players[1].hand.addAll([
      _card(1652, 10, SpanishSuit.copas),
      _card(1653, 10, SpanishSuit.bastos),
      _card(1654, 10, SpanishSuit.oros),
      _card(1655, 12, SpanishSuit.copas),
      _card(1656, 12, SpanishSuit.bastos),
      _card(1657, 12, SpanishSuit.oros),
    ]);
    final expectedIds = {1650, 1651, 1652, 1653, 1654, 1655, 1656, 1657};

    expect(game.canDrawFromDiscard(), isTrue);
    AiService(game: game).playTurn();

    expect(game.players[1].melds, hasLength(2));
    expect(game.players[1].melds.expand((meld) => meld.cards),
        isNot(contains(jackCopas)));
    expect(game.players[1].hand, isEmpty);
    expect(game.deck.cards, isEmpty);
    expect(game.discardPile.first, jackCopas);
    expect(game.discardPile, contains(stockCard));
    expect(game.phase, GamePhase.readyForNextMatch);
    expect(game.matchHistory, hasLength(1));
    expect(game.matchHistory.single.closingPlayerIndex, 1);
    _expectCardConservation(game, expectedIds);
  });
}
