import 'models.dart';

abstract class PackStore {
  Future<List<QCMPack>> loadPacks();
}

class MemoryPackStore implements PackStore {
  MemoryPackStore({List<QCMPack>? initialPacks})
      : _packs = initialPacks ?? sampleMpsiPacks;

  final List<QCMPack> _packs;

  @override
  Future<List<QCMPack>> loadPacks() async => List.unmodifiable(_packs);
}

const List<QCMPack> sampleMpsiPacks = [
  QCMPack(
    id: 'mpsi-optique-01',
    matiere: 'Physique',
    chapitre: 'Optique géométrique',
    createdAt: '2026-12-24',
    sha256: 'demo-optique',
    questions: [
      Question(
        id: 1,
        questionHash: 'q-opt-1',
        difficulte: 'Standard',
        enonce:
            "Pour une lentille mince convergente de vergence V > 0, où se forme l'image d'un objet réel situé au foyer objet principal F ?",
        choix: [
          "À l'infini",
          "Au foyer image principal F'",
          'Au centre optique O',
          "À distance 2f'",
        ],
        bonneReponseIndex: 0,
        explication:
            "Tout rayon issu de F émerge d'une lentille mince en un faisceau parallèle à l'axe optique.",
        pointsClesPieges:
            "Ne pas confondre objet à l'infini (image en F') et objet en F (image à l'infini).",
        sourcePages: [12, 13],
        tags: ['lentille', 'foyer'],
      ),
      Question(
        id: 2,
        questionHash: 'q-opt-2',
        difficulte: 'Piège',
        enonce:
            "Avec la relation de conjugaison de Descartes (1/OA' - 1/OA = 1/f'), quel est le signe de f' pour une lentille divergente ?",
        choix: [
          'Strictement négatif',
          'Strictement positif',
          'Nul',
          'Dépendant du sens de la lumière',
        ],
        bonneReponseIndex: 0,
        explication:
            "La vergence V = 1/f' d'une lentille divergente est négative, donc f' < 0.",
        pointsClesPieges:
            "Vérifier l'origine algébrique (centre optique O) avant d'appliquer les signes.",
        sourcePages: [15],
        tags: ['descartes', 'signes'],
      ),
    ],
  ),
];