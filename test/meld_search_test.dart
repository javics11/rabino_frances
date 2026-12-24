import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/rules/meld_search.dart';
import 'package:rabino_frances/rules/rabino_rules.dart';

CardModel natural(
  int id,
  int rank,
  SpanishSuit suit, {
  CardDeck deck = CardDeck.red,
}) =>
    CardModel(id: id, rank: rank, suit: suit, deck: deck);

CardModel joker(int id, {CardDeck deck = CardDeck.red}) =>
    CardModel(id: id, isJoker: true, deck: deck);

String signature(MeldSearchResult result) => [
      for (final meld in result.melds)
        '${meld.cards.map((card) => card.id).join(',')}/'
        '${meld.jokerAssignments.values.map((assignment) => '${assignment.jokerId}:'
            '${assignment.rank}:${assignment.suit?.index ?? -1}').toList()..sort()}/'
        '${meld.points}',
      'remaining:${result.remainingCards.map((card) => card.id).join(',')}',
      'points:${result.totalPoints}',
    ].join('|');

void main() {
  test('empty hand and hand without a meld return all cards remaining', () {
    final empty = MeldSearch.findOptimalMelds(const <CardModel>[]);
    expect(empty.melds, isEmpty);
    expect(empty.remainingCards, isEmpty);
    expect(empty.totalPoints, 0);

    final cards = [
      natural(1, 2, SpanishSuit.oros),
      natural(2, 7, SpanishSuit.copas),
    ];
    final result = MeldSearch.findOptimalMelds(cards);
    expect(result.melds, isEmpty);
    expect(result.remainingCards.map((card) => card.id), [1, 2]);
  });

  test('finds a valid group and a valid straight', () {
    final group = MeldSearch.findOptimalMelds([
      natural(10, 8, SpanishSuit.oros),
      natural(11, 8, SpanishSuit.copas),
      natural(12, 8, SpanishSuit.espadas),
    ]);
    expect(group.meldCount, 1);
    expect(group.totalPoints, 24);
    expect(group.melds.single.cards.map((card) => card.id).toSet(),
        {10, 11, 12});

    final run = MeldSearch.findOptimalMelds([
      natural(20, 5, SpanishSuit.bastos),
      natural(21, 6, SpanishSuit.bastos),
      natural(22, 7, SpanishSuit.bastos),
    ]);
    expect(run.meldCount, 1);
    expect(run.totalPoints, 18);
    expect(run.melds.single.cards.map((card) => card.id).toSet(),
        {20, 21, 22});
  });

  test('finds multiple independent melds', () {
    final result = MeldSearch.findOptimalMelds([
      natural(30, 5, SpanishSuit.oros),
      natural(31, 6, SpanishSuit.oros),
      natural(32, 7, SpanishSuit.oros),
      natural(33, 9, SpanishSuit.copas),
      natural(34, 9, SpanishSuit.espadas),
      natural(35, 9, SpanishSuit.bastos),
    ]);
    expect(result.meldCount, 2);
    expect(result.totalPoints, 45);
    expect(result.remainingCards, isEmpty);
  });

  test('globally prefers three 7s and the overlapping gold straight', () {
    final result = MeldSearch.findOptimalMelds([
      natural(40, 7, SpanishSuit.oros),
      natural(41, 7, SpanishSuit.copas),
      natural(42, 7, SpanishSuit.bastos),
      natural(43, 7, SpanishSuit.espadas),
      natural(44, 5, SpanishSuit.oros),
      natural(45, 6, SpanishSuit.oros),
    ]);

    expect(result.meldCount, 2);
    expect(result.totalPoints, 39);
    expect(result.melds.map((meld) => meld.cards.length).toSet(), {3});
    expect(result.remainingCards, isEmpty);
    final accountedIds = [
      for (final meld in result.melds) ...meld.cards.map((card) => card.id),
      ...result.remainingCards.map((card) => card.id),
    ];
    expect(accountedIds.toSet(), {40, 41, 42, 43, 44, 45});
    expect(accountedIds, hasLength(6));
  });

  test('points break a one-meld tie between a group and a straight', () {
    final result = MeldSearch.findOptimalMelds([
      natural(50, 9, SpanishSuit.oros),
      natural(51, 9, SpanishSuit.copas),
      natural(52, 9, SpanishSuit.espadas),
      natural(53, 7, SpanishSuit.oros),
      natural(54, 8, SpanishSuit.oros),
    ]);
    expect(result.meldCount, 1);
    expect(result.totalPoints, 27);
    expect(result.melds.single.cards.map((card) => card.id).toSet(),
        {50, 51, 52});
  });

  test('global residual-pair optimisation prefers the 6 group', () {
    final sixGold = natural(62, 6, SpanishSuit.oros);
    final sixCopas = natural(64, 6, SpanishSuit.copas);
    final sixBastos = natural(65, 6, SpanishSuit.bastos);
    final groupResolution = RabinoRules.resolveGroupMeld(
      Meld(cards: [sixGold, sixCopas, sixBastos]),
    );
    final groupMeld = Meld(
      cards: [sixGold, sixCopas, sixBastos],
      jokerAssignments: groupResolution.jokerAssignments,
    );
    final straightArrangement = RabinoRules.arrangeNewMeld([
      natural(61, 5, SpanishSuit.oros),
      sixGold,
      natural(63, 7, SpanishSuit.oros),
    ]);
    expect(groupResolution.type, RabinoMeldValidation.validGroup);
    expect(RabinoRules.groupMeldPoints(groupMeld), 18);
    expect(straightArrangement.isUnique, isTrue);
    expect(
      RabinoRules.meldPoints(Meld(
        cards: straightArrangement.cards,
        jokerAssignments: straightArrangement.jokerAssignments,
      )),
      18,
    );

    final result = MeldSearch.findOptimalMelds([
      natural(60, 3, SpanishSuit.oros),
      natural(61, 5, SpanishSuit.oros),
      sixGold,
      natural(63, 7, SpanishSuit.oros),
      sixCopas,
      sixBastos,
      natural(66, 10, SpanishSuit.espadas),
    ]);

    expect(result.meldCount, 1);
    expect(result.totalPoints, 18);
    expect(result.melds.single.cards.map((card) => card.id).toSet(),
        {62, 64, 65});
    expect(result.remainingCards.map((card) => card.id).toSet(),
        {60, 61, 63, 66});
    expect(result.remainingNaturalPairCount, 2);

    final groupRemainder = MeldSearch.findOptimalMelds([
      natural(60, 3, SpanishSuit.oros),
      natural(61, 5, SpanishSuit.oros),
      natural(63, 7, SpanishSuit.oros),
      natural(66, 10, SpanishSuit.espadas),
    ]);
    final straightRemainder = MeldSearch.findOptimalMelds([
      natural(64, 6, SpanishSuit.copas),
      natural(65, 6, SpanishSuit.bastos),
      natural(66, 10, SpanishSuit.espadas),
    ]);
    expect(groupRemainder.remainingNaturalPairCount, 2);
    expect(straightRemainder.remainingNaturalPairCount, 1);
  });

  test('overlapping candidates never reuse a physical card', () {
    final result = MeldSearch.findOptimalMelds([
      natural(70, 8, SpanishSuit.oros),
      natural(71, 8, SpanishSuit.copas),
      natural(72, 8, SpanishSuit.bastos),
      natural(73, 8, SpanishSuit.espadas),
      natural(74, 7, SpanishSuit.oros),
      natural(75, 9, SpanishSuit.oros),
    ]);
    final usedIds = [
      for (final meld in result.melds) ...meld.cards.map((card) => card.id),
      ...result.remainingCards.map((card) => card.id),
    ];
    expect(usedIds.toSet(), {70, 71, 72, 73, 74, 75});
    expect(usedIds, hasLength(usedIds.toSet().length));
  });

  test('same-rank cards from different decks remain distinct physical cards', () {
    final cards = [
      natural(80, 7, SpanishSuit.oros, deck: CardDeck.red),
      natural(81, 7, SpanishSuit.oros, deck: CardDeck.blue),
      natural(82, 7, SpanishSuit.copas),
      natural(83, 7, SpanishSuit.espadas),
    ];
    final result = MeldSearch.findOptimalMelds(cards);
    final accountedIds = [
      for (final meld in result.melds) ...meld.cards.map((card) => card.id),
      ...result.remainingCards.map((card) => card.id),
    ];
    expect(result.meldCount, 1);
    expect(result.melds.single.cards, hasLength(3));
    expect(accountedIds.toSet(), {80, 81, 82, 83});
    expect(accountedIds, hasLength(4));
  });

  test('groups reject repeated suits', () {
    final result = MeldSearch.findOptimalMelds([
      natural(90, 6, SpanishSuit.oros),
      natural(91, 6, SpanishSuit.oros, deck: CardDeck.blue),
      natural(92, 6, SpanishSuit.copas),
    ]);
    expect(result.melds, isEmpty);
  });

  test('supports legal low-Ace and high-Ace runs', () {
    final low = MeldSearch.findOptimalMelds([
      natural(100, 1, SpanishSuit.bastos),
      natural(101, 2, SpanishSuit.bastos),
      natural(102, 3, SpanishSuit.bastos),
    ]);
    expect(low.totalPoints, 6);

    final high = MeldSearch.findOptimalMelds([
      natural(110, 12, SpanishSuit.espadas),
      natural(111, 13, SpanishSuit.espadas),
      natural(112, 1, SpanishSuit.espadas),
    ]);
    expect(high.totalPoints, 31);
  });

  test('supports Joker-assisted groups and straights', () {
    final group = MeldSearch.findOptimalMelds([
      natural(120, 9, SpanishSuit.oros),
      natural(121, 9, SpanishSuit.copas),
      joker(122),
      joker(123),
    ]);
    expect(group.meldCount, 1);
    expect(group.totalPoints, 36);
    expect(group.melds.single.jokerAssignments[122]?.rank, 9);
    expect(group.melds.single.jokerAssignments[123]?.rank, 9);

    final run = MeldSearch.findOptimalMelds([
      natural(130, 5, SpanishSuit.bastos),
      natural(131, 7, SpanishSuit.bastos),
      joker(132),
    ]);
    expect(run.meldCount, 1);
    expect(run.totalPoints, 18);
    expect(run.melds.single.jokerAssignments[132]?.rank, 6);
  });

  test('supports multiple Jokers in a legal meld', () {
    final result = MeldSearch.findOptimalMelds([
      natural(140, 5, SpanishSuit.espadas),
      joker(141),
      joker(142),
    ]);
    expect(result.meldCount, 1);
    expect(result.melds.single.cards, hasLength(3));
    expect(result.melds.single.jokerAssignments.keys.toSet(), {141, 142});
    expect(result.totalPoints, greaterThan(0));
  });

  test('prefers the high-value Ace group interpretation over a straight', () {
    final ace = natural(186, 1, SpanishSuit.oros);
    final firstJoker = joker(187, deck: CardDeck.red);
    final secondJoker = joker(188, deck: CardDeck.blue);
    final cards = [ace, firstJoker, secondJoker];

    final group = MeldSearch.findOptimalMelds(cards);
    final selectedMeld = group.melds.single;
    final runResolution = RabinoRules.resolveRunMeld(Meld(cards: cards));
    final lowRun = Meld(
      cards: cards,
      jokerAssignments: runResolution.jokerAssignments,
    );

    expect(group.meldCount, 1);
    expect(group.totalPoints, 33);
    expect(selectedMeld.points, 33);
    expect(
      RabinoRules.groupMeldPoints(Meld(
        cards: selectedMeld.cards,
        jokerAssignments: selectedMeld.jokerAssignments,
      )),
      33,
    );
    expect(runResolution.type, RabinoMeldValidation.validRun);
    expect(RabinoRules.meldPoints(lowRun), 6);
    expect(selectedMeld.jokerAssignments.values.map((a) => a.rank),
        everyElement(1));
  });

  test('finds opening combinations at and above exactly 51 points', () {
    final exact = MeldSearch.findOpening([
      natural(150, 10, SpanishSuit.oros),
      natural(151, 11, SpanishSuit.oros),
      natural(152, 12, SpanishSuit.oros),
      natural(153, 13, SpanishSuit.oros),
      natural(154, 1, SpanishSuit.oros),
    ]);
    expect(exact.openingPossible, isTrue);
    expect(exact.totalPoints, 51);

    final above = MeldSearch.findOpening([
      natural(160, 9, SpanishSuit.copas),
      natural(161, 10, SpanishSuit.copas),
      natural(162, 11, SpanishSuit.copas),
      natural(163, 12, SpanishSuit.copas),
      natural(164, 13, SpanishSuit.copas),
      natural(165, 1, SpanishSuit.copas),
    ]);
    expect(above.openingPossible, isTrue);
    expect(above.totalPoints, greaterThan(51));
  });

  test('opening search first maximizes the number of qualifying melds', () {
    final result = MeldSearch.findOpening([
      natural(166, 9, SpanishSuit.oros),
      natural(167, 9, SpanishSuit.copas),
      natural(168, 9, SpanishSuit.espadas),
      natural(169, 10, SpanishSuit.bastos),
      natural(174, 11, SpanishSuit.bastos),
      natural(175, 12, SpanishSuit.bastos),
    ]);
    expect(result.openingPossible, isTrue);
    expect(result.meldCount, 2);
    expect(result.totalPoints, 57);
  });

  test('residual pair counting respects low and high Ace completions', () {
    final low = MeldSearch.findOptimalMelds([
      natural(176, 1, SpanishSuit.oros),
      natural(177, 3, SpanishSuit.oros),
    ]);
    final high = MeldSearch.findOptimalMelds([
      natural(178, 12, SpanishSuit.copas),
      natural(179, 1, SpanishSuit.copas),
    ]);
    final gap = MeldSearch.findOptimalMelds([
      natural(186, 11, SpanishSuit.bastos),
      natural(187, 1, SpanishSuit.bastos),
    ]);
    expect(low.remainingNaturalPairCount, 1);
    expect(high.remainingNaturalPairCount, 1);
    expect(gap.remainingNaturalPairCount, 0);
  });

  test('reports impossible opening explicitly', () {
    final cards = [
      natural(170, 13, SpanishSuit.oros),
      natural(171, 13, SpanishSuit.copas),
      natural(172, 13, SpanishSuit.espadas),
      natural(173, 2, SpanishSuit.bastos),
    ];
    final result = MeldSearch.findOpening(cards);
    expect(result.openingPossible, isFalse);
    expect(result.melds, isEmpty);
    expect(result.remainingCards.map((card) => card.id), [170, 171, 172, 173]);
  });

  test('opening search can choose fewer melds than general search', () {
    final cards = [
      natural(180, 10, SpanishSuit.oros),
      natural(181, 2, SpanishSuit.espadas),
      joker(182),
      joker(183),
      joker(184),
      joker(185),
    ];
    final general = MeldSearch.findOptimalMelds(cards);
    final opening = MeldSearch.findOpening(cards);

    expect(general.meldCount, 2);
    expect(general.totalPoints, lessThan(51));
    expect(opening.openingPossible, isTrue);
    expect(opening.meldCount, 1);
    expect(opening.totalPoints, 51);
  });

  test('search does not mutate input and is deterministic across input order', () {
    final cards = [
      natural(190, 8, SpanishSuit.oros),
      natural(191, 8, SpanishSuit.copas),
      natural(192, 8, SpanishSuit.bastos),
      natural(193, 8, SpanishSuit.espadas),
      natural(194, 7, SpanishSuit.oros),
      natural(195, 9, SpanishSuit.oros),
    ];
    final before = List<CardModel>.of(cards);
    final first = MeldSearch.findOptimalMelds(cards);
    final second = MeldSearch.findOptimalMelds(cards.reversed);

    expect(cards, before);
    expect(signature(first), signature(second));
  });

  test('compact hands agree with an independent meld-count check', () {
    final cards = [
      natural(200, 7, SpanishSuit.oros),
      natural(201, 7, SpanishSuit.copas),
      natural(202, 7, SpanishSuit.bastos),
      natural(203, 7, SpanishSuit.espadas),
      natural(204, 5, SpanishSuit.oros),
      natural(205, 6, SpanishSuit.oros),
    ];
    final result = MeldSearch.findOptimalMelds(cards);

    // At most two melds can be disjoint; this hand contains a group and a run.
    expect(result.meldCount, 2);
    expect(result.totalPoints, 39);
  });
}
