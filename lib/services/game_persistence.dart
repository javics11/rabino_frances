import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/card.dart';
import '../models/deck.dart';
import '../models/game.dart';
import '../models/game_state.dart';
import '../models/dealer_selection.dart';
import '../models/meld.dart';
import '../models/opening_attempt_snapshot.dart';
import '../models/player.dart';
import '../models/spanish_suit.dart';

abstract interface class GamePersistence {
  Future<bool> hasSavedGame();
  Future<void> saveGame(Game game);
  Future<Game?> loadGame();
  Future<void> deleteSavedGame();
}

class SharedPreferencesGamePersistence implements GamePersistence {
  static const _key = 'unfinished_game_v1';

  const SharedPreferencesGamePersistence();

  @override
  Future<bool> hasSavedGame() async => await loadGame() != null;

  @override
  Future<void> saveGame(Game game) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(_key, jsonEncode(_encodeGame(game)));
    if (!saved) throw StateError('Could not save the game.');
  }

  @override
  Future<Game?> loadGame() async {
    final preferences = await SharedPreferences.getInstance();
    final value = preferences.getString(_key);
    if (value == null) return null;
    try {
      return _decodeGame(jsonDecode(value));
    } catch (_) {
      await deleteSavedGame();
      return null;
    }
  }

  @override
  Future<void> deleteSavedGame() async {
    await (await SharedPreferences.getInstance()).remove(_key);
  }
}

class InMemoryGamePersistence implements GamePersistence {
  Game? _game;

  @override
  Future<bool> hasSavedGame() async => _game != null;

  @override
  Future<void> saveGame(Game game) async => _game = game.deepCopy();

  @override
  Future<Game?> loadGame() async => _game?.deepCopy();

  @override
  Future<void> deleteSavedGame() async => _game = null;
}

Map<String, dynamic> _encodeGame(Game game) => {
      'version': 1,
      'deck': game.deck.cards.map(_encodeCard).toList(),
      'players': game.players.map(_encodePlayer).toList(),
      'discardPile': game.discardPile.map(_encodeCard).toList(),
      'currentPlayerIndex': game.currentPlayerIndex,
      'turnId': game.turnId,
      'matchNumber': game.matchNumber,
      'dealerIndex': game.dealerIndex,
      'startingPlayerIndex': game.startingPlayerIndex,
      'phase': game.phase.name,
      'matchHistory': game.matchHistory.map(_encodeMatchResult).toList(),
      'rejoiningHistory':
          game.rejoiningHistory.map(_encodeRejoiningEvent).toList(),
      'winnerIndex': game.winnerIndex,
      if (game.dealerSelection != null)
        'dealerSelection': _encodeDealerSelection(game.dealerSelection!),
      'firstTurnOfRound': game.firstTurnOfRound,
      'hasDrawnThisTurn': game.hasDrawnThisTurn,
      if (game.openingAttemptSnapshot != null)
        'openingAttemptSnapshot': _encodeOpeningSnapshot(
          game.openingAttemptSnapshot!,
        ),
    };

Map<String, dynamic> _encodePlayer(Player player) => {
      'name': player.name,
      'hasOpened': player.hasOpened,
      'accumulatedPoints': player.accumulatedPoints,
      'rejoiningCount': player.rejoiningCount,
      'isParticipating': player.isParticipating,
      'openingState': player.openingState.name,
      'openingPoints': player.openingPoints,
      'openingMeldCardIds': player.openingMeldCardIds,
      'hand': player.hand.map(_encodeCard).toList(),
      'melds': player.melds.map(_encodeMeld).toList(),
    };

Map<String, dynamic> _encodeMeld(Meld meld) => {
      'cards': meld.cards.map(_encodeCard).toList(),
      'jokerAssignments': {
        for (final entry in meld.jokerAssignments.entries)
          '${entry.key}': {
            'jokerId': entry.value.jokerId,
            'rank': entry.value.rank,
            'suit': entry.value.suit?.name,
          },
      },
    };

Map<String, dynamic> _encodeCard(CardModel card) => {
      'id': card.id,
      'rank': card.rank,
      'suit': card.suit?.name,
      'isJoker': card.isJoker,
      'deck': card.deck.name,
    };

Map<String, dynamic> _encodeMatchResult(MatchResult result) => {
      'matchNumber': result.matchNumber,
      'dealerIndex': result.dealerIndex,
      'startingPlayerIndex': result.startingPlayerIndex,
      'closingPlayerIndex': result.closingPlayerIndex,
      'penaltyPoints': _encodeIntMap(result.penaltyPoints),
      'accumulatedPoints': _encodeIntMap(result.accumulatedPoints),
    };

Map<String, dynamic> _encodeRejoiningEvent(RejoiningEvent event) => {
      'eventId': event.eventId,
      'playerIndex': event.playerIndex,
      'matchNumber': event.matchNumber,
      'closingPlayerIndex': event.closingPlayerIndex,
      'adjustedScore': event.adjustedScore,
    };

Map<String, dynamic> _encodeIntMap(Map<int, int> values) => {
      for (final entry in values.entries) '${entry.key}': entry.value,
    };

Map<String, dynamic> _encodeDealerSelection(DealerSelectionState selection) => {
      'remainingCards': selection.remainingCards.map(_encodeCard).toList(),
      'eligiblePlayerIndices': selection.eligiblePlayerIndices,
      'currentRoundDraws': [
        for (final entry in selection.currentRoundDraws.entries)
          {
            'playerIndex': entry.key,
            'card': _encodeCard(entry.value),
          },
      ],
      'draws': selection.draws
          .map((draw) => {
                'playerIndex': draw.playerIndex,
                'roundNumber': draw.roundNumber,
                'card': _encodeCard(draw.card),
              })
          .toList(),
      'roundNumber': selection.roundNumber,
      'completed': selection.completed,
    };

Game _decodeGame(dynamic value) {
  final map = _map(value);
  if (map['version'] != 1) throw const FormatException('Unsupported save version');
  final players = (_list(map['players'])).map(_decodePlayer).toList();
  if (players.length < 2 || players.length > 4) {
    throw const FormatException('Invalid player count');
  }
  final deck = Deck()..cards.clear();
  deck.cards.addAll((_list(map['deck'])).map(_decodeCard));
  final game = Game(
    deck: deck,
    players: players,
  );
  game.discardPile.addAll((_list(map['discardPile'])).map(_decodeCard));
  game.currentPlayerIndex = _int(map['currentPlayerIndex']);
  game.turnId = map['turnId'] is int ? map['turnId'] as int : 0;
  game.matchNumber = map['matchNumber'] is int ? map['matchNumber'] as int : 1;
  game.dealerIndex = map['dealerIndex'] is int ? map['dealerIndex'] as int : null;
  game.startingPlayerIndex =
      map['startingPlayerIndex'] is int ? map['startingPlayerIndex'] as int : null;
  game.phase = _gamePhase(map['phase']);
  final rawHistory = map['matchHistory'];
  if (rawHistory is List) {
    game.matchHistory.addAll(rawHistory.map(_decodeMatchResult));
  }
  final rawRejoining = map['rejoiningHistory'];
  if (rawRejoining is List) {
    game.rejoiningHistory.addAll(rawRejoining.map(_decodeRejoiningEvent));
  }
  game.winnerIndex = map['winnerIndex'] is int ? map['winnerIndex'] as int : null;
  final rawSelection = map['dealerSelection'];
  if (rawSelection != null) {
    game.dealerSelection = _decodeDealerSelection(rawSelection);
  }
  game.firstTurnOfRound = _bool(map['firstTurnOfRound']);
  game.hasDrawnThisTurn = _bool(map['hasDrawnThisTurn']);
  if (game.currentPlayerIndex < 0 || game.currentPlayerIndex >= players.length) {
    throw const FormatException('Invalid current player');
  }
  final rawSnapshot = map['openingAttemptSnapshot'];
  if (rawSnapshot != null) {
    try {
      final snapshot = _decodeOpeningSnapshot(rawSnapshot);
      if (_isUsableOpeningSnapshot(
        snapshot,
        playerCount: players.length,
        currentPlayerIndex: game.currentPlayerIndex,
        turnId: game.turnId,
      )) {
        game.openingAttemptSnapshot = snapshot;
      }
    } catch (_) {
      // Keep the otherwise recoverable game, but do not enable cancellation.
    }
  }
  return game;
}

Player _decodePlayer(dynamic value) {
  final map = _map(value);
  final player = Player(map['name'] as String)
    ..hasOpened = _bool(map['hasOpened'])
    ..accumulatedPoints = map['accumulatedPoints'] is int
        ? map['accumulatedPoints'] as int
        : 0
    ..rejoiningCount = map['rejoiningCount'] is int
        ? map['rejoiningCount'] as int
        : 0
    ..isParticipating = map['isParticipating'] is bool
        ? map['isParticipating'] as bool
        : true
    ..openingState = _openingState(map['openingState'])
    ..openingPoints = map['openingPoints'] is int
        ? map['openingPoints'] as int
        : 0;
  final rawOpeningIds = map['openingMeldCardIds'];
  if (rawOpeningIds is List) {
    player.openingMeldCardIds.addAll(
      rawOpeningIds.map(
        (ids) => (_list(ids)).map(_int).toList(growable: false),
      ),
    );
  }
  player.hand.addAll((_list(map['hand'])).map(_decodeCard));
  player.melds.addAll((_list(map['melds'])).map(_decodeMeld));
  return player;
}

Map<String, dynamic> _encodeOpeningSnapshot(OpeningAttemptSnapshot snapshot) => {
      'playerIndex': snapshot.playerIndex,
      'turnId': snapshot.turnId,
      'hand': snapshot.hand.map(_encodeCard).toList(),
      'melds': snapshot.melds.map(_encodeMeld).toList(),
      'hasOpened': snapshot.hasOpened,
      'openingState': snapshot.openingState.name,
      'openingPoints': snapshot.openingPoints,
      'openingMeldCardIds': snapshot.openingMeldCardIds,
      'drawSource': snapshot.drawSource.name,
      'pickedUpDiscardCard': snapshot.pickedUpDiscardCard == null
          ? null
          : _encodeCard(snapshot.pickedUpDiscardCard!),
      'discardPile': snapshot.discardPile.map(_encodeCard).toList(),
      'hasDrawnThisTurn': snapshot.hasDrawnThisTurn,
      'firstTurnOfRound': snapshot.firstTurnOfRound,
    };

OpeningAttemptSnapshot _decodeOpeningSnapshot(dynamic value) {
  final map = _map(value);
  final rawOpeningIds = _list(map['openingMeldCardIds']);
  final openingIds = rawOpeningIds
      .map((ids) => (_list(ids)).map(_int).toList(growable: false))
      .toList(growable: false);
  final pickedUp = map['pickedUpDiscardCard'];
  return OpeningAttemptSnapshot(
    playerIndex: _int(map['playerIndex']),
    turnId: _int(map['turnId']),
    hand: (_list(map['hand'])).map(_decodeCard).toList(),
    melds: (_list(map['melds'])).map(_decodeMeld).toList(),
    hasOpened: _bool(map['hasOpened']),
    openingState: _openingState(map['openingState']),
    openingPoints: _int(map['openingPoints']),
    openingMeldCardIds: openingIds,
    drawSource: _drawSource(map['drawSource']),
    pickedUpDiscardCard: pickedUp == null ? null : _decodeCard(pickedUp),
    discardPile: (_list(map['discardPile'])).map(_decodeCard).toList(),
    hasDrawnThisTurn: _bool(map['hasDrawnThisTurn']),
    firstTurnOfRound: _bool(map['firstTurnOfRound']),
  );
}

bool _isUsableOpeningSnapshot(
  OpeningAttemptSnapshot snapshot, {
  required int playerCount,
  required int currentPlayerIndex,
  required int turnId,
}) {
  if (snapshot.playerIndex < 0 || snapshot.playerIndex >= playerCount ||
      snapshot.playerIndex != currentPlayerIndex || snapshot.turnId != turnId ||
      snapshot.hasOpened || snapshot.openingState == OpeningState.completed ||
      snapshot.drawSource == OpeningDrawSource.none) {
    return false;
  }
  if (snapshot.drawSource == OpeningDrawSource.stock &&
      !snapshot.hasDrawnThisTurn) {
    return false;
  }
  if (snapshot.drawSource == OpeningDrawSource.discard &&
      snapshot.hasDrawnThisTurn) {
    return false;
  }
  if (snapshot.drawSource == OpeningDrawSource.discard &&
      snapshot.pickedUpDiscardCard == null) {
    return false;
  }
  final ids = <int>{};
  for (final card in snapshot.hand) {
    if (!ids.add(card.id)) return false;
  }
  for (final meld in snapshot.melds) {
    for (final card in meld.cards) {
      if (!ids.add(card.id)) return false;
    }
    for (final entry in meld.jokerAssignments.entries) {
      if (!meld.cards.any((card) => card.isJoker && card.id == entry.key) ||
          entry.value.jokerId != entry.key ||
          entry.value.rank < 1 || entry.value.rank > 13) {
        return false;
      }
    }
  }
  for (final card in snapshot.discardPile) {
    if (!ids.add(card.id)) return false;
  }
  if (snapshot.drawSource == OpeningDrawSource.discard &&
      (snapshot.discardPile.isEmpty ||
          snapshot.pickedUpDiscardCard!.id != snapshot.discardPile.last.id)) {
    return false;
  }
  return true;
}

MatchResult _decodeMatchResult(dynamic value) {
  final map = _map(value);
  return MatchResult(
    matchNumber: _int(map['matchNumber']),
    dealerIndex: map['dealerIndex'] is int ? map['dealerIndex'] as int : null,
    startingPlayerIndex: map['startingPlayerIndex'] is int
        ? map['startingPlayerIndex'] as int
        : null,
    closingPlayerIndex: _int(map['closingPlayerIndex']),
    penaltyPoints: _decodeIntMap(map['penaltyPoints']),
    accumulatedPoints: _decodeIntMap(map['accumulatedPoints']),
  );
}

RejoiningEvent _decodeRejoiningEvent(dynamic value) {
  final map = _map(value);
  return RejoiningEvent(
    eventId: _int(map['eventId']),
    playerIndex: _int(map['playerIndex']),
    matchNumber: _int(map['matchNumber']),
    closingPlayerIndex: _int(map['closingPlayerIndex']),
    adjustedScore: _int(map['adjustedScore']),
  );
}

Map<int, int> _decodeIntMap(dynamic value) {
  final map = _map(value);
  return {
    for (final entry in map.entries) int.parse(entry.key): _int(entry.value),
  };
}

DealerSelectionState _decodeDealerSelection(dynamic value) {
  final map = _map(value);
  final currentRoundDraws = <int, CardModel>{};
  for (final item in _list(map['currentRoundDraws'])) {
    final draw = _map(item);
    currentRoundDraws[_int(draw['playerIndex'])] = _decodeCard(draw['card']);
  }
  final draws = <DealerSelectionDraw>[];
  for (final item in _list(map['draws'])) {
    final draw = _map(item);
    draws.add(DealerSelectionDraw(
      playerIndex: _int(draw['playerIndex']),
      roundNumber: _int(draw['roundNumber']),
      card: _decodeCard(draw['card']),
    ));
  }
  return DealerSelectionState(
    remainingCards: (_list(map['remainingCards'])).map(_decodeCard).toList(),
    eligiblePlayerIndices: (_list(map['eligiblePlayerIndices'])).map(_int).toList(),
    currentRoundDraws: currentRoundDraws,
    draws: draws,
    roundNumber: _int(map['roundNumber']),
    completed: _bool(map['completed']),
  );
}

OpeningState _openingState(dynamic value) {
  if (value is! String) return OpeningState.notStarted;
  try {
    return OpeningState.values.byName(value);
  } on ArgumentError {
    return OpeningState.notStarted;
  }
}

GamePhase _gamePhase(dynamic value) {
  if (value is! String) return GamePhase.playing;
  try {
    return GamePhase.values.byName(value);
  } on ArgumentError {
    return GamePhase.playing;
  }
}

OpeningDrawSource _drawSource(dynamic value) {
  if (value is! String) return OpeningDrawSource.none;
  try {
    return OpeningDrawSource.values.byName(value);
  } on ArgumentError {
    return OpeningDrawSource.none;
  }
}

Meld _decodeMeld(dynamic value) {
  final map = _map(value);
  final assignments = <int, JokerAssignment>{};
  final rawAssignments = _map(map['jokerAssignments']);
  for (final entry in rawAssignments.entries) {
    final assignment = _map(entry.value);
    assignments[int.parse(entry.key)] = JokerAssignment(
      jokerId: _int(assignment['jokerId']),
      rank: _int(assignment['rank']),
      suit: _suit(assignment['suit']),
    );
  }
  return Meld(
    cards: (_list(map['cards'])).map(_decodeCard).toList(),
    jokerAssignments: assignments,
  );
}

CardModel _decodeCard(dynamic value) {
  final map = _map(value);
  return CardModel(
    id: _int(map['id']),
    rank: map['rank'] as int?,
    suit: _suit(map['suit']),
    isJoker: _bool(map['isJoker']),
    deck: _decodeDeck(map['deck'], _legacyDeckForId(_int(map['id']))),
  );
}

CardDeck _decodeDeck(dynamic value, CardDeck fallback) => value is String
    ? CardDeck.values.byName(value)
    : fallback;

// Schema-v1 cards predate the explicit field. Their stable Deck IDs were
// allocated as red naturals 0-51, blue naturals 52-103, then red Jokers
// 104-105 and blue Jokers 106-107.
CardDeck _legacyDeckForId(int id) =>
    (id >= 52 && id <= 103) || id >= 106 ? CardDeck.blue : CardDeck.red;

SpanishSuit? _suit(dynamic value) => value == null
    ? null
    : SpanishSuit.values.byName(value as String);

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : throw const FormatException();

List<dynamic> _list(dynamic value) =>
    value is List ? value : throw const FormatException();

int _int(dynamic value) => value is int ? value : throw const FormatException();
bool _bool(dynamic value) => value is bool ? value : throw const FormatException();
