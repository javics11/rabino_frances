import '../models/card.dart';
import 'meld_search.dart';

/// A pair of distinct natural physical cards that can be completed into a
/// legal group or run by adding one natural card.
class NaturalCardPair {
  final CardModel first;
  final CardModel second;

  const NaturalCardPair(this.first, this.second);
}

/// A deterministic maximum set of non-overlapping useful natural pairs.
class NaturalPairMatching {
  final List<NaturalCardPair> pairs;
  final List<CardModel> unmatchedCards;

  NaturalPairMatching({
    required Iterable<NaturalCardPair> pairs,
    required Iterable<CardModel> unmatchedCards,
  })  : pairs = List.unmodifiable(pairs),
        unmatchedCards = List.unmodifiable(unmatchedCards);
}

/// Finds a maximum-cardinality matching in the general useful-pair graph.
///
/// Edmonds' blossom algorithm is used because useful pairs can form odd
/// cycles (for example, three different suits of the same rank). The
/// implementation is deterministic and uses O(V^3) time and O(V^2) graph
/// storage, with no machine-word bitmask assumptions.
class NaturalPairMatcher {
  const NaturalPairMatcher._();

  static NaturalPairMatching findMaximum(Iterable<CardModel> input) {
    final byId = <int, CardModel>{};
    for (final card in input) {
      if (!card.isJoker) byId.putIfAbsent(card.id, () => card);
    }
    final cards = byId.values.toList()
      ..sort((first, second) {
        final rank = (first.rank ?? 0).compareTo(second.rank ?? 0);
        if (rank != 0) return rank;
        final suit = (first.suit?.index ?? -1)
            .compareTo(second.suit?.index ?? -1);
        if (suit != 0) return suit;
        final deck = first.deck.index.compareTo(second.deck.index);
        return deck != 0 ? deck : first.id.compareTo(second.id);
      });

    final graph = List.generate(cards.length, (_) => <int>[]);
    for (var first = 0; first < cards.length; first++) {
      for (var second = first + 1; second < cards.length; second++) {
        if (!MeldSearch.naturalCardsFormUsefulPair(
          cards[first],
          cards[second],
        )) {
          continue;
        }
        graph[first].add(second);
        graph[second].add(first);
      }
    }

    final mates = _BlossomMatcher(graph).solve();
    final pairs = <NaturalCardPair>[];
    final unmatched = <CardModel>[];
    for (var index = 0; index < cards.length; index++) {
      final mate = mates[index];
      if (mate < 0) {
        unmatched.add(cards[index]);
      } else if (index < mate) {
        pairs.add(NaturalCardPair(cards[index], cards[mate]));
      }
    }
    return NaturalPairMatching(pairs: pairs, unmatchedCards: unmatched);
  }
}

class _BlossomMatcher {
  final List<List<int>> graph;
  final List<int> mate;
  final List<int> parent;
  final List<int> base;
  final List<bool> used;
  final List<bool> blossom;

  _BlossomMatcher(this.graph)
      : mate = List.filled(graph.length, -1),
        parent = List.filled(graph.length, -1),
        base = List.generate(graph.length, (index) => index),
        used = List.filled(graph.length, false),
        blossom = List.filled(graph.length, false);

  List<int> solve() {
    for (var vertex = 0; vertex < graph.length; vertex++) {
      if (mate[vertex] == -1) _findAugmentingPath(vertex);
    }
    return mate;
  }

  bool _findAugmentingPath(int root) {
    used.fillRange(0, used.length, false);
    parent.fillRange(0, parent.length, -1);
    for (var index = 0; index < base.length; index++) {
      base[index] = index;
    }

    final queue = List<int>.filled(graph.length, 0);
    var head = 0;
    var tail = 0;
    queue[tail++] = root;
    used[root] = true;

    while (head < tail) {
      final vertex = queue[head++];
      for (final neighbor in graph[vertex]) {
        if (base[vertex] == base[neighbor] || mate[vertex] == neighbor) {
          continue;
        }

        if (neighbor == root ||
            (mate[neighbor] != -1 && parent[mate[neighbor]] != -1)) {
          final commonBase = _leastCommonAncestor(vertex, neighbor);
          blossom.fillRange(0, blossom.length, false);
          _markPath(vertex, commonBase, neighbor);
          _markPath(neighbor, commonBase, vertex);
          for (var index = 0; index < graph.length; index++) {
            if (!blossom[base[index]]) continue;
            base[index] = commonBase;
            if (!used[index]) {
              used[index] = true;
              queue[tail++] = index;
            }
          }
        } else if (parent[neighbor] == -1) {
          parent[neighbor] = vertex;
          if (mate[neighbor] == -1) {
            _augment(neighbor);
            return true;
          }
          final next = mate[neighbor];
          used[next] = true;
          queue[tail++] = next;
        }
      }
    }
    return false;
  }

  int _leastCommonAncestor(int first, int second) {
    final seen = List.filled(graph.length, false);
    var vertex = first;
    while (true) {
      vertex = base[vertex];
      seen[vertex] = true;
      if (mate[vertex] == -1) break;
      vertex = parent[mate[vertex]];
    }

    vertex = second;
    while (true) {
      vertex = base[vertex];
      if (seen[vertex]) return vertex;
      vertex = parent[mate[vertex]];
    }
  }

  void _markPath(int vertex, int commonBase, int child) {
    while (base[vertex] != commonBase) {
      final matched = mate[vertex];
      blossom[base[vertex]] = true;
      blossom[base[matched]] = true;
      parent[vertex] = child;
      child = matched;
      vertex = parent[matched];
    }
  }

  void _augment(int vertex) {
    var current = vertex;
    while (current != -1) {
      final previous = parent[current];
      final next = previous == -1 ? -1 : mate[previous];
      mate[current] = previous;
      if (previous != -1) mate[previous] = current;
      current = next;
    }
  }
}
