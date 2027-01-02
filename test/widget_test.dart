// Tests de recette de la maquette IHM v0.2 (Spécification IHM, « Critères de recette »).
// Lancés automatiquement par GitHub (travail « verification ») ; rien à faire à la main.
// Un débordement de texte ou de mise en page fait échouer le test qui l'affiche.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show RenderBox, Axis, Icons, RichText, Offset, Scrollable, TextField, ValueKey, axisDirectionToAxis, Image, AssetImage;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liste_de_courses/composants/icone.dart';
import 'package:liste_de_courses/composants/composants.dart';
import 'package:liste_de_courses/composants/pictogramme.dart';
import 'package:liste_de_courses/composants/signe_perso.dart';
import 'package:liste_de_courses/donnees/catalogue_commun.dart' show Brouillon;
import 'package:liste_de_courses/donnees/envoi.dart';
import 'package:liste_de_courses/donnees/import_texte.dart';
import 'package:liste_de_courses/donnees/recette_ingredients.dart' show recettesFournies;
import 'package:liste_de_courses/donnees/modele.dart';
import 'package:liste_de_courses/donnees/sauvegarde.dart';
import 'package:liste_de_courses/donnees/univers.dart';
import 'package:liste_de_courses/donnees/synchro.dart' show ServeurMqtt;
import 'package:liste_de_courses/ecrans/foyer.dart' show choisirPersonne;
import 'package:liste_de_courses/ecrans/editeur_catalogue.dart';
import 'package:liste_de_courses/donnees/ticket_recu.dart';
import 'package:liste_de_courses/ecrans/coquille.dart';
import 'package:liste_de_courses/ecrans/archives.dart';
import 'package:liste_de_courses/ecrans/corbeille.dart' show EcranCorbeille;
import 'package:liste_de_courses/ecrans/historique.dart' show BlocTicket, SousEcranHistorique;
import 'package:liste_de_courses/ecrans/listes.dart' show SousEcranCourses;
import 'package:liste_de_courses/ecrans/travail.dart' show EcranConstruction, EcranConsultation, EcranCoursesSecteur, FeuillePromotion, LigneArticle, codeCourtPackaging;
import 'package:liste_de_courses/main.dart';
import 'package:liste_de_courses/navigation.dart';

Future<void> _chargerPolice() async {
  final loader = FontLoader('Atkinson');
  for (final f in ['assets/polices/AtkinsonHyperlegible-Regular.ttf', 'assets/polices/AtkinsonHyperlegible-Bold.ttf']) {
    loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

void _donnees() {
  final e = Etat.instance;
  e.enregistrementActif = false;
  EcranConstruction.promoApresRecherche = false; // le volet « Promo » est essayé à part
  e.lire(jsonDecode(File('assets/donnees_maquette.json').readAsStringSync()) as Map<String, dynamic>);
  // Les anciens essais regardent les bandeaux de secteur (présentation par rayon essayée à part, 20/12/2026).
  e.presentationPreparation = 'secteur';
  Nav.i.reinitialiser();
  BarreOnglets.masquageAuDefilement = false; // la barre reste en place (essai à part)
  BarreOnglets.visible.value = true;
}

/// Écran de référence : 390 × 844 avec encoche et barre du bas.
void _telephone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
  addTearDown(tester.view.reset);
}

Future<void> _lancer(WidgetTester tester) async {
  _telephone(tester);
  await tester.pumpWidget(const ListeDeCoursesApp());
  await tester.pumpAndSettle();
}

/// Lance l'application (onglet Accueil) et va dans l'onglet Préparer.
Future<void> _accueil(WidgetTester tester) async {
  await _lancer(tester);
  await tester.tap(_onglet('Préparer'));
  await tester.pumpAndSettle();
}

/// Touche le titre de la fenêtre (ses actions s'ouvrent dans un volet), puis l'action donnée.
Future<void> _actionTitre(WidgetTester tester, String action) async {
  await _toucher(tester, find.byKey(const ValueKey('titre-actions')).hitTestable().first);
  await _toucher(tester, find.text(action).last);
}

/// Vérifie que le titre de la fenêtre propose l'action donnée, puis referme le volet.
Future<void> _menuTitre(WidgetTester tester, String action) async {
  await _toucher(tester, find.byKey(const ValueKey('titre-actions')).hitTestable().first);
  expect(find.text(action), findsOneWidget);
  await _fermerVolet(tester);
}

/// Ferme le volet du bas ouvert (appui au-dessus de lui).
Future<void> _fermerVolet(WidgetTester tester) async {
  await tester.tapAt(const Offset(195, 20));
  await tester.pumpAndSettle();
}

/// Touche une liste (son volet s'ouvre), puis l'action donnée.
Future<void> _ouvrirListe(WidgetTester tester, String nom, String action) async {
  await _toucher(tester, find.text(nom).first);
  await _toucher(tester, find.text(action).last);
}

/// Nombre d'articles de la liste en préparation à l'écran.
int _nbEnPreparation(WidgetTester tester) =>
    Etat.instance.liste(tester.widget<EcranConstruction>(find.byType(EcranConstruction)).listeId)!.lignes.length;

Future<void> _toucher(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    // Élément pas encore construit : faire défiler la liste verticale jusqu'à lui
    await tester.scrollUntilVisible(f, 150,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == Axis.vertical).first);
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  // Une ligne de liste attend un éventuel second toucher (double toucher) avant d'ouvrir son volet.
  await tester.pump(const Duration(milliseconds: 310));
  await tester.pumpAndSettle();
}

Future<void> _voir(WidgetTester tester, Finder f) async {
  if (f.evaluate().isNotEmpty) return;
  await tester.scrollUntilVisible(f, 150,
      scrollable: find.byWidgetPredicate((w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == Axis.vertical).first);
}

Finder _onglet(String libelle) => find.descendant(of: find.byType(BarreOnglets), matching: find.text(libelle));

/// Onglet Gérer, puis la rubrique donnée.
Future<void> _rubrique(WidgetTester tester, String titre) async {
  // 22/11/2026 : Gérer n'est plus dans la barre (roue dentée de l'accueil).
  Nav.i.allerOnglet(Nav.gerer);
  await tester.pumpAndSettle();
  Nav.i.retourOnglet(Nav.gerer); // depuis une rubrique ouverte : retour au menu de Gérer
  await tester.pumpAndSettle();
  // Le menu a pu rester défilé vers le bas : on remonte en haut.
  await tester.drag(find.byWidgetPredicate((w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == Axis.vertical).first,
      const Offset(0, 2000));
  await tester.pumpAndSettle();
  await _toucher(tester, find.text(titre));
}

/// Historique, Archives, Corbeille : pages complètes (aussi déployées sur place en fin d'onglet Courses).
Future<void> _depuisCourses(WidgetTester tester, String titre) async {
  await _toucher(tester, _onglet('Courses'));
  Nav.i.retourOnglet(Nav.courses);
  await tester.pumpAndSettle();
  final page = switch (titre) {
    'Archives' => const EcranArchives(),
    'Corbeille' => const EcranCorbeille(),
    _ => const PageBase(entete: EnTeteFenetre(retour: true, titre: 'Historique'), corps: SousEcranHistorique()),
  };
  Nav.aller<void>(tester.element(find.byType(SousEcranCourses)), page);
  await tester.pumpAndSettle();
}

/// Cibles tactiles d'au moins 30 points : la hauteur des lignes de toutes les listes, voulue serrée.
Future<void> _ciblesTactiles(WidgetTester tester) =>
    expectLater(tester, meetsGuideline(const MinimumTapTargetGuideline(size: Size(30, 30), link: 'lignes de 30 points')));

void main() {
  setUpAll(() async {
    await _chargerPolice();
    // 22/11/2026 : l'onglet Recettes charge le catalogue des recettes dès le lancement ; lu ici d'abord (vrai
    // asynchrone), sinon la lecture en attente dans le temps simulé des tests bloque les suivantes.
    await recettesFournies();
  });
  setUp(_donnees);

  group('Règles', () {
    test('« Pas besoin » pendant les courses : ni oublié ni acheté, ni manquant ; résumé à part', () {
      final e = Etat.instance;
      final l = e.liste('l4')!;
      final a = l.lignes[0].produitId, b = l.lignes[1].produitId;
      e.marquerManquant(l, a, true);
      e.marquerPasBesoin(l, a, true);
      expect(e.estPasBesoin(l, a), isTrue);
      expect(e.manquant(l, a), isFalse, reason: 'pas besoin remplace manquant');
      e.cocher(l, b);
      e.marquerPasBesoin(l, b, true);
      expect(e.ligne(l, b)!.coche, isFalse, reason: 'pas besoin décoche');
      final r = texteResume(e, l);
      expect(r, contains('PAS BESOIN (2)'));
      expect(RegExp(r'OUBLIÉS[^\n]*\n(- [^\n]*\n)*').firstMatch(r)?.group(0) ?? '', isNot(contains(e.produit(a)!.nom)));
      e.marquerManquant(l, a, true);
      expect(e.estPasBesoin(l, a), isFalse, reason: 'manquant remplace pas besoin');
    });

    test('7. ordre du parcours ; changer de parcours change l\'ordre ; « Non placé » en dernier', () {
      final e = Etat.instance;
      final l = e.liste('l4')!;
      final habituel = e.etapes(l, 'pc1').map((x) => x.nom).toList();
      final gros = e.etapes(l, 'pc2').map((x) => x.nom).toList();
      expect(habituel.first, 'Fruits et légumes');
      expect(gros.first, 'Papier et entretien');
      expect(habituel.last, 'Non placé');
      expect(gros.last, 'Non placé');
    });

    test('alerte de quantité : lot 3 = 1 avec 2 articles', () {
      final e = Etat.instance;
      final l = e.liste('l1')!;
      expect(e.quantiteInsuffisante(e.ligne(l, 'p2')!), 3);
      e.quantite(l, 'p2', 3);
      expect(e.quantiteInsuffisante(e.ligne(l, 'p2')!), isNull);
    });

    test('mail : la liste est groupée comme dans la préparation ; option « tout le foyer » pour les adresses', () {
      final e = Etat.instance;
      final l = e.liste('l4')!;
      final texte = texteListe(e, l);
      expect(texte, startsWith('Emplettes · Magasin 1 · 9 articles'));
      expect(texte.indexOf('CRÈMERIE\n'), lessThan(texte.indexOf('CONSERVES ET PÂTES\n')), reason: 'par secteur, ordre du catalogue');
      expect(texte, contains('NON PLACÉ'));
      // 20/12/2026 (Aristide) : présentation par rayon et tri A→Z, comme dans l'application.
      e.presentationPreparation = 'rayon';
      expect(texteListe(e, l).indexOf('FRAIS\n'), lessThan(texteListe(e, l).indexOf('ÉPICERIE\n')));
      e.triPreparation = 'alpha';
      expect(texteListe(e, l).indexOf('DROGUERIE\n'), lessThan(texteListe(e, l).indexOf('FRAIS\n')));
      e
        ..presentationPreparation = 'secteur'
        ..triPreparation = 'rayon';
      final html = htmlListe(e, l);
      expect(html, contains('<b>Emplettes · Magasin 1 · 9 articles</b>'));
      expect(html, contains('<div>3 × Pâtes <span style="color:#c62828">promo'), reason: 'quantité devant, promo en rouge');
      expect(html, isNot(contains('background')), reason: 'sobre (02/11/2026)');
      final autre = e.membres.firstWhere((m) => m.id != e.moi.id);
      e.modifierEmail(autre, 'a@exemple.fr');
      e.modifierEmail(e.moi, 'moi@exemple.fr');
      expect(lienMail(e, l).path, '');
      e.options(envoiFoyer: true);
      expect(lienMail(e, l).path.split(','), unorderedEquals(['a@exemple.fr', 'moi@exemple.fr']), reason: 'l\'auteur garde la trace');
      expect(lienMail(e, l).toString(), isNot(contains('+')));
      final relu = jsonEncode(e.versJson());
      e.lire(jsonDecode(relu) as Map<String, dynamic>);
      expect(e.envoiFoyer, isTrue);
      expect(e.membre(autre.id)!.email, 'a@exemple.fr');
    });

    test('images : une image choisie pour un rayon ajouté est gardée', () {
      final e = Etat.instance;
      expect(cleRayon('Mon rayon perso'), isNull);
      e.choisirImage(cleChoixRayon('Mon rayon perso'), 'animaux');
      e.choisirImage(cleChoixSecteur('Mon rayon perso', 'Croquettes'), 'animaux--chats');
      final relu = jsonEncode(e.versJson());
      e.choisirImage(cleChoixRayon('Mon rayon perso'), null);
      expect(cleRayon('Mon rayon perso'), isNull);
      e.lire(jsonDecode(relu) as Map<String, dynamic>);
      expect(cleRayon('Mon rayon perso'), 'animaux');
      expect(cleSecteur('Mon rayon perso', 'Croquettes'), 'animaux--chats');
    });

    test('listes : nom par défaut, renommage, consigne, reprise d\'une course passée', () {
      final e = Etat.instance;
      final l = e.creerListe('mg1', [LigneListe(produitId: e.produits.first.id, quantite: 2, consigne: 'bio')]);
      expect(e.nomListe(l), startsWith('Magasin 1 du '));
      expect(e.nomListe(l), contains(' à '), reason: 'magasin, date et heure');
      expect(e.nomPris(e.nomListe(l)), isTrue, reason: 'deux listes ne peuvent pas porter le même nom');
      e.renommerListe(l, 'Barbecue');
      expect(e.nomListe(l), 'Barbecue');
      expect(e.nomPris('barbecue '), isTrue);
      expect(e.nomPris('Barbecue', sauf: l), isFalse);
      final relu = jsonEncode(e.versJson());
      e.lire(jsonDecode(relu) as Map<String, dynamic>);
      final l2 = e.liste(l.id)!;
      expect(l2.nom, 'Barbecue');
      expect(l2.lignes.first.consigne, 'bio');
      final reprise = e.lignesReprises(l2);
      expect(reprise.first.quantite, 2);
      expect(reprise.first.coche, isFalse);
      e.listePrete(l2);
      e.remettreEnPreparation(l2);
      expect(l2.statut, StatutListe.enConstruction);
    });

    test('courses interrompues remises en préparation : coches perdues', () {
      final e = Etat.instance;
      final l = e.liste('l4')!;
      expect(l.nbCoches, greaterThan(0));
      e.coursesEnPreparation(l);
      expect(l.statut, StatutListe.enConstruction);
      expect(l.nbCoches, 0);
    });

    test('variante : la marque et le packaging créent l\'article', () {
      final e = Etat.instance;
      final l = e.liste('l1')!;
      final g = l.lignes.first;
      final p = e.produit(g.produitId)!;
      final k = e.packagingCompose('1,5 l', 'lot de 6')!;
      final q = e.produitVariante(l, p, marqueNom: 'Président', packagingId: k.id);
      expect(q.nom, '${p.nom.split(' · ').first} Président · lot de 6 × 1,5 l');
      expect(l.lignes.any((x) => x.produitId == q.id), isTrue);
      expect(e.produit(p.id), isNotNull);
    });

    test('packaging : mesure et lot séparés, puis recomposés', () {
      final e = Etat.instance;
      expect(Etat.mesureEtLot('lot de 6 × 1,5 l'), ('1,5 l', 'lot de 6'));
      expect(Etat.mesureEtLot('lot de 4'), (null, 'lot de 4'));
      expect(Etat.mesureEtLot('500 g'), ('500 g', null));
      expect(e.packagingCompose('1,5 l', 'lot de 6')!.libelle, 'lot de 6 × 1,5 l');
      expect(e.packagingCompose(null, null), isNull);
    });

    test('foyer : membre ajouté sans invitation ; course sans ticket en instance puis classée', () {
      final e = Etat.instance;
      final n = e.membres.length;
      final m = e.ajouterMembre(' Paul ', 'paul@exemple.fr');
      expect(e.membres.length, n + 1);
      expect(m.nomAffiche, 'Paul');
      final sans = e.coursesEnInstance;
      expect(sans, isNotEmpty);
      e.classerSansTicket(sans.first);
      expect(e.coursesEnInstance.length, sans.length - 1);
    });

    test('parcours : la fusion garde l\'ordre du premier et insère les secteurs du second', () {
      final e = Etat.instance;
      final m = e.magasins.first;
      final secteurs = e.secteursDuMagasin(m.id).map((s) => s.id).toList();
      final a = Parcours('pa', m.id, e.moi.id, 'A', false, [secteurs[0], secteurs[2], secteurs[4]]);
      final b = Parcours('pb', m.id, e.moi.id, 'B', true, [secteurs[0], secteurs[1], secteurs[2], secteurs[3]]);
      e.parcours.addAll([a, b]);
      e.fusionnerParcours(a, b);
      final fusion = e.unParcours('pa')!;
      expect(fusion.etapes, [secteurs[0], secteurs[1], secteurs[2], secteurs[3], secteurs[4]]);
      expect(fusion.parDefaut, isTrue);
      expect(e.unParcours('pb'), isNull, reason: 'le second part dans la corbeille');
      // Au départ des courses, le parcours fusionné passe avant celui du membre.
      final autre = e.membres.firstWhere((x) => !x.moi, orElse: () => e.moi);
      e.parcours.add(Parcours('pc', m.id, autre.id, 'C', true, [secteurs[1]]));
      expect(e.parcoursPourCourses(m.id, autre.id)!.id, 'pa');
      e.parcoursFusionnes.clear();
      expect(e.parcoursPourCourses(m.id, autre.id)!.id, e.parcoursParDefaut(m.id, autre.id)!.id,
          reason: 'sans fusion : le parcours de la personne qui fait les courses');
    });

    test('magasins : pas de doublon de nom ; listes en cours effacées à la suppression', () {
      final e = Etat.instance;
      expect(e.magasinNomme(' magasin 1 '), isNotNull);
      final m1 = e.magasin('mg1')!;
      expect(e.suppressionImpossible(m1), isNull);
      e.supprimer(m1);
      expect(e.listes.where((l) => l.magasinId == 'mg1' && l.statut != StatutListe.terminee), isEmpty);
    });

    test('formats de vente : appliqués aux produits, corrigés et fusionnés pour tous leurs articles', () async {
      final e = Etat.instance;
      final p = e.produits.firstWhere((x) => x.packagingIds.isEmpty, orElse: () => e.produits.first..packagingIds.clear());
      await e.appliquerFormats(catalogue: {
        'rayons': [
          {
            'nom': 'R',
            'secteurs': [
              {
                'nom': 'S',
                'taille': 1,
                'produits': [
                  {'nom': p.nom, 'taille': 1, 'formats': ['lot de 4', '500 g']}
                ],
              }
            ],
          }
        ],
      });
      expect(p.packagingIds.map((id) => e.packaging(id)!.libelle), ['lot de 4', '500 g']);
      final lot = p.packagingIds.first;
      expect(e.typesPackaging, contains(lot));
      e.renommerPackaging(lot, 'lot de 6');
      expect(e.packaging(lot)!.libelle, 'lot de 6');
      final g500 = p.packagingIds.last;
      e.renommerPackaging(g500, 'lot de 6'); // libellé existant : fusion
      expect(p.packagingIds, [lot]);
      expect(e.formatsAppliques, isTrue);
      expect(codeCourtPackaging('lot de 6'), '×6');
      expect(codeCourtPackaging('500 g'), '500g');
      expect(codeCourtPackaging('au poids'), 'kg');
    });

    test('paramètres : couleurs des promotions et des packagings, délai des archives', () {
      final e = Etat.instance;
      expect(e.typesPackaging.map((id) => e.packaging(id)?.libelle), contains('Pack de 6'));
      e.choisirCouleur('promo:Remise', 0xFF1565C0);
      expect(e.couleurs['promo:Remise'], 0xFF1565C0);
      e.reglerDelaiArchives(12);
      e.lire(jsonDecode(jsonEncode(e.versJson())) as Map<String, dynamic>);
      expect(e.couleurs['promo:Remise'], 0xFF1565C0);
      expect(e.delaiArchives, 12);
    });

    test('parcours : déplacer un rayon déplace tous ses secteurs', () {
      final e = Etat.instance;
      final p = e.creerParcours('mg1', e.moi.id, 'Essai');
      final rayons = e.rayonsDuParcours(p);
      expect(rayons.length, greaterThan(1));
      e.deplacerRayonParcours(p, rayons.length - 1, 0);
      expect(e.secteur(p.etapes.first)!.rayonId, rayons.last.id);
      expect(e.rayonsDuParcours(p).first.id, rayons.last.id);
    });

    test('parcours lissé : un écart isolé ne change rien, une erreur du premier passage se corrige', () {
      // Premier passage erroné : c avant b. Un seul passage contraire ne suffit pas.
      expect(Etat.lisserParcours(['a', 'c', 'b', 'd'], [['a', 'c', 'b', 'd'], ['a', 'b', 'c', 'd']]), ['a', 'c', 'b', 'd']);
      // Deux passages b avant c contre un : b repasse devant c.
      expect(Etat.lisserParcours(['a', 'c', 'b', 'd'], [['a', 'c', 'b', 'd'], ['a', 'b', 'c', 'd'], ['a', 'b', 'c', 'd']]),
          ['a', 'b', 'c', 'd']);
      // Un oubli rattrapé (a revisité à la fin) une seule fois : l'ordre reste.
      expect(Etat.lisserParcours(['a', 'b', 'c'], [['a', 'b', 'c'], ['a', 'b', 'c'], ['b', 'c', 'a']]), ['a', 'b', 'c']);
      // Un secteur peut remonter de plusieurs places.
      expect(Etat.lisserParcours(['a', 'b', 'c', 'd'], [['d', 'a', 'b', 'c'], ['d', 'a', 'b', 'c']]), ['d', 'a', 'b', 'c']);
      // Un seul passage : rien ne bouge.
      expect(Etat.lisserParcours(['a', 'b'], [['b', 'a']]), ['a', 'b']);
    });

    test('mes achats habituels : articles achetés au moins N fois sur les M dernières courses', () {
      final e = Etat.instance;
      final mag = e.magasins.first.id;
      final courses = e.dernieresCourses(mag, nombre: e.prelisteSur);
      final nb = e.achatsRecents(mag);
      final pl = e.preliste(mag);
      if (courses.isEmpty) {
        expect(pl, isEmpty);
        return;
      }
      final seuil = e.prelistePresencesMin < courses.length ? e.prelistePresencesMin : courses.length;
      expect(pl.every((g) => nb[g.produitId]! >= seuil), isTrue);
      expect(nb.entries.where((x) => x.value >= seuil && e.produit(x.key) != null).length, pl.length);
      for (var i = 1; i < pl.length; i++) {
        expect(nb[pl[i - 1].produitId]! >= nb[pl[i].produitId]!, isTrue, reason: 'les plus fréquents d\'abord');
      }
    });

    test('parcours appris : ordre des articles cochés, puis secteurs nouveaux insérés à leur place', () {
      expect(Etat.insererSecteurs(['a', 'c', 'e'], ['a', 'b', 'c']), ['a', 'b', 'c', 'e']);
      expect(Etat.insererSecteurs(['a', 'c'], ['z', 'c']), ['a', 'z', 'c']);
      expect(Etat.insererSecteurs(['a'], ['x']), ['a', 'x']);

      final e = Etat.instance;
      final l = e.liste('l3')!;
      final membre = e.membres.last.id;
      e.parcours.removeWhere((p) => p.magasinId == l.magasinId && p.membreId == membre);
      e.demarrerCourses(l, membre, null);
      expect(e.apprend(l), isTrue, reason: 'sans parcours, on propose de l\'enregistrer');
      final lignes = [...l.lignes.where((g) => e.secteurDe(l.magasinId, g.produitId) != null)];
      for (final g in lignes.reversed) {
        g.cocheLe = DateTime(2026, 1, 1, 10, lignes.length - lignes.indexOf(g));
      }
      final attendu = e.secteursDansLOrdre(l);
      expect(attendu, isNotEmpty);
      e.terminerCourses(l);
      final appris = e.parcoursDe(l.magasinId, membre).single;
      expect(appris.etapes, attendu);
      expect(appris.parDefaut, isTrue);
      expect(e.parcoursAppris, contains(appris.id));
    });

    test('notifications : liste prête, départ, rectificative envoyée puis refusée, fin des courses', () {
      final e = Etat.instance;
      final avis = <(String, List<String>?)>[];
      e.avertir = (t, a) => avis.add((t, a?.toList()));
      addTearDown(() => e.avertir = null);
      final l4 = e.liste('l4')!;
      final r = e.creerRectificative(l4);
      e.ajouterLigne(r, 'p20');
      expect(e.validerRectificative(r), 'envoyee');
      expect(avis.single.$1, contains('vous envoie une liste rectificative (1 article)'));
      expect(avis.single.$2, [l4.membreId]);
      e.refuserRectificative(e.rectificativeEnAttente(l4)!);
      expect(avis.last.$1, contains('a refusé votre liste rectificative'));
      expect(avis.last.$2, [e.moi.id]);
      expect(avis.length, 2, reason: 'la rectificative refusée n\'est pas annoncée comme liste prête');
      final l = e.creerListe(l4.magasinId, []);
      e.ajouterLigne(l, 'p1');
      e.ajouterLigne(l, 'p2');
      e.listePrete(l);
      expect(avis.last.$1, contains('prête (2 articles)'));
      expect(avis.last.$2, isNull, reason: 'tout le foyer');
      e.demarrerCourses(l, e.moi.id, null);
      expect(avis.last.$1, contains('part faire les courses chez'));
      e.terminerCourses(l);
      expect(avis.last.$1, contains('a terminé les courses chez'));
      expect(avis.length, 5);
    });

    test('liste rectificative : une par liste, fusionnée, envoyée, refusée puis « À faire » marquée', () {
      final e = Etat.instance;
      Liste l(String id) => e.liste(id)!;
      expect(e.ciblesRectificative().map((x) => x.id), ['l4']);
      final r1 = e.creerRectificative(l('l4'));
      expect(e.estSimple(r1), isFalse, reason: 'recherche et secteurs');
      expect(e.rectificativeOuvertePour(l('l4'))?.listeId, r1.id, reason: 'une seule à la fois : elle sera reprise');
      e.ajouterLigne(r1, 'p20');
      e.ajouterLigne(r1, 'p1');
      expect(e.validerRectificative(r1), 'envoyee');
      expect(e.rectificativeEnAttente(l('l4'))?.listeId, r1.id);
      expect(e.mentionRectificative(r1), ' · rectificative envoyée');
      final avant = jsonEncode(e.versJson());
      e.lire(jsonDecode(avant) as Map<String, dynamic>);
      expect(jsonEncode(e.versJson()), avant);

      // Refusée : « À faire », marquée, jusqu'à sa remise en préparation
      e.refuserRectificative(e.rectificativeEnAttente(l('l4'))!);
      expect(l(r1.id).statut, StatutListe.prete);
      expect(e.mentionRectificative(l(r1.id)), ' · rectificative');
      e.remettreEnPreparation(l(r1.id));
      expect(e.mentionRectificative(l(r1.id)), '');

      // Liste « À faire » : fusion immédiate
      final r2 = e.creerRectificative(l('l3'));
      e.ajouterLigne(r2, 'p21');
      expect(e.validerRectificative(r2), 'fusionnee');
      expect(e.liste(r2.id), isNull);
      expect(e.ligne(l('l3'), 'p21'), isNotNull);

      // Courses en cours : acceptée, puis oubliée à la fin des courses
      final r3 = e.creerRectificative(l('l4'));
      e.ajouterLigne(r3, 'p18');
      e.ajouterLigne(r3, 'p7');
      e.validerRectificative(r3);
      final nb = l('l4').lignes.length;
      e.accepterRectificative(e.rectificativeEnAttente(l('l4'))!, fusion: true);
      expect(l('l4').lignes.length, nb + 2);
      expect(e.rectificativesAcceptees(l('l4')).single.produits, ['p18', 'p7']);

      // En attente à la fin des courses : « À faire »
      final r4 = e.creerRectificative(l('l3'));
      e.ajouterLigne(r4, 'p5');
      e.terminerCourses(l('l4'));
      expect(e.rectificativesAcceptees(l('l4')), isEmpty);
      expect(e.rectificatives.values.where((r) => r.cibleId == 'l4'), isEmpty);
      expect(e.rectificativeDe(r4)?.enRedaction, isTrue);
    });

    test('marques distributeur : enseigne reconnue dans le nom du magasin, marques selon le secteur', () {
      final e = Etat.instance;
      e.lireMarquesDistributeur(jsonDecode(File('assets/marques_distributeur.json').readAsStringSync()) as Map<String, dynamic>);
      final m = e.magasins.first;
      final s = e.secteurCatalogue(e.produits.first.id)!;
      e.renommerMagasin(m, 'Super U Nantes');
      expect(e.enseigneDe(m), 'Système U');
      expect(e.marquesDistributeurPour(m, s), containsAll(['U Bio', 'U Saveurs']), reason: 'marques valables partout');
      expect(e.marquesDistributeurPour(m, s), isNot(contains('U Tout Petits')), reason: 'rayon Bébé seulement');
      e.definirEnseigne(m, 'Leclerc');
      expect(e.marquesDistributeurPour(m, s), contains('Eco+'));
      e.definirEnseigne(m, '-');
      expect(e.enseigneDe(m), isNull, reason: '« Aucune » choisie');
      expect(e.marquesProposees(null, e.produits.first, magasinId: m.id), isNot(contains('Eco+')));
    });

    test('magasins ajoutés une fois pour les enseignes de marques distributeur qui n\'en ont pas', () async {
      final e = Etat.instance;
      e.lireMarquesDistributeur(jsonDecode(File('assets/marques_distributeur.json').readAsStringSync()) as Map<String, dynamic>);
      final avant = e.magasins.length;
      await e.ajouterMagasinsEnseignes();
      final enseignes = {for (final m in e.magasins) e.enseigneDe(m)};
      expect(enseignes, containsAll(e.enseignesMdd));
      final n = e.magasins.length;
      expect(n, greaterThan(avant));
      e.magasins.last.enseigne = '-';
      await e.ajouterMagasinsEnseignes();
      expect(e.magasins.length, n, reason: 'une seule fois');
    });

    test('enregistrement : les données relues sont identiques', () {
      final e = Etat.instance;
      final avant = jsonEncode(e.versJson());
      e.lire(jsonDecode(avant) as Map<String, dynamic>);
      expect(jsonEncode(e.versJson()), avant);
    });
  });

  group('Écrans', () {
    testWidgets('10. accueil : comment ça marche, et ce qui est en cours à reprendre', (tester) async {
      await _lancer(tester);
      expect(find.byKey(const ValueKey('bonjour')), findsOneWidget);
      expect(find.text('Je prépare\nma liste'), findsOneWidget, reason: 'les étapes de « comment ça marche »');
      expect(find.text('En préparation'), findsOneWidget);
      expect(find.text('À faire'), findsOneWidget, reason: 'les listes prêtes');
      await _ciblesTactiles(tester);
      expect(find.text('Nouvelle liste'), findsNothing);
      // Toucher une liste ouvre son volet : détail et actions
      await _toucher(tester, find.text(Etat.instance.nomListe(Etat.instance.liste('l3')!)).first);
      expect(find.text('Faire les courses'), findsOneWidget);
      await _fermerVolet(tester);
      expect(find.text('Faire les courses'), findsNothing);
    });

    testWidgets('en-tête : glisser change d\'onglet ; synchronisation et aide dans un volet du bas', (tester) async {
      aideDynamiqueActive = false; // ce test vérifie l'aide en texte
      addTearDown(() => aideDynamiqueActive = true);
      await _lancer(tester);
      expect(find.textContaining('Version '), findsOneWidget, reason: 'numéro de version en haut de l\'accueil');
      expect(find.byType(EnTeteFenetre), findsNothing, reason: 'pas de bandeau de titre sur l\'accueil');
      await tester.fling(find.byKey(const ValueKey('bonjour')), const Offset(-200, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(EnTeteFenetre), matching: find.text('Recettes')), findsOneWidget,
          reason: 'glisser à gauche : onglet Recettes');
      await tester.fling(find.byType(EnTeteFenetre).first, const Offset(-200, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Nouvelle liste'), findsOneWidget, reason: 'puis onglet Préparer');
      await tester.fling(find.byType(EnTeteFenetre), const Offset(-200, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Courses').first, findsOneWidget);
      await tester.fling(find.byType(EnTeteFenetre), const Offset(200, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Nouvelle liste'), findsOneWidget, reason: 'glisser à droite : retour à Préparer');
      // Sur une zone libre de la fenêtre, le même geste change aussi d'onglet
      await tester.fling(find.text('Nouvelle liste'), const Offset(-200, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Nouvelle liste'), findsNothing, reason: 'glisser sur la liste : onglet Courses');
      await tester.fling(find.byType(EnTeteFenetre), const Offset(200, 0), 1000);
      await tester.pumpAndSettle();
      await _toucher(tester, find.byTooltip('Synchronisation : foyer non partagé'));
      expect(find.text('Foyer non partagé'), findsOneWidget, reason: 'l\'icône ouvre l\'état du partage');
      await _fermerVolet(tester);
      await _toucher(tester, find.byTooltip('Aide').first);
      expect(find.text('Aide · Préparer'), findsOneWidget);
      expect(find.text('Construire les listes avant les courses'), findsOneWidget, reason: 'titre = fonction de l\'écran');
      // 24/11/2026 : titre = fonction de l'écran ; les gestes communs derrière l'icône en haut à droite.
      expect(find.text('Changer d\'onglet', findRichText: true), findsNothing);
      await _toucher(tester, find.byKey(const ValueKey('aide-gestes')));
      expect(find.textContaining('Changer d\'onglet', findRichText: true), findsOneWidget);
      await _fermerVolet(tester);
      expect(find.text('Aide · Préparer'), findsNothing);
    });

    testWidgets('la barre des onglets s\'efface en descendant une liste et revient en remontant', (tester) async {
      BarreOnglets.masquageAuDefilement = true;
      addTearDown(() => BarreOnglets.masquageAuDefilement = false);
      await _lancer(tester);
      await tester.tap(_onglet('Recettes'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tout déplier').hitTestable().first); // une longue liste
      await tester.pumpAndSettle();
      final liste = find.byWidgetPredicate((w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == Axis.vertical).hitTestable().first;
      await tester.drag(liste, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(BarreOnglets.visible.value, isFalse);
      await tester.drag(liste, const Offset(0, 100));
      await tester.pumpAndSettle();
      expect(BarreOnglets.visible.value, isTrue);
    });

    testWidgets('1 et 2. les 3 onglets, les rubriques de Gérer et leurs sous-onglets mémorisés', (tester) async {
      await _accueil(tester);
      await _ciblesTactiles(tester);
      await _toucher(tester, _onglet('Courses'));
      expect(find.text('À faire'), findsOneWidget);
      await _ciblesTactiles(tester);
      await _rubrique(tester, 'Magasins');
      await _menuTitre(tester, '+ Nouveau magasin');
      await _ciblesTactiles(tester);
      await _rubrique(tester, 'Catalogue des produits');
      await _menuTitre(tester, 'Produits ajoutés (0)');
      expect(find.text('Frais'), findsOneWidget);
      await _ciblesTactiles(tester);
      await _rubrique(tester, 'Catalogue des marques');
      await _ciblesTactiles(tester);
      await _depuisCourses(tester, 'Historique');
      expect(find.text('Par magasin'), findsOneWidget);
      await _voir(tester, find.text('Tickets non rattachés'));
      expect(find.text('Tickets non rattachés'), findsOneWidget);
      await _ciblesTactiles(tester);
      await _rubrique(tester, 'Foyer');
      expect(find.text('Seul sur cet appareil'), findsOneWidget);
      await _ciblesTactiles(tester);
      await _rubrique(tester, 'Types de promotion');
      await _ciblesTactiles(tester);
      Etat.instance.completerLots(); // fait à l'ouverture du foyer : lots de 2 à 10
      await _rubrique(tester, 'Types de packaging');
      expect(find.text('Lot de 7'), findsOneWidget);
      expect(find.text('Pack de 6'), findsOneWidget, reason: 'les lots existants sont gardés');
      await _ciblesTactiles(tester);
      await _rubrique(tester, 'Types de mesure');
      await _ciblesTactiles(tester);
      await _depuisCourses(tester, 'Archives');
      await _ciblesTactiles(tester);
      // Les parcours d'un magasin sont dans sa fiche (Gérer › Courses › Magasins).
      final mien = Etat.instance.parcoursDuMembre(Etat.instance.moi.id).first;
      await _rubrique(tester, 'Magasins');
      await _toucher(tester, find.text(Etat.instance.magasin(mien.magasinId)!.nom));
      expect(find.text('+ Nouveau parcours'), findsNothing, reason: 'les parcours s\'apprennent pendant les courses');
      expect(find.byType(GroupeRetractable), findsWidgets);
      await _toucher(tester, find.text(Etat.instance.nomParcours(mien)).first);
      expect(find.textContaining('Glissez un rayon entier'), findsOneWidget);
      await _ciblesTactiles(tester);
      // Arborescence : les secteurs n'apparaissent qu'en ouvrant le rayon
      final premier = Etat.instance.secteur(mien.etapes.first)!;
      expect(find.text(premier.nom), findsNothing);
      await _toucher(tester, find.textContaining(Etat.instance.rayon(premier.rayonId)!.nom, findRichText: true).first);
      expect(find.text(premier.nom), findsOneWidget);
      await _ciblesTactiles(tester);
      await _depuisCourses(tester, 'Corbeille');
      expect(find.text('Corbeille'), findsWidgets);
    });

    testWidgets('3. la flèche de retour remonte d\'un niveau', (tester) async {
      await _accueil(tester);
      await _rubrique(tester, 'Catalogue des produits');
      if (find.text('Crèmerie').evaluate().isEmpty) await _toucher(tester, find.text('Frais'));
      // Toucher un secteur le déplie sur place : ses produits apparaissent sous lui.
      await _toucher(tester, find.text('Crèmerie').last);
      // Toucher un produit : ses actions dans un volet, plus de page (02/11/2026).
      await _toucher(tester, find.text('Lait demi-écrémé'));
      expect(find.text('Ajouter une marque au produit'), findsOneWidget, reason: 'actions du produit');
      await _ciblesTactiles(tester);
      await _fermerVolet(tester);
      expect(find.text('Ajouter une marque au produit'), findsNothing);
      expect(find.text('Crèmerie', skipOffstage: false), findsWidgets, reason: 'secteur toujours déplié');

      await _rubrique(tester, 'Types de promotion');
      expect(find.text('Remise immédiate'), findsOneWidget);
      await _ciblesTactiles(tester);
      await _toucher(tester, find.byTooltip('Retour'));
      expect(find.text('Remise immédiate'), findsNothing);
    });

    testWidgets('4, 5, 6 et 8. préparation condensée : secteurs, quantités, volet de l\'article, retrait', (tester) async {
      final etat = Etat.instance;
      final l = etat.liste('l1')!;
      await _accueil(tester);
      await _ouvrirListe(tester, etat.nomListe(l), 'Continuer la préparation');
      expect(find.text(etat.nomListe(l)), findsOneWidget);
      // 4 : une seule liste, sous de minces bandeaux de secteur ; ni rayons, ni catalogue, ni modes
      expect(find.text('Crèmerie'), findsOneWidget);
      expect(find.text('Frais'), findsNothing, reason: 'pas de rayons');
      expect(find.byKey(const ValueKey('mode-preparation')), findsNothing);
      expect(find.text('Aperçu'), findsNothing);
      expect(find.byType(LigneArticle), findsNWidgets(l.lignes.length));
      await _ciblesTactiles(tester);

      // 5 : − N + sur la ligne ; à 0 l'article est retiré, « Annuler » le remet
      final lait = etat.produits.firstWhere((p) => p.nom == 'Lait demi-écrémé');
      final q = etat.ligne(l, lait.id)!.quantite;
      await _toucher(tester, find.byKey(ValueKey('plus-${lait.id}')));
      expect(etat.ligne(l, lait.id)!.quantite, q + 1);
      expect(find.text('×${q + 1}'), findsNothing, reason: 'le nombre seul, sans x');
      for (var i = 0; i <= q; i++) {
        await _toucher(tester, find.byKey(ValueKey('moins-${lait.id}')));
      }
      expect(etat.ligne(l, lait.id), isNull, reason: 'à 0, l\'article quitte la liste');
      await _toucher(tester, find.text('Annuler'));
      expect(etat.ligne(l, lait.id), isNotNull);
      await tester.pump(const Duration(seconds: 6));

      // 6 : toucher la ligne ouvre le volet de l'article : packaging, consigne et promotion ensemble
      // (sur le nom : la promotion de la ligne a sa propre zone)
      await _toucher(tester, find.descendant(of: find.byKey(ValueKey('condense-${lait.id}')), matching: find.byType(RichText)).first);
      expect(find.byType(FeuillePromotion), findsOneWidget);
      expect(find.text('Packaging'), findsOneWidget);
      expect(find.text('Promotion visée'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('consigne')), 'bien frais');
      await _toucher(tester, find.text('Valider'));
      expect(etat.ligne(l, lait.id)!.consigne, 'bien frais');
      expect(find.textContaining('« bien frais »', findRichText: true), findsOneWidget, reason: 'la consigne suit le nom');

      // La marque : liste déroulante des marques du secteur ; la ligne porte Lactel
      etat.lireMarquesType({
        'secteurs': {etat.cleSecteur(etat.secteurCatalogue(lait.id)!): ['Lactel', 'Candia']}
      });
      await _toucher(tester, find.descendant(of: find.byKey(ValueKey('condense-${lait.id}')), matching: find.byType(RichText)).first);
      expect(find.text('Marque'), findsOneWidget);
      await _toucher(tester, find.byKey(const ValueKey('choix-marque')));
      await _toucher(tester, find.text('Lactel').last);
      await _toucher(tester, find.text('Valider'));
      // 08/11/2026 : la marque est une déclinaison : la ligne reste « Lait demi-écrémé », avec Lactel.
      expect(etat.produits.where((p) => p.nom == 'Lait demi-écrémé Lactel'), isEmpty, reason: 'pas de produit de marque');
      final lactel = lait;
      expect(etat.marque(etat.ligne(l, lait.id)?.marqueId)?.nom, 'Lactel');
      expect(find.textContaining('Lait demi-écrémé · Lactel', findRichText: true), findsWidgets, reason: 'la marque se voit sur la ligne');
      expect(etat.declinaisons(lait), contains('Lactel'), reason: 'Lactel est rattachée au produit');
      expect(etat.ligne(l, lactel.id)?.consigne, 'bien frais', reason: 'la ligne garde sa consigne');
      etat.marquesType = {};

      // 8 : appui long : retiré (produit d'origine : directement ; un produit ajouté passe par son menu)
      await tester.longPress(find.descendant(of: find.byKey(ValueKey('condense-${lactel.id}')), matching: find.byType(RichText)).first);
      await tester.pumpAndSettle();
      if (find.text('Retirer de la liste').evaluate().isNotEmpty) await _toucher(tester, find.text('Retirer de la liste'));
      expect(etat.ligne(l, lactel.id), isNull);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('2. nouvelle liste : types, recherche, liste prête, liste type', (tester) async {
      await _accueil(tester);
      await _toucher(tester, find.text('Nouvelle liste'));
      expect(find.text('Liste calculée'), findsOneWidget);
      await _ciblesTactiles(tester);
      await _toucher(tester, find.text('Depuis une course passée'));
      expect(find.text('Dernières courses dans ce magasin'), findsOneWidget, reason: 'dans un volet du bas');
      await _fermerVolet(tester);
      await _toucher(tester, find.text('Depuis une liste type'));
      await _toucher(tester, find.text('Liste vide'));
      expect(_nbEnPreparation(tester), 0);
      // La recherche ajoute l'article et va dessus
      await tester.enterText(find.byKey(const ValueKey('champ-recherche')), 'ja');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('option-recherche-0')), findsNothing, reason: 'moins de trois lettres');
      await tester.enterText(find.byKey(const ValueKey('champ-recherche')), 'jamb');
      await tester.pumpAndSettle();
      // Le produit générique d'abord, puis ses déclinaisons de marque (08/11/2026), dans le même secteur.
      expect(find.text('Frais › Charcuterie'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('option-recherche-0')));
      await tester.pump(const Duration(milliseconds: 400)); // délai du double toucher
      await tester.pumpAndSettle();
      expect(_nbEnPreparation(tester), 1);
      expect(find.text('Charcuterie'), findsOneWidget);
      expect(find.text('Jambon'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await _toucher(tester, find.text('Liste prête'));
      await tester.enterText(find.byKey(const ValueKey('commentaire-liste')), 'Pharmacie aussi');
      expect(find.text('Fin de la liste'), findsOneWidget, reason: 'volet de fin de liste');
      await _ciblesTactiles(tester);
      await _toucher(tester, find.text('Enregistrer comme liste type'));
      await tester.enterText(find.byKey(const ValueKey('nom-liste-type')), 'Petit-déjeuner');
      await _toucher(tester, find.text('Valider'));
      expect(find.text('À faire'), findsOneWidget);
      expect(Etat.instance.listesTypes.map((t) => t.nom), contains('Petit-déjeuner'));
      expect(Etat.instance.commentaires.values, contains('Pharmacie aussi'));

      // La liste type est proposée pour une nouvelle liste, avec ses articles (après disparition du message)
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await _toucher(tester, _onglet('Préparer'));
      await _toucher(tester, find.text('Nouvelle liste'));
      await _toucher(tester, find.text('Depuis une liste type'));
      await _toucher(tester, find.text('Petit-déjeuner'));
      expect(_nbEnPreparation(tester), 1);
    });

    testWidgets('ticket PDF reçu d\'une autre application : choix de la course, puis montant', (tester) async {
      final dossier = Directory.systemTemp.createTempSync('tickets');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dossier.path);
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null));
      final pdf = File('${dossier.path}/recu.pdf')..writeAsStringSync('%PDF-1.4 essai');
      await _lancer(tester);
      TicketRecu.demarrer();
      await tester.pumpAndSettle();
      final etat = Etat.instance;
      final sansTicket = etat.historique.where((c) => etat.ticketDe(c.id) == null).length;
      await tester.runAsync(() => tester.binding.defaultBinaryMessenger.handlePlatformMessage('fr.listecourses/ticket',
          const StandardMethodCodec().encodeMethodCall(MethodCall('ticket', '')), (_) {}));
      // chemin réel transmis ensuite (le premier appel, vide, ne doit rien casser)
      await tester.runAsync(() => tester.binding.defaultBinaryMessenger.handlePlatformMessage('fr.listecourses/ticket',
          StandardMethodCodec().encodeMethodCall(MethodCall('ticket', pdf.path)), (_) {}));
      await tester.pumpAndSettle();
      expect(find.text('Ticket de caisse reçu · à quelle course le joindre ?'), findsOneWidget);
      expect(find.text('Le garder sans course, à rattacher plus tard'), findsOneWidget);
      await tester.tap(find.textContaining(RegExp(r'^\d\d/\d\d · ')).first);
      await tester.pumpAndSettle();
      for (var i = 0; i < 20 && find.byKey(const ValueKey('ticket-montant')).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pumpAndSettle();
      }
      expect(find.text('Ticket de caisse'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('ticket-libelle')), 'Leclerc samedi');
      await tester.enterText(find.byKey(const ValueKey('ticket-montant')), '12,50');
      await _toucher(tester, find.text('Valider'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(etat.historique.where((c) => etat.ticketDe(c.id) == null).length, sansTicket - 1);
      final t = etat.tickets.last;
      expect(t.montant, 12.5);
      expect(etat.libelleTicket(t), 'Leclerc samedi');
      expect(File('${dossier.path}/tickets/${t.id}.pdf').existsSync(), isTrue);
    });

    testWidgets('liste simple : saisie sans secteurs, rangement à « Liste prête »', (tester) async {
      await _accueil(tester);
      await _toucher(tester, find.text('Nouvelle liste'));
      await _toucher(tester, find.text('Nouvelle liste simple'));
      final etat = Etat.instance;
      final l = etat.listes.firstWhere((x) => etat.estSimple(x));
      for (final t in ['jamb', 'cafe mou', 'pq maison']) {
        await tester.enterText(find.byKey(const ValueKey('champ-recherche')), t);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('option-recherche-0')));
        await tester.pump(const Duration(milliseconds: 400)); // délai du double toucher
        await tester.pumpAndSettle();
        // Article absent du catalogue : une seule fenêtre, rayon « Ne pas ranger » par défaut.
        if (find.text('Ajouter').evaluate().isNotEmpty) await _toucher(tester, find.text('Ajouter'));
      }
      expect([for (final g in l.lignes) etat.produit(g.produitId)!.nom], ['Jambon', 'Café moulu', 'pq maison'],
          reason: 'ajoutés en fin de liste, dans l\'ordre');
      expect(find.text('Charcuterie'), findsNothing, reason: 'ni rayons ni secteurs');
      await tester.pump(const Duration(seconds: 4));
      await _toucher(tester, find.text('Liste prête'));
      await _toucher(tester, find.text('Valider'));
      expect(etat.estRangee(l), isTrue, reason: 'rangée par rayons et secteurs pour les courses');
      expect(etat.estSimple(l), isTrue, reason: 'elle reste une liste simple en préparation');
      // Reprise en préparation : toujours le mode simple, sans rayons
      Nav.travail(EcranConstruction(listeId: l.id));
      await tester.pumpAndSettle();
      expect(find.text('Ajouter un article'), findsOneWidget);
      expect(find.text('Charcuterie'), findsNothing);
    });

    testWidgets('préparation : l\'article trouvé s\'ajoute, P des promotions, toucher détaille l\'article', (tester) async {
      final etat = Etat.instance;
      final l = etat.liste('l1')!;
      await _accueil(tester);
      await _ouvrirListe(tester, etat.nomListe(l), 'Continuer la préparation');
      final huile = etat.produits.firstWhere((p) => p.nom == 'Huile d\'olive');
      expect(etat.ligne(l, huile.id), isNull);
      await tester.enterText(find.byKey(const ValueKey('champ-recherche')), 'huile oli');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('option-recherche-0')));
      await tester.pump(const Duration(milliseconds: 400)); // délai du double toucher
      await tester.pumpAndSettle();
      expect(etat.ligne(l, huile.id), isNotNull, reason: 'ajouté à la liste');
      expect(find.byKey(const ValueKey('option-recherche-0')), findsNothing, reason: 'liste des trouvés fermée');
      expect(tester.widget<TextField>(find.byKey(const ValueKey('champ-recherche'))).controller!.text, isEmpty);
      if (l.lignes.any((g) => g.promotion != null)) expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('promo-')), findsWidgets, reason: 'promotion en texte, avant la mesure');
      // Article déjà dans la liste : on va dessus, sans rien ajouter.
      final n = l.lignes.length;
      await tester.enterText(find.byKey(const ValueKey('champ-recherche')), 'huile oli');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('option-recherche-0')));
      await tester.pump(const Duration(milliseconds: 400)); // délai du double toucher
      await tester.pumpAndSettle();
      expect(l.lignes.length, n);
      await tester.pump(const Duration(seconds: 4));
      await _ciblesTactiles(tester);
    });

    testWidgets('préparation : bouton Recette, ingrédients d\'une recette collée à cocher, placard décoché', (tester) async {
      final etat = Etat.instance;
      final l = etat.liste('l1')!;
      EcranConstruction.recettes = true;
      addTearDown(() => EcranConstruction.recettes = false);
      await _accueil(tester);
      await _ouvrirListe(tester, etat.nomListe(l), 'Continuer la préparation');
      final avant = l.lignes.length;
      await _toucher(tester, find.byKey(const ValueKey('bouton-recette')));
      await _toucher(tester, find.text('Texte de la recette').last);
      await tester.enterText(find.byKey(const ValueKey('texte-recette')), 'Gâteau test\nIngrédients\n4 œufs\n1 pincée de sel\nPréparation\nMélanger.');
      await _toucher(tester, find.text('Lire les ingrédients'));
      expect(find.text('Gâteau test'), findsWidgets);
      final oeufs = etat.produitsVisibles.firstWhere((p) => normaliser(p.nom) == 'oeufs' || normaliser(p.nom).startsWith('oeuf'));
      final dejaOeufs = etat.ligne(l, oeufs.id) != null;
      await _toucher(tester, find.text('Ajouter à la liste'));
      if (!dejaOeufs) {
        expect(etat.ligne(l, oeufs.id), isNotNull, reason: 'œufs cochés au départ');
        expect(etat.ligne(l, oeufs.id)!.consigne, contains('pour : Gâteau test'));
      }
      expect(l.lignes.where((g) => normaliser(etat.produit(g.produitId)!.nom) == 'sel').isEmpty, isTrue,
          reason: 'le sel (placard) est décoché');
      expect(l.lignes.length, avant + (dejaOeufs ? 0 : 1));
    });

    testWidgets('préparation : Mes recettes, l\'illustration de la recette en haut des ingrédients', (tester) async {
      final etat = Etat.instance;
      final l = etat.liste('l1')!;
      EcranConstruction.recettes = true;
      addTearDown(() => EcranConstruction.recettes = false);
      await _accueil(tester);
      await _ouvrirListe(tester, etat.nomListe(l), 'Continuer la préparation');
      await _toucher(tester, find.byKey(const ValueKey('bouton-recette')));
      await tester.runAsync(recettesFournies);
      await _toucher(tester, find.text('Mes recettes').last);
      await tester.enterText(find.byKey(const ValueKey('filtre-recettes')), 'accras');
      await tester.pumpAndSettle();
      await _toucher(tester, find.byKey(const ValueKey('recette-Accras de morue')));
      expect(find.byKey(const ValueKey('illustration-recette')), findsOneWidget);
      final image = tester.widget<Image>(find.byKey(const ValueKey('illustration-recette')));
      expect((image.image as AssetImage).assetName, 'assets/recettes/illustrations/accras-de-morue.webp');
      final h = tester.getSize(find.byKey(const ValueKey('illustration-recette'))).height;
      expect(h, lessThanOrEqualTo(tester.view.physicalSize.height / tester.view.devicePixelRatio / 3 + 0.5));
      // 20/11/2026 : en-tête (pour, temps, difficulté), puis onglets « Ingrédients » / « Recette ».
      final accras = (await tester.runAsync(recettesFournies))!.firstWhere((x) => x.titre == 'Accras de morue');
      expect(accras.etapes, isNotEmpty);
      // 21/11/2026 : les caractéristiques dans un volet replié.
      expect(find.byKey(const ValueKey('ligne-recette')), findsNothing);
      await _toucher(tester, find.byKey(const ValueKey('volet-caracteristiques')));
      expect(find.byKey(const ValueKey('ligne-recette')), findsOneWidget);
      expect(find.text(accras.etapes.first), findsNothing);
      expect(find.byKey(const ValueKey('ingredient-0')), findsOneWidget);
      await _toucher(tester, find.byKey(const ValueKey('onglet-recette')));
      expect(find.text(accras.etapes.first), findsOneWidget);
      expect(find.byKey(const ValueKey('ingredient-0')), findsNothing);
      await _toucher(tester, find.byKey(const ValueKey('onglet-ingredients')));
      expect(find.byKey(const ValueKey('ingredient-0')), findsOneWidget);
      // Annuler les ingrédients ramène à « Mes recettes », filtre gardé.
      await _toucher(tester, find.text('Annuler').last);
      expect(find.byKey(const ValueKey('filtre-recettes')), findsOneWidget);
      expect(find.byKey(const ValueKey('recette-Accras de morue')), findsOneWidget);
    });

    testWidgets('préparation par rayon (20/12/2026) : un bandeau par rayon, bouton de l\'en-tête ; manquants des dernières courses', (tester) async {
      final etat = Etat.instance;
      final l = etat.liste('l1')!;
      etat.presentationPreparation = 'rayon';
      // Dernières courses terminées dans le même magasin, avec un article manquant absent de la liste.
      final dans = {for (final g in l.lignes) g.produitId};
      final absent = etat.produitsVisibles.firstWhere((p) => !dans.contains(p.id) && etat.secteurDe(l.magasinId, p.id) != null);
      final deja = l.lignes.first.produitId;
      final autres = etat.produitsVisibles.where((p) => !dans.contains(p.id) && p.id != absent.id).toList();
      final inutile = autres[0], achete = autres[1];
      final passee = Liste(
          id: 'passee',
          magasinId: l.magasinId,
          statut: StatutListe.terminee,
          dateCreation: DateTime(2026, 12, 15),
          lignes: [
            LigneListe(produitId: absent.id, quantite: 3),
            LigneListe(produitId: deja),
            LigneListe(produitId: inutile.id),
            LigneListe(produitId: achete.id, cocheLe: DateTime(2026, 12, 15)),
          ]);
      etat.listes.add(passee);
      etat.manquants['passee'] = {absent.id};
      etat.pasBesoin['passee'] = {inutile.id};
      await _accueil(tester);
      await _ouvrirListe(tester, etat.nomListe(l), 'Continuer la préparation');
      final rayons = {for (final g in l.lignes) if (etat.secteurDe(l.magasinId, g.produitId) case final s?) etat.rayon(s.rayonId)!.nom};
      for (final r in rayons) {
        expect(find.widgetWithText(TitreGroupe, r), findsWidgets, reason: 'bandeau du rayon $r');
      }
      final unSecteur = etat.secteurDe(l.magasinId, l.lignes.first.produitId)!;
      expect(find.widgetWithText(TitreGroupe, unSecteur.nom), findsNothing, reason: 'pas de bandeau de secteur');
      // Oubliés et manquants (pas les « pas besoin » ni les achetés), cochés s'ils sont déjà dans la liste.
      // 21/12/2026 : aucun panneau ouvert par défaut ; le bouton des oubliés l'ouvre.
      expect(find.byKey(const ValueKey('panneau-oublies')), findsNothing);
      expect(find.byKey(const ValueKey('pastille-oublies')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bouton-oublies')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('manquants-dernieres-courses')), findsOneWidget);
      expect(find.byKey(ValueKey('manquant-case-${absent.id}-vide')), findsOneWidget);
      expect(find.byKey(ValueKey('manquant-case-$deja-cochee')), findsOneWidget, reason: 'oublié déjà dans la liste');
      expect(find.byKey(ValueKey('manquant-${inutile.id}')), findsNothing, reason: 'pas besoin');
      expect(find.byKey(ValueKey('manquant-${achete.id}')), findsNothing, reason: 'acheté');
      await tester.tap(find.byKey(ValueKey('manquant-${absent.id}')));
      await tester.pumpAndSettle();
      expect(etat.ligne(l, absent.id)?.quantite, 3, reason: 'repris avec sa quantité');
      expect(find.byKey(ValueKey('manquant-case-${absent.id}-cochee')), findsOneWidget);
      // Le panneau reste ouvert, refermé par son bouton.
      expect(find.byKey(const ValueKey('pastille-oublies')), findsNothing, reason: 'plus rien à reprendre');
      expect(find.byKey(const ValueKey('panneau-oublies')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bouton-oublies')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('panneau-oublies')), findsNothing);
      // Le bouton des recettes ouvre son propre panneau (un seul à la fois).
      await tester.tap(find.byKey(const ValueKey('bouton-recettes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('panneau-recettes')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bouton-recettes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('manquants-dernieres-courses')), findsNothing);
      // Autres produits du rayon.
      final rayon = etat.secteurDe(l.magasinId, l.lignes.first.produitId)!.rayonId;
      final boutonRayon = find.byKey(ValueKey('autres-rayon-$rayon'));
      if (boutonRayon.evaluate().isNotEmpty) {
        await tester.ensureVisible(boutonRayon);
        await tester.tap(boutonRayon);
        await tester.pumpAndSettle();
        expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('propose-')),
            findsWidgets, reason: 'autres produits du rayon déployés');
      }
      // Le bouton de l'en-tête repasse par secteur.
      await tester.tap(find.byKey(const ValueKey('bouton-presentation')));
      await tester.pumpAndSettle();
      expect(etat.presentationPreparation, 'secteur');
      expect(find.widgetWithText(TitreGroupe, unSecteur.nom), findsWidgets);
    });

    testWidgets('préparation : « Autres produits » du secteur, habituels d\'abord, cocher les ajoute', (tester) async {
      final etat = Etat.instance;
      final l = etat.liste('l1')!;
      await _accueil(tester);
      await _ouvrirListe(tester, etat.nomListe(l), 'Continuer la préparation');
      List<Produit> autresDe(Secteur s) => [for (final p in etat.produitsDuSecteur(s)) if (etat.ligne(l, p.id) == null) p];
      final s = [for (final g in l.lignes) if (etat.secteurDe(l.magasinId, g.produitId) case final x?) x]
          .firstWhere((x) => autresDe(x).length >= 2);
      final autres = autresDe(s);
      for (final p in autres) {
        p.nbUtilisations = 0;
      }
      final habituel = autres.last..nbUtilisations = 5;
      etat.modifie();
      await tester.pumpAndSettle();
      List<String> proposes() => [
            for (final e in find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('propose-')).evaluate())
              (e.widget.key! as ValueKey<String>).value.substring(8)
          ];
      final bouton = find.byKey(ValueKey('autres-${s.id}'));
      // 17/11/2026 (Aristide) : le bouton ne change pas la hauteur des bandeaux de secteur.
      final hauteurs = {
        for (final e in find.byType(TitreGroupe).evaluate())
          if (e.findRenderObject() case final RenderBox b) b.size.height.round()
      };
      expect(hauteurs.length, 1, reason: 'bandeaux de hauteurs $hauteurs');
      expect(tester.getSize(bouton).height.round(), hauteurs.single, reason: 'le bouton a la hauteur du bandeau');
      Future<void> voir() async {
        await Scrollable.ensureVisible(tester.element(bouton), alignment: 0.5);
        await tester.pumpAndSettle();
      }

      await voir();
      expect(find.descendant(of: bouton, matching: find.text('Autres produits')), findsOneWidget);
      await tester.tap(bouton);
      await tester.pumpAndSettle();
      expect(proposes().length, autres.length, reason: 'tout le secteur non commandé');
      final bandeau = find.ancestor(of: bouton, matching: find.byType(TitreGroupe)).first;
      final liste = find.ancestor(of: bandeau, matching: find.byType(Scrollable)).first;
      expect((tester.getTopLeft(bandeau).dy - tester.getTopLeft(liste).dy).abs(), lessThan(2), reason: 'le secteur déployé vient en haut');
      expect(proposes().first, habituel.id, reason: 'les habituels d\'abord');
      final c = find.byKey(ValueKey('propose-${habituel.id}'));
      await tester.ensureVisible(c);
      await tester.tap(c);
      await tester.pumpAndSettle();
      expect(etat.ligne(l, habituel.id)?.quantite, 1);
      expect(proposes(), isNot(contains(habituel.id)));
      await voir();
      await tester.tap(bouton);
      await tester.pumpAndSettle();
      expect(proposes(), isEmpty, reason: 'replié');
    });

    test('historique, archives et corbeille : remettre, archiver, vider', () {
      final etat = Etat.instance;
      final c = etat.historique.first;
      etat.archiver(c);
      expect(etat.coursesArchivees, contains(c));
      etat.remettreEnHistorique(c);
      expect(etat.coursesArchivees, isNot(contains(c)));
      etat.delaiHistorique = 1;
      etat.archiverAnciennes();
      expect(etat.archivees.contains(c.id), isFalse, reason: 'remise à la main : elle reste dans l\'historique');
      etat.remettreSansTicket(c);
      expect(etat.enInstance(c), isTrue, reason: '03/11/2026 : avec ou sans ticket, elle revient dans « Terminées »');
      expect(etat.coursesEnInstance, contains(c));
      etat.mettreEnHistorique(c);
      expect(etat.coursesEnInstance, isNot(contains(c)));
      // Glissement à gauche dans l'historique : la course part dans la corbeille, et revient.
      final n = etat.historique.length;
      etat.supprimer(c);
      expect(etat.historique.length, n - 1);
      expect(etat.corbeille.first.type, 'liste');
      etat.restaurer(etat.corbeille.first);
      expect(etat.historique.any((x) => x.id == c.id), isTrue);
      // Changer de personne (appareil partagé, ou mauvais choix) : l'ancien moi reste membre
      final ancien = etat.moi;
      final autre = etat.membres.firstWhere((m) => !m.moi);
      etat.devenir(autre);
      expect(etat.moi.id, autre.id);
      expect(etat.membresVisibles.map((m) => m.id), contains(ancien.id));
      etat.devenir(ancien);
      expect(etat.moi.id, ancien.id);
      etat.supprimer(etat.listes.first);
      expect(etat.corbeille, isNotEmpty);
      etat.viderCorbeille();
      expect(etat.corbeille, isEmpty);
    });

    testWidgets('non placés : visibles en fin de liste, sous leur bandeau', (tester) async {
      final etat = Etat.instance;
      etat.harmoniserCatalogue(); // fait à l'ouverture du foyer
      final l = etat.liste('l1')!;
      for (var i = 1; i <= 25; i++) {
        etat.ajouterLigne(l, etat.creerProduit('Article inconnu $i').id);
      }
      final truc = etat.creerProduit('Truc mystère');
      etat.ajouterLigne(l, truc.id);
      await _accueil(tester);
      await _ouvrirListe(tester, etat.nomListe(l), 'Continuer la préparation');
      await _voir(tester, find.textContaining('Truc mystère', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.textContaining('Truc mystère', findRichText: true).hitTestable(), findsOneWidget);
      if (find.text('Non placé').evaluate().isEmpty) {
        await tester.scrollUntilVisible(find.text('Non placé'), -150,
            scrollable: find.byWidgetPredicate((w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == Axis.vertical).first);
      }
      expect(find.text('Non placé'), findsOneWidget);
      // Toucher le bandeau : choisir l'article, puis son rayon et son secteur
      await _toucher(tester, find.text('Non placé'));
      await _toucher(tester, find.text('Truc mystère').last);
      await _toucher(tester, find.text('Placer dans un rayon et un secteur'));
      await tester.enterText(find.byKey(const ValueKey('placer-libelle')), 'Truc connu');
      await _toucher(tester, find.text('Placer'));
      expect(truc.nom, 'Truc connu', reason: 'le libellé se corrige en le plaçant');
      // Une fois placé, le produit ajouté reste modifiable par l'appui long sur sa ligne
      if (find.byKey(ValueKey('condense-${truc.id}')).evaluate().isEmpty) {
        await tester.scrollUntilVisible(find.byKey(ValueKey('condense-${truc.id}')), -150,
            scrollable: find.byWidgetPredicate((w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == Axis.vertical).first);
      }
      await tester.longPress(find.byKey(ValueKey('condense-${truc.id}')));
      await tester.pumpAndSettle();
      await _toucher(tester, find.text('Renommer'));
      await tester.enterText(find.byType(TextField).last, 'Truc renommé');
      await _toucher(tester, find.text('Valider').last);
      expect(truc.nom, 'Truc renommé');
      // Une ligne qui n'est pas un produit : retirée de la liste, le produit supprimé
      final faux = etat.produits.firstWhere((x) => x.nom == 'Article inconnu 1');
      await _toucher(tester, find.text('Non placé'));
      await _toucher(tester, find.text('Article inconnu 1').last);
      await _toucher(tester, find.textContaining('Supprimer'));
      expect(etat.ligne(l, faux.id), isNull);
      expect(etat.produits.contains(faux), isFalse);
      expect(etat.secteurCatalogue(truc.id), isNotNull, reason: 'placé dans le premier secteur proposé');
      for (final m in etat.magasins) {
        expect(etat.secteurDe(m.id, truc.id)?.nom, etat.secteurCatalogue(truc.id)!.nom, reason: 'dans tous les magasins');
      }
    });

    testWidgets('nouvelle liste depuis le texte d\'un mail', (tester) async {
      await tester.runAsync(chargerCorrespondances); // lecture réelle de l'asset, hors horloge simulée
      await _accueil(tester);
      await _toucher(tester, find.text('Nouvelle liste'));
      await _toucher(tester, find.text('Depuis un texte'));
      await tester.enterText(find.byKey(const ValueKey('texte-mail')),
          'Bonjour,\n\nCRÈMERIE\n- Lait demi écrémé x2\n- beurre doux, bidule introuvable\n\nEnvoyé de mon iPhone');
      await _toucher(tester, find.text('Lire la liste'));
      expect(find.text('Lait demi-écrémé × 2'), findsOneWidget);
      expect(find.text('Beurre doux'), findsOneWidget);
      expect(find.text('Bidule introuvable (nouveau)'), findsOneWidget);
      await _toucher(tester, find.text('Bidule introuvable (nouveau)'));
      await _toucher(tester, find.text('Créer la liste'));
      final l = Etat.instance.listes.last;
      expect([for (final g in l.lignes) Etat.instance.produit(g.produitId)!.nom], ['Lait demi-écrémé', 'Beurre doux']);
      expect(l.lignes.first.quantite, 2);
    });

    testWidgets('liste depuis un texte : une seule grande zone de texte', (tester) async {
      await tester.runAsync(chargerCorrespondances);
      await _accueil(tester);
      await _toucher(tester, find.text('Nouvelle liste'));
      await _toucher(tester, find.text('Depuis un texte'));
      expect(find.text('Coller'), findsNothing);
      expect(find.text('Ajouter un autre texte'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('texte-mail')), 'Lait demi écrémé x2\nBeurre doux');
      await _toucher(tester, find.text('Lire la liste'));
      expect(find.text('Lait demi-écrémé × 2'), findsOneWidget);
      await _toucher(tester, find.text('Créer la liste'));
      expect(Etat.instance.listes.last.lignes.length, 2);
    });

    testWidgets('liste rectificative : saisie depuis Nouvelle liste, acceptée à part pendant les courses', (tester) async {
      EcranCoursesSecteur.clignoter = false;
      final etat = Etat.instance;
      final l4 = etat.liste('l4')!;
      await _accueil(tester);
      await _toucher(tester, find.text('Nouvelle liste'));
      await _toucher(tester, find.text('Compléter des courses : rectificative'));
      expect(find.text('Liste à rectifier'), findsOneWidget);
      await _toucher(tester, find.text(etat.nomListe(l4)).last);
      EcranConstruction.promoApresRecherche = true;
      await tester.enterText(find.byKey(const ValueKey('champ-recherche')), 'dentif');
      await tester.pumpAndSettle();
      // 27/12/2026 : deux touchers rapides sur l'article trouvé : ajout puis volet « Promo ».
      await tester.tap(find.byKey(const ValueKey('option-recherche-0')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const ValueKey('option-recherche-0')));
      await tester.pumpAndSettle();
      // 04/11/2026 : après l'ajout par la recherche, le volet « Promo » : la nature, la valeur, OK
      final ligne0 = Etat.instance.listes.last.lignes.last;
      expect(find.text('Promo pour ${etat.produit(ligne0.produitId)!.nom} ?'), findsOneWidget);
      // 13/11/2026 : le nombre à acheter, en haut du même volet, appliqué aussitôt
      expect(find.byKey(const ValueKey('promo-nombre')), findsOneWidget);
      await _toucher(tester, find.byKey(const ValueKey('promo-plus')));
      await _toucher(tester, find.byKey(const ValueKey('promo-plus')));
      final ligne = ligne0;
      expect(ligne.quantite, 3);
      await _toucher(tester, find.byKey(const ValueKey('promo-moins')));
      expect(ligne.quantite, 2);
      await _toucher(tester, find.byKey(const ValueKey('nature-promo-prix')));
      await tester.enterText(find.byKey(const ValueKey('promo-saisie-Prix promo (€)')), '2,5');
      await _toucher(tester, find.text('OK'));
      expect(ligne.promotion?.type, 'prix');
      expect(ligne.promotion?.valeur, '2,50 €');
      expect(ligne.promotion?.libelle, 'Prix promo 2,50 €');
      expect(find.text('PX2,50€'), findsOneWidget, reason: 'texte seul sur la ligne');
      // Toucher ce texte rouvre le volet ; « Retirer » enlève la promotion, et on la remet en LOT 3+1
      await _toucher(tester, find.text('PX2,50€'));
      await _toucher(tester, find.byKey(const ValueKey('nature-promo-lot')));
      await tester.enterText(find.byKey(const ValueKey('promo-saisie-Achetés')), '3');
      await _toucher(tester, find.text('OK'));
      expect(find.text('LOT3+1'), findsOneWidget);
      expect(ligne.quantite, 3, reason: 'la quantité suit le lot');
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 3)); // les messages en bas, l'un après l'autre
        await tester.pumpAndSettle();
      }
      await _toucher(tester, find.text('Liste prête'));
      expect(find.textContaining('il l\'acceptera ou la refusera'), findsOneWidget);
      await _toucher(tester, find.text('Valider'));
      expect(etat.rectificativeEnAttente(l4), isNotNull);
      expect(find.textContaining('rectificative envoyée'), findsWidgets);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      await _toucher(tester, _onglet('Courses'));
      await _ouvrirListe(tester, etat.nomListe(l4), 'Reprendre les courses');
      // Le résumé s'ouvre tout seul ; l'icône du titre reste tant que rien n'est décidé
      expect(find.text('Liste rectificative'), findsOneWidget);
      expect(find.textContaining('propose 1 article'), findsOneWidget);
      await _toucher(tester, find.text('Plus tard'));
      expect(find.byKey(const ValueKey('bouton-rectificative')), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(find.text('Voir et décider'), findsOneWidget, reason: 'rappel toutes les 60 s');
      await _toucher(tester, find.text('Voir et décider'));
      await _toucher(tester, find.text('Accepter'));
      await _toucher(tester, find.text('Garder à part'));
      expect(find.byKey(const ValueKey('bouton-rectificative')), findsNothing);
      expect(find.text('Ajouts de Membre 1'), findsOneWidget);
      expect(find.text('Dentifrice'), findsOneWidget);
      expect(find.text('Magasin 1 · 4 / 10'), findsOneWidget);
      EcranCoursesSecteur.clignoter = true;
    });

    testWidgets('double toucher une liste : son action principale directement', (tester) async {
      final etat = Etat.instance;
      await _accueil(tester);
      await _toucher(tester, _onglet('Courses'));
      final f = find.text(etat.nomListe(etat.liste('l4')!)).first;
      await tester.tap(f);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(f);
      await tester.pumpAndSettle();
      expect(find.byType(EcranCoursesSecteur), findsOneWidget, reason: 'courses interrompues : reprendre');
    });

    testWidgets('consulter une liste, quel que soit son état', (tester) async {
      final etat = Etat.instance;
      await _accueil(tester);
      await _toucher(tester, _onglet('Courses'));
      await _ouvrirListe(tester, etat.nomListe(etat.liste('l4')!), 'Consulter');
      expect(find.byType(EcranConsultation), findsOneWidget);
      expect(find.textContaining('En cours de courses'), findsOneWidget);
      expect(find.byType(LigneArticle), findsNWidgets(9));
      expect(find.byType(Bouton), findsNothing, reason: 'consultation seule');
      await _toucher(tester, find.text('Fromage râpé'));
      expect(find.text('Quantité : 1'), findsOneWidget, reason: 'toucher un article en montre le détail');
    });

    testWidgets('9. Courses : la liste condensée, cocher, manquant, Pause puis Interrompre', (tester) async {
      final etat = Etat.instance;
      final l4 = etat.liste('l4')!;
      await _accueil(tester);
      await _toucher(tester, _onglet('Courses'));
      expect(find.text('En cours'), findsOneWidget);
      await _ciblesTactiles(tester);
      await _ouvrirListe(tester, etat.nomListe(l4), 'Reprendre les courses');
      expect(find.text('Magasin 1 · 4 / 9'), findsOneWidget);
      expect(find.text('Crèmerie'), findsOneWidget);
      expect(find.text('Reste à faire'), findsNothing, reason: 'les articles cochés restent à leur place');
      expect(find.byType(LigneArticle), findsNWidgets(9));
      await _ciblesTactiles(tester);

      // Cocher un article (toucher la case) : il reste à sa place
      final fromage = l4.lignes.firstWhere((g) => etat.produit(g.produitId)!.nom == 'Fromage râpé').produitId;
      await _toucher(tester, find.byKey(ValueKey('case-$fromage')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Magasin 1 · 5 / 9'), findsOneWidget);
      expect(find.text('Fromage râpé'), findsOneWidget);

      await _toucher(tester, find.text('Pause'));
      expect(find.text('Interrompre les courses ?'), findsOneWidget);
      await _ciblesTactiles(tester);
      await _toucher(tester, find.text('Interrompre'));
      expect(find.text('En cours'), findsOneWidget);
      final premier = etat.etapes(l4, l4.parcoursId).firstWhere((x) => x.lignes.any((g) => !g.coche));
      expect(l4.repriseSecteurId, premier.id, reason: 'secteur où l\'on en est, enregistré à l\'interruption');

      await _ouvrirListe(tester, etat.nomListe(l4), 'Reprendre les courses');
      expect(find.text('Magasin 1 · 5 / 9'), findsOneWidget);

      // 31/12/2026 (téléphone dans la poche) : un appui bref sur une case cochée ne la vide pas
      await tester.ensureVisible(find.byKey(ValueKey('case-$fromage')));
      await tester.pumpAndSettle();
      final ignoreesAvant = etat.touchesIgnorees;
      await tester.tap(find.byKey(ValueKey('case-$fromage')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(etat.ligne(l4, fromage)!.coche, isTrue, reason: 'un appui bref ne décoche plus');
      expect(etat.touchesIgnorees, ignoreesAvant + 1);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      // Deux cases différentes touchées à la suite (moins de 0,6 s) : rien ne change, la première est remise
      final autre = l4.lignes.firstWhere((g) => !g.coche && g.produitId != fromage).produitId;
      final voisin = l4.lignes.firstWhere((g) => !g.coche && g.produitId != fromage && g.produitId != autre).produitId;
      await tester.ensureVisible(find.byKey(ValueKey('case-$autre')));
      await tester.pumpAndSettle();
      if (find.byKey(ValueKey('case-$voisin')).hitTestable().evaluate().isNotEmpty) {
        await tester.tap(find.byKey(ValueKey('case-$autre')));
        await tester.pump(const Duration(milliseconds: 150));
        await tester.tap(find.byKey(ValueKey('case-$voisin')));
        await tester.pump(const Duration(milliseconds: 150));
        expect(etat.ligne(l4, autre)!.coche, isFalse, reason: 'rafale : la première touche est annulée');
        expect(etat.ligne(l4, voisin)!.coche, isFalse);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      }

      // Case cochée : un appui maintenu la vide, puis les appuis rapprochés la cochent et la disent manquante
      await tester.ensureVisible(find.byKey(ValueKey('case-$fromage')));
      await tester.pumpAndSettle();
      await tester.longPress(find.byKey(ValueKey('case-$fromage')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(etat.ligne(l4, fromage)!.coche, isFalse, reason: 'appui maintenu : vidée');
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byKey(ValueKey('case-$fromage')));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      expect(etat.manquant(l4, fromage), isTrue);
      expect(find.text('Magasin 1 · 4 / 9'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));

      // 24/11/2026 : après une pause, un appui remet la case à vide ; puis les appuis rapprochés la font
      // tourner : cochée, manquant, pas besoin
      Future<void> appuis(int n) async {
        for (var i = 0; i < n; i++) {
          await tester.tap(find.byKey(ValueKey('case-$fromage')));
          await tester.pump(const Duration(milliseconds: 300));
        }
        await tester.pumpAndSettle();
      }

      await appuis(1);
      expect(etat.manquant(l4, fromage), isTrue, reason: '31/12/2026 : après une pause, un appui bref ne vide plus');
      await tester.longPress(find.byKey(ValueKey('case-$fromage')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(etat.manquant(l4, fromage), isFalse);
      expect(etat.ligne(l4, fromage)!.coche, isFalse, reason: 'après une pause, appui maintenu : vide');
      await appuis(3);
      expect(etat.estPasBesoin(l4, fromage), isTrue);
      expect(etat.manquant(l4, fromage), isFalse);
      await tester.pump(const Duration(seconds: 3));
      await tester.longPress(find.byKey(ValueKey('case-$fromage'))); // pause : vide (appui maintenu)
      await tester.pump(const Duration(milliseconds: 300));
      await appuis(2); // puis cochée, manquant
      expect(etat.manquant(l4, fromage), isTrue);
      expect(etat.estPasBesoin(l4, fromage), isFalse);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 2)); // les messages en bas, l'un après l'autre
        await tester.pumpAndSettle();
      }

      // Terminer depuis la zone de décision : la liste des manquants et des non cochés
      await _toucher(tester, find.text('Terminer'));
      expect(find.text('Terminer les courses ?'), findsOneWidget);
      expect(find.text('Manquants en rayon (1)'), findsOneWidget);
      expect(find.text('• Fromage râpé'), findsOneWidget);
      expect(find.text('Non cochés (4)'), findsOneWidget);
      await _fermerVolet(tester);
      expect(find.text('Terminer les courses ?'), findsOneWidget, reason: 'ce volet ne se ferme que par ses boutons');
      await _toucher(tester, find.text('Terminer les courses').last);
      expect(find.text('Terminées'), findsOneWidget, reason: 'la course attend son ticket dans l\'onglet Courses');
      expect(etat.coursesEnInstance.any((c) => c.id == 'l4'), isTrue);
    });

    testWidgets('démarrer des courses depuis une liste prête', (tester) async {
      await _accueil(tester);
      await _toucher(tester, _onglet('Courses'));
      await _ouvrirListe(tester, Etat.instance.nomListe(Etat.instance.liste('l3')!), 'Faire les courses');
      expect(find.text('Faire les courses'), findsWidgets, reason: 'volet de départ');
      expect(find.text('Enregistrer le parcours'), findsOneWidget);
      await _ciblesTactiles(tester);
      Etat.instance.commenter(Etat.instance.liste('l3')!, 'Pharmacie aussi');
      await _toucher(tester, find.text('Faire les courses').last);
      // Le commentaire s'affiche à l'ouverture, en fenêtre simple
      expect(find.text('Pharmacie aussi'), findsOneWidget);
      await _fermerVolet(tester);
      expect(find.text('Pharmacie aussi'), findsNothing);
      await _toucher(tester, find.byTooltip('Commentaire'));
      expect(find.text('Pharmacie aussi'), findsOneWidget);
      await _fermerVolet(tester);
      expect(find.text('Pause'), findsOneWidget);
      expect(Etat.instance.liste('l3')!.statut, StatutListe.enCours);
    });

    testWidgets('gestes : glisser une liste, Annuler, appui long', (tester) async {
      final etat = Etat.instance;
      final nom = etat.nomListe(etat.liste('l3')!);
      await _accueil(tester);
      await _toucher(tester, _onglet('Courses'));
      // Vers la droite : la liste prête retourne en préparation.
      await tester.drag(find.text(nom), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(etat.liste('l3')!.statut, StatutListe.enConstruction);
      await tester.pump(const Duration(seconds: 6));
      await _toucher(tester, _onglet('Préparer'));
      // Vers la gauche : supprimée, puis « Annuler » la remet.
      await tester.drag(find.text(nom), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(etat.liste('l3'), isNull);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(etat.liste('l3'), isNotNull);
      await tester.pump(const Duration(seconds: 6));
      // Appui long : le menu des actions.
      await tester.longPress(find.text(nom));
      await tester.pumpAndSettle();
      expect(find.text('Renommer'), findsOneWidget);
      expect(find.text('Supprimer'), findsOneWidget);
    });

    testWidgets('historique : rattacher un ticket', (tester) async {
      await _accueil(tester);
      await _depuisCourses(tester, 'Historique');
      final etat = Etat.instance;
      int libres() => etat.tickets.where((t) => etat.course(t.listeId) == null).length;
      final avant = libres();
      // Groupes repliés par défaut (01/11/2026) : on les déplie tous.
      final plie = find.byWidgetPredicate((w) => w is TitreGroupe && w.ouvert == false);
      for (var i = 0; i < 12 && plie.evaluate().isNotEmpty; i++) {
        await _toucher(tester, plie.first);
      }
      await _voir(tester, find.byType(BlocTicket).first);
      await _toucher(tester, find.byType(BlocTicket).first);
      await _toucher(tester, find.text('Rattacher à une course'));
      await _toucher(tester, find.textContaining('Magasin 2').first);
      expect(libres(), avant - 1);
    });

    testWidgets('catalogue : ajouter un produit par sa fenêtre, le modifier ; les produits d\'origine ne se modifient pas', (tester) async {
      final etat = Etat.instance;
      etat.harmoniserCatalogue(); // fait à l'ouverture du foyer
      await _accueil(tester);
      await _rubrique(tester, 'Catalogue des produits');
      expect(find.text('+ Nouveau produit'), findsNothing, reason: 'on ajoute depuis un rayon et un secteur');
      // Le rayon a pu rester ouvert (groupes mémorisés d'un test à l'autre).
      if (find.text('Crèmerie').evaluate().isEmpty) await _toucher(tester, find.text('Frais'));
      if (find.text('Lait demi-écrémé').evaluate().isEmpty) await _toucher(tester, find.text('Crèmerie').last);
      await _toucher(tester, find.byTooltip('Modifier Crèmerie'));
      await _toucher(tester, find.text('+ Nouveau produit'));
      expect(find.textContaining('photo'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('produit-nom')), 'Camembert');
      // La marque vient du catalogue des marques ; « Autre marque… » en ajoute une au secteur.
      await _toucher(tester, find.byKey(const ValueKey('produit-marque')));
      await _toucher(tester, find.text('Autre marque…').last);
      await tester.enterText(find.byType(TextField).last, 'Président');
      await _toucher(tester, find.text('Valider').last);
      expect(etat.marquesDuSecteur(etat.secteurCatalogue(etat.produits.firstWhere((x) => x.nom == 'Lait demi-écrémé').id)!),
          contains('Président'));
      expect(find.descendant(of: find.byKey(const ValueKey('produit-nom-retenu')), matching: find.text('Camembert Président')), findsOneWidget,
          reason: 'le nom retenu, en haut, sans saisie');
      await _ciblesTactiles(tester);
      await _toucher(tester, find.text('Ajouter'));
      final p = etat.produits.firstWhere((x) => x.nom == 'Camembert Président');
      expect(etat.estAjoute(p), isTrue);
      expect(etat.marque(p.marqueIds.single)?.nom, 'Président');
      for (final m in etat.magasins) {
        expect(etat.secteurDe(m.id, p.id)?.nom, 'Crèmerie', reason: 'le même rangement dans tous les magasins');
      }
      // Le secteur reste déplié après l'ajout
      expect(find.byType(SignePerso), findsWidgets, reason: 'petit signe des produits ajoutés');

      // Produit d'origine : ni « Modifier » ni « Supprimer », mais « Avec une marque ».
      await _toucher(tester, find.text('Lait demi-écrémé'));
      expect(find.text('Modifier'), findsNothing);
      expect(find.text('Ajouter une marque au produit'), findsOneWidget);
      await _fermerVolet(tester);
      // Tout à droite du secteur : ses marques
      await _toucher(tester, find.byTooltip('Marques de Crèmerie'));
      expect(find.text('Marques · Crèmerie'), findsOneWidget);
      expect(find.text('Président'), findsWidgets);
      await _fermerVolet(tester);

      // Produits ajoutés : la fenêtre du produit pour le modifier.
      await _actionTitre(tester, 'Produits ajoutés (1)');
      await _toucher(tester, find.text('Camembert Président'));
      await _toucher(tester, find.text('Modifier'));
      expect(find.text('Modifier le produit'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('produit-nom')), 'Brie');
      await _toucher(tester, find.text('Enregistrer'));
      expect(p.nom, 'Brie Président');
      await _toucher(tester, find.text('Brie Président'));
      expect(find.text('Supprimer'), findsNothing, reason: 'seul l\'éditeur du catalogue commun supprime un produit');
      await _fermerVolet(tester);
      await _ciblesTactiles(tester);
    });
  });

  group('Gérer', () {
    testWidgets('catalogue des marques : par secteur, renommer (ses produits aussi), retirer, ajouter ; types en liste', (tester) async {
      await _lancer(tester);
      final etat = Etat.instance;
      expect(etat.typesMesure, isEmpty, reason: 'données d\'essai : comme sur l\'appareil de M. Bezard');
      etat.formatsAppliques = true;
      await etat.reparerTypesMesure(
          catalogue: jsonDecode(File('assets/catalogue_type.json').readAsStringSync()) as Map<String, dynamic>);
      expect(etat.typesMesure.length, greaterThan(5), reason: 'les types de mesure reviennent du catalogue');
      final avecFormat = etat.produits.where((p) => p.packagingIds.isNotEmpty).length;
      final s = etat.secteurCatalogue(etat.produits.first.id)!;
      final p = etat.enregistrerProduitAjoute(libelle: 'Camembert', marqueNom: 'Président', secteur: s);
      expect(p.nom, 'Camembert Président');
      expect(etat.produits.where((p) => p.packagingIds.isNotEmpty).length, avecFormat, reason: 'articles inchangés');
      etat.lireMarquesType({
        'secteurs': {etat.cleSecteur(s): ['Lactel', 'Candia']}
      });
      expect(etat.marquesDuSecteur(s), ['Candia', 'Lactel', 'Président'], reason: 'catalogue des marques et marques des produits');
      // En préparation : les marques du secteur de l'article
      expect(etat.marquesProposees(null, etat.produits.first), containsAll(['Candia', 'Lactel']));

      await _rubrique(tester, 'Catalogue des marques');
      expect(find.text('Produits réels'), findsNothing);
      expect(find.text('Lactel'), findsNothing, reason: 'rayons repliés au départ');
      await _toucher(tester, find.byTooltip('Tout déplier'));
      expect(find.byTooltip('Tout replier'), findsOneWidget);
      // Les secteurs sans marque ne paraissent pas ; sous le secteur, ses marques puis « + Nouvelle marque »
      expect(find.byKey(ValueKey('secteur-marques-${s.nom}')), findsOneWidget);
      expect(find.text('Lactel'), findsOneWidget);
      expect(find.text('1 produit'), findsOneWidget, reason: 'Président porte Camembert Président');
      await _toucher(tester, find.byKey(const ValueKey('marque-Président')));
      expect(find.text('Modifier la marque'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('marque-libelle')), 'Président Fin');
      await _toucher(tester, find.text('Valider'));
      expect(p.nom, 'Camembert Président Fin');
      expect(etat.marquesDuSecteur(s), ['Candia', 'Lactel', 'Président Fin']);
      // La poubelle retire la marque du secteur
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
      await tester.pumpAndSettle();
      await _voir(tester, find.byKey(const ValueKey('marque-Candia')));
      await _toucher(tester, find.descendant(of: find.byKey(const ValueKey('marque-Candia')), matching: find.byWidgetPredicate((w) => w is Icone && w.icon == Icons.delete_outline)));
      expect(find.text('Candia'), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await _toucher(tester, find.byKey(ValueKey('nouvelle-marque-${s.nom}')));
      expect(find.text('Nouvelle marque'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('marque-libelle')), 'Candia');
      await _toucher(tester, find.text('Valider'));
      expect(etat.marquesDuSecteur(s), ['Candia', 'Lactel', 'Président Fin']);
      await _ciblesTactiles(tester);
      await _rubrique(tester, 'Types de mesure');
      await _toucher(tester, find.text(etat.packaging(etat.typesMesure.first)!.libelle));
      expect(find.text('Fusionner avec un autre'), findsOneWidget);
      await _fermerVolet(tester);
      await _ciblesTactiles(tester);
    });

    testWidgets('Gérer › Paramètres › Données › Sauvegardes : copies, sauvegarder maintenant, depuis un fichier', (tester) async {
      dossierSauvegardesEssai = Directory.systemTemp.createTempSync('sauvegardes-ecran').path;
      await tester.runAsync(() => Sauvegarde.instance.copier('Liste prête'));
      await _lancer(tester);
      await _rubrique(tester, 'Données');
      await _toucher(tester, find.byKey(const ValueKey('menu-sauvegardes')));
      // Lecture des copies sur le disque : vraie attente, puis affichage.
      for (var i = 0; i < 10 && find.textContaining('Lecture').evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      expect(find.textContaining('Liste prête ·'), findsOneWidget);
      expect(find.text('Sauvegarder maintenant'), findsOneWidget);
      expect(find.text('Depuis un fichier'), findsOneWidget);
    });

    testWidgets('Gérer › Paramètres › Synchronisation : état, serveur imposé caché sous « Avancé »', (tester) async {
      await _lancer(tester);
      await _rubrique(tester, 'Collaboration');
      await _toucher(tester, find.text('Synchronisation').last);
      expect(find.text('Le code de partage et les membres sont dans Gérer › Foyer.'), findsOneWidget);
      expect(find.text('Partager ce foyer'), findsNothing);
      expect(find.byKey(const ValueKey('mqtt-hote')), findsNothing, reason: 'serveur dans un volet');
      await _actionTitre(tester, 'Avancé : serveur');
      final hote = tester.widget<TextField>(find.byKey(const ValueKey('mqtt-hote')));
      expect(hote.controller!.text, ServeurMqtt.hoteDefaut);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('mqtt-port'))).controller!.text, '8883');
      await _ciblesTactiles(tester);
    });

    testWidgets('Gérer › Foyer : passer en foyer ouvre le choix seul, créer, rejoindre', (tester) async {
      await _lancer(tester);
      await _rubrique(tester, 'Foyer');
      expect(find.text('Seul sur cet appareil'), findsOneWidget, reason: 'seul : ni membres ni code');
      expect(find.text('MEMBRES'), findsNothing);
      // Choisir son nom dans la liste des membres (après avoir rejoint, ou appareil partagé)
      final etat = Etat.instance;
      final autre = etat.membresVisibles.firstWhere((m) => !m.moi);
      final avant = etat.moi;
      choisirPersonne(tester.element(find.text('Seul sur cet appareil')));
      await tester.pumpAndSettle();
      expect(find.text('Qui utilise cet appareil ?'), findsOneWidget);
      await _toucher(tester, find.byKey(ValueKey('personne-${autre.nomAffiche}')));
      expect(etat.moi.id, autre.id);
      etat.devenir(avant);
      await tester.pumpAndSettle();
      await _actionTitre(tester, 'Passer en foyer');
      expect(find.text('Comment utilisez-vous l\'application ?'), findsOneWidget);
      expect(find.text('Seul, sur cet appareil'), findsOneWidget);
      expect(find.byKey(const ValueKey('bienvenue-nom-foyer')), findsNothing);
      await _toucher(tester, find.text('Créer un foyer'));
      expect(find.byKey(const ValueKey('bienvenue-nom-foyer')), findsOneWidget);
      expect(find.text('Créer le foyer'), findsOneWidget);
      await _toucher(tester, find.text('Rejoindre un foyer'));
      expect(find.byKey(const ValueKey('bienvenue-code')), findsOneWidget);
      expect(find.byKey(const ValueKey('bienvenue-nom-foyer')), findsNothing);
      await _ciblesTactiles(tester);
    });

    testWidgets('éditeur du catalogue commun : rayons, secteurs, ajout depuis un texte', (tester) async {
      await _lancer(tester);
      await _rubrique(tester, 'Foyer');
      EcranEditeurCatalogue.actualiserAuServeur = false;
      Nav.aller<void>(tester.element(find.text('Seul sur cet appareil')), const EcranEditeurCatalogue());
      await tester.pump();
      // Le catalogue livré se lit vraiment (fichier de l'application) : on lui laisse le temps.
      for (var i = 0; i < 20 && find.textContaining('Aucune version publiée').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('Aucune version publiée'), findsOneWidget);
      expect(find.text('Fruits et légumes'), findsOneWidget);
      await _actionTitre(tester, 'Ajouter depuis un texte');
      await tester.enterText(find.byKey(const ValueKey('editeur-texte')), 'Animalerie / Chats :\nCroquettes\nLitière');
      await _toucher(tester, find.text('Lire le texte'));
      expect(find.text('Animalerie › Chats (nouveau rayon)'), findsOneWidget);
      await _toucher(tester, find.text('Ajouter au brouillon'));
      expect(find.textContaining('modifications à généraliser'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Animalerie'), 300,
          scrollable: find.byWidgetPredicate((w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == Axis.vertical).first);
      expect(find.text('Animalerie'), findsOneWidget);
      // 07/11/2026 : le rayon puis le secteur se déplient sur le même écran, les produits apparaissent.
      await _toucher(tester, find.text('Animalerie'));
      await _toucher(tester, find.text('Chats'));
      expect(find.text('Croquettes'), findsOneWidget);
      await _toucher(tester, find.text('Croquettes'));
      expect(find.text('Retirer le produit'), findsOneWidget, reason: 'le volet est celui du produit touché');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      // 07/11/2026 : historique. L'ajout est en cours ; Généraliser attend la validation.
      expect(find.text('Valider (1)'), findsOneWidget);
      await _toucher(tester, find.byKey(const ValueKey('valider')));
      await _toucher(tester, find.text('Valider').last);
      expect(find.text('Valider (0)'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await _actionTitre(tester, 'Historique');
      expect(find.text('Point de départ · validée'), findsOneWidget);
      await _toucher(tester, find.byTooltip('Modifier Point de départ · validée'));
      await _toucher(tester, find.text('Revenir à cette étape'));
      await _toucher(tester, find.text('Revenir').last);
      expect(find.text('Point de départ · validée'), findsOneWidget);
      expect(find.textContaining(' · validée'), findsOneWidget, reason: 'l\'étape suivante est abandonnée');
      await _toucher(tester, find.byTooltip('Retour'));
      expect(find.text('Animalerie'), findsNothing, reason: 'retour au point de départ');
      await _ciblesTactiles(tester);
    });

    testWidgets('membres : renommer, retirer du foyer (marque, pas d\'effacement)', (tester) async {
      await _lancer(tester);
      final etat = Etat.instance;
      final autre = etat.ajouterMembre('Zoé', '');
      final n = etat.membres.length;
      etat.renommerMembre(autre, 'Zoé B');
      expect(autre.nomAffiche, 'Zoé B');
      expect(etat.membresVisibles, contains(autre));
      etat.supprimerMembre(autre);
      expect(etat.membresVisibles, isNot(contains(autre)));
      expect(etat.membres.length, n, reason: 'le membre reste pour ses listes et ses courses');
      expect(etat.moiExclu, isFalse);
    });

    testWidgets('catalogue : rayon et secteur ajoutés dans tous les magasins, marqués, supprimables vides', (tester) async {
      await _lancer(tester);
      final etat = Etat.instance;
      final r = etat.ajouterRayonCatalogue('Animalerie', univers: 'Épicerie et boissons')!;
      expect(universDuRayon(r.nom, etat.universRayons), 'Épicerie et boissons', reason: 'univers choisi à la création');
      expect(etat.rayons.where((x) => x.nom == 'Animalerie'), hasLength(1), reason: 'un seul exemplaire pour tous les magasins');
      expect(etat.rayonAjoute(r), isTrue);
      expect(etat.ajouterRayonCatalogue('animalerie'), isNull, reason: 'déjà là');
      final s = etat.ajouterSecteurCatalogue(r, 'Chats')!;
      expect(etat.secteurAjoute(s), isTrue);
      expect(etat.secteursDu(r.id).map((x) => x.nom), containsAll(['Animalerie', 'Chats']));
      etat.changerUniversRayon(r, 'Surgelés');
      expect(universDuRayon(r.nom, etat.universRayons), 'Surgelés');
      // Rayons déplacés au doigt : univers et ordre retenus
      etat.rangerRayons({'Surgelés': ['Surgelés', 'Animalerie'], autresRayons: ['Frais']});
      expect(universDuRayon('Frais', etat.universRayons), autresRayons);
      expect(etat.ordreRayons, ['Surgelés', 'Animalerie', 'Frais']);
      etat.renommerSecteurCatalogue(s, 'Chats et chiens');
      expect(etat.secteursDu(r.id).map((x) => x.nom), contains('Chats et chiens'));
      final origine = etat.rayonsCatalogue.firstWhere((x) => !etat.rayonAjoute(x));
      expect(etat.supprimerRayonCatalogue(origine), isFalse, reason: 'rayon d\'origine');
      expect(etat.supprimerRayonCatalogue(etat.rayonsCatalogue.firstWhere((x) => x.nom == 'Animalerie')), isTrue);
      expect(etat.rayons.where((x) => x.nom == 'Animalerie'), isEmpty);
      expect(etat.structurePerso, isEmpty);
    });

    testWidgets('le nuage montre seulement l\'état : voyant, sa signification, appareils', (tester) async {
      await _accueil(tester);
      await _toucher(tester, find.byWidgetPredicate((w) => w is Icone && w.icon == Icons.cloud_outlined).first);
      expect(find.text('Synchronisation'), findsOneWidget);
      expect(find.text('Foyer non partagé'), findsOneWidget);
      expect(find.text('Signification du voyant'), findsOneWidget);
      expect(find.text('Rouge : pas de connexion au serveur MQTT ou pas de réseau'), findsOneWidget);
      expect(find.text('Avancé : serveur'), findsNothing);
    });
  });

  group('Ordre des secteurs', () {
    setUp(_donnees);

    testWidgets('catalogue : déplacer un rayon au doigt sous un autre univers', (tester) async {
      await _accueil(tester);
      await _rubrique(tester, 'Catalogue des produits');
      await _actionTitre(tester, 'Déplacer les rayons');
      expect(find.byKey(const ValueKey('groupe-Surgelés')), findsOneWidget);
      // « Frais » (premier des Autres rayons) glisse au-dessus du titre « Autres rayons » : il passe dans un autre univers
      final poignee = find.byKey(const ValueKey('poignee-Frais'));
      await tester.ensureVisible(poignee);
      await tester.pumpAndSettle();
      final haut = tester.getCenter(find.byKey(const ValueKey('groupe-Autres rayons')));
      final g = await tester.startGesture(tester.getCenter(poignee));
      await tester.pump(const Duration(milliseconds: 100));
      final x = tester.getCenter(poignee).dx;
      for (var y = tester.getCenter(poignee).dy; y > haut.dy - 30; y -= 10) {
        await g.moveTo(Offset(x, y));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 500));
      await g.up();
      await tester.pumpAndSettle();
      await _toucher(tester, find.text('Valider'));
      final u = universDuRayon('Frais', Etat.instance.universRayons);
      expect(u, isNot(autresRayons));
      expect(find.byKey(ValueKey('univers-$u'), skipOffstage: false), findsOneWidget, reason: 'le rayon apparaît sous son nouvel univers');
    });

    testWidgets('catalogue du foyer : le bandeau du rayon propose de changer l\'ordre, dans tous les magasins', (tester) async {
      await _accueil(tester);
      await _rubrique(tester, 'Catalogue des produits');
      final etat = Etat.instance;
      final frais = etat.rayonsCatalogue.firstWhere((r) => r.nom == 'Frais');
      final avant = [for (final s in etat.secteursDu(frais.id)) s.nom];
      await _toucher(tester, find.byKey(const ValueKey('crayon-rayon-Frais')));
      await _toucher(tester, find.text('Changer l\'ordre des secteurs'));
      // Le dernier secteur glisse tout en haut
      final dernier = avant.last;
      final poignee = find.byKey(ValueKey('poignee-$dernier'));
      final haut = tester.getCenter(find.byKey(ValueKey('poignee-${avant.first}')));
      final g = await tester.startGesture(tester.getCenter(poignee));
      await tester.pump(const Duration(milliseconds: 100));
      for (var y = tester.getCenter(poignee).dy; y > haut.dy - 40; y -= 20) {
        await g.moveTo(Offset(haut.dx, y));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 500));
      await g.up();
      await tester.pumpAndSettle();
      await _toucher(tester, find.text('Valider'));
      expect([for (final s in etat.secteursDu(frais.id)) s.nom], [dernier, ...avant.take(avant.length - 1)]);
      for (final r in etat.rayons.where((r) => r.nom == 'Frais')) {
        expect(etat.secteursDu(r.id).first.nom, dernier);
      }
    });

    test('catalogue commun : le brouillon garde le nouvel ordre et compte une modification', () {
      final b = Brouillon.lire({'rayons': [
        {'nom': 'Frais', 'secteurs': [
          {'nom': 'A', 'taille': 1, 'produits': []},
          {'nom': 'B', 'taille': 1, 'produits': []},
          {'nom': 'C', 'taille': 1, 'produits': []},
        ]},
      ]});
      final r = b.catalogue.rayons.first;
      b.ordonnerSecteurs(r, ['C', 'A', 'B']);
      expect([for (final s in r.secteurs) s.nom], ['C', 'A', 'B']);
      expect(b.modifications, 1);
      b.ordonnerSecteurs(r, ['C', 'A', 'B']);
      expect(b.modifications, 1);
    });
  });
}
