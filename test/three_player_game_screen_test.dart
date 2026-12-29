import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/game_state.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/screens/game_screen.dart';
import 'package:rabino_frances/services/game_factory.dart';
import 'package:rabino_frances/services/game_service.dart';
import 'package:rabino_frances/services/game_persistence.dart';
import 'package:rabino_frances/presentation/player_seat.dart';
import 'package:rabino_frances/presentation/multiplayer_board_geometry.dart';
import 'package:rabino_frances/widgets/card_back_widget.dart';
import 'package:rabino_frances/widgets/board_presentation_geometry.dart';
import 'package:rabino_frances/widgets/card_geometry.dart';
import 'package:rabino_frances/widgets/card_widget.dart';
import 'package:rabino_frances/widgets/compact_ai_status.dart';
import 'package:rabino_frances/widgets/meld_orientation.dart';
import 'package:rabino_frances/widgets/meld_area_widget.dart';
import 'package:rabino_frances/widgets/meld_widget.dart';
import 'package:rabino_frances/widgets/player_hand_widget.dart';

CardModel _card(int id, int rank) => CardModel(
      id: id,
      rank: rank,
      suit: SpanishSuit.bastos,
    );

List<CardModel> _visualSortFixture(int idOffset) {
  CardModel natural(int id, int rank, SpanishSuit suit, CardDeck deck) =>
      CardModel(id: idOffset + id, rank: rank, suit: suit, deck: deck);
  CardModel joker(int id, CardDeck deck) =>
      CardModel(id: idOffset + id, isJoker: true, deck: deck);

  return [
    natural(15, 1, SpanishSuit.oros, CardDeck.red),
    natural(2, 13, SpanishSuit.copas, CardDeck.red),
    natural(11, 5, SpanishSuit.espadas, CardDeck.blue),
    joker(1, CardDeck.blue),
    natural(6, 10, SpanishSuit.bastos, CardDeck.red),
    natural(3, 13, SpanishSuit.bastos, CardDeck.blue),
    natural(9, 7, SpanishSuit.oros, CardDeck.red),
    natural(4, 12, SpanishSuit.espadas, CardDeck.blue),
    natural(14, 2, SpanishSuit.copas, CardDeck.red),
    joker(0, CardDeck.red),
    natural(8, 8, SpanishSuit.copas, CardDeck.blue),
    natural(5, 11, SpanishSuit.oros, CardDeck.red),
    natural(13, 3, SpanishSuit.bastos, CardDeck.blue),
    natural(7, 9, SpanishSuit.espadas, CardDeck.red),
    natural(10, 6, SpanishSuit.copas, CardDeck.blue),
    natural(12, 4, SpanishSuit.oros, CardDeck.red),
  ];
}

List<int> _expectedOpponentVisualIds(List<CardModel> hand) {
  int rankOrder(CardModel card) {
    if (card.isJoker) return 14;
    if (card.rank == 1) return 0;
    return card.rank ?? 0;
  }

  final sorted = List<CardModel>.of(hand)
    ..sort((first, second) {
      var result = rankOrder(second).compareTo(rankOrder(first));
      if (result != 0) return result;
      result = (first.suit?.index ?? -1).compareTo(second.suit?.index ?? -1);
      if (result != 0) return result;
      result = first.deck.index.compareTo(second.deck.index);
      if (result != 0) return result;
      return first.id.compareTo(second.id);
    });
  return sorted.map((card) => card.id).toList();
}

Game _threePlayerGame({int humanCardCount = 1, bool includeMelds = true}) {
  final players = [Player('Javier'), Player('Esperanza'), Player('Evaristo')];
  for (var index = 0; index < humanCardCount; index++) {
    players[0].hand.add(_card(10 + index, index % 13 + 1));
  }
  players[1].hand.addAll([_card(20, 1), _card(21, 2), _card(22, 3)]);
  players[2].hand.addAll([_card(30, 1), _card(31, 2), _card(32, 3)]);
  if (includeMelds) {
    players[0].melds.add(Meld(cards: [_card(100, 1), _card(101, 2), _card(102, 3)]));
    players[1].melds.add(Meld(cards: [_card(200, 4), _card(201, 5), _card(202, 6)]));
    players[2].melds.add(Meld(cards: [_card(300, 7), _card(301, 8), _card(302, 9)]));
  }
  return Game(deck: Deck(), players: players);
}

Game _fourPlayerGame({bool includeHumanMeld = true, bool includeMelds = true}) {
  final players = [
    Player('Javier'),
    Player('Esperanza'),
    Player('Evaristo'),
    Player('Carmen'),
  ];
  players[0].hand.add(_card(10, 1));
  for (var playerIndex = 1; playerIndex < players.length; playerIndex++) {
    players[playerIndex].hand.addAll([
      _card(playerIndex * 10, 1),
      _card(playerIndex * 10 + 1, 2),
      _card(playerIndex * 10 + 2, 3),
    ]);
    if (includeMelds) {
      players[playerIndex].melds.add(
        Meld(cards: [
          _card(playerIndex * 100, 4),
          _card(playerIndex * 100 + 1, 5),
          _card(playerIndex * 100 + 2, 6),
        ]),
      );
    }
  }
  if (includeMelds && includeHumanMeld) {
    players[0].melds.add(
      Meld(cards: [_card(1000, 7), _card(1001, 8), _card(1002, 9)]),
    );
  }
  return Game(deck: Deck(), players: players);
}

Future<void> _pumpThreePlayerBoard(
  WidgetTester tester, {
  Size size = const Size(360, 640),
  MeldOrientation orientation = MeldOrientation.vertical,
  int humanCardCount = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: GameScreen(
        game: _threePlayerGame(humanCardCount: humanCardCount),
        initialMeldOrientation: orientation,
      ),
    ),
  );
  await tester.pump();
}

Future<void> _pumpFourPlayerBoard(
  WidgetTester tester, {
  Size size = const Size(360, 640),
  MeldOrientation orientation = MeldOrientation.vertical,
  bool includeHumanMeld = true,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: GameScreen(
        game: _fourPlayerGame(includeHumanMeld: includeHumanMeld),
        initialMeldOrientation: orientation,
      ),
    ),
  );
  await tester.pump();
}

Future<void> _expectCrossPlayerMeldTap(
  WidgetTester tester, {
  required int playerCount,
}) async {
  late final Game game;
  if (playerCount == 2) {
    game = Game(deck: Deck(), players: [Player('Javier'), Player('AI')]);
    game.players[1].melds.add(Meld(cards: [
      _card(911, 4), _card(912, 5), _card(913, 6),
    ]));
  } else if (playerCount == 3) {
    game = _threePlayerGame();
    game.deck.cards.clear();
  } else {
    game = _fourPlayerGame();
    game.deck.cards.clear();
  }
  final ownerIndex = playerCount == 2 ? 1 : playerCount == 3 ? 1 : 3;
  final areaKey = ValueKey(
    playerCount == 2
        ? 'opponent-meld-area'
        : playerCount == 3
            ? 'right-meld-area'
            : 'left-meld-area',
  );
  final human = game.players[0];
  human.hand
    ..clear()
    ..addAll([_card(5000 + playerCount, 7), _card(6000 + playerCount, 11)]);
  human.hasOpened = true;
  game.hasDrawnThisTurn = true;

  void expectUniquePhysicalCardIds(String state) {
    final ids = [
      ...game.deck.cards,
      ...game.discardPile,
      ...game.players.expand((player) => player.hand),
      ...game.players.expand((player) => player.melds).expand((meld) => meld.cards),
    ].map((card) => card.id).toList();
    expect(
      ids.toSet().length,
      ids.length,
      reason: '$playerCount-player fixture has duplicate physical IDs $state',
    );
  }

  expectUniquePhysicalCardIds('before rendering');

  await tester.pumpWidget(
    MaterialApp(
      home: GameScreen(
        game: game,
        persistence: InMemoryGamePersistence(),
      ),
    ),
  );
  await tester.pump();
  expect(tester.takeException(), isNull, reason: '$playerCount-player initial build');

  void expectUniqueMeldKeys() {
    final keys = <GlobalKey>[];
    for (final area in tester.widgetList<MeldAreaWidget>(find.byType(MeldAreaWidget))) {
      if (area.areaKey != null) keys.add(area.areaKey!);
      keys.addAll(area.meldKeys ?? const <GlobalKey>[]);
      for (final cardKeys in area.meldCardKeys ?? const <List<GlobalKey>>[]) {
        keys.addAll(cardKeys);
      }
    }
    expect(keys.toSet().length, keys.length, reason: '$playerCount-player meld keys must be unique');
  }

  expectUniqueMeldKeys();

  final humanCard = find.descendant(
    of: find.byKey(const ValueKey('human-hand-group')),
    matching: find.byWidgetPredicate(
      (widget) => widget is CardWidget && widget.card.id == 5000 + playerCount,
    ),
  );
  expect(humanCard, findsOneWidget, reason: '$playerCount-player human hand');
  await tester.tap(humanCard);
  await tester.pump();
  final targetMeld = find.descendant(
    of: find.byKey(areaKey),
    matching: find.byType(MeldWidget),
  );
  expect(targetMeld, findsOneWidget, reason: '$playerCount-player target area');
  await tester.tap(targetMeld);
  await tester.pump();
  expect(tester.takeException(), isNull, reason: '$playerCount-player extension build');
  expectUniqueMeldKeys();
  expectUniquePhysicalCardIds('after extension');

  expect(game.players[ownerIndex].melds.single.cards, hasLength(4));
  expect(
    game.players[ownerIndex].melds.single.cards.map((card) => card.rank).toSet(),
    {4, 5, 6, 7},
    reason: '$playerCount-player target owner $ownerIndex',
  );
  expect(game.players[0].hand.map((card) => card.id), [6000 + playerCount]);
  expect(
    game.players[0].melds,
    isNot(contains(game.players[ownerIndex].melds.single)),
  );

  final undoButton = find.byKey(const ValueKey('undo-button'));
  expect(undoButton, findsOneWidget, reason: '$playerCount-player Undo availability');
  await tester.tap(undoButton);
  await tester.pump();
  expect(tester.takeException(), isNull, reason: '$playerCount-player Undo rebuild');
  expect(game.players[ownerIndex].melds.single.cards, hasLength(3));
  expect(
    game.players[0].hand.map((card) => card.id),
    [5000 + playerCount, 6000 + playerCount],
  );
  expectUniqueMeldKeys();
  expectUniquePhysicalCardIds('after Undo');
}

void main() {
  testWidgets('debug opponent-card toggle covers two, three, and four players', (
    tester,
  ) async {
    Game gameWithPlayers(int playerCount) {
      final game = Game(
        deck: Deck(),
        players: List.generate(playerCount, (index) => Player('Player $index')),
      );
      for (var playerIndex = 0; playerIndex < playerCount; playerIndex++) {
        for (var cardIndex = 0; cardIndex < 3; cardIndex++) {
          game.players[playerIndex].hand.add(game.deck.cards.removeLast());
        }
      }
      return game;
    }

    Future<void> toggle(WidgetTester tester, String label) async {
      await tester.tap(find.byKey(const ValueKey('options-menu')));
      await tester.pumpAndSettle();
      final toggleItem = find.byKey(
        const ValueKey('toggle-opponent-cards-menu-item'),
      );
      expect(toggleItem, kDebugMode ? findsOneWidget : findsNothing);
      if (!kDebugMode) return;
      expect(find.text(label), findsOneWidget);
      await tester.tap(toggleItem);
      await tester.pumpAndSettle();
    }

    for (final playerCount in [2, 3, 4]) {
      final game = gameWithPlayers(playerCount);
      final originalHands = game.players
          .map((player) => player.hand.map((card) => card.id).toList())
          .toList();
      final originalStock = game.deck.cards.map((card) => card.id).toList();
      final originalDiscard = game.discardPile.map((card) => card.id).toList();
      final originalMelds = game.players
          .map((player) => player.melds
              .map((meld) => meld.cards.map((card) => card.id).toList())
              .toList())
          .toList();
      final originalTurnId = game.turnId;
      final originalHasDrawn = game.hasDrawnThisTurn;
      final originalPhase = game.phase;
      final originalFirstTurn = game.firstTurnOfRound;
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: GameScreen(
            game: game,
            persistence: InMemoryGamePersistence(),
          ),
        ),
      );
      await tester.pump();
      final geometryKeys = [
        'table-surface',
        'human-hand-group',
        'human-controls-group',
        if (playerCount == 3) 'three-player-board',
        if (playerCount == 4) 'four-player-board',
      ];
      final hiddenGeometry = {
        for (final key in geometryKeys)
          key: tester.getRect(find.byKey(ValueKey(key))),
      };

      if (playerCount == 2) {
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('opponent-hand-group')),
            matching: find.byType(CardBackWidget),
          ),
          findsNWidgets(3),
        );
      } else {
        final topPlayerIndex = 2;
        expect(
          find.byKey(ValueKey(
            'debug-opponent-card-top-${game.players[topPlayerIndex].hand.first.id}',
          )),
          findsNothing,
        );
      }

      if (kDebugMode) {
        await toggle(tester, 'Mostrar cartas de los contrincantes');
        if (playerCount == 2) {
          final opponentCards = find.descendant(
            of: find.byKey(const ValueKey('opponent-hand-group')),
            matching: find.byType(CardWidget),
          );
          expect(
            opponentCards,
            findsNWidgets(3),
          );
          await tester.tap(opponentCards.first, warnIfMissed: false);
          await tester.pump();
          expect(
            game.players[1].hand.map((card) => card.id).toList(),
            originalHands[1],
          );
        } else {
          final expectedOpponentCardCount = (playerCount - 1) * 3;
          final seatPlayerIndices = playerCount == 3
              ? {'top': 2, 'right': 1}
              : {'top': 2, 'right': 1, 'left': 3};
          for (final entry in seatPlayerIndices.entries) {
            for (final card in game.players[entry.value].hand) {
              expect(
                find.byKey(
                  ValueKey('debug-opponent-card-${entry.key}-${card.id}'),
                ),
                findsOneWidget,
              );
            }
          }
          expect(
            find.byWidgetPredicate(
              (widget) => widget is CardWidget &&
                  widget.key is ValueKey &&
                  (widget.key as ValueKey).value
                      .toString()
                      .startsWith('debug-opponent-card-'),
            ),
            findsNWidgets(expectedOpponentCardCount),
          );
          if (playerCount == 4) {
            expect(
              find.byKey(ValueKey(
                'debug-opponent-card-left-${game.players[3].hand.first.id}',
              )),
              findsOneWidget,
            );
          }
        }
        for (final key in geometryKeys) {
          expect(
            tester.getRect(find.byKey(ValueKey(key))),
            hiddenGeometry[key],
            reason: '$key changed size or position when opponent cards appeared',
          );
        }
        expect(
          find.byKey(const ValueKey('sort-rank-button')).hitTestable(),
          findsOneWidget,
        );
        await toggle(tester, 'Ocultar cartas de los contrincantes');
        if (playerCount == 2) {
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('opponent-hand-group')),
              matching: find.byType(CardBackWidget),
            ),
            findsNWidgets(3),
          );
        } else {
          expect(
            find.byKey(ValueKey(
              'debug-opponent-card-top-${game.players[2].hand.first.id}',
            )),
            findsNothing,
          );
        }
        for (final key in geometryKeys) {
          expect(
            tester.getRect(find.byKey(ValueKey(key))),
            hiddenGeometry[key],
            reason: '$key changed size or position when opponent cards were hidden',
          );
        }
      }

      expect(
        game.players.map((player) => player.hand.map((card) => card.id).toList()).toList(),
        originalHands,
      );
      expect(game.deck.cards.map((card) => card.id).toList(), originalStock);
      expect(game.discardPile.map((card) => card.id).toList(), originalDiscard);
      expect(
        game.players
            .map((player) => player.melds
                .map((meld) => meld.cards.map((card) => card.id).toList())
                .toList())
            .toList(),
        originalMelds,
      );
      expect(game.currentPlayerIndex, 0);
      expect(game.turnId, originalTurnId);
      expect(game.hasDrawnThisTurn, originalHasDrawn);
      expect(game.phase, originalPhase);
      expect(game.firstTurnOfRound, originalFirstTurn);
    }
  });

  testWidgets('opponent-card menu option follows the debug-build gate', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: GameScreen(game: GameFactory.createInitialGame())),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('options-menu')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('toggle-opponent-cards-menu-item')),
      kDebugMode ? findsOneWidget : findsNothing,
    );
  });

  testWidgets('revealed opponent hands use the exact visual rank order', (
    tester,
  ) async {
    const expectedPerPlayer = [
      0, 1, 3, 2, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
    ];
    for (final playerCount in [2, 3, 4]) {
      final game = Game(
        deck: Deck()..cards.clear(),
        players: List.generate(playerCount, (index) => Player('Player $index')),
      );
      for (var playerIndex = 0; playerIndex < playerCount; playerIndex++) {
        game.players[playerIndex].hand.addAll(
          _visualSortFixture(playerIndex * 100),
        );
      }
      final originalHands = game.players
          .map((player) => player.hand.map((card) => card.id).toList())
          .toList();
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: GameScreen(
            key: ValueKey('exact-sort-game-$playerCount'),
            game: game,
            persistence: InMemoryGamePersistence(),
          ),
        ),
      );
      await tester.pump();
      if (!kDebugMode) continue;
      await tester.tap(find.byKey(const ValueKey('options-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Mostrar cartas de los contrincantes'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('toggle-opponent-cards-menu-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('options-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Ocultar cartas de los contrincantes'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('toggle-opponent-cards-menu-item')));
      await tester.pumpAndSettle();

      final allOpponentIds = <int>{
        for (var playerIndex = 1; playerIndex < playerCount; playerIndex++)
          ...originalHands[playerIndex],
      };
      expect(
        find.byWidgetPredicate(
          (widget) => widget is CardWidget && allOpponentIds.contains(widget.card.id),
        ),
        findsNothing,
        reason: '$playerCount-player cards should be hidden after selecting Hide',
      );
      await tester.tap(find.byKey(const ValueKey('options-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Mostrar cartas de los contrincantes'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('toggle-opponent-cards-menu-item')));
      await tester.pumpAndSettle();

      final seats = {
        for (var playerIndex = 1; playerIndex < playerCount; playerIndex++)
          playerIndex: playerCount == 2
              ? 'opponent-hand-group'
              : seatForPlayer(
                  playerCount: playerCount,
                  playerIndex: playerIndex,
                ).name,
      };
      for (final entry in seats.entries) {
        if (playerCount == 2) {
          expect(
            find.byKey(const ValueKey('opponent-hand-group')),
            findsOneWidget,
            reason: '$playerCount-player ${entry.value} hand is not mounted',
          );
        }
        final expectedIds = expectedPerPlayer
            .map((id) => entry.key * 100 + id)
            .toSet();
        final cardsFinder = find.byWidgetPredicate(
          (widget) => widget is CardWidget && expectedIds.contains(widget.card.id),
        );
        final cards = cardsFinder
            .evaluate()
            .map((element) => element.widget as CardWidget)
            .toList();
        final renderedIds = cards.map((card) => card.card.id).toList();
        expect(
          cards.length,
          expectedIds.length,
          reason: '$playerCount-player player ${entry.key} at ${entry.value} expected ${expectedIds.length} cards, rendered $renderedIds',
        );
        expect(
          renderedIds.toSet(),
          expectedIds,
          reason: '$playerCount-player player ${entry.key} at ${entry.value} rendered the wrong card IDs: $renderedIds',
        );
        if (playerCount > 2) {
          for (final cardId in expectedIds) {
            final renderedCard = cards.singleWhere(
              (card) => card.card.id == cardId,
            );
            expect(
              renderedCard.key,
              ValueKey('debug-opponent-card-${entry.value}-$cardId'),
              reason: '$playerCount-player player ${entry.key} should render card $cardId at the ${entry.value} seat; found key ${renderedCard.key}',
            );
          }
        }
        cards.sort((first, second) {
            return tester
                .getRect(find.byWidget(first))
                .left
                .compareTo(tester.getRect(find.byWidget(second)).left);
        });
        expect(
          cards.map((card) => card.card.id).toList(),
          expectedPerPlayer.map((id) => entry.key * 100 + id).toList(),
          reason: '$playerCount-player opponent ${entry.value} cards are not left-to-right sorted',
        );
        expect(
          cards.map((card) => card.card.shortRank).toList(),
          [
            '0', '0', 'K', 'K', 'Q', 'J', '10', '9',
            '8', '7', '6', '5', '4', '3', '2', 'A',
          ],
          reason: '$playerCount-player opponent ${entry.value} has the wrong rank order',
        );
        expect(
          cards.take(2).every((card) => card.card.isJoker),
          isTrue,
          reason: '$playerCount-player opponent ${entry.value} Jokers must be first',
        );
        expect(
          cards.last.card.rank,
          1,
          reason: '$playerCount-player opponent ${entry.value} Ace must appear last',
        );
        expect(
          game.players[entry.key].hand.map((card) => card.id).toList(),
          originalHands[entry.key],
          reason: '$playerCount-player opponent ${entry.value} model hand was reordered',
        );
      }
      expect(
        game.players.first.hand.map((card) => card.id).toList(),
        originalHands.first,
        reason: '$playerCount-player human hand was changed by opponent reveal sorting',
      );
    }
  });

  testWidgets('revealed opponent cards track the AI hand after its turn', (
    tester,
  ) async {
    final deck = Deck();
    final expectedCardIds = deck.cards.map((card) => card.id).toSet();
    final game = Game(deck: deck, players: [Player('Human'), Player('AI')]);

    CardModel takeCard(int id) {
      final index = deck.cards.indexWhere((card) => card.id == id);
      expect(index, isNot(-1), reason: 'Missing fixture card $id');
      return deck.cards.removeAt(index);
    }
    game.players[0].hand.addAll([104, 105, 106, 107, 0].map(takeCard));
    game.players[1].hand.addAll([98, 100, 102, 1, 4].map(takeCard));
    game
      ..currentPlayerIndex = 1
      ..firstTurnOfRound = false
      ..hasDrawnThisTurn = false;
    final originalTurnId = game.turnId;
    await tester.pumpWidget(
      MaterialApp(
        home: GameScreen(game: game, persistence: InMemoryGamePersistence()),
      ),
    );
    await tester.pump();
    if (!kDebugMode) {
      expect(find.byKey(const ValueKey('toggle-opponent-cards-menu-item')), findsNothing);
      return;
    }
    await tester.tap(find.byKey(const ValueKey('options-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('toggle-opponent-cards-menu-item')));
    await tester.pumpAndSettle();
    // The normal turn now includes sequential draw and discard animations
    // after the existing one-second AI scheduling delay.
    for (var frame = 0; frame < 30 && game.turnId == originalTurnId; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(game.phase, GamePhase.playing);
    expect(game.turnId, originalTurnId + 1);
    expect(game.currentPlayerIndex, 0);
    expect(game.players[1].hand, hasLength(5));
    expect(game.players[1].melds, isEmpty);
    expect(game.discardPile, hasLength(1));
    final modelHandOrderAfterTurn = game.players[1].hand.map((card) => card.id).toList();
    final renderedCards = find
        .descendant(
          of: find.byKey(const ValueKey('opponent-hand-group')),
          matching: find.byType(CardWidget),
        )
        .evaluate()
        .map((element) => element.widget as CardWidget)
        .toList()
      ..sort((first, second) {
        return tester
            .getRect(find.byWidget(first))
            .left
            .compareTo(tester.getRect(find.byWidget(second)).left);
      });
    expect(
      renderedCards.map((card) => card.card.id).toList(),
      _expectedOpponentVisualIds(game.players[1].hand),
    );
    expect(
      game.players[1].hand.map((card) => card.id).toList(),
      modelHandOrderAfterTurn,
    );
    final allCardIds = [
      ...game.deck.cards.map((card) => card.id),
      ...game.discardPile.map((card) => card.id),
      ...game.players.expand((player) => player.hand.map((card) => card.id)),
      ...game.players.expand((player) => player.melds.expand(
            (meld) => meld.cards.map((card) => card.id),
          )),
    ];
    expect(allCardIds, hasLength(expectedCardIds.length));
    expect(allCardIds.toSet(), expectedCardIds);
    expect(allCardIds.toSet(), hasLength(allCardIds.length));
  });

  testWidgets('cancel opening replaces Undo and restores the hand', (tester) async {
    final game = _threePlayerGame(humanCardCount: 3, includeMelds: false);
    game.firstTurnOfRound = false;
    final service = GameService(game: game);
    expect(service.drawFromDeck(), isTrue);
    expect(service.createMeld([0, 1, 2]), isTrue);

    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.pump();

    expect(find.byKey(const ValueKey('cancel-opening-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('undo-button')), findsNothing);
    expect(find.byKey(const ValueKey('human-meld-area')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cancel-opening-button')));
    await tester.pump();

    expect(find.byKey(const ValueKey('cancel-opening-button')), findsNothing);
    expect(find.byKey(const ValueKey('undo-button')), findsOneWidget);
    expect(game.currentPlayer.melds, isEmpty);
    expect(game.currentPlayer.hand.length, 4);
    expect(game.hasDrawnThisTurn, isTrue);
  });

  testWidgets('four-player board renders all seats, melds, and centred piles', (
    tester,
  ) async {
    await _pumpFourPlayerBoard(tester);

    expect(find.byKey(const ValueKey('four-player-board')), findsOneWidget);
    expect(find.byType(CompactAiStatus), findsNWidgets(3));
    expect(find.text('Esperanza'), findsOneWidget);
    expect(find.text('Evaristo'), findsOneWidget);
    expect(find.text('Carmen'), findsOneWidget);
    expect(find.byKey(const ValueKey('left-meld-area')), findsOneWidget);
    expect(find.byKey(const ValueKey('right-meld-area')), findsOneWidget);
    expect(find.byKey(const ValueKey('top-meld-area')), findsOneWidget);
    expect(find.byKey(const ValueKey('human-meld-area')), findsOneWidget);
    expect(find.byKey(const ValueKey('four-player-piles')), findsOneWidget);
    expect(find.byType(CardBackWidget), findsNothing);

    final statuses = tester.widgetList<CompactAiStatus>(find.byType(CompactAiStatus));
    expect(
      statuses.map((status) => '${status.playerName}:${status.cardCount}'),
      containsAll(<String>['Esperanza:3', 'Evaristo:3', 'Carmen:3']),
    );
    expect(find.byKey(const ValueKey('human-hand-group')), findsOneWidget);
    expect(find.byKey(const ValueKey('sort-suit-button')), findsOneWidget);
    final ai2 = tester.getRect(find.byKey(const ValueKey('ai-2-status')));
    final options = tester.getRect(find.byKey(const ValueKey('options-menu')));
    expect(ai2.left, lessThan(options.left));
  });

  for (final size in [
    const Size(360, 640),
    const Size(320, 568),
    const Size(1200, 800),
  ]) {
    testWidgets('four-player board stays usable at $size', (tester) async {
      await _pumpFourPlayerBoard(tester, size: size);
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('four-player-piles')),
          matching: find.byType(GestureDetector),
        ),
        findsNWidgets(2),
      );
      final board = tester.getRect(find.byKey(const ValueKey('four-player-board')));
      for (final key in [
        'human-hand-group',
        'human-controls-group',
        'ai-1-status',
        'ai-2-status',
        'ai-3-status',
        'four-player-piles',
      ]) {
        final rect = tester.getRect(find.byKey(ValueKey(key)));
        expect(rect.left, greaterThanOrEqualTo(board.left));
        expect(rect.top, greaterThanOrEqualTo(board.top));
        expect(rect.right, lessThanOrEqualTo(board.right));
        expect(rect.bottom, lessThanOrEqualTo(board.bottom));
      }
    });
  }

  testWidgets('four-player orientation propagates to all meld areas', (tester) async {
    await _pumpFourPlayerBoard(tester);
    expect(
      tester.widgetList<MeldAreaWidget>(find.byType(MeldAreaWidget)).every(
            (area) => area.orientation == MeldOrientation.vertical,
          ),
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('options-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Horizontal'));
    await tester.pumpAndSettle();
    expect(
      tester.widgetList<MeldAreaWidget>(find.byType(MeldAreaWidget)).every(
            (area) => area.orientation == MeldOrientation.horizontal,
          ),
      isTrue,
    );
  });

  testWidgets(
    'four-player melds use the human reference while piles fit their own area',
    (tester) async {
    await _pumpFourPlayerBoard(
      tester,
      size: const Size(490, 700),
      includeHumanMeld: true,
    );
    final normalHumanMeldArea = tester.widget<MeldAreaWidget>(
      find.byKey(const ValueKey('human-meld-area')),
    );
    final normalMeldWidth = normalHumanMeldArea.geometry.cardWidth;
    final normalMeldHeight = tester
        .getRect(find.byKey(const ValueKey('human-meld-area')))
        .height;
    final normalHandWidth = tester
        .widget<PlayerHandWidget>(find.byKey(const ValueKey('human-hand-group')))
        .geometry
        .cardWidth;
    void expectAllMeldWidths(double expected) {
      expect(
        [
          'human-meld-area',
          'top-meld-area',
          'left-meld-area',
          'right-meld-area',
        ].map(
          (key) => tester
              .widget<MeldAreaWidget>(find.byKey(ValueKey(key)))
              .geometry
              .cardWidth,
        ),
        everyElement(closeTo(expected, 0.001)),
      );
    }
    double expectPilesUseIndependentCapacity(Size size) {
      final presentation = BoardPresentationGeometry.fromConstraints(
        width: size.width,
        height: size.height,
      );
      final board = MultiplayerBoardGeometry.fromSize(
        size: size,
        playerCount: 4,
        humanHandHeight: presentation.humanHand.cardHeight,
      );
      final pileWidthLimit = (board.pilesRegion.width - 8)
          .clamp(1.0, CardGeometry.maxCardWidth)
          .toDouble();
      final pileHeightLimit = ((board.pilesRegion.height - 18 - 4 - 6) /
              2 /
              CardGeometry.cardAspectRatio)
          .clamp(1.0, CardGeometry.maxCardWidth)
          .toDouble();
      var expectedFaceWidth = presentation.table.cardWidth;
      if (pileWidthLimit < expectedFaceWidth) {
        expectedFaceWidth = pileWidthLimit;
      }
      if (pileHeightLimit < expectedFaceWidth) {
        expectedFaceWidth = pileHeightLimit;
      }

      final pileGestures = find.descendant(
        of: find.byKey(const ValueKey('four-player-piles')),
        matching: find.byType(GestureDetector),
      );
      expect(pileGestures, findsNWidgets(2));
      final pileWidths = [
        for (final element in pileGestures.evaluate())
          tester.getRect(find.byWidget(element.widget)).width,
      ];
      final expectedFootprint = CardGeometry.fromWidth(
        expectedFaceWidth,
        allowBelowMinimum: expectedFaceWidth < CardGeometry.minCardWidth,
      ).cardFootprintWidth;
      expect(
        pileWidths,
        everyElement(closeTo(expectedFootprint, 0.001)),
        reason: '$size draw and discard piles follow their own width and '
            'height capacity, independent of the human meld fit',
      );
      return expectedFaceWidth;
    }
    expectAllMeldWidths(normalMeldWidth);
    final normalPileWidth =
        expectPilesUseIndependentCapacity(const Size(490, 700));
    final normalBoardMaximum = BoardPresentationGeometry.fromConstraints(
      width: 490,
      height: 700,
    ).table.cardWidth;
    expect(normalMeldWidth, lessThan(normalBoardMaximum));
    expect(normalMeldWidth, lessThan(normalPileWidth));

    await _pumpFourPlayerBoard(
      tester,
      size: const Size(490, 550),
      includeHumanMeld: true,
    );
    final moderateHumanMeldArea = tester.widget<MeldAreaWidget>(
      find.byKey(const ValueKey('human-meld-area')),
    );
    final moderateMeldWidth = moderateHumanMeldArea.geometry.cardWidth;
    final moderateMeldHeight = tester
        .getRect(find.byKey(const ValueKey('human-meld-area')))
        .height;
    final moderateHandWidth = tester
        .widget<PlayerHandWidget>(find.byKey(const ValueKey('human-hand-group')))
        .geometry
        .cardWidth;
    expectAllMeldWidths(moderateMeldWidth);
    expectPilesUseIndependentCapacity(const Size(490, 550));
    expect(moderateMeldWidth, lessThan(normalMeldWidth));
    expect(moderateMeldHeight, lessThan(normalMeldHeight));
    expect(moderateHandWidth, closeTo(normalHandWidth, 0.001));

    await _pumpFourPlayerBoard(
      tester,
      size: const Size(490, 525),
      includeHumanMeld: true,
    );
    final shortHumanMeldArea = tester.widget<MeldAreaWidget>(
      find.byKey(const ValueKey('human-meld-area')),
    );
    final shortMeldWidth = shortHumanMeldArea.geometry.cardWidth;
    final shortMeldHeight = tester
        .getRect(find.byKey(const ValueKey('human-meld-area')))
        .height;
    final shortHandWidth = tester
        .widget<PlayerHandWidget>(find.byKey(const ValueKey('human-hand-group')))
        .geometry
        .cardWidth;

    expect(shortMeldWidth, lessThanOrEqualTo(moderateMeldWidth));
    expect(shortMeldHeight, lessThanOrEqualTo(moderateMeldHeight));
    expect(shortHandWidth, lessThan(moderateHandWidth));
    expectAllMeldWidths(shortMeldWidth);
    expectPilesUseIndependentCapacity(const Size(490, 525));
    expect(
      tester.getRect(find.byKey(const ValueKey('human-hand-group'))).top,
      greaterThanOrEqualTo(
        tester.getRect(find.byKey(const ValueKey('human-meld-area'))).bottom,
      ),
    );
    },
  );

  testWidgets('four-player horizontal board remains stable when constrained', (
    tester,
  ) async {
    await _pumpFourPlayerBoard(
      tester,
      size: const Size(360, 640),
      orientation: MeldOrientation.horizontal,
    );

    expect(tester.takeException(), isNull);
    expect(
      tester.widgetList<MeldAreaWidget>(find.byType(MeldAreaWidget)).every(
            (area) => area.orientation == MeldOrientation.horizontal,
          ),
      isTrue,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('four-player-piles')),
        matching: find.byType(GestureDetector),
      ),
      findsNWidgets(2),
    );
    expect(find.byType(CompactAiStatus), findsNWidgets(3));
  });

  testWidgets('multiplayer GameScreen builds on short viewports', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const sizes = [
      Size(320, 300),
      Size(320, 280),
      Size(640, 280),
    ];

    for (final size in sizes) {
      await tester.binding.setSurfaceSize(size);
      for (final playerCount in [3, 4]) {
        final game = playerCount == 3
            ? _threePlayerGame()
            : _fourPlayerGame();
        await tester.pumpWidget(MaterialApp(
          home: GameScreen(
            key: ValueKey('short-board-$size-$playerCount'),
            game: game,
          ),
        ));
        await tester.pump();

        expect(
          tester.takeException(),
          isNull,
          reason: '$size $playerCount-player GameScreen builds without '
              'layout exceptions',
        );
        expect(
          find.byKey(ValueKey(
            playerCount == 3 ? 'three-player-board' : 'four-player-board',
          )),
          findsOneWidget,
        );
      }
    }
  });

  testWidgets('three-player board renders each seat and owned melds', (tester) async {
    await _pumpThreePlayerBoard(tester);

    expect(find.byKey(const ValueKey('three-player-board')), findsOneWidget);
    expect(find.byKey(const ValueKey('human-hand-group')), findsOneWidget);
    expect(find.byKey(const ValueKey('sort-suit-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('sort-rank-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('clear-hand-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('undo-button')), findsOneWidget);
    final humanHandBounds = tester.getRect(
      find.byKey(const ValueKey('human-hand-group')),
    );
    final controlBounds = tester.getRect(
      find.byKey(const ValueKey('human-controls-group')),
    );
    expect(controlBounds.left, greaterThanOrEqualTo(humanHandBounds.right));
    expect(find.byKey(const ValueKey('human-meld-area')), findsOneWidget);
    expect(find.byKey(const ValueKey('right-meld-area')), findsOneWidget);
    expect(find.byKey(const ValueKey('top-meld-area')), findsOneWidget);
    expect(find.byType(CompactAiStatus), findsNWidgets(2));
    expect(find.text('Esperanza'), findsOneWidget);
    expect(find.text('Evaristo'), findsOneWidget);
    final statuses = tester.widgetList<CompactAiStatus>(find.byType(CompactAiStatus));
    expect(
      statuses.map((status) => '${status.playerName}:${status.cardCount}'),
      containsAll(<String>['Esperanza:3', 'Evaristo:3']),
    );
    expect(find.byType(CardBackWidget), findsNothing);
    final humanHand = tester.widget<PlayerHandWidget>(
      find.byKey(const ValueKey('human-hand-group')),
    );
    expect(humanHand.onCardTapped, isNotNull);
    expect(humanHand.onCardDropped, isNotNull);

    final areas = tester.widgetList<MeldAreaWidget>(find.byType(MeldAreaWidget));
    expect(
      areas.firstWhere((area) => area.key == const ValueKey('human-meld-area'))
          .melds
          .first
          .cards
          .first
          .id,
      100,
    );
    expect(
      areas.firstWhere((area) => area.key == const ValueKey('right-meld-area')).melds.first.cards.first.id,
      200,
    );
    expect(
      areas.firstWhere((area) => area.key == const ValueKey('top-meld-area')).melds.first.cards.first.id,
      300,
    );
    final visibleIds = tester
        .widgetList<CardWidget>(find.byType(CardWidget))
        .map((card) => card.card.id)
        .toSet();
    expect(visibleIds, contains(10));
  });

  testWidgets('three-player empty meld areas identify their owners', (tester) async {
    final game = _threePlayerGame(includeMelds: false);
    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.pump();
    expect(find.text('Combinaciones de Javier'), findsOneWidget);
    expect(find.text('Combinaciones de Esperanza'), findsOneWidget);
    expect(find.text('Combinaciones de Evaristo'), findsOneWidget);
  });

  testWidgets('four-player empty meld areas identify their owners', (tester) async {
    final game = _fourPlayerGame(includeMelds: false);
    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.pump();
    expect(find.text('Combinaciones de Javier'), findsOneWidget);
    expect(find.text('Combinaciones de Esperanza'), findsOneWidget);
    expect(find.text('Combinaciones de Evaristo'), findsOneWidget);
    expect(find.text('Combinaciones de Carmen'), findsOneWidget);
  });

  testWidgets('two-player human can extend the AI meld', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _expectCrossPlayerMeldTap(tester, playerCount: 2);
  });

  testWidgets("three-player human can extend the right player's meld", (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _expectCrossPlayerMeldTap(tester, playerCount: 3);
  });

  testWidgets("four-player human can extend the left player's meld", (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _expectCrossPlayerMeldTap(tester, playerCount: 4);
  });

  testWidgets('three-player board builds in both meld orientations', (tester) async {
    await _pumpThreePlayerBoard(tester, orientation: MeldOrientation.horizontal);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('right-meld-area')), findsOneWidget);
    expect(
      tester.widgetList<MeldAreaWidget>(find.byType(MeldAreaWidget)).every(
            (area) => area.orientation == MeldOrientation.horizontal,
          ),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await _pumpThreePlayerBoard(tester, orientation: MeldOrientation.vertical);
    expect(tester.takeException(), isNull);
    expect(
      tester.widgetList<MeldAreaWidget>(find.byType(MeldAreaWidget)).every(
            (area) => area.orientation == MeldOrientation.vertical,
          ),
      isTrue,
    );
  });

  testWidgets('three-player New Game preserves the player count', (tester) async {
    await _pumpThreePlayerBoard(tester);
    await tester.tap(find.byKey(const ValueKey('options-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nueva partida'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('three-player-board')), findsOneWidget);
    expect(find.byType(CompactAiStatus), findsNWidgets(2));
  });

  testWidgets('two-player New Game remains on the two-player board', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: GameScreen(game: GameFactory.createInitialGame())),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('options-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nueva partida'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('three-player-board')), findsNothing);
    expect(find.byKey(const ValueKey('opponent-hand-band')), findsOneWidget);
  });

  testWidgets('three-player options toggle all meld territories without changing game state', (
    tester,
  ) async {
    final game = _threePlayerGame();
    final handIds = game.players.first.hand.map((card) => card.id).toList();
    final meldIds = [
      for (final player in game.players)
        for (final meld in player.melds)
          for (final card in meld.cards) card.id,
    ];

    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: GameScreen(game: game)),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('options-menu')), findsOneWidget);
    final turnIndicator = find.byKey(const ValueKey('turn-indicator'));
    expect(turnIndicator, findsOneWidget);
    expect(
      find.descendant(of: turnIndicator, matching: find.text('Turno de')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: turnIndicator, matching: find.text('Javier')),
      findsOneWidget,
    );
    expect(game.currentPlayerIndex, 0);

    await tester.tap(find.byKey(const ValueKey('options-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Nueva partida'), findsOneWidget);
    expect(find.text('Horizontal'), findsOneWidget);

    await tester.tap(find.text('Horizontal'));
    await tester.pumpAndSettle();
    expect(
      tester.widgetList<MeldAreaWidget>(find.byType(MeldAreaWidget)).every(
            (area) => area.orientation == MeldOrientation.horizontal,
          ),
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey('options-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Vertical'), findsOneWidget);
    await tester.tap(find.text('Vertical'));
    await tester.pumpAndSettle();
    expect(
      tester.widgetList<MeldAreaWidget>(find.byType(MeldAreaWidget)).every(
            (area) => area.orientation == MeldOrientation.vertical,
          ),
      isTrue,
    );

    expect(game.currentPlayerIndex, 0);
    expect(game.players.first.hand.map((card) => card.id), handIds);
    expect(
      [
        for (final player in game.players)
          for (final meld in player.melds)
            for (final card in meld.cards) card.id,
      ],
      meldIds,
    );
  });

  testWidgets('three-player board builds on a narrow portrait surface', (tester) async {
    await _pumpThreePlayerBoard(tester, size: const Size(320, 568));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('human-hand-group')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('three-player-piles')),
        matching: find.byType(GestureDetector),
      ),
      findsNWidgets(2),
    );
    final controls = tester.getRect(
      find.byKey(const ValueKey('human-controls-group')),
    );
    final controlRects = [
      tester.getRect(find.byKey(const ValueKey('sort-suit-button'))),
      tester.getRect(find.byKey(const ValueKey('sort-rank-button'))),
      tester.getRect(find.byKey(const ValueKey('clear-hand-button'))),
      tester.getRect(find.byKey(const ValueKey('undo-button'))),
    ];
    expect(controls.left, greaterThanOrEqualTo(0));
    expect(controls.right, lessThanOrEqualTo(320));
    expect(controls.top, greaterThanOrEqualTo(0));
    expect(controls.bottom, lessThanOrEqualTo(568));
    for (final rect in controlRects) {
      expect(rect.height, greaterThan(0));
      expect(rect.top, greaterThanOrEqualTo(controls.top));
      expect(rect.bottom, lessThanOrEqualTo(controls.bottom));
    }
    for (var index = 1; index < controlRects.length; index++) {
      expect(controlRects[index - 1].bottom, lessThanOrEqualTo(controlRects[index].top));
    }
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('three-player-piles')),
        matching: find.byType(GestureDetector),
      ),
      findsNWidgets(2),
    );
  });

  for (final size in [const Size(360, 640), const Size(320, 568)]) {
    testWidgets('15-card human hand fits at $size', (tester) async {
      await _pumpThreePlayerBoard(
        tester,
        size: size,
        humanCardCount: 15,
      );
      final board = tester.getRect(find.byKey(const ValueKey('three-player-board')));
      final handRegion = tester.getRect(
        find.byKey(const ValueKey('human-hand-group')),
      );
      final cards = find.descendant(
        of: find.byKey(const ValueKey('human-hand-group')),
        matching: find.byType(CardWidget),
      );
      for (final element in cards.evaluate()) {
        final rect = tester.getRect(find.byWidget(element.widget));
        expect(rect.left, greaterThanOrEqualTo(handRegion.left));
        expect(rect.right, lessThanOrEqualTo(handRegion.right));
        expect(rect.top, greaterThanOrEqualTo(handRegion.top));
        expect(rect.bottom, lessThanOrEqualTo(handRegion.bottom));
      }
      final controls = tester.getRect(
        find.byKey(const ValueKey('human-controls-group')),
      );
      expect(controls.left, greaterThanOrEqualTo(handRegion.right));
      expect(controls.right, lessThanOrEqualTo(board.right));
    });
  }

  testWidgets('wide three-player hand uses readable controls', (tester) async {
    await _pumpThreePlayerBoard(
      tester,
      size: const Size(1200, 800),
      humanCardCount: 15,
    );
    expect(find.text('Sort Suit'), findsOneWidget);
    expect(find.text('Sort Rank'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
  });

  for (final size in [const Size(360, 640), const Size(320, 568)]) {
    testWidgets('human hand presentation is shared at $size', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(home: GameScreen(game: GameFactory.createInitialGame())),
      );
      await tester.pump();
      final twoPlayerCard = tester.getRect(
        find.descendant(
          of: find.byKey(const ValueKey('human-hand-group')),
          matching: find.byType(CardWidget),
        ).first,
      );
      final twoPlayerControls = tester.getRect(
        find.byKey(const ValueKey('human-controls-group')),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: GameScreen(
            game: _threePlayerGame(humanCardCount: 15),
          ),
        ),
      );
      await tester.pump();
      final threePlayerCard = tester.getRect(
        find.descendant(
          of: find.byKey(const ValueKey('human-hand-group')),
          matching: find.byType(CardWidget),
        ).first,
      );
      final threePlayerControls = tester.getRect(
        find.byKey(const ValueKey('human-controls-group')),
      );

      expect(threePlayerCard.width, closeTo(twoPlayerCard.width, 0.01));
      expect(threePlayerControls.width, closeTo(twoPlayerControls.width, 0.01));
      expect(threePlayerControls.left, greaterThan(threePlayerCard.right));
    });
  }
}
