import '../models/card.dart';
import '../models/meld.dart';
import '../rules/rabino_rules.dart';

sealed class MeldDisplayItem {
  const MeldDisplayItem();
}

final class MeldDisplayCard extends MeldDisplayItem {
  final int cardIndex;
  final CardModel card;

  const MeldDisplayCard({required this.cardIndex, required this.card});
}

final class MeldDisplayHiddenSpan extends MeldDisplayItem {
  final int startIndex;
  final int endIndex;
  final int count;

  const MeldDisplayHiddenSpan({
    required this.startIndex,
    required this.endIndex,
    int? hiddenCount,
  }) : count = hiddenCount ?? (endIndex - startIndex + 1);
}

final class MeldDisplayProjection {
  final List<MeldDisplayItem> items;
  final double cardExtent;
  final double exposedExtent;

  const MeldDisplayProjection({
    required this.items,
    required this.cardExtent,
    required this.exposedExtent,
  });

  int get displayItemCount => items.length;

  double get extent => displayItemCount == 0
      ? 0
      : cardExtent + (displayItemCount - 1) * exposedExtent;

  double get height => extent;
}

MeldDisplayProjection projectMeldForDisplay({
  required Meld meld,
  required bool compressionEnabled,
  required double availableExtent,
  required double cardExtent,
  required double exposedExtent,
  bool reverseRun = false,
}) {
  var orderedCards = meld.cards;
  var validation = RabinoRules.validateMeld(meld);
  if (validation.type == RabinoMeldValidation.invalid) {
    final arrangement = RabinoRules.arrangeNewMeld(meld.cards);
    if (arrangement.isUnique) {
      final candidate = Meld(
        cards: arrangement.cards,
        jokerAssignments: meld.jokerAssignments.isEmpty
            ? arrangement.jokerAssignments
            : meld.jokerAssignments,
      );
      final candidateValidation = RabinoRules.validateMeld(candidate);
      if (candidateValidation.type == RabinoMeldValidation.validRun) {
        orderedCards = candidate.cards;
        validation = candidateValidation;
      }
    }
  }
  final originalIndexes = <int, int>{
    for (var index = 0; index < meld.cards.length; index++) meld.cards[index].id: index,
  };
  final displayIndexes = orderedCards.map((card) => originalIndexes[card.id]!).toList();
  if (validation.type == RabinoMeldValidation.validRun) {
    final representedRanks = [
      for (final card in orderedCards)
        card.isJoker
            ? validation.jokerAssignments[card.id]?.rank
            : card.rank,
    ];
    final displayRankByCardId = <int, int>{};
    for (var index = 0; index < orderedCards.length; index++) {
      final rank = representedRanks[index] ?? -1;
      final previousRank = index == 0 ? null : representedRanks[index - 1];
      final nextRank = index + 1 == representedRanks.length
          ? null
          : representedRanks[index + 1];
      final aceIsHigh = rank == 1 &&
          (previousRank == 13 || nextRank == 13);
      displayRankByCardId[orderedCards[index].id] = aceIsHigh ? 14 : rank;
    }

    displayIndexes.sort((first, second) {
      final firstRank = displayRankByCardId[meld.cards[first].id] ?? -1;
      final secondRank = displayRankByCardId[meld.cards[second].id] ?? -1;
      final byRank = secondRank.compareTo(firstRank);
      return byRank != 0
          ? byRank
          : meld.cards[first].id.compareTo(meld.cards[second].id);
    });
    if (reverseRun) {
      displayIndexes.setAll(0, displayIndexes.reversed.toList());
    }
  }

  if (!compressionEnabled ||
      meld.cards.length < 2 ||
      _fullExtent(meld.cards.length, cardExtent, exposedExtent) <=
          availableExtent ||
      validation.type != RabinoMeldValidation.validRun) {
    return _projectionForIndexes(
      meld,
      displayIndexes,
      {for (var index = 0; index < displayIndexes.length; index++) index},
      cardExtent,
      exposedExtent,
    );
  }

  final protected = <int>{0, displayIndexes.length - 1};
  for (var index = 0; index < displayIndexes.length; index++) {
      if (!meld.cards[displayIndexes[index]].isJoker) continue;
    if (index > 0) protected.add(index - 1);
    protected.add(index);
    if (index + 1 < meld.cards.length) protected.add(index + 1);
  }

  return _projectionForIndexes(
    meld,
    displayIndexes,
    protected,
    cardExtent,
    exposedExtent,
  );
}

double _fullExtent(int count, double cardExtent, double exposedExtent) =>
    cardExtent + (count - 1) * exposedExtent;

MeldDisplayProjection _projectionForIndexes(
  Meld meld,
  List<int> displayIndexes,
  Set<int> visiblePositions,
  double cardExtent,
  double exposedExtent,
) {
  final items = <MeldDisplayItem>[];
  var index = 0;
  while (index < displayIndexes.length) {
    if (visiblePositions.contains(index)) {
      final cardIndex = displayIndexes[index];
      items.add(MeldDisplayCard(cardIndex: cardIndex, card: meld.cards[cardIndex]));
      index++;
      continue;
    }

    final start = index;
    while (index < displayIndexes.length && !visiblePositions.contains(index)) {
      index++;
    }
    final end = index - 1;
    if (start == end) {
      final cardIndex = displayIndexes[start];
      items.add(MeldDisplayCard(cardIndex: cardIndex, card: meld.cards[cardIndex]));
    } else {
      items.add(MeldDisplayHiddenSpan(
        startIndex: start,
        endIndex: end,
        hiddenCount: end - start + 1,
      ));
    }
  }
  return MeldDisplayProjection(
    items: List.unmodifiable(items),
    cardExtent: cardExtent,
    exposedExtent: exposedExtent,
  );
}
