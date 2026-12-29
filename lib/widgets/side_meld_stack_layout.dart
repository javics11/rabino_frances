import 'dart:ui';

import '../models/meld.dart';
import 'card_geometry.dart';
import 'horizontal_meld_layout.dart';
import 'meld_display_projection.dart';
import 'meld_orientation.dart';

const double sideMeldStatusClearance = 4;
const double sideMeldStatusGeometryEpsilon = 0.01;
const double minimumSideMeldSpacing = 4;

final class SideMeldStackItem {
  final int meldIndex;
  final double top;
  final double width;
  final double height;
  final double baseWidth;
  final double baseHeight;
  final MeldDisplayProjection projection;

  const SideMeldStackItem({
    required this.meldIndex,
    required this.top,
    required this.width,
    required this.height,
    required this.baseWidth,
    required this.baseHeight,
    required this.projection,
  });
}

final class SideMeldStackLayout {
  final CardGeometry geometry;
  final List<SideMeldStackItem> items;
  final double meldSpacing;
  final double totalHeight;
  final double stackTop;

  const SideMeldStackLayout({
    required this.geometry,
    required this.items,
    required this.meldSpacing,
    required this.totalHeight,
    required this.stackTop,
  });
}

/// Fits individually rotated melds into one side player's vertical territory.
SideMeldStackLayout calculateSideMeldStackLayout({
  required List<Meld> melds,
  required MeldOrientation orientation,
  required double availableWidth,
  required double availableHeight,
  required double maxCardWidth,
  required bool reverseRun,
}) {
  final initialSpacing = meldSpacingForCount(melds.length);
  final widthLimit = maxCardWidth.clamp(1.0, CardGeometry.maxCardWidth).toDouble();

  SideMeldStackLayout candidate(double cardWidth, double spacing) {
    final geometry = CardGeometry.fromWidth(
      cardWidth,
      allowBelowMinimum: cardWidth < CardGeometry.minCardWidth,
    );
    final items = <SideMeldStackItem>[];
    var top = 0.0;
    for (var index = 0; index < melds.length; index++) {
      final projection = projectMeldForDisplay(
        meld: melds[index],
        compressionEnabled: true,
        availableExtent: orientation == MeldOrientation.vertical
            ? availableWidth
            : availableHeight,
        cardExtent: orientation == MeldOrientation.vertical
            ? geometry.cardHeight
            : geometry.cardWidth,
        exposedExtent: orientation == MeldOrientation.vertical
            ? geometry.verticalExposedHeight
            : geometry.horizontalMeldStep,
        reverseRun: reverseRun,
      );
      final baseWidth = orientation == MeldOrientation.vertical
          ? geometry.verticalMeldWidth
          : geometry.cardFootprintWidth +
              (projection.displayItemCount - 1) * geometry.horizontalMeldStep;
      final baseHeight = orientation == MeldOrientation.vertical
          ? projection.height
          : geometry.cardHeight;
      items.add(SideMeldStackItem(
        meldIndex: index,
        top: top,
        width: baseHeight,
        height: baseWidth,
        baseWidth: baseWidth,
        baseHeight: baseHeight,
        projection: projection,
      ));
      top += baseWidth + (index + 1 < melds.length ? spacing : 0);
    }
    return SideMeldStackLayout(
      geometry: geometry,
      items: List.unmodifiable(items),
      meldSpacing: spacing,
      totalHeight: top,
      stackTop: (availableHeight - top) / 2,
    );
  }

  bool fits(SideMeldStackLayout layout) =>
      layout.totalHeight <= availableHeight &&
      layout.items.every((item) => item.width <= availableWidth);

  final initial = candidate(widthLimit, initialSpacing);
  if (fits(initial)) return initial;

  var lowSpacing = minimumSideMeldSpacing;
  var highSpacing = initialSpacing;
  var best = candidate(widthLimit, lowSpacing);
  if (fits(best)) {
    for (var iteration = 0; iteration < 32; iteration++) {
      final spacing = (lowSpacing + highSpacing) / 2;
      final current = candidate(widthLimit, spacing);
      if (fits(current)) {
        best = current;
        lowSpacing = spacing;
      } else {
        highSpacing = spacing;
      }
    }
    return best;
  }

  var lowWidth = 1.0;
  var highWidth = widthLimit;
  best = candidate(lowWidth, minimumSideMeldSpacing);
  if (fits(best)) {
    for (var iteration = 0; iteration < 32; iteration++) {
      final width = (lowWidth + highWidth) / 2;
      final current = candidate(width, minimumSideMeldSpacing);
      if (fits(current)) {
        best = current;
        lowWidth = width;
      } else {
        highWidth = width;
      }
    }
  }
  return best;
}

/// Finds a readable status-label position around the already-centered stack.
///
/// The returned rectangle uses the same local coordinates as [areaRect] and
/// keeps [sideMeldStatusClearance] between the label and every meld. Returns
/// null when no such in-area position exists; callers keep their preferred
/// label position above the centered stack in that case.
Rect? placeSideStatusLabel({
  required SideMeldStackLayout layout,
  required Rect areaRect,
  required Rect preferredRect,
  required double innerWidth,
  double innerLeftInset = 0,
  double innerTopInset = 0,
  double gap = sideMeldStatusClearance,
}) {
  final meldRects = layout.items
      .map(
        (item) => Rect.fromLTWH(
          areaRect.left + innerLeftInset + (innerWidth - item.width) / 2,
          areaRect.top + innerTopInset + layout.stackTop + item.top,
          item.width,
          item.height,
        ),
      )
      .toList();
  bool isAvailable(Rect candidate) =>
      areaRect.contains(candidate.topLeft) &&
      areaRect.contains(candidate.bottomRight) &&
      meldRects.every(
        (meldRect) =>
            !meldRect
                .inflate(gap + sideMeldStatusGeometryEpsilon)
                .overlaps(candidate),
      );

  final left = areaRect.left + gap;
  final right = areaRect.right - preferredRect.width - gap;
  final top = areaRect.top + gap;
  final bottom = areaRect.bottom - preferredRect.height - gap;
  final candidateGap = gap + sideMeldStatusGeometryEpsilon * 2;
  final xCandidates = <double>{preferredRect.left, left, right};
  final yCandidates = <double>{preferredRect.top, top, bottom};
  for (final rect in meldRects) {
    xCandidates
      ..add(rect.left - preferredRect.width - candidateGap)
      ..add(rect.right + candidateGap);
    yCandidates
      ..add(rect.top - preferredRect.height - candidateGap)
      ..add(rect.bottom + candidateGap);
  }

  final candidates = [
    for (final x in xCandidates)
      for (final y in yCandidates)
        Rect.fromLTWH(x, y, preferredRect.width, preferredRect.height),
  ].where(isAvailable).toList();
  if (candidates.isEmpty) return null;

  candidates.sort((first, second) {
    final firstDistance = (first.center - preferredRect.center).distanceSquared;
    final secondDistance =
        (second.center - preferredRect.center).distanceSquared;
    return firstDistance.compareTo(secondDistance);
  });
  return candidates.first;
}
