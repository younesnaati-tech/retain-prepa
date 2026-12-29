import 'package:material_ui/material_ui.dart';
import '../models/pack_sort.dart';

class PackSortBar extends StatelessWidget {
const PackSortBar({
super.key,
required this.option,
required this.onChanged,
this.hasAnyChapterNumber = true,
});

final PackSortOption option;
final ValueChanged<PackSortOption> onChanged;
final bool hasAnyChapterNumber;

@override
Widget build(BuildContext context) {
Widget chip(PackSortBy by, String label, IconData icon) {
  final selected = option.by == by;
  final arrow = selected
      ? (option.descending ? Icons.arrow_downward : Icons.arrow_upward)
      : null;

  return ChoiceChip(
    selected: selected,
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
    avatar: Icon(icon, size: 16),
    label: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label),
        if (arrow != null) ...[
          const SizedBox(width: 4),
          Icon(arrow, size: 14),
        ],
      ],
    ),
    onSelected: (_) => onChanged(option.toggled(by)),
  );
}

final locale = Localizations.maybeLocaleOf(context) ?? const Locale('fr');

return Localizations(
  locale: locale,
  delegates: const <LocalizationsDelegate<dynamic>>[
    DefaultMaterialLocalizations.delegate,
    DefaultWidgetsLocalizations.delegate,
  ],
  child: Material(
    type: MaterialType.transparency,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          chip(PackSortBy.difficulty, 'Difficulté', Icons.signal_cellular_alt),
          const SizedBox(width: 6),
          chip(PackSortBy.importedAt, 'Récent', Icons.schedule),
              const SizedBox(width: 6),
              chip(PackSortBy.lowestScore, 'À revoir', Icons.trending_down),
          if (hasAnyChapterNumber) ...[
            const SizedBox(width: 6),
            chip(PackSortBy.chapterNumber, 'Chapitre', Icons.format_list_numbered),
          ],
        ],
      ),
    ),
  ),
);
}
}
