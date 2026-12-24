import 'package:material_ui/material_ui.dart';

@immutable
class RetainThemeTokens extends ThemeExtension<RetainThemeTokens> {
  const RetainThemeTokens({
    required this.success,
    required this.error,
    required this.trapAmber,
    required this.metadataSlate,
    required this.cardBorder,
    required this.accentSoft,
    required this.successSoft,
    required this.errorSoft,
    required this.trapSoft,
  });

  final Color success;
  final Color error;
  final Color trapAmber;
  final Color metadataSlate;
  final Color cardBorder;
  final Color accentSoft;
  final Color successSoft;
  final Color errorSoft;
  final Color trapSoft;

  static const light = RetainThemeTokens(
    success: Color(0xFF15803D),
    error: Color(0xFFB91C1C),
    trapAmber: Color(0xFFB45309),
    metadataSlate: Color(0xFF475569),
    cardBorder: Color(0xFFCBD5E1),
    accentSoft: Color(0xFFEFF6FF),
    successSoft: Color(0xFFDCFCE7),
    errorSoft: Color(0xFFFEE2E2),
    trapSoft: Color(0xFFFEF3C7),
  );

  static const dark = RetainThemeTokens(
    success: Color(0xFF4ADE80),
    error: Color(0xFFF87171),
    trapAmber: Color(0xFFFBBF24),
    metadataSlate: Color(0xFF94A3B8),
    cardBorder: Color(0xFF334155),
    accentSoft: Color(0xFF172554),
    successSoft: Color(0xFF14532D),
    errorSoft: Color(0xFF7F1D1D),
    trapSoft: Color(0xFF78350F),
  );

  @override
  RetainThemeTokens copyWith({
    Color? success,
    Color? error,
    Color? trapAmber,
    Color? metadataSlate,
    Color? cardBorder,
    Color? accentSoft,
    Color? successSoft,
    Color? errorSoft,
    Color? trapSoft,
  }) {
    return RetainThemeTokens(
      success: success ?? this.success,
      error: error ?? this.error,
      trapAmber: trapAmber ?? this.trapAmber,
      metadataSlate: metadataSlate ?? this.metadataSlate,
      cardBorder: cardBorder ?? this.cardBorder,
      accentSoft: accentSoft ?? this.accentSoft,
      successSoft: successSoft ?? this.successSoft,
      errorSoft: errorSoft ?? this.errorSoft,
      trapSoft: trapSoft ?? this.trapSoft,
    );
  }

  @override
  RetainThemeTokens lerp(ThemeExtension<RetainThemeTokens>? other, double t) {
    if (other is! RetainThemeTokens) return this;
    return RetainThemeTokens(
      success: Color.lerp(success, other.success, t) ?? success,
      error: Color.lerp(error, other.error, t) ?? error,
      trapAmber: Color.lerp(trapAmber, other.trapAmber, t) ?? trapAmber,
      metadataSlate: Color.lerp(metadataSlate, other.metadataSlate, t) ?? metadataSlate,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t) ?? cardBorder,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t) ?? accentSoft,
      successSoft: Color.lerp(successSoft, other.successSoft, t) ?? successSoft,
      errorSoft: Color.lerp(errorSoft, other.error, t) ?? errorSoft,
      trapSoft: Color.lerp(trapSoft, other.trapSoft, t) ?? trapSoft,
    );
  }
}