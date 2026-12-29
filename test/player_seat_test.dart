import 'dart:ui';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/presentation/multiplayer_board_geometry.dart';
import 'package:rabino_frances/presentation/player_seat.dart';

void main() {
  test('maps logical players to the anticlockwise seats', () {
    expect(
      [for (int index = 0; index < 2; index++)
        seatForPlayer(playerCount: 2, playerIndex: index)],
      [PlayerSeat.bottom, PlayerSeat.top],
    );
    expect(
      [for (int index = 0; index < 3; index++)
        seatForPlayer(playerCount: 3, playerIndex: index)],
      [PlayerSeat.bottom, PlayerSeat.right, PlayerSeat.top],
    );
    expect(
      [for (int index = 0; index < 4; index++)
        seatForPlayer(playerCount: 4, playerIndex: index)],
      [PlayerSeat.bottom, PlayerSeat.right, PlayerSeat.top, PlayerSeat.left],
    );
  });

  test('four-player mapping keeps left before human and right after human', () {
    expect(seatForPlayer(playerCount: 4, playerIndex: 3), PlayerSeat.left);
    expect(seatForPlayer(playerCount: 4, playerIndex: 1), PlayerSeat.right);
  });

  test('rejects unsupported seats and indexes', () {
    expect(() => seatForPlayer(playerCount: 1, playerIndex: 0), throwsArgumentError);
    expect(() => seatForPlayer(playerCount: 4, playerIndex: 4), throwsArgumentError);
  });

  for (final size in [const Size(360, 640), const Size(320, 568)]) {
    test('geometry stays inside bounds for $size', () {
      for (final playerCount in [3, 4]) {
        final geometry = MultiplayerBoardGeometry.fromSize(
          size: size,
          playerCount: playerCount,
        );
        final regions = <Rect>[
          geometry.humanHandRegion,
          geometry.humanControlsRegion,
          geometry.humanMeldRegion,
          geometry.topMeldRegion,
          geometry.rightMeldRegion,
          geometry.pilesRegion,
          if (geometry.leftMeldRegion != null) geometry.leftMeldRegion!,
          ...geometry.statusRegions.values,
        ];
        for (final region in regions) {
          expect(region.left, greaterThanOrEqualTo(0));
          expect(region.top, greaterThanOrEqualTo(0));
          expect(region.right, lessThanOrEqualTo(size.width));
          expect(region.bottom, lessThanOrEqualTo(size.height));
          expect(region.width, greaterThan(0));
          expect(region.height, greaterThan(0));
        }
      }
    });
  }

  test('three-player territories put piles left of right melds', () {
    final geometry = MultiplayerBoardGeometry.fromSize(
      size: const Size(360, 640),
      playerCount: 3,
    );
    expect(geometry.leftMeldRegion, isNull);
    expect(geometry.pilesRegion.right, lessThanOrEqualTo(geometry.rightMeldRegion.left));
    expect(geometry.topMeldRegion.bottom, lessThanOrEqualTo(geometry.pilesRegion.top));
    expect(geometry.humanMeldRegion.top, greaterThanOrEqualTo(geometry.pilesRegion.bottom));
    expect(geometry.humanMeldRegion.bottom, lessThanOrEqualTo(geometry.humanHandRegion.top));
    expect(geometry.topMeldRegion.height, closeTo(geometry.humanMeldRegion.height, 0.001));
    expect(geometry.humanMeldRegion.bottom, lessThanOrEqualTo(geometry.humanControlsRegion.top));
    expect(geometry.humanControlsRegion.top, closeTo(geometry.humanHandRegion.top, 0.001));
    expect(geometry.humanControlsRegion.bottom, lessThanOrEqualTo(geometry.size.height));
  });

  test('four-player territories place piles between left and right melds', () {
    final geometry = MultiplayerBoardGeometry.fromSize(
      size: const Size(360, 640),
      playerCount: 4,
    );
    expect(geometry.leftMeldRegion, isNotNull);
    expect(geometry.leftMeldRegion!.right, lessThanOrEqualTo(geometry.pilesRegion.left));
    expect(geometry.pilesRegion.right, lessThanOrEqualTo(geometry.rightMeldRegion.left));
    expect(geometry.topMeldRegion.bottom, lessThanOrEqualTo(geometry.pilesRegion.top));
    expect(geometry.humanMeldRegion.top, greaterThanOrEqualTo(geometry.pilesRegion.bottom));
    expect(geometry.topMeldRegion.height, closeTo(geometry.humanMeldRegion.height, 0.001));
    expect(geometry.humanMeldRegion.bottom, lessThanOrEqualTo(geometry.humanControlsRegion.top));
    expect(geometry.humanControlsRegion.top, closeTo(geometry.humanHandRegion.top, 0.001));
  });

  test('four-player side territories are symmetric around the centre', () {
    final geometry = MultiplayerBoardGeometry.fromSize(
      size: const Size(1200, 800),
      playerCount: 4,
    );
    final left = geometry.leftMeldRegion!;
    final right = geometry.rightMeldRegion;
    final centre = geometry.pilesRegion;

    expect(left.width, closeTo(right.width, 0.001));
    expect(left.left, closeTo(0, 0.001));
    expect(right.right, closeTo(1200, 0.001));
    expect(left.right, closeTo(centre.left, 0.001));
    expect(centre.right, closeTo(right.left, 0.001));
    expect(
      geometry.statusRegionFor(PlayerSeat.left)!.width,
      closeTo(geometry.statusRegionFor(PlayerSeat.right)!.width, 0.001),
    );
  });

  test('four-player centre remains between all meld territories', () {
    for (final size in [
      const Size(360, 640),
      const Size(320, 568),
      const Size(1200, 800),
    ]) {
      final geometry = MultiplayerBoardGeometry.fromSize(
        size: size,
        playerCount: 4,
      );
      final left = geometry.leftMeldRegion!;
      final right = geometry.rightMeldRegion;
      final centre = geometry.pilesRegion;

      expect(left.right, lessThanOrEqualTo(centre.left));
      expect(centre.right, lessThanOrEqualTo(right.left));
      expect(geometry.topMeldRegion.bottom, lessThanOrEqualTo(centre.top));
      expect(centre.bottom, lessThanOrEqualTo(geometry.humanMeldRegion.top));
      expect(centre.width, greaterThan(0));
      expect(centre.height, greaterThan(0));
    }
  });

  test('four-player meld territories remain reasonably balanced', () {
    for (final size in [
      const Size(360, 640),
      const Size(320, 568),
      const Size(1200, 800),
    ]) {
      final geometry = MultiplayerBoardGeometry.fromSize(
        size: size,
        playerCount: 4,
      );
      final areas = [
        geometry.topMeldRegion.width * geometry.topMeldRegion.height,
        geometry.rightMeldRegion.width * geometry.rightMeldRegion.height,
        geometry.humanMeldRegion.width * geometry.humanMeldRegion.height,
        geometry.leftMeldRegion!.width * geometry.leftMeldRegion!.height,
      ];
      expect(areas.reduce(min), greaterThan(0));
      expect(
        areas.reduce(max) / areas.reduce(min),
        lessThanOrEqualTo(1.18),
      );
    }
  });

  test('four-player human region protects supplied card height', () {
    final geometry = MultiplayerBoardGeometry.fromSize(
      size: const Size(360, 640),
      playerCount: 4,
      humanControlsWidth: 96,
      humanHandHeight: 92,
    );

    expect(geometry.humanHandRegion.height, greaterThanOrEqualTo(92));
    expect(
      geometry.humanControlsRegion.top,
      closeTo(geometry.humanHandRegion.top, 0.001),
    );
    expect(geometry.humanControlsRegion.right, lessThanOrEqualTo(360));
    expect(geometry.humanHandRegion.bottom, lessThanOrEqualTo(640));
  });

  test('short multiplayer boards keep every region non-negative and bounded', () {
    const sizes = [
      Size(320, 300),
      Size(320, 280),
      Size(640, 280),
      Size(390, 844),
      Size(1024, 900),
      Size(1, 1),
      Size(.5, .25),
    ];

    for (final size in sizes) {
      for (final playerCount in [3, 4]) {
        final geometry = MultiplayerBoardGeometry.fromSize(
          size: size,
          playerCount: playerCount,
        );
        final regions = <Rect>[
          geometry.humanHandRegion,
          geometry.humanControlsRegion,
          geometry.humanMeldRegion,
          geometry.topMeldRegion,
          geometry.rightMeldRegion,
          geometry.pilesRegion,
          if (geometry.leftMeldRegion != null) geometry.leftMeldRegion!,
          ...geometry.statusRegions.values,
        ];

        for (final region in regions) {
          expect(region.width, greaterThanOrEqualTo(0),
              reason: '$size $playerCount-player region has non-negative width');
          expect(region.height, greaterThanOrEqualTo(0),
              reason: '$size $playerCount-player region has non-negative height');
          expect(region.left, greaterThanOrEqualTo(-.001));
          expect(region.top, greaterThanOrEqualTo(-.001));
          expect(region.right, lessThanOrEqualTo(size.width + .001));
          expect(region.bottom, lessThanOrEqualTo(size.height + .001));
        }

        expect(
          geometry.topMeldRegion.bottom,
          lessThanOrEqualTo(geometry.humanMeldRegion.top + .001),
          reason: '$size $playerCount-player meld bands do not overlap',
        );
        expect(
          geometry.humanMeldRegion.bottom,
          lessThanOrEqualTo(geometry.humanHandRegion.top + .001),
          reason: '$size $playerCount-player meld and hand regions do not overlap',
        );
        expect(
          geometry.humanControlsRegion.bottom,
          lessThanOrEqualTo(size.height + .001),
          reason: '$size $playerCount-player controls remain on the board',
        );
      }
    }
  });

  test('normal multiplayer meld-band heights remain unchanged', () {
    final threePlayer = MultiplayerBoardGeometry.fromSize(
      size: const Size(390, 844),
      playerCount: 3,
    );
    final fourPlayer = MultiplayerBoardGeometry.fromSize(
      size: const Size(390, 844),
      playerCount: 4,
    );

    expect(threePlayer.topMeldRegion.height, closeTo(202.56, .001));
    expect(threePlayer.humanMeldRegion.height, closeTo(202.56, .001));
    expect(fourPlayer.topMeldRegion.height, closeTo(173.6147368, .001));
    expect(fourPlayer.humanMeldRegion.height, closeTo(173.6147368, .001));
  });

  test('hand and control preferences are bounded by a tiny board', () {
    final geometry = MultiplayerBoardGeometry.fromSize(
      size: const Size(320, 300),
      playerCount: 3,
      humanControlsWidth: 500,
      humanHandHeight: 500,
    );

    expect(geometry.humanHandRegion, const Rect.fromLTWH(0, 0, 0, 300));
    expect(geometry.humanControlsRegion, const Rect.fromLTWH(0, 0, 320, 300));
    expect(geometry.topMeldRegion.height, 0);
    expect(geometry.humanMeldRegion.height, 0);
    expect(geometry.pilesRegion.right, lessThanOrEqualTo(320));
    expect(geometry.rightMeldRegion.left, greaterThanOrEqualTo(0));
  });

  test('new geometry rejects unsupported player counts', () {
    expect(
      () => MultiplayerBoardGeometry.fromSize(
        size: const Size(360, 640),
        playerCount: 2,
      ),
      throwsArgumentError,
    );
  });
}
