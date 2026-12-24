import '../models/card.dart';
import '../models/meld.dart';
import '../models/spanish_suit.dart';

enum RabinoMeldValidation { validRun, validGroup, invalid, unsupportedJoker }

class RabinoMeldValidationResult {
  final RabinoMeldValidation type;
  final Map<int, JokerAssignment> jokerAssignments;

  const RabinoMeldValidationResult(this.type, {this.jokerAssignments = const {}});

  bool get isValid =>
      type == RabinoMeldValidation.validRun || type == RabinoMeldValidation.validGroup;
}

enum MeldArrangementStatus { invalid, unique, ambiguous }

class MeldArrangementResult {
  final MeldArrangementStatus status;
  final List<CardModel> cards;
  final Map<int, JokerAssignment> jokerAssignments;

  const MeldArrangementResult({
    required this.status,
    this.cards = const [],
    this.jokerAssignments = const {},
  });

  bool get isUnique => status == MeldArrangementStatus.unique;
}

class MeldAdditionAlternative {
  final List<CardModel> cards;
  final Map<int, JokerAssignment> jokerAssignments;
  final List<CardModel> retrievedJokers;

  const MeldAdditionAlternative({
    required this.cards,
    required this.jokerAssignments,
    this.retrievedJokers = const [],
  });
}

class MeldAdditionResult {
  final List<MeldAdditionAlternative> alternatives;

  const MeldAdditionResult(this.alternatives);

  bool get isValid => alternatives.isNotEmpty;
  bool get isUnique => alternatives.length == 1;
}

class RabinoRules {
  const RabinoRules._();

  static RabinoMeldValidationResult validateMeld(Meld meld) => resolveMeld(meld);

  /// Returns the points represented by a valid meld, or null when the meld is
  /// invalid or a Joker does not have a consistent contextual assignment.
  static int? meldPoints(Meld meld) {
    final resolved = resolveMeld(
      meld,
      existingAssignments: meld.jokerAssignments,
    );
    if (!resolved.isValid) return null;

    final jokers = meld.cards.where((card) => card.isJoker).toList();
    if (meld.jokerAssignments.length != jokers.length) return null;
    for (final joker in jokers) {
      final supplied = meld.jokerAssignments[joker.id];
      final expected = resolved.jokerAssignments[joker.id];
      if (supplied == null || expected == null ||
          supplied.rank != expected.rank || supplied.suit != expected.suit) {
        return null;
      }
    }

    if (resolved.type == RabinoMeldValidation.validGroup) {
      final rank = meld.cards.firstWhere((card) => !card.isJoker).rank;
      if (rank == null) return null;
      return meld.cards.length * _rankPoints(rank, aceHigh: rank == 1);
    }

    final ranks = _resolvedRunRanks(meld.cards, meld.jokerAssignments);
    if (ranks == null) return null;
    var points = 0;
    for (int index = 0; index < ranks.length; index++) {
      final rank = ranks[index];
      final aceHigh = rank == 1 &&
          ((index == 0 && ranks.length > 1 && ranks[1] == 13) ||
              (index == ranks.length - 1 && ranks[index - 1] == 13));
      points += _rankPoints(rank, aceHigh: aceHigh);
    }
    return points;
  }

  /// Returns the combined points for valid melds, or null if any meld is
  /// invalid or has incomplete/inconsistent Joker context.
  static int? totalMeldPoints(Iterable<Meld> melds) {
    var total = 0;
    for (final meld in melds) {
      final points = meldPoints(meld);
      if (points == null) return null;
      total += points;
    }
    return total;
  }

  static int _rankPoints(int rank, {required bool aceHigh}) {
    if (rank == 1) return aceHigh ? 11 : 1;
    return rank <= 10 ? rank : 10;
  }

  static List<int>? _resolvedRunRanks(
    List<CardModel> cards,
    Map<int, JokerAssignment> fixed,
  ) {
    final natural = cards.where((card) => !card.isJoker).toList();
    if (natural.isEmpty) return null;
    final suit = natural.first.suit;
    if (suit == null || natural.any((card) => card.suit != suit)) return null;

    for (final descending in [false, true]) {
      for (int start = 1; start <= 13; start++) {
        final ranks = _sequence(start, cards.length, descending);
        if (ranks == null) continue;
        var valid = true;
        for (int index = 0; index < cards.length; index++) {
          final card = cards[index];
          final rank = ranks[index];
          if (card.isJoker) {
            final assignment = fixed[card.id];
            if (assignment == null || assignment.rank != rank ||
                (assignment.suit != null && assignment.suit != suit)) {
              valid = false;
              break;
            }
          } else if (card.rank != rank) {
            valid = false;
            break;
          }
        }
        if (valid) return ranks;
      }
    }
    return null;
  }

  static MeldAdditionResult resolveAddCardsToMeld(
    Meld existing,
    List<CardModel> additions,
  ) {
    if (additions.isEmpty) return const MeldAdditionResult([]);
    final existingIsGroup = resolveGroupMeld(existing).isValid;
    final existingIsRun = resolveRunMeld(existing).isValid;
    if (!existingIsGroup && !existingIsRun) {
      return const MeldAdditionResult([]);
    }
    final existingJokers = existing.cards
        .where((card) => card.isJoker && existing.jokerAssignments.containsKey(card.id))
        .toList();
    final results = <MeldAdditionAlternative>[];
    final masks = 1 << existingJokers.length;

    for (int mask = 0; mask < masks; mask++) {
      final retrieved = <CardModel>[];
      final retained = <CardModel>[];
      final retainedAssignments = <int, JokerAssignment>{};
      for (final card in existing.cards) {
        final jokerIndex = existingJokers.indexWhere((joker) => joker.id == card.id);
        if (jokerIndex >= 0 && (mask & (1 << jokerIndex)) != 0) {
          retrieved.add(card);
        } else {
          retained.add(card);
          final assignment = existing.jokerAssignments[card.id];
          if (assignment != null) retainedAssignments[card.id] = assignment;
        }
      }
      final pool = [...retained, ...additions];
      if (pool.length < 3) continue;

      if (existingIsGroup) {
        final groupAssignments = Map<int, JokerAssignment>.of(retainedAssignments);
        for (final joker in retained.where((card) => card.isJoker)) {
          final assignment = groupAssignments[joker.id];
          if (assignment != null &&
              assignment.suit != null &&
              additions.any((card) =>
                  !card.isJoker &&
                  card.rank == assignment.rank &&
                  card.suit == assignment.suit)) {
            groupAssignments[joker.id] = JokerAssignment(
              jokerId: joker.id,
              rank: assignment.rank,
            );
          }
        }
        final group = resolveMeld(
          Meld(cards: pool),
          existingAssignments: groupAssignments,
        );
        if (group.type == RabinoMeldValidation.validGroup &&
            (retrieved.isEmpty ||
                (pool.length == SpanishSuit.values.length &&
                    pool.every((card) => !card.isJoker) &&
                    pool.map((card) => card.suit).toSet().length ==
                        SpanishSuit.values.length))) {
          _addAlternative(results, MeldAdditionAlternative(
            cards: List.of(pool),
            jokerAssignments: group.jokerAssignments,
            retrievedJokers: retrieved,
          ));
        }
        // An existing group must never be split and reinterpreted as a run.
        // Likewise, a run is extended only by the run path below.
        continue;
      }

      if (!existingIsRun) continue;

      final natural = pool.where((card) => !card.isJoker).toList();
      final suit = natural.isEmpty ? null : natural.first.suit;
      if (suit == null || natural.any((card) => card.suit != suit)) continue;
      for (final descending in [true, false]) {
        for (int start = 1; start <= 13; start++) {
          final ranks = _sequence(start, pool.length, descending);
          if (ranks == null) continue;
          final candidate = _arrangeAddition(
            existing: retained,
            additions: additions,
            assignments: retainedAssignments,
            ranks: ranks,
            suit: suit,
            descending: descending,
          );
          if (candidate == null) continue;
          final resolved = resolveMeld(
            Meld(cards: candidate),
            existingAssignments: retainedAssignments,
          );
          if (!resolved.isValid) continue;
          final canonical = descending ? candidate : candidate.reversed.toList();
          final canonicalResolved = resolveMeld(
            Meld(cards: canonical),
            existingAssignments: retainedAssignments,
          );
          if (!canonicalResolved.isValid) continue;
          _addAlternative(results, MeldAdditionAlternative(
            cards: canonical,
            jokerAssignments: canonicalResolved.jokerAssignments,
            retrievedJokers: retrieved,
          ));
        }
      }
    }
    if (results.isEmpty) return const MeldAdditionResult([]);
    final minimumRetrieved = results
        .map((result) => result.retrievedJokers.length)
        .reduce((a, b) => a < b ? a : b);
    return MeldAdditionResult(
      results
          .where((result) => result.retrievedJokers.length == minimumRetrieved)
          .toList(),
    );
  }

  static List<CardModel>? _arrangeAddition({
    required List<CardModel> existing,
    required List<CardModel> additions,
    required Map<int, JokerAssignment> assignments,
    required List<int> ranks,
    required SpanishSuit suit,
    required bool descending,
  }) {
    final used = <CardModel>{};
    final result = <CardModel>[];
    final newJokers = additions.where((card) => card.isJoker).toList();
    final jokerOrder = descending ? newJokers : newJokers.reversed.toList();
    final existingPositions = <int>[];
    for (int index = 0; index < ranks.length; index++) {
      final rank = ranks[index];
      CardModel? match;
      for (final card in existing) {
        final represented = card.isJoker ? assignments[card.id]?.rank : card.rank;
        final isNaturalAceInFullRun =
            ranks.length == 14 && rank == 1 && !card.isJoker;
        final isDuplicateAceSlot = descending ? index == 0 : index == 13;
        if (represented == rank &&
            !used.contains(card) &&
            !(isNaturalAceInFullRun && isDuplicateAceSlot)) {
          match = card;
          break;
        }
      }
      if (match != null) {
        used.add(match);
        existingPositions.add(index);
        result.add(match);
        continue;
      }
      for (final card in additions) {
        if (!used.contains(card) && !card.isJoker && card.rank == rank) {
          used.add(card);
          result.add(card);
          match = card;
          break;
        }
      }
      if (match != null) continue;
      if (newJokers.isNotEmpty) {
        final joker = jokerOrder.firstWhere(
          (card) => !used.contains(card),
          orElse: () => const CardModel(id: -1),
        );
        if (joker.id != -1) {
          used.add(joker);
          result.add(joker);
          continue;
        }
      }
      return null;
    }
    if (used.length != existing.length + additions.length) return null;
    if (newJokers.isNotEmpty) {
      final positions = <int>[];
      final naturalAdditionPositions = <int>[];
      for (int index = 0; index < result.length; index++) {
        if (newJokers.contains(result[index])) positions.add(index);
        if (additions.contains(result[index]) && !result[index].isJoker) {
          naturalAdditionPositions.add(index);
        }
      }
      if (positions.length > 1) {
        for (int index = 1; index < positions.length; index++) {
          if (positions[index] != positions[index - 1] + 1) return null;
        }
      }
      if (existingPositions.isNotEmpty && positions.isNotEmpty) {
        final minExisting = existingPositions.reduce((a, b) => a < b ? a : b);
        final maxExisting = existingPositions.reduce((a, b) => a > b ? a : b);
        final left = positions.every((position) => position < minExisting);
        final right = positions.every((position) => position > maxExisting);
        if (!left && !right) return null;
        if (naturalAdditionPositions.isNotEmpty) {
          final naturalLeft = naturalAdditionPositions.every(
            (position) => position < minExisting,
          );
          final naturalRight = naturalAdditionPositions.every(
            (position) => position > maxExisting,
          );
          if (naturalLeft && !left) return null;
          if (naturalRight && !right) return null;
        }
      }
    }
    return result;
  }

  static void _addAlternative(
    List<MeldAdditionAlternative> results,
    MeldAdditionAlternative alternative,
  ) {
    final key = '${alternative.cards.map((card) => card.id).join(',')}|'
        '${alternative.jokerAssignments.entries.map((entry) => '${entry.key}:${entry.value.rank}:${entry.value.suit}').toList()..sort()}|'
        '${alternative.retrievedJokers.map((card) => card.id).join(',')}';
    for (final result in results) {
      final other = '${result.cards.map((card) => card.id).join(',')}|'
          '${result.jokerAssignments.entries.map((entry) => '${entry.key}:${entry.value.rank}:${entry.value.suit}').toList()..sort()}|'
          '${result.retrievedJokers.map((card) => card.id).join(',')}';
      if (other == key) return;
    }
    results.add(alternative);
  }

  /// Finds the table arrangement for a newly-created meld without permuting
  /// the input list. Groups retain their supplied order; runs are represented
  /// by legal sequence positions and then canonicalised to descending order.
  static MeldArrangementResult arrangeNewMeld(List<CardModel> cards) {
    if (cards.length < 3) {
      return const MeldArrangementResult(status: MeldArrangementStatus.invalid);
    }
    final natural = cards.where((card) => !card.isJoker).toList();
    if (natural.isEmpty) {
      return const MeldArrangementResult(status: MeldArrangementStatus.invalid);
    }

    final group = resolveMeld(Meld(cards: cards));
    if (group.type == RabinoMeldValidation.validGroup) {
      return MeldArrangementResult(
        status: MeldArrangementStatus.unique,
        cards: List.of(cards),
        jokerAssignments: group.jokerAssignments,
      );
    }

    final suit = natural.first.suit;
    if (suit == null || natural.any((card) => card.suit != suit)) {
      return const MeldArrangementResult(status: MeldArrangementStatus.invalid);
    }
    final candidates = <List<CardModel>>[];
    final assignments = <Map<int, JokerAssignment>>[];
    final seen = <String>{};
    List<CardModel>? explicitCards;
    Map<int, JokerAssignment>? explicitAssignments;

    for (final descending in [true, false]) {
      for (int start = 1; start <= 13; start++) {
        final ranks = _sequence(start, cards.length, descending);
        if (ranks == null) continue;
        final byRank = <int, List<CardModel>>{};
        var duplicate = false;
        for (final card in natural) {
          if (card.rank == null) {
            duplicate = true;
            break;
          }
          final cardsForRank = byRank.putIfAbsent(card.rank!, () => []);
          cardsForRank.add(card);
          if (cardsForRank.length > 1 &&
              !(cards.length == 14 && card.rank == 1 &&
                  cardsForRank.length == 2)) {
            duplicate = true;
            break;
          }
        }
        if (duplicate || byRank.keys.any((rank) => !ranks.contains(rank))) continue;

        final ordered = <CardModel>[];
        final remainingByRank = <int, List<CardModel>>{
          for (final entry in byRank.entries) entry.key: List.of(entry.value),
        };
        final remainingJokers = cards.where((card) => card.isJoker).toList();
        for (int index = 0; index < ranks.length; index++) {
          final rank = ranks[index];
          final naturalCards = remainingByRank[rank];
          final reserveNaturalAce = cards.length == 14 &&
              rank == 1 &&
              remainingJokers.isNotEmpty &&
              ((descending && index == 0) || (!descending && index == 13));
          if (naturalCards != null &&
              naturalCards.isNotEmpty &&
              !reserveNaturalAce) {
            ordered.add(naturalCards.removeAt(0));
          } else if (remainingJokers.isNotEmpty) {
            ordered.add(remainingJokers.removeAt(0));
          } else {
            ordered.clear();
            break;
          }
        }
        if (ordered.length != cards.length) continue;
        final resolved = resolveMeld(Meld(cards: ordered));
        if (!resolved.isValid) continue;

        // Reverse-direction discoveries describe the same interpretation.
        // Normalize every candidate to descending table order before comparing
        // candidates, including candidates containing jokers.
        // The sequence generator already knows whether this candidate is
        // ascending or descending. Use that semantic direction directly;
        // comparing numeric ranks would misclassify Ace-high sequences.
        final canonicalOrdered = descending
            ? ordered
            : ordered.reversed.toList();
        if (ordered.map((card) => card.id).join(',') ==
            cards.map((card) => card.id).join(',')) {
          explicitCards = canonicalOrdered;
          explicitAssignments = resolved.jokerAssignments;
        }
        final semanticKey = canonicalOrdered.map((card) {
          if (!card.isJoker) {
            return 'natural:${card.rank}:${card.suit}';
          }
          final assignment = resolved.jokerAssignments[card.id];
          return 'joker:${assignment?.rank}:${assignment?.suit}';
        }).join('|');
        if (!seen.add(semanticKey)) continue;
        candidates.add(canonicalOrdered);
        assignments.add(resolved.jokerAssignments);
      }
    }

    if (candidates.isEmpty) {
      return const MeldArrangementResult(status: MeldArrangementStatus.invalid);
    }
    if (explicitCards != null) {
      return MeldArrangementResult(
        status: MeldArrangementStatus.unique,
        cards: explicitCards,
        jokerAssignments: explicitAssignments!,
      );
    }
    final suppliedKey = cards.map((card) => card.id).join(',');
    for (int index = 0; index < candidates.length; index++) {
      if (candidates[index].map((card) => card.id).join(',') == suppliedKey) {
        return MeldArrangementResult(
          status: MeldArrangementStatus.unique,
          cards: candidates[index],
          jokerAssignments: assignments[index],
        );
      }
    }
    if (candidates.length > 1) {
      return const MeldArrangementResult(status: MeldArrangementStatus.ambiguous);
    }
    return MeldArrangementResult(
      status: MeldArrangementStatus.unique,
      cards: candidates.first,
      jokerAssignments: assignments.first,
    );
  }

  static RabinoMeldValidationResult resolveMeld(
    Meld meld, {
    Map<int, JokerAssignment>? existingAssignments,
  }) {
    if (meld.cards.length < 3) {
      return const RabinoMeldValidationResult(RabinoMeldValidation.invalid);
    }
    final assignments = existingAssignments ?? meld.jokerAssignments;
    final run = _resolveRun(meld.cards, assignments);
    if (run != null) {
      return RabinoMeldValidationResult(
        RabinoMeldValidation.validRun,
        jokerAssignments: run,
      );
    }
    final group = _resolveGroup(meld.cards, assignments);
    if (group != null) {
      return RabinoMeldValidationResult(
        RabinoMeldValidation.validGroup,
        jokerAssignments: group,
      );
    }
    return const RabinoMeldValidationResult(RabinoMeldValidation.invalid);
  }

  /// Resolves a meld specifically as a group, even when the same cards could
  /// also form a run. This lets callers compare both legal interpretations.
  static RabinoMeldValidationResult resolveGroupMeld(
    Meld meld, {
    Map<int, JokerAssignment>? existingAssignments,
  }) {
    final assignments = _resolveGroup(
      meld.cards,
      existingAssignments ?? meld.jokerAssignments,
    );
    if (assignments == null) {
      return const RabinoMeldValidationResult(RabinoMeldValidation.invalid);
    }
    return RabinoMeldValidationResult(
      RabinoMeldValidation.validGroup,
      jokerAssignments: assignments,
    );
  }

  /// Resolves a meld specifically as a run, even when the cards also form a
  /// legal group.
  static RabinoMeldValidationResult resolveRunMeld(
    Meld meld, {
    Map<int, JokerAssignment>? existingAssignments,
  }) {
    final assignments = _resolveRun(
      meld.cards,
      existingAssignments ?? meld.jokerAssignments,
    );
    if (assignments == null) {
      return const RabinoMeldValidationResult(RabinoMeldValidation.invalid);
    }
    return RabinoMeldValidationResult(
      RabinoMeldValidation.validRun,
      jokerAssignments: assignments,
    );
  }

  /// Returns contextual points for a group interpretation of [meld].
  static int? groupMeldPoints(Meld meld) {
    final resolved = resolveGroupMeld(
      meld,
      existingAssignments: meld.jokerAssignments,
    );
    if (!resolved.isValid) return null;
    final naturals = meld.cards.where((card) => !card.isJoker).toList();
    if (naturals.isEmpty || naturals.first.rank == null) return null;
    if (meld.jokerAssignments.length !=
        meld.cards.where((card) => card.isJoker).length) {
      return null;
    }
    for (final joker in meld.cards.where((card) => card.isJoker)) {
      final supplied = meld.jokerAssignments[joker.id];
      final expected = resolved.jokerAssignments[joker.id];
      if (supplied == null || expected == null ||
          supplied.rank != expected.rank || supplied.suit != expected.suit) {
        return null;
      }
    }
    final rank = naturals.first.rank!;
    return meld.cards.length * _rankPoints(rank, aceHigh: rank == 1);
  }

  static Map<int, JokerAssignment>? _resolveRun(
    List<CardModel> cards,
    Map<int, JokerAssignment> fixed,
  ) {
    final natural = cards.where((card) => !card.isJoker).toList();
    if (natural.isEmpty) return null;
    final suit = natural.first.suit;
    if (suit == null || natural.any((card) => card.suit != suit)) return null;

    for (final descending in [false, true]) {
      for (int start = 1; start <= 13; start++) {
        final ranks = _sequence(start, cards.length, descending);
        if (ranks == null) continue;
        final result = <int, JokerAssignment>{};
        var valid = true;
        for (int index = 0; index < cards.length; index++) {
          final card = cards[index];
          final rank = ranks[index];
          if (card.isJoker) {
            final old = fixed[card.id];
            if (old != null &&
                (old.rank != rank || (old.suit != null && old.suit != suit))) {
              valid = false;
              break;
            }
            result[card.id] = JokerAssignment(
              jokerId: card.id,
              rank: rank,
              suit: suit,
            );
          } else if (card.rank != rank) {
            valid = false;
            break;
          }
        }
        if (valid) return result;
      }
    }
    return null;
  }

  static List<int>? _sequence(int start, int length, bool descending) {
    if (start == 1 && length == 14) {
      final complete = [1, ...List<int>.generate(12, (index) => 13 - index), 1];
      return descending ? complete : complete.reversed.toList();
    }
    final regular = List<int>.generate(length, (index) => start + index);
    if (regular.last <= 13) {
      return descending ? regular.reversed.toList() : regular;
    }
    // Ace-high runs contain a consecutive Q/K (or lower) prefix followed by
    // the ace. This supports both directions and every legal length.
    if (start >= 2 && start <= 12 && length == 15 - start) {
      final high = [
        ...List<int>.generate(13 - start + 1, (index) => start + index),
        1,
      ];
      return descending ? high.reversed.toList() : high;
    }
    return null;
  }

  static Map<int, JokerAssignment>? _resolveGroup(
    List<CardModel> cards,
    Map<int, JokerAssignment> fixed,
  ) {
    if (cards.length < 3 || cards.length > 4) return null;
    final natural = cards.where((card) => !card.isJoker).toList();
    if (natural.isEmpty) return null;
    final rank = natural.first.rank;
    if (rank == null || natural.any((card) => card.rank != rank)) return null;
    final suits = natural.map((card) => card.suit).toList();
    if (suits.any((suit) => suit == null) || suits.toSet().length != suits.length) return null;

    final missing = SpanishSuit.values.where((suit) => !suits.contains(suit)).toList();
    final jokerCards = cards.where((card) => card.isJoker).toList();
    final result = <int, JokerAssignment>{};
    final fixedSuits = <SpanishSuit>{};
    for (final card in jokerCards) {
      final old = fixed[card.id];
      if (old != null && old.rank != rank) return null;
      final assignedSuit = old?.suit;
      if (assignedSuit != null &&
          (suits.contains(assignedSuit) || !fixedSuits.add(assignedSuit))) {
        return null;
      }
    }
    final unresolvedSuits = missing.where((suit) => !fixedSuits.contains(suit)).toList();
    for (final card in jokerCards) {
      final old = fixed[card.id];
      final suit = old?.suit ??
          (unresolvedSuits.length == 1 ? unresolvedSuits.single : null);
      result[card.id] = JokerAssignment(jokerId: card.id, rank: rank, suit: suit);
    }
    return result;
  }
}
