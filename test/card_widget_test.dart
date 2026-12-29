import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/widgets/card_widget.dart';
import 'package:rabino_frances/widgets/card_geometry.dart';

Widget _card(CardModel card) => MaterialApp(
      home: Scaffold(body: CardWidget(card: card, selected: false)),
    );

Widget _configuredCard(CardModel card, CardGeometry geometry, CardCornerLayout layout) =>
    MaterialApp(
      home: Scaffold(
        body: CardWidget(
          card: card,
          selected: false,
          geometry: geometry,
          cornerLayout: layout,
        ),
      ),
    );

void main() {
  testWidgets('normal cards show compact corner and central identifiers', (
    tester,
  ) async {
    const card = CardModel(id: 1, rank: 10, suit: SpanishSuit.bastos);
    await tester.pumpWidget(_card(card));

    expect(find.byKey(const ValueKey('card-corner-identifier')), findsOneWidget);
    expect(find.byKey(const ValueKey('card-corner-rank')), findsOneWidget);
    expect(find.byKey(const ValueKey('card-corner-suit')), findsOneWidget);
    expect(
      tester.widget<Text>(
        find.byKey(const ValueKey('card-corner-rank')),
      ).data,
      '10',
    );
    expect(find.text('10'), findsNWidgets(2));
    expect(
      tester.widget<Text>(
        find.byKey(const ValueKey('card-corner-suit')),
      ).data,
      card.displaySuit,
    );
    expect(find.text(card.displaySuit), findsNWidgets(2));

    final cornerRank = tester.getRect(
      find.byKey(const ValueKey('card-corner-rank')),
    );
    final cornerSuit = tester.getRect(
      find.byKey(const ValueKey('card-corner-suit')),
    );
    expect(cornerRank.bottom, lessThanOrEqualTo(cornerSuit.top));
  });

  testWidgets('card ranks and suits do not inherit letter spacing', (
    tester,
  ) async {
    for (final rank in List<int>.generate(13, (index) => index + 1)) {
      final card = CardModel(id: rank, rank: rank, suit: SpanishSuit.bastos);
      await tester.pumpWidget(_card(card));

      final centralRank = tester.widget<Text>(find.text(card.displayRank).last);
      final cornerRank = tester.widget<Text>(
        find.byKey(const ValueKey('card-corner-rank')),
      );
      final centralSuit = tester.widget<Text>(find.text(card.displaySuit).last);
      final cornerSuit = tester.widget<Text>(
        find.byKey(const ValueKey('card-corner-suit')),
      );

      expect(centralRank.style!.letterSpacing, 0, reason: 'rank $rank center');
      expect(cornerRank.style!.letterSpacing, 0, reason: 'rank $rank corner');
      expect(centralSuit.style!.letterSpacing, 0, reason: 'rank $rank suit');
      expect(cornerSuit.style!.letterSpacing, 0, reason: 'rank $rank corner suit');
    }

    const joker = CardModel(id: 99, isJoker: true);
    await tester.pumpWidget(_card(joker));
    final jokerTexts = tester.widgetList<Text>(find.text('🃏')).toList();
    expect(jokerTexts, hasLength(2));
    expect(jokerTexts.every((text) => text.style?.letterSpacing == 0), isTrue);
  });

  testWidgets('Jokers show an unambiguous physical Joker corner identifier', (
    tester,
  ) async {
    const card = CardModel(id: 2, isJoker: true);
    await tester.pumpWidget(_card(card));

    expect(find.byKey(const ValueKey('card-corner-identifier')), findsOneWidget);
    expect(find.text('🃏'), findsNWidgets(2));
    expect(find.text('JOKER'), findsNothing);
    expect(find.text('J'), findsNothing);
  });

  testWidgets('vertical meld corner identifiers use a horizontal layout', (
    tester,
  ) async {
    const card = CardModel(id: 3, rank: 6, suit: SpanishSuit.bastos);
    await tester.pumpWidget(
      _configuredCard(
        card,
        CardGeometry.desktop,
        CardCornerLayout.horizontal,
      ),
    );

    expect(
      tester.widget<Row>(find.byKey(const ValueKey('card-corner-identifier'))),
      isA<Row>(),
    );
  });

  testWidgets('central content scales while corner text stays readable', (
    tester,
  ) async {
    const card = CardModel(id: 4, rank: 6, suit: SpanishSuit.bastos);
    await tester.pumpWidget(
      _configuredCard(card, CardGeometry.desktop, CardCornerLayout.vertical),
    );
    final largeCentralRank = tester.widget<Text>(
      find.text(card.displayRank).last,
    );
    final largeCornerRank = tester.widget<Text>(
      find.byKey(const ValueKey('card-corner-rank')),
    );

    await tester.pumpWidget(
      _configuredCard(
        card,
        CardGeometry.forMeldArea(
          availableWidth: 390,
          availableHeight: 200,
          longestMeld: 14,
        ),
        CardCornerLayout.vertical,
      ),
    );
    final smallCentralRank = tester.widget<Text>(
      find.text(card.displayRank).last,
    );
    final smallCornerRank = tester.widget<Text>(
      find.byKey(const ValueKey('card-corner-rank')),
    );

    expect(
      smallCentralRank.style!.fontSize,
      lessThan(largeCentralRank.style!.fontSize!),
    );
    expect(smallCornerRank.style!.fontSize, largeCornerRank.style!.fontSize);
  });

  testWidgets('small table cards keep normal, face and Joker corners contained', (
    tester,
  ) async {
    final smallGeometry = CardGeometry.fromWidth(
      40,
      allowBelowMinimum: true,
    );
    const ten = CardModel(id: 5, rank: 10, suit: SpanishSuit.bastos);
    await tester.pumpWidget(
      _configuredCard(ten, smallGeometry, CardCornerLayout.horizontal),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(CardWidget), findsOneWidget);

    await tester.pumpWidget(
      _configuredCard(
        const CardModel(id: 6, rank: 7, suit: SpanishSuit.bastos),
        smallGeometry,
        CardCornerLayout.vertical,
      ),
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      _configuredCard(
        const CardModel(id: 7, isJoker: true),
        smallGeometry,
        CardCornerLayout.horizontal,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(CardWidget), findsOneWidget);
  });

  testWidgets('small animated cards fit both corner layouts when rotated', (
    tester,
  ) async {
    final geometry = CardGeometry.fromWidth(28.13, allowBelowMinimum: true);
    const card = CardModel(id: 8, rank: 10, suit: SpanishSuit.bastos);
    final unrotatedWidth = geometry.cardWidth + 2 * geometry.cardMargin;
    final unrotatedHeight = geometry.cardHeight;

    for (final cornerLayout in CardCornerLayout.values) {
      for (final angle in [0.0, math.pi / 4, math.pi / 2, -math.pi / 2]) {
        final cosine = math.cos(angle).abs();
        final sine = math.sin(angle).abs();
        final visualWidth = cosine * unrotatedWidth + sine * unrotatedHeight;
        final visualHeight = sine * unrotatedWidth + cosine * unrotatedHeight;
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: visualWidth,
                height: visualHeight,
                child: Center(
                  child: OverflowBox(
                    minWidth: unrotatedWidth,
                    maxWidth: unrotatedWidth,
                    minHeight: unrotatedHeight,
                    maxHeight: unrotatedHeight,
                    child: Transform.rotate(
                      angle: angle,
                      child: CardWidget(
                        card: card,
                        selected: false,
                        geometry: geometry,
                        cornerLayout: cornerLayout,
                        geometryAnimationDuration: Duration.zero,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ));
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: '$cornerLayout corner layout at $angle radians',
        );
        expect(find.byKey(const ValueKey('card-corner-identifier')), findsOneWidget);
        expect(find.text('10'), findsNWidgets(2));
        Rect globalPaintBounds(Finder finder) {
          final renderBox = tester.renderObject<RenderBox>(finder);
          return MatrixUtils.transformRect(
            renderBox.getTransformTo(null),
            Offset.zero & renderBox.size,
          );
        }

        final cardBounds = globalPaintBounds(find.byType(CardWidget));
        final cornerBounds = globalPaintBounds(
          find.byKey(const ValueKey('card-corner-identifier')),
        );
        final expectedBounds = geometry.rotatedOuterBounds(angle);
        expect(cardBounds.width, closeTo(expectedBounds.width, .01));
        expect(cardBounds.height, closeTo(expectedBounds.height, .01));
        bool containsWithTolerance(Rect rect, Offset point) =>
            point.dx >= rect.left - .5 &&
            point.dx <= rect.right + .5 &&
            point.dy >= rect.top - .5 &&
            point.dy <= rect.bottom + .5;
        expect(containsWithTolerance(cardBounds, cornerBounds.topLeft), isTrue);
        expect(
          containsWithTolerance(cardBounds, cornerBounds.bottomRight),
          isTrue,
        );
      }
    }
  });
}
