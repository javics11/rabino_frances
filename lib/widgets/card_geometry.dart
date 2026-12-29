import 'dart:math' as math;

import 'package:flutter/rendering.dart';

/// Presentation-only dimensions shared by every card presentation.
class CardGeometry {
  static const double minCardWidth = 56;
  static const double maxCardWidth = 80;
  static const double cardAspectRatio = 1.5;
  static const CardGeometry desktop = CardGeometry._(80);

  final double cardWidth;

  const CardGeometry._(this.cardWidth);

  static CardGeometry fromWidth(
    double width, {
    bool allowBelowMinimum = false,
  }) => CardGeometry._(
        width.clamp(allowBelowMinimum ? 1 : minCardWidth, maxCardWidth)
            .toDouble(),
      );

  double get cardHeight => cardWidth * cardAspectRatio;
  double get cardMargin => cardWidth / 20;
  double get cardFootprintWidth => cardWidth + cardMargin * 2;
  double get horizontalMarginScale => cardFootprintWidth / cardWidth;
  Size get faceSize => Size(cardWidth, cardHeight);
  Size get outerSize => Size(cardFootprintWidth, cardHeight);

  /// The axis-aligned bounds of the outer card after a quarter-turn rotation.
  Size transformedOuterSize(int quarterTurns) =>
      quarterTurns.isOdd ? Size(cardHeight, cardFootprintWidth) : outerSize;

  Size rotatedOuterBounds(double radians) {
    final cosine = math.cos(radians).abs();
    final sine = math.sin(radians).abs();
    return Size(
      cosine * cardFootprintWidth + sine * cardHeight,
      sine * cardFootprintWidth + cosine * cardHeight,
    );
  }

  /// Recovers the card face width from a rendered outer-card rectangle.
  ///
  /// [rect] is the global axis-aligned bounds of CardWidget, including its
  /// horizontal margins. For a side seat, the card is quarter-turned first.
  static double faceWidthFromOuterRect(Rect rect, {int quarterTurns = 0}) {
    final outerWidth = quarterTurns.isOdd ? rect.height : rect.width;
    return outerWidth / (1 + 2 / 20);
  }

  /// Recovers face width from a slot that excludes CardWidget's margins.
  static double faceWidthFromFaceRect(Rect rect, {int quarterTurns = 0}) =>
      quarterTurns.isOdd ? rect.height : rect.width;
  double get horizontalMeldStep => cardWidth * .75;
  double get verticalExposedHeight => cardHeight * .20;
  double get verticalMeldWidth => cardFootprintWidth;
  double get handStackHeight => cardHeight + 5;
  double get handHeight => cardHeight + 10;

  double verticalMeldHeight(int cardCount) =>
      cardHeight + (cardCount - 1) * verticalExposedHeight;

  static CardGeometry fromConstraints(BoxConstraints constraints) {
    final shortest = constraints.biggest.shortestSide;
    final width = shortest.isFinite
        ? (shortest * .205).clamp(minCardWidth, maxCardWidth).toDouble()
        : maxCardWidth;
    return CardGeometry._(width);
  }

  /// Chooses presentation size while reserving space for both player zones,
  /// the shared table, and two minimum meld viewports.
  static CardGeometry fromBoardConstraints(BoxConstraints constraints) {
    final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 800;
    final height = constraints.maxHeight.isFinite ? constraints.maxHeight : 800;
    final widthBased = width * .15;
    final heightBased = (height - 406) / 4.5;
    final chosen = widthBased < heightBased ? widthBased : heightBased;
    return CardGeometry._(
      chosen.clamp(minCardWidth, maxCardWidth).toDouble(),
    );
  }

  /// Derives one shared geometry for all melds in a table area.
  ///
  /// The longest meld determines the largest card size that can fit while
  /// retaining the existing vertical exposure ratio.
  static CardGeometry forMeldArea({
    required double availableWidth,
    required double availableHeight,
    required int longestMeld,
    double? maxCardWidth,
    bool allowBelowMinimum = false,
  }) {
    final areaWidthLimit = availableWidth.isFinite
        ? (availableWidth * .15)
            .clamp(
              allowBelowMinimum ? 1.0 : minCardWidth,
              CardGeometry.maxCardWidth,
            )
            .toDouble()
        : CardGeometry.maxCardWidth;
    final widthLimit = maxCardWidth == null
        ? areaWidthLimit
        : areaWidthLimit
            .clamp(allowBelowMinimum ? 1.0 : minCardWidth, maxCardWidth)
            .toDouble();
    final count = longestMeld < 1 ? 1 : longestMeld;
    final fitWidth = availableHeight /
        (cardAspectRatio * (1 + .20 * (count - 1)));
    final minimumWidth = allowBelowMinimum ? 1.0 : minCardWidth;
    return CardGeometry._(
      fitWidth.clamp(minimumWidth, widthLimit).toDouble(),
    );
  }
}
