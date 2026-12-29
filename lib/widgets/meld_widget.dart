import 'package:flutter/material.dart';

import '../models/meld.dart';
import 'card_widget.dart';
import 'meld_orientation.dart';
import 'card_geometry.dart';
import 'meld_display_projection.dart';

class MeldWidget extends StatelessWidget {
  static double verticalMeldHeight(
    int cardCount, [CardGeometry geometry = CardGeometry.desktop]
  ) => geometry.verticalMeldHeight(cardCount);

  final Meld meld;
  final ValueChanged<Offset>? onTap;
  final GlobalKey? meldKey;
  final List<GlobalKey>? cardKeys;
  final Set<int> hiddenCardIds;
  /// Presentation-only orientation for this meld.
  final MeldOrientation orientation;
  final CardGeometry geometry;
  final MeldDisplayProjection? projection;

  const MeldWidget({
    super.key,
    required this.meld,
    this.onTap,
    this.meldKey,
    this.cardKeys,
    this.hiddenCardIds = const {},
    this.orientation = MeldOrientation.horizontal,
    this.geometry = CardGeometry.desktop,
    this.projection,
  });

  @override
  Widget build(BuildContext context) {
    final isVertical = orientation == MeldOrientation.vertical;
    final displayProjection = projection ??
        projectMeldForDisplay(
          meld: meld,
          compressionEnabled: isVertical,
          availableExtent: double.infinity,
          cardExtent: geometry.cardHeight,
          exposedExtent: isVertical
              ? geometry.verticalExposedHeight
              : geometry.horizontalMeldStep,
        );
    final totalWidth = isVertical
        ? geometry.verticalMeldWidth
        : geometry.cardFootprintWidth +
            (displayProjection.displayItemCount - 1) *
                geometry.horizontalMeldStep;
    final totalHeight = isVertical
        ? displayProjection.height
        : geometry.cardHeight;

    final meldFace = GestureDetector(
      key: meldKey,
      onTapDown: onTap == null
          ? null
          : (details) => onTap!(details.globalPosition),
      child: SizedBox(
        width: totalWidth,
        height: totalHeight,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (displayProjection case final MeldDisplayProjection projection) ...[
              if (!isVertical)
                for (final entry in projection.items.indexed)
                  if (entry.$2 case MeldDisplayCard(:final cardIndex, :final card))
                    Positioned(
                      key: ValueKey(card.id),
                      left: entry.$1 * geometry.horizontalMeldStep,
                      top: 0,
                      child: Opacity(
                        opacity: hiddenCardIds.contains(card.id) ? 0 : 1,
                        child: CardWidget(
                          key: cardKeys != null ? cardKeys![cardIndex] : null,
                          card: card,
                          selected: false,
                          geometry: geometry,
                          cornerLayout: CardCornerLayout.vertical,
                        ),
                      ),
                    )
                  else if (entry.$2 case MeldDisplayHiddenSpan(
                        startIndex: final startIndex,
                        endIndex: final endIndex,
                      ))
                    Positioned(
                      key: ValueKey('meld-hidden-span-$startIndex-$endIndex'),
                      left: entry.$1 * geometry.horizontalMeldStep,
                      top: 0,
                      child: _buildHiddenSpan(
                        startIndex: startIndex,
                        endIndex: endIndex,
                        vertical: false,
                      ),
                    ),
              if (isVertical)
              for (final entry in projection.items.indexed)
                if (entry.$2 case MeldDisplayCard(:final cardIndex, :final card))
                  Positioned(
                    key: ValueKey(card.id),
                    left: 0,
                    top: entry.$1 * geometry.verticalExposedHeight,
                    child: Opacity(
                      opacity: hiddenCardIds.contains(card.id) ? 0 : 1,
                      child: CardWidget(
                        key: cardKeys != null ? cardKeys![cardIndex] : null,
                        card: card,
                        selected: false,
                        geometry: geometry,
                        cornerLayout: CardCornerLayout.horizontal,
                      ),
                    ),
                  )
                else if (entry.$2 case MeldDisplayHiddenSpan(
                      startIndex: final startIndex,
                      endIndex: final endIndex,
                    ))
                  Positioned(
                    key: ValueKey('meld-hidden-span-$startIndex-$endIndex'),
                    left: 0,
                    top: entry.$1 * geometry.verticalExposedHeight,
                    child: _buildHiddenSpan(
                      startIndex: startIndex,
                      endIndex: endIndex,
                      vertical: true,
                    ),
                  ),
            ],
          ],
        ),
      ),
    );
    return meldFace;
  }

  Widget _buildHiddenSpan({
    required int startIndex,
    required int endIndex,
    required bool vertical,
  }) => SizedBox(
        key: ValueKey('meld-hidden-span-slot-$startIndex-$endIndex'),
        width: geometry.cardFootprintWidth,
        height: geometry.cardHeight,
        child: IgnorePointer(
          child: Center(
            child: SizedBox(
              width: geometry.cardWidth,
              height: geometry.cardHeight,
              child: Container(
                key: ValueKey('meld-hidden-span-face-$startIndex-$endIndex'),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: Colors.black, width: 2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: Text(
                    vertical ? '⋮' : '⋯',
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: vertical
                          ? geometry.verticalExposedHeight * .7
                          : null,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
