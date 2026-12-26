import 'package:material_ui/material_ui.dart';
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

  static final RegExp _delimitedRegex = RegExp(
    r'(\\\((.+?)\\\)|\\\[(.+?)\\\]|\$\$((?:.|\n)+?)\$\$|\$((?:[^\$\\]|\\.)+?)\$)',
    dotAll: true,
  );

  static final RegExp _bareMathRegex = RegExp(
    r'(?:\\(?:displaystyle|frac|binom|sum|prod|int|text|in|times|cdot|leq|geq|neq|to|infty|exp|pi)\b(?:\s*\{[^{}]*\}|\s*[_^](?:\{[^{}]*\}|\S+))*'
    r'|(?:sum|prod)_(?:\{[^{}]*\}|\S+)(?:\s*\^(?:\{[^{}]*\}|\S+))?'
    r'|(?<![A-Za-z0-9_])(?:[A-Za-z0-9]+|C\([^)]+\))\s*[_^](?:\{[^{}]*\}|[^\s,;:?!)]+))',
  );

  static final RegExp _leadingDoubleSlash = RegExp(r'^\\+(?=\\)');
  static final RegExp _trailingStraySlash = RegExp(r'(?<!\\)\\\s*$');

  String _normalizeBareExpr(String raw) {
    var out = raw.trim();
    out = out.replaceFirst(_leadingDoubleSlash, r'\');
    out = out.replaceAllMapped(
      RegExp(r'(^|[\s(])sum_'),
      (m) => '${m.group(1)}\\sum_',
    );
    out = out.replaceAllMapped(
      RegExp(r'(^|[\s(])prod_'),
      (m) => '${m.group(1)}\\prod_',
    );
    return _sanitizeTeX(out);
  }

  String _sanitizeTeX(String expr) {
    var out = expr
        .replaceAll(r'\left(', '(')
        .replaceAll(r'\right)', ')')
        .replaceAll(r'\left[', '[')
        .replaceAll(r'\right]', ']')
        .replaceAll(r'\left|', '|')
        .replaceAll(r'\right|', '|')
        .replaceAll('∈', r'\in ')
        .replaceAll('×', r'\times ')
        .replaceAll('∗', '*')
        .replaceAll('π', r'\pi ')
        .trim();

    out = out.replaceFirst(_leadingDoubleSlash, r'\');

    var depth = 0;
    final buf = StringBuffer();
    for (var i = 0; i < out.length; i++) {
      final ch = out[i];
      if (ch == '{') {
        depth++;
        buf.write(ch);
      } else if (ch == '}') {
        if (depth > 0) {
          depth--;
          buf.write(ch);
        }
      } else {
        buf.write(ch);
      }
    }
    out = buf.toString().trim();
    if (depth > 0) {
      out = '$out${'}' * depth}';
    }
    return out;
  }

  void _appendTextSpan(List<InlineSpan> spans, String chunk, TextStyle effectiveStyle) {
    if (chunk.isEmpty) return;
    final cleaned = spans.isNotEmpty && spans.last is WidgetSpan
        ? chunk.replaceFirst(_trailingStraySlash, '')
        : chunk;
    if (cleaned.isEmpty) return;
    spans.add(TextSpan(text: cleaned, style: effectiveStyle));
  }

  WidgetSpan _buildMathSpan(
    String expression,
    String fallbackText,
    TextStyle effectiveStyle, {
    required bool isBlock,
  }) {
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: _MathSegment(
        expression: expression,
        fallbackText: fallbackText,
        style: effectiveStyle,
        isBlock: isBlock,
      ),
    );
  }

  bool spansTrimLeadingSlash({required bool spansState}) => spansState;

  void _stripSlashBeforeMath(List<InlineSpan> spans) {
    if (spans.isEmpty) return;
    final last = spans.last;
    if (last is TextSpan && last.text != null) {
      final trimmed = last.text!.replaceFirst(_trailingStraySlash, '');
      if (trimmed != last.text) {
        spans[spans.length - 1] = TextSpan(text: trimmed, style: last.style);
      }
    }
  }

  List<InlineSpan> _buildBareSpans(String input, TextStyle effectiveStyle) {
    final matches = _bareMathRegex.allMatches(input).toList();
    if (matches.isEmpty) {
      return [TextSpan(text: input, style: effectiveStyle)];
    }

    final spans = <InlineSpan>[];
    var pos = 0;
    for (final m in matches) {
      if (m.start > pos) {
        _appendTextSpan(spans, input.substring(pos, m.start), effectiveStyle);
      }
      _stripSlashBeforeMath(spans);
      final raw = m.group(0)!;
      spans.add(
        _buildMathSpan(
          _normalizeBareExpr(raw),
          raw,
          effectiveStyle,
          isBlock: false,
        ),
      );
      pos = m.end;
    }
    if (pos < input.length) {
      _appendTextSpan(spans, input.substring(pos), effectiveStyle);
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in _delimitedRegex.allMatches(text)) {
      if (match.start > cursor) {
        final bare = _buildBareSpans(text.substring(cursor, match.start), effectiveStyle);
        for (final s in bare) {
          if (s is TextSpan && s.text != null) {
            _appendTextSpan(spans, s.text!, effectiveStyle);
          } else {
            spans.add(s);
          }
        }
      }

      _stripSlashBeforeMath(spans);
      final rawToken = match.group(0)!;
      final isBlock = rawToken.startsWith(r'\[') || rawToken.startsWith(r'$$');
      final rawExpr = (match.group(2) ??
              match.group(3) ??
              match.group(4) ??
              match.group(5) ??
              '')
          .trim();

      spans.add(
        _buildMathSpan(
          _normalizeBareExpr(rawExpr),
          rawToken,
          effectiveStyle,
          isBlock: isBlock,
        ),
      );
      cursor = match.end;
    }

    if (cursor < text.length) {
      final bare = _buildBareSpans(text.substring(cursor), effectiveStyle);
      for (final s in bare) {
        if (s is TextSpan && s.text != null) {
          _appendTextSpan(spans, s.text!, effectiveStyle);
        } else {
          spans.add(s);
        }
      }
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
    final cleanExpr = expression.replaceFirst(MathText._leadingDoubleSlash, r'\');
    final mathStyle = isBlock ? MathStyle.display : MathStyle.text;
    final resolvedStyle = style.copyWith(fontSize: style.fontSize ?? 15);
    final widget = Math.tex(
      cleanExpr,
      mathStyle: mathStyle,
      textStyle: resolvedStyle,
      onErrorFallback: (_) => Text(fallbackText, style: style),
    );

    if (!isBlock) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: widget,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: widget,
    );
  }
}