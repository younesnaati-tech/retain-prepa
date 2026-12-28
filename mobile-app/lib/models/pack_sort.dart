enum PackSortBy {
  difficulty,
  importedAt,
  chapterNumber,
  lowestScore,
}

class PackSortOption {
  const PackSortOption({
    required this.by,
    this.descending = false,
  });

  final PackSortBy by;
  final bool descending;

  PackSortOption toggled(PackSortBy nextBy) {
    if (by == nextBy) {
      return PackSortOption(by: nextBy, descending: !descending);
    }
    return PackSortOption(
      by: nextBy,
      descending: nextBy == PackSortBy.importedAt,
    );
  }
}

class PackSortItem {
  const PackSortItem({
    required this.packId,
    required this.matiere,
    required this.chapitre,
    required this.questionCount,
    this.difficulty = 0,
    this.importedAt,
    this.chapterNumber,
    this.successRatio,
  });

  final String packId;
  final String matiere;
  final String chapitre;
  final int questionCount;
  final int difficulty;
  final DateTime? importedAt;
  final int? chapterNumber;
  final double? successRatio;
}

int? extractChapterNumber(String chapitre, {int? explicitNumber}) {
  if (explicitNumber != null) return explicitNumber;
  final match = RegExp(
    r'(?:chapitre|ch\.?|n°|numéro)?\s*(\d+)',
    caseSensitive: false,
  ).firstMatch(chapitre);
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}

List<PackSortItem> sortPacks(List<PackSortItem> items, PackSortOption option) {
  final copy = List<PackSortItem>.from(items);
  final dir = option.descending ? -1 : 1;

  int compareNullableInt(int? a, int? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return a.compareTo(b);
  }

  int compareNullableDate(DateTime? a, DateTime? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return a.compareTo(b);
  }

  copy.sort((a, b) {
    int cmp = 0;
    switch (option.by) {
      case PackSortBy.difficulty:
        cmp = a.difficulty.compareTo(b.difficulty);
        break;
      case PackSortBy.importedAt:
        cmp = compareNullableDate(a.importedAt, b.importedAt);
        break;
      case PackSortBy.chapterNumber:
        final chapA = extractChapterNumber(a.chapitre, explicitNumber: a.chapterNumber);
        final chapB = extractChapterNumber(b.chapitre, explicitNumber: b.chapterNumber);
        cmp = compareNullableInt(chapA, chapB);
        break;
      case PackSortBy.lowestScore:
        final ra = a.successRatio ?? -1.0;
        final rb = b.successRatio ?? -1.0;
        cmp = ra.compareTo(rb);
        break;
    }
    if (cmp != 0) return cmp * dir;
    return a.chapitre.toLowerCase().compareTo(b.chapitre.toLowerCase());
  });

  return copy;
}
