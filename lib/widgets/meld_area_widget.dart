import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/card.dart';
import '../models/meld.dart';
import '../models/spanish_suit.dart';
import '../presentation/player_seat.dart';
import 'meld_widget.dart';
import 'meld_orientation.dart';
import 'card_geometry.dart';
import 'meld_display_projection.dart';
import 'horizontal_meld_layout.dart';
import 'side_meld_stack_layout.dart';

class MeldAreaWidget extends StatelessWidget {
  static const double topInset = 2.5;
  static const double borderWidth = 2;
  static final Meld _standardInitialSizeMeld = Meld(cards: const [
    CardModel(id: -101, rank: 7, suit: SpanishSuit.oros),
    CardModel(id: -102, rank: 7, suit: SpanishSuit.copas),
    CardModel(id: -103, rank: 7, suit: SpanishSuit.bastos),
  ]);

  /// Fits one standard three-card meld using the same local fitting path as
  /// an unrotated human meld area. This reference is independent of the
  /// currently played melds and is used as the shared maximum for every seat.
  static CardGeometry fitSingleStandardMeldGeometry({
    required MeldOrientation orientation,
    required double availableWidth,
    required double availableHeight,
    required double maxCardWidth,
  }) {
    final contentWidth = (availableWidth - 2 * borderWidth)
        .clamp(0, double.infinity)
        .toDouble();
    final contentHeight =
        (availableHeight - topInset - topInset - borderWidth)
            .clamp(0, double.infinity)
            .toDouble();
    final standardMelds = [_standardInitialSizeMeld];

    if (orientation == MeldOrientation.vertical) {
      return fitVerticalMeldAreaGeometry(
        melds: standardMelds,
        availableWidth: contentWidth,
        availableHeight: contentHeight,
        maxCardWidth: maxCardWidth,
        meldSpacing: meldSpacingForCount(standardMelds.length),
        reverseRun: false,
      );
    }

    return calculateHorizontalMeldLayout(
      melds: standardMelds,
      availableWidth: contentWidth,
      availableHeight: contentHeight,
      maxCardWidth: maxCardWidth,
      reverseRun: false,
      rotationQuarterTurns: 0,
    ).geometry;
  }

  final List<Meld> melds;
  final String emptyText;
  final Color borderColor;

  /// Allows GameScreen to know where this widget is.
  final GlobalKey? areaKey;
  final List<GlobalKey>? meldKeys;
  final List<List<GlobalKey>>? meldCardKeys;
  final Set<int> hiddenCardIds;
  final int? hoveredMeldIndex;
  final bool? hoveredMeldBefore;
  final int? newMeldInsertionIndex;
  final int? newMeldInsertionRow;
  final void Function(int, Offset)? onMeldTapped;
  final ValueChanged<Offset>? onAreaTapped;
  final MeldOrientation orientation;
  final CardGeometry geometry;
  final double? availableHeight;
  final double? availableWidth;
  final double? maxCardWidth;
  final bool clipContent;
  final bool lockCardWidth;
  final int rotationQuarterTurns;
  final bool stackMeldsVertically;
  final double reservedTopSpace;
  final double reservedBottomSpace;

  const MeldAreaWidget({
    super.key,
    required this.melds,
    required this.emptyText,
    this.borderColor = Colors.white54,
    this.areaKey,
    this.meldKeys,
    this.meldCardKeys,
    this.hiddenCardIds = const {},
    this.hoveredMeldIndex,
    this.hoveredMeldBefore,
    this.newMeldInsertionIndex,
    this.newMeldInsertionRow,
    this.onMeldTapped,
    this.onAreaTapped,
    this.orientation = MeldOrientation.horizontal,
    this.geometry = CardGeometry.desktop,
    this.availableHeight,
    this.availableWidth,
    this.maxCardWidth,
    this.clipContent = false,
    this.lockCardWidth = false,
    this.rotationQuarterTurns = 0,
    this.stackMeldsVertically = false,
    this.reservedTopSpace = 0,
    this.reservedBottomSpace = 0,
  });

  @override
  Widget build(BuildContext context) {
    final longestMeld = melds.isEmpty
        ? 0
        : melds
            .map((meld) => meld.cards.length)
            .reduce((first, second) => first > second ? first : second);
    final areaHeight = availableHeight ??
        (longestMeld == 0
            ? geometry.cardHeight
            : geometry.verticalMeldHeight(longestMeld));
    final contentTopInset = topInset + reservedTopSpace;
    final contentBottomInset = topInset + borderWidth + reservedBottomSpace;
    final contentAvailableHeight =
        (areaHeight - contentTopInset - contentBottomInset)
        .clamp(0, double.infinity)
        .toDouble();
    // Keep the side stack's alignment viewport symmetric around the full area.
    final fullContentAvailableHeight =
        (areaHeight - 2 * topInset)
            .clamp(0, double.infinity)
            .toDouble();
    final widthLimit = availableWidth ?? double.infinity;
    final rotatedAvailableExtent =
        !widthLimit.isFinite
            ? contentAvailableHeight
            : ((widthLimit - 2 * borderWidth)
                .clamp(0, double.infinity)
                .toDouble());
    final tableFitHeight = orientation == MeldOrientation.vertical &&
            rotationQuarterTurns.isOdd &&
            rotatedAvailableExtent < contentAvailableHeight
        ? rotatedAvailableExtent
        : contentAvailableHeight;
    final verticalSpacing = meldSpacingForCount(melds.length);
    final seat = _seatForTurns(rotationQuarterTurns);
    final reverseRun = orientation.reversesForSeat(seat);
    final isSideMeldStack = stackMeldsVertically &&
        rotationQuarterTurns.isOdd &&
        melds.isNotEmpty &&
        widthLimit.isFinite;
    final tableGeometry = orientation == MeldOrientation.vertical &&
            !lockCardWidth &&
            !isSideMeldStack
        ? fitVerticalMeldAreaGeometry(
            melds: melds,
            availableWidth: widthLimit.isFinite
                ? (widthLimit - 2 * borderWidth)
                    .clamp(0, double.infinity)
                    .toDouble()
                : double.infinity,
            availableHeight: tableFitHeight,
            maxCardWidth: maxCardWidth ?? geometry.cardWidth,
            meldSpacing: verticalSpacing,
            reverseRun: reverseRun,
          )
        : geometry;
    final verticalCardFaceWidth =
        tableGeometry.cardWidth - 2 * tableGeometry.cardMargin;
    final sideMeldLayout = isSideMeldStack
        ? calculateSideMeldStackLayout(
            melds: melds,
            orientation: orientation,
            availableWidth: (widthLimit - 2 * borderWidth)
                .clamp(0, double.infinity)
                .toDouble(),
            availableHeight: fullContentAvailableHeight,
            maxCardWidth: maxCardWidth ?? geometry.cardWidth,
            reverseRun: reverseRun,
          )
        : null;
    final horizontalLayout = orientation == MeldOrientation.horizontal &&
            sideMeldLayout == null &&
            melds.isNotEmpty &&
            (availableWidth ?? double.infinity).isFinite
        ? calculateHorizontalMeldLayout(
            melds: melds,
            availableWidth: ((availableWidth ?? 0) - 2 * borderWidth)
                .clamp(0, double.infinity)
                .toDouble(),
            availableHeight: contentAvailableHeight,
            maxCardWidth: maxCardWidth ?? geometry.cardWidth,
            reverseRun: reverseRun,
            rotationQuarterTurns: rotationQuarterTurns,
          )
        : null;
    final contentHeight = orientation == MeldOrientation.vertical && melds.isNotEmpty
        ? melds
              .map((meld) => tableGeometry.verticalMeldHeight(meld.cards.length))
              .reduce((first, second) => first > second ? first : second)
        : tableGeometry.cardHeight;
    final meldHeight = availableHeight ?? contentHeight + topInset * 2;
    return GestureDetector(
      key: areaKey,
      behavior: HitTestBehavior.deferToChild,
      onTapDown: onAreaTapped == null
          ? null
          : (details) => onAreaTapped!(details.globalPosition),
      child: SizedBox(
        height: meldHeight,
        width: double.infinity,
        child: Stack(
          clipBehavior: clipContent ? Clip.hardEdge : Clip.none,
          children: [
            // Background of the meld area
            Positioned.fill(
              child: Container(
                key: const ValueKey('meld-area-surface'),
                decoration: BoxDecoration(
                  border: Border.all(color: borderColor, width: borderWidth),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),

            if (melds.isEmpty)
              Center(
                child: Text(
                  emptyText,
                  style: TextStyle(
                    color: borderColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              )
            else if (sideMeldLayout != null)
              Padding(
                padding: EdgeInsets.only(
                  left: borderWidth,
                  right: borderWidth,
                  top: topInset,
                  bottom: topInset,
                ),
                child: _buildSideMeldStack(
                  layout: sideMeldLayout,
                  availableWidth: (widthLimit - 2 * borderWidth)
                      .clamp(0, double.infinity)
                      .toDouble(),
                  availableHeight: fullContentAvailableHeight,
                ),
              )
            else if (horizontalLayout != null)
              Padding(
                padding: EdgeInsets.only(
                  left: borderWidth,
                  right: borderWidth,
                  top: contentTopInset,
                  bottom: contentBottomInset,
                ),
                child: _buildHorizontalLayout(
                  layout: horizontalLayout,
                  contentWidth: ((availableWidth ?? 0) - 2 * borderWidth)
                      .clamp(0, double.infinity)
                      .toDouble(),
                ),
              )
            else
              Padding(
                padding: EdgeInsets.only(
                  left: borderWidth,
                  right: borderWidth,
                  top: contentTopInset,
                  bottom: contentBottomInset,
                ),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: IntrinsicWidth(
                      child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (int index = 0; index <= melds.length; index++) ...[
                          if (newMeldInsertionIndex == index)
                            const _MeldInsertionIndicator(),
                          if (index < melds.length)
                            Builder(
                              builder: (context) {
                                final projection = projectMeldForDisplay(
                                  meld: melds[index],
                                  compressionEnabled:
                                      orientation == MeldOrientation.vertical,
                                  availableExtent:
                                      orientation == MeldOrientation.vertical
                                          ? tableFitHeight
                                          : double.infinity,
                                  cardExtent: tableGeometry.cardHeight,
                                  exposedExtent:
                                      orientation == MeldOrientation.vertical
                                          ? tableGeometry.verticalExposedHeight
                                          : tableGeometry.horizontalMeldStep,
                                  reverseRun: reverseRun,
                                );
                              final meldWidth =
                                  orientation == MeldOrientation.vertical
                                      ? tableGeometry.verticalMeldWidth
                                      : tableGeometry.cardFootprintWidth +
                                          (projection.displayItemCount - 1) *
                                              tableGeometry.horizontalMeldStep;
                              final meldHeight =
                                  orientation == MeldOrientation.vertical
                                      ? projection.height
                                      : tableGeometry.cardHeight;
                              return Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal:
                                      meldSpacingForCount(melds.length) / 2,
                                ),
                                child: AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                color: Colors.transparent,
                                child: _rotateMeldPresentation(
                                  rotationQuarterTurns,
                                  meldWidth,
                                  meldHeight,
                                  Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Positioned(
                                      key: ValueKey(
                                        'meld-hover-highlight-$index',
                                      ),
                                      left: orientation == MeldOrientation.vertical
                                          ? tableGeometry.cardMargin
                                          : 0,
                                      top: 0,
                                      width: orientation == MeldOrientation.vertical
                                          ? verticalCardFaceWidth
                                          : null,
                                      height: orientation == MeldOrientation.vertical
                                          ? projection.height
                                          : null,
                                      right: orientation == MeldOrientation.horizontal
                                          ? 0
                                          : null,
                                      bottom: orientation == MeldOrientation.horizontal
                                          ? 0
                                          : null,
                                      child: IgnorePointer(
                                        child: ColoredBox(
                                          color: hoveredMeldIndex == index
                                              ? Colors.lightGreenAccent.withValues(
                                                  alpha: 0.45,
                                                )
                                              : Colors.transparent,
                                        ),
                                      ),
                                    ),
                                    MeldWidget(
                                      meldKey: meldKeys != null
                                          ? meldKeys![index]
                                          : null,
                                      meld: melds[index],
                                      orientation: orientation,
                                      geometry: tableGeometry,
                                      projection: projection,
                                      cardKeys: meldCardKeys != null
                                          ? meldCardKeys![index]
                                          : null,
                                      hiddenCardIds: hiddenCardIds,
                                      onTap: onMeldTapped == null
                                          ? null
                                          : (position) =>
                                              onMeldTapped!(index, position),
                                    ),
                                    Positioned(
                                      key: ValueKey(
                                        'meld-hover-border-$index',
                                      ),
                                      left: orientation == MeldOrientation.vertical
                                          ? tableGeometry.cardMargin
                                          : 0,
                                      top: 0,
                                      width: orientation == MeldOrientation.vertical
                                          ? verticalCardFaceWidth
                                          : null,
                                      height: orientation == MeldOrientation.vertical
                                          ? projection.height
                                          : null,
                                      right: orientation == MeldOrientation.horizontal
                                          ? 0
                                          : null,
                                      bottom: orientation == MeldOrientation.horizontal
                                          ? 0
                                          : null,
                                      child: IgnorePointer(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                              color: hoveredMeldIndex == index
                                                  ? Colors.green.shade900
                                                  : Colors.transparent,
                                              width: 3,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (hoveredMeldIndex == index &&
                                        hoveredMeldBefore != null)
                                      Positioned(
                                        key: ValueKey(
                                          'meld-directional-highlight-$index',
                                        ),
                                        left: orientation == MeldOrientation.vertical
                                            ? tableGeometry.cardMargin
                                            : orientation == MeldOrientation.horizontal &&
                                                    hoveredMeldBefore == true
                                                ? 0
                                                : null,
                                        right: orientation == MeldOrientation.vertical
                                            ? null
                                            : orientation == MeldOrientation.horizontal &&
                                                    hoveredMeldBefore == false
                                                ? 0
                                                : null,
                                        top: orientation == MeldOrientation.horizontal ||
                                                (orientation == MeldOrientation.vertical &&
                                                    hoveredMeldBefore == true)
                                            ? 0
                                            : null,
                                        bottom: orientation == MeldOrientation.horizontal ||
                                                (orientation == MeldOrientation.vertical &&
                                                    hoveredMeldBefore == false)
                                            ? 0
                                            : null,
                                        width: orientation == MeldOrientation.vertical
                                            ? verticalCardFaceWidth
                                            : 8,
                                        height: orientation == MeldOrientation.vertical
                                            ? 8
                                            : null,
                                        child: IgnorePointer(
                                          child: ColoredBox(
                                            color: Colors.green.shade900,
                                          ),
                                        ),
                                      ),
                                  ],
                                  ),
                                ),
                                ),
                              );
                              },
                            ),
                        ],
                      ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSideMeldStack({
    required SideMeldStackLayout layout,
    required double availableWidth,
    required double availableHeight,
  }) {
    final geometry = layout.geometry;
    return SizedBox(
      width: availableWidth,
      height: availableHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final item in layout.items)
            Positioned(
              left: (availableWidth - item.width) / 2,
              top: layout.stackTop + item.top,
              width: item.width,
              height: item.height,
              child: _rotateMeldPresentation(
                rotationQuarterTurns,
                item.baseWidth,
                item.baseHeight,
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      key: ValueKey('meld-hover-highlight-${item.meldIndex}'),
                      child: IgnorePointer(
                        child: ColoredBox(
                          color: hoveredMeldIndex == item.meldIndex
                              ? Colors.lightGreenAccent.withValues(alpha: 0.45)
                              : Colors.transparent,
                        ),
                      ),
                    ),
                    MeldWidget(
                      meldKey: meldKeys != null
                          ? meldKeys![item.meldIndex]
                          : null,
                      meld: melds[item.meldIndex],
                      orientation: orientation,
                      geometry: geometry,
                      projection: item.projection,
                      cardKeys: meldCardKeys != null
                          ? meldCardKeys![item.meldIndex]
                          : null,
                      hiddenCardIds: hiddenCardIds,
                      onTap: onMeldTapped == null
                          ? null
                          : (position) =>
                              onMeldTapped!(item.meldIndex, position),
                    ),
                    Positioned.fill(
                      key: ValueKey('meld-hover-border-${item.meldIndex}'),
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: hoveredMeldIndex == item.meldIndex
                                  ? Colors.green.shade900
                                  : Colors.transparent,
                              width: 3,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHorizontalLayout({
    required HorizontalMeldLayout layout,
    required double contentWidth,
  }) {
    final geometry = layout.geometry;
    final contentHeight = layout.rowHeights.fold(
          0.0,
          (total, height) => total + height,
        ) +
        (layout.rowCount > 1 ? (layout.rowCount - 1) * horizontalMeldRowGap : 0);
    final showInsertionIndicator = newMeldInsertionIndex != null &&
        newMeldInsertionRow != null &&
        newMeldInsertionRow! < layout.rows.length;
    final row = showInsertionIndicator ? layout.rows[newMeldInsertionRow!] : null;
    final rowOffset = row == null
        ? 0.0
        : ((contentWidth - layout.rowWidths[newMeldInsertionRow!]) / 2)
            .clamp(0, double.infinity)
            .toDouble();
    final insertionX = row == null
        ? null
        : newMeldInsertionIndex! <= row.first.meldIndex
            ? rowOffset + row.first.x
            : newMeldInsertionIndex! > row.last.meldIndex
                ? rowOffset + row.last.x + row.last.width
                : rowOffset +
                    row.firstWhere(
                      (item) => item.meldIndex >= newMeldInsertionIndex!,
                    ).x;

    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: contentWidth,
        height: contentHeight,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final item in layout.items)
              Positioned(
                left: ((contentWidth - layout.rowWidths[item.rowIndex]) / 2)
                        .clamp(0, double.infinity)
                        .toDouble() +
                    item.x,
                top: layout.rowTop(item.rowIndex),
                width: item.width,
                height: item.height,
                child: _rotateMeldPresentation(
                  rotationQuarterTurns,
                  geometry.cardFootprintWidth +
                      (item.projection.displayItemCount - 1) *
                          geometry.horizontalMeldStep,
                  geometry.cardHeight,
                  Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      key: ValueKey('meld-hover-highlight-${item.meldIndex}'),
                      child: IgnorePointer(
                        child: ColoredBox(
                          color: hoveredMeldIndex == item.meldIndex
                              ? Colors.lightGreenAccent.withValues(alpha: 0.45)
                              : Colors.transparent,
                        ),
                      ),
                    ),
                    MeldWidget(
                      meldKey: meldKeys != null
                          ? meldKeys![item.meldIndex]
                          : null,
                      meld: melds[item.meldIndex],
                      orientation: MeldOrientation.horizontal,
                      geometry: geometry,
                      projection: item.projection,
                      cardKeys: meldCardKeys != null
                          ? meldCardKeys![item.meldIndex]
                          : null,
                      onTap: onMeldTapped == null
                          ? null
                          : (position) =>
                              onMeldTapped!(item.meldIndex, position),
                    ),
                    Positioned.fill(
                      key: ValueKey('meld-hover-border-${item.meldIndex}'),
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: hoveredMeldIndex == item.meldIndex
                                  ? Colors.green.shade900
                                  : Colors.transparent,
                              width: 3,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                    if (hoveredMeldIndex == item.meldIndex &&
                        hoveredMeldBefore != null)
                      Positioned(
                        key: ValueKey(
                          'meld-directional-highlight-${item.meldIndex}',
                        ),
                        left: hoveredMeldBefore == true ? 0 : null,
                        right: hoveredMeldBefore == false ? 0 : null,
                        top: 0,
                        bottom: 0,
                        width: 8,
                        child: IgnorePointer(
                          child: ColoredBox(color: Colors.green.shade900),
                        ),
                      ),
                  ],
                  ),
                ),
              ),
            if (insertionX != null)
              Positioned(
                left: insertionX,
                top: layout.rowTop(newMeldInsertionRow!),
                child: const _MeldInsertionIndicator(),
              ),
          ],
        ),
      ),
    );
  }
}

PlayerSeat _seatForTurns(int turns) => switch (turns % 4) {
      0 => PlayerSeat.bottom,
      1 => PlayerSeat.left,
      2 => PlayerSeat.top,
      _ => PlayerSeat.right,
    };

CardGeometry fitVerticalMeldAreaGeometry({
  required List<Meld> melds,
  required double availableWidth,
  required double availableHeight,
  required double maxCardWidth,
  required double meldSpacing,
  required bool reverseRun,
}) {
  var selectedWidth = maxCardWidth
      .clamp(1.0, CardGeometry.maxCardWidth)
      .toDouble();
  if (melds.isEmpty) {
    return CardGeometry.fromWidth(
      selectedWidth,
      allowBelowMinimum: selectedWidth < CardGeometry.minCardWidth,
    );
  }

  bool fits(double cardWidth) {
    final geometry = CardGeometry.fromWidth(
      cardWidth,
      allowBelowMinimum: cardWidth < CardGeometry.minCardWidth,
    );
    // The non-side vertical layout wraps every meld in symmetric half-spacing
    // padding. That adds one full spacing unit per meld, including the two
    // outer edges of the row.
    final totalWidth = melds.length * (geometry.verticalMeldWidth + meldSpacing);
    if (totalWidth > availableWidth) return false;
    for (final meld in melds) {
      final projection = projectMeldForDisplay(
        meld: meld,
        compressionEnabled: true,
        availableExtent: availableHeight,
        cardExtent: geometry.cardHeight,
        exposedExtent: geometry.verticalExposedHeight,
        reverseRun: reverseRun,
      );
      if (projection.height > availableHeight) return false;
    }
    return true;
  }

  if (!fits(selectedWidth) && fits(1)) {
    var low = 1.0;
    var high = selectedWidth;
    for (var iteration = 0; iteration < 32; iteration++) {
      final middle = (low + high) / 2;
      if (fits(middle)) {
        low = middle;
      } else {
        high = middle;
      }
    }
    selectedWidth = low;
  } else if (!fits(selectedWidth)) {
    selectedWidth = 1;
  }

  return CardGeometry.fromWidth(
    selectedWidth,
    allowBelowMinimum: selectedWidth < CardGeometry.minCardWidth,
  );
}

Widget _rotateMeldPresentation(
  int quarterTurns,
  double baseWidth,
  double baseHeight,
  Widget child,
) {
  final turns = quarterTurns % 4;
  final swapsDimensions = turns.isOdd;
  if (turns == 0) {
    return SizedBox(width: baseWidth, height: baseHeight, child: child);
  }
  return SizedBox(
    width: swapsDimensions ? baseHeight : baseWidth,
    height: swapsDimensions ? baseWidth : baseHeight,
    child: OverflowBox(
      minWidth: baseWidth,
      maxWidth: baseWidth,
      minHeight: baseHeight,
      maxHeight: baseHeight,
      child: Transform.rotate(
        angle: turns * math.pi / 2,
        alignment: Alignment.center,
        child: SizedBox(
          width: baseWidth,
          height: baseHeight,
          child: child,
        ),
      ),
    ),
  );
}

class _MeldInsertionIndicator extends StatelessWidget {
  const _MeldInsertionIndicator();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 0,
      height: 96,
      child: OverflowBox(
        maxWidth: 4,
        minWidth: 4,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.lightGreenAccent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}
