import '../models/card.dart';
import '../models/meld.dart';
import '../models/spanish_suit.dart';
import 'rabino_rules.dart';

/// A legal meld found by [MeldSearch].
class MeldSearchMeld {
  final List<CardModel> cards;
  final Map<int, JokerAssignment> jokerAssignments;
  final int points;

  MeldSearchMeld({
    required Iterable<CardModel> cards,
    required Map<int, JokerAssignment> jokerAssignments,
    required this.points,
  })  : cards = List.unmodifiable(cards),
        jokerAssignments = Map.unmodifiable(jokerAssignments);
}

/// The selected meld combination and the cards left outside those melds.
///
/// [openingPossible] is null for a general search, true for a qualifying
/// opening search, and false when no 51-point opening exists.
class MeldSearchResult {
  final List<MeldSearchMeld> melds;
  final List<CardModel> remainingCards;
  final int totalPoints;
  final int remainingNaturalPairCount;
  final bool? openingPossible;

  MeldSearchResult._({
    required Iterable<MeldSearchMeld> melds,
    required Iterable<CardModel> remainingCards,
    required this.totalPoints,
    required this.remainingNaturalPairCount,
    required this.openingPossible,
  })  : melds = List.unmodifiable(melds),
        remainingCards = List.unmodifiable(remainingCards);

  int get meldCount => melds.length;
}

/// Deterministically finds an optimal, non-overlapping set of new melds.
///
/// Cards are treated as physical objects by ID. If an input contains the same
/// ID more than once, only one stable representative is searched. Search
/// results are ordered by canonical card ID/rank/suit order, not input order.
///
/// The search is exact and has exponential worst-case time and memoized state
/// space. It does not impose a hand-size cutoff or return an approximate
/// result. Residual natural pairs count each unordered pair once when the two
/// cards could be completed into a legal group or straight by one natural
/// card; a card that belongs to multiple pairs contributes to each pair.
class MeldSearch {
  const MeldSearch._();

  /// Whether two distinct natural physical cards can be completed into a
  /// legal natural group or run by adding one natural card.
  static bool naturalCardsFormUsefulPair(CardModel first, CardModel second) {
    if (first.id == second.id || first.isJoker || second.isJoker) return false;
    return _canCompleteNaturalPair(first, second);
  }

  /// Maximizes meld count, then points, then useful pairs left in hand.
  static MeldSearchResult findOptimalMelds(Iterable<CardModel> input) =>
      _find(input, requireOpening: false);

  /// Finds the best combination that reaches 51 opening points.
  ///
  /// If no combination reaches 51, returns [MeldSearchResult] with
  /// [MeldSearchResult.openingPossible] false, no melds, and all unique input
  /// cards left in [MeldSearchResult.remainingCards]. [pointsAlreadyCommitted]
  /// lets an opening interrupted after one or more melds resume using the
  /// points already recorded by the player. [totalPoints] remains the points
  /// contributed by this search only.
  static MeldSearchResult findOpening(
    Iterable<CardModel> input, {
    int pointsAlreadyCommitted = 0,
  }) =>
      _find(
        input,
        requireOpening: true,
        pointsAlreadyCommitted: pointsAlreadyCommitted,
      );

  static MeldSearchResult _find(
    Iterable<CardModel> input, {
    required bool requireOpening,
    int pointsAlreadyCommitted = 0,
  }) {
    final cards = _canonicalUniqueCards(input);
    final candidates = _generateCandidates(cards);
    final candidatesByCard = List.generate(cards.length, (_) => <_Candidate>[]);
    for (final candidate in candidates) {
      for (final index in candidate.cardIndexes) {
        candidatesByCard[index].add(candidate);
      }
    }
    for (final options in candidatesByCard) {
      options.sort((a, b) => a.signature.compareTo(b.signature));
    }

    final pairCompatibility = _buildPairCompatibility(cards);
    final pairCountCache = <BigInt, int>{};
    int pairCount(BigInt mask) => pairCountCache.putIfAbsent(
          mask,
          () => _countPairs(mask, pairCompatibility),
        );

    final memo = <BigInt, List<_Solution>>{};
    List<_Solution> solve(BigInt available) {
      if (available == BigInt.zero) return [_Solution.empty()];
      final cached = memo[available];
      if (cached != null) return cached;

      var firstIndex = 0;
      while ((available & (BigInt.one << firstIndex)) == BigInt.zero) {
        firstIndex++;
      }
      final firstBit = BigInt.one << firstIndex;
      final frontier = <int, List<_Solution>>{};

      // Leaving the first card unused is necessary for globally optimal
      // combinations whose melds start at a later physical card.
      for (final tail in solve(available ^ firstBit)) {
        _keepBest(
          frontier,
          tail.withRemaining(tail.remainingMask | firstBit),
        );
      }

      for (final candidate in candidatesByCard[firstIndex]) {
        if ((candidate.mask & available) != candidate.mask) continue;
        for (final tail in solve(available ^ candidate.mask)) {
          _keepBest(
            frontier,
            tail.withCandidate(candidate),
          );
        }
      }

      final result = frontier.values.expand((solutions) => solutions).toList()
        ..sort((a, b) {
          final count = a.meldCount.compareTo(b.meldCount);
          if (count != 0) return count;
          final points = b.totalPoints.compareTo(a.totalPoints);
          return points != 0 ? points : a.signature.compareTo(b.signature);
        });
      memo[available] = result;
      return result;
    }

    final fullMask = (BigInt.one << cards.length) - BigInt.one;
    final frontier = solve(fullMask);
    _Solution? chosen;
    for (final solution in frontier) {
      if (requireOpening &&
          solution.totalPoints + pointsAlreadyCommitted < 51) {
        continue;
      }
      if (chosen == null || _compareSolutions(
            solution,
            chosen,
            pairCount,
          ) >
              0) {
        chosen = solution;
      }
    }

    if (chosen == null) {
      return MeldSearchResult._(
        melds: const [],
        remainingCards: cards,
        totalPoints: 0,
        remainingNaturalPairCount: pairCount(fullMask),
        openingPossible: requireOpening ? false : null,
      );
    }

    final orderedMelds = chosen.candidates.toList()
      ..sort((a, b) => a.signature.compareTo(b.signature));
    return MeldSearchResult._(
      melds: orderedMelds.map((candidate) => MeldSearchMeld(
            cards: candidate.meld.cards,
            jokerAssignments: candidate.meld.jokerAssignments,
            points: candidate.points,
          )),
      remainingCards: [
        for (var index = 0; index < cards.length; index++)
          if ((chosen.remainingMask & (BigInt.one << index)) != BigInt.zero)
            cards[index],
      ],
      totalPoints: chosen.totalPoints,
      remainingNaturalPairCount: pairCount(chosen.remainingMask),
      openingPossible: requireOpening ? true : null,
    );
  }

  static void _keepBest(
    Map<int, List<_Solution>> frontier,
    _Solution candidate,
  ) {
    final bucket = frontier.putIfAbsent(candidate.meldCount, () => []);
    if (bucket.isNotEmpty) {
      final bestPoints = bucket.first.totalPoints;
      if (candidate.totalPoints < bestPoints) return;
      if (candidate.totalPoints > bestPoints) bucket.clear();
    }

    // At equal meld count and points, keep all residual sets that are
    // incomparable by inclusion. A superset is always at least as good after
    // any outside cards are added, because useful-pair count is monotonic.
    for (var index = 0; index < bucket.length; index++) {
      final previous = bucket[index];
      final previousMask = previous.remainingMask;
      final candidateMask = candidate.remainingMask;
      if ((previousMask & candidateMask) == candidateMask) {
        if (previousMask != candidateMask ||
            previous.signature.compareTo(candidate.signature) <= 0) {
          return;
        }
        break;
      }
    }
    bucket.removeWhere((previous) =>
        (candidate.remainingMask & previous.remainingMask) ==
        previous.remainingMask);
    bucket.add(candidate);
  }

  static int _compareSolutions(
    _Solution first,
    _Solution second,
    int Function(BigInt) pairCount,
  ) {
    final count = first.meldCount.compareTo(second.meldCount);
    if (count != 0) return count;
    return _compareSameMeldCount(first, second, pairCount);
  }

  static int _compareSameMeldCount(
    _Solution first,
    _Solution second,
    int Function(BigInt) pairCount,
  ) {
    final points = first.totalPoints.compareTo(second.totalPoints);
    if (points != 0) return points;
    final pairs = pairCount(first.remainingMask)
        .compareTo(pairCount(second.remainingMask));
    if (pairs != 0) return pairs;
    // Stable final tie-break: lexicographically smaller physical-ID signature.
    return second.signature.compareTo(first.signature);
  }

  static List<CardModel> _canonicalUniqueCards(Iterable<CardModel> input) {
    final sorted = input.toList()..sort(_compareCards);
    final result = <CardModel>[];
    final ids = <int>{};
    for (final card in sorted) {
      if (ids.add(card.id)) result.add(card);
    }
    return result;
  }

  static int _compareCards(CardModel first, CardModel second) {
    var result = first.id.compareTo(second.id);
    if (result != 0) return result;
    result = first.isJoker == second.isJoker
        ? 0
        : (first.isJoker ? 1 : -1);
    if (result != 0) return result;
    result = (first.rank ?? 0).compareTo(second.rank ?? 0);
    if (result != 0) return result;
    result = (first.suit?.index ?? -1).compareTo(second.suit?.index ?? -1);
    if (result != 0) return result;
    return first.deck.index.compareTo(second.deck.index);
  }

  static List<_Candidate> _generateCandidates(List<CardModel> cards) {
    final candidatesBySignature = <String, _Candidate>{};

    // Runs only need cards of one suit plus Jokers. Avoid visiting global
    // hand subsets whose natural cards could never share a legal run.
    for (final suit in SpanishSuit.values) {
      final pool = cards
          .where((card) => card.isJoker || card.suit == suit)
          .toList();
      _enumerateSubsets(pool, 14, (subset) {
        if (subset.length < 3 || subset.every((card) => card.isJoker)) return;
        if (subset.any((card) => card.isJoker)) {
          _addJokerRunCandidates(
            subset,
            _indexesFor(subset, cards),
            candidatesBySignature,
          );
        } else {
          _addNaturalRunCandidate(
            subset,
            _indexesFor(subset, cards),
            candidatesBySignature,
          );
        }
      });
    }

    // Groups only need naturals of one rank and Jokers, and existing rules
    // cap groups at four cards.
    for (var rank = 1; rank <= 13; rank++) {
      final rankNaturals = cards
          .where((card) => !card.isJoker && card.rank == rank)
          .toList();
      if (rankNaturals.isEmpty) continue;
      final pool = [...rankNaturals, ...cards.where((card) => card.isJoker)];
      _enumerateSubsets(pool, 4, (subset) {
        if (subset.length < 3) return;
        _addGroupCandidate(
          subset,
          _indexesFor(subset, cards),
          candidatesBySignature,
        );
      });
    }

    final result = candidatesBySignature.values.toList()
      ..sort((a, b) => a.signature.compareTo(b.signature));
    return result;
  }

  static void _enumerateSubsets(
    List<CardModel> pool,
    int maximumSize,
    void Function(List<CardModel>) visitSubset,
  ) {
    final chosen = <CardModel>[];
    void visit(int nextIndex) {
      if (chosen.length >= 3) visitSubset(List.of(chosen));
      if (chosen.length == maximumSize) return;
      for (var index = nextIndex; index < pool.length; index++) {
        chosen.add(pool[index]);
        visit(index + 1);
        chosen.removeLast();
      }
    }

    visit(0);
  }

  static List<int> _indexesFor(List<CardModel> subset, List<CardModel> cards) {
    final ids = subset.map((card) => card.id).toSet();
    return [
      for (var index = 0; index < cards.length; index++)
        if (ids.contains(cards[index].id)) index,
    ];
  }

  static void _addGroupCandidate(
    List<CardModel> subset,
    List<int> indexes,
    Map<String, _Candidate> output,
  ) {
    if (subset.length > 4) return;
    final resolution = RabinoRules.resolveGroupMeld(Meld(cards: subset));
    if (!resolution.isValid) return;
    final meld = Meld(
      cards: subset,
      jokerAssignments: resolution.jokerAssignments,
    );
    _addCandidate(
      meld,
      indexes,
      output,
      pointsOverride: RabinoRules.groupMeldPoints(meld),
    );
  }

  static void _addNaturalRunCandidate(
    List<CardModel> subset,
    List<int> indexes,
    Map<String, _Candidate> output,
  ) {
    final arrangement = RabinoRules.arrangeNewMeld(subset);
    if (!arrangement.isUnique) return;
    final resolution = RabinoRules.resolveMeld(Meld(
      cards: arrangement.cards,
      jokerAssignments: arrangement.jokerAssignments,
    ));
    if (resolution.type != RabinoMeldValidation.validRun) return;
    _addCandidate(
      Meld(
        cards: arrangement.cards,
        jokerAssignments: resolution.jokerAssignments,
      ),
      indexes,
      output,
    );
  }

  static void _addJokerRunCandidates(
    List<CardModel> subset,
    List<int> indexes,
    Map<String, _Candidate> output,
  ) {
    final naturals = subset.where((card) => !card.isJoker).toList()
      ..sort((a, b) {
        final rank = (a.rank ?? 0).compareTo(b.rank ?? 0);
        return rank != 0 ? rank : a.id.compareTo(b.id);
      });
    if (naturals.isEmpty ||
        naturals.any((card) => card.rank == null) ||
        naturals.any((card) => card.suit != naturals.first.suit)) {
      return;
    }

    final naturalOrders = <List<CardModel>>[];
    void addOrder(List<CardModel> order) {
      final key = order.map((card) => card.id).join(',');
      if (!naturalOrders.any((existing) => existing.map((card) => card.id)
          .join(',') == key)) {
        naturalOrders.add(order);
      }
    }

    addOrder(List.of(naturals));
    if (naturals.any((card) => card.rank == 1)) {
      final highAceOrder = naturals.where((card) => card.rank != 1).toList()
        ..addAll(naturals.where((card) => card.rank == 1));
      addOrder(highAceOrder);
      final aces = naturals.where((card) => card.rank == 1).toList();
      if (aces.length == 2) {
        final interior = naturals.where((card) => card.rank != 1).toList();
        addOrder([aces.first, ...interior, aces.last]);
        addOrder([aces.last, ...interior, aces.first]);
      }
    }

    final jokers = subset.where((card) => card.isJoker).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    for (final naturalOrder in naturalOrders) {
      final ordered = <CardModel>[];
      void interleave(int naturalIndex, int jokerIndex) {
        if (naturalIndex == naturalOrder.length && jokerIndex == jokers.length) {
          final canonicalCards = ordered.reversed.toList();
          final resolution = RabinoRules.resolveRunMeld(
            Meld(cards: canonicalCards),
          );
          if (!resolution.isValid) return;
          _addCandidate(
            Meld(
              cards: canonicalCards,
              jokerAssignments: resolution.jokerAssignments,
            ),
            indexes,
            output,
          );
          return;
        }

        if (naturalIndex < naturalOrder.length) {
          ordered.add(naturalOrder[naturalIndex]);
          interleave(naturalIndex + 1, jokerIndex);
          ordered.removeLast();
        }
        if (jokerIndex < jokers.length) {
          ordered.add(jokers[jokerIndex]);
          interleave(naturalIndex, jokerIndex + 1);
          ordered.removeLast();
        }
      }

      interleave(0, 0);
    }
  }

  static void _addCandidate(
    Meld meld,
    List<int> indexes,
    Map<String, _Candidate> output, {
    int? pointsOverride,
  }) {
    final points = pointsOverride ?? RabinoRules.meldPoints(meld);
    if (points == null) return;
    final mask = indexes.fold<BigInt>(
      BigInt.zero,
      (value, index) => value | (BigInt.one << index),
    );
    final assignmentSignature = meld.jokerAssignments.values
        .toList()
      ..sort((a, b) => a.jokerId.compareTo(b.jokerId));
    final signature = '${indexes.join(',')}|'
        '${meld.cards.map((card) => card.id).join(',')}|'
        '${assignmentSignature.map((assignment) => '${assignment.jokerId}:'
            '${assignment.rank}:${assignment.suit?.index ?? -1}').join(',')}';
    output.putIfAbsent(
      signature,
      () => _Candidate(
        meld: meld,
        cardIndexes: List.of(indexes),
        mask: mask,
        points: points,
        signature: signature,
      ),
    );
  }

  static List<List<bool>> _buildPairCompatibility(List<CardModel> cards) {
    final result = List.generate(
      cards.length,
      (_) => List<bool>.filled(cards.length, false),
    );
    for (var first = 0; first < cards.length; first++) {
      final a = cards[first];
      if (a.isJoker || a.rank == null || a.suit == null) continue;
      for (var second = first + 1; second < cards.length; second++) {
        final b = cards[second];
        if (b.isJoker || b.rank == null || b.suit == null) continue;
        if (_canCompleteNaturalPair(a, b)) {
          result[first][second] = true;
          result[second][first] = true;
        }
      }
    }
    return result;
  }

  static bool _canCompleteNaturalPair(CardModel first, CardModel second) {
    for (final suit in SpanishSuit.values) {
      final hypothetical = CardModel(
        id: -2147483648,
        rank: first.rank,
        suit: suit,
      );
      if (RabinoRules.resolveGroupMeld(
        Meld(cards: [first, second, hypothetical]),
      ).isValid) {
        return true;
      }
    }
    if (first.suit != second.suit) return false;
    for (var rank = 1; rank <= 13; rank++) {
      final hypothetical = CardModel(
        id: -2147483648,
        rank: rank,
        suit: first.suit,
      );
      if (RabinoRules.arrangeNewMeld([first, second, hypothetical]).isUnique) {
        return true;
      }
    }
    return false;
  }

  static int _countPairs(BigInt mask, List<List<bool>> compatibility) {
    var count = 0;
    for (var first = 0; first < compatibility.length; first++) {
      if ((mask & (BigInt.one << first)) == BigInt.zero) continue;
      for (var second = first + 1; second < compatibility.length; second++) {
        if ((mask & (BigInt.one << second)) != BigInt.zero &&
            compatibility[first][second]) {
          count++;
        }
      }
    }
    return count;
  }
}

class _Candidate {
  final Meld meld;
  final List<int> cardIndexes;
  final BigInt mask;
  final int points;
  final String signature;

  const _Candidate({
    required this.meld,
    required this.cardIndexes,
    required this.mask,
    required this.points,
    required this.signature,
  });
}

class _Solution {
  final List<_Candidate> candidates;
  final BigInt remainingMask;
  final int totalPoints;
  final String signature;

  const _Solution._({
    required this.candidates,
    required this.remainingMask,
    required this.totalPoints,
    required this.signature,
  });

  _Solution.empty()
      : candidates = const [],
        remainingMask = BigInt.zero,
        totalPoints = 0,
        signature = '';

  int get meldCount => candidates.length;

  _Solution withRemaining(BigInt mask) => _Solution._(
        candidates: candidates,
        remainingMask: mask,
        totalPoints: totalPoints,
        signature: signature,
      );

  _Solution withCandidate(_Candidate candidate) => _Solution._(
        candidates: [...candidates, candidate],
        remainingMask: remainingMask,
        totalPoints: totalPoints + candidate.points,
        signature: signature.isEmpty
            ? candidate.signature
            : '$signature|${candidate.signature}',
      );
}
