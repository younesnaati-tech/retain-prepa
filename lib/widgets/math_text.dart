import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

class MathText extends StatelessWidget {
  const MathText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign = TextAlign.start,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign textAlign;

  static final RegExp _tokenRegex = RegExp(
    r'(\\\((.+?)\\\)|\\\[(.+?)\\\])',
    dotAll: true,
  );

  String _sanitizeTeX(String expr) {
    return expr
        .replaceAll(r'\left(', '(')
        .replaceAll(r'\right)', ')')
        .replaceAll(r'\left[', '[')
        .replaceAll(r'\right]', ']')
        .replaceAll(r'\left|', '|')
        .replaceAll(r'\right|', '|')
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in _tokenRegex.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(
            text: text.substring(cursor, match.start),
            style: effectiveStyle,
          ),
        );
      }

      final rawToken = match.group(0)!;
      final isBlock = rawToken.startsWith(r'\[');
      final rawExpr = (match.group(2) ?? match.group(3) ?? '').trim();
      final cleaned = _sanitizeTeX(rawExpr);

      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: _MathSegment(
            expression: cleaned,
            fallbackText: rawToken,
            style: effectiveStyle,
            isBlock: isBlock,
          ),
        ),
      );

      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(
        TextSpan(
          text: text.substring(cursor),
          style: effectiveStyle,
        ),
      );
    }

    if (spans.isEmpty) {
      return Text(
        text,
        style: effectiveStyle,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      );
    }

    return Text.rich(
      TextSpan(children: spans),
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
    );
  }
}

class _MathSegment extends StatelessWidget {
  const _MathSegment({
    required this.expression,
    required this.fallbackText,
    required this.style,
    required this.isBlock,
  });

  final String expression;
  final String fallbackText;
  final TextStyle style;
  final bool isBlock;

  @override
  Widget build(BuildContext context) {
    final mathStyle = isBlock ? MathStyle.display : MathStyle.text;
    final widget = Math.tex(
      expression,
      mathStyle: mathStyle,
      textStyle: style,
      onErrorFallback: (_) => Text(fallbackText, style: style),
    );

    if (!isBlock) return widget;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: widget,
    );
  }
}