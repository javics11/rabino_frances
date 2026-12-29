import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rabino_frances/widgets/card_geometry.dart';
import 'package:rabino_frances/widgets/meld_area_widget.dart';

void main() {
  test('desktop geometry preserves the accepted presentation size', () {
    const geometry = CardGeometry.desktop;

    expect(geometry.cardWidth, 80);
    expect(geometry.cardHeight, 120);
    expect(geometry.verticalExposedHeight, 24);
    expect(geometry.horizontalMeldStep, 60);
    expect(geometry.cardFootprintWidth, 88);
  });

  test('geometry scales proportionally and clamps to its bounds', () {
    final phone = CardGeometry.fromConstraints(
      const BoxConstraints.tightFor(width: 390, height: 844),
    );
    final narrow = CardGeometry.fromConstraints(
      const BoxConstraints.tightFor(width: 280, height: 600),
    );
    final large = CardGeometry.fromConstraints(
      const BoxConstraints.tightFor(width: 1600, height: 1000),
    );

    expect(phone.cardWidth, closeTo(390 * .205, 0.001));
    expect(phone.cardHeight / phone.cardWidth, closeTo(1.5, 0.001));
    expect(narrow.cardWidth, greaterThanOrEqualTo(CardGeometry.minCardWidth));
    expect(narrow.cardHeight, closeTo(narrow.cardWidth * 1.5, 0.001));
    expect(large.cardWidth, CardGeometry.maxCardWidth);
  });

  test('derived meld and hand geometry remains coherent', () {
    const geometry = CardGeometry.desktop;

    expect(geometry.verticalMeldHeight(3), 168);
    expect(geometry.handStackHeight, 125);
    expect(geometry.handHeight, 130);
    expect(geometry.verticalMeldWidth, 88);
  });

  test('board geometry responds to width and height before clamping', () {
    final phone = CardGeometry.fromBoardConstraints(
      const BoxConstraints.tightFor(width: 390, height: 844),
    );
    final shortWindow = CardGeometry.fromBoardConstraints(
      const BoxConstraints.tightFor(width: 390, height: 600),
    );
    final desktop = CardGeometry.fromBoardConstraints(
      const BoxConstraints.tightFor(width: 1280, height: 900),
    );

    expect(phone.cardWidth, closeTo(58.5, 0.001));
    expect(shortWindow.cardWidth, lessThan(phone.cardWidth));
    expect(shortWindow.cardHeight, closeTo(shortWindow.cardWidth * 1.5, 0.001));
    expect(desktop.cardWidth, CardGeometry.maxCardWidth);
  });

  test('table geometry is sized by the tallest meld', () {
    final geometry = CardGeometry.forMeldArea(
      availableWidth: 1600,
      availableHeight: 260,
      longestMeld: 7,
    );

    expect(geometry.cardWidth, lessThanOrEqualTo(80));
    expect(geometry.verticalMeldHeight(7), lessThanOrEqualTo(260.001));
    expect(geometry.verticalMeldHeight(3), lessThanOrEqualTo(260.001));
  });

  test('table geometry clamps long melds to the minimum size', () {
    final geometry = CardGeometry.forMeldArea(
      availableWidth: 390,
      availableHeight: 200,
      longestMeld: 14,
    );

    expect(geometry.cardWidth, CardGeometry.minCardWidth);
    expect(geometry.verticalMeldHeight(14), greaterThan(200));
  });

  test('table geometry keeps a shared size for empty areas', () {
    final geometry = CardGeometry.forMeldArea(
      availableWidth: 390,
      availableHeight: 280,
      longestMeld: 0,
    );

    expect(geometry.cardWidth, closeTo(58.5, 0.001));
  });

  test('vertical meld content reserves a symmetric small inset', () {
    expect(MeldAreaWidget.topInset, closeTo(2.5, 0.001));
    expect(MeldAreaWidget.topInset, greaterThan(2));
    expect(MeldAreaWidget.topInset, lessThan(3));

    const availableHeight = 280.0;
    expect(
      availableHeight -
          MeldAreaWidget.topInset * 2 -
          MeldAreaWidget.borderWidth,
      closeTo(273, 0.001),
    );
  });

  test('meld-area geometry never exceeds a supplied board table cap', () {
    final geometry = CardGeometry.forMeldArea(
      availableWidth: 1600,
      availableHeight: 1000,
      longestMeld: 3,
      maxCardWidth: 64,
    );

    expect(geometry.cardWidth, lessThanOrEqualTo(64));
  });

  test('meld-area geometry supports an opt-in below-minimum cap', () {
    final geometry = CardGeometry.forMeldArea(
      availableWidth: 390,
      availableHeight: 80,
      longestMeld: 3,
      maxCardWidth: 40,
      allowBelowMinimum: true,
    );

    expect(geometry.cardWidth, greaterThan(0));
    expect(geometry.cardWidth, lessThanOrEqualTo(40));
    expect(geometry.cardHeight, closeTo(geometry.cardWidth * 1.5, 0.001));
  });

  test('meld-area geometry keeps the normal minimum at the boundary', () {
    final geometry = CardGeometry.forMeldArea(
      availableWidth: 390,
      availableHeight: 80,
      longestMeld: 3,
      maxCardWidth: CardGeometry.minCardWidth,
    );

    expect(geometry.cardWidth, CardGeometry.minCardWidth);
  });

  test('face, outer and quarter-turn bounds share one geometry', () {
    final geometry = CardGeometry.fromWidth(80);

    expect(geometry.faceSize, const Size(80, 120));
    expect(geometry.outerSize, const Size(88, 120));
    expect(geometry.cardMargin, 4);

    for (final quarterTurns in [0, 1, 2, 3]) {
      final expected = quarterTurns.isOdd
          ? const Size(120, 88)
          : const Size(88, 120);
      expect(geometry.transformedOuterSize(quarterTurns), expected);
      final outerRect = Rect.fromCenter(
        center: Offset.zero,
        width: expected.width,
        height: expected.height,
      );
      expect(
        CardGeometry.faceWidthFromOuterRect(
          outerRect,
          quarterTurns: quarterTurns,
        ),
        80,
      );
    }
  });

  test('face slots and rendered outer bounds convert separately', () {
    expect(
      CardGeometry.faceWidthFromFaceRect(const Rect.fromLTWH(10, 20, 80, 120)),
      80,
    );
    expect(
      CardGeometry.faceWidthFromOuterRect(const Rect.fromLTWH(6, 20, 88, 120)),
      80,
    );
    expect(
      CardGeometry.faceWidthFromOuterRect(
        const Rect.fromLTWH(0, 0, 120, 88),
        quarterTurns: 1,
      ),
      80,
    );
  });

  test('animated outer bounds match all four quarter-turn rotations', () {
    final geometry = CardGeometry.fromWidth(80);
    final angles = [0.0, math.pi / 2, math.pi, 3 * math.pi / 2];

    for (var turn = 0; turn < angles.length; turn++) {
      final expected = turn.isOdd
          ? const Size(120, 88)
          : const Size(88, 120);
      final actual = geometry.rotatedOuterBounds(angles[turn]);
      expect(actual.width, closeTo(expected.width, .0001), reason: 'turn $turn');
      expect(actual.height, closeTo(expected.height, .0001), reason: 'turn $turn');
    }
  });
}
