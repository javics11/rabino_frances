import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/presentation/player_seat.dart';
import 'package:rabino_frances/widgets/meld_orientation.dart';

void main() {
  const meld = Rect.fromLTRB(100, 200, 300, 600);

  test('horizontal meld maps left and right halves to before and after', () {
    expect(
      MeldOrientation.horizontal.isBefore(const Offset(150, 400), meld),
      isTrue,
    );
    expect(
      MeldOrientation.horizontal.isBefore(const Offset(250, 400), meld),
      isFalse,
    );
  });

  test('vertical meld maps top and bottom halves to before and after', () {
    expect(
      MeldOrientation.vertical.isBefore(const Offset(200, 300), meld),
      isTrue,
    );
    expect(
      MeldOrientation.vertical.isBefore(const Offset(200, 500), meld),
      isFalse,
    );
  });

  test('each seat gets the quarter turn that faces its meld toward the owner', () {
    expect(PlayerSeat.bottom.meldQuarterTurns, 0);
    expect(PlayerSeat.right.meldQuarterTurns, 3);
    expect(PlayerSeat.top.meldQuarterTurns, 2);
    expect(PlayerSeat.left.meldQuarterTurns, 1);
  });

  test('straight slot order stays owner-oriented under seat rotation', () {
    for (final seat in PlayerSeat.values) {
      expect(
        MeldOrientation.horizontal.reversesForSeat(seat),
        isFalse,
        reason: 'horizontal owner-facing order for $seat',
      );
      expect(
        MeldOrientation.vertical.reversesForSeat(seat),
        isFalse,
        reason: 'vertical owner-facing order for $seat',
      );
    }
  });

  test('drop insertion start follows each owner-facing meld axis', () {
    const meld = Rect.fromLTRB(100, 200, 300, 600);
    for (final orientation in MeldOrientation.values) {
      for (final seat in PlayerSeat.values) {
        final ownerBeforeDelta = switch ((orientation, seat)) {
          (MeldOrientation.horizontal, PlayerSeat.bottom) => const Offset(-1, 0),
          (MeldOrientation.horizontal, PlayerSeat.right) => const Offset(0, 1),
          (MeldOrientation.horizontal, PlayerSeat.top) => const Offset(1, 0),
          (MeldOrientation.horizontal, PlayerSeat.left) => const Offset(0, -1),
          (MeldOrientation.vertical, PlayerSeat.bottom) => const Offset(0, -1),
          (MeldOrientation.vertical, PlayerSeat.right) => const Offset(-1, 0),
          (MeldOrientation.vertical, PlayerSeat.top) => const Offset(0, 1),
          (MeldOrientation.vertical, PlayerSeat.left) => const Offset(1, 0),
        };
        expect(
          orientation.isBefore(
            meld.center + ownerBeforeDelta * 20,
            meld,
            rotationQuarterTurns: seat.meldQuarterTurns,
            reverseOrder: orientation.reversesForSeat(seat),
          ),
          isTrue,
          reason: '$orientation insertion start for $seat',
        );
      }
    }
  });

  test('rotated meld insertion comparisons map global points to local axes', () {
    const meld = Rect.fromLTRB(100, 200, 300, 600);
    expect(
      MeldOrientation.horizontal.isBefore(
        const Offset(300, 250),
        meld,
        rotationQuarterTurns: 1,
      ),
      isTrue,
    );
    expect(
      MeldOrientation.vertical.isBefore(
        const Offset(250, 400),
        meld,
        rotationQuarterTurns: 1,
      ),
      isTrue,
    );
  });
}
