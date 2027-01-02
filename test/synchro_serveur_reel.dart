// Essai sur le vrai serveur MQTT public (broker.hivemq.com) : l'application (appareil A) partage
// son foyer ; un second appareil simulé (B) le rejoint, reçoit tout, coche un article qui revient à A.
// Lancé par GitHub (étape « Deux appareils sur le vrai serveur MQTT »), pas par « flutter test » seul.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liste_de_courses/donnees/catalogue_commun.dart';
import 'package:liste_de_courses/donnees/chiffrement.dart';
import 'package:liste_de_courses/donnees/modele.dart';
import 'package:liste_de_courses/donnees/stockage.dart';
import 'package:liste_de_courses/donnees/synchro.dart';

void notice(String titre, String texte) => print('::notice title=$titre::$texte');

Future<void> attendre(bool Function() condition, {int secondes = 60}) async {
  final fin = DateTime.now().add(Duration(seconds: secondes));
  while (!condition()) {
    if (DateTime.now().isAfter(fin)) {
      for (final e in Synchro.instance.journal.reversed) {
        print('journal A : ${e.texte}');
      }
      throw TimeoutException('délai dépassé');
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('deux appareils sur broker.hivemq.com', () async {
    final dossier = Directory.systemTemp.createTempSync('synchro');
    final etat = Etat.instance;
    await etat.charger(dossier: dossier);
    final listeA = etat.creerListe(etat.magasins.first.id, [for (final p in etat.produits.take(5)) LigneListe(produitId: p.id)]);
    final s = Synchro.instance;
    await s.demarrer();
    // MQTT_HOTE=localhost MQTT_PORT=1883 : essai sur un serveur local (MQTT_TLS=1 : chiffré, certificat fait sur le PC).
    final env = Platform.environment;
    final serveur = env['MQTT_HOTE'] == null
        ? const ServeurMqtt(hote: 'broker.hivemq.com', utilisateur: '', motDePasse: '')
        : ServeurMqtt(
            hote: env['MQTT_HOTE']!,
            port: int.parse(env['MQTT_PORT'] ?? '1883'),
            tls: env['MQTT_TLS'] == '1',
            utilisateur: env['MQTT_UTILISATEUR'] ?? '',
            motDePasse: env['MQTT_MDP'] ?? '');
    await s.changerServeur(serveur);
    final debut = DateTime.now();
    await s.creerPartage();
    await attendre(() => s.etatReseau == 'connecte', secondes: 30);
    await attendre(() => s.liaisonOk, secondes: 15);
    expect(s.role, 'maitre');
    notice('A connecté', 'code ${s.code}, ${DateTime.now().difference(debut).inMilliseconds} ms');

    // Appareil B : base vide, rejoint avec le code.
    final b = Stockage.ouvrir('${dossier.path}/b.db');
    final demo = jsonDecode(File('assets/donnees_maquette.json').readAsStringSync()) as Map<String, dynamic>;
    b.ecrire({
      'foyer': {'id': 'f-B', 'nom': 'Mon foyer', 'dateCreation': '2026-10-23'},
      'membres': [
        {'id': 'm-B', 'nomAffiche': 'Bob', 'role': 'membre', 'moi': true}
      ],
      'invitation': {'code': 'ABCDEF', 'expiration': '2026-10-30'},
      'parametres': {...(demo['parametres'] as Map), 'options': {'formats': 1, 'typesPackaging': <String>[]}},
      'typesPromotion': demo['typesPromotion'],
      for (final c in ['magasins', 'rayons', 'secteurs', 'marques', 'packagings', 'produits', 'emplacements', 'parcours', 'listes', 'historique', 'tickets'])
        c: <dynamic>[],
    });
    b.horloge = Horloge('NOEUDB');
    final base = 'ldc/${s.code}';
    final tb = TransportChiffre(TransportMqtt(serveur), s.code!);
    var recusB = 0;
    tb.messages.listen((m) {
      if (!m.$1.startsWith('$base/modifs/')) return;
      final j = jsonDecode(m.$2) as Map;
      if (j['de'] == 'NOEUDB' || (j['pour'] != null && j['pour'] != 'NOEUDB')) return;
      recusB += b.appliquer([for (final o in j['objets'] as List) Map<String, dynamic>.from(o as Map)]);
    });
    final connecteB = Completer<void>();
    tb.etats.listen((e) {
      if (e == 'connecte' && !connecteB.isCompleted) connecteB.complete();
    });
    await tb.connecter(identifiant: 'ldc-essai-B-${s.code}', sujetTestament: '$base/presence/NOEUDB', testament: '{}', abonnement: '$base/#');
    await connecteB.future.timeout(const Duration(seconds: 30));
    final t0 = DateTime.now();
    tb.publier('$base/bonjour', jsonEncode({'de': 'NOEUDB', 'nom': 'Bob · essai', 'connus': {}}));
    final attendus = etat.produits.length;
    await attendre(() => (b.lire()['produits'] as List).length >= attendus, secondes: 90);
    final jb = b.lire();
    notice('B a reçu le foyer',
        '$recusB objets en ${DateTime.now().difference(t0).inMilliseconds} ms : ${(jb['produits'] as List).length} produits, '
        '${(jb['listes'] as List).length} listes, ${b.nbEnAttente} en attente');
    expect(b.nbEnAttente, 0);

    // B coche le premier article de la liste : A le voit.
    final liste = (jb['listes'] as List).firstWhere((l) => l['id'] == listeA.id) as Map;
    final ligne = (liste['lignes'] as List).first as Map;
    ligne['coche'] = {'par': 'm-B', 'le': '2026-10-23T10:00:00'};
    b.ecrire(jb);
    final dernierA = etat.stockageFoyer!.objetsDe(s.noeud, '').last['h'] as String;
    final t1 = DateTime.now();
    tb.publier('$base/modifs/NOEUDB', jsonEncode({'de': 'NOEUDB', 'objets': b.objetsDe('NOEUDB', '')}));
    await attendre(() => etat.liste(listeA.id)!.lignes.any((g) => g.produitId == ligne['produitId'] && g.cocheLe != null), secondes: 30);
    notice('Coche de B reçue par A', '${DateTime.now().difference(t1).inMilliseconds} ms');
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(etat.stockageFoyer!.objetsDe(s.noeud, dernierA), isEmpty, reason: 'A ne renvoie pas ce qu\'il a reçu');

    // A ajoute un article : B le reçoit.
    final t2 = DateTime.now();
    etat.ajouterLigne(etat.liste(listeA.id)!, etat.produits[10].id);
    await attendre(() {
      final l = (b.lire()['listes'] as List).firstWhere((l) => l['id'] == listeA.id) as Map;
      return (l['lignes'] as List).any((g) => g['produitId'] == etat.produits[10].id);
    }, secondes: 30);
    notice('Ajout de A reçu par B', '${DateTime.now().difference(t2).inMilliseconds} ms');

    // A supprime la liste (elle part dans la corbeille) : elle disparaît chez B.
    final t3 = DateTime.now();
    etat.supprimer(etat.liste(listeA.id)!);
    await attendre(() => !(b.lire()['listes'] as List).any((l) => l['id'] == listeA.id), secondes: 30);
    notice('Suppression de A reçue par B', '${DateTime.now().difference(t3).inMilliseconds} ms');

    await tb.fermer();

    // État gardé sur le serveur : un appareil C qui arrive sans rien demander (aucun « bonjour ») reçoit
    // tout le foyer par les messages retenus, comme si tous les autres étaient fermés.
    await attendre(() => s.journal.any((e) => e.texte.startsWith('État complet gardé sur le serveur')), secondes: 60);
    final c = Stockage.ouvrir('${dossier.path}/c.db');
    c.ecrire({...b.lire(), 'produits': <dynamic>[], 'listes': <dynamic>[], 'emplacements': <dynamic>[]});
    c.horloge = Horloge('NOEUDC');
    final tc = TransportChiffre(TransportMqtt(serveur), s.code!);
    var partsC = 0;
    tc.messages.listen((m) {
      if (!m.$1.startsWith('$base/etat/') || m.$2.isEmpty) return;
      partsC++;
      final j = CatalogueCommun.deballer(m.$2);
      c.appliquer([for (final o in j['objets'] as List) Map<String, dynamic>.from(o as Map)]);
    });
    final t4 = DateTime.now();
    await tc.connecter(identifiant: 'ldc-essai-C-${s.code}', sujetTestament: '$base/presence/NOEUDC', testament: '{}', abonnement: '$base/#');
    await attendre(() => (c.lire()['produits'] as List).length >= attendus, secondes: 60);
    notice('C a reçu l\'état gardé sur le serveur',
        '$partsC parts en ${DateTime.now().difference(t4).inMilliseconds} ms : ${(c.lire()['produits'] as List).length} produits');
    await tc.fermer();

    // Chiffrement : un client qui connaît le mot de passe du serveur mais pas le code ne lit rien.
    final espion = TransportMqtt(serveur);
    final vus = <(String, String)>[];
    espion.messages.listen(vus.add);
    final pretE = Completer<void>();
    espion.etats.listen((e) {
      if (e == 'connecte' && !pretE.isCompleted) pretE.complete();
    });
    await espion.connecter(identifiant: 'ldc-essai-E-${s.code}', sujetTestament: 'ldc/verif', testament: '', abonnement: '${sujetFoyer(s.code!)}/#');
    await pretE.future.timeout(const Duration(seconds: 30));
    await Future<void>.delayed(const Duration(seconds: 3));
    final pleins = [for (final v in vus) if (v.$2.isNotEmpty) v];
    expect(pleins, isNotEmpty, reason: 'l\'état du foyer est bien sur le serveur');
    expect(pleins.every((v) => v.$2.startsWith('chf:') && !v.$1.contains(s.code!)), isTrue, reason: 'tout est chiffré, le code n\'apparaît pas');
    notice('Chiffrement', '${pleins.length} messages retenus, tous chiffrés');
    await espion.fermer();
    // 30/12/2026 : ce que l'application a fait passer par le serveur.
    notice('Messages envoyés par A', s.resumeCompteurs(s.envoisParGenre));
    notice('Messages reçus par A', s.resumeCompteurs(s.receptionsParGenre));
    await s.arreterPartage();
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('l\'application rejoint un foyer existant', () async {
    final dossier = Directory.systemTemp.createTempSync('synchro2');
    final etat = Etat.instance;
    final s = Synchro.instance;
    final env = Platform.environment;
    final serveur = env['MQTT_HOTE'] == null
        ? const ServeurMqtt(hote: 'broker.hivemq.com', utilisateur: '', motDePasse: '')
        : ServeurMqtt(
            hote: env['MQTT_HOTE']!,
            port: int.parse(env['MQTT_PORT'] ?? '1883'),
            tls: env['MQTT_TLS'] == '1',
            utilisateur: env['MQTT_UTILISATEUR'] ?? '',
            motDePasse: env['MQTT_MDP'] ?? '');
    // Appareil A : le foyer de démonstration, déjà partagé ; il répond aux « bonjour ».
    final a = Stockage.ouvrir('${dossier.path}/a.db');
    final demo = jsonDecode(File('assets/donnees_maquette.json').readAsStringSync()) as Map<String, dynamic>;
    a.ecrire(demo);
    a.horloge = Horloge('NOEUDA');
    a.toutJournaliser(a.lire());
    final code = 'ESSAI${DateTime.now().millisecondsSinceEpoch % 100000}'.padRight(10, 'X');
    final base = 'ldc/$code';
    final ta = TransportChiffre(TransportMqtt(serveur), code);
    ta.messages.listen((m) {
      if (m.$1.contains('/etat/') || m.$2.isEmpty) return;
      if (!m.$2.startsWith('{')) return; // message d'un autre foyer (serveur d'essai local), non déchiffré
      final j = jsonDecode(m.$2) as Map;
      if (j['de'] == 'NOEUDA') return;
      if (m.$1 == '$base/bonjour') {
        ta.publier('$base/modifs/NOEUDA', jsonEncode({'de': 'NOEUDA', 'pour': j['de'], 'objets': a.objetsDe('NOEUDA', '')}));
      } else if (m.$1.startsWith('$base/modifs/')) {
        a.appliquer([for (final o in j['objets'] as List) Map<String, dynamic>.from(o as Map)]);
      }
    });
    final pret = Completer<void>();
    ta.etats.listen((e) {
      if (e == 'connecte' && !pret.isCompleted) pret.complete();
    });
    await ta.connecter(identifiant: 'ldc-essai-A-$code', sujetTestament: '$base/presence/NOEUDA', testament: '{}', abonnement: '$base/#');
    await pret.future.timeout(const Duration(seconds: 30));

    // L'application rejoint avec le code seul, puis la personne choisit son nom dans la liste des membres.
    final nom = ((demo['membres'] as List)[1] as Map)['nomAffiche'] as String;
    final t0 = DateTime.now();
    await s.rejoindre(code, '');
    await attendre(() => etat.produits.length == (demo['produits'] as List).length && etat.listes.isNotEmpty && etat.quiSuisJe);
    etat.devenir(etat.membres.firstWhere((m) => m.nomAffiche == nom));
    notice('Foyer rejoint', '${DateTime.now().difference(t0).inMilliseconds} ms : ${etat.produits.length} produits, '
        '${etat.listes.length} listes, ${etat.membres.length} membres, moi = ${etat.moi.nomAffiche}');
    expect(etat.moi.nomAffiche, nom);
    expect(etat.moi.id, ((demo['membres'] as List)[1] as Map)['id'], reason: 'le membre existant est repris');
    expect(etat.membresVisibles.length, (demo['membres'] as List).length, reason: 'l\'appareil provisoire est retiré');
    expect(dossier.listSync().isNotEmpty, isTrue);

    // A supprime une liste après coup : elle disparaît de l'application.
    final ja = a.lire();
    final partie = (ja['listes'] as List).first as Map;
    final avantA = a.objetsDe('NOEUDA', '').last['h'] as String;
    (ja['listes'] as List).remove(partie);
    a.ecrire(ja);
    final t1 = DateTime.now();
    ta.publier('$base/modifs/NOEUDA', jsonEncode({'de': 'NOEUDA', 'objets': a.objetsDe('NOEUDA', avantA)}));
    await attendre(() => etat.liste(partie['id'] as String) == null, secondes: 30);
    notice('Suppression reçue par l\'application', '${DateTime.now().difference(t1).inMilliseconds} ms');
    await ta.fermer();
    await s.arreterPartage();
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('30/12/2026 : à l\'ouverture, seules les parts de l\'état qui ont changé sont reçues (sommaire)', () async {
    final dossier = Directory.systemTemp.createTempSync('synchro3');
    final etat = Etat.instance;
    final s = Synchro.instance;
    final env = Platform.environment;
    final serveur = env['MQTT_HOTE'] == null
        ? const ServeurMqtt(hote: 'broker.hivemq.com', utilisateur: '', motDePasse: '')
        : ServeurMqtt(
            hote: env['MQTT_HOTE']!,
            port: int.parse(env['MQTT_PORT'] ?? '1883'),
            tls: env['MQTT_TLS'] == '1',
            utilisateur: env['MQTT_UTILISATEUR'] ?? '',
            motDePasse: env['MQTT_MDP'] ?? '');
    // Appareil A, fermé : il n'a laissé sur le serveur que sa présence, son état en parts et son sommaire.
    // Il ne répond à aucun « bonjour ».
    final a = Stockage.ouvrir('${dossier.path}/a.db');
    final demo = jsonDecode(File('assets/donnees_maquette.json').readAsStringSync()) as Map<String, dynamic>;
    a.ecrire(demo);
    a.horloge = Horloge('NOEUDA');
    a.toutJournaliser(a.lire());
    final code = 'SOMM${DateTime.now().millisecondsSinceEpoch % 100000}'.padRight(10, 'Y');
    final base = 'ldc/$code';
    final ta = TransportChiffre(TransportMqtt(serveur), code);
    final pret = Completer<void>();
    ta.etats.listen((e) {
      if (e == 'connecte' && !pret.isCompleted) pret.complete();
    });
    await ta.connecter(identifiant: 'ldc-essai-SA-$code', sujetTestament: '$base/presence/NOEUDA', testament: '{}', abonnement: '$base/rien');
    await pret.future.timeout(const Duration(seconds: 30));
    final parPart = <int, List<Map<String, Object?>>>{};
    final sommaire = <String, List<Object>>{};
    for (final o in a.objetsDe('NOEUDA', '')) {
      final p = Synchro.partDe(o['t'] as String, o['k'] as String);
      (parPart[p] ??= []).add(o);
      sommaire['$p'] = [o['h'] as String, (sommaire['$p']?[1] as int? ?? 0) + 1];
    }
    ta.publier('$base/presence/NOEUDA',
        jsonEncode({'de': 'NOEUDA', 'nom': 'A · essai', 'enLigne': false, 'heure': DateTime.now().millisecondsSinceEpoch}),
        retenu: true);
    for (final e in parPart.entries) {
      ta.publier('$base/etat/NOEUDA/${e.key}', CatalogueCommun.emballer({'de': 'NOEUDA', 'objets': e.value}), retenu: true);
    }
    ta.publier('$base/sommaire/NOEUDA', jsonEncode({'de': 'NOEUDA', 'parts': sommaire}), retenu: true);
    await Future<void>.delayed(const Duration(seconds: 4)); // le temps que le serveur ait tout reçu
    await ta.fermer();

    int etatsRecus() => s.receptionsParGenre['etat']?.$1 ?? 0;
    final avant = etatsRecus();
    final t0 = DateTime.now();
    await s.rejoindre(code, '');
    await attendre(() => etat.produits.length == (demo['produits'] as List).length && etat.listes.isNotEmpty, secondes: 60);
    final recus = etatsRecus() - avant;
    notice('Rejoint par le sommaire', '${DateTime.now().difference(t0).inMilliseconds} ms : $recus parts reçues sur ${parPart.length}, '
        '${etat.produits.length} produits');
    expect(recus, parPart.length, reason: 'chaque part une fois');

    // Fermeture puis réouverture : rien n'a changé, aucune part n'est reçue.
    await s.deconnecterPourEssai();
    final avant2 = etatsRecus();
    await s.reprendreAvecCode(code);
    await attendre(() => s.etatReseau == 'connecte', secondes: 30);
    await Future<void>.delayed(const Duration(seconds: 5));
    notice('Réouverture', '${etatsRecus() - avant2} parts reçues ; reçus : ${s.resumeCompteurs(s.receptionsParGenre)}');
    expect(etatsRecus() - avant2, 0, reason: 'rien de nouveau : l\'état n\'est pas reçu une seconde fois');

    // 02/01/2027 : coupure, A modifie une quantité pendant ce temps ; à la reprise, la session gardée par le
    // serveur apporte la modification, une fois : ni état gardé, ni « bonjour ».
    await s.deconnecterPourEssai();
    final dernier = a.objetsDe('NOEUDA', '').map((o) => o['h'] as String).reduce((x, y) => x.compareTo(y) > 0 ? x : y);
    final ja = a.lire();
    final ligne = ((ja['listes'] as List).first as Map)['lignes'] as List;
    (ligne.first as Map)['quantite'] = 42;
    a.ecrire(ja);
    final modif = a.objetsDe('NOEUDA', dernier);
    expect(modif, isNotEmpty);
    final tb = TransportChiffre(TransportMqtt(serveur), code);
    final pret2 = Completer<void>();
    tb.etats.listen((e) {
      if (e == 'connecte' && !pret2.isCompleted) pret2.complete();
    });
    await tb.connecter(identifiant: 'ldc-essai-SB-$code', sujetTestament: '$base/presence/NOEUDA', testament: '{}', abonnement: '$base/rien');
    await pret2.future.timeout(const Duration(seconds: 30));
    tb.publier('$base/modifs/NOEUDA', jsonEncode({'de': 'NOEUDA', 'pour': null, 'objets': modif}));
    await Future<void>.delayed(const Duration(seconds: 3));
    await tb.fermer();
    final avant3 = etatsRecus(), bonjours = s.envoisParGenre['bonjour']?.$1 ?? 0;
    await s.reprendreAvecCode(code);
    await attendre(
        () => etat.listes.any((l) => l.lignes.any((g) => g.quantite == 42)), secondes: 30);
    await Future<void>.delayed(const Duration(seconds: 3));
    notice('Reprise avec session', 'reçus : ${s.resumeCompteurs(s.receptionsParGenre)}');
    expect(s.journal.any((e) => e.texte.startsWith('Session retrouvée')), isTrue);
    expect(etatsRecus() - avant3, 0);
    expect(s.envoisParGenre['bonjour']?.$1 ?? 0, bonjours, reason: 'pas de « bonjour » : la session suffit');
    await s.arreterPartage();
  }, timeout: const Timeout(Duration(minutes: 4)));
}
