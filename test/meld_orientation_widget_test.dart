import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/models/card.dart';
import 'package:rabino_frances/models/deck.dart';
import 'package:rabino_frances/models/game.dart';
import 'package:rabino_frances/models/meld.dart';
import 'package:rabino_frances/models/player.dart';
import 'package:rabino_frances/models/spanish_suit.dart';
import 'package:rabino_frances/presentation/player_seat.dart';
import 'package:rabino_frances/screens/game_screen.dart';
import 'package:rabino_frances/services/drag_drop_service.dart';
import 'package:rabino_frances/widgets/card_geometry.dart';
import 'package:rabino_frances/widgets/card_widget.dart';
import 'package:rabino_frances/widgets/board_presentation_geometry.dart';
import 'package:rabino_frances/widgets/horizontal_meld_layout.dart';
import 'package:rabino_frances/widgets/meld_area_widget.dart';
import 'package:rabino_frances/widgets/meld_display_projection.dart';
import 'package:rabino_frances/widgets/meld_orientation.dart';
import 'package:rabino_frances/widgets/meld_widget.dart';
import 'package:rabino_frances/widgets/side_meld_stack_layout.dart';

List<CardModel> _cards(int count) => [
      for (int index = 0; index < count; index++)
        CardModel(
          id: index,
          rank: 7 - index,
          suit: SpanishSuit.bastos,
        ),
    ];

Widget _app(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  test('side status placement handles clear, movable, and impossible cases', () {
    final meld = Meld(cards: [
      CardModel(id: 8000, rank: 7, suit: SpanishSuit.bastos),
      CardModel(id: 8001, rank: 7, suit: SpanishSuit.copas),
      CardModel(id: 8002, rank: 7, suit: SpanishSuit.espadas),
    ]);
    final projection = projectMeldForDisplay(
      meld: meld,
      compressionEnabled: true,
      availableExtent: 100,
      cardExtent: 20,
      exposedExtent: 4,
      reverseRun: false,
    );

    SideMeldStackLayout oneMeldLayout({
      required double itemWidth,
      required double itemHeight,
    }) => SideMeldStackLayout(
      geometry: CardGeometry.fromWidth(10, allowBelowMinimum: true),
      items: [
        SideMeldStackItem(
          meldIndex: 0,
          top: 0,
          width: itemWidth,
          height: itemHeight,
          baseWidth: itemWidth,
          baseHeight: itemHeight,
          projection: projection,
        ),
      ],
      meldSpacing: 0,
      totalHeight: itemHeight,
      stackTop: 40,
    );

    const area = Rect.fromLTWH(0, 0, 100, 100);
    final clearLayout = oneMeldLayout(itemWidth: 20, itemHeight: 20);
    const alreadyClear = Rect.fromLTWH(2, 2, 20, 10);
    expect(
      placeSideStatusLabel(
        layout: clearLayout,
        areaRect: area,
        preferredRect: alreadyClear,
        innerWidth: 100,
      ),
      alreadyClear,
      reason: 'keep the preferred location when it clears the meld',
    );

    const blockedButMovable = Rect.fromLTWH(40, 43, 20, 10);
    final moved = placeSideStatusLabel(
      layout: clearLayout,
      areaRect: area,
      preferredRect: blockedButMovable,
      innerWidth: 100,
    );
    expect(moved, isNotNull,
        reason: 'the label has an alternate position around the meld');
    expect(moved!.top, closeTo(25.98, .001));
    expect(
      Rect.fromLTWH(40, 40, 20, 20)
          .inflate(sideMeldStatusClearance + sideMeldStatusGeometryEpsilon)
          .overlaps(moved),
      isFalse,
      reason: 'the alternate position keeps the requested clearance',
    );

    final noSpaceLayout = oneMeldLayout(itemWidth: 92, itemHeight: 20);
    const impossible = Rect.fromLTWH(40, 40, 20, 40);
    expect(
      placeSideStatusLabel(
        layout: noSpaceLayout,
        areaRect: area,
        preferredRect: impossible,
        innerWidth: 100,
      ),
      isNull,
      reason: 'the centered meld leaves no in-area position with clearance',
    );
  });

  testWidgets('vertical meld preserves order and uses the Y axis', (
    tester,
  ) async {
    final cards = _cards(3);
    final key = GlobalKey();
    final cardKeys = [GlobalKey(), GlobalKey(), GlobalKey()];
    await tester.pumpWidget(
      _app(
        MeldWidget(
          key: key,
          meld: Meld(cards: cards),
          cardKeys: cardKeys,
          orientation: MeldOrientation.vertical,
        ),
      ),
    );

    final meldRect = tester.getRect(find.byKey(key));
    final first = tester.getRect(find.byKey(cardKeys[0]));
    final second = tester.getRect(find.byKey(cardKeys[1]));
    final third = tester.getRect(find.byKey(cardKeys[2]));

    expect(meldRect.width, 88);
    expect(meldRect.height, 168);
    expect(first.center.dx, second.center.dx);
    expect(second.top - first.top, 24);
    expect(third.top - second.top, 24);
    expect(third.bottom, lessThanOrEqualTo(meldRect.bottom));
    expect(cards.map((card) => card.id), [0, 1, 2]);
  });

  testWidgets('horizontal meld remains on the X axis', (tester) async {
    final cards = _cards(3);
    final cardKeys = [GlobalKey(), GlobalKey(), GlobalKey()];
    await tester.pumpWidget(
      _app(
        MeldWidget(
          meld: Meld(cards: cards),
          cardKeys: cardKeys,
          orientation: MeldOrientation.horizontal,
        ),
      ),
    );

    final first = tester.getRect(find.byKey(cardKeys[0]));
    final second = tester.getRect(find.byKey(cardKeys[1]));
    final third = tester.getRect(find.byKey(cardKeys[2]));
    expect(second.left - first.left, 60);
    expect(third.left - second.left, 60);
    expect(first.top, second.top);
    expect(second.top, third.top);
  });

  testWidgets('seat-facing rotation turns the complete meld for every seat', (
    tester,
  ) async {
    final meldKey = GlobalKey();
    final areaKey = GlobalKey();
    final cardKeys = [GlobalKey(), GlobalKey(), GlobalKey()];
    final meld = Meld(cards: _cards(3));

    Future<Rect> render(int quarterTurns) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 520,
              height: 240,
              child: MeldAreaWidget(
                areaKey: areaKey,
                melds: [meld],
                emptyText: 'MELDS',
                meldKeys: [meldKey],
                meldCardKeys: [cardKeys],
                availableWidth: 520,
                availableHeight: 240,
                rotationQuarterTurns: quarterTurns,
                orientation: MeldOrientation.horizontal,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return tester.getRect(find.byKey(meldKey));
    }

    final bottom = await render(PlayerSeat.bottom.meldQuarterTurns);
    final right = await render(PlayerSeat.right.meldQuarterTurns);
    final top = await render(PlayerSeat.top.meldQuarterTurns);
    final left = await render(PlayerSeat.left.meldQuarterTurns);
    expect(bottom.width, 208);
    expect(bottom.height, 120);
    expect(right.width, 120);
    expect(right.height, 208);
    expect(top.width, 208);
    expect(top.height, 120);
    expect(left.width, 120);
    expect(left.height, 208);
    expect(tester.getRect(find.byKey(cardKeys.first)).width, 120);
    expect(tester.getRect(find.byKey(cardKeys.first)).height, 88);
    expect(tester.getSize(find.byKey(areaKey)), const Size(520, 240));
    expect(meld.cards.map((card) => card.id), [0, 1, 2]);
  });

  testWidgets('seat rotation leaves the meld-area and board region bounds unchanged', (
    tester,
  ) async {
    final meld = Meld(cards: _cards(3));
    final areaKey = GlobalKey();
    final meldKey = GlobalKey();
    Rect? originalArea;
    Rect? rotatedArea;

    for (final quarterTurns in [0, 1, 2, 3]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 520,
              height: 240,
              child: MeldAreaWidget(
                areaKey: areaKey,
                melds: [meld],
                emptyText: 'MELDS',
                meldKeys: [meldKey],
                orientation: MeldOrientation.horizontal,
                rotationQuarterTurns: quarterTurns,
                availableWidth: 520,
                availableHeight: 240,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final areaRect = tester.getRect(find.byKey(areaKey));
      if (quarterTurns == 0) {
        originalArea = areaRect;
      } else {
        rotatedArea = areaRect;
        expect(areaRect, originalArea);
      }
    }
    expect(rotatedArea, isNotNull);
  });

  testWidgets('GameScreen assigns meld facing for two, three, and four seats', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final playerCount in [2, 3, 4]) {
      final game = Game(
        deck: Deck(),
        players: List.generate(playerCount, (index) => Player('P$index')),
      );
      for (var playerIndex = 0; playerIndex < playerCount; playerIndex++) {
        game.players[playerIndex].melds.add(Meld(cards: [
          for (var cardIndex = 0; cardIndex < 3; cardIndex++)
            CardModel(
              id: playerIndex * 10 + cardIndex,
              rank: 7 - cardIndex,
              suit: SpanishSuit.bastos,
            ),
        ]));
      }
      await tester.pumpWidget(MaterialApp(
        home: GameScreen(
          key: ValueKey('seat-layout-$playerCount'),
          game: game,
        ),
      ));
      await tester.pump();

      MeldAreaWidget area(String key) => tester.widget<MeldAreaWidget>(
            find.byKey(ValueKey(key)),
          );

      expect(
        area('human-meld-area').rotationQuarterTurns,
        PlayerSeat.bottom.meldQuarterTurns,
      );
      final areaKeys = playerCount == 2
          ? ['human-meld-area', 'opponent-meld-area']
          : playerCount == 3
              ? ['human-meld-area', 'right-meld-area', 'top-meld-area']
              : [
                  'human-meld-area',
                  'right-meld-area',
                  'top-meld-area',
                  'left-meld-area',
                ];
      for (final key in areaKeys) {
        final meldArea = area(key);
        final regionRect = tester.getRect(find.byKey(meldArea.areaKey!));
        final meldRect = tester.getRect(find.byKey(meldArea.meldKeys!.single));
        expect(meldRect.left, greaterThanOrEqualTo(regionRect.left - 1),
            reason: '$playerCount-player $key meld clips to its region');
        expect(meldRect.right, lessThanOrEqualTo(regionRect.right + 1),
            reason: '$playerCount-player $key meld clips to its region');
        expect(meldRect.top, greaterThanOrEqualTo(regionRect.top - 1),
            reason: '$playerCount-player $key meld clips to its region');
        expect(meldRect.bottom, lessThanOrEqualTo(regionRect.bottom + 1),
            reason: '$playerCount-player $key meld clips to its region');
      }
      if (playerCount == 2) {
        expect(
          area('opponent-meld-area').rotationQuarterTurns,
          PlayerSeat.top.meldQuarterTurns,
        );
      } else {
        expect(area('right-meld-area').rotationQuarterTurns, 3);
        expect(area('top-meld-area').rotationQuarterTurns, 2);
        if (playerCount == 4) {
          expect(area('left-meld-area').rotationQuarterTurns, 1);
        }
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('all player counts share a common initial meld size', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1024, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final playerCount in [2, 3, 4]) {
      for (final orientation in MeldOrientation.values) {
        final game = Game(
          deck: Deck(),
          players: List.generate(playerCount, (index) => Player('P$index')),
        );
        for (var owner = 0; owner < playerCount; owner++) {
          game.players[owner].melds.add(Meld(cards: [
            for (var suitIndex = 0; suitIndex < 3; suitIndex++)
              CardModel(
                id: owner * 10 + suitIndex,
                rank: 7,
                suit: SpanishSuit.values[suitIndex],
              ),
          ]));
        }

        await tester.pumpWidget(MaterialApp(
          home: GameScreen(
            key: ValueKey('shared-size-$playerCount-$orientation'),
            game: game,
            initialMeldOrientation: orientation,
          ),
        ));
        await tester.pumpAndSettle();

        final areaKeys = switch (playerCount) {
          2 => const ['human-meld-area', 'opponent-meld-area'],
          3 => const ['human-meld-area', 'right-meld-area', 'top-meld-area'],
          _ => const [
              'human-meld-area',
              'right-meld-area',
              'top-meld-area',
              'left-meld-area',
            ],
        };
        final areas = areaKeys
            .map((key) => tester.widget<MeldAreaWidget>(
                  find.byKey(ValueKey(key)),
                ))
            .toList();
        expect(areas, hasLength(playerCount));
        final commonInitialWidth = areas.first.geometry.cardWidth;
        for (final area in areas) {
          expect(
            area.geometry.cardWidth,
            closeTo(commonInitialWidth, .01),
            reason:
                '$playerCount players, $orientation: every area receives '
                'the common initial card width',
          );
        }
        final renderedMelds = tester.widgetList<MeldWidget>(
          find.byType(MeldWidget),
        );
        expect(renderedMelds, hasLength(playerCount));
        for (final meld in renderedMelds) {
          expect(
            meld.geometry.cardWidth,
            lessThanOrEqualTo(commonInitialWidth + .01),
            reason:
                '$playerCount players, $orientation: local fitting may '
                'shrink but cannot enlarge the common initial width',
          );
        }
      }
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('human and top melds render the shared initial size when clear', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final viewport in [
      const Size(390, 844),
      const Size(1024, 900),
    ]) {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1;
      for (final playerCount in [2, 3, 4]) {
        for (final orientation in MeldOrientation.values) {
          final game = Game(
            deck: Deck(),
            players: List.generate(playerCount, (index) => Player('P$index')),
          );
          for (final owner in [0, playerCount == 2 ? 1 : 2]) {
            game.players[owner].melds.add(Meld(cards: [
              for (var suitIndex = 0; suitIndex < 3; suitIndex++)
                CardModel(
                  id: 9000 + owner * 10 + suitIndex,
                  rank: 7,
                  suit: SpanishSuit.values[suitIndex],
                ),
            ]));
          }

          await tester.pumpWidget(MaterialApp(
            home: GameScreen(
              key: ValueKey('same-size-$viewport-$playerCount-$orientation'),
              game: game,
              initialMeldOrientation: orientation,
            ),
          ));
          await tester.pumpAndSettle();

          final humanAreaFinder = find.byKey(
            const ValueKey('human-meld-area'),
          );
          final topAreaKey = playerCount == 2
              ? const ValueKey('opponent-meld-area')
              : const ValueKey('top-meld-area');
          final topAreaFinder = find.byKey(topAreaKey);
          final humanMeld = tester.widgetList<MeldWidget>(
            find.descendant(
              of: humanAreaFinder,
              matching: find.byType(MeldWidget),
            ),
          ).single;
          final topMeld = tester.widgetList<MeldWidget>(
            find.descendant(
              of: topAreaFinder,
              matching: find.byType(MeldWidget),
            ),
          ).single;
          final humanCardRect = tester.getRect(
            find.byKey(humanMeld.cardKeys!.first),
          );
          final topCardRect = tester.getRect(
            find.byKey(topMeld.cardKeys!.first),
          );
          final humanFaceWidth = CardGeometry.faceWidthFromOuterRect(
            humanCardRect,
            quarterTurns: PlayerSeat.bottom.meldQuarterTurns,
          );
          final topFaceWidth = CardGeometry.faceWidthFromOuterRect(
            topCardRect,
            quarterTurns: PlayerSeat.top.meldQuarterTurns,
          );
          final humanAreaRect = tester.getRect(humanAreaFinder);
          final topAreaRect = tester.getRect(topAreaFinder);
          void expectMeldCardsInside(MeldWidget meld, Rect area, String owner) {
            for (final cardKey in meld.cardKeys!) {
              final bounds = tester.getRect(find.byKey(cardKey));
              expect(bounds.left, greaterThanOrEqualTo(area.left - .01),
                  reason: '$owner card remains inside its area');
              expect(bounds.top, greaterThanOrEqualTo(area.top - .01),
                  reason: '$owner card remains inside its area');
              expect(bounds.right, lessThanOrEqualTo(area.right + .01),
                  reason: '$owner card remains inside its area');
              expect(bounds.bottom, lessThanOrEqualTo(area.bottom + .01),
                  reason: '$owner card remains inside its area');
            }
          }

          expectMeldCardsInside(humanMeld, humanAreaRect, 'human');
          expectMeldCardsInside(topMeld, topAreaRect, 'top');

          final initial = tester.widget<MeldAreaWidget>(humanAreaFinder).geometry;
          final topMeldWidth = orientation == MeldOrientation.vertical
              ? initial.verticalMeldWidth
              : initial.cardFootprintWidth + 2 * initial.horizontalMeldStep;
          final topMeldHeight = orientation == MeldOrientation.vertical
              ? initial.verticalMeldHeight(3)
              : initial.cardHeight;
          final hypotheticalTopBounds = Rect.fromLTWH(
            topAreaRect.center.dx - topMeldWidth / 2,
            topAreaRect.top + MeldAreaWidget.topInset,
            topMeldWidth,
            topMeldHeight,
          );
          final statusFinder = find.byKey(const ValueKey('ai-2-status'));
          final statusOverlaps = statusFinder.evaluate().isNotEmpty &&
              tester.getRect(statusFinder).overlaps(hypotheticalTopBounds);
          final sharedSizeFitsTop =
              hypotheticalTopBounds.left >=
                  topAreaRect.left + MeldAreaWidget.borderWidth &&
              hypotheticalTopBounds.right <=
                  topAreaRect.right - MeldAreaWidget.borderWidth &&
              hypotheticalTopBounds.bottom <=
                  topAreaRect.bottom - MeldAreaWidget.topInset -
                      MeldAreaWidget.borderWidth &&
              !statusOverlaps;
          final context = '$viewport, $playerCount players, $orientation';
          if (sharedSizeFitsTop &&
              (humanFaceWidth - initial.cardWidth).abs() <= .01) {
            expect(
              topFaceWidth,
              closeTo(humanFaceWidth, .01),
              reason: '$context keeps the unobstructed top meld at the '
                  'human meld size',
            );
          }
        }
      }
    }
  });

  testWidgets(
    'every seat uses the human single-meld reference without coupling local fits',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const compact = Size(490, 440);
      const spacious = Size(1024, 1200);
      final references = <String, double>{};

      for (final viewport in [compact, const Size(390, 844), spacious]) {
        await tester.binding.setSurfaceSize(viewport);
        for (final playerCount in [2, 3, 4]) {
          for (final orientation in MeldOrientation.values) {
            final game = Game(
              deck: Deck(),
              players: List.generate(
                playerCount,
                (index) => Player('P$index'),
              ),
            );
            for (var owner = 0; owner < playerCount; owner++) {
              game.players[owner].melds.add(Meld(cards: [
                CardModel(
                  id: 12000 + owner * 10,
                  rank: 7,
                  suit: SpanishSuit.oros,
                ),
                CardModel(
                  id: 12001 + owner * 10,
                  rank: 7,
                  suit: SpanishSuit.copas,
                ),
                CardModel(
                  id: 12002 + owner * 10,
                  rank: 7,
                  suit: SpanishSuit.bastos,
                ),
              ]));
            }

            await tester.pumpWidget(MaterialApp(
              home: GameScreen(
                key: ValueKey('human-reference-$viewport-$playerCount-$orientation'),
                game: game,
                initialMeldOrientation: orientation,
              ),
            ));
            await tester.pumpAndSettle();

            final areaKeys = switch (playerCount) {
              2 => const ['human-meld-area', 'opponent-meld-area'],
              3 => const [
                  'human-meld-area',
                  'right-meld-area',
                  'top-meld-area',
                ],
              _ => const [
                  'human-meld-area',
                  'right-meld-area',
                  'top-meld-area',
                  'left-meld-area',
                ],
            };
            final turns = switch (playerCount) {
              2 => const [0, 2],
              3 => const [0, 3, 2],
              _ => const [0, 3, 2, 1],
            };

            double renderedFaceWidth(int owner) {
              final areaFinder = find.byKey(ValueKey(areaKeys[owner]));
              final meld = tester.widgetList<MeldWidget>(
                find.descendant(
                  of: areaFinder,
                  matching: find.byType(MeldWidget),
                ),
              ).single;
              final cardRect = tester.getRect(
                find.byKey(meld.cardKeys!.first),
              );
              return CardGeometry.faceWidthFromOuterRect(
                cardRect,
                quarterTurns: turns[owner],
              );
            }

            final humanWidth = renderedFaceWidth(0);
            references['$playerCount-$orientation-$viewport'] = humanWidth;
            final boardMaximum = BoardPresentationGeometry.fromConstraints(
              width: viewport.width,
              height: viewport.height,
            ).table.cardWidth;
            final context = '$viewport $playerCount-player $orientation';
            final humanArea = tester.widget<MeldAreaWidget>(
              find.byKey(const ValueKey('human-meld-area')),
            );
            expect(
              humanWidth,
              closeTo(humanArea.geometry.cardWidth, .02),
              reason: '$context uses the fitted standard meld as the reference',
            );

            if (viewport == compact && orientation == MeldOrientation.vertical) {
              expect(
                boardMaximum,
                greaterThan(humanWidth + .1),
                reason: '$context reproduces a board cap larger than the '
                    'human area can fit for one standard meld',
              );
            }

            for (var owner = 0; owner < playerCount; owner++) {
              final areaFinder = find.byKey(ValueKey(areaKeys[owner]));
              final areaRect = tester.getRect(areaFinder);
              final faceWidth = renderedFaceWidth(owner);
              expect(
                faceWidth,
                lessThanOrEqualTo(humanWidth + .02),
                reason: '$context owner $owner cannot exceed the shared '
                    'human-based initial size',
              );
              if (viewport == spacious ||
                  (viewport == compact && playerCount == 2) ||
                  (viewport == compact &&
                      playerCount == 4 &&
                      (owner == 1 || owner == 3))) {
                expect(
                  faceWidth,
                  closeTo(humanWidth, .02),
                  reason: '$context owner $owner has room for the shared '
                      'reference size',
                );
              }

              if (viewport == compact &&
                  playerCount == 3 &&
                  orientation == MeldOrientation.horizontal &&
                  owner == 1) {
                final usableWidth =
                    areaRect.width - 2 * MeldAreaWidget.borderWidth;
                final usableHeight =
                    areaRect.height - 2 * MeldAreaWidget.topInset;
                // A three-card horizontal meld occupies 1.1 card widths plus
                // two 0.75-width overlaps. The right seat rotates that span
                // onto the area's vertical axis.
                final stackHeightPerFaceWidth = 1.1 + 2 * .75;
                final heightLimitedWidth =
                    usableHeight / stackHeightPerFaceWidth;
                final widthLimitedWidth = usableWidth / 1.5;
                final sharedRotatedFootprint = Size(
                  humanWidth * 1.5,
                  humanWidth * stackHeightPerFaceWidth,
                );
                expect(humanWidth, closeTo(56, .02));
                var independentlyFittedWidth = humanWidth;
                if (heightLimitedWidth < independentlyFittedWidth) {
                  independentlyFittedWidth = heightLimitedWidth;
                }
                if (widthLimitedWidth < independentlyFittedWidth) {
                  independentlyFittedWidth = widthLimitedWidth;
                }
                expect(
                  heightLimitedWidth,
                  lessThan(humanWidth),
                  reason: '$context right-player side-stack height is the '
                      'limiting constraint; area=$areaRect, usable height='
                      '$usableHeight, shared=$humanWidth',
                );
                expect(
                  widthLimitedWidth,
                  greaterThan(heightLimitedWidth),
                  reason: '$context right-player available width is not '
                      'the limiting constraint',
                );
                expect(
                  sharedRotatedFootprint.width,
                  lessThanOrEqualTo(usableWidth),
                  reason: '$context the shared-size meld fits the side area '
                      'horizontally after rotation',
                );
                expect(
                  sharedRotatedFootprint.height,
                  greaterThan(usableHeight),
                  reason: '$context the shared-size meld exceeds the side '
                      'area height after rotation',
                );
                expect(usableHeight, closeTo(111, .02));
                expect(heightLimitedWidth, closeTo(42.6923, .02));
                expect(
                  faceWidth,
                  closeTo(independentlyFittedWidth, .02),
                  reason: '$context right player fits the shared reference '
                      'to its own rotated area; area=$areaRect, usable '
                      'width=$usableWidth, usable height=$usableHeight',
                );
              }

              final meld = tester.widgetList<MeldWidget>(
                find.descendant(
                  of: areaFinder,
                  matching: find.byType(MeldWidget),
                ),
              ).single;
              for (final cardKey in meld.cardKeys!) {
                final bounds = tester.getRect(find.byKey(cardKey));
                expect(bounds.left, greaterThanOrEqualTo(areaRect.left - .02),
                    reason: '$context owner $owner card stays in its area');
                expect(bounds.top, greaterThanOrEqualTo(areaRect.top - .02),
                    reason: '$context owner $owner card stays in its area');
                expect(bounds.right, lessThanOrEqualTo(areaRect.right + .02),
                    reason: '$context owner $owner card stays in its area');
                expect(bounds.bottom, lessThanOrEqualTo(areaRect.bottom + .02),
                    reason: '$context owner $owner card stays in its area');
              }
            }

            if (viewport == compact &&
                playerCount == 4 &&
                orientation == MeldOrientation.vertical) {
              final oldMaximumGeometry = CardGeometry.fromWidth(boardMaximum);
              for (final owner in [1, 3]) {
                final sideRect = tester.getRect(
                  find.byKey(ValueKey(areaKeys[owner])),
                );
                final oldMaximumRotatedFootprint = Size(
                  oldMaximumGeometry.verticalMeldHeight(3),
                  oldMaximumGeometry.verticalMeldWidth,
                );
                expect(
                  oldMaximumRotatedFootprint.width,
                  lessThanOrEqualTo(sideRect.width -
                      2 * MeldAreaWidget.borderWidth),
                  reason: '$context side owner $owner had room for the old '
                      'board maximum',
                );
                expect(
                  oldMaximumRotatedFootprint.height,
                  lessThanOrEqualTo(sideRect.height -
                      2 * MeldAreaWidget.topInset),
                  reason: '$context side owner $owner had room for the old '
                      'board maximum',
                );
              }
            }
          }
        }
      }

      for (final playerCount in [2, 3, 4]) {
        for (final orientation in MeldOrientation.values) {
          final compactWidth = references['$playerCount-$orientation-$compact']!;
          final spaciousWidth = references['$playerCount-$orientation-$spacious']!;
          expect(
            compactWidth,
            lessThan(spaciousWidth),
            reason: '$playerCount-player $orientation reference responds to '
                'the resized board constraints',
          );
        }
      }
    },
  );

  testWidgets('dense top and human melds resize only their own area', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final orientation in MeldOrientation.values) {
      Game fixture({required bool denseTop, required bool denseHuman}) {
        final game = Game(
          deck: Deck(),
          players: List.generate(4, (index) => Player('P$index')),
        );
        void addGroups(int owner, int count) {
          for (var meldIndex = 0; meldIndex < count; meldIndex++) {
            game.players[owner].melds.add(Meld(cards: [
              for (var suitIndex = 0; suitIndex < 3; suitIndex++)
                CardModel(
                  id: 10000 + owner * 1000 + meldIndex * 10 + suitIndex,
                  rank: 7,
                  suit: SpanishSuit.values[suitIndex],
                ),
            ]));
          }
        }

        addGroups(0, denseHuman ? 12 : 1);
        addGroups(2, denseTop ? 12 : 1);
        return game;
      }

      Future<({double human, double top})> render({
        required bool denseTop,
        required bool denseHuman,
      }) async {
        final game = fixture(denseTop: denseTop, denseHuman: denseHuman);
        await tester.pumpWidget(MaterialApp(
          home: GameScreen(
            key: ValueKey('density-$orientation-$denseTop-$denseHuman'),
            game: game,
            initialMeldOrientation: orientation,
          ),
        ));
        await tester.pumpAndSettle();

        double renderedFaceWidth(String areaKey, int quarterTurns) {
          final areaFinder = find.byKey(ValueKey(areaKey));
          final melds = tester.widgetList<MeldWidget>(
            find.descendant(
              of: areaFinder,
              matching: find.byType(MeldWidget),
            ),
          ).toList();
          final areaRect = tester.getRect(areaFinder);
          for (final meld in melds) {
            for (final cardKey in meld.cardKeys!) {
              final bounds = tester.getRect(find.byKey(cardKey));
              expect(bounds.left, greaterThanOrEqualTo(areaRect.left - .01));
              expect(bounds.right, lessThanOrEqualTo(areaRect.right + .01));
              expect(bounds.top, greaterThanOrEqualTo(areaRect.top - .01));
              expect(bounds.bottom, lessThanOrEqualTo(areaRect.bottom + .01));
            }
          }
          final firstMeld = melds.first;
          final cardRect = tester.getRect(find.byKey(firstMeld.cardKeys!.first));
          return CardGeometry.faceWidthFromOuterRect(
            cardRect,
            quarterTurns: quarterTurns,
          );
        }

        return (
          human: renderedFaceWidth(
            'human-meld-area',
            PlayerSeat.bottom.meldQuarterTurns,
          ),
          top: renderedFaceWidth('top-meld-area', PlayerSeat.top.meldQuarterTurns),
        );
      }

      final baseline = await render(denseTop: false, denseHuman: false);
      expect(baseline.top, closeTo(baseline.human, .01));
      final denseHuman = await render(denseTop: false, denseHuman: true);
      expect(denseHuman.human, lessThan(baseline.human));
      expect(denseHuman.top, closeTo(baseline.top, .01));
      final denseTop = await render(denseTop: true, denseHuman: false);
      expect(denseTop.top, lessThan(baseline.top));
      expect(denseTop.human, closeTo(baseline.human, .01));
    }
  });

  testWidgets('rendered straights read descending from every owner seat', (
    tester,
  ) async {
    final melds = <Meld>[
      Meld(cards: [
        CardModel(id: 1001, rank: 10, suit: SpanishSuit.bastos),
        CardModel(id: 1002, rank: 11, suit: SpanishSuit.bastos),
        CardModel(id: 1003, rank: 12, suit: SpanishSuit.bastos),
      ]),
      Meld(cards: [
        CardModel(id: 2012, rank: 12, suit: SpanishSuit.copas),
        CardModel(id: 2013, rank: 13, suit: SpanishSuit.copas),
        CardModel(id: 2001, rank: 1, suit: SpanishSuit.copas),
      ]),
      Meld(
        cards: [
          CardModel(id: 3012, rank: 12, suit: SpanishSuit.oros),
          const CardModel(id: 3020, isJoker: true),
          CardModel(id: 3001, rank: 1, suit: SpanishSuit.oros),
        ],
        jokerAssignments: const {
          3020: JokerAssignment(
            jokerId: 3020,
            rank: 13,
            suit: SpanishSuit.oros,
          ),
        },
      ),
      Meld(cards: [
        CardModel(id: 4001, rank: 1, suit: SpanishSuit.espadas),
        CardModel(id: 4002, rank: 2, suit: SpanishSuit.espadas),
        CardModel(id: 4003, rank: 3, suit: SpanishSuit.espadas),
      ]),
      Meld(cards: [
        CardModel(id: 5005, rank: 5, suit: SpanishSuit.oros),
        CardModel(id: 5006, rank: 6, suit: SpanishSuit.oros),
        CardModel(id: 5007, rank: 7, suit: SpanishSuit.oros),
        CardModel(id: 5008, rank: 8, suit: SpanishSuit.oros),
      ]),
      Meld(cards: [
        CardModel(id: 6009, rank: 9, suit: SpanishSuit.espadas),
        CardModel(id: 6010, rank: 10, suit: SpanishSuit.espadas),
        CardModel(id: 6011, rank: 11, suit: SpanishSuit.espadas),
        CardModel(id: 6012, rank: 12, suit: SpanishSuit.espadas),
        CardModel(id: 6013, rank: 13, suit: SpanishSuit.espadas),
      ]),
    ];
    const expectedOrders = <List<int>>[
      [1003, 1002, 1001],
      [2001, 2013, 2012],
      [3001, 3020, 3012],
      [4003, 4002, 4001],
      [5008, 5007, 5006, 5005],
      [6013, 6012, 6011, 6010, 6009],
    ];
    const expectedVisibleRanks = <List<String>>[
      ['Q', 'J', '10'],
      ['A', 'K', 'Q'],
      ['A', 'Joker', 'Q'],
      ['3', '2', 'A'],
      ['8', '7', '6', '5'],
      ['K', 'Q', 'J', '10', '9'],
    ];
    final expectedVisibleSuits = <List<String>>[
      ['🌿', '🌿', '🌿'],
      ['🏆', '🏆', '🏆'],
      ['🟡', '🟡', '🟡'],
      ['⚔️', '⚔️', '⚔️'],
      ['🟡', '🟡', '🟡', '🟡'],
      List<String>.filled(5, SpanishSuit.espadas.symbol),
    ];
    final storedOrders = [
      for (final meld in melds) meld.cards.map((card) => card.id).toList(),
    ];
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final playerCount in [2, 3, 4]) {
      for (var playerIndex = 0; playerIndex < playerCount; playerIndex++) {
        final seat = seatForPlayer(
          playerCount: playerCount,
          playerIndex: playerIndex,
        );
        for (final viewport in [
          const Size(390, 600),
          const Size(800, 600),
        ]) {
          for (final orientation in MeldOrientation.values) {
        final areaKey = GlobalKey();
        final meldKeys =
            List<GlobalKey>.generate(melds.length, (_) => GlobalKey());
        final cardKeys = List<List<GlobalKey>>.generate(
          melds.length,
          (index) => List<GlobalKey>.generate(
            melds[index].cards.length,
            (_) => GlobalKey(),
          ),
        );
        await tester.binding.setSurfaceSize(viewport);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: viewport.width,
                height: viewport.height,
                child: MeldAreaWidget(
                  areaKey: areaKey,
                  melds: melds,
                  emptyText: 'MELDS',
                  meldKeys: meldKeys,
                  meldCardKeys: cardKeys,
                  orientation: orientation,
                  rotationQuarterTurns: seat.meldQuarterTurns,
                  stackMeldsVertically: seat == PlayerSeat.left ||
                      seat == PlayerSeat.right,
                  availableWidth: viewport.width,
                  availableHeight: viewport.height,
                  maxCardWidth: CardGeometry.maxCardWidth,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ownerReadingAxis = switch ((orientation, seat)) {
          (MeldOrientation.horizontal, PlayerSeat.bottom) => const Offset(1, 0),
          (MeldOrientation.horizontal, PlayerSeat.right) => const Offset(0, -1),
          (MeldOrientation.horizontal, PlayerSeat.top) => const Offset(-1, 0),
          (MeldOrientation.horizontal, PlayerSeat.left) => const Offset(0, 1),
          (MeldOrientation.vertical, PlayerSeat.bottom) => const Offset(0, 1),
          (MeldOrientation.vertical, PlayerSeat.right) => const Offset(1, 0),
          (MeldOrientation.vertical, PlayerSeat.top) => const Offset(0, -1),
          (MeldOrientation.vertical, PlayerSeat.left) => const Offset(-1, 0),
        };

        for (var meldIndex = 0; meldIndex < melds.length; meldIndex++) {
          final rendered = [
            for (var cardIndex = 0;
                cardIndex < melds[meldIndex].cards.length;
                cardIndex++)
              (
                id: melds[meldIndex].cards[cardIndex].id,
                center: tester
                    .getRect(find.byKey(cardKeys[meldIndex][cardIndex]))
                    .center,
              ),
          ];
          rendered.sort((first, second) {
            final firstPosition = first.center.dx * ownerReadingAxis.dx +
                first.center.dy * ownerReadingAxis.dy;
            final secondPosition = second.center.dx * ownerReadingAxis.dx +
                second.center.dy * ownerReadingAxis.dy;
            return firstPosition.compareTo(secondPosition);
          });
          expect(
            rendered.map((card) => card.id).toList(),
            expectedOrders[meldIndex],
            reason: '$orientation owner-reading order for $seat in a '
                '$playerCount-player game at $viewport, meld $meldIndex',
          );
          if (orientation == MeldOrientation.vertical &&
              seat == PlayerSeat.bottom) {
            final topToBottom = [...rendered]
              ..sort((first, second) => first.center.dy.compareTo(
                    second.center.dy,
                  ));
            expect(
              topToBottom.map((card) => card.id).toList(),
              expectedOrders[meldIndex],
              reason:
                  'bottom vertical meld $meldIndex must read high-to-low '
                  'by increasing global Y',
            );
          }
          for (var position = 0; position < rendered.length; position++) {
            final id = rendered[position].id;
            final physicalIndex = melds[meldIndex]
                .cards
                .indexWhere((card) => card.id == id);
            final cardFinder = find.byKey(cardKeys[meldIndex][physicalIndex]);
            final cardWidget = tester.widget<CardWidget>(cardFinder);
            final expectedRank = expectedVisibleRanks[meldIndex][position];
            expect(
              cardWidget.card.isJoker ? 'Joker' : cardWidget.card.shortRank,
              expectedRank,
              reason:
                  '$orientation visible face from $seat at slot $position, '
                  'meld $meldIndex',
            );
            if (!cardWidget.card.isJoker) {
              final cornerRank = find.descendant(
                of: cardFinder,
                matching: find.byKey(const ValueKey('card-corner-rank')),
              );
              expect(tester.widget<Text>(cornerRank).data, expectedRank);
              final cornerSuit = find.descendant(
                of: cardFinder,
                matching: find.byKey(const ValueKey('card-corner-suit')),
              );
              expect(
                tester.widget<Text>(cornerSuit).data,
                expectedVisibleSuits[meldIndex][position],
                reason:
                    '$orientation visible suit from $seat at slot $position, '
                    'meld $meldIndex',
              );
            }
          }
          for (final cardKey in cardKeys[meldIndex]) {
            final targetRect = DragDropService.getGlobalRect(cardKey)!;
            final renderedRect = tester.getRect(find.byKey(cardKey));
            expect(targetRect.center.dx, closeTo(renderedRect.center.dx, .01));
            expect(targetRect.center.dy, closeTo(renderedRect.center.dy, .01));
            expect(targetRect.width, closeTo(renderedRect.width, .01));
            expect(targetRect.height, closeTo(renderedRect.height, .01));
          }
        }
          }
        }
      expect(
        [for (final meld in melds) meld.cards.map((card) => card.id).toList()],
        storedOrders,
        reason: 'visual projection must not reorder stored meld cards',
      );
      }
    }
  });

  testWidgets('double-Ace high run keeps both ends owner-oriented', (
    tester,
  ) async {
    final meld = Meld(cards: [
      CardModel(id: 8000, rank: 1, suit: SpanishSuit.bastos),
      for (var rank = 13; rank >= 2; rank--)
        CardModel(id: 8000 + 14 - rank, rank: rank, suit: SpanishSuit.bastos),
      CardModel(id: 8013, rank: 1, suit: SpanishSuit.bastos),
    ]);
    const expectedIds = <int>[
      8000,
      8001,
      8002,
      8003,
      8004,
      8005,
      8006,
      8007,
      8008,
      8009,
      8010,
      8011,
      8012,
      8013,
    ];
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final seat in PlayerSeat.values) {
      for (final orientation in MeldOrientation.values) {
        await tester.binding.setSurfaceSize(const Size(1000, 1000));
        final cardKeys = List<GlobalKey>.generate(
          meld.cards.length,
          (_) => GlobalKey(),
        );
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 900,
                height: 900,
                child: MeldAreaWidget(
                  melds: [meld],
                  emptyText: 'MELDS',
                  meldCardKeys: [cardKeys],
                  orientation: orientation,
                  rotationQuarterTurns: seat.meldQuarterTurns,
                  stackMeldsVertically:
                      seat == PlayerSeat.left || seat == PlayerSeat.right,
                  availableWidth: 900,
                  availableHeight: 900,
                  maxCardWidth: CardGeometry.maxCardWidth,
                ),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        final ownerReadingAxis = switch ((orientation, seat)) {
          (MeldOrientation.horizontal, PlayerSeat.bottom) => const Offset(1, 0),
          (MeldOrientation.horizontal, PlayerSeat.right) => const Offset(0, -1),
          (MeldOrientation.horizontal, PlayerSeat.top) => const Offset(-1, 0),
          (MeldOrientation.horizontal, PlayerSeat.left) => const Offset(0, 1),
          (MeldOrientation.vertical, PlayerSeat.bottom) => const Offset(0, 1),
          (MeldOrientation.vertical, PlayerSeat.right) => const Offset(1, 0),
          (MeldOrientation.vertical, PlayerSeat.top) => const Offset(0, -1),
          (MeldOrientation.vertical, PlayerSeat.left) => const Offset(-1, 0),
        };
        final rendered = [
          for (var index = 0; index < cardKeys.length; index++)
            (
              id: meld.cards[index].id,
              center: tester.getRect(find.byKey(cardKeys[index])).center,
            ),
        ]..sort((first, second) {
            final firstPosition = first.center.dx * ownerReadingAxis.dx +
                first.center.dy * ownerReadingAxis.dy;
            final secondPosition = second.center.dx * ownerReadingAxis.dx +
                second.center.dy * ownerReadingAxis.dy;
            return firstPosition.compareTo(secondPosition);
          });

        expect(
          rendered.map((card) => card.id).toList(),
          expectedIds,
          reason: '$orientation double-Ace order from $seat',
        );
        expect(
          rendered.map((card) => tester
              .widget<CardWidget>(find.byKey(
                cardKeys[meld.cards.indexWhere((item) => item.id == card.id)],
              ))
              .card
              .rank)
              .toList(),
          [1, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1],
          reason: '$orientation double-Ace rank order from $seat',
        );
        expect(meld.cards.map((card) => card.id).toList(), expectedIds);
      }
    }
  });

  test('side stacks reduce spacing before shrinking their cards', () {
    List<Meld> melds(int count) => List.generate(
          count,
          (meldIndex) => Meld(cards: [
            for (var suitIndex = 0; suitIndex < 3; suitIndex++)
              CardModel(
                id: 7000 + meldIndex * 10 + suitIndex,
                rank: 7,
                suit: SpanishSuit.values[suitIndex],
              ),
          ]),
        );

    SideMeldStackLayout layoutFor({
      required int meldCount,
      required double availableHeight,
    }) => calculateSideMeldStackLayout(
          melds: melds(meldCount),
          orientation: MeldOrientation.horizontal,
          availableWidth: 130,
          availableHeight: availableHeight,
          maxCardWidth: CardGeometry.desktop.cardWidth,
          reverseRun: false,
        );

    final threeMelds = layoutFor(meldCount: 3, availableHeight: 850);
    final fourMelds = layoutFor(meldCount: 4, availableHeight: 850);
    final denseFourMelds = layoutFor(meldCount: 4, availableHeight: 700);

    expect(threeMelds.geometry.cardWidth, CardGeometry.desktop.cardWidth);
    expect(fourMelds.geometry.cardWidth, CardGeometry.desktop.cardWidth);
    expect(threeMelds.meldSpacing, meldSpacingForCount(3));
    expect(fourMelds.meldSpacing, lessThan(meldSpacingForCount(4)));
    expect(fourMelds.meldSpacing, greaterThanOrEqualTo(minimumSideMeldSpacing));
    expect(denseFourMelds.geometry.cardWidth, lessThan(CardGeometry.desktop.cardWidth));
    expect(denseFourMelds.meldSpacing, closeTo(minimumSideMeldSpacing, .01));
    expect(denseFourMelds.totalHeight, lessThanOrEqualTo(700.01));

    expect(
      threeMelds.stackTop + threeMelds.totalHeight / 2,
      closeTo(425, .01),
    );
    expect(
      fourMelds.stackTop + fourMelds.totalHeight / 2,
      closeTo(425, .01),
    );
    expect(
      denseFourMelds.stackTop + denseFourMelds.totalHeight / 2,
      closeTo(350, .01),
    );
  });

  test('side stack spacing adapts independently with compressed long melds', () {
    final longRun = Meld(cards: [
      for (var rank = 1; rank <= 8; rank++)
        CardModel(
          id: 8000 + rank,
          rank: rank,
          suit: SpanishSuit.oros,
        ),
    ]);
    final shortMelds = List.generate(
      3,
      (meldIndex) => Meld(cards: [
        for (var suitIndex = 0; suitIndex < 3; suitIndex++)
          CardModel(
            id: 8100 + meldIndex * 10 + suitIndex,
            rank: 7,
            suit: SpanishSuit.values[suitIndex],
          ),
      ]),
    );
    final layout = calculateSideMeldStackLayout(
      melds: [longRun, ...shortMelds],
      orientation: MeldOrientation.vertical,
      availableWidth: 200,
      availableHeight: 430,
      maxCardWidth: CardGeometry.desktop.cardWidth,
      reverseRun: false,
    );

    expect(layout.geometry.cardWidth, CardGeometry.desktop.cardWidth);
    expect(layout.items.first.projection.displayItemCount, lessThan(8));
    expect(layout.totalHeight, lessThanOrEqualTo(430));
    expect(layout.stackTop, closeTo((430 - layout.totalHeight) / 2, .01));
  });

  testWidgets('side stacks stay centered and relocate status when possible', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    bool hasClearStatusPosition(
      Rect area,
      Rect preferred,
      List<Rect> renderedMelds,
    ) {
      const requiredClearance =
          sideMeldStatusClearance + sideMeldStatusGeometryEpsilon;
      const candidateClearance =
          sideMeldStatusClearance + 2 * sideMeldStatusGeometryEpsilon;
      final xs = <double>{preferred.left, area.left + 4};
      final ys = <double>{preferred.top, area.top + 4};
      xs.add(area.right - preferred.width - 4);
      ys.add(area.bottom - preferred.height - 4);
      for (final meldRect in renderedMelds) {
        xs
          ..add(meldRect.left - preferred.width - candidateClearance)
          ..add(meldRect.right + candidateClearance);
        ys
          ..add(meldRect.top - preferred.height - candidateClearance)
          ..add(meldRect.bottom + candidateClearance);
      }
      for (final x in xs) {
        for (final y in ys) {
          final candidate = Rect.fromLTWH(
            x,
            y,
            preferred.width,
            preferred.height,
          );
          if (area.contains(candidate.topLeft) &&
              area.contains(candidate.bottomRight) &&
              renderedMelds.every(
                (meld) => !meld.inflate(requiredClearance).overlaps(candidate),
              )) {
            return true;
          }
        }
      }
      return false;
    }

    String preciseRect(Rect rect) =>
        '(${rect.left.toStringAsFixed(6)}, '
        '${rect.top.toStringAsFixed(6)}, '
        '${rect.right.toStringAsFixed(6)}, '
        '${rect.bottom.toStringAsFixed(6)})';

    for (final orientation in MeldOrientation.values) {
      for (final seat in [PlayerSeat.right, PlayerSeat.left]) {
        for (final viewport in [
          const Size(320, 560),
          const Size(140, 280),
          const Size(1024, 768),
        ]) {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1;
          for (final count in [1, 2, 3, 4, 5]) {
            final melds = List.generate(
              count,
              (meldIndex) => Meld(cards: [
                for (var cardIndex = 0; cardIndex < 3; cardIndex++)
                  CardModel(
                    id: 5000 + meldIndex * 10 + cardIndex,
                    rank: 7,
                    suit: SpanishSuit.values[cardIndex],
                  ),
              ]),
            );
            final areaKey = GlobalKey();
            final statusKey = GlobalKey();
            final stackKey = GlobalKey();
            final statusLeft = seat == PlayerSeat.left
                ? 6.0
                : viewport.width - 76;
            final preferredStatusInStack = Rect.fromLTWH(
              statusLeft,
              viewport.height - 26,
              70,
              20,
            );
            final meldKeys =
                List<GlobalKey>.generate(count, (_) => GlobalKey());
            int? tappedMeldIndex;
            Widget scenario(Rect statusRect) => MaterialApp(
                home: Scaffold(
                  body: SizedBox(
                    width: viewport.width,
                    height: viewport.height,
                    child: Stack(
                      key: stackKey,
                      children: [
                        Positioned.fill(
                          child: MeldAreaWidget(
                            areaKey: areaKey,
                            melds: melds,
                            emptyText: 'MELDS',
                            meldKeys: meldKeys,
                            orientation: orientation,
                            rotationQuarterTurns: seat.meldQuarterTurns,
                            stackMeldsVertically: true,
                            availableWidth: viewport.width,
                            availableHeight: viewport.height,
                            onMeldTapped: (index, _) =>
                                tappedMeldIndex = index,
                          ),
                        ),
                        Positioned.fromRect(
                          rect: statusRect,
                          child: Container(
                            key: statusKey,
                            alignment: Alignment.center,
                            color: Colors.amber,
                            child: const Text('AI status'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            );
            await tester.pumpWidget(scenario(preferredStatusInStack));
            await tester.pumpAndSettle();

            final area = tester.getRect(find.byKey(areaKey));
            final statusFinder = find.byKey(statusKey);
            expect(statusFinder, findsOneWidget);
            final preferredStatusRect = tester.getRect(statusFinder);
            final initialRects = meldKeys
                .map((key) => tester.getRect(find.byKey(key)))
                .toList();
            final clearPositionExists = hasClearStatusPosition(
              area,
              preferredStatusRect,
              initialRects,
            );
            final innerWidth =
                area.width - 2 * MeldAreaWidget.borderWidth;
            final sideLayout = calculateSideMeldStackLayout(
              melds: melds,
              orientation: orientation,
              availableWidth: innerWidth,
              availableHeight: area.height - 2 * MeldAreaWidget.topInset,
              maxCardWidth: CardGeometry.desktop.cardWidth,
              reverseRun: orientation.reversesForSeat(seat),
            );
            expect(
              sideLayout.meldSpacing,
              inInclusiveRange(
                minimumSideMeldSpacing,
                meldSpacingForCount(count),
              ),
              reason: '$viewport $seat $orientation $count melds: '
                  'spacing stays within the adaptive policy',
            );
            final statusPlacement = placeSideStatusLabel(
              layout: sideLayout,
              areaRect: area,
              preferredRect: preferredStatusRect,
              innerWidth: innerWidth,
              innerLeftInset: MeldAreaWidget.borderWidth,
              innerTopInset: MeldAreaWidget.topInset,
            );
            expect(
              statusPlacement != null,
              clearPositionExists,
              reason: '$viewport $seat $orientation $count melds: '
                  'status-placement result matches measured rendered bounds',
            );
            final parentStackRect = tester.getRect(find.byKey(stackKey));
            await tester.pumpWidget(
              scenario(
                statusPlacement?.shift(Offset(
                      -parentStackRect.left,
                      -parentStackRect.top,
                    )) ??
                    preferredStatusInStack,
              ),
            );
            await tester.pumpAndSettle();

            final finalArea = tester.getRect(find.byKey(areaKey));
            final statusRect = tester.getRect(statusFinder);
            final rects = meldKeys
                .map((key) => tester.getRect(find.byKey(key)))
                .toList();
            final meldStackRect = rects.reduce(
              (first, second) => first.expandToInclude(second),
            );
            final context =
                '$viewport $seat $orientation $count-meld side stack';
            expect(rects, hasLength(count));
            expect(
              meldStackRect.center.dx,
              closeTo(area.center.dx, .01),
              reason: '$context remains horizontally centered',
            );
            expect(
              meldStackRect.center.dy,
              closeTo(area.center.dy, .01),
              reason: '$context remains vertically centered in the full area',
            );
            expect(
              find.text('AI status'),
              findsOneWidget,
              reason: '$context keeps the status label rendered and readable',
            );
            if (statusPlacement != null) {
              final collisions = rects
                  .where(
                    (rect) => rect
                        .inflate(
                          sideMeldStatusClearance +
                              sideMeldStatusGeometryEpsilon,
                        )
                        .overlaps(statusRect),
                  )
                  .map(
                    (rect) => preciseRect(
                      rect
                          .inflate(
                            sideMeldStatusClearance +
                                sideMeldStatusGeometryEpsilon,
                          )
                          .intersect(statusRect),
                    ),
                  )
                  .toList();
              expect(
                rects.any(
                  (rect) => rect
                      .inflate(
                        sideMeldStatusClearance +
                            sideMeldStatusGeometryEpsilon,
                      )
                      .overlaps(statusRect),
                ),
                isFalse,
                reason: '$context area=${preciseRect(finalArea)} '
                    'melds=${rects.map(preciseRect).toList()} '
                    'preferred=${preciseRect(preferredStatusRect)} '
                    'candidate=${preciseRect(statusPlacement)} '
                    'final=${preciseRect(statusRect)} '
                    'inflated intersections=$collisions',
              );
            } else {
              expect(statusRect.left, closeTo(preferredStatusRect.left, .01));
              expect(statusRect.top, closeTo(preferredStatusRect.top, .01));
              expect(statusRect.width, closeTo(preferredStatusRect.width, .01));
              expect(statusRect.height, closeTo(preferredStatusRect.height, .01));
            }
            expect(meldStackRect.top, greaterThanOrEqualTo(finalArea.top - .01));
            expect(meldStackRect.bottom, lessThanOrEqualTo(finalArea.bottom + .01));
            expect(statusRect.top, greaterThanOrEqualTo(finalArea.top));
            expect(statusRect.bottom, lessThanOrEqualTo(finalArea.bottom));

            for (var index = 0; index < rects.length; index++) {
              expect(rects[index].left, greaterThanOrEqualTo(finalArea.left - 1));
              expect(rects[index].right, lessThanOrEqualTo(finalArea.right + 1));
              expect(rects[index].top, greaterThanOrEqualTo(finalArea.top - 1));
              expect(rects[index].bottom, lessThanOrEqualTo(finalArea.bottom + 1));
              if (index > 0) {
                expect(
                  rects[index].top,
                  greaterThan(rects[index - 1].bottom),
                  reason: '$context keeps melds in distinct vertical slots',
                );
                expect(
                  rects[index].top - rects[index - 1].bottom,
                  closeTo(sideLayout.meldSpacing, 1),
                  reason: '$context uses its fitted adaptive spacing',
                );
              }
            }
            await tester.tapAt(rects.first.center);
            expect(tappedMeldIndex, 0,
                reason: '$context remains hittable after centring');
          }
        }
      }
    }
  });

  testWidgets('meld sizing is independent for all four player areas', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Future<({
      Map<int, Rect> rects,
      Map<int, double> widths,
      Map<int, double> initialWidths,
    })> render(
      Size viewport, {
      required MeldOrientation orientation,
      int? denseOwner,
    }) async {
      await tester.binding.setSurfaceSize(viewport);
      final game = Game(
        deck: Deck(),
        players: List.generate(4, (index) => Player('P$index')),
      );
      for (var owner = 0; owner < game.players.length; owner++) {
        final count = owner == denseOwner ? 8 : 1;
        final idBase = 7000 + owner * 200;
        for (var meldIndex = 0; meldIndex < count; meldIndex++) {
          if (owner == denseOwner && meldIndex == 0) {
            game.players[owner].melds.add(Meld(cards: [
              for (var cardIndex = 0; cardIndex < 12; cardIndex++)
                CardModel(
                  id: idBase + cardIndex,
                  rank: cardIndex + 1,
                  suit: SpanishSuit.oros,
                ),
            ]));
          } else {
            final rank = 2 + meldIndex;
            game.players[owner].melds.add(Meld(cards: [
              for (var suitIndex = 0; suitIndex < 3; suitIndex++)
                CardModel(
                  id: idBase + (meldIndex == 0 ? 0 : meldIndex * 20) + suitIndex,
                  rank: rank,
                  suit: SpanishSuit.values[suitIndex],
                ),
            ]));
          }
        }
      }
      await tester.pumpWidget(
        MaterialApp(
          home: GameScreen(
            key: ValueKey('$viewport-$orientation-$denseOwner'),
            game: game,
            initialMeldOrientation: orientation,
          ),
        ),
      );
      await tester.pumpAndSettle();

      Rect globalPaintBounds(Finder finder) {
        final renderBox = tester.renderObject<RenderBox>(finder);
        return MatrixUtils.transformRect(
          renderBox.getTransformTo(null),
          Offset.zero & renderBox.size,
        );
      }

      final representativeRects = <int, Rect>{};
      final representativeWidths = <int, double>{};
      final initialWidths = <int, double>{};
      const areaKeys = <int, String>{
        0: 'human-meld-area',
        1: 'right-meld-area',
        2: 'top-meld-area',
        3: 'left-meld-area',
      };
      for (final entry in areaKeys.entries) {
        final area = tester.widget<MeldAreaWidget>(
          find.byKey(ValueKey(entry.value)),
        );
        initialWidths[entry.key] = area.geometry.cardWidth;
      }
      for (var owner = 0; owner < game.players.length; owner++) {
        final cardId = 7000 + owner * 200;
        final cardFinder = find.byWidgetPredicate(
          (widget) => widget is CardWidget && widget.card.id == cardId,
        );
        expect(cardFinder, findsOneWidget);
        representativeRects[owner] = globalPaintBounds(cardFinder);
        representativeWidths[owner] =
            tester.widget<CardWidget>(cardFinder).geometry.cardWidth;
        expect(
          representativeWidths[owner],
          lessThanOrEqualTo(initialWidths[owner]! + .01),
          reason: 'owner $owner local fit stays within its shared initial size',
        );
      }

      for (var owner = 0; owner < game.players.length; owner++) {
        final seat = switch (owner) {
          0 => PlayerSeat.bottom,
          1 => PlayerSeat.right,
          2 => PlayerSeat.top,
          _ => PlayerSeat.left,
        };
        final meldAreaFinder = find.byKey(ValueKey(switch (owner) {
          0 => 'human-meld-area',
          1 => 'right-meld-area',
          2 => 'top-meld-area',
          _ => 'left-meld-area',
        }));
        final meldArea = tester.getRect(meldAreaFinder);
        final areaWidget = tester.widget<MeldAreaWidget>(meldAreaFinder);
        for (var meldIndex = 0;
            meldIndex < game.players[owner].melds.length;
            meldIndex++) {
          final playerMeld = game.players[owner].melds[meldIndex];
          final meldTargetFinder =
              find.byKey(areaWidget.meldKeys![meldIndex]);
          final renderedMeldFinder = find.ancestor(
            of: meldTargetFinder,
            matching: find.byType(MeldWidget),
          );
          expect(renderedMeldFinder, findsOneWidget);
          final renderedMeld = tester.widget<MeldWidget>(renderedMeldFinder);
          final projection = renderedMeld.projection!;
          final representedPhysicalCards = projection.items.fold<int>(
            0,
            (total, item) => total + switch (item) {
              MeldDisplayCard() => 1,
              MeldDisplayHiddenSpan(:final count) => count,
            },
          );
          expect(
            representedPhysicalCards,
            playerMeld.cards.length,
            reason:
                'owner $owner meld $meldIndex projection must account for every physical card',
          );
          for (final item in projection.items) {
            if (item case MeldDisplayCard(:final card)) {
              final finder = find.byWidgetPredicate(
                (widget) => widget is CardWidget && widget.card.id == card.id,
              );
              expect(finder, findsOneWidget);
              final rect = globalPaintBounds(finder);
              final boundsReason =
                  '$viewport $seat ($orientation) owner $owner meld $meldIndex '
                  'card ${card.id}: rendered $rect, area $meldArea';
              expect(rect.left, greaterThanOrEqualTo(meldArea.left - 1),
                  reason: boundsReason);
              expect(rect.right, lessThanOrEqualTo(meldArea.right + 1),
                  reason: boundsReason);
              expect(rect.top, greaterThanOrEqualTo(meldArea.top - 1),
                  reason: boundsReason);
              expect(rect.bottom, lessThanOrEqualTo(meldArea.bottom + 1),
                  reason: boundsReason);
            }
          }
        }
      }
      return (
        rects: representativeRects,
        widths: representativeWidths,
        initialWidths: initialWidths,
      );
    }

    for (final viewport in [
      const Size(390, 844),
      const Size(1024, 768),
      const Size(1600, 1200),
    ]) {
      for (final orientation in MeldOrientation.values) {
        final baseline = await render(viewport, orientation: orientation);
        final commonInitialWidth = baseline.initialWidths.values.first;
        for (final entry in baseline.initialWidths.entries) {
          expect(
            entry.value,
            closeTo(commonInitialWidth, .01),
            reason:
                '$viewport $orientation: owner ${entry.key} receives the '
                'same common initial card size',
          );
        }
        if (viewport.width == 1600) {
          for (final entry in baseline.widths.entries) {
            expect(
              entry.value,
              closeTo(baseline.initialWidths[entry.key]!, .01),
              reason:
                  '$viewport $orientation: spacious owner ${entry.key} keeps '
                  'the common initial size',
            );
          }
        }
        for (final denseOwner in [0, 1, 2, 3]) {
          final dense = await render(
            viewport,
            orientation: orientation,
            denseOwner: denseOwner,
          );
          for (var owner = 0; owner < 4; owner++) {
            expect(
              dense.initialWidths[owner],
              closeTo(baseline.initialWidths[owner]!, .01),
              reason: '$viewport $orientation: adding melds for owner '
                  '$denseOwner does not change owner $owner shared reference',
            );
          }
          for (var owner = 0; owner < 4; owner++) {
            if (owner == denseOwner) continue;
            expect(
              dense.rects[owner]!.size,
              baseline.rects[owner]!.size,
              reason:
                  '$viewport $orientation: owner $denseOwner content must not resize owner $owner melds',
            );
            expect(
              dense.widths[owner],
              closeTo(baseline.widths[owner]!, .01),
              reason:
                  '$viewport $orientation: changing owner $denseOwner '
                  'content must not resize owner $owner cards',
            );
          }
          if (viewport.width == 390) {
            expect(
              dense.widths[denseOwner]!,
              lessThan(baseline.widths[denseOwner]!),
              reason:
                  '$orientation dense content shrinks only owner $denseOwner cards when its compact area requires it',
            );
            for (var owner = 0; owner < 4; owner++) {
              if (owner == denseOwner) continue;
              expect(
                dense.widths[owner],
                closeTo(baseline.widths[owner]!, .01),
                reason:
                    '$viewport $orientation dense owner $denseOwner does not resize owner $owner',
              );
            }
          }
        }
      }
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('human-based initial meld size updates after viewport resize', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final game = Game(
      deck: Deck(),
      players: List.generate(4, (index) => Player('P$index')),
    );
    for (var owner = 0; owner < 4; owner++) {
      game.players[owner].melds.add(Meld(cards: [
        CardModel(id: 13000 + owner * 10, rank: 7, suit: SpanishSuit.oros),
        CardModel(id: 13001 + owner * 10, rank: 7, suit: SpanishSuit.copas),
        CardModel(id: 13002 + owner * 10, rank: 7, suit: SpanishSuit.bastos),
      ]));
    }

    double humanFaceWidth() {
      final area = find.byKey(const ValueKey('human-meld-area'));
      final meld = tester.widgetList<MeldWidget>(
        find.descendant(of: area, matching: find.byType(MeldWidget)),
      ).single;
      return CardGeometry.faceWidthFromOuterRect(
        tester.getRect(find.byKey(meld.cardKeys!.first)),
      );
    }

    await tester.binding.setSurfaceSize(const Size(1024, 1200));
    await tester.pumpWidget(MaterialApp(
      home: GameScreen(
        key: const ValueKey('resizing-board'),
        game: game,
        initialMeldOrientation: MeldOrientation.vertical,
      ),
    ));
    await tester.pumpAndSettle();
    final wideWidth = humanFaceWidth();

    await tester.binding.setSurfaceSize(const Size(490, 440));
    await tester.pump();
    await tester.pumpAndSettle();
    final compactWidth = humanFaceWidth();

    expect(compactWidth, lessThan(wideWidth));
    for (final areaKey in [
      'human-meld-area',
      'right-meld-area',
      'top-meld-area',
      'left-meld-area',
    ]) {
      final area = tester.widget<MeldAreaWidget>(
        find.byKey(ValueKey(areaKey)),
      );
      expect(
        area.geometry.cardWidth,
        closeTo(compactWidth, .02),
        reason: '$areaKey receives the recomputed compact reference',
      );
    }
  });
}
