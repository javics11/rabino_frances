import 'dart:ui';

import 'player_seat.dart';

/// Presentation geometry for the 3- and 4-player meld territories.
class MultiplayerBoardGeometry {
  static const fourPlayerHorizontalMeldHeightBias = 1.08;

  final Size size;
  final Rect humanHandRegion;
  final Rect humanControlsRegion;
  final Rect humanMeldRegion;
  final Rect topMeldRegion;
  final Rect rightMeldRegion;
  final Rect? leftMeldRegion;
  final Rect pilesRegion;
  final Map<PlayerSeat, Rect> statusRegions;

  const MultiplayerBoardGeometry({
    required this.size,
    required this.humanHandRegion,
    required this.humanControlsRegion,
    required this.humanMeldRegion,
    required this.topMeldRegion,
    required this.rightMeldRegion,
    required this.leftMeldRegion,
    required this.pilesRegion,
    required this.statusRegions,
  });

  Rect? meldRegionFor(PlayerSeat seat) => switch (seat) {
        PlayerSeat.bottom => humanMeldRegion,
        PlayerSeat.top => topMeldRegion,
        PlayerSeat.right => rightMeldRegion,
        PlayerSeat.left => leftMeldRegion,
      };

  Rect? statusRegionFor(PlayerSeat seat) => statusRegions[seat];

  static MultiplayerBoardGeometry fromSize({
    required Size size,
    required int playerCount,
    double? humanControlsWidth,
    double? humanHandHeight,
  }) {
    if (playerCount != 3 && playerCount != 4) {
      throw ArgumentError.value(playerCount, 'playerCount');
    }
    if (size.width <= 0 || size.height <= 0) {
      throw ArgumentError.value(size, 'size');
    }

    final calculatedHumanHandHeight =
        (size.height * .14).clamp(76.0, 96.0).toDouble();
    final requestedHumanHandHeight = humanHandHeight == null ||
            humanHandHeight <= calculatedHumanHandHeight
        ? calculatedHumanHandHeight
        : humanHandHeight;
    final actualHumanHandHeight =
        requestedHumanHandHeight.clamp(0.0, size.height).toDouble();
    final actualControlsWidth =
        (humanControlsWidth ?? 40.0).clamp(0.0, size.width).toDouble();
    final handControlsGap =
        8.0.clamp(0.0, size.width - actualControlsWidth).toDouble();
    final actualHumanHandWidth =
        (size.width - actualControlsWidth - handControlsGap)
            .clamp(0.0, size.width)
            .toDouble();
    final humanHandRegion = Rect.fromLTWH(
      0,
      size.height - actualHumanHandHeight,
      actualHumanHandWidth,
      actualHumanHandHeight,
    );
    final humanControlsRegion = Rect.fromLTWH(
      humanHandRegion.right + handControlsGap,
      humanHandRegion.top,
      actualControlsWidth,
      actualHumanHandHeight,
    );
    final preferredPilesWidth = playerCount == 3
        ? (size.width * .25).clamp(76.0, 110.0).toDouble()
        : (size.width * .18).clamp(96.0, 140.0).toDouble();
    final pilesWidth = preferredPilesWidth.clamp(0.0, size.width).toDouble();
    final maximumMeldBandHeight =
        ((humanControlsRegion.top - size.height * .08) / 2)
            .clamp(0.0, size.height)
            .toDouble();
    final fourPlayerSideWidth = (size.width - pilesWidth) / 2;
    final equalAreaMeldBandHeight = fourPlayerSideWidth *
        humanControlsRegion.top /
        (size.width + 2 * fourPlayerSideWidth);
    final fourPlayerPreferredBandHeight =
        equalAreaMeldBandHeight * fourPlayerHorizontalMeldHeightBias;
    final preferredMeldBandHeight = playerCount == 4
        ? (fourPlayerPreferredBandHeight < 96
            ? 96.0
            : fourPlayerPreferredBandHeight)
        : (size.height * .24 < 120 ? 120.0 : size.height * .24);
    // On short boards the physical maximum can be below the usual minimum.
    // Use that maximum rather than passing invalid bounds to clamp().
    final meldBandHeight = preferredMeldBandHeight
        .clamp(0.0, maximumMeldBandHeight)
        .toDouble();
    final topHeight = meldBandHeight;
    final topMeldRegion = Rect.fromLTWH(0, 0, size.width, topHeight);
    final humanMeldRegion = Rect.fromLTWH(
      0,
      humanControlsRegion.top - meldBandHeight,
      size.width,
      meldBandHeight,
    );
    final middleTop = topMeldRegion.bottom;
    final middleBottom = humanMeldRegion.top;
    final middleHeight = middleBottom - middleTop;
    final sideWidth = (size.width - pilesWidth) / 2;

    final Rect pilesRegion;
    final Rect rightMeldRegion;
    Rect? leftMeldRegion;
    if (playerCount == 3) {
      pilesRegion = Rect.fromLTWH(0, middleTop, pilesWidth, middleHeight);
      rightMeldRegion = Rect.fromLTWH(
        pilesRegion.right,
        middleTop,
        size.width - pilesRegion.right,
        middleHeight,
      );
    } else {
      pilesRegion = Rect.fromLTWH(
        sideWidth,
        middleTop,
        size.width - sideWidth * 2,
        middleHeight,
      );
      leftMeldRegion = Rect.fromLTWH(0, middleTop, sideWidth, middleHeight);
      rightMeldRegion = Rect.fromLTWH(
        pilesRegion.right,
        middleTop,
        sideWidth,
        middleHeight,
      );
    }

    final preferredStatusHeight = (middleHeight * .28).clamp(24.0, 42.0).toDouble();
    final maximumStatusHeight = middleHeight < 42 ? middleHeight : 42.0;
    final statusHeight =
        preferredStatusHeight.clamp(0.0, maximumStatusHeight).toDouble();
    final preferredStatusWidth =
        (playerCount == 3 ? rightMeldRegion.width : rightMeldRegion.width - 8)
            .clamp(40.0, 116.0)
            .toDouble();
    final statusWidth = preferredStatusWidth
        .clamp(0.0, rightMeldRegion.width)
        .toDouble();

    Rect boundedStatusRect(Rect region, double requestedLeft, double requestedTop) {
      final width = statusWidth.clamp(0.0, region.width).toDouble();
      final height = statusHeight.clamp(0.0, region.height).toDouble();
      final left = requestedLeft.clamp(region.left, region.right - width).toDouble();
      final top = requestedTop.clamp(region.top, region.bottom - height).toDouble();
      return Rect.fromLTWH(left, top, width, height);
    }

    final statusRegions = <PlayerSeat, Rect>{
      PlayerSeat.top: boundedStatusRect(
        topMeldRegion,
        playerCount == 4 ? topMeldRegion.left + 6 : size.width - statusWidth - 6,
        topMeldRegion.top + 6,
      ),
      PlayerSeat.right: boundedStatusRect(
        rightMeldRegion,
        rightMeldRegion.right - statusWidth - 4,
        rightMeldRegion.bottom - statusHeight - 6,
      ),
    };
    if (leftMeldRegion != null) {
      statusRegions[PlayerSeat.left] = boundedStatusRect(
        leftMeldRegion,
        leftMeldRegion.left + 4,
        leftMeldRegion.bottom - statusHeight - 6,
      );
    }

    return MultiplayerBoardGeometry(
      size: size,
      humanHandRegion: humanHandRegion,
      humanControlsRegion: humanControlsRegion,
      humanMeldRegion: humanMeldRegion,
      topMeldRegion: topMeldRegion,
      rightMeldRegion: rightMeldRegion,
      leftMeldRegion: leftMeldRegion,
      pilesRegion: pilesRegion,
      statusRegions: statusRegions,
    );
  }
}
