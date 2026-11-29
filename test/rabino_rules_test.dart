import 'package:flutter_test/flutter_test.dart';

import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/rules/rabino_rules.dart';

CardModel card(int id, int rank, SpanishSuit suit) =>
    CardModel(id: id, rank: rank, suit: suit);

Meld run(List<int> ranks, {SpanishSuit suit = SpanishSuit.bastos}) {
  return Meld(
    cards: [
      for (int index = 0; index < ranks.length; index++)
        card(index, ranks[index], suit),
    ],
  );
}

CardModel joker(int id) => CardModel(id: id, isJoker: true);

void main() {
  test('accepts ascending and descending runs', () {
    expect(
      RabinoRules.validateMeld(run([5, 6, 7])).type,
      RabinoMeldValidation.validRun,
    );
    expect(
      RabinoRules.validateMeld(run([7, 6, 5])).type,
      RabinoMeldValidation.validRun,
    );
  });

  test('accepts ace-low and ace-high runs in both directions', () {
    expect(RabinoRules.validateMeld(run([1, 2, 3])).isValid, isTrue);
    expect(RabinoRules.validateMeld(run([3, 2, 1])).isValid, isTrue);
    expect(RabinoRules.validateMeld(run([12, 13, 1])).isValid, isTrue);
    expect(RabinoRules.validateMeld(run([1, 13, 12])).isValid, isTrue);
    expect(RabinoRules.validateMeld(run([10, 11, 12, 13, 1])).isValid, isTrue);
    expect(RabinoRules.validateMeld(run([1, 13, 12, 11, 10])).isValid, isTrue);
  });

  test('rejects incorrectly ordered and wrapped runs', () {
    for (final ranks in [
      [7, 5, 6],
      [5, 7, 6],
      [13, 1, 2],
    ]) {
      expect(RabinoRules.validateMeld(run(ranks)).type,
          RabinoMeldValidation.invalid);
    }
  });

  test('rejects runs with mixed suits, gaps, or repeated ranks', () {
    expect(
      RabinoRules.validateMeld(
        Meld(cards: [
          card(0, 5, SpanishSuit.bastos),
          card(1, 6, SpanishSuit.copas),
          card(2, 7, SpanishSuit.bastos),
        ]),
      ).type,
      RabinoMeldValidation.invalid,
    );
    expect(RabinoRules.validateMeld(run([5, 7, 8])).isValid, isFalse);
    expect(RabinoRules.validateMeld(run([5, 6, 6])).isValid, isFalse);
  });

  test('accepts groups of three and four in any order', () {
    expect(
      RabinoRules.validateMeld(
        Meld(cards: [
          card(0, 9, SpanishSuit.bastos),
          card(1, 9, SpanishSuit.oros),
          card(2, 9, SpanishSuit.copas),
        ]),
      ).type,
      RabinoMeldValidation.validGroup,
    );
    expect(
      RabinoRules.validateMeld(
        Meld(cards: [
          card(0, 9, SpanishSuit.espadas),
          card(1, 9, SpanishSuit.bastos),
          card(2, 9, SpanishSuit.oros),
          card(3, 9, SpanishSuit.copas),
        ]),
      ).type,
      RabinoMeldValidation.validGroup,
    );
  });

  test('rejects duplicate suits and duplicate cards from two decks', () {
    final duplicateCards = Meld(cards: [
      card(0, 9, SpanishSuit.bastos),
      card(1, 9, SpanishSuit.bastos),
      card(2, 9, SpanishSuit.copas),
    ]);
    expect(
      RabinoRules.validateMeld(duplicateCards).type,
      RabinoMeldValidation.invalid,
    );
  });

  test('rejects too few cards and resolves joker runs', () {
    expect(
      RabinoRules.validateMeld(Meld(cards: [card(0, 5, SpanishSuit.bastos)])).type,
      RabinoMeldValidation.invalid,
    );
    final result = RabinoRules.validateMeld(
        Meld(cards: [
          card(0, 5, SpanishSuit.bastos),
          const CardModel(id: 1, isJoker: true),
          card(2, 7, SpanishSuit.bastos),
        ]),
      );
    expect(result.type, RabinoMeldValidation.validRun);
    expect(result.jokerAssignments[1]!.rank, 6);
  });

  test('does not modify the original cards or their order', () {
    final cards = [
      card(0, 9, SpanishSuit.oros),
      card(1, 9, SpanishSuit.bastos),
      card(2, 9, SpanishSuit.copas),
    ];
    final original = List<CardModel>.of(cards);

    RabinoRules.validateMeld(Meld(cards: cards));

    expect(cards, orderedEquals(original));
  });

  test('calculates points for natural runs and groups', () {
    expect(RabinoRules.meldPoints(run([3, 2, 1])), 6);
    expect(RabinoRules.meldPoints(run([1, 13, 12])), 31);
    expect(
      RabinoRules.meldPoints(
        run([1, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1]),
      ),
      96,
    );
    expect(
      RabinoRules.meldPoints(Meld(cards: [
        card(0, 7, SpanishSuit.bastos),
        card(1, 7, SpanishSuit.copas),
        card(2, 7, SpanishSuit.oros),
      ])),
      21,
    );
    expect(
      RabinoRules.meldPoints(Meld(cards: [
        card(0, 1, SpanishSuit.bastos),
        card(1, 1, SpanishSuit.copas),
        card(2, 1, SpanishSuit.oros),
      ])),
      33,
    );
  });

  test('calculates assigned Joker values, totals, and opening thresholds', () {
    final jokerRun = Meld(
      cards: [card(0, 7, SpanishSuit.bastos), joker(1), card(2, 5, SpanishSuit.bastos)],
      jokerAssignments: {
        1: const JokerAssignment(
          jokerId: 1,
          rank: 6,
          suit: SpanishSuit.bastos,
        ),
      },
    );
    final faceJoker = Meld(
      cards: [card(3, 11, SpanishSuit.oros), card(4, 12, SpanishSuit.oros), joker(5)],
      jokerAssignments: {
        5: const JokerAssignment(jokerId: 5, rank: 13, suit: SpanishSuit.oros),
      },
    );
    final lowAceJoker = Meld(
      cards: [card(6, 3, SpanishSuit.copas), card(7, 2, SpanishSuit.copas), joker(8)],
      jokerAssignments: {
        8: const JokerAssignment(jokerId: 8, rank: 1, suit: SpanishSuit.copas),
      },
    );
    final highAceJoker = Meld(
      cards: [joker(11), card(9, 13, SpanishSuit.espadas), card(10, 12, SpanishSuit.espadas)],
      jokerAssignments: {
        11: const JokerAssignment(jokerId: 11, rank: 1, suit: SpanishSuit.espadas),
      },
    );

    expect(RabinoRules.meldPoints(jokerRun), 18);
    expect(RabinoRules.meldPoints(faceJoker), 30);
    expect(RabinoRules.meldPoints(lowAceJoker), 6);
    expect(RabinoRules.meldPoints(highAceJoker), 31);
    expect(
      RabinoRules.meldPoints(
        Meld(
          cards: [card(12, 7, SpanishSuit.bastos), joker(13), joker(14), card(15, 4, SpanishSuit.bastos)],
          jokerAssignments: {
            13: const JokerAssignment(jokerId: 13, rank: 6, suit: SpanishSuit.bastos),
            14: const JokerAssignment(jokerId: 14, rank: 5, suit: SpanishSuit.bastos),
          },
        ),
      ),
      22,
    );
    expect(
      RabinoRules.meldPoints(
        Meld(cards: [
          const CardModel(id: 16, rank: 7, suit: SpanishSuit.bastos, deck: CardDeck.red),
          const CardModel(id: 17, rank: 7, suit: SpanishSuit.copas, deck: CardDeck.blue),
          const CardModel(id: 18, rank: 7, suit: SpanishSuit.oros, deck: CardDeck.red),
        ]),
      ),
      21,
    );
    expect(RabinoRules.totalMeldPoints([run([10, 11, 12, 13, 1]), run([7, 6, 5, 4, 3, 2])]), 78);
    expect(RabinoRules.totalMeldPoints([run([7, 6, 5, 4, 3, 2])]), 27);
    expect(
      RabinoRules.totalMeldPoints([
        Meld(cards: [
          card(20, 8, SpanishSuit.bastos),
          card(21, 8, SpanishSuit.copas),
          card(22, 8, SpanishSuit.oros),
        ]),
        run([5, 4, 3, 2, 1]),
        Meld(cards: [
          card(30, 4, SpanishSuit.bastos),
          card(31, 4, SpanishSuit.copas),
          card(32, 4, SpanishSuit.oros),
        ]),
      ]),
      51,
    );
    expect(
      RabinoRules.totalMeldPoints([
        Meld(cards: [
          card(40, 8, SpanishSuit.bastos),
          card(41, 8, SpanishSuit.copas),
          card(42, 8, SpanishSuit.oros),
        ]),
        run([5, 4, 3, 2]),
        Meld(cards: [
          card(50, 4, SpanishSuit.bastos),
          card(51, 4, SpanishSuit.copas),
          card(52, 4, SpanishSuit.oros),
        ]),
      ]),
      50,
    );
    expect(
      RabinoRules.totalMeldPoints([
        run([10, 11, 12, 13, 1]),
        run([7, 6, 5, 4, 3, 2, 1]),
      ]),
      greaterThan(51),
    );
  });

  test('rejects invalid or incomplete point contexts', () {
    expect(RabinoRules.meldPoints(run([5, 7, 6])), isNull);
    expect(
      RabinoRules.meldPoints(Meld(cards: [
        card(0, 7, SpanishSuit.bastos),
        joker(1),
        card(2, 5, SpanishSuit.bastos),
      ])),
      isNull,
    );
    expect(
      RabinoRules.meldPoints(Meld(
        cards: [card(0, 7, SpanishSuit.bastos), joker(1), card(2, 5, SpanishSuit.bastos)],
        jokerAssignments: {
          1: const JokerAssignment(jokerId: 1, rank: 7, suit: SpanishSuit.bastos),
        },
      )),
      isNull,
    );
    expect(
      RabinoRules.meldPoints(Meld(cards: [
        card(0, 7, SpanishSuit.bastos),
        card(1, 7, SpanishSuit.bastos),
        card(2, 7, SpanishSuit.copas),
      ])),
      isNull,
    );
  });

  test('resolves the required joker run positions', () {
    final cases = <List<CardModel>>[
      [card(1, 5, SpanishSuit.bastos), joker(2), card(3, 3, SpanishSuit.bastos)],
      [card(4, 6, SpanishSuit.bastos), joker(5), joker(6), card(7, 3, SpanishSuit.bastos)],
      [card(8, 9, SpanishSuit.bastos), card(9, 8, SpanishSuit.bastos), joker(10), card(11, 6, SpanishSuit.bastos)],
      [joker(12), card(13, 6, SpanishSuit.bastos), card(14, 5, SpanishSuit.bastos)],
    ];
    expect(RabinoRules.validateMeld(Meld(cards: cases[0])).jokerAssignments[2]!.rank, 4);
    expect(RabinoRules.validateMeld(Meld(cards: cases[1])).jokerAssignments[5]!.rank, 5);
    expect(RabinoRules.validateMeld(Meld(cards: cases[1])).jokerAssignments[6]!.rank, 4);
    expect(RabinoRules.validateMeld(Meld(cards: cases[2])).jokerAssignments[10]!.rank, 7);
    expect(RabinoRules.validateMeld(Meld(cards: cases[3])).jokerAssignments[12]!.rank, 7);
  });

  test('resolves ace-high joker runs in both directions', () {
    final ascending = Meld(cards: [
      card(20, 12, SpanishSuit.oros),
      card(21, 13, SpanishSuit.oros),
      joker(22),
    ]);
    final descending = Meld(cards: [
      joker(23),
      card(24, 13, SpanishSuit.oros),
      card(25, 12, SpanishSuit.oros),
      card(26, 11, SpanishSuit.oros),
    ]);
    expect(RabinoRules.validateMeld(ascending).isValid, isTrue);
    expect(RabinoRules.validateMeld(ascending).jokerAssignments[22]!.rank, 1);
    expect(RabinoRules.validateMeld(descending).isValid, isTrue);
    expect(RabinoRules.validateMeld(descending).jokerAssignments[23]!.rank, 1);
  });

  test('rejects joker gaps, mixed suits, wrapping and all-joker melds', () {
    expect(RabinoRules.validateMeld(Meld(cards: [
      card(30, 6, SpanishSuit.bastos), joker(31), card(32, 3, SpanishSuit.bastos),
    ])).isValid, isFalse);
    expect(RabinoRules.validateMeld(Meld(cards: [
      card(33, 5, SpanishSuit.bastos), joker(34), card(35, 7, SpanishSuit.copas),
    ])).isValid, isFalse);
    expect(RabinoRules.validateMeld(Meld(cards: [
      card(36, 13, SpanishSuit.bastos), joker(37), card(38, 2, SpanishSuit.bastos),
    ])).isValid, isFalse);
    expect(RabinoRules.validateMeld(Meld(cards: [joker(39), joker(40), joker(41)])).isValid, isFalse);
  });

  test('resolves joker groups and leaves ambiguous suits unresolved', () {
    final group = Meld(cards: [
      card(50, 12, SpanishSuit.oros),
      card(51, 12, SpanishSuit.espadas),
      joker(52),
    ]);
    final result = RabinoRules.validateMeld(group);
    expect(result.type, RabinoMeldValidation.validGroup);
    expect(result.jokerAssignments[52]!.rank, 12);
    expect(result.jokerAssignments[52]!.suit, isNull);
    final refined = RabinoRules.resolveMeld(
      Meld(cards: [
        card(50, 12, SpanishSuit.oros),
        card(51, 12, SpanishSuit.espadas),
        card(56, 12, SpanishSuit.copas),
        joker(52),
      ]),
      existingAssignments: result.jokerAssignments,
    );
    expect(refined.jokerAssignments[52]!.suit, SpanishSuit.bastos);

    final duplicateSuit = Meld(cards: [
      card(53, 9, SpanishSuit.oros),
      card(54, 9, SpanishSuit.oros),
      joker(55),
    ]);
    expect(RabinoRules.validateMeld(duplicateSuit).isValid, isFalse);
  });

  test('discovers canonical arrangements for new runs', () {
    final cards = [
      card(60, 6, SpanishSuit.bastos),
      card(61, 4, SpanishSuit.bastos),
      card(62, 5, SpanishSuit.bastos),
    ];
    final result = RabinoRules.arrangeNewMeld(cards);
    expect(result.status, MeldArrangementStatus.unique);
    expect(result.cards.map((card) => card.rank), [6, 5, 4]);
    expect(result.cards.map((card) => card.id), [60, 62, 61]);
  });

  test('rejects ambiguous full ace boundary unless order expresses intent', () {
    final ranks = [1, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2];
    final scrambled = [
      for (int index = 0; index < ranks.length; index++)
        card(70 + index, ranks[(index * 5) % ranks.length], SpanishSuit.oros),
    ];
    expect(
      RabinoRules.arrangeNewMeld(scrambled).status,
      MeldArrangementStatus.ambiguous,
    );
  });

  test('automatically arranges a uniquely positioned joker', () {
    final jokerCard = joker(90);
    final result = RabinoRules.arrangeNewMeld([
      jokerCard,
      card(91, 7, SpanishSuit.copas),
      card(92, 5, SpanishSuit.copas),
    ]);
    expect(result.status, MeldArrangementStatus.unique);
    expect(result.cards.map((card) => card.id), [91, 90, 92]);
    expect(result.jokerAssignments[90]!.rank, 6);
  });

  test('preserves explicit ascending joker-run intent before canonicalising', () {
    final result = RabinoRules.arrangeNewMeld([
      card(93, 5, SpanishSuit.bastos),
      card(94, 6, SpanishSuit.bastos),
      joker(95),
    ]);
    expect(result.status, MeldArrangementStatus.unique);
    expect(result.cards.map((card) => card.id), [95, 94, 93]);
    expect(result.jokerAssignments[95]!.rank, 7);
    expect(result.jokerAssignments[95]!.suit, SpanishSuit.bastos);
  });

  test('rejects an ambiguous joker arrangement but accepts explicit orders', () {
    final ambiguous = RabinoRules.arrangeNewMeld([
      card(100, 7, SpanishSuit.espadas),
      joker(101),
      card(102, 6, SpanishSuit.espadas),
    ]);
    expect(ambiguous.status, MeldArrangementStatus.ambiguous);

    expect(RabinoRules.arrangeNewMeld([
      joker(103),
      card(104, 7, SpanishSuit.espadas),
      card(105, 6, SpanishSuit.espadas),
    ]).isUnique, isTrue);
    expect(RabinoRules.arrangeNewMeld([
      card(106, 7, SpanishSuit.espadas),
      card(107, 6, SpanishSuit.espadas),
      joker(108),
    ]).isUnique, isTrue);
  });

  test('canonicalises Q-A-K as the unique ace-high run', () {
    final queen = card(110, 12, SpanishSuit.oros);
    final ace = card(111, 1, SpanishSuit.oros);
    final king = card(112, 13, SpanishSuit.oros);
    final result = RabinoRules.arrangeNewMeld([queen, ace, king]);

    expect(result.status, MeldArrangementStatus.unique);
    expect(result.cards.map((card) => card.id), [111, 112, 110]);
  });

  test('canonicalises an internal joker in an ace-high run', () {
    final physicalJoker = joker(120);
    final result = RabinoRules.arrangeNewMeld([
      physicalJoker,
      card(121, 1, SpanishSuit.bastos),
      card(122, 13, SpanishSuit.bastos),
      card(123, 11, SpanishSuit.bastos),
      card(124, 10, SpanishSuit.bastos),
    ]);

    expect(result.status, MeldArrangementStatus.unique);
    expect(result.cards.map((card) => card.id), [121, 122, 120, 123, 124]);
    expect(result.jokerAssignments[120]!.rank, 12);
    expect(result.jokerAssignments[120]!.suit, SpanishSuit.bastos);
  });

  test('full Ace-to-Ace new meld is unique with one Joker', () {
    final result = RabinoRules.arrangeNewMeld([
      joker(130),
      for (int rank = 12; rank >= 1; rank--)
        card(130 + rank, rank, SpanishSuit.bastos),
    ]);

    expect(result.status, MeldArrangementStatus.unique);
    expect(result.cards.first.id, 130);
    expect(result.jokerAssignments[130]!.rank, 13);
  });

  test('full Ace-to-Ace new meld is unique with two Jokers', () {
    final result = RabinoRules.arrangeNewMeld([
      joker(150),
      joker(152),
      for (int rank = 12; rank >= 1; rank--)
        card(300 + rank, rank, SpanishSuit.bastos),
    ]);

    expect(result.status, MeldArrangementStatus.unique);
    expect(result.jokerAssignments[150]!.rank, 1);
    expect(result.jokerAssignments[152]!.rank, 13);
  });

  test('interchangeable new Jokers do not create false ambiguity', () {
    final cards = [
      joker(106),
      joker(104),
      card(96, 6, SpanishSuit.oros),
      card(42, 4, SpanishSuit.oros),
      card(93, 3, SpanishSuit.oros),
      card(91, 1, SpanishSuit.oros),
    ];
    final result = RabinoRules.arrangeNewMeld(cards);

    expect(result.status, MeldArrangementStatus.unique);
    expect(result.cards.map((card) => card.rank), [6, null, 4, 3, null, 1]);
    expect(result.cards[0].id, 96);
    expect(result.cards[0].suit, SpanishSuit.oros);
    expect(result.cards[1].isJoker, isTrue);
    expect(result.cards[1].suit, isNull);
    expect(result.cards[4].isJoker, isTrue);
    expect(result.cards[4].suit, isNull);
    expect(result.cards[5].id, 91);
    expect(result.jokerAssignments[result.cards[1].id]!.rank, 5);
    expect(result.jokerAssignments[result.cards[1].id]!.suit,
        SpanishSuit.oros);
    expect(result.jokerAssignments[result.cards[4].id]!.rank, 2);
    expect(result.jokerAssignments[result.cards[4].id]!.suit,
        SpanishSuit.oros);
    expect(result.cards.where((card) => card.id == 106), hasLength(1));
    expect(result.cards.where((card) => card.id == 104), hasLength(1));
    expect(result.jokerAssignments.keys, containsAll(<int>[106, 104]));
    expect(result.jokerAssignments, hasLength(2));
  });

  test('reversing interchangeable Joker input remains unique', () {
    final result = RabinoRules.arrangeNewMeld([
      joker(104),
      joker(106),
      card(96, 6, SpanishSuit.oros),
      card(42, 4, SpanishSuit.oros),
      card(93, 3, SpanishSuit.oros),
      card(91, 1, SpanishSuit.oros),
    ]);

    expect(result.status, MeldArrangementStatus.unique);
    expect(result.cards.map((card) => card.rank), [6, null, 4, 3, null, 1]);
    expect(result.cards[0].id, 96);
    expect(result.cards[0].suit, SpanishSuit.oros);
    expect(result.cards[1].isJoker, isTrue);
    expect(result.cards[1].suit, isNull);
    expect(result.cards[4].isJoker, isTrue);
    expect(result.cards[4].suit, isNull);
    expect(result.cards[5].id, 91);
    expect(result.jokerAssignments[result.cards[1].id]!.rank, 5);
    expect(result.jokerAssignments[result.cards[1].id]!.suit,
        SpanishSuit.oros);
    expect(result.jokerAssignments[result.cards[4].id]!.rank, 2);
    expect(result.jokerAssignments[result.cards[4].id]!.suit,
        SpanishSuit.oros);
    expect(result.cards.where((card) => card.id == 106), hasLength(1));
    expect(result.cards.where((card) => card.id == 104), hasLength(1));
    expect(result.jokerAssignments.keys, containsAll(<int>[106, 104]));
    expect(result.jokerAssignments, hasLength(2));
  });

  test('complete natural Ace-to-Ace new meld is unique', () {
    final result = RabinoRules.arrangeNewMeld([
      card(170, 1, SpanishSuit.bastos),
      for (int rank = 13; rank >= 2; rank--)
        card(170 + rank, rank, SpanishSuit.bastos),
      card(190, 1, SpanishSuit.bastos),
    ]);

    expect(result.status, MeldArrangementStatus.unique);
  });
}
