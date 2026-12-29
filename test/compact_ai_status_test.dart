import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rabino_frances/widgets/compact_ai_status.dart';
import 'package:rabino_frances/widgets/card_back_widget.dart';

void main() {
  testWidgets('compact AI status shows name and current card count', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CompactAiStatus(playerName: 'AI 2', cardCount: 14),
        ),
      ),
    );

    expect(find.text('AI 2'), findsOneWidget);
    expect(find.text('\u00D7 14'), findsOneWidget);
    expect(find.byKey(const ValueKey('compact-ai-status-cards')), findsOneWidget);
    expect(find.byKey(const ValueKey('compact-ai-status-mini-card-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('compact-ai-status-mini-card-1')), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CompactAiStatus(playerName: 'AI 2', cardCount: 9),
        ),
      ),
    );
    expect(find.text('\u00D7 9'), findsOneWidget);
  });

  testWidgets('compact AI status remains a fixed-size indicator', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CompactAiStatus(playerName: 'AI 1', cardCount: 40),
        ),
      ),
    );

    final status = tester.getSize(find.byType(CompactAiStatus));
    expect(status.width, lessThan(180));
    expect(status.height, lessThan(48));
    expect(find.byKey(const ValueKey('compact-ai-status-mini-card-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('compact-ai-status-mini-card-1')), findsOneWidget);
    expect(find.byType(CardBackWidget), findsNothing);
  });

  // Supported multiplayer geometry supplies at least 104 px to this badge;
  // 96 and 108 cover the current narrow responsive range.
  for (final width in [96.0, 108.0]) {
    testWidgets('compact AI status fits a $width pixel region', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: width,
              height: 38,
              child: const CompactAiStatus(
                playerName: 'AI 1',
                cardCount: 14,
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('AI 1'), findsOneWidget);
      expect(find.text('\u00D7 14'), findsOneWidget);
      expect(find.byKey(const ValueKey('compact-ai-status-cards')), findsOneWidget);
      final rect = tester.getRect(find.byType(CompactAiStatus));
      expect(rect.width, lessThanOrEqualTo(width));
      expect(rect.height, lessThanOrEqualTo(38));
    });
  }

  testWidgets('108x38 status fits at 1.5x text scaling', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: const Scaffold(
            body: SizedBox(
              width: 108,
              height: 38,
              child: CompactAiStatus(playerName: 'AI 1', cardCount: 14),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('AI 1'), findsOneWidget);
    expect(find.text('\u00D7 14'), findsOneWidget);
    final statusRect = tester.getRect(find.byType(CompactAiStatus));
    expect(statusRect.width, lessThanOrEqualTo(108));
    expect(statusRect.height, lessThanOrEqualTo(38));
    for (final finder in [
      find.text('AI 1'),
      find.text('\u00D7 14'),
      find.byKey(const ValueKey('compact-ai-status-cards')),
    ]) {
      final childRect = tester.getRect(finder);
      expect(childRect.left, greaterThanOrEqualTo(statusRect.left));
      expect(childRect.top, greaterThanOrEqualTo(statusRect.top));
      expect(childRect.right, lessThanOrEqualTo(statusRect.right));
      expect(childRect.bottom, lessThanOrEqualTo(statusRect.bottom));
    }
  });

  testWidgets('long AI names stay accessible in a compact scaled status',
      (tester) async {
    const name = 'Contrincante extraordinariamente largo';
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: const Scaffold(
            body: SizedBox(
              width: 108,
              height: 38,
              child: CompactAiStatus(playerName: name, cardCount: 14),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text(name), findsOneWidget);
    final nameWidget = tester.widget<Text>(find.text(name));
    expect(nameWidget.overflow, TextOverflow.ellipsis);
    expect(nameWidget.semanticsLabel, name);
    expect(find.text('\u00D7 14'), findsOneWidget);
    expect(
      tester.getRect(find.byType(CompactAiStatus)).width,
      lessThanOrEqualTo(108),
    );
    expect(
      tester.getRect(find.byType(CompactAiStatus)).height,
      lessThanOrEqualTo(38),
    );
  });

  testWidgets('status uses its normal spacious presentation when available',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: const Scaffold(
            body: SizedBox(
              width: 240,
              height: 80,
              child: CompactAiStatus(playerName: 'AI 1', cardCount: 14),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('AI 1'), findsOneWidget);
    expect(find.text('\u00D7 14'), findsOneWidget);
    final rect = tester.getRect(find.byType(CompactAiStatus));
    expect(rect.width, lessThanOrEqualTo(240));
    expect(rect.height, lessThanOrEqualTo(80));
  });
}
