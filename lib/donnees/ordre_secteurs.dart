// Ordre des rayons et des secteurs de la préparation et du mail de la liste (déplacé de ecrans/catalogue.dart le
// 20/12/2026 : le mail suit les mêmes règles que l'écran).
import 'import_texte.dart' show normaliser;
import 'modele.dart';
import 'univers.dart';

/// Rayons visibles, dans l'ordre choisi par le foyer (ceux qu'il n'a pas placés gardent leur ordre, à la suite).
/// Les secteurs dans l'ordre où le catalogue les montre : univers, rayons (ordre du foyer), secteurs.
List<String> secteursOrdreCatalogue(Etat etat) {
  final ranges = rayonsRanges(etat);
  return [
    for (final u in [...universDesRayons.keys, autresRayons])
      for (final r in ranges)
        if (universDuRayon(r.nom, etat.universRayons) == u)
          for (final s in etat.secteursVisibles(r.id)) s.id,
  ];
}

/// 18/12/2026 (Aristide) : le tri A→Z de la préparation porte sur le nom du SECTEUR affiché (bandeau), tous rayons confondus.
List<String> secteursOrdreAlphabetique(Etat etat) {
  final secteurs = [for (final r in etat.rayonsVisibles) ...etat.secteursVisibles(r.id)]
    ..sort((a, b) => normaliser(a.nom).compareTo(normaliser(b.nom)));
  return [for (final s in secteurs) s.id];
}

List<Rayon> rayonsRanges(Etat etat) {
  final l = etat.rayonsVisibles;
  if (etat.ordreRayons.isEmpty) return l;
  final rang = {for (var i = 0; i < etat.ordreRayons.length; i++) etat.ordreRayons[i]: i};
  final initial = {for (var i = 0; i < l.length; i++) l[i].nom: i};
  return [...l]..sort((a, b) => (rang[a.nom] ?? 100000 + initial[a.nom]!).compareTo(rang[b.nom] ?? 100000 + initial[b.nom]!));
}

