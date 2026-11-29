import 'card.dart';
import 'meld.dart';
import 'player.dart';

enum OpeningDrawSource { none, stock, discard }

class OpeningAttemptSnapshot {
  final int playerIndex;
  final int turnId;
  final List<CardModel> hand;
  final List<Meld> melds;
  final bool hasOpened;
  final OpeningState openingState;
  final int openingPoints;
  final List<List<int>> openingMeldCardIds;
  final OpeningDrawSource drawSource;
  final CardModel? pickedUpDiscardCard;
  final List<CardModel> discardPile;
  final bool hasDrawnThisTurn;
  final bool firstTurnOfRound;

  OpeningAttemptSnapshot({
    required this.playerIndex,
    required this.turnId,
    required List<CardModel> hand,
    required List<Meld> melds,
    required this.hasOpened,
    required this.openingState,
    required this.openingPoints,
    required List<List<int>> openingMeldCardIds,
    required this.drawSource,
    required this.pickedUpDiscardCard,
    required List<CardModel> discardPile,
    required this.hasDrawnThisTurn,
    required this.firstTurnOfRound,
  })  : hand = List<CardModel>.of(hand),
        melds = melds.map(_copyMeld).toList(growable: false),
        openingMeldCardIds = openingMeldCardIds
            .map(List<int>.of)
            .toList(growable: false),
        discardPile = List<CardModel>.of(discardPile);

  OpeningAttemptSnapshot copy() => OpeningAttemptSnapshot(
        playerIndex: playerIndex,
        turnId: turnId,
        hand: hand,
        melds: melds,
        hasOpened: hasOpened,
        openingState: openingState,
        openingPoints: openingPoints,
        openingMeldCardIds: openingMeldCardIds,
        drawSource: drawSource,
        pickedUpDiscardCard: pickedUpDiscardCard,
        discardPile: discardPile,
        hasDrawnThisTurn: hasDrawnThisTurn,
        firstTurnOfRound: firstTurnOfRound,
      );

  static Meld _copyMeld(Meld meld) => Meld(
        cards: List<CardModel>.of(meld.cards),
        jokerAssignments: meld.jokerAssignments,
      );
}
