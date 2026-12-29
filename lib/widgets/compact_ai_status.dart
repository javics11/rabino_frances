import 'dart:math' as math;

import 'package:flutter/material.dart';

class CompactAiStatus extends StatelessWidget {
  final String playerName;
  final int cardCount;

  const CompactAiStatus({
    super.key,
    required this.playerName,
    required this.cardCount,
  });

  static Size preferredSize(
    BuildContext context, {
    required String playerName,
    required int cardCount,
  }) {
    double textWidth(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        maxLines: 1,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      return painter.width;
    }

    double textHeight(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        maxLines: 1,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      return painter.height;
    }

    final count = '\u00D7 $cardCount';
    final nameWidth = textWidth(playerName, _nameStyle);
    final countWidth = textWidth(count, _countStyle);
    final contentHeight = math
        .max(
          math.max(
            textHeight(playerName, _nameStyle),
            textHeight(count, _countStyle),
          ),
          12,
        )
        .toDouble();
    return Size(nameWidth + 4 + 14 + 3 + countWidth + 8, contentHeight + 4);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(4),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableWidth = constraints.maxWidth;
          final nameWidth = _textWidth(context, playerName, _nameStyle);
          final countWidth = _textWidth(
            context,
            '\u00D7 $cardCount',
            _countStyle,
          );
          final wideWidth = nameWidth + 4 + 14 + 3 + countWidth;
          final fanCountWidth = 14 + 2 + countWidth;
          final nameHeight = _textHeight(context, playerName, _nameStyle);
          final countHeight = _textHeight(
            context,
            '\u00D7 $cardCount',
            _countStyle,
          );
          final wide = !constraints.hasBoundedWidth ||
              availableWidth >= wideWidth;
          final medium = !wide && availableWidth >= fanCountWidth;
          final wideNameWidth = constraints.hasBoundedWidth
              ? math.min(
                  nameWidth,
                  (availableWidth - 4 - 14 - 3 - countWidth)
                      .clamp(0.0, availableWidth)
                      .toDouble(),
                ).toDouble()
              : null;
          final narrowNameWidth = constraints.hasBoundedWidth
              ? math.min(
                  nameWidth,
                  (availableWidth - 14 - 2)
                      .clamp(0.0, availableWidth)
                      .toDouble(),
                ).toDouble()
              : null;
          final normalContent = wide
              ? _wideContent(wideNameWidth)
              : medium
                  ? _mediumContent(
                      math.min(nameWidth, availableWidth).toDouble(),
                    )
                  : _narrowContent(narrowNameWidth);
          final requiredHeight = wide
              ? math.max(nameHeight, math.max(countHeight, 12))
              : medium
                  ? nameHeight + math.max(countHeight, 12)
                  : math.max(12, nameHeight + countHeight);
          final needsCompact = constraints.hasBoundedHeight &&
              requiredHeight > constraints.maxHeight;
          final content = needsCompact && constraints.hasBoundedWidth
              ? _boundedCompactContent(
                  availableWidth,
                  countWidth,
                  nameWidth,
                )
              : needsCompact
                  ? _compactContent
                  : normalContent;
          final fittedContent = constraints.hasBoundedWidth ||
                  constraints.hasBoundedHeight
              ? FittedBox(fit: BoxFit.scaleDown, child: content)
              : content;
          return Align(
            alignment: Alignment.center,
            widthFactor: 1,
            heightFactor: 1,
            child: fittedContent,
          );
        },
      ),
    );
  }

  Widget _wideContent(double? nameWidth) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _nameText(nameWidth),
          const SizedBox(width: 4),
          _cardBacks,
          const SizedBox(width: 3),
          _countText,
        ],
      );

  Widget _mediumContent(double nameWidth) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _nameText(nameWidth),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _cardBacks,
              const SizedBox(width: 2),
              _countText,
            ],
          ),
        ],
      );

  Widget _narrowContent(double? nameWidth) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _cardBacks,
              const SizedBox(width: 2),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _nameText(nameWidth),
                  _countText,
                ],
              ),
            ],
          ),
        ],
      );

  double _textWidth(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      maxLines: 1,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    return painter.width;
  }

  double _textHeight(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      maxLines: 1,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    return painter.height;
  }

  Widget get _compactContent => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _nameText(null),
          const SizedBox(width: 2),
          _cardBacks,
          const SizedBox(width: 2),
          _countText,
        ],
      );

  Widget _boundedCompactContent(
    double availableWidth,
    double countWidth,
    double naturalNameWidth,
  ) {
    const gap = 2.0;
    const cardWidth = 14.0;
    final nameWidth = math.min(
      naturalNameWidth,
      (availableWidth - gap - cardWidth - gap - countWidth)
          .clamp(0.0, availableWidth)
          .toDouble(),
    ).toDouble();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _nameText(nameWidth),
        const SizedBox(width: gap),
        _cardBacks,
        const SizedBox(width: gap),
        _countText,
      ],
    );
  }

  static const _nameStyle = TextStyle(
    color: Colors.white,
    fontSize: 11,
    fontWeight: FontWeight.bold,
  );

  static const _countStyle = TextStyle(color: Colors.white, fontSize: 11);

  Widget _nameText(double? maxWidth) {
    final text = Text(
      playerName,
      key: const ValueKey('compact-ai-status-name'),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      semanticsLabel: playerName,
      style: _nameStyle,
    );
    return maxWidth == null ? text : SizedBox(width: maxWidth, child: text);
  }

  Widget get _countText => Text(
        '\u00D7 $cardCount',
        key: const ValueKey('compact-ai-status-count'),
        style: _countStyle,
      );

  Widget get _cardBacks => const SizedBox(
        key: ValueKey('compact-ai-status-cards'),
        width: 14,
        height: 12,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 2,
              child: _MiniCardBack(
                key: ValueKey('compact-ai-status-mini-card-0'),
              ),
            ),
            Positioned(
              left: 3,
              top: 0,
              child: _MiniCardBack(
                key: ValueKey('compact-ai-status-mini-card-1'),
              ),
            ),
          ],
        ),
      );
}

class _MiniCardBack extends StatelessWidget {
  const _MiniCardBack({super.key});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.indigo,
        border: Border.all(color: Colors.white, width: .5),
        borderRadius: BorderRadius.circular(1),
      ),
      child: const SizedBox(width: 7, height: 10),
    );
  }
}
