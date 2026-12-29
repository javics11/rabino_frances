enum PlayerSeat { bottom, right, top, left }

extension PlayerSeatMeldOrientation on PlayerSeat {
  /// Clockwise quarter turns that point the top edge of a meld toward its owner.
  int get meldQuarterTurns => switch (this) {
        PlayerSeat.bottom => 0,
        PlayerSeat.right => 3,
        PlayerSeat.top => 2,
        PlayerSeat.left => 1,
      };
}

PlayerSeat seatForPlayer({
  required int playerCount,
  required int playerIndex,
}) {
  if (playerCount < 2 || playerCount > 4) {
    throw ArgumentError.value(playerCount, 'playerCount');
  }
  if (playerIndex < 0 || playerIndex >= playerCount) {
    throw ArgumentError.value(playerIndex, 'playerIndex');
  }

  const mappings = <int, List<PlayerSeat>>{
    2: [PlayerSeat.bottom, PlayerSeat.top],
    3: [PlayerSeat.bottom, PlayerSeat.right, PlayerSeat.top],
    4: [
      PlayerSeat.bottom,
      PlayerSeat.right,
      PlayerSeat.top,
      PlayerSeat.left,
    ],
  };
  return mappings[playerCount]![playerIndex];
}
