// Base locale SQLite (schéma v2) : un état écrit puis relu doit être identique, un objet retiré
// ne doit pas revenir, le compteur d'utilisation suit la règle R4, et une base de la version 1
// est reprise. Lancé automatiquement par GitHub ; rien à faire à la main.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liste_de_courses/donnees/modele.dart';
import 'package:liste_de_courses/donnees/stockage.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dossier;
  setUp(() => dossier = Directory.systemTemp.createTempSync('stockage'));
  tearDown(() => dossier.deleteSync(recursive: true));

  Map<String, dynamic> demo() =>
      jsonDecode(File('assets/donnees_maquette.json').readAsStringSync()) as Map<String, dynamic>;

  /// État tel que l'application l'écrit (après passage par le modèle).
  Map<String, dynamic> parLeModele(Map<String, dynamic> j) {
    final e = Etat.instance..enregistrementActif = false;
    e.lire(j);
    return jsonDecode(jsonEncode(e.versJson())) as Map<String, dynamic>;
  }

  /// Retire les valeurs nulles et les commentaires, pour comparer deux états.
  Object? net(Object? v) {
    if (v is Map) {
      return {
        for (final e in v.entries)
          // Le rang d'une ligne de liste est attribué à l'écriture (ordresStables) : la place dans la liste suffit.
          if (e.value != null && !(e.key as String).startsWith('_') && !(e.key == 'ordre' && v.containsKey('quantite')))
            e.key: net(e.value)
      };
    }
    if (v is List) return [for (final x in v) net(x)];
    return v;
  }

  test('écrire puis relire redonne le même état', () {
    final chemin = '${dossier.path}/essai.db';
    final s = Stockage.ouvrir(chemin);
    expect(s.vide, isTrue);
    final etat = parLeModele(demo());
    s.ecrire(etat);
    expect(s.erreurs, isEmpty);
    s.fermer();

    final relu = Stockage.ouvrir(chemin);
    expect(relu.vide, isFalse);
    final lu = parLeModele(relu.lire());
    for (final cle in etat.keys.where((c) => !c.startsWith('_'))) {
      expect(net(lu[cle]), net(etat[cle]), reason: cle);
    }
    relu.fermer();
  });

  test('un ticket reçu sans course est gardé par la base', () {
    final chemin = '${dossier.path}/essai.db';
    final s = Stockage.ouvrir(chemin);
    final e = Etat.instance..enregistrementActif = false;
    e.lire(demo());
    final t = e.ajouterTicketLibre(e.magasins.first.id);
    s.ecrire(jsonDecode(jsonEncode(e.versJson())) as Map<String, dynamic>);
    expect(s.erreurs, isEmpty);
    s.fermer();
    final lu = Stockage.ouvrir(chemin).lire();
    expect((lu['tickets'] as List).any((x) => x['id'] == t.id && x['listeId'] == null), isTrue);
  });

  test('un magasin retiré ne revient pas', () {
    final chemin = '${dossier.path}/essai.db';
    final s = Stockage.ouvrir(chemin);
    final etat = parLeModele(demo());
    s.ecrire(etat);
    final avant = (etat['magasins'] as List).length;
    (etat['magasins'] as List).add({'id': 'mg-essai', 'nom': 'Essai', 'enseigne': '', 'ville': ''});
    s.ecrire(etat);
    (etat['magasins'] as List).removeLast();
    s.ecrire(etat);
    s.fermer();

    final lu = Stockage.ouvrir(chemin).lire();
    expect((lu['magasins'] as List).length, avant);
  });

  test("le compteur d'utilisation monte à l'entrée dans une liste", () {
    final s = Stockage.ouvrir('${dossier.path}/essai.db');
    final etat = parLeModele(demo());
    s.ecrire(etat);
    final avant = s.compteurs()['p1']!;
    final lignes = (etat['listes'] as List).first['lignes'] as List;
    lignes.removeWhere((g) => g['produitId'] == 'p1');
    s.ecrire(etat);
    expect(s.compteurs()['p1'], avant, reason: 'retirer ne fait pas baisser');
    lignes.add({'produitId': 'p1', 'quantite': 1});
    s.ecrire(etat);
    expect(s.compteurs()['p1'], avant + 1);
    s.fermer();
  });

  test('les réglages de l\'appareil ne font pas partie de l\'état', () {
    final s = Stockage.ouvrir('${dossier.path}/essai.db');
    s.definirReglage('mode_demo', '1');
    expect(s.vide, isTrue);
    expect(s.reglage('mode_demo'), '1');
    s.fermer();
  });

  test('une base de la version 1 est reprise', () {
    final chemin = '${dossier.path}/ancienne.db';
    final db = sqlite3.open(chemin);
    db.execute('CREATE TABLE objets (type TEXT, id TEXT, rang INTEGER, contenu TEXT, modifie TEXT, '
        'supprime INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (type, id))');
    final etat = parLeModele(demo());
    const types = {
      'membres': 'membre', 'typesPromotion': 'typePromotion', 'magasins': 'magasin', 'rayons': 'rayon',
      'secteurs': 'secteur', 'marques': 'marque', 'packagings': 'packaging', 'produits': 'produit',
      'emplacements': 'emplacement', 'parcours': 'parcours', 'listes': 'liste', 'historique': 'course', 'tickets': 'ticket',
    };
    etat.forEach((cle, valeur) {
      final type = types[cle];
      if (type == null) {
        db.execute("INSERT INTO objets VALUES ('config', ?, 0, ?, '', 0)", [cle, jsonEncode(valeur)]);
        return;
      }
      final l = valeur as List;
      for (var i = 0; i < l.length; i++) {
        final o = l[i] as Map;
        final id = type == 'emplacement' ? '${o['magasinId']}|${o['produitId']}' : o['id'];
        db.execute('INSERT INTO objets VALUES (?, ?, ?, ?, ?, 0)', [type, id, i, jsonEncode(o), '']);
      }
    });
    db.execute("INSERT INTO objets VALUES ('local', 'modeDemo', 0, '\"oui\"', '', 0)");
    db.dispose();

    final s = Stockage.ouvrir(chemin);
    expect(s.reglage('mode_demo'), '1');
    final lu = parLeModele(s.lire());
    expect(net(lu['produits']), net(etat['produits']));
    expect(net(lu['listes']), net(etat['listes']));
    s.fermer();
  });

  test('un magasin créé depuis le modèle « supermarché » reçoit ses rayons', () async {
    final e = Etat.instance..enregistrementActif = false;
    e.lire(demo());
    final catalogue = jsonDecode(File(Etat.fichierCatalogueType).readAsStringSync()) as Map<String, dynamic>;
    final m = e.creerMagasin('Super essai');
    final n = await e.appliquerModele(m, 2, catalogue: catalogue);
    expect(n, greaterThan(500));
    expect(e.rayonsDu(m.id).length, greaterThan(20));
    // Structure commune (12/11/2026) : une seconde application n'ajoute rien.
    expect(await e.appliquerModele(m, 2, catalogue: catalogue), 0);
  });

  test('une nature à la coupe et en libre-service est rangée dans les deux secteurs', () async {
    final e = Etat.instance..enregistrementActif = false;
    e.lire(demo());
    final catalogue = jsonDecode(File(Etat.fichierCatalogueType).readAsStringSync()) as Map<String, dynamic>;
    final m = e.creerMagasin('Hyper essai');
    await e.appliquerModele(m, 3, catalogue: catalogue);
    final langues = e.produits.where((p) => p.nom == 'Langue de bœuf').toList();
    expect(langues, hasLength(2));
    final secteurs = {for (final p in langues) e.secteurDe(m.id, p.id)?.nom};
    expect(secteurs, {'Boucherie libre-service', 'Viandes et volailles au comptoir'});
    // Une seconde application ne crée rien de plus.
    expect(await e.appliquerModele(m, 3, catalogue: catalogue), 0);
    expect(e.produits.where((p) => p.nom == 'Langue de bœuf'), hasLength(2));
  });

  test('un magasin supprimé va dans la corbeille et se restaure, même après relecture', () {
    final chemin = '${dossier.path}/essai.db';
    final e = Etat.instance..enregistrementActif = false;
    e.lire(demo());
    final s = Stockage.ouvrir(chemin);
    s.ecrire(e.versJson());
    final mg = e.creerMagasin('Essai corbeille');
    e.ajouterSecteur(e.ajouterRayon(mg.id, 'Rayon essai').id, 'Secteur essai');
    s.ecrire(e.versJson());
    final nbRayons = e.rayonsDu(mg.id).length;
    final nomRayon = e.rayonsDu(mg.id).first.nom;
    e.supprimer(mg);
    expect(e.magasin(mg.id), isNull);
    expect(e.corbeille, hasLength(1));
    s.ecrire(e.versJson());
    expect(s.erreurs, isEmpty);
    s.fermer();

    // Relue depuis la base : le magasin est absent, la corbeille est gardée.
    final s2 = Stockage.ouvrir(chemin);
    e.lire(s2.lire());
    expect(e.magasin(mg.id), isNull);
    e.restaurer(e.corbeille.single);
    s2.ecrire(e.versJson());
    expect(s2.erreurs, isEmpty);
    s2.fermer();

    e.lire(Stockage.ouvrir(chemin).lire());
    expect(e.magasin(mg.id)?.nom, mg.nom);
    expect(e.rayonsDu(mg.id), hasLength(nbRayons));
    expect(e.rayonsDu(mg.id).map((r) => r.nom), contains(nomRayon));
    expect(e.corbeille, isEmpty);

    // Un nouveau rayon peut reprendre le nom d'un rayon supprimé.
    final s3 = Stockage.ouvrir(chemin);
    e.lire(s3.lire());
    e.supprimer(e.rayonsDu(mg.id).firstWhere((r) => r.nom == 'Rayon essai'));
    s3.ecrire(e.versJson());
    e.ajouterRayon(mg.id, 'Rayon essai');
    s3.ecrire(e.versJson());
    expect(s3.erreurs, isEmpty);
    s3.fermer();
  });

  test('un produit déjà utilisé ne peut pas être supprimé', () {
    final e = Etat.instance..enregistrementActif = false;
    e.lire(demo());
    final utilise = e.produits.firstWhere(e.produitUtilise);
    expect(e.suppressionImpossible(utilise), isNotNull);
    // Un magasin avec des listes se supprime : ses listes en cours partent, son historique va aux archives.
    expect(e.suppressionImpossible(e.magasins.last), isNull);
  });

  test('un magasin avec historique passe aux archives, même après relecture', () {
    final chemin = '${dossier.path}/archives.db';
    final e = Etat.instance..enregistrementActif = false;
    e.lire(demo());
    final mg = e.magasins.firstWhere(e.aUnHistorique);
    e.supprimer(mg);
    expect(e.estArchive(mg.id), isTrue);
    expect(e.magasins.any((m) => m.id == mg.id), isFalse);
    expect(e.aUnHistorique(e.magasin(mg.id)!), isTrue);
    final s = Stockage.ouvrir(chemin);
    s.ecrire(e.versJson());
    expect(s.erreurs, isEmpty);
    s.fermer();
    e.lire(Stockage.ouvrir(chemin).lire());
    expect(e.estArchive(mg.id), isTrue);
    expect(e.aUnHistorique(e.magasin(mg.id)!), isTrue);
    e.restaurerMagasin(e.magasin(mg.id)!);
    expect(e.estArchive(mg.id), isFalse);
  });

  test('une base à une structure par magasin passe à la structure commune, parcours compris', () {
    // Base d'avant le 12/11/2026 : le magasin 2 a sa propre copie des rayons, secteurs et emplacements.
    final j = demo();
    final rayons = (j['rayons'] as List).cast<Map>().toList();
    final secteurs = (j['secteurs'] as List).cast<Map>().toList();
    final emplacements = (j['emplacements'] as List).cast<Map>().toList();
    for (final r in rayons) {
      (j['rayons'] as List).add({'id': '${r['id']}b', 'magasinId': 'mg2', 'nom': r['nom']});
    }
    for (final x in secteurs) {
      (j['secteurs'] as List).add({'id': '${x['id']}b', 'rayonId': '${x['rayonId']}b', 'nom': x['nom']});
    }
    for (final e in emplacements) {
      (j['emplacements'] as List).add({'magasinId': 'mg2', 'produitId': e['produitId'], 'secteurId': '${e['secteurId']}b'});
    }
    final pc1 = (j['parcours'] as List).cast<Map>().first;
    (j['parcours'] as List).add({...pc1, 'id': 'pc-mg2', 'magasinId': 'mg2', 'parDefaut': true,
      'etapes': [for (final id in (pc1['etapes'] as List)) '${id}b']});
    final chemin = '${dossier.path}/ancienne.db';
    final ancienne = Stockage.ouvrir(chemin);
    ancienne.ecrire(j);
    ancienne.fermer();

    final e = Etat.instance..enregistrementActif = false;
    final s = Stockage.ouvrir(chemin);
    e.lire(s.lire());
    expect(e.unifierStructure(), isTrue, reason: 'à enregistrer');
    expect(e.unifierStructure(), isFalse, reason: 'une seule fois');
    expect(e.rayons.map((r) => r.nom).toList(), rayons.map((r) => r['nom']).toList(), reason: 'un exemplaire, dans l\'ordre');
    expect(e.rayons.every((r) => r.magasinId == magasinCommun), isTrue);
    expect(e.secteurs, hasLength(secteurs.length));
    expect(e.emplacements, hasLength(emplacements.length), reason: 'un emplacement par produit');
    for (final em in emplacements) {
      final avant = secteurs.firstWhere((x) => x['id'] == em['secteurId'])['nom'];
      expect(e.secteurDe('mg2', em['produitId'] as String)?.nom, avant);
      expect(e.secteurDe('mg1', em['produitId'] as String)?.nom, avant);
    }
    final p2 = e.parcours.firstWhere((p) => p.id == 'pc-mg2');
    final p1 = e.parcours.firstWhere((p) => p.id == pc1['id']);
    expect(p2.etapes, p1.etapes, reason: 'même ordre, secteurs communs');
    expect(p2.etapes.every((id) => e.secteur(id) != null), isTrue);
    expect(e.secteursDuMagasin('mg2'), hasLength(secteurs.length));

    // Enregistrée puis relue : rien ne revient.
    s.ecrire(e.versJson());
    expect(s.erreurs, isEmpty);
    s.fermer();
    final relue = Stockage.ouvrir(chemin);
    final k = relue.lire();
    expect((k['rayons'] as List), hasLength(rayons.length));
    expect((k['emplacements'] as List), hasLength(emplacements.length));
    expect((k['magasins'] as List).map((m) => m['id']), isNot(contains(magasinCommun)), reason: 'magasin fictif caché');
    e.lire(k);
    expect(e.unifierStructure(), isFalse);
    relue.fermer();
  });

  test('Supprimer une ligne de liste ne change pas le rang des autres (13/12/2026)', () {
    final s = Stockage.ouvrir('${dossier.path}/essai.db');
    s.ecrire(parLeModele(demo()));
    final lu = s.lire();
    final lignes = (lu['listes'] as List).first['lignes'] as List;
    expect(lignes.length, greaterThan(3));
    final rangs = [for (final g in lignes) g['ordre']];
    lignes.removeAt(1);
    rangs.removeAt(1);
    s.ecrire(lu);
    final relu = ((s.lire()['listes'] as List).first['lignes'] as List);
    expect([for (final g in relu) g['ordre']], rangs);
    s.fermer();
  });

  test('Rangs stables : une suppression ne renumérote pas les lignes suivantes (13/12/2026)', () {
    expect(ordresStables([0, 1, 2, 3]), [0, 1, 2, 3]);
    expect(ordresStables([0, 2, 3]), [0, 2, 3], reason: 'ligne 1 supprimée : les autres gardent leur rang');
    expect(ordresStables([0, 2, 3, null]), [0, 2, 3, 4], reason: 'ajout en fin : seule la nouvelle ligne');
    expect(ordresStables([3, 0, 2]), [3, 4, 5], reason: 'déplacement : les lignes devenues mal rangées changent');
    expect(ordresStables([null, null]), [0, 1]);
  });
}
