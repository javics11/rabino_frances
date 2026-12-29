import 'package:flutter/material.dart';

import '../models/card.dart';
import 'card_geometry.dart';

enum CardCornerLayout { vertical, horizontal }

class CardWidget extends StatelessWidget {
  final CardModel card;
  final bool selected;
  final CardGeometry geometry;
  final CardCornerLayout cornerLayout;
  final Duration geometryAnimationDuration;

  const CardWidget({
    super.key,
    required this.card,
    required this.selected,
    this.geometry = CardGeometry.desktop,
    this.cornerLayout = CardCornerLayout.vertical,
    this.geometryAnimationDuration = const Duration(milliseconds: 150),
  });

  @override
  Widget build(BuildContext context) {
    final centralScale =
        geometry.cardWidth / CardGeometry.maxCardWidth * .86;
    final centralRankSize = 24 * centralScale;
    final centralJokerSize = 36 * centralScale;
    return AnimatedContainer(
      duration: geometryAnimationDuration,
      width: geometry.cardWidth,
      height: geometry.cardHeight,
      margin: EdgeInsets.symmetric(horizontal: geometry.cardMargin),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          width: selected ? 3 : 2,
          color: selected ? Colors.blue : Colors.black,
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Stack(
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: EdgeInsets.only(
                left: geometry.cardWidth < CardGeometry.minCardWidth ? 2 : 6,
                top: geometry.cardWidth < CardGeometry.minCardWidth ? 2 : 5,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (geometry.cardWidth - 6)
                      .clamp(1.0, double.infinity)
                      .toDouble(),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topLeft,
                  child: card.isJoker
                  ? const Text(
                      '🃏',
                      key: ValueKey('card-corner-identifier'),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0,
                      ),
                    )
                  : cornerLayout == CardCornerLayout.horizontal
                      ? Row(
                          key: const ValueKey('card-corner-identifier'),
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              card.shortRank,
                              key: const ValueKey('card-corner-rank'),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Text(
                              card.displaySuit,
                              key: const ValueKey('card-corner-suit'),
                              style: const TextStyle(
                                fontSize: 10,
                                letterSpacing: 0,
                              ),
                            ),
                          ],
                        )
                      : Column(
                      key: const ValueKey('card-corner-identifier'),
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          card.shortRank,
                          key: const ValueKey('card-corner-rank'),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0,
                          ),
                        ),
                        const SizedBox(height: 0),
                        Text(
                          card.displaySuit,
                          key: const ValueKey('card-corner-suit'),
                          style: const TextStyle(
                            fontSize: 10,
                            letterSpacing: 0,
                          ),
                        ),
                      ],
                    ),
                ),
              ),
            ),
          ),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: card.isJoker
                ? Text(
                    '🃏',
                    style: TextStyle(
                      fontSize: centralJokerSize,
                      letterSpacing: 0,
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        card.displayRank,
                        style: TextStyle(
                          fontSize: centralRankSize,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0,
                        ),
                      ),
                      SizedBox(height: 8 * centralScale),
                      Text(
                        card.displaySuit,
                        style: TextStyle(
                          fontSize: centralRankSize,
                          letterSpacing: 0,
                        ),
                      ),
                    ],
                  ),
            ),
          ),
          Positioned(
            left: 5,
            bottom: 5,
            child: Container(
              key: ValueKey('card-deck-mark-${card.deck.name}'),
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: card.deck == CardDeck.red ? Colors.red : Colors.blue,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
