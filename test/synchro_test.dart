// Synchronisation entre deux appareils (deux bases locales), sans serveur : ce que l'un envoie,
// l'autre l'intègre ; rien ne repart en écho ; la modification la plus récente l'emporte.
// Lancé automatiquement par GitHub ; rien à faire à la main.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:liste_de_courses/composants/recherche.dart';
import 'package:liste_de_courses/donnees/catalogue_commun.dart';
import 'package:liste_de_courses/ecrans/editeur_catalogue.dart';
import 'package:liste_de_courses/donnees/moderation.dart';
import 'package:liste_de_courses/donnees/modele.dart';
import 'package:liste_de_courses/donnees/signature.dart';
import 'package:liste_de_courses/donnees/stockage.dart';
import 'package:liste_de_courses/donnees/synchro.dart';

/// Courses terminées où [produits] ont été cochés (la preuve d'usage du catalogue partagé).
void acheter(Etat e, List<Produit> produits) {
  final l = e.creerListe(e.magasins.first.id, [for (final p in produits) LigneListe(produitId: p.id)]);
  for (final g in l.lignes) {
    g.cocheLe = DateTime.now();
  }
  l.statut = StatutListe.terminee;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, dynamic> demo() =>
      jsonDecode(File('assets/donnees_maquette.json').readAsStringSync()) as Map<String, dynamic>;

  /// Aller-retour par le modèle de l'application, comme après chaque relecture de la base.
  Map<String, dynamic> parLeModele(Map<String, dynamic> j) {
    final e = Etat.instance..enregistrementActif = false;
    e.lire(j);
    return jsonDecode(jsonEncode(e.versJson())) as Map<String, dynamic>;
  }

  /// Foyer vide d'un appareil qui rejoint : son foyer à lui, un membre, rien d'autre.
  Map<String, dynamic> vide(Map<String, dynamic> d) => {
        'foyer': {'id': 'f-B', 'nom': 'Mon foyer', 'dateCreation': '2026-10-23'},
        'membres': [
          {'id': 'm-B', 'nomAffiche': 'Bob', 'role': 'membre', 'moi': true}
        ],
        'invitation': {'code': 'ABCDEF', 'expiration': '2026-10-30'},
        'parametres': {
          ...(d['parametres'] as Map),
          'options': {'formats': 1, 'typesPackaging': <String>[]},
        },
        'typesPromotion': d['typesPromotion'],
        for (final c in ['magasins', 'rayons', 'secteurs', 'marques', 'packagings', 'produits', 'emplacements', 'parcours', 'listes', 'historique', 'tickets'])
          c: <dynamic>[],
      };

  List<Map<String, dynamic>> envoi(Stockage s, String noeud, [String apres = '']) =>
      jsonDecode(jsonEncode(s.objetsDe(noeud, apres))).cast<Map<String, dynamic>>() as List<Map<String, dynamic>>;

  test('un appareil qui rejoint reçoit tout le foyer, sans écho', () {
    final d = demo();
    final a = Stockage.ouvrir(':memory:');
    a.ecrire(parLeModele(d));
    a.horloge = Horloge('A');
    a.toutJournaliser(a.lire());

    final b = Stockage.ouvrir(':memory:');
    b.ecrire(parLeModele(vide(d)));
    b.horloge = Horloge('B');
    b.toutJournaliser(b.lire(), tables: {'membre'});

    final objets = envoi(a, 'A');
    expect(objets.length, greaterThan(50));
    expect(b.appliquer(objets), objets.length);
    expect(b.erreurs, isEmpty);
    expect(b.nbEnAttente, 0);

    final ja = a.lire(), jb = b.lire();
    for (final c in ['magasins', 'rayons', 'secteurs', 'produits', 'emplacements', 'parcours', 'historique', 'tickets']) {
      expect((jb[c] as List).length, (ja[c] as List).length, reason: c);
    }
    expect(jsonEncode(jb['listes']), jsonEncode(ja['listes']));
    expect((jb['membres'] as List).length, (ja['membres'] as List).length + 1);
    expect(jb['foyer']['id'], 'f-B', reason: 'chaque appareil garde son identifiant de foyer');

    // Relu puis réécrit par l'application : rien de nouveau à envoyer (pas d'écho).
    final avant = envoi(b, 'B').length;
    b.ecrire(parLeModele(jb));
    expect(envoi(b, 'B').length, avant);
    a.ecrire(parLeModele(ja));
    expect(envoi(a, 'A').length, objets.length);

    // B coche un article : A le voit. Puis A le décoche plus tard : B aussi.
    final dernierB = envoi(b, 'B').last['h'] as String;
    final jb2 = parLeModele(b.lire());
    final liste = (jb2['listes'] as List).first as Map;
    final ligne = (liste['lignes'] as List).first as Map;
    ligne['coche'] = {'par': 'm-B', 'le': '2026-10-23T10:00:00'};
    b.ecrire(jb2);
    final modifB = envoi(b, 'B', dernierB);
    expect(modifB.length, 1);
    expect(a.appliquer(modifB), 1);
    final la = ((a.lire()['listes'] as List).firstWhere((l) => l['id'] == liste['id']) as Map)['lignes'] as List;
    expect(la.firstWhere((g) => g['produitId'] == ligne['produitId'])['coche'], isNotNull);

    final dernierA = envoi(a, 'A').last['h'] as String;
    final ja2 = parLeModele(a.lire());
    final g2 = ((ja2['listes'] as List).firstWhere((l) => l['id'] == liste['id'])['lignes'] as List)
        .firstWhere((g) => g['produitId'] == ligne['produitId']) as Map;
    g2.remove('coche');
    // A retire aussi un autre article de la liste
    final retire = ((ja2['listes'] as List).firstWhere((l) => l['id'] == liste['id'])['lignes'] as List).removeLast() as Map;
    a.ecrire(ja2);
    final modifA = envoi(a, 'A', dernierA);
    expect(b.appliquer(modifA), modifA.length);
    final lb = ((b.lire()['listes'] as List).firstWhere((l) => l['id'] == liste['id']) as Map)['lignes'] as List;
    expect(lb.firstWhere((g) => g['produitId'] == ligne['produitId'])['coche'], isNull);
    expect(lb.any((g) => g['produitId'] == retire['produitId']), isFalse);

    // Un message reçu deux fois, ou en retard, ne change rien.
    expect(b.appliquer(modifA), 0);
    expect(b.appliquer(modifB), 0);
  });

  test('01/01/2027 : une coche reçue ne relit que les listes ; une modification locale ne la défait pas', () {
    final d = demo();
    final a = Stockage.ouvrir(':memory:');
    a.ecrire(parLeModele(d));
    a.horloge = Horloge('A');
    a.toutJournaliser(a.lire());
    final b = Stockage.ouvrir(':memory:');
    b.ecrire(parLeModele(vide(d)));
    b.horloge = Horloge('B');
    b.toutJournaliser(b.lire(), tables: {'membre'});
    b.appliquer(envoi(a, 'A'));
    expect(b.lectureRapidePossible, isFalse, reason: 'le catalogue vient d\'arriver');
    b.ecrire(parLeModele(b.lire()));
    expect(b.lectureRapidePossible, isTrue);

    String canon(Object? o) => jsonEncode(o is Map
        ? {for (final k in (o.keys.toList()..sort())) k: jsonDecode(canon(o[k]))}
        : o is List
            ? [for (final x in o) jsonDecode(canon(x))]
            : o);

    // A coche un article et change une quantité : B ne relit que les listes, et lit la même chose qu'en entier.
    final dernierA = envoi(a, 'A').last['h'] as String;
    final ja = parLeModele(a.lire());
    final liste = (ja['listes'] as List).first as Map;
    final lignes = liste['lignes'] as List;
    (lignes[0] as Map)['coche'] = {'par': 'm-A', 'le': '2027-01-01T10:00:00'};
    (lignes[1] as Map)['quantite'] = 7;
    a.ecrire(ja);
    final modif = envoi(a, 'A', dernierA);
    expect(b.appliquer(modif), modif.length);
    expect(b.tablesAppliquees.every(Stockage.tablesRelues.contains), isTrue, reason: '${b.tablesAppliquees}');
    final rapide = b.lireListes();
    expect(rapide, isNotNull);
    expect(canon(rapide), canon(b.lire()), reason: 'lecture allégée = lecture complète');

    // B relit en allégé, puis modifie localement une autre liste : la coche et la quantité reçues restent.
    b.appliquer(modif); // rien de neuf
    final jb = parLeModele(b.lireListes()!);
    final autre = (jb['listes'] as List).last as Map;
    ((autre['lignes'] as List).first as Map)['quantite'] = 9;
    b.ecrire(jb);
    final lb = ((b.lire()['listes'] as List).firstWhere((l) => l['id'] == liste['id']) as Map)['lignes'] as List;
    expect(lb.firstWhere((g) => g['produitId'] == lignes[0]['produitId'])['coche'], isNotNull);
    expect(lb.firstWhere((g) => g['produitId'] == lignes[1]['produitId'])['quantite'], 7);
    final modifB = envoi(b, 'B');
    expect(modifB.where((o) => o['t'] == 'ligne_liste' && (o['v'] as String).contains('"quantite":9')), hasLength(1));
    expect(modifB.where((o) => o['t'] != 'membre' && o['t'] != 'ligne_liste'), isEmpty, reason: 'rien d\'autre ne repart');

    // A ajoute un article à une liste (il part avec son emplacement) : toujours une lecture allégée.
    final dernierA1 = envoi(a, 'A').last['h'] as String;
    final ja1 = parLeModele(a.lire());
    final l1 = (ja1['listes'] as List).first as Map;
    final dans = {for (final g in l1['lignes'] as List) g['produitId']};
    final nouveau = (ja1['produits'] as List).firstWhere((p) => !dans.contains(p['id']))['id'];
    (l1['lignes'] as List).add({'produitId': nouveau, 'quantite': 1});
    a.ecrire(ja1);
    final ajout = envoi(a, 'A', dernierA1);
    expect(b.appliquer(ajout), greaterThan(0));
    expect(b.tablesAppliquees, isNot(contains('produit')), reason: '${b.tablesAppliquees}');
    // Relu en allégé puis réécrit tel quel : rien ne repart (le compteur changé par la base n'est pas une modification).
    final avantB = envoi(b, 'B').length;
    final r = b.lireListes();
    expect(r, isNotNull);
    b.ecrire(parLeModele(r!));
    expect(envoi(b, 'B').length, avantB);
    expect(canon(b.lireListes()), canon(b.lire()), reason: 'compteur d\'utilisation compris');

    // Un produit renommé sur A : la lecture allégée n'est plus possible (le catalogue a changé).
    final dernierA2 = envoi(a, 'A').last['h'] as String;
    final ja2 = parLeModele(a.lire());
    ((ja2['produits'] as List).first as Map)['nom'] = 'Produit renommé';
    a.ecrire(ja2);
    b.appliquer(envoi(a, 'A', dernierA2));
    expect(b.lectureRapidePossible, isFalse);
    expect(b.lireListes(), isNull);
  });

  test('rejoindre un foyer : produits ajoutés et listes en préparation gardés, ajoutés au foyer', () {
    final d = demo();
    final e = Etat.instance..enregistrementActif = false;
    e.lire(parLeModele(d));
    final s = e.secteursDu(e.rayonsCatalogue.first.id).first;
    final p = e.creerProduit('Croquettes Félix', secteur: s);
    p.marqueIds.add(e.marqueNommee('Purina').id);
    final l = e.creerListe(e.magasins.first.id, [], nom: 'Ma liste à garder');
    e.ajouterLigne(l, p.id);
    e.ajouterLigne(l, e.produits.first.id);
    l.lignes.first.quantite = 3;
    final garde = jsonDecode(jsonEncode(e.aReprendre())) as Map<String, dynamic>;

    // Le foyer rejoint : données du foyer (ici la démonstration), sans les ajouts de cet appareil.
    e.lire(parLeModele(d));
    expect(e.produits.any((x) => x.nom == 'Croquettes Félix'), isFalse);
    expect(e.reprendre(garde), isTrue);
    final repris = e.produits.firstWhere((x) => x.nom == 'Croquettes Félix');
    expect(e.estAjoute(repris), isTrue);
    expect(e.secteurCatalogue(repris.id)?.nom, s.nom);
    expect(repris.marqueIds.map((id) => e.marque(id)?.nom), contains('Purina'));
    final lr = e.listes.firstWhere((x) => x.nom == 'Ma liste à garder');
    expect(lr.lignes.length, 2);
    expect(lr.lignes.first.quantite, 3);

    // Un foyer encore vide (rien reçu) : on attend.
    e.lire(parLeModele(vide(d)));
    expect(e.reprendre(garde), isFalse);
  });

  test('catalogue commun : nouveautés ajoutées, ajouts du foyer intégrés, rien d\'utilisé retiré', () {
    final d = demo();
    final e = Etat.instance..enregistrementActif = false;
    e.lire(parLeModele(d));
    final perso = e.creerProduit('Croquettes Félix');
    final utilise = e.listes.first.lignes.first.produitId;
    final nomUtilise = e.produit(utilise)!.nom;
    final rayonExistant = e.rayonsCatalogue.first, secteurExistant = e.secteursDu(rayonExistant.id).first;
    final nb = e.produits.length;
    Map<String, dynamic> version(int v) => {
          'version': v,
          'rayons': [
            {
              'nom': 'Animalerie',
              'secteurs': [
                {
                  'nom': 'Chats',
                  'taille': 1,
                  'produits': [
                    {'nom': 'Croquettes Félix', 'taille': 1},
                    {'nom': 'Litière', 'taille': 1, 'formats': ['10 l']},
                  ]
                }
              ]
            },
            {
              'nom': rayonExistant.nom,
              'secteurs': [
                {'nom': secteurExistant.nom, 'taille': 1, 'produits': [{'nom': 'Nouveauté du rayon', 'taille': 1}]}
              ]
            },
          ],
          'retires': [
            {'type': 'produit', 'nom': nomUtilise}
          ],
        };
    final lignes = e.appliquerCatalogueCommun(version(10));
    expect(lignes, containsAll(['Nouveau rayon : Animalerie', 'Chats : Litière', '${secteurExistant.nom} : Nouveauté du rayon']));
    expect(e.produits.length, nb + 2);
    expect(e.estAjoute(perso), isFalse, reason: 'au catalogue commun maintenant');
    expect(e.secteurCatalogue(perso.id)?.nom, 'Chats');
    expect(e.rayons.where((r) => r.nom == 'Animalerie'), hasLength(1), reason: 'un seul exemplaire pour tous les magasins');
    expect(e.produit(utilise), isNotNull, reason: 'dans une liste : pas retiré');
    expect(e.nouveautesCatalogue?['version'], 10);
    expect(e.nouveautesCatalogue?['lignes'], ['2 rayons, 2 secteurs, 3 produits', '3 modifications sur 3 produits']);
    expect(e.appliquerCatalogueCommun(version(10)), isEmpty, reason: 'déjà ajoutée');
    // Le même nom dans deux secteurs : deux produits, chacun dans son secteur.
    final v11 = version(11);
    ((v11['rayons'] as List).first['secteurs'] as List).add({
      'nom': 'Chiens',
      'taille': 1,
      'produits': [
        {'nom': 'Litière', 'taille': 1}
      ]
    });
    e.appliquerCatalogueCommun(v11);
    final litieres = e.produits.where((p) => p.nom == 'Litière').toList();
    expect(litieres.map((p) => e.secteurCatalogue(p.id)?.nom).toSet(), {'Chats', 'Chiens'});
    e.appliquerCatalogueCommun(version(12)..['rayons'] = v11['rayons']);
    expect(e.produits.where((p) => p.nom == 'Litière'), hasLength(2), reason: 'rien de doublé à la version suivante');
    // Un deuxième appareil du foyer qui l'ajoute aussi crée les mêmes identifiants.
    final ids = {for (final p in e.produits) p.id};
    expect(ids, contains('pc-litière'));
  });

  test('catalogue ouvert à tous les foyers : apports reçus, renommer crée un produit, foyer isolé', () {
    final e = Etat.instance..enregistrementActif = false;
    // Foyer A : un rayon, un secteur, un produit rangé et une marque de secteur ajoutés.
    e.lire(parLeModele(demo()));
    final r = e.ajouterRayonCatalogue('Animalerie')!;
    final chats = e.ajouterSecteurCatalogue(r, 'Chats')!;
    e.enregistrerProduitAjoute(libelle: 'Croquettes', marqueNom: 'Félix', secteur: chats);
    e.ajouterMarqueSecteur(chats, 'Whiskas');
    final nonPlace = e.creerProduit('Non placé du foyer A');
    expect(e.apports()['produits'], isEmpty, reason: 'rien ne part avant d\'avoir été acheté');
    acheter(e, [e.produits.firstWhere((p) => p.nom == 'Croquettes Félix'), nonPlace]);
    final apportsA = jsonDecode(jsonEncode(e.apports())) as Map<String, dynamic>;
    expect(apportsA['rayons'], ['Animalerie']);
    expect(apportsA['secteurs'], ['Animalerie/Chats'], reason: 'seulement ce qui range un produit qui part');
    expect([for (final p in apportsA['produits'] as List) p['nom']], ['Croquettes Félix'], reason: 'un non placé reste au foyer');
    expect(jsonEncode(e.apports()), jsonEncode(apportsA), reason: 'le même texte tant que rien ne change');

    // Foyer B (le catalogue de départ) : ce qu'il avait reçu de A avant le 05/11/2026 est caché, puis retiré
    // à la réception suivante (rien ne le retient dans une liste).
    e.lire(parLeModele(demo()));
    final nb = e.produits.length;
    expect(e.appliquerApports([apportsA]), greaterThan(0));
    final ref = e.rayonsCatalogue.firstWhere((x) => x.nom == 'Animalerie');
    final chatsB = e.secteursDu(ref.id).firstWhere((x) => x.nom == 'Chats');
    final croquettes = e.produits.firstWhere((p) => p.nom == 'Croquettes Félix');
    expect(e.estRecu(croquettes), isTrue);
    expect(e.produitsDuSecteur(chatsB), isEmpty, reason: 'les ajouts des autres foyers ne sont plus montrés');
    expect(e.produitsVisibles.contains(croquettes), isFalse);
    expect(e.rayonsVisibles.any((x) => x.nom == 'Animalerie'), isFalse);
    expect(e.apports()['produits'], isEmpty, reason: 'ce qui est reçu ne repart pas');
    e.appliquerApports(const []);
    expect(e.produit(croquettes.id), isNull);
    expect(e.produits.length, nb);

    // Masquer un produit du catalogue commun : ni catalogue ni recherche, et il revient.
    final commun1 = e.produits.firstWhere((p) => !e.estAjoute(p) && e.secteurCatalogue(p.id) != null);
    final sec = e.secteurCatalogue(commun1.id)!;
    e.masquer(commun1, true);
    expect(e.produitsDuSecteur(sec).contains(commun1), isFalse);
    expect(e.produitsVisibles.contains(commun1), isFalse);
    expect(e.produitsMasques, [commun1]);
    e.masquer(commun1, false);
    expect(e.produitsDuSecteur(sec).contains(commun1), isTrue);

    // Renommer et ranger ailleurs un article d'une liste : un nouveau produit, l'ancien reste.
    final l = e.listes.firstWhere((x) => x.lignes.isNotEmpty);
    final g = l.lignes.first;
    final ancien = e.produit(g.produitId)!;
    final autre = e.secteursDu(e.rayonsCatalogue.first.id).last;
    final q = e.remplacerArticle(l, ancien, 'Noix de cajou', autre);
    expect(q.id, isNot(ancien.id));
    expect(e.produit(ancien.id), isNotNull);
    expect(l.lignes.first.produitId, q.id);
    expect(l.lignes.first.quantite, g.quantite);
    expect(e.secteurCatalogue(q.id)?.id, autre.id);
    expect(e.estAjoute(q), isTrue);
    expect([for (final p in e.apports()['produits'] as List) p['nom']], isNot(contains('Noix de cajou')));
    acheter(e, [q]);
    expect([for (final p in e.apports()['produits'] as List) p['nom']], contains('Noix de cajou'));
    expect(e.remplacerArticle(l, q, 'Noix de cajou', autre).id, q.id, reason: 'rien ne change');
  });

  test('nouvelle version du catalogue commun : un produit rangé ailleurs par le foyer y reste', () {
    final e = Etat.instance..enregistrementActif = false;
    e.lire(parLeModele(demo()));
    final p = e.produits.firstWhere((x) => !e.estAjoute(x) && e.secteurCatalogue(x.id) != null);
    final origine = e.secteurCatalogue(p.id)!;
    final r = e.rayon(origine.rayonId)!;
    final ailleurs = e.secteursDu(e.rayonsCatalogue.firstWhere((x) => x.id != r.id).id).first;
    e.placer('', p.id, ailleurs.id);
    e.retenirDeplacement(p);
    // Le catalogue commun remet le produit à sa place d'origine… sauf chez ce foyer.
    final commun = {
      'version': 9999999999999,
      'numero': 3,
      'rayons': [
        {
          'nom': r.nom,
          'secteurs': [
            {
              'nom': origine.nom,
              'taille': 1,
              'produits': [
                {'nom': p.nom, 'taille': 1}
              ]
            }
          ]
        }
      ],
    };
    e.appliquerCatalogueCommun(jsonDecode(jsonEncode(commun)) as Map<String, dynamic>);
    expect(e.secteurCatalogue(p.id)?.id, ailleurs.id);
  });

  test('récapitulatif avant de généraliser : ajouts, retraits, déplacements', () {
    Map<String, dynamic> cat(List<(String, String, List<String>)> l) => {
          'rayons': [
            for (final r in {for (final x in l) x.$1})
              {
                'nom': r,
                'secteurs': [
                  for (final x in l.where((x) => x.$1 == r)) {'nom': x.$2, 'produits': [for (final p in x.$3) {'nom': p}]}
                ]
              }
          ]
        };
    final avant = cat([('Frais', 'Crèmerie', ['Lait', 'Beurre']), ('Épicerie', 'Pâtes', ['Spaghetti'])]);
    final apres = cat([('Frais', 'Crèmerie', ['Lait']), ('Frais', 'Fromages', ['Beurre', 'Comté']), ('Épicerie', 'Pâtes', ['Spaghetti'])]);
    final r = Recapitulatif.entre(avant, apres);
    expect(r.secteursAjoutes, ['Frais › Fromages']);
    expect(r.produitsAjoutes, ['Comté (Frais › Fromages)']);
    expect(r.produitsDeplaces, ['Beurre, vers Frais › Fromages']);
    expect(r.produitsRetires, isEmpty);
    expect(Recapitulatif.entre(avant, avant).vide, isTrue);
  });

  test('éditeur : les ajouts des foyers entrent dans son brouillon ; ce qu\'il retire ne revient plus', () {
    final e = Etat.instance..enregistrementActif = false;
    e.lire(parLeModele(demo()));
    final r = e.ajouterRayonCatalogue('Animalerie')!;
    final chats = e.ajouterSecteurCatalogue(r, 'Chats')!;
    e.enregistrerProduitAjoute(libelle: 'Croquettes', marqueNom: 'Félix', secteur: chats);
    e.enregistrerProduitAjoute(libelle: 'Croquetes', secteur: chats); // une faute de frappe
    acheter(e, [for (final p in e.produits) if (p.nom.startsWith('Croquet')) p]);
    final apportsA = jsonDecode(jsonEncode(e.apports())) as Map<String, dynamic>;
    // (les courses passent aux archives : plus aucune liste ne retient les produits)
    e.listes.removeWhere((l) => l.statut == StatutListe.terminee);

    // L'éditeur reprend les ajouts, retire la faute, publie.
    final b = Brouillon.lire({'rayons': [], 'version': 1});
    expect(b.absorber([apportsA]), greaterThanOrEqualTo(4));
    final ry = b.rayon('Animalerie')!, sc = b.secteur(ry, 'Chats')!;
    expect([for (final p in sc.produits) p.nom], containsAll(['Croquettes Félix', 'Croquetes']));
    b.retirerProduit(sc, b.produitDans(sc, 'Croquetes')!);
    expect(b.absorber([apportsA]), 0, reason: 'ce qui est retiré ne revient pas dans le brouillon');
    final commun = jsonDecode(jsonEncode(b.versJson()..['version'] = 50)) as Map<String, dynamic>;

    // Le foyer A reçoit la correction : la faute disparaît, et n'est plus déposée.
    e.appliquerCatalogueCommun(commun);
    expect(e.produits.any((p) => p.nom == 'Croquetes'), isFalse);
    expect(e.estAjoute(e.produits.firstWhere((p) => p.nom == 'Croquettes Félix')), isFalse, reason: 'au catalogue commun');
    expect(e.apports()['produits'], isEmpty);

    // Un foyer B qui reçoit encore l'ancien dépôt de A ne reprend pas la faute.
    e.lire(parLeModele(demo()));
    e.appliquerCatalogueCommun(commun);
    e.appliquerApports([apportsA]);
    expect(e.produits.any((p) => p.nom == 'Croquetes'), isFalse);
    expect(e.produits.where((p) => p.nom == 'Croquettes Félix'), hasLength(1));
  });

  test('mauvais usages : noms refusés, doublons, plafond, signalements, foyer bloqué', () {
    // E : noms refusés
    for (final n in ['x', 'A' * 41, '1234', 'Promo sur www.arnaque.fr', 'moi@exemple.fr', 'Appelez 06 12 34 56 78',
      'TOMATES GÉANTES', 'Coooooool', 'Gros connard', 'Merde']) {
      expect(Moderation.nomRefuse(n), isNotNull, reason: n);
    }
    for (final n in ['Tomates', 'Chili con carne', 'Yaourts 0 %', 'Lait 1/2 écrémé', 'IGP', 'Œufs x12']) {
      expect(Moderation.nomRefuse(n), isNull, reason: n);
    }
    expect(Moderation.nomRefuse('HARIBO', marque: true), isNull);
    // F : doublons
    expect(Moderation.normaliser('TOMATES Cerises'), Moderation.normaliser('tomate cerise'));
    expect(Moderation.normaliser('Pâtés'), Moderation.normaliser('pate'));
    expect(Moderation.presque('Croquettes', 'Croquetes'), isTrue);
    expect(Moderation.presque('Croquettes', 'Croquettes'), isFalse);
    expect(Moderation.presque('Riz', 'Ris'), isFalse, reason: 'trop court pour juger');

    Map<String, dynamic> lot(String id, List<String> noms, {List<String> signales = const []}) => {
          'id': id,
          'rayons': <String>[],
          'secteurs': <String>[],
          'produits': [for (final n in noms) {'nom': n, 'rayon': 'Épicerie salée', 'secteur': 'Conserves'}],
          'marques': <String, dynamic>{},
          if (signales.isNotEmpty) 'signales': signales,
        };
    // C : plafond
    final gros = lot('gros', [for (var i = 0; i < 301; i++) 'Produit numéro $i']);
    expect(Moderation.filtrer([gros]).ecartes, {'gros'});
    // E et F à la réception
    final f = Moderation.filtrer([lot('a', ['Haricots verts fins', 'Bonbons de www.truc.com', 'Merde en boîte'])]);
    expect([for (final p in f.lots.single['produits'] as List) p['nom']], ['Haricots verts fins']);
    // I : 3 foyers signalent → retiré ; un foyer dont 3 produits le sont → écarté en entier
    final cle = Moderation.cleProduit('Conserves', 'Pâté douteux');
    final f2 = Moderation.filtrer([
      lot('a', ['Pâté douteux', 'Thon']),
      lot('b', [], signales: [cle]),
      lot('c', [], signales: [cle]),
      lot('d', [], signales: [cle]),
    ]);
    expect([for (final p in f2.lots.first['produits'] as List) p['nom']], ['Thon']);
    final cles = [for (final n in ['Un', 'Deux', 'Trois']) Moderation.cleProduit('Conserves', 'Faux $n')];
    final f3 = Moderation.filtrer([
      lot('a', ['Faux Un', 'Faux Deux', 'Faux Trois', 'Thon']),
      for (final x in ['b', 'c', 'd']) lot(x, [], signales: cles),
    ]);
    expect(f3.ecartes, {'a'});
    // B : foyer bloqué par l'éditeur
    expect(Moderation.filtrer([lot('a', ['Thon'])], bloques: {'a'}).lots, isEmpty);

    // Dans le foyer : reçu, puis bloqué → disparaît (sauf s'il sert à une liste) ; signalé → disparaît.
    final e = Etat.instance..enregistrementActif = false;
    e.lire(parLeModele(demo()));
    final ry = e.ajouterRayonCatalogue('Épicerie salée') ?? e.rayonsCatalogue.firstWhere((r) => r.nom == 'Épicerie salée');
    e.ajouterSecteurCatalogue(ry, 'Conserves');
    final recus = [lot('a', ['Sardines au citron', 'Maquereaux au vin blanc', 'Maquereau au vin blanc'])];
    e.appliquerApports(recus);
    expect(e.produits.where((p) => p.nom.startsWith('Maquereau')), hasLength(1), reason: 'doublon au pluriel près');
    final sardines = e.produits.firstWhere((p) => p.nom == 'Sardines au citron');
    expect(e.estRecu(sardines), isTrue);
    e.signalerProduit(sardines);
    expect(e.produit(sardines.id), isNull);
    expect(e.apports()['signales'], [Moderation.cleProduit('Conserves', 'Sardines au citron')]);
    e.appliquerApports(recus);
    expect(e.produits.any((p) => p.nom == 'Sardines au citron'), isFalse, reason: 'signalé, il ne revient pas');
    final maquereaux = e.produits.firstWhere((p) => p.nom.startsWith('Maquereau'));
    e.creerListe(e.magasins.first.id, [LigneListe(produitId: maquereaux.id)]);
    e.appliquerCatalogueCommun({'rayons': [], 'version': 60, 'bloques': ['a']});
    e.appliquerApports(recus);
    expect(e.foyersEcartes, {'a'});
    expect(e.produit(maquereaux.id), isNotNull, reason: 'il sert à une liste');
  });

  test('catalogue commun signé par l\'éditeur : un faux est refusé', () async {
    final graine = await SignatureEditeur.graine('ma phrase de signature');
    final cle = await SignatureEditeur.clePublique(graine);
    final texte = CatalogueCommun.emballer({'rayons': [], 'version': 7});
    final publie = await SignatureEditeur.signer(texte, graine);
    expect(await SignatureEditeur.verifie(publie, cle: cle), isTrue);
    expect(CatalogueCommun.deballer(publie)['version'], 7);
    expect(await SignatureEditeur.verifie(texte, cle: cle), isFalse, reason: 'non signé');
    final faux = await SignatureEditeur.signer(CatalogueCommun.emballer({'rayons': [], 'version': 8}), await SignatureEditeur.graine('autre phrase'));
    expect(await SignatureEditeur.verifie(faux, cle: cle), isFalse, reason: 'signé par un autre');
    final modifie = publie.replaceFirst(texte, CatalogueCommun.emballer({'rayons': [], 'version': 9}));
    expect(await SignatureEditeur.verifie(modifie, cle: cle), isFalse, reason: 'contenu changé');
    expect(await SignatureEditeur.verifie(texte, cle: ''), isTrue, reason: 'sans clé dans l\'application, tout passe');
  });

  test('reprendre tout le catalogue du foyer de l\'éditeur : renommages, ajouts non achetés, déplacements, formats', () {
    final e = Etat.instance..enregistrementActif = false;
    e.lire(demo());
    final b = Brouillon.lire({
      'rayons': [
        {
          'nom': 'Frais',
          'secteurs': [
            {'nom': 'Crèmerie', 'taille': 1, 'produits': [{'nom': 'Lait entier', 'taille': 1}, {'nom': 'Beurre doux', 'taille': 1}]},
            {'nom': 'Charcuterie', 'taille': 1, 'produits': <Map>[]},
          ]
        }
      ],
      'version': 1
    });
    final frais = e.rayonsVisibles.firstWhere((r) => r.nom == 'Frais');
    final cremerie = e.secteursVisibles(frais.id).firstWhere((x) => x.nom == 'Crèmerie');
    final charcuterie = e.secteursVisibles(frais.id).firstWhere((x) => x.nom == 'Charcuterie');
    final kefir = e.creerProduit('Kéfir', secteur: cremerie);
    e.placer('', e.produits.firstWhere((p) => p.nom == 'Beurre doux').id, charcuterie.id);
    final lait = e.produits.firstWhere((p) => p.nom == 'Lait entier');
    e.definirFormats(lait, [e.packagingCompose('2 L', null)!.id]);
    e.renommerRayonCatalogue(frais, 'Produits frais');
    expect(b.reprendreFoyer(e), greaterThan(0));
    expect(b.renommes, [
      {'type': 'rayon', 'ancien': 'Frais', 'nouveau': 'Produits frais'}
    ]);
    final r = b.rayon('Produits frais')!;
    expect(b.produitDans(b.secteur(r, 'Crèmerie')!, kefir.nom), isNotNull, reason: 'ajouté, jamais acheté');
    expect(b.produitDans(b.secteur(r, 'Crèmerie')!, 'Beurre doux'), isNull, reason: 'déplacé');
    expect(b.produitDans(b.secteur(r, 'Charcuterie')!, 'Beurre doux'), isNotNull);
    expect(b.produitDans(b.secteur(r, 'Crèmerie')!, 'Lait entier')!.formats, ['2 L']);
    expect(b.reprendreFoyer(e), 0, reason: 'une seconde fois : rien de plus');
  });

  test('ajout au catalogue commun depuis un texte : titres de secteur, puis produits', () {
    final b = Brouillon.lire(demo()..['rayons'] = [
          {
            'nom': 'Fruits et légumes',
            'secteurs': [
              {'nom': 'Fruits', 'taille': 1, 'produits': [{'nom': 'Pommes', 'taille': 1}]}
            ]
          }
        ]);
    final lu = lireTexteCatalogue(b, 'Fruits :\n- Pommes\n- Kakis\n\nAnimalerie / Chats :\nCroquettes\nlitière\nLitière\n');
    expect(lu.groupes.map((g) => '${g.rayon}/${g.secteur}'), ['Fruits et légumes/Fruits', 'Animalerie/Chats']);
    expect(lu.groupes.first.nouveaux, ['Kakis']);
    expect(lu.groupes.first.connus, ['Pommes']);
    expect(lu.groupes.last.rayonNeuf, isTrue);
    expect(lu.groupes.last.nouveaux, ['Croquettes', 'Litière']);
    expect(ajouterLecture(b, lu), 3);
    expect(b.produit('kakis')?.$2.nom, 'Fruits');
    b.renommerProduit(b.produit('Kakis')!.$3, 'Kaki');
    b.retirerProduit(b.produit('Croquettes')!.$2, b.produit('Croquettes')!.$3);
    final j = b.versJson();
    expect(j['renommes'], [
      {'type': 'produit', 'secteur': 'Fruits', 'ancien': 'Kakis', 'nouveau': 'Kaki'}
    ]);
    expect((j['retires'] as List).single['nom'], 'Croquettes');
    final chats = b.secteur(b.rayon('Animalerie')!, 'Chats')!;
    final chiens = b.ajouterSecteur(b.rayon('Animalerie')!, 'Chiens');
    expect(b.ajouterProduit(chiens, 'Litière'), isTrue, reason: 'même nom, autre secteur');
    expect(b.ajouterProduit(chats, 'litière'), isFalse, reason: 'déjà dans ce secteur');
    expect(lireTexteCatalogue(b, 'Animalerie / Chiens :\nLitière\nOs\n').groupes.single.nouveaux, ['Os']);
    b.retirerSecteur(b.rayon('Animalerie')!, chiens);
  
    // Envoi compressé : le même catalogue une fois relu, bien plus court
    final paquet = CatalogueCommun.emballer(b.versJson());
    expect(paquet, startsWith('gz:'));
    expect(jsonEncode(CatalogueCommun.deballer(paquet)), jsonEncode(b.versJson()));
    expect(CatalogueCommun.deballer(jsonEncode({'version': 1}))['version'], 1, reason: 'ancien format lu aussi');
    // Titre simple inconnu : pas de rayon créé d'office, le rayon est à choisir.
    final l2 = lireTexteCatalogue(b, 'Oiseaux :\nGraines\n');
    expect(l2.groupes.single.rayonAChoisir, isTrue);
    expect(ajouterLecture(b, l2), 0);
    expect(b.rayon('Oiseaux'), isNull);
    l2.groupes.single.rayon = 'Animalerie';
    expect(ajouterLecture(b, l2), 1);
    expect(b.produit('Graines')?.$2.nom, 'Oiseaux');
    // Depuis un rayon : le secteur inconnu y est créé.
    expect(lireTexteCatalogue(b, 'Poissons :\nAquarium\n', rayonDefaut: 'Animalerie').groupes.single.rayon, 'Animalerie');
    // Mots « Rayon » et « Secteur » (07/11/2026, Aristide).
    final l3 = lireTexteCatalogue(b, 'Rayon Bricolage\nVis\nSecteur Colles\nColle forte\nSecteur Fruits\nKiwis\nRayon : Animalerie\nSecteur Chats :\nPâtée\n');
    expect(l3.groupes.map((g) => '${g.rayon}/${g.secteur}'), ['Bricolage/Bricolage', 'Bricolage/Colles', 'Bricolage/Fruits', 'Animalerie/Chats']);
    expect(l3.groupes.first.rayonNeuf, isTrue);
    expect(l3.groupes.last.secteurNeuf, isFalse);
    expect(lireTexteCatalogue(b, 'Secteur Fruits\nKiwis\n').groupes.single.rayon, 'Fruits et légumes');
    expect(lireTexteCatalogue(b, 'Secteur Animalerie / Lapins\nFoin\n').groupes.single.secteur, 'Lapins');
    // Déplacer un secteur, supprimer un rayon non vide.
    b.deplacerSecteur(b.rayon('Animalerie')!, b.secteur(b.rayon('Animalerie')!, 'Oiseaux')!, b.rayon('Fruits et légumes')!);
    expect(b.produit('Graines')?.$1.nom, 'Fruits et légumes');
    b.retirerRayon(b.rayon('Animalerie')!);
    expect(b.rayon('Animalerie'), isNull);
  });

  test('modification simultanée du même objet : la plus récente l\'emporte partout', () {
    final d = demo();
    final a = Stockage.ouvrir(':memory:')..ecrire(parLeModele(d));
    a.horloge = Horloge('A');
    a.toutJournaliser(a.lire());
    final b = Stockage.ouvrir(':memory:')..ecrire(parLeModele(vide(d)));
    b.horloge = Horloge('B');
    b.appliquer(envoi(a, 'A'));
    final da = envoi(a, 'A').last['h'] as String;

    final ja = parLeModele(a.lire());
    ((ja['magasins'] as List).first as Map)['nom'] = 'Nom donné par A';
    a.ecrire(ja);
    final jb = parLeModele(b.lire());
    ((jb['magasins'] as List).first as Map)['nom'] = 'Nom donné par B';
    b.ecrire(jb); // plus tard que A

    final deA = envoi(a, 'A', da), deB = envoi(b, 'B');
    a.appliquer(deB);
    b.appliquer(deA);
    expect(((a.lire()['magasins'] as List).first as Map)['nom'], 'Nom donné par B');
    expect(((b.lire()['magasins'] as List).first as Map)['nom'], 'Nom donné par B');
  });

  test('emplacements replacés avant la connexion : journalisés ensuite, ils partent et l\'emportent chez l\'autre', () {
    final d = demo();
    final a = Stockage.ouvrir(':memory:')..ecrire(parLeModele(d));
    a.horloge = Horloge('A');
    a.toutJournaliser(a.lire());
    final b = Stockage.ouvrir(':memory:')..ecrire(parLeModele(vide(d)));
    b.horloge = Horloge('B');
    b.appliquer(envoi(a, 'A'));
    final da = envoi(a, 'A').last['h'] as String;

    // A, à l'ouverture et avant de se connecter (sans horloge), range un produit ailleurs.
    a.horloge = null;
    final ja = parLeModele(a.lire());
    final e = (ja['emplacements'] as List).first as Map;
    final autre = ((ja['secteurs'] as List).firstWhere((s) => s['id'] != e['secteurId']) as Map)['id'];
    e['secteurId'] = autre;
    a.ecrire(ja);
    a.horloge = Horloge('A', dernier: da);
    expect(envoi(a, 'A', da), isEmpty, reason: 'écrit sans horloge : rien n\'est parti');

    // À la connexion : les emplacements sont journalisés une fois.
    a.toutJournaliser(a.lire(), tables: {'emplacement'});
    final deA = envoi(a, 'A', da);
    expect(deA.map((o) => o['t']).toSet(), {'emplacement'});
    b.appliquer(deA);
    final eb = (b.lire()['emplacements'] as List).cast<Map>().firstWhere((x) => x['produitId'] == e['produitId']);
    expect(eb['secteurId'], autre);
  });

  test('un article ajouté part avec le secteur de son produit : l\'autre appareil le range au même endroit', () {
    final d = demo();
    final a = Stockage.ouvrir(':memory:')..ecrire(parLeModele(d));
    a.horloge = Horloge('A');
    a.toutJournaliser(a.lire());
    final b = Stockage.ouvrir(':memory:')..ecrire(parLeModele(vide(d)));
    b.horloge = Horloge('B');
    b.appliquer(envoi(a, 'A'));
    final da = envoi(a, 'A').last['h'] as String;

    // B range le produit ailleurs, sans que A le sache (rangements divergents).
    final jb = parLeModele(b.lire());
    final dansLaListe = {for (final g in (((jb['listes'] as List).first as Map)['lignes'] as List).cast<Map>()) g['produitId']};
    final e = (jb['emplacements'] as List).cast<Map>().firstWhere((x) => !dansLaListe.contains(x['produitId']));
    final chezA = e['secteurId'];
    e['secteurId'] = ((jb['secteurs'] as List).firstWhere((s) => s['id'] != chezA) as Map)['id'];
    b.horloge = null;
    b.ecrire(jb);
    b.horloge = Horloge('B');

    // A ajoute ce produit à une liste.
    final ja = parLeModele(a.lire());
    final liste = (ja['listes'] as List).first as Map;
    (liste['lignes'] as List).add({'produitId': e['produitId'], 'quantite': 1});
    a.ecrire(parLeModele(ja));
    final deA = envoi(a, 'A', da);
    expect(deA.map((o) => o['t']).toSet(), containsAll(['ligne_liste', 'emplacement']));
    b.appliquer(deA);
    final eb = (b.lire()['emplacements'] as List).cast<Map>().firstWhere((x) => x['produitId'] == e['produitId']);
    expect(eb['secteurId'], chezA);
  });

  test('l\'horloge avance toujours, même après une heure reçue d\'un appareil en avance', () {
    final h = Horloge('X');
    final a = h.suivante();
    final futur = '${(DateTime.now().millisecondsSinceEpoch + 60000).toString().padLeft(15, '0')}-00003-Y';
    h.recevoir(futur);
    final b = h.suivante();
    expect(b.compareTo(a), greaterThan(0));
    expect(b.compareTo(futur), greaterThan(0));
  });

  test('réparation du journal d\'échange : index reconstruits, rien de perdu', () {
    final a = Stockage.ouvrir(':memory:');
    a.ecrire(parLeModele(demo()));
    a.horloge = Horloge('A');
    a.toutJournaliser(a.lire());
    final avant = envoi(a, 'A').length;
    final r = a.reparerJournal();
    expect(r, startsWith('index reconstruits'));
    expect(r, contains('ok'));
    expect(envoi(a, 'A').length, avant, reason: 'rien n\'est renoté : la base et le journal concordent');
  });

  test('base abîmée : toutes les lignes recopiées dans une base neuve', () {
    final dossier = Directory.systemTemp.createTempSync('reparation');
    final a = Stockage.ouvrir('${dossier.path}/abimee.db');
    a.ecrire(parLeModele(demo()));
    expect(a.verifier(), isNull);
    final (n, echecs, pertes) = a.recopierDans('${dossier.path}/neuve.db');
    expect(echecs, isEmpty);
    expect(pertes, isEmpty);
    expect(n, greaterThan(100));
    final b = Stockage.ouvrir('${dossier.path}/neuve.db');
    expect(b.verifier(), isNull);
    expect(jsonEncode(b.lire()), jsonEncode(a.lire()));
    a.fermer();
    b.fermer();
    dossier.deleteSync(recursive: true);
  });

  test('base abîmée dans une table : les lignes lisibles sont recopiées une à une', () {
    final dossier = Directory.systemTemp.createTempSync('reparation');
    final chemin = '${dossier.path}/abimee.db';
    final a = Stockage.ouvrir(chemin);
    a.ecrire(parLeModele(demo()));
    for (var i = 0; i < 600; i++) {
      a.definirReglage('essai_$i', 'x' * 200);
    }
    a.fermer();
    // Page racine de la table parametre : le premier enfant pointe vers une page qui n'existe pas.
    final brut = sqlite3.open(chemin);
    final racine = brut.select("SELECT rootpage FROM sqlite_master WHERE name = 'parametre'").first['rootpage'] as int;
    final taille = brut.select('PRAGMA page_size').first.values.first as int;
    brut.dispose();
    final f = File(chemin).openSync(mode: FileMode.append);
    final debut = (racine - 1) * taille;
    f.setPositionSync(debut);
    final entete = f.readSync(12);
    expect(entete[0], 5, reason: 'page intérieure');
    f.setPositionSync(debut + 12);
    final cellule = f.readSync(2);
    f.setPositionSync(debut + (cellule[0] << 8 | cellule[1]));
    f.writeFromSync([13, 0, 0, 0]);
    f.closeSync();

    final b = Stockage.ouvrir(chemin);
    expect(b.verifier(), isNotNull);
    final (n, echecs, pertes) = b.recopierDans('${dossier.path}/neuve.db');
    expect(echecs, isEmpty);
    expect(pertes.single, startsWith('parametre'));
    final c = Stockage.ouvrir('${dossier.path}/neuve.db');
    expect(c.verifier(), isNull);
    expect(c.reglage('essai_599'), 'x' * 200);
    expect((c.lire()['listes'] as List).length, 4);
    b.fermer();
    c.fermer();
    dossier.deleteSync(recursive: true);
  });

  test('marques = déclinaisons du produit : pas de produit de marque, reprise, partage par l\'usage', () {
    final e = Etat.instance..enregistrementActif = false;
    e.lire(parLeModele(demo()));
    final p = e.produits.firstWhere((x) => !e.estAjoute(x) && e.secteurCatalogue(x.id) != null && x.marqueIds.isEmpty);
    final nb = e.produits.length;
    final l = e.creerListe(e.magasins.first.id, [LigneListe(produitId: p.id)]);
    expect(e.changerMarque(l, p, 'Yaos'), same(p), reason: 'la ligne garde le produit générique');
    expect(e.produits.length, nb, reason: 'aucun produit « ${p.nom} Yaos »');
    expect(e.marque(e.ligne(l, p.id)!.marqueId)?.nom, 'Yaos');
    expect(e.declinaisons(p), ['Yaos']);
    expect(e.marquesProposees(e.ligne(l, p.id), p), contains('Yaos'), reason: 'les marques du produit');
    // « yao » trouve la déclinaison par sa marque.
    expect(chercherMarques([p], 'yao'), [(p, 'Yaos')]);
    e.changerMarque(l, p, null);
    expect(e.ligne(l, p.id)!.marqueId, isNull);

    // Partage : seulement ce qui a été acheté.
    expect(e.declinaisonsAchetees(), isEmpty);
    e.changerMarque(l, p, 'Yaos');
    e.ligne(l, p.id)!.cocheLe = DateTime.now();
    l.statut = StatutListe.terminee;
    final s = e.secteurCatalogue(p.id)!;
    final cle = '${e.rayon(s.rayonId)!.nom}/${s.nom}/${p.nom}';
    final miennes = e.declinaisonsAchetees();
    expect(miennes, {cle: ['Yaos']});

    // Un autre foyer les reçoit : la marque se rattache au même produit, rien n'est créé.
    e.lire(parLeModele(demo()));
    final p2 = e.produits.firstWhere((x) => x.nom == p.nom && e.secteurCatalogue(x.id)?.nom == s.nom);
    final nb2 = e.produits.length;
    expect(e.appliquerDeclinaisons({'autre': jsonDecode(jsonEncode(miennes)) as Map<String, dynamic>}), 1);
    expect(e.declinaisons(p2), ['Yaos']);
    expect(e.produits.length, nb2);
    expect(e.appliquerDeclinaisons({'autre': {cle: ['http://pub.example']}}), 0, reason: 'nom refusé');
    e.foyersBloques.add('bloque');
    expect(e.appliquerDeclinaisons({'bloque': {cle: ['Danone']}}), 0, reason: 'foyer bloqué');

    // Reprise des anciens produits de marque : « X Lactel » ajouté devient X avec Lactel sur ses lignes.
    final ancien = e.creerProduit('${p2.nom} Lactel', secteur: e.secteurCatalogue(p2.id));
    e.ajouterMarque(ancien, 'Lactel');
    final l2 = e.creerListe(e.magasins.first.id, [LigneListe(produitId: ancien.id, quantite: 2)]);
    expect(e.reprendreProduitsDeMarque(), 1);
    expect(e.ligne(l2, ancien.id), isNull);
    expect(e.ligne(l2, p2.id)?.quantite, 2);
    expect(e.marque(e.ligne(l2, p2.id)?.marqueId)?.nom, 'Lactel');
    expect(e.declinaisons(p2), containsAll(['Lactel', 'Yaos']));
    expect(e.produitsVisibles.contains(ancien), isFalse, reason: 'l\'ancien produit est masqué');
    expect(e.reprendreProduitsDeMarque(), 0, reason: 'une seule fois');
  });

  testWidgets('réception en nombre : barre (non bloquante depuis le 30/12/2026) au-delà du seuil, levée après 2 s de calme (10/12/2026)', (t) async {
    {
      final s = Synchro.instance;
      s.noterRafale(recus: 3);
      expect(s.receptionEnNombre, isFalse, reason: 'quelques modifications : rien ne bloque');
      await t.pump(const Duration(seconds: 3));
      s.noterRafale(recus: Synchro.seuilRafale, objets: [
        {'t': 'produit'},
        {'t': 'ligne_liste'},
        {'t': 'ticket'},
      ]);
      expect(s.receptionEnNombre, isTrue);
      expect(s.rafaleDonnees, {'Catalogue', 'Listes'}, reason: '18/12/2026 : catégories montrées, sans nombres');
      await t.pump(const Duration(seconds: 1));
      s.noterRafale(appliques: 5);
      await t.pump(const Duration(milliseconds: 1500));
      expect(s.receptionEnNombre, isTrue, reason: 'la rafale continue');
      await t.pump(const Duration(seconds: 1));
      expect(s.receptionEnNombre, isFalse);
      expect(s.rafaleRecue, 0);
      expect(s.rafaleDonnees, isEmpty);
    }
  });
}
