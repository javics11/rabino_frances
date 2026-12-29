import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/screens/game_screen.dart';
import 'package:rabino_frances/widgets/meld_area_widget.dart';
import 'package:rabino_frances/widgets/meld_widget.dart';
import 'package:rabino_frances/widgets/meld_orientation.dart';
import 'package:rabino_frances/widgets/meld_display_projection.dart';
import 'package:rabino_frances/widgets/card_geometry.dart';
import 'package:rabino_frances/widgets/horizontal_meld_layout.dart';

void main() {
  testWidgets('GameScreen wires vertical orientation to both meld areas', (
    tester,
  ) async {
    final game = Game(
      deck: Deck(),
      players: [Player('Player'), Player('AI')],
    );

    await tester.pumpWidget(MaterialApp(home: GameScreen(game: game)));
    await tester.pumpAndSettle();

    final meldAreas = tester.widgetList<MeldAreaWidget>(
      find.byType(MeldAreaWidget),
    );
    expect(meldAreas, hasLength(2));
    expect(
      meldAreas.every((area) => area.orientation == MeldOrientation.vertical),
      isTrue,
    );
  });

  testWidgets('directional smart-add highlight follows orientation', (
    tester,
  ) async {
    final meld = Meld(cards: [
      CardModel(id: 100, rank: 5, suit: SpanishSuit.bastos),
      CardModel(id: 101, rank: 6, suit: SpanishSuit.bastos),
      CardModel(id: 102, rank: 7, suit: SpanishSuit.bastos),
    ]);
    final meldKey = GlobalKey();

    Future<void> pumpHighlight(
      MeldOrientation orientation,
      bool before,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MeldAreaWidget(
              melds: [meld],
              emptyText: 'MELDS',
              orientation: orientation,
              meldKeys: [meldKey],
              hoveredMeldIndex: 0,
              hoveredMeldBefore: before,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpHighlight(MeldOrientation.horizontal, true);
    var meldRect = tester.getRect(find.byKey(meldKey));
    var highlightRect = tester.getRect(find.byKey(const ValueKey('meld-directional-highlight-0')));
    expect(highlightRect.width, 8);
    expect(highlightRect.left, closeTo(meldRect.left, 1));
    expect(highlightRect.height, greaterThan(3));

    await pumpHighlight(MeldOrientation.horizontal, false);
    meldRect = tester.getRect(find.byKey(meldKey));
    highlightRect = tester.getRect(find.byKey(const ValueKey('meld-directional-highlight-0')));
    expect(highlightRect.width, 8);
    expect(highlightRect.right, closeTo(meldRect.right, 1));
    expect(highlightRect.height, greaterThan(3));

    await pumpHighlight(MeldOrientation.vertical, true);
    meldRect = tester.getRect(find.byKey(meldKey));
    highlightRect = tester.getRect(find.byKey(const ValueKey('meld-directional-highlight-0')));
    expect(highlightRect.height, 8);
    expect(highlightRect.top, closeTo(meldRect.top, 1));
    expect(highlightRect.width, greaterThan(3));

    await pumpHighlight(MeldOrientation.vertical, false);
    meldRect = tester.getRect(find.byKey(meldKey));
    highlightRect = tester.getRect(find.byKey(const ValueKey('meld-directional-highlight-0')));
    expect(highlightRect.height, 8);
    expect(highlightRect.bottom, closeTo(meldRect.bottom, 1));
    expect(highlightRect.width, greaterThan(3));
  });

  testWidgets('responsive-fit vertical meld stays inside the rendered area', (
    tester,
  ) async {
    final areaKey = GlobalKey();
    final cardKeys = List<GlobalKey>.generate(7, (_) => GlobalKey());
    final meld = Meld(
      cards: List<CardModel>.generate(
        7,
        (index) => CardModel(
          id: index,
          rank: index + 1,
          suit: SpanishSuit.values[index % SpanishSuit.values.length],
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 250,
            child: MeldAreaWidget(
              areaKey: areaKey,
              melds: [meld],
              emptyText: 'MELDS',
              orientation: MeldOrientation.vertical,
              availableWidth: 390,
              availableHeight: 250,
              meldCardKeys: [cardKeys],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final area = tester.getRect(find.byKey(const ValueKey('meld-area-surface')));
    final first = tester.getRect(find.byKey(cardKeys.first));
    final last = tester.getRect(find.byKey(cardKeys.last));

    expect(first.top - area.top, closeTo(MeldAreaWidget.topInset, 1.0));
    expect(area.bottom - last.bottom, greaterThanOrEqualTo(2.0));
    expect(first.width, greaterThan(56));
    expect(last.bottom, lessThanOrEqualTo(area.bottom));
  });

  testWidgets('compressed vertical meld renders projected cards and span', (
    tester,
  ) async {
    final meld = Meld(
      cards: List.generate(
        9,
        (index) => CardModel(
          id: index,
          rank: 9 - index,
          suit: SpanishSuit.bastos,
        ),
      ),
    );
    final cardKeys = List<GlobalKey>.generate(9, (_) => GlobalKey());
    final projection = projectMeldForDisplay(
      meld: meld,
      compressionEnabled: true,
      availableExtent: 120,
      cardExtent: 80,
      exposedExtent: 16,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MeldWidget(
            meld: meld,
            orientation: MeldOrientation.vertical,
            geometry: CardGeometry.desktop,
            cardKeys: cardKeys,
            projection: projection,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(cardKeys[0]), findsOneWidget);
    expect(find.byKey(cardKeys[8]), findsOneWidget);
    expect(find.byKey(cardKeys[1]), findsNothing);
    expect(
      find.byKey(const ValueKey('meld-hidden-span-1-7')),
      findsOneWidget,
    );
    expect(find.text('⋮'), findsOneWidget);
  });

  testWidgets('compressed vertical hover visuals use projected height', (
    tester,
  ) async {
    final meld = Meld(
      cards: List.generate(
        9,
        (index) => CardModel(
          id: index,
          rank: 9 - index,
          suit: SpanishSuit.bastos,
        ),
      ),
    );
    final meldKey = GlobalKey();
    const availableHeight = 120.0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MeldAreaWidget(
            melds: [meld],
            emptyText: 'MELDS',
            orientation: MeldOrientation.vertical,
            meldKeys: [meldKey],
            hoveredMeldIndex: 0,
            availableWidth: 390,
            availableHeight: availableHeight,
            maxCardWidth: CardGeometry.maxCardWidth,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final renderedMeld = tester.widget<MeldWidget>(find.byType(MeldWidget));
    final tableGeometry = renderedMeld.geometry;
    final availableExtent = availableHeight -
        2 * MeldAreaWidget.topInset -
        MeldAreaWidget.borderWidth;
    final projection = renderedMeld.projection!;
    final highlight = tester.getRect(
      find.byKey(const ValueKey('meld-hover-highlight-0')),
    );
    final border = tester.getRect(
      find.byKey(const ValueKey('meld-hover-border-0')),
    );
    expect(highlight.height, closeTo(projection.height, 0.001));
    expect(border.height, closeTo(projection.height, 0.001));
    expect(projection.height, closeTo(availableExtent, 0.001));
    expect(projection.height,
        lessThan(tableGeometry.verticalMeldHeight(meld.cards.length)));
  });

  testWidgets('five vertical melds use reduced spacing and fit their area', (
    tester,
  ) async {
    final melds = List.generate(
      5,
      (meldIndex) => Meld(cards: [
        for (var suitIndex = 0; suitIndex < 3; suitIndex++)
          CardModel(
            id: 100 + meldIndex * 10 + suitIndex,
            rank: 7,
            suit: SpanishSuit.values[suitIndex],
          ),
      ]),
    );
    final meldKeys = List.generate(5, (_) => GlobalKey());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 520,
              height: 240,
              child: MeldAreaWidget(
                melds: melds,
                emptyText: 'MELDS',
                orientation: MeldOrientation.vertical,
                areaKey: GlobalKey(),
                meldKeys: meldKeys,
                availableWidth: 520,
                availableHeight: 240,
                maxCardWidth: CardGeometry.maxCardWidth,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final areaRect = tester.getRect(find.byKey(const ValueKey('meld-area-surface')));
    final rects = meldKeys.map((key) => tester.getRect(find.byKey(key))).toList();
    expect(rects, hasLength(5));
    expect(rects.first.left, greaterThanOrEqualTo(areaRect.left));
    expect(rects.last.right, lessThanOrEqualTo(areaRect.right));
    for (var index = 1; index < rects.length; index++) {
      expect(
        rects[index].left - rects[index - 1].right,
        closeTo(compactHorizontalWholeMeldSpacing, 1),
      );
    }
  });

  testWidgets('compressed horizontal meld renders a horizontal span', (
    tester,
  ) async {
    final meld = Meld(
      cards: List.generate(
        9,
        (index) => CardModel(
          id: index,
          rank: 9 - index,
          suit: SpanishSuit.bastos,
        ),
      ),
    );
    final cardKeys = List<GlobalKey>.generate(9, (_) => GlobalKey());
    final projection = projectMeldForDisplay(
      meld: meld,
      compressionEnabled: true,
      availableExtent: 200,
      cardExtent: 80,
      exposedExtent: 60,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MeldWidget(
            meld: meld,
            orientation: MeldOrientation.horizontal,
            geometry: CardGeometry.desktop,
            cardKeys: cardKeys,
            projection: projection,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byType(MeldWidget)), const Size(208, 120));
    expect(find.byKey(cardKeys[0]), findsOneWidget);
    expect(find.byKey(cardKeys[8]), findsOneWidget);
    expect(find.byKey(cardKeys[1]), findsNothing);
    expect(find.byKey(const ValueKey('meld-hidden-span-1-7')), findsOneWidget);
    expect(find.text('⋯'), findsOneWidget);
    expect(find.text('⋮'), findsNothing);
  });

  testWidgets('compressed placeholders keep card footprint when rotated', (
    tester,
  ) async {
    final geometry = CardGeometry.desktop;
    final meld = Meld(cards: [
      for (var index = 0; index < 9; index++)
        CardModel(
          id: 8100 + index,
          rank: 9 - index,
          suit: SpanishSuit.bastos,
        ),
    ]);

    for (final orientation in MeldOrientation.values) {
      final projection = projectMeldForDisplay(
        meld: meld,
        compressionEnabled: true,
        availableExtent: orientation == MeldOrientation.horizontal ? 200 : 120,
        cardExtent: orientation == MeldOrientation.horizontal
            ? geometry.cardWidth
            : geometry.cardHeight,
        exposedExtent: orientation == MeldOrientation.horizontal
            ? geometry.horizontalMeldStep
            : geometry.verticalExposedHeight,
      );
      for (var quarterTurns = 0; quarterTurns < 4; quarterTurns++) {
        final cardKeys = List<GlobalKey>.generate(9, (_) => GlobalKey());
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Center(
              child: RotatedBox(
                quarterTurns: quarterTurns,
                child: MeldWidget(
                  meld: meld,
                  orientation: orientation,
                  geometry: geometry,
                  projection: projection,
                  cardKeys: cardKeys,
                ),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        final cardRect = tester.getRect(find.byKey(cardKeys.first));
        final placeholderRect = tester.getRect(
          find.byKey(const ValueKey('meld-hidden-span-slot-1-7')),
        );
        final placeholderFace = tester.getRect(
          find.byKey(const ValueKey('meld-hidden-span-face-1-7')),
        );
        expect(
          placeholderRect.width,
          closeTo(cardRect.width, .01),
          reason:
              '$orientation rotation $quarterTurns outer footprint width',
        );
        expect(
          placeholderRect.height,
          closeTo(cardRect.height, .01),
          reason:
              '$orientation rotation $quarterTurns outer footprint height',
        );
        expect(
          placeholderFace.width,
          closeTo(
            quarterTurns.isOdd ? geometry.cardHeight : geometry.cardWidth,
            .01,
          ),
          reason: '$orientation rotation $quarterTurns face width',
        );
        expect(
          placeholderFace.height,
          closeTo(
            quarterTurns.isOdd ? geometry.cardWidth : geometry.cardHeight,
            .01,
          ),
          reason: '$orientation rotation $quarterTurns face height',
        );
        final exposedExtent = orientation == MeldOrientation.horizontal
            ? geometry.horizontalMeldStep
            : geometry.verticalExposedHeight;
        expect(
          (placeholderRect.center - cardRect.center).distance,
          closeTo(exposedExtent, .01),
          reason: '$orientation rotation $quarterTurns overlap spacing',
        );
      }
    }
  });

  testWidgets('horizontal meld area wraps whole melds without scrolling', (
    tester,
  ) async {
    final melds = List.generate(
      3,
      (meldIndex) => Meld(
        cards: List.generate(
          3,
          (cardIndex) => CardModel(
            id: meldIndex * 10 + cardIndex,
            rank: 7 - cardIndex,
            suit: SpanishSuit.bastos,
          ),
        ),
      ),
    );
    final meldKeys = List<GlobalKey>.generate(3, (_) => GlobalKey());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 450,
            height: 300,
            child: MeldAreaWidget(
              melds: melds,
              emptyText: 'MELDS',
              orientation: MeldOrientation.horizontal,
              availableWidth: 450,
              availableHeight: 300,
              maxCardWidth: CardGeometry.maxCardWidth,
              meldKeys: meldKeys,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SingleChildScrollView), findsNothing);
    final first = tester.getRect(find.byKey(meldKeys[0]));
    final second = tester.getRect(find.byKey(meldKeys[1]));
    final third = tester.getRect(find.byKey(meldKeys[2]));
    expect(first.top, closeTo(second.top, 1));
    expect(third.top, greaterThan(first.top));
    expect(first.left, lessThan(second.left));
  });
}
