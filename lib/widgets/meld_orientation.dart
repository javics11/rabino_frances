import 'dart:ui';

import '../presentation/player_seat.dart';

/// Presentation orientation for the cards within a table meld.
///
/// This is deliberately UI state, not part of the game model or rules.
enum MeldOrientation {
  vertical,
  horizontal,
}

extension MeldOrientationSemantics on MeldOrientation {
  bool isBefore(
    Offset position,
    Rect meld, {
    int rotationQuarterTurns = 0,
    bool reverseOrder = false,
  }) {
    final delta = position - meld.center;
    final localDelta = switch (rotationQuarterTurns % 4) {
      0 => delta,
      1 => Offset(delta.dy, -delta.dx),
      2 => Offset(-delta.dx, -delta.dy),
      _ => Offset(-delta.dy, delta.dx),
    };
    final before = this == MeldOrientation.vertical
        ? localDelta.dy < 0
        : localDelta.dx < 0;
    return reverseOrder ? !before : before;
  }

  /// The projection is already high-to-low in the meld's local coordinates.
  /// Rotating the complete meld toward its owner also rotates that reading
  /// direction. Reversing here would make rotated opponents read low-to-high.
  bool reversesForSeat(PlayerSeat _) => false;
}
