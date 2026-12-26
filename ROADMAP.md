# Roadmap QCM_MPSI (Mobile & Pipeline)

## 1. Filtre multi-critères & mode « Mix colle / DS »
- Filtrer par `matiere` (Maths, Physique, SI) et `chapitre` depuis `manifest.json`.
- Afficher le nombre de questions disponibles et un badge « déjà fait ».
- Mode « Mix colle / DS » : tirage aléatoire de N questions sur un sous-ensemble de chapitres.

## 2. Mode révision des erreurs (consolidation)
- Persistance locale des échecs (`pack_id`, `question_id`, `streak`).
- Compteur de maîtrise : 2 bonnes réponses d'affilée pour retirer une question de la file.

## 3. Garde-fous pipeline & build
- Déplacer `check_all_packs.py` et `update_manifest.py` dans `scripts/`.
- Synchroniser `manifest.json` (`bytes`, `sha256`, `count`) automatiquement à la fin de la génération.
- Bloquer tout build si `mojibake > 0`, doublon d'énoncé ou désynchronisation du manifest.

## 4. Confort mobile
- Rendu maths/physique hors ligne (retour à la ligne, zoom, copie rapide).
- Export / partage du résumé de score par chapitre.
