// Partage du foyer entre appareils : chaque appareil garde sa base locale (stockage.dart) et
// les modifications circulent par un serveur MQTT (QoS 1, session persistante).
//
// Canaux, sous « ldc/<code de partage>/ » :
//   presence/<appareil>  en ligne / hors ligne (retenu, testament MQTT)
//   modifs/<appareil>    lots d'objets modifiés (une ligne de table = un objet)
//   bonjour              à la connexion : « voici ce que je connais déjà » ; les autres renvoient le reste
//
// Chaque objet porte une horloge hybride (heure + compteur + appareil) : en cas de modifications
// simultanées du même objet, la plus récente l'emporte, sur tous les appareils.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart';

import 'catalogue_commun.dart' show CatalogueCommun;
import 'reparation.dart' show homonymesCatalogue, CorrectionHomonymes;
import 'chiffrement.dart';
import 'client_mqtt.dart';
import 'notifications_telephone.dart';
import 'modele.dart';
import 'sauvegarde.dart';
import 'stockage.dart';
import 'version.dart';

/// Horloge hybride : « heure en ms (15 chiffres) - compteur (5 chiffres) - appareil ».
/// Les chaînes se comparent dans l'ordre des événements, même si les montres des appareils diffèrent.
class Horloge {
  Horloge(this.noeud, {String dernier = ''}) {
    if (dernier.length > 21) recevoir(dernier);
  }
  final String noeud;
  int _ms = 0, _n = 0;

  String suivante() {
    final m = DateTime.now().millisecondsSinceEpoch;
    if (m > _ms) {
      _ms = m;
      _n = 0;
    } else {
      _n++;
    }
    return '${_ms.toString().padLeft(15, '0')}-${_n.toString().padLeft(5, '0')}-$noeud';
  }

  /// Une modification reçue d'ailleurs : les suivantes d'ici seront plus récentes.
  void recevoir(String hlc) {
    final m = int.tryParse(hlc.substring(0, 15)) ?? 0, n = int.tryParse(hlc.substring(16, 21)) ?? 0;
    if (m > _ms || (m == _ms && n > _n)) {
      _ms = m;
      _n = n;
    }
  }
}

/// Serveur MQTT ; par défaut celui du projet, dont l'identifiant est fourni à la compilation
/// (secrets GitHub MQTT_UTILISATEUR et MQTT_MOT_DE_PASSE, jamais écrits dans le dépôt).
class ServeurMqtt {
  const ServeurMqtt(
      {this.hote = hoteDefaut,
      this.port = portDefaut,
      this.tls = true,
      this.utilisateur = utilisateurDefaut,
      this.motDePasse = motDePasseDefaut,
      this.empreinte = ''});
  static const hoteDefaut = String.fromEnvironment('MQTT_HOTE', defaultValue: 'w041270a.ala.us-east-1.emqxsl.com');
  static const portDefaut = int.fromEnvironment('MQTT_PORT', defaultValue: 8883);
  static const utilisateurDefaut = String.fromEnvironment('MQTT_UTILISATEUR');
  static const motDePasseDefaut = String.fromEnvironment('MQTT_MOT_DE_PASSE');

  /// Serveurs abandonnés : un réglage qui les nomme encore est ignoré (06/11/2026, passage au serveur OVH).
  static const anciensHotes = {'w041270a.ala.us-east-1.emqxsl.com'};

  /// Vrai si l'application a reçu l'identifiant du serveur à la compilation.
  static bool get identifiantIntegre => utilisateurDefaut.isNotEmpty;

  /// Réglages saisis à la main (dépannage) : sinon le serveur imposé.
  bool get parDefaut => hote == hoteDefaut && port == portDefaut && utilisateur == utilisateurDefaut;
  final String hote;
  final int port;
  final bool tls;
  final String utilisateur, motDePasse;

  /// Certificat non signé par une autorité (Mosquitto sur le PC) : empreinte SHA-256 acceptée à la
  /// première connexion. Un autre certificat est ensuite refusé tant que l'utilisateur ne l'a pas accepté.
  final String empreinte;

  /// Les 16 premiers chiffres de l'empreinte, comme Verifier-serveur-MQTT.exe les affiche.
  static String empreinteCourte(String hex) =>
      hex.length < 16 ? hex : [for (var i = 0; i < 16; i += 4) hex.substring(i, i + 4).toUpperCase()].join(' ');
}

/// Le réseau, isolé pour pouvoir essayer la synchronisation sans serveur.
abstract class Transport {
  Stream<(String sujet, String contenu)> get messages;
  Stream<String> get etats; // 'connecte', 'deconnecte', 'connexion', ou un message d'erreur
  bool get connecte;

  /// 02/01/2027 : le serveur a retrouvé la session gardée de cet appareil (messages manqués mis de côté).
  bool get sessionRetrouvee;
  Future<void> connecter({
    required String identifiant,
    required String sujetTestament,
    required String testament,
    required String abonnement,
  });
  void publier(String sujet, String contenu, {bool retenu = false});

  /// Un abonnement de plus, sur une liaison déjà ouverte (images des recettes, 20/11/2026).
  void abonner(String sujet);

  /// Fin d'un abonnement (30/12/2026 : paquets de l'état gardé sur le serveur, reçus seulement au besoin).
  void desabonner(String sujet);
  Future<void> fermer();
}

class Evenement {
  Evenement(this.texte, {this.erreur = false}) : t = DateTime.now();
  final DateTime t;
  final String texte;
  final bool erreur;
}

class Appareil {
  Appareil(this.id);
  final String id;
  String nom = '?';
  bool enLigne = false;

  /// Membre du foyer qui utilise cet appareil, son système (Windows, Android, Web) et la version.
  String? membreId, plateforme, version;

  /// Dernière connexion connue.
  DateTime? vu;

  /// Avance de son horloge sur la nôtre, en secondes (annoncée avec sa présence).
  int? decalage;
}

class Synchro extends ChangeNotifier {
  Synchro._();
  static final Synchro instance = Synchro._();

  /// Remplaçable dans les essais.
  Transport Function(ServeurMqtt) fabrique = TransportMqtt.new;

  static const tailleLot = 300;

  Etat get _etat => Etat.instance;
  Stockage? get _base => _etat.stockageFoyer;

  Transport? _transport;
  final _abonnements = <StreamSubscription>[];
  Timer? _envoiDiffere, _receptionDifferee;
  final _recus = <Map<String, dynamic>>[];
  bool _envoiEnCours = false, _envoiARefaire = false;

  /// 'arrete', 'connexion', 'connecte', 'deconnecte'.
  String etatReseau = 'arrete';

  /// Vrai quand un message de contrôle envoyé au serveur est bien revenu (échange réel, pas seulement
  /// la connexion) ; vérifié à la connexion puis toutes les 30 s.
  bool liaisonOk = false;
  DateTime? derniereVerification;
  int? dureeVerification; // aller-retour en ms
  Timer? _controle, _delaiControle;
  int _envoiControle = 0;
  String? derniereErreur;

  /// Empreinte d'un certificat refusé parce qu'il diffère de celui accepté au départ.
  String? certificatRefuse;
  /// Des modifications partent ou arrivent en ce moment (le point vert clignote).
  bool enEchange = false;
  Timer? _finEchange;

  void _marquerEchange() {
    _finEchange?.cancel();
    if (!enEchange) {
      enEchange = true;
      notifyListeners();
    }
    _finEchange = Timer(const Duration(seconds: 2), () {
      enEchange = false;
      notifyListeners();
    });
  }

  /// Appareils vus d'un membre du foyer (sa présence l'indique ; avant le 26/10/2026, d'après son nom).
  List<Appareil> appareilsDe(Membre m) => [
        for (final a in appareils.values)
          if (a.membreId == m.id || (a.membreId == null && a.nom.split(' · ').first == m.nomAffiche)) a
      ];

  /// Nom affiché d'un appareil : le nom actuel de son membre (il a pu être renommé), puis son système.
  String nomDe(Appareil a) {
    final m = _etat.membre(a.membreId);
    if (m == null) return a.nom;
    return '${m.nomAffiche} · ${a.plateforme ?? a.nom.split(' · ').last}';
  }

  /// « exe », « apk » ou « web » selon le système, suivi de la version.
  static String libelleVersion(String? plateforme, String? version) {
    final p = switch (plateforme) { 'Windows' => 'exe', 'Android' => 'apk', 'Web' => 'web', null => '?', _ => plateforme };
    return version == null ? p : '$p $version';
  }

  /// Cet appareil : « apk 0.6.0 ».
  String get maVersion => libelleVersion(nomSysteme, versionApplication);

    /// Autres appareils du foyer connectés en ce moment.
  int get autresEnLigne => appareils.values.where((a) => a.enLigne).length;

  /// Couleur du point de l'icône : blanc (pas de partage), rouge (pas de serveur ou de réseau),
  /// orange (aucun autre appareil connecté), vert (synchronisé avec au moins un autre appareil).
  String get pastille => !actif
      ? 'blanc'
      : !liaisonOk
          ? 'rouge'
          : autresEnLigne == 0
              ? 'orange'
              : 'vert';

  final journal = <Evenement>[];
  final appareils = <String, Appareil>{};
  int envoyes = 0, recus = 0;

  // ------------------------------------------------------------ Réglages (base du foyer)

  String? _reglage(String cle) => _base?.reglage('synchro_$cle');
  void _definir(String cle, String valeur) => _base?.definirReglage('synchro_$cle', valeur);

  String? get code => _reglage('code');

  /// 'maitre' : appareil qui a créé le partage ; 'esclave' : appareil qui l'a rejoint.
  /// « maitre » sur l'appareil qui a créé le partage, « esclave » sur ceux qui l'ont rejoint.
  /// Un partage créé avant que le rôle soit noté : l'appareil qui a envoyé la fiche du foyer est le maître.
  String? get role {
    final r = _reglage('role');
    if (r != null || !actif) return r;
    final auteur = _base?.auteurFoyer();
    if (auteur == null || noeud.isEmpty) return null;
    final deduit = auteur == noeud ? 'maitre' : 'esclave';
    _definir('role', deduit);
    return deduit;
  }
  bool get actif => code != null;

  /// 'seul' : pas de synchronisation ; 'foyer' : données partagées ; '' : pas encore choisi
  /// (écran d'accueil du premier lancement). Sans base (essais), 'foyer'.
  String get mode {
    if (_base == null) return 'foyer';
    return _reglage('mode') ?? (actif ? 'foyer' : '');
  }

  /// Le partage s'est arrêté sans que cet appareil le demande : 'code' (code régénéré par
  /// l'administrateur) ou 'radie' (membre radié). Il faut saisir le code de partage pour revenir.
  String? get suspendu => _reglage('suspendu');

  String get noeud => _reglage('noeud') ?? '';

  /// Tout l'état de l'appareil est redéposé une fois quand cette marque change : chiffrement (« chf/ »,
  /// 01/11/2026), puis serveur (06/11/2026 : le nouveau serveur ne connaît pas l'état gardé sur l'ancien).
  String get _marqueEtat => 'chf/${serveur.hote}/$code/$noeud';

  ServeurMqtt get serveur {
    var hote = _reglage('hote') ?? '';
    // Ancien serveur EMQX saisi à la main (avant le serveur OVH du 06/11/2026) : remplacé par le serveur imposé.
    if (ServeurMqtt.anciensHotes.contains(hote) && hote != ServeurMqtt.hoteDefaut) hote = '';
    // Serveur imposé, sauf réglage de dépannage (« Avancé ») ou ancien serveur saisi à la main.
    if (hote.isEmpty) return ServeurMqtt(empreinte: _reglage('empreinte') ?? '');
    final u = _reglage('utilisateur') ?? '';
    final memeServeur = hote == ServeurMqtt.hoteDefaut;
    return ServeurMqtt(
      hote: hote,
      port: int.tryParse(_reglage('port') ?? '') ?? 8883,
      tls: _reglage('tls') != '0',
      utilisateur: u.isEmpty && memeServeur ? ServeurMqtt.utilisateurDefaut : u,
      motDePasse: u.isEmpty && memeServeur ? ServeurMqtt.motDePasseDefaut : (_reglage('mdp') ?? ''),
      empreinte: _reglage('empreinte') ?? '',
    );
  }

  /// Revient au serveur imposé (efface les réglages de dépannage).
  Future<void> serveurParDefaut() async {
    for (final c in ['hote', 'port', 'tls', 'utilisateur', 'mdp', 'empreinte']) {
      _base?.effacerReglage('synchro_$c');
    }
    certificatRefuse = null;
    if (actif) {
      await _deconnecter();
      await _connecter();
    }
    notifyListeners();
  }

  String get _sujet => 'ldc/$code';
  String get nomAppareil {
    return '${_etat.moi.nomAffiche} · $nomSysteme';
  }

  int get enAttente => _base?.nbEnAttente ?? 0;

  // ------------------------------------------------------------ Démarrage et arrêt

  /// Au lancement de l'application : reprend le partage s'il est en place.
  Future<void> demarrer() async {
    _etat.surEnregistrement = signaler;
    if (actif) {
      ouverture = MiseAJourOuverture();
      _dernierEtatRecu = DateTime.now();
      _suiviOuverture = Timer.periodic(const Duration(milliseconds: 300), (_) => _suivreOuverture());
      await _connecter();
    }
  }

  // ------------------------------------------------------------ Mise à jour à l'ouverture (30/10/2026)

  /// Étapes de la mise à jour faite à l'ouverture de l'application, montrées dans une fenêtre.
  MiseAJourOuverture? ouverture;
  Timer? _suiviOuverture;
  DateTime _dernierEtatRecu = DateTime.now();

  /// Avancement de la mise à jour d'ouverture, de 0 à 1, pour la barre du bandeau haut : la connexion
  /// (jusqu'à 40 %), puis les 2 s de calme qui en marquent la fin (01/11/2026, Aristide).
  double get progresOuverture {
    final o = ouverture;
    if (o == null || o.finie) return 1;
    final maintenant = DateTime.now();
    if (o.etape == 0) return 0.4 * (maintenant.difference(o.debut).inMilliseconds / 2000).clamp(0.0, 0.95);
    return 0.4 + 0.6 * (maintenant.difference(_dernierEtatRecu).inMilliseconds / 2000).clamp(0.0, 0.98);
  }

  void _suivreOuverture() {
    final o = ouverture;
    if (o == null || o.finie) {
      _suiviOuverture?.cancel();
      return;
    }
    final maintenant = DateTime.now();
    final avant = o.etape;
    if (o.etape == 0) {
      if (etatReseau == 'connecte') {
        o.etape = 1;
        _dernierEtatRecu = maintenant;
      } else if (maintenant.difference(o.debut).inSeconds >= 15) {
        o
          ..horsLigne = true
          ..etape = 2;
      }
    } else if (o.etape == 1) {
      // L'état gardé sur le serveur arrive dès l'abonnement : fini quand plus rien n'arrive depuis 2 s.
      final calme = maintenant.difference(_dernierEtatRecu).inMilliseconds > 2000 && _recus.isEmpty && _receptionDifferee == null;
      if (calme || maintenant.difference(o.debut).inSeconds >= 45) o.etape = 2;
    }
    if (o.etape != avant) {
      if (o.finie) o.fin = maintenant;
      notifyListeners();
    }
  }

  /// Premier appareil : crée le code de partage et prépare l'envoi de tout le foyer.
  Future<void> creerPartage() async {
    final base = _base;
    if (base == null) return;
    base.viderJournal();
    base.effacerReglage('synchro_envoi');
    _definir('code', _tirer(10));
    _definir('role', 'maitre');
    _definir('noeud', _tirer(12));
    base.horloge = Horloge(noeud);
    base.toutJournaliser(base.lire());
    _noter('Partage créé : code ${code!}');
    await _connecter();
  }

  /// Autre appareil : remplace les données de cet appareil par celles du foyer qui partage [codePartage].
  /// Les produits ajoutés et les listes non terminées de cet appareil sont gardés et ajoutés au foyer.
  Future<void> rejoindre(String codePartage, String nom, {String email = ''}) async {
    if (Sauvegarde.actif) await Sauvegarde.instance.copier('Avant de rejoindre un foyer', forcer: true);
    final ancien = _base?.reglage('synchro_hote') == null ? null : serveur;
    final garder = _etat.magasins.isEmpty ? null : _etat.aReprendre();
    await _deconnecter();
    await _etat.rejoindreFoyer(nom, email: email);
    final base = _base!;
    _definir('code', codePartage.trim().toUpperCase());
    _definir('role', 'esclave');
    _definir('mode', 'foyer');
    _definir('noeud', _tirer(12));
    if (garder != null) _definir('a_reprendre', jsonEncode(garder));
    if (ancien != null) _definirServeur(ancien);
    base.horloge = Horloge(noeud);
    base.toutJournaliser(_etat.versJson(), tables: {'membre'});
    _noter('Foyer rejoint avec le code $code : réception des données…');
    await _connecter();
  }

  // ------------------------------------------------------------ Seul ou en foyer (26/10/2026)

  /// Premier lancement ou changement : cet appareil fonctionne seul, sans synchronisation.
  Future<void> choisirSeul() async {
    if (actif) await arreterPartage();
    _definir('mode', 'seul');
    _base?.effacerReglage('synchro_suspendu');
    notifyListeners();
  }

  static String _cleNom(String nom) => nom
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[àâä]'), 'a')
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[îï]'), 'i')
      .replaceAll(RegExp('[ôö]'), 'o')
      .replaceAll(RegExp('[ùûü]'), 'u')
      .replaceAll('ç', 'c')
      .replaceAll(RegExp('[^a-z0-9]+'), '-');

  /// Vérifie sur le serveur qu'aucun foyer ne porte déjà ce nom (annuaire des noms, sans données).
  /// Rend null si le nom est libre, sinon la raison du refus.
  Future<String?> verifierNomFoyer(String nom) async {
    final cle = _cleNom(nom);
    if (cle.replaceAll('-', '').isEmpty) return 'Saisissez le nom du foyer.';
    final t = fabrique(serveur);
    final pris = Completer<bool>();
    final abonnements = [
      t.messages.listen((m) {
        if (m.$1 == 'ldc/annuaire/$cle' && m.$2.isNotEmpty && !pris.isCompleted) pris.complete(true);
      }),
      t.etats.listen((e) {
        // Connecté : un nom déjà pris arrive aussitôt (message retenu) ; sinon, libre après 3 s.
        if (e == 'connecte') Timer(const Duration(seconds: 3), () => pris.isCompleted ? null : pris.complete(false));
      }),
    ];
    try {
      await t.connecter(
        identifiant: 'ldc-verif-${_tirer(8)}',
        sujetTestament: 'ldc/verif',
        testament: '',
        abonnement: 'ldc/annuaire/$cle',
      );
      final r = await pris.future.timeout(const Duration(seconds: 15));
      return r ? 'Un foyer porte déjà ce nom. Choisissez-en un autre.' : null;
    } on TimeoutException {
      return 'Le serveur ne répond pas. Vérifiez la connexion à internet et réessayez.';
    } finally {
      for (final a in abonnements) {
        await a.cancel();
      }
      await t.fermer();
    }
  }

  /// Créer un foyer : toutes ses données deviennent celles du foyer.
  /// Rend null si c'est fait, sinon la raison du refus.
  /// [reprendreNom] : le nom a déjà servi (ancien foyer de la famille) et on le reprend ; les données ne se
  /// mélangent pas, chaque foyer ayant son propre code.
  Future<String?> creerFoyer(String nom, String email, {bool reprendreNom = false}) async {
    if (!reprendreNom) {
      final refus = await verifierNomFoyer(nom);
      if (refus != null) return refus;
    }
    _etat.renommerFoyer(nom.trim());
    _etat.modifierEmail(_etat.moi, email);
    _etat.moi.role = 'administrateur';
    _etat.statutsMembres.clear();
    _etat.modifie();
    _definir('mode', 'foyer');
    _base?.effacerReglage('synchro_suspendu');
    _annuaire = _cleNom(nom);
    await creerPartage();
    return null;
  }

  /// Nom du foyer à inscrire dans l'annuaire dès la connexion.
  String? _annuaire;

  /// Administrateur : un nouveau code remplace l'ancien. Les autres appareils s'arrêtent et
  /// demandent le nouveau code ; leurs données restent.
  Future<void> regenererCode() async {
    Sauvegarde.instance.jalon('Code du foyer changé');
    if (!actif) return;
    _envoyerSi('$_sujet/ferme', jsonEncode({'de': noeud, 'heure': DateTime.now().millisecondsSinceEpoch}),
        retenu: true);
    _envoyerSi('$_sujet/presence/$noeud', '', retenu: true);
    await _deconnecter(presence: false);
    appareils.clear();
    _definir('code', _tirer(10));
    _noter('Nouveau code de partage : ${code!}');
    await _connecter();
  }

  /// Revenir dans le foyer avec le code de partage (après un code régénéré ou un retrait du foyer) :
  /// les données de cet appareil sont gardées.
  Future<void> reprendreAvecCode(String codePartage) async {
    final raison = suspendu;
    _definir('code', codePartage.trim().toUpperCase());
    _definir('mode', 'foyer');
    _base?.effacerReglage('synchro_suspendu');
    if (raison == 'radie') _definir('rejoint', '1');
    _noter('Retour dans le foyer avec le code $code');
    await _connecter();
    notifyListeners();
  }

  /// Le partage s'arrête sans que cet appareil l'ait demandé ; ses données restent.
  Future<void> _suspendre(String raison) async {
    if (!actif) return;
    _envoyerSi('$_sujet/presence/$noeud', '', retenu: true);
    await _deconnecter(presence: false);
    _base?.effacerReglage('synchro_code');
    _definir('suspendu', raison);
    etatReseau = 'arrete';
    appareils.clear();
    _noter(raison == 'code'
        ? 'Le code de partage a changé : saisissez le nouveau code'
        : 'Cette personne a été retirée du foyer par un autre membre');
  }

  /// Après une réception : retour d'un membre radié, reprise des données gardées, radiation.
  Timer? _apresReception;
  void _verifierApresReception() {
    _apresReception?.cancel();
    _apresReception = Timer(const Duration(seconds: 4), () {
      if (!actif) return;
      if (_reglage('rejoint') != null && _etat.moiExclu) {
        _etat.reactiverMembre(_etat.moi);
      }
      _base?.effacerReglage('synchro_rejoint');
      final a = _reglage('a_reprendre');
      if (a != null) {
        try {
          if (_etat.reprendre(jsonDecode(a) as Map<String, dynamic>)) _base?.effacerReglage('synchro_a_reprendre');
        } catch (e) {
          _base?.effacerReglage('synchro_a_reprendre');
          _noter('Reprise des données de cet appareil impossible : $e', erreur: true);
        }
      }
      if (_etat.moiExclu) _suspendre('radie');
    });
  }

  /// Cet appareil ne partage plus : ses données restent, elles ne circulent plus.
  /// Après un changement de base (foyer neuf) : l'écran d'accueil (seul, créer, rejoindre) se réaffiche.
  void rafraichir() => notifyListeners();

  /// Repartir d'un foyer neuf : le nom du foyer est libéré dans l'annuaire (il pourra être repris), puis le partage s'arrête.
  Future<void> libererNomEtArreter() async {
    final cle = _cleNom(_etat.foyerNom);
    if (cle.replaceAll('-', '').isNotEmpty) _envoyerSi('ldc/annuaire/$cle', '', retenu: true);
    await arreterPartage();
  }

  Future<void> arreterPartage() async {
    // La présence gardée par le serveur est effacée : les autres ne voient plus cet appareil.
    _envoyerSi('$_sujet/presence/$noeud', '', retenu: true);
    await _deconnecter(presence: false);
    _base?.effacerReglage('synchro_code');
    _base?.effacerReglage('synchro_role');
    _base?.horloge = null;
    etatReseau = 'arrete';
    appareils.clear();
    _noter('Partage arrêté sur cet appareil');
  }

  /// Retire de la liste un appareil hors ligne (il a quitté le partage ou rejoint sous un autre nom).
  void oublier(String id) {
    _envoyerSi('$_sujet/presence/$id', '', retenu: true);
    appareils.remove(id);
    notifyListeners();
  }

  Future<void> changerServeur(ServeurMqtt s) async {
    final avant = serveur;
    // Autre serveur : son certificat sera accepté à la première connexion
    if (s.hote.trim() != avant.hote || s.port != avant.port) _base?.effacerReglage('synchro_empreinte');
    certificatRefuse = null;
    _definirServeur(s);
    if (actif) {
      await _deconnecter();
      await _connecter();
    }
    notifyListeners();
  }

  void _definirServeur(ServeurMqtt s) {
    _definir('hote', s.hote.trim());
    _definir('port', '${s.port}');
    _definir('tls', s.tls ? '1' : '0');
    _definir('utilisateur', s.utilisateur);
    _definir('mdp', s.motDePasse);
  }

  /// Le serveur présente un autre certificat que celui accepté au départ : l'utilisateur le confirme.
  Future<void> accepterCertificat() async {
    final e = certificatRefuse;
    if (e == null) return;
    _definir('empreinte', e);
    certificatRefuse = null;
    _noter('Nouveau certificat du serveur accepté : ${ServeurMqtt.empreinteCourte(e)}');
    if (actif) {
      await _deconnecter();
      await _connecter();
    }
    notifyListeners();
  }

  /// Renvoie tout ce que cet appareil connaît (après un changement de serveur, par exemple).
  void toutRenvoyer() {
    final base = _base;
    if (base == null || !(_transport?.connecte ?? false)) return;
    final objets = [for (final n in base.connus().keys) ...base.objetsDe(n, '')];
    _publier(objets);
    _noter('Tout renvoyé : ${objets.length} objets');
  }

  Future<void> _connecter() async {
    final base = _base;
    if (base == null || !actif) return;
    base.horloge ??= Horloge(noeud, dernier: base.connus()[noeud] ?? '');
    if (_etat.reparationBase case final r?) {
      // Lignes reprises de la base abîmée : celles qui diffèrent du journal partent aux autres appareils.
      _etat.reparationBase = null;
      _noter(r, erreur: !r.endsWith('ok'));
      _sansPanne('la reprise après réparation', () => base.toutJournaliser(base.lire()));
    }
    // 12/11/2026 : les emplacements replacés à l'ouverture (lib/donnees/reparation.dart) l'ont été avant la
    // connexion, donc sans être journalisés : chaque appareil gardait les siens (deux produits de même nom,
    // « Noix de Saint-Jacques » libre-service et au comptoir, rangés à l'inverse d'un appareil à l'autre).
    // Ils partent une fois aux autres appareils ; le plus récent l'emporte partout.
    if (base.reglage('reparation_emplacements_1211') == '1' && base.reglage('emplacements_envoyes_1211') != '1') {
      _sansPanne('l\'envoi des emplacements replacés', () {
        base.toutJournaliser(base.lire(), tables: {'emplacement'});
        base.definirReglage('emplacements_envoyes_1211', '1');
        _noter('Emplacements replacés envoyés aux autres appareils');
      });
    }
    // Les homonymes corrigés à l'ouverture (avant la connexion, donc sans journal) partent une fois.
    if (base.reglage('homonymes_envoyes_1211') != '1' && homonymesCatalogue.isNotEmpty) {
      _sansPanne('l\'envoi des homonymes replacés', () {
        final noms = homonymesCatalogue.keys.toSet();
        final ids = {for (final p in _etat.produits) if (noms.contains(p.nom.trim().toLowerCase())) p.id};
        base.toutJournaliser(base.lire(), tables: {'emplacement'}, produits: ids);
        base.definirReglage('homonymes_envoyes_1211', '1');
      });
    }
    final t = _transport = TransportChiffre(fabrique(serveur), code ?? '');
    _abonnements
      ..add(t.messages.listen((m) => _sansPanne('la réception (${m.$1.split('/').skip(2).join('/')})', () => _recevoir(m.$1, m.$2))))
      ..add(t.etats.listen((e) {
        if (e.startsWith('certificat:')) {
          final empreinte = e.substring(11);
          _definir('empreinte', empreinte);
          _noter('Certificat du serveur accepté : ${ServeurMqtt.empreinteCourte(empreinte)}');
          return;
        }
        if (e.startsWith('info:')) {
          _noter(e.substring(5));
          return;
        }
        if (e.startsWith('certificat-refuse:')) {
          certificatRefuse = e.substring(18);
          _noter('Le serveur présente un autre certificat (${ServeurMqtt.empreinteCourte(certificatRefuse!)}) : connexion refusée',
              erreur: true);
          return;
        }
        if (e == 'connecte') {
          certificatRefuse = null;
          derniereErreur = null;
          _noter('Connecté à ${serveur.hote}');
          // Android : abonnement aux notifications du foyer par Firebase (code ou personne ont pu changer).
          unawaited(NotificationsTelephone.instance.mettreAJour());
          if (_annuaire case final cle?) {
            _envoyer(t, 'ldc/annuaire/$cle', jsonEncode({'cree': DateTime.now().millisecondsSinceEpoch}), retenu: true);
            _annuaire = null;
          }
          if (_reglage('anciens_effaces') != '$code/$noeud') {
            // Messages retenus en clair laissés par la version d'avant le chiffrement : effacés.
            t.effacerAnciens(['presence/$noeud', for (var i = 0; i < nbParts; i++) 'etat/$noeud/$i']);
            _definir('anciens_effaces', '$code/$noeud');
          }
          // Le contrôle d'abord : une erreur à l'annonce (29/10/2026, web) le laissait sans minuterie,
          // voyant rouge sans explication.
          _controler();
          _controle?.cancel();
          _controle = Timer.periodic(const Duration(seconds: 30), (_) => _controler());
          // « bonjour » et « ferme » (un seul niveau) ; l'ancien abonnement à tout le foyer (versions d'avant le
          // 30/12/2026) est retiré de la session gardée par le serveur.
          t.abonner('$_sujet/+');
          t.abonner('$_sujet/pour/$noeud/+'); // réponses à mon « bonjour », à moi seul
          if (_reglage('abonnement') != '$code/$noeud/2') {
            t.desabonner('$_sujet/#');
            _definir('abonnement', '$code/$noeud/2');
          }
          _sommaires.clear();
          _partsRecuesLues = null; // code ou appareil ont pu changer
          _attendus.clear();
          for (final d in _etatsDemandes.values) {
            d.cancel();
          }
          _etatsDemandes.clear();
          // 02/01/2027 (Aristide : « utiliser les messages s'ils sont utiles ») : session retrouvée sur le serveur,
          // pour ce foyer, après une absence courte (le serveur garde 5 000 messages, 60 jours) : les messages
          // manqués arrivent d'eux-mêmes, une fois ; ni sommaires, ni état gardé, ni « bonjour ».
          final absence = DateTime.now().millisecondsSinceEpoch - (int.tryParse(_reglage('en_ligne_le') ?? '') ?? 0);
          _sessionSure = !kIsWeb &&
              t.sessionRetrouvee &&
              _reglage('session_sure') == '$code/$noeud' &&
              absence < const Duration(days: 7).inMilliseconds;
          if (_sessionSure) _noter('Session retrouvée sur le serveur : seuls les messages manqués arrivent');
          _sansPanne('l\'annonce aux autres appareils', _annoncer);
          if (_reglage('etat_publie') != _marqueEtat || _partsASalir.isNotEmpty || _reglage('sommaire_publie') != _marqueEtat) {
            _etatDiffere ??= Timer(const Duration(seconds: 5), _publierEtat);
          }
        } else if (e == 'deconnecte') {
          if (etatReseau == 'connecte') _noter('Hors ligne : les modifications attendent le retour du réseau');
          liaisonOk = false;
        } else if (e != 'connexion') {
          derniereErreur = e;
          _noter(e, erreur: true);
        }
        if (e == 'connecte' || e == 'deconnecte' || e == 'connexion') etatReseau = e;
        notifyListeners();
      }));
    await t.connecter(
      identifiant: 'ldc-$noeud',
      sujetTestament: '$_sujet/presence/$noeud',
      testament: jsonEncode(_presence(false)),
      // 30/12/2026 : présences, modifications, contrôles et sommaires (ldc/<code>/<genre>/<appareil>) ; pas
      // l'état gardé sur le serveur (ldc/<code>/etat/<appareil>/<part>), demandé paquet par paquet au besoin.
      abonnement: '$_sujet/+/+',
    );
  }

  /// Essais : simule l'arrêt de l'application.
  @visibleForTesting
  Future<void> deconnecterPourEssai() => _deconnecter();

  Future<void> _deconnecter({bool presence = true}) async {
    final t = _transport;
    _transport = null;
    _controle?.cancel();
    _delaiControle?.cancel();
    _etatDiffere?.cancel();
    _etatDiffere = null;
    liaisonOk = false;
    if (presence && t != null && t.connecte) _envoyer(t, '$_sujet/presence/$noeud', jsonEncode(_presence(false)), retenu: true);
    for (final a in _abonnements) {
      await a.cancel();
    }
    _abonnements.clear();
    await t?.fermer();
  }

  int _pannes = 0;

  /// Une erreur imprévue est écrite dans le journal (les 20 premières) au lieu d'arrêter l'échange en silence.
  void _sansPanne(String quoi, void Function() faire) {
    try {
      faire();
    } catch (e) {
      // Base du navigateur abîmée dans le journal d'échange (29/10/2026) : réparée une fois, puis on réessaie.
      final base = _base;
      if (_journalRepare || base == null || !'$e'.contains('malformed')) {
        _signalerPanne(quoi, e, StackTrace.current);
        return;
      }
      _journalRepare = true;
      _noter('Base abîmée pendant $quoi : réparation du journal d\'échange…', erreur: true);
      try {
        _noter('Journal d\'échange réparé : ${base.reparerJournal()}');
        faire();
      } catch (e2, pile) {
        _signalerPanne('la réparation', e2, pile);
      }
    }
  }

  bool _journalRepare = false;

  void _signalerPanne(String quoi, Object e, StackTrace pile) {
    if (++_pannes <= 20) {
      final texte = '$e';
      _noter('Erreur pendant $quoi : ${texte.length > 200 ? '${texte.substring(0, 200)}…' : texte}', erreur: true);
    }
    debugPrint('$e\n$pile');
  }

  /// Message de contrôle : l'appareil s'écoute lui-même ; s'il revient, le serveur fonctionne.
  void _controler() {
    final t = _transport;
    if (t == null) return;
    if (!t.connecte) {
      _changerLiaison(false);
      return;
    }
    _envoiControle = DateTime.now().millisecondsSinceEpoch;
    _definir('en_ligne_le', '$_envoiControle');
    _envoyer(t, '$_sujet/controle/$noeud', jsonEncode({'de': noeud, 't': _envoiControle}));
    _delaiControle?.cancel();
    _delaiControle = Timer(const Duration(seconds: 10), () {
      if (liaisonOk || !_controleNote) _noter('Contrôle sans retour après 10 s (messages reçus depuis le lancement : $_messagesRecus)', erreur: true);
      _controleNote = true;
      _changerLiaison(false);
      // Navigateur (29/10/2026) : connecté et abonné, mais plus aucun message ne revenait. Deux contrôles
      // perdus de suite : nouvelle connexion, avec une réception repartie de zéro.
      if (++_controlesPerdus >= 2 && identical(_transport, t) && t.connecte) {
        _controlesPerdus = 0;
        _noter('Nouvelle connexion au serveur');
        unawaited(_deconnecter(presence: false).then((_) => _connecter()));
      }
    });
  }

  void _changerLiaison(bool ok) {
    if (ok != liaisonOk) _noter(ok ? 'Échange avec le serveur vérifié' : 'Le serveur ne répond plus', erreur: !ok);
    liaisonOk = ok;
    notifyListeners();
  }

  String? _presenceAnnoncee;

  Map<String, Object?> _presence(bool enLigne) => {
        'de': noeud,
        'nom': nomAppareil,
        'membre': _etat.moi.id,
        'plateforme': nomSysteme,
        'version': versionApplication,
        'enLigne': enLigne,
        'heure': DateTime.now().millisecondsSinceEpoch,
      };

  void _annoncer() {
    final t = _transport, base = _base;
    if (t == null || base == null) return;
    _presenceAnnoncee = '${_etat.moi.id}|$nomAppareil';
    _envoyer(t, '$_sujet/presence/$noeud', jsonEncode(_presence(true)), retenu: true);
    envoyerModifs();
    if (_sessionSure) return;
    // 30/12/2026 : le « bonjour » part une fois reçu l'état gardé sur le serveur : les autres n'envoient
    // alors que ce qui n'y est pas encore (au lieu de tout le foyer, une fois par appareil en ligne).
    _attenteBonjour?.cancel();
    _debutAttenteBonjour = DateTime.now();
    _attenteBonjour = Timer(const Duration(milliseconds: 1500), _bonjourApresEtat);
    Timer(const Duration(milliseconds: 1200), _etatsSansSommaire);
  }

  Timer? _attenteBonjour;
  DateTime? _debutAttenteBonjour;

  void _bonjourApresEtat() {
    final pret = _etatsDemandes.isEmpty && _recus.isEmpty && _receptionDifferee == null;
    if (!pret && DateTime.now().difference(_debutAttenteBonjour ?? DateTime.now()) < const Duration(seconds: 30)) {
      _attenteBonjour = Timer(const Duration(milliseconds: 500), _bonjourApresEtat);
      return;
    }
    _attenteBonjour = null;
    if (_transport?.connecte ?? false) {
      _bonjour();
      // Rattrapage fait pour ce foyer : aux prochaines connexions, la session gardée par le serveur suffit.
      if (!kIsWeb) _definir('session_sure', '$code/$noeud');
    }
  }

  /// Vrai si la connexion en cours a retrouvé la session gardée par le serveur (voir « connecte »).
  bool _sessionSure = false;

  /// « Voici, pour chaque appareil, la modification la plus récente que je connais. »
  void _bonjour() {
    final connus = _base!.connus()..remove(noeud);
    _envoyerSi('$_sujet/bonjour', jsonEncode({'de': noeud, 'nom': nomAppareil, 'connus': connus, 'v': 2}));
  }

  // ------------------------------------------------------------ Compteurs des messages (30/12/2026)

  /// Messages et octets échangés depuis le lancement, par genre de message (Dépannage).
  final envoisParGenre = <String, (int, int)>{}, receptionsParGenre = <String, (int, int)>{};

  void _compter(Map<String, (int, int)> compteurs, String sujet, int octets) {
    final reste = sujet.startsWith('$_sujet/') ? sujet.substring(_sujet.length + 1) : sujet;
    final genre = reste.split('/').first;
    final (n, o) = compteurs[genre] ?? (0, 0);
    compteurs[genre] = (n + 1, o + octets);
  }

  static const _genres = {
    'modifs': 'modifications', 'etat': 'état gardé', 'sommaire': 'sommaires', 'presence': 'présences',
    'controle': 'contrôles', 'bonjour': 'bonjours',
  };

  /// « 12 modifications (34 Ko), 3 état gardé (210 Ko)… »
  String resumeCompteurs(Map<String, (int, int)> compteurs) {
    if (compteurs.isEmpty) return 'aucun';
    final l = compteurs.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    String ko(int o) => o < 1024 ? '$o o' : '${(o / 1024).round()} Ko';
    final total = l.fold(0, (a, e) => a + e.value.$2), nb = l.fold(0, (a, e) => a + e.value.$1);
    return '$nb messages, ${ko(total)} : ${[for (final e in l) '${e.value.$1} ${_genres[e.key] ?? e.key} (${ko(e.value.$2)})'].join(', ')}';
  }

  void _envoyer(Transport t, String sujet, String contenu, {bool retenu = false}) {
    _compter(envoisParGenre, sujet, contenu.length);
    t.publier(sujet, contenu, retenu: retenu);
  }

  void _envoyerSi(String sujet, String contenu, {bool retenu = false}) {
    final t = _transport;
    if (t != null) _envoyer(t, sujet, contenu, retenu: retenu);
  }

  // ------------------------------------------------------------ Envoi

  /// Appelé après chaque enregistrement : les modifications partent peu après (regroupées).
  void signaler() {
    if (!actif) return;
    _envoiDiffere?.cancel();
    _envoiDiffere = Timer(const Duration(milliseconds: 300), () => _sansPanne('l\'envoi des modifications', envoyerModifs));
  }

  void envoyerModifs() {
    final t = _transport, base = _base;
    if (t == null || base == null || !t.connecte) return;
    // Changement de personne ou de nom sur cet appareil : les autres le voient tout de suite.
    final qui = '${_etat.moi.id}|$nomAppareil';
    if (qui != _presenceAnnoncee) {
      _presenceAnnoncee = qui;
      _envoyer(t, '$_sujet/presence/$noeud', jsonEncode(_presence(true)), retenu: true);
    }
    if (_envoiEnCours) {
      _envoiARefaire = true;
      return;
    }
    _envoiEnCours = true;
    try {
      do {
        _envoiARefaire = false;
        final objets = base.objetsDe(noeud, _reglage('envoi') ?? '');
        if (objets.isEmpty) break;
        _publier(objets);
        _definir('envoi', objets.last['h'] as String);
      } while (_envoiARefaire && t.connecte);
    } finally {
      _envoiEnCours = false;
    }
  }

  /// [direct] : réponse à un « bonjour » d'une version qui écoute ldc/<code>/pour/<appareil>/+ (30/12/2026) ;
  /// les autres appareils ne la reçoivent pas.
  void _publier(List<Map<String, Object?>> objets, {String? pour, bool direct = false}) {
    final t = _transport;
    if (t == null) return;
    if (pour == null) {
      for (final o in objets) {
        if (o['n'] == noeud) _partsASalir.add(partDe(o['t'] as String, o['k'] as String));
      }
      if (_partsASalir.isNotEmpty) _etatDiffere ??= Timer(const Duration(seconds: 10), _publierEtat);
    }
    for (var i = 0; i < objets.length; i += tailleLot) {
      final lot = objets.sublist(i, min(i + tailleLot, objets.length));
      _envoyer(t, direct && pour != null ? '$_sujet/pour/$pour/$noeud' : '$_sujet/modifs/$noeud',
          jsonEncode({'de': noeud, 'pour': pour, 'objets': lot}));
      envoyes += lot.length;
    }
    if (objets.isNotEmpty) _marquerEchange();
    if (pour == null) _noter('Envoyé : ${_resume(objets)}');
    notifyListeners();
  }

  // ------------------------------------------------------------ État gardé sur le serveur (29/10/2026)

  // Le serveur ne garde les messages d'un appareil fermé que deux heures (EMQX Cloud gratuit, MQTT 3.1.1).
  // Chaque appareil y laisse donc, en messages retenus (gardés sans limite de durée), la dernière version
  // des objets dont il est l'auteur, en [nbParts] parts compressées : ldc/<code>/etat/<appareil>/<part>.
  // Un appareil qui s'ouvre les reçoit à l'abonnement et se met à jour même si tous les autres sont fermés ;
  // la version la plus récente de chaque objet l'emporte, comme pour les autres messages.

  static const nbParts = 32;

  /// Part d'un objet : toujours la même pour un objet donné, sur tous les appareils.
  static int partDe(String table, String cle) {
    var h = 7;
    for (final c in utf8.encode('$table|$cle')) {
      h = (h * 31 + c) & 0x3fffffff;
    }
    return h % nbParts;
  }

  final _partsASalir = <int>{};
  Timer? _etatDiffere;
  bool _etatEnCours = false;

  Future<void> _publierEtat() async {
    _etatDiffere = null;
    final t = _transport, base = _base;
    if (t == null || base == null || !t.connecte) return;
    if (_etatEnCours) {
      // Modification pendant un dépôt : ses parts repartent juste après.
      _etatDiffere = Timer(const Duration(seconds: 10), _publierEtat);
      return;
    }
    final marque = _marqueEtat;
    final tout = _reglage('etat_publie') != marque;
    final parts = tout ? List.generate(nbParts, (i) => i) : (_partsASalir.toList()..sort());
    _partsASalir.clear();
    if (parts.isEmpty && _reglage('sommaire_publie') == marque) return;
    _etatEnCours = true;
    try {
      final parPart = <int, List<Map<String, Object?>>>{};
      final sommaire = <String, List<Object>>{};
      for (final o in base.objetsDe(noeud, '')) {
        final p = partDe(o['t'] as String, o['k'] as String);
        if (parts.contains(p)) (parPart[p] ??= []).add(o);
        final s = sommaire['$p'];
        // Objets rangés par horloge : le dernier vu est le plus récent de la part.
        sommaire['$p'] = [o['h'] as String, (s == null ? 0 : s[1] as int) + 1];
      }
      var octets = 0;
      for (final (i, p) in parts.indexed) {
        if (!identical(_transport, t) || !t.connecte) {
          _partsASalir.addAll(parts.skip(i)); // reprises à la prochaine connexion
          return;
        }
        final objets = parPart[p];
        final contenu = objets == null ? '' : CatalogueCommun.emballer({'de': noeud, 'objets': objets});
        octets += contenu.length;
        _envoyer(t, '$_sujet/etat/$noeud/$p', contenu, retenu: true);
        await Future<void>.delayed(const Duration(milliseconds: 150)); // sans engorger le navigateur
      }
      if (!identical(_transport, t) || !t.connecte) {
        _partsASalir.addAll(parts);
        return;
      }
      // 30/12/2026 : le sommaire (pour chaque part, l'objet le plus récent et leur nombre), petit et gardé
      // sur le serveur : un appareil qui s'ouvre ne demande que les parts qui ont changé pour lui.
      _envoyer(t, '$_sujet/sommaire/$noeud', jsonEncode({'de': noeud, 'parts': sommaire}), retenu: true);
      _definir('sommaire_publie', marque);
      if (tout) {
        _definir('etat_publie', marque);
        _noter('État complet gardé sur le serveur : ${parPart.values.fold(0, (n, l) => n + l.length)} objets, '
            '${(octets / 1024).round()} Ko');
      }
    } catch (e, pile) {
      _partsASalir.addAll(parts); // réessayé au prochain envoi
      _signalerPanne('l\'état gardé sur le serveur', e, pile);
    } finally {
      _etatEnCours = false;
    }
  }

  void _recevoirEtat(String sujet, String contenu) {
    final de = sujet.split('/')[3];
    _dernierEtatRecu = DateTime.now();
    if (_etatsDemandes.containsKey(sujet)) {
      final v = _attendus.remove(sujet);
      _finDemande(sujet);
      if (v != null) {
        (_partsRecues[de] ??= {})[sujet.split('/').last] = v;
        _partsRecuesChangees = true;
      }
    } else {
      // Tout l'état d'un appareil sans sommaire : fin de la demande après 4 s sans nouvelle part.
      final tous = '$_sujet/etat/$de/+';
      if (_etatsDemandes.containsKey(tous)) {
        _etatsDemandes[tous]!.cancel();
        _etatsDemandes[tous] = Timer(const Duration(seconds: 4), () => _finDemande(tous));
      }
    }
    if (contenu.isEmpty || de == noeud) return;
    final m = CatalogueCommun.deballer(contenu);
    final objets = [for (final o in m['objets'] as List) Map<String, dynamic>.from(o as Map)];
    noterRafale(objets: objets);
    _recus.addAll(objets);
    _planifierIntegration(rattrapage: true);
  }

  /// Parts de l'état gardé sur le serveur demandées (abonnement le temps de les recevoir), avec leur délai.
  final _etatsDemandes = <String, Timer>{};

  /// Appareils dont le sommaire est arrivé depuis la connexion.
  final _sommaires = <String>{};

  void _demanderEtat(String sujet, {Duration delai = const Duration(seconds: 30)}) {
    final t = _transport;
    if (t == null || !t.connecte || _etatsDemandes.containsKey(sujet)) return;
    _etatsDemandes[sujet] = Timer(delai, () => _finDemande(sujet));
    t.abonner(sujet);
  }

  void _finDemande(String sujet) {
    _etatsDemandes.remove(sujet)?.cancel();
    _attendus.remove(sujet);
    _transport?.desabonner(sujet);
  }

  /// Pour chaque appareil, la version de chacune de ses parts déjà reçue ici (« objet le plus récent|nombre »,
  /// comme dans son sommaire). Gardé dans les réglages, pour ce code et cet appareil.
  Map<String, Map<String, String>>? _partsRecuesLues;
  Map<String, Map<String, String>> get _partsRecues => _partsRecuesLues ??= () {
        try {
          final m = jsonDecode(_reglage('parts_recues') ?? '{}') as Map<String, dynamic>;
          if (m['_'] != '$code/$noeud') return <String, Map<String, String>>{};
          return {
            for (final e in m.entries)
              if (e.key != '_') e.key: Map<String, String>.from(e.value as Map)
          };
        } catch (_) {
          return <String, Map<String, String>>{};
        }
      }();
  bool _partsRecuesChangees = false;
  final _attendus = <String, String>{};

  void _garderPartsRecues() {
    if (!_partsRecuesChangees) return;
    _partsRecuesChangees = false;
    _definir('parts_recues', jsonEncode({'_': '$code/$noeud', ..._partsRecues}));
  }

  /// Sommaire d'un autre appareil : seules les parts de son état qui ont changé depuis leur dernière réception
  /// ici sont demandées. La comparaison se fait avec ce qui a été reçu, pas avec la base : un objet modifié
  /// depuis ici ne fait pas redemander sa part à chaque ouverture.
  void _recevoirSommaire(String de, Map<String, dynamic> m) {
    if (_base == null || de == noeud) return;
    _sommaires.add(de);
    if (_sessionSure) return;
    final parts = Map<String, dynamic>.from(m['parts'] as Map? ?? {});
    final recues = _partsRecues[de] ?? const {};
    final manque = <String, String>{};
    for (final e in parts.entries) {
      final v = e.value as List;
      final version = '${v[0]}|${v[1]}';
      if (recues[e.key] != version) manque['$_sujet/etat/$de/${e.key}'] = version;
    }
    if (manque.isEmpty) return;
    _noter('${appareils[de]?.nom ?? de} : ${manque.length} part${manque.length > 1 ? 's' : ''} de son état à recevoir '
        '(sur ${parts.length})');
    for (final e in manque.entries) {
      if (_etatsDemandes.containsKey(e.key)) continue;
      _attendus[e.key] = e.value;
      _demanderEtat(e.key);
    }
  }

  /// Appareils encore dans une version sans sommaire : tout leur état est demandé, une fois.
  void _etatsSansSommaire() {
    for (final a in appareils.values) {
      if (!_sommaires.contains(a.id)) {
        _demanderEtat('$_sujet/etat/${a.id}/+', delai: const Duration(seconds: 15));
      }
    }
  }

  /// 30/12/2026 : beaucoup d'objets à la suite (rattrapage) : une seule intégration et un seul rechargement
  /// de l'écran, après 0,8 s de calme (au plus 5 s après le premier objet), au lieu d'un toutes les 400 ms.
  DateTime? _premierEnAttente;

  void _planifierIntegration({bool rattrapage = false}) {
    final premier = _premierEnAttente ??= DateTime.now();
    // Une modification faite en direct sur un autre appareil est intégrée tout de suite (400 ms).
    final enNombre = rattrapage && (_recus.length >= seuilRafale || _etatsDemandes.isNotEmpty);
    if (!enNombre) {
      _receptionDifferee ??= Timer(const Duration(milliseconds: 400), _integrer);
      return;
    }
    if (DateTime.now().difference(premier) >= const Duration(seconds: 5)) {
      _receptionDifferee ??= Timer(Duration.zero, _integrer);
      return;
    }
    _receptionDifferee?.cancel();
    _receptionDifferee = Timer(const Duration(milliseconds: 800), _integrer);
  }

  // ------------------------------------------------------------ Réception en nombre (10/12/2026)

  /// 10/12/2026 (Aristide) : quand beaucoup de modifications arrivent (retour d'un appareil, historique
  /// remonté), une fenêtre bloque l'écran le temps de les intégrer : les listes passent sinon par des états
  /// provisoires qu'il ne faut pas manipuler. À partir de [seuilRafale] objets dans une même rafale ; la
  /// rafale finit après 2 s sans réception (au plus [dureeMaxRafale], pour ne jamais bloquer l'écran).
  static const seuilRafale = 20;
  static const dureeMaxRafale = Duration(seconds: 90);
  int rafaleRecue = 0, rafaleAppliquee = 0;

  /// 18/12/2026 (Aristide) : la fenêtre ne montre plus de nombres (inquiétants) mais le genre des données reçues.
  final rafaleDonnees = <String>{};
  final _rafaleParTable = <String, int>{};
  DateTime? _derniereReceptionRafale;
  var _integrationRafale = Duration.zero;
  var _lotsRafale = 0;

  /// Quatre catégories, assez peu pour être lues pendant une réception courte (18/12/2026, Aristide) ; le journal
  /// garde le détail par table.
  static const genresDonnees = ['Catalogue', 'Magasins', 'Listes', 'Foyer'];
  static String? genreDonnees(String? table) => switch (table) {
        'rayon' || 'secteur' || 'produit' || 'marque' || 'packaging' || 'type_promotion' => 'Catalogue',
        'magasin' || 'emplacement' || 'parcours' => 'Magasins',
        'liste' || 'ligne_liste' || 'ticket' => 'Listes',
        'foyer' || 'membre' || 'invitation' || 'parametre' => 'Foyer',
        _ => null,
      };
  DateTime? _debutRafale;
  Timer? _finRafale;

  /// Vrai pendant une réception en nombre : une fine barre « Synchronisation » est affichée (non bloquante
  /// depuis le 30/12/2026 : la réception est intégrée en une seule fois, à la fin).
  bool get receptionEnNombre {
    final d = _debutRafale;
    return d != null &&
        (rafaleRecue >= seuilRafale || rafaleAppliquee >= seuilRafale) &&
        DateTime.now().difference(d) < dureeMaxRafale;
  }

  @visibleForTesting
  void noterRafale({int recus = 0, int appliques = 0, List<dynamic>? objets}) {
    final avant = receptionEnNombre;
    final genres = rafaleDonnees.length;
    for (final o in objets ?? const []) {
      final t = o is Map ? (o['t'] ?? o['tab']) as String? : null;
      final g = genreDonnees(t);
      if (g != null) rafaleDonnees.add(g);
      if (t != null) _rafaleParTable[t] = (_rafaleParTable[t] ?? 0) + 1;
      _derniereReceptionRafale = DateTime.now();
    }
    _debutRafale ??= DateTime.now();
    rafaleRecue += recus;
    rafaleAppliquee += appliques;
    _finRafale?.cancel();
    _finRafale = Timer(const Duration(seconds: 2), _terminerRafale);
    if (receptionEnNombre != avant || (receptionEnNombre && rafaleDonnees.length != genres)) notifyListeners();
  }

  void _terminerRafale() {
    final d = _debutRafale;
    // Des objets attendent encore d'être intégrés : la rafale continue (sauf au-delà de la durée maximale).
    if ((_recus.isNotEmpty || _receptionDifferee != null) && d != null && DateTime.now().difference(d) < dureeMaxRafale) {
      _finRafale = Timer(const Duration(milliseconds: 500), _terminerRafale);
      return;
    }
    final etait = receptionEnNombre;
    // 18/12/2026 (Aristide) : ce que « coûte » une réception en nombre, en détail, dans le journal (Dépannage) :
    // durée totale, temps de réception (premier au dernier objet reçu), temps d'intégration dans la base, puis
    // le nombre d'objets reçus par catégorie et par table.
    if (etait && d != null) {
      String sec(Duration x) => '${(x.inMilliseconds / 1000).toStringAsFixed(1)} s';
      final fin = DateTime.now();
      final reception = (_derniereReceptionRafale ?? d).difference(d);
      final total = _rafaleParTable.values.fold(0, (a, b) => a + b);
      final parGenre = [
        for (final g in [...genresDonnees, null])
          if (_rafaleParTable.keys.any((t) => genreDonnees(t) == g))
            '${g ?? 'Autres'} ${_rafaleParTable.entries.where((e) => genreDonnees(e.key) == g).fold(0, (a, e) => a + e.value)} '
                '(${[for (final e in _rafaleParTable.entries.where((e) => genreDonnees(e.key) == g)) '${e.key} ${e.value}'].join(', ')})',
      ];
      _noter('Réception en nombre : $total objets en ${sec(fin.difference(d))} — réception ${sec(reception)}, '
          'intégration ${sec(_integrationRafale)} en $_lotsRafale lot${_lotsRafale > 1 ? 's' : ''} ; ${parGenre.join(' ; ')}');
    }
    _rafaleParTable.clear();
    _derniereReceptionRafale = null;
    _integrationRafale = Duration.zero;
    _lotsRafale = 0;
    _debutRafale = null;
    rafaleRecue = rafaleAppliquee = 0;
    rafaleDonnees.clear();
    _finRafale = null;
    if (etait) notifyListeners();
  }

  // ------------------------------------------------------------ Réception

  int _messagesRecus = 0, _controlesPerdus = 0;
  bool _controleNote = false;

  void _recevoir(String sujet, String contenu) {
    _messagesRecus++;
    _compter(receptionsParGenre, sujet, contenu.length);
    if (!sujet.startsWith('$_sujet/')) return;
    final type = sujet.substring(_sujet.length + 1).split('/').first;
    if (type == 'etat') {
      _recevoirEtat(sujet, contenu);
      return;
    }
    if (type == 'sommaire') {
      if (contenu.isEmpty) return;
      try {
        _recevoirSommaire(sujet.split('/').last, jsonDecode(contenu) as Map<String, dynamic>);
      } catch (e) {
        _etat.noter('Sommaire illisible reçu sur $sujet : $e');
      }
      return;
    }
    if (contenu.isEmpty) {
      // Présence effacée : l'appareil a quitté le partage.
      if (type == 'presence' && appareils.remove(sujet.split('/').last) != null) notifyListeners();
      return;
    }
    final Map<String, dynamic> m;
    try {
      m = jsonDecode(contenu) as Map<String, dynamic>;
    } catch (e) {
      // 16/11/2026 : un message reçu illisible était ignoré sans trace.
      _etat.noter('Message illisible reçu sur $sujet (${contenu.length} caractères) : $e');
      return;
    }
    final de = m['de'] as String?;
    if (type == 'ferme') {
      // Un membre a régénéré le code : ce canal est fermé.
      if (de != noeud) _suspendre('code');
      return;
    }
    if (type == 'controle') {
      if (de == noeud && m['t'] == _envoiControle) {
        _delaiControle?.cancel();
        _controlesPerdus = 0;
        derniereVerification = DateTime.now();
        dureeVerification = derniereVerification!.millisecondsSinceEpoch - _envoiControle;
        _changerLiaison(true);
      }
      return;
    }
    if (de == null || de == noeud) return;
    final a = appareils[de] ??= Appareil(de);
    a.nom = m['nom'] as String? ?? a.nom;
    switch (type == 'pour' ? 'modifs' : type) {
      case 'presence':
        final avant = a.enLigne;
        a.enLigne = m['enLigne'] == true;
        final heure = m['heure'] as int?;
        a.membreId = m['membre'] as String? ?? a.membreId;
        a.plateforme = m['plateforme'] as String? ?? a.plateforme;
        a.version = m['version'] as String? ?? a.version;
        if (heure != null) a.vu = DateTime.fromMillisecondsSinceEpoch(heure);
        if (a.enLigne && heure != null) a.decalage = ((heure - DateTime.now().millisecondsSinceEpoch) / 1000).round();
        if (!avant && a.enLigne) {
          _noter('${a.nom} est en ligne');
          // Il peut avoir des modifications pour moi ; avec une session gardée, elles arrivent d'elles-mêmes.
          if (!_sessionSure) _bonjour();
        } else if (avant && !a.enLigne) {
          _noter('${a.nom} est hors ligne');
        }
        notifyListeners();
      case 'bonjour':
        a.enLigne = true;
        a.vu = DateTime.now();
        _repondre(m, a);
      case 'modifs':
        final pour = m['pour'] as String?;
        if (pour != null && pour != noeud) return;
        a.enLigne = true;
        _marquerEchange();
        _dernierEtatRecu = DateTime.now();
        // Seul un rattrapage (réponse à « bonjour », adressée à cet appareil) compte pour la fenêtre : une
        // modification faite en direct sur un autre appareil (ex. un article supprimé, qui renumérote les
        // autres) n'est pas un historique remonté (13/12/2026, fenêtre « 28 modifications » à tort).
        if (pour == noeud) noterRafale(recus: (m['objets'] as List).length, objets: m['objets'] as List);
        _recus.addAll([for (final o in m['objets'] as List) Map<String, dynamic>.from(o as Map)]);
        _planifierIntegration(rattrapage: pour == noeud);
    }
  }

  /// Un appareil arrive : il reçoit ce qu'il ne connaît pas encore. 30/12/2026 : chaque appareil en ligne
  /// n'envoie que ce dont il est l'auteur (avant, chacun renvoyait tout le foyer) ; ce que les appareils hors
  /// ligne ont fait est envoyé par un seul, celui au plus petit identifiant parmi ceux en ligne.
  void _repondre(Map<String, dynamic> m, Appareil a) {
    final base = _base;
    if (base == null) return;
    final connus = Map<String, dynamic>.from(m['connus'] as Map? ?? {});
    final enLigne = {noeud, for (final x in appareils.values) if (x.enLigne && x.id != a.id) x.id};
    final elu = (enLigne.toList()..sort()).first == noeud;
    final objets = [
      for (final n in base.connus().keys)
        if (n != a.id && (n == noeud || (elu && !enLigne.contains(n)))) ...base.objetsDe(n, connus[n] as String? ?? ''),
    ];
    if (objets.isEmpty) return;
    _noter('${a.nom} se connecte : ${objets.length} objets à lui envoyer');
    _publier(objets, pour: a.id, direct: m['v'] == 2);
  }

  void _integrer() {
    _receptionDifferee = null;
    _premierEnAttente = null;
    final lot = List.of(_recus);
    _recus.clear();
    if (lot.isEmpty) return;
    try {
      final chrono = Stopwatch()..start();
      final n = _etat.integrerDistant(lot);
      _garderPartsRecues(); // après l'intégration : une part notée reçue est bien dans la base
      if (_debutRafale != null) {
        _integrationRafale += chrono.elapsed;
        _lotsRafale++;
      }
      // Un appareil qui n'a pas encore la correction peut renvoyer deux homonymes dans le même secteur.
      _etat.corrigerHomonymes();
      recus += n;
      if (n > 0 && _debutRafale != null) noterRafale(appliques: n);
      if (ouverture case final o? when !o.finie) o.recues += n;
      final ignores = _base?.ignores ?? 0, attente = _base?.nbEnAttente ?? 0;
      final de = {for (final o in lot) appareils[o['n']]?.nom ?? '?'}.join(', ');
      // 01/01/2027 : délai depuis la modification sur l'autre appareil (horloge corrigée de son décalage),
      // puis le coût ici : intégration dans la base et relecture (allégée ou complète).
      var plusRecent = '';
      for (final o in lot) {
        final h = o['h'] as String? ?? '';
        if (h.compareTo(plusRecent) > 0) plusRecent = h;
      }
      final faitLe = int.tryParse(plusRecent.length >= 15 ? plusRecent.substring(0, 15) : '');
      final auteur = appareils[plusRecent.length > 22 ? plusRecent.substring(22) : ''];
      final delai = faitLe == null ? null : DateTime.now().millisecondsSinceEpoch - (faitLe - (auteur?.decalage ?? 0) * 1000);
      final cout = ' — ${delai != null && delai >= 0 && delai < 600000 ? '${(delai / 1000).toStringAsFixed(1)} s après la modification, ' : ''}'
          'intégration ${EtatChargement.dureeIntegration} ms, relecture ${EtatChargement.dureeRelecture} ms '
          '(${EtatChargement.relectureRapide ? 'allégée' : 'complète'})';
      // 02/01/2027 (Aristide : des messages reçus à la reprise de la connexion sans activité ailleurs) : le
      // serveur redonne, après une coupure, ce dont il n'a pas eu l'accusé de réception (QoS 1) ; déjà dans la
      // base, rien n'est appliqué ni relu : le journal le dit, au lieu d'un « Reçu de » trompeur.
      if (n == 0) {
        _noter('Redonné par le serveur, de $de : ${lot.length} objet${lot.length > 1 ? 's' : ''} '
            'déjà connu${lot.length > 1 ? 's' : ''} ici, ignoré${lot.length > 1 ? 's' : ''}');
        _verifierApresReception();
        return;
      }
      _noter('Reçu de $de : ${_resume(lot)}$cout'
          '${ignores > 0 ? ' ; $ignores déjà plus récents ici, laissés de côté' : ''}'
          '${attente > 0 ? ' ; $attente en attente' : ''}');
      for (final e in _base?.erreurs ?? const <String>[]) {
        debugPrint('Synchronisation, en attente : $e');
      }
      _verifierApresReception();
    } catch (e) {
      _noter('Réception impossible : $e', erreur: true);
    }
    notifyListeners();
  }

  // ------------------------------------------------------------ Divers

  static const _noms = {
    'membre': 'membre', 'magasin': 'magasin', 'rayon': 'rayon', 'secteur': 'secteur', 'marque': 'marque',
    'packaging': 'format', 'produit': 'produit', 'emplacement': 'emplacement', 'parcours': 'parcours',
    'liste': 'liste', 'ligne_liste': 'article de liste', 'ticket': 'ticket', 'parametre': 'réglage', 'foyer': 'foyer',
  };

  String _resume(List<Map<String, dynamic>> objets) {
    final parType = <String, int>{};
    for (final o in objets) {
      final t = _noms[o['t']] ?? 'détail';
      parType[t] = (parType[t] ?? 0) + 1;
    }
    return parType.entries.map((e) => '${e.value} ${e.key}${e.value > 1 && !e.key.endsWith('s') ? 's' : ''}').join(', ');
  }

  void _noter(String texte, {bool erreur = false}) {
    journal.insert(0, Evenement(texte, erreur: erreur));
    if (journal.length > 200) journal.removeLast();
    notifyListeners();
  }

  static String _tirer(int n) {
    const lettres = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final hasard = Random.secure();
    return List.generate(n, (_) => lettres[hasard.nextInt(lettres.length)]).join();
  }
}

/// Transport réel : client MQTT, QoS 1, session persistante, reconnexion automatique.
class TransportMqtt implements Transport {
  TransportMqtt(this.serveur);
  final ServeurMqtt serveur;

  MqttClient? _client;
  late String _empreinte = serveur.empreinte;
  final _messages = StreamController<(String, String)>.broadcast();
  final _etats = StreamController<String>.broadcast();
  StreamSubscription? _sub;
  Timer? _relance;
  bool _ferme = false;
  late String _abonnement;

  @override
  Stream<(String, String)> get messages => _messages.stream;
  @override
  Stream<String> get etats => _etats.stream;
  @override
  bool get connecte => _client?.connectionStatus?.state == MqttConnectionState.connected;
  @override
  bool get sessionRetrouvee => _client?.connectionStatus?.connectAckMessage?.variableHeader?.sessionPresent ?? false;

  @override
  Future<void> connecter({
    required String identifiant,
    required String sujetTestament,
    required String testament,
    required String abonnement,
  }) async {
    _abonnement = abonnement;
    final c = creerClientMqtt(serveur.hote, serveur.port, serveur.tls, identifiant, _certificat)
      ..keepAlivePeriod = 30
      ..autoReconnect = true
      ..resubscribeOnAutoReconnect = true
      ..connectTimeoutPeriod = 8000
      ..logging(on: false)
      ..setProtocolV311(); // MQTT 3.1.1, accepté par tous les serveurs
    c.connectionMessage = MqttConnectMessage()
        .withClientIdentifier(identifiant)
        .withWillTopic(sujetTestament)
        .withWillMessage(_ascii(testament)) // le client refuse les accents dans le testament
        .withWillQos(MqttQos.atLeastOnce)
        .withWillRetain(); // pas de startClean : le serveur garde la session et les messages manqués
    // Navigateur : session neuve à chaque connexion. Une session gardée côté serveur a bloqué toute
    // réception (29/10/2026) ; les modifications manquées reviennent par « bonjour » (connus).
    if (kIsWeb) c.connectionMessage!.startClean();
    c.onConnected = _connecte;
    c.onSubscribed = (s) => _etats.add('info:Abonnement accepté par le serveur ($s)');
    c.onSubscribeFail = (s) => _etats.add('Abonnement refusé par le serveur ($s)');
    c.onAutoReconnect = () => _etats.add('connexion');
    c.onAutoReconnected = _connecte;
    c.onDisconnected = () {
      if (!_ferme) _etats.add('deconnecte');
    };
    _client = c;
    await _premiereConnexion();
  }

  Future<void> _premiereConnexion() async {
    final c = _client!;
    if (_ferme) return;
    _etats.add('connexion');
    try {
      await c.connect(serveur.utilisateur.isEmpty ? null : serveur.utilisateur,
          serveur.motDePasse.isEmpty ? null : serveur.motDePasse);
    } catch (e) {
      final s = '$e';
      _etats.add('Connexion impossible à ${serveur.hote}:${serveur.port} (${s.length > 120 ? '${s.substring(0, 120)}…' : s}),'
          ' nouvel essai dans 15 s');
      _etats.add('deconnecte');
      c.disconnect();
      if (!_ferme) _relance = Timer(const Duration(seconds: 15), _premiereConnexion);
      return;
    }
    await _sub?.cancel();
    _sub = c.updates!.listen((liste) {
      for (final r in liste) {
        final p = r.payload;
        if (p is MqttPublishMessage) {
          _messages.add((r.topic, utf8.decode(p.payload.message, allowMalformed: true)));
        }
      }
    });
  }

  /// Certificat non signé par une autorité (Mosquitto sur le PC) : accepté la première fois,
  /// ensuite seulement s'il est le même.
  bool _certificat(List<int> der) {
    final e = sha256.convert(der).toString();
    if (_empreinte.isEmpty) {
      _empreinte = e;
      _etats.add('certificat:$e');
      return true;
    }
    if (e == _empreinte) return true;
    _etats.add('certificat-refuse:$e');
    return false;
  }

  void _connecte() {
    _client!.subscribe(_abonnement, MqttQos.atLeastOnce);
    _etats.add('connecte');
  }

  /// Accents écrits en \\uXXXX : le JSON reste identique une fois relu.
  String _ascii(String s) => s.replaceAllMapped(
      RegExp(r'[^\x00-\x7F]'), (m) => m[0]!.codeUnits.map((c) => '\\u${c.toRadixString(16).padLeft(4, '0')}').join());

  @override
  void abonner(String sujet) {
    if (connecte) _client!.subscribe(sujet, MqttQos.atLeastOnce);
  }

  @override
  void desabonner(String sujet) {
    // Aussi un abonnement inconnu de ce client : celui d'une version précédente, gardé par la session persistante.
    if (connecte) _client!.unsubscribeMulti([MultiUnsubscription(sujet, MqttQos.atLeastOnce)]);
  }

  @override
  void publier(String sujet, String contenu, {bool retenu = false}) {
    if (!connecte) return;
    final b = MqttClientPayloadBuilder()..addUTF8String(contenu);
    _client!.publishMessage(sujet, MqttQos.atLeastOnce, b.payload!, retain: retenu);
  }

  @override
  Future<void> fermer() async {
    _ferme = true;
    _relance?.cancel();
    await _sub?.cancel();
    _client?.disconnect();
  }
}

/// Mise à jour faite à l'ouverture de l'application : 0 connexion, 1 lecture de l'état du foyer, 2 finie.
class MiseAJourOuverture {
  final debut = DateTime.now();
  DateTime? fin;
  int etape = 0;
  int recues = 0;
  bool horsLigne = false;
  bool get finie => etape >= 2;
}
