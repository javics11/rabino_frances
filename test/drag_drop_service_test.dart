import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabino_frances/services/drag_drop_service.dart';
import 'package:rabino_frances/widgets/meld_orientation.dart';

void main() {
  test('maps horizontal row-local positions to logical insertion indexes', () {
    const rects = [
      Rect.fromLTWH(0, 0, 100, 80),
      Rect.fromLTWH(124, 0, 100, 80),
      Rect.fromLTWH(248, 0, 100, 80),
      Rect.fromLTWH(40, 92, 100, 80),
      Rect.fromLTWH(164, 92, 100, 80),
    ];
    const area = Rect.fromLTWH(0, 0, 400, 200);

    expect(
      DragDropService.findHorizontalMeldInsertionTarget(
        position: const Offset(10, 40),
        areaRect: area,
        meldRects: rects,
      )!.insertionIndex,
      0,
    );
    expect(
      DragDropService.findHorizontalMeldInsertionTarget(
        position: const Offset(112, 40),
        areaRect: area,
        meldRects: rects,
      )!.insertionIndex,
      1,
    );
    expect(
      DragDropService.findHorizontalMeldInsertionTarget(
        position: const Offset(10, 132),
        areaRect: area,
        meldRects: rects,
      )!.insertionIndex,
      3,
    );
    expect(
      DragDropService.findHorizontalMeldInsertionTarget(
        position: const Offset(152, 132),
        areaRect: area,
        meldRects: rects,
      )!.insertionIndex,
      4,
    );
    expect(
      DragDropService.findHorizontalMeldInsertionTarget(
        position: const Offset(300, 132),
        areaRect: area,
        meldRects: rects,
      )!.insertionIndex,
      5,
    );
  });

  test('does not treat row transition as a physical inter-meld gap', () {
    const rects = [
      Rect.fromLTWH(0, 0, 100, 80),
      Rect.fromLTWH(124, 0, 100, 80),
      Rect.fromLTWH(40, 92, 100, 80),
    ];
    const area = Rect.fromLTWH(0, 0, 300, 200);
    final target = DragDropService.findHorizontalMeldInsertionTarget(
      position: const Offset(112, 40),
      areaRect: area,
      meldRects: rects,
    );
    expect(target!.insertionIndex, 1);
    expect(rects[1].bottom, lessThanOrEqualTo(rects[2].top));
  });

  testWidgets('recognizes the physical gap between melds', (tester) async {
    final areaKey = GlobalKey();
    final leftKey = GlobalKey();
    final rightKey = GlobalKey();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          key: areaKey,
          height: 120,
          child: Row(
            children: [
              SizedBox(key: leftKey, width: 100, height: 100),
              const SizedBox(width: 24),
              SizedBox(key: rightKey, width: 100, height: 100),
            ],
          ),
        ),
      ),
    ));

    final left = DragDropService.getGlobalRect(leftKey)!;
    final right = DragDropService.getGlobalRect(rightKey)!;
    final result = DragDropService.findDropTarget(
      position: Offset((left.right + right.left) / 2, left.center.dy),
      discardPileKey: GlobalKey(),
      meldAreaKey: areaKey,
      meldKeys: [leftKey, rightKey],
      meldCardKeys: [[], []],
    );

    expect(result.type, DropTargetType.meldArea);
  });

  testWidgets('keeps meld bounds and card targets higher priority', (tester) async {
    final areaKey = GlobalKey();
    final leftKey = GlobalKey();
    final rightKey = GlobalKey();
    final leftCardKey = GlobalKey();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          key: areaKey,
          height: 120,
          child: Row(
            children: [
              SizedBox(
                key: leftKey,
                width: 100,
                height: 100,
                child: SizedBox(key: leftCardKey, width: 40, height: 80),
              ),
              const SizedBox(width: 24),
              SizedBox(key: rightKey, width: 100, height: 100),
            ],
          ),
        ),
      ),
    ));

    final left = DragDropService.getGlobalRect(leftKey)!;
    final right = DragDropService.getGlobalRect(rightKey)!;
    final card = DragDropService.getGlobalRect(leftCardKey)!;

    DropResult find(Offset position) => DragDropService.findDropTarget(
          position: position,
          discardPileKey: GlobalKey(),
          meldAreaKey: areaKey,
          meldKeys: [leftKey, rightKey],
          meldCardKeys: [
            [leftCardKey],
            [],
          ],
          ownerPlayerIndex: 2,
        );

    expect(find(left.center).type, DropTargetType.existingMeld);
    expect(find(left.center).ownerPlayerIndex, 2);
    expect(find(left.center).meldIndex, 0);
    expect(find(right.center).type, DropTargetType.existingMeld);
    expect(find(Offset(card.center.dx, card.center.dy)).type,
        DropTargetType.existingMeld);
    expect(
      find(Offset(left.left - 2, left.center.dy)).type,
      DropTargetType.existingMeld,
    );
  });

  testWidgets('side-seat card insertion follows its rotated meld axis', (
    tester,
  ) async {
    final areaKey = GlobalKey();
    final meldKey = GlobalKey();
    final cardKey = GlobalKey();

    for (final turns in [1, 3]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            key: areaKey,
            width: 160,
            height: 120,
            child: Center(
              child: SizedBox(
                width: 120,
                height: 80,
                child: OverflowBox(
                  minWidth: 80,
                  maxWidth: 80,
                  minHeight: 120,
                  maxHeight: 120,
                  child: Transform.rotate(
                    angle: turns * math.pi / 2,
                    child: SizedBox(
                      key: meldKey,
                      width: 80,
                      height: 120,
                      child: SizedBox(key: cardKey, width: 80, height: 120),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ));

      final cardRect = DragDropService.getGlobalRect(cardKey)!;
      DropResult find(Offset position, {bool reverseOrder = false}) =>
        DragDropService.findDropTarget(
          position: position,
          discardPileKey: GlobalKey(),
          meldAreaKey: areaKey,
          meldKeys: [meldKey],
          meldCardKeys: [[cardKey]],
          rotationQuarterTurns: turns,
          orientation: MeldOrientation.horizontal,
          reverseOrder: reverseOrder,
        );

      expect(
        find(Offset(cardRect.center.dx, cardRect.top + 1)).insertionIndex,
        turns == 1 ? 0 : 1,
      );
      expect(
        find(Offset(cardRect.center.dx, cardRect.bottom - 1)).insertionIndex,
        turns == 1 ? 1 : 0,
      );
      expect(
        find(
          Offset(cardRect.center.dx, cardRect.top + 1),
          reverseOrder: true,
        ).insertionIndex,
        turns == 1 ? 1 : 0,
      );
    }
  });

  testWidgets('supports a long left meld and short right meld', (tester) async {
    final areaKey = GlobalKey();
    final leftKey = GlobalKey();
    final rightKey = GlobalKey();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          key: areaKey,
          height: 400,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(key: leftKey, width: 100, height: 350),
              const SizedBox(width: 24),
              SizedBox(key: rightKey, width: 100, height: 150),
            ],
          ),
        ),
      ),
    ));

    final left = DragDropService.getGlobalRect(leftKey)!;
    final right = DragDropService.getGlobalRect(rightKey)!;
    final result = DragDropService.findDropTarget(
      position: Offset((left.right + right.left) / 2, left.top + 300),
      discardPileKey: GlobalKey(),
      meldAreaKey: areaKey,
      meldKeys: [leftKey, rightKey],
      meldCardKeys: [[], []],
    );

    expect(result.type, DropTargetType.meldArea);
  });

  testWidgets('supports a short left meld and long right meld', (tester) async {
    final areaKey = GlobalKey();
    final leftKey = GlobalKey();
    final rightKey = GlobalKey();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          key: areaKey,
          height: 400,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(key: leftKey, width: 100, height: 150),
              const SizedBox(width: 24),
              SizedBox(key: rightKey, width: 100, height: 350),
            ],
          ),
        ),
      ),
    ));

    final left = DragDropService.getGlobalRect(leftKey)!;
    final right = DragDropService.getGlobalRect(rightKey)!;
    final result = DragDropService.findDropTarget(
      position: Offset((left.right + right.left) / 2, left.top + 300),
      discardPileKey: GlobalKey(),
      meldAreaKey: areaKey,
      meldKeys: [leftKey, rightKey],
      meldCardKeys: [[], []],
    );

    expect(result.type, DropTargetType.meldArea);
  });

  testWidgets('rejects an inter-meld X gap outside the meld area', (tester) async {
    final areaKey = GlobalKey();
    final leftKey = GlobalKey();
    final rightKey = GlobalKey();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          key: areaKey,
          height: 400,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(key: leftKey, width: 100, height: 150),
              const SizedBox(width: 24),
              SizedBox(key: rightKey, width: 100, height: 150),
            ],
          ),
        ),
      ),
    ));

    final left = DragDropService.getGlobalRect(leftKey)!;
    final right = DragDropService.getGlobalRect(rightKey)!;
    final result = DragDropService.findDropTarget(
      position: Offset((left.right + right.left) / 2, 450),
      discardPileKey: GlobalKey(),
      meldAreaKey: areaKey,
      meldKeys: [leftKey, rightKey],
      meldCardKeys: [[], []],
    );

    expect(result.type, DropTargetType.none);
  });
}
