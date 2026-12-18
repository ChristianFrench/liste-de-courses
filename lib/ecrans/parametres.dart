import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../composants/composants.dart';
import '../composants/pictogramme.dart' show cleSecteur;
import '../donnees/modele.dart';
import '../navigation.dart';
import 'sauvegardes.dart';
import 'travail.dart' show Loupe;
import '../theme.dart';
import '../donnees/synchro.dart';

// Écrans de Gérer : Mon foyer (Foyer et ses membres), Courses (Types de promotion, de mesure, de packaging),
// Paramètres (Apparence, Données).

/// Page simple de Gérer : en-tête avec retour, contenu en colonne.
/// [actions] : les actions de l'écran, proposées en touchant son titre.
Widget _page(String sousTitre, String titre, IconData icone, List<Widget> contenu, {List<ActionLigne> actions = const [], String? aide}) => PageBase(
      entete: EnTeteFenetre(aide: aide, retour: true, icone: icone, sousTitre: sousTitre, titre: titre, actions: actions),
      corps: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: contenu),
    );

/// Écran de Gérer redessiné à chaque changement (couleur choisie, membre ajouté…).
abstract class _EcranVivant extends StatelessWidget {
  const _EcranVivant({super.key});
  Widget construire(BuildContext context);

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Etat.instance, builder: (context, _) => construire(context));
}

/// Pour l'écran Foyer (foyer.dart).
typedef OptionFoyer = _Option;
Future<void> repartirANeuf(BuildContext context) => _neuf(context);
Future<void> ajouterMembreParNom(BuildContext context) => _ajouterMembre(context, Etat.instance);

/// Ajout d'un membre directement par son nom, sans passer par l'invitation.
Future<void> _ajouterMembre(BuildContext context, Etat etat) async {
  final nom = await demanderTexte(libelle: 'Prénom', context, titre: 'Nouveau membre', aide: 'Prénom ou nom', valider: 'Ajouter');
  if (nom == null || nom.trim().isEmpty || !context.mounted) return;
  if (etat.membres.any((m) => m.nomAffiche.toLowerCase() == nom.trim().toLowerCase())) {
    Nav.message(context, '« ${nom.trim()} » fait déjà partie du foyer');
    return;
  }
  final email = await demanderTexte(libelle: 'Adresse mail', context, titre: 'Adresse mail · ${nom.trim()}', aide: 'prenom.nom@exemple.fr (facultatif)');
  etat.ajouterMembre(nom, email ?? '');
  if (context.mounted) Nav.message(context, '${nom.trim()} fait maintenant partie du foyer');
}

Future<void> _exemples(BuildContext context) async {
  final ok = await confirmer(
    context,
    titre: 'Listes exemples',
    contenu: Text(
      'Remettre les trois listes exemples (en préparation, prête, courses en cours) ? '
      'Les exemples encore présents sont remplacés ; vos listes ne changent pas.',
      style: Charte.texte(16),
    ),
    plein: 'Annuler',
    contour: 'Remettre les exemples',
  );
  if (ok != true) return;
  Etat.instance.creerExemples();
  if (context.mounted) Nav.message(context, 'Listes exemples remises');
}

Future<void> _neuf(BuildContext context) async {
  final partage = Synchro.instance.actif;
  final ok = await confirmer(
    context,
    titre: 'Repartir d\'un foyer neuf',
    icone: Icons.restart_alt,
    contenu: Text(
      'Le foyer repart du contenu de départ : le catalogue, les enseignes et les trois listes exemples. '
      'Vos listes, parcours, tickets et modifications du catalogue disparaissent de l\'application '
      '(une copie reste dans un fichier sur cet appareil).'
      '${partage ? '\n\nLe partage entre appareils est arrêté sur cet appareil, et le nom du foyer est libéré : vous pourrez le reprendre en créant un foyer.' : ''}',
      style: Charte.texte(16),
    ),
    plein: 'Annuler',
    contour: 'Repartir à neuf',
  );
  if (ok != true) return;
  if (partage) await Synchro.instance.libererNomEtArreter();
  await Etat.instance.repartirANeuf();
  Synchro.instance.rafraichir();
  Nav.i.reinitialiser();
  Nav.i.retourOnglet(Nav.gerer);
  if (context.mounted) Nav.message(context, 'Foyer neuf');
}

/// L'image de fond choisie, montrée un instant dans un cadre (se ferme seule, ou d'un toucher).
void _montrerFond(BuildContext context, String image) {
  // Le cadre se ferme par son propre navigateur (celui de la fenêtre de dialogue), jamais celui de l'onglet.
  BuildContext? cadre;
  showDialog<void>(
    context: context,
    barrierColor: const Color(0x55000000),
    builder: (ctx) => GestureDetector(
      onTap: () => Navigator.of(ctx).pop(),
      child: Center(
        child: Builder(builder: (c) {
          cadre = c;
          return Container(
          key: const ValueKey('apercu-fond'),
          margin: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            border: Border.all(color: Charte.blanc, width: 4),
            borderRadius: BorderRadius.circular(8),
            boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 12)],
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(4), child: AspectRatio(aspectRatio: 2, child: Image.asset(image, fit: BoxFit.cover))),
        );
        }),
      ),
    ),
  ).whenComplete(() => cadre = null);
  Future<void>.delayed(const Duration(milliseconds: 1800), () {
    final c = cadre;
    if (c != null && c.mounted) Navigator.of(c).pop();
  });
}

const _nomsSaisons = {'printemps': 'Printemps', 'ete': 'Été', 'automne': 'Automne', 'hiver': 'Hiver'};

/// Gérer › Paramètres › Apparence : palettes de couleurs.
class EcranApparence extends _EcranVivant {
  const EcranApparence({super.key});

  @override
  Widget construire(BuildContext context) {
    final etat = Etat.instance;
    final cadres = (etat.couleurPromotions, etat.couleurMesures, etat.couleurLots);
    final cadresActuels = palettesCadres.where((p) => (p.$2, p.$3, p.$4) == cadres).firstOrNull?.$1 ?? '';
    // 03/11/2026 (Aristide) : deux sections titrées comme les autres écrans, « Présentation » (les trois choix,
    // dans l'ordre) et « Aperçu » (une liste de courses dessinée comme les listes, qui suit chaque choix).
    return PageBase(
      entete: EnTeteFenetre(aide: Aides.apparence, retour: true, icone: Icons.palette_outlined, sousTitre: 'Gérer › Paramètres', titre: 'Apparence'),
      corps: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
        // 18/12/2026 : sans bandeau « Présentation » : les deux cadres sont titrés.
        ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            // 18/12/2026 (Aristide) : deux cadres, « Application » et « Listes », pour tenir sur une page.
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _Cadre(titre: 'Application', enfants: [
                ChoixDeroulant<String>(
                  libelle: 'Palette',
                  valeur: Charte.palette.nom,
                  choix: {for (final p in toutesLesPalettes) p.nom: p.nom},
                  apercus: {for (final p in toutesLesPalettes) p.nom: _Echantillon(p)},
                  apercuADroite: true,
                  onChange: (v) {
                    etat.choisirApparence(v);
                    Charte.choisirPalette(v);
                  },
                ),
                // 09/11/2026 (Aristide) : quatre images de fond, une par saison, au choix ou selon la date ; l'image
                // choisie s'affiche un instant dans un cadre.
                ChoixDeroulant<String>(
                  key: const ValueKey('saison-fond'),
                  libelle: 'Images de fond',
                  valeur: etat.saisonFond,
                  choix: {
                    'auto': 'Selon la saison (${_nomsSaisons[Etat.saisonDu(DateTime.now())]!.toLowerCase()})',
                    for (final s in _nomsSaisons.keys) s: _nomsSaisons[s]!,
                  },
                  onChange: (s) {
                    etat.choisirSaisonFond(s);
                    _montrerFond(context, etat.photoFond);
                  },
                ),
              ]),
              const SizedBox(height: 10),
              _Cadre(titre: 'Listes', enfants: [
                ChoixDeroulant<String>(
                  key: const ValueKey('palette-cadres'),
                  libelle: 'Palette des promotions, mesures, packagings',
                  valeur: cadresActuels,
                  choix: {if (cadresActuels.isEmpty) '': 'Personnalisée', for (final p in palettesCadres) p.$1: p.$1},
                  apercus: {
                    if (cadresActuels.isEmpty) '': _EchantillonCadres(cadres),
                    for (final p in palettesCadres) p.$1: _EchantillonCadres((p.$2, p.$3, p.$4)),
                  },
                  apercuADroite: true,
                  onChange: (v) {
                    final p = palettesCadres.firstWhere((p) => p.$1 == v);
                    etat.choisirCouleur('promo', p.$2);
                    etat.choisirCouleur('mesure', p.$3);
                    etat.choisirCouleur('lot', p.$4);
                  },
                ),
                // 18/12/2026 (Aristide) : un seul choix pour les icônes des titres (avant : une case et le débordement).
                ChoixDeroulant<String>(
                  key: const ValueKey('icones-listes'),
                  libelle: 'Icônes des titres',
                  valeur: !etat.iconesListes ? 'sans' : (etat.debordIcones == 'aucun' ? 'minimum' : etat.debordIcones),
                  choix: const {'sans': 'Sans icône', 'normal': 'Icône normale', 'reduit': 'Icône réduite', 'minimum': 'Icône minimum'},
                  onChange: (v) {
                    if (v == 'sans') {
                      etat.montrerIconesListes(false);
                    } else {
                      etat.choisirDebordIcones(v == 'minimum' ? 'aucun' : v);
                      etat.montrerIconesListes(true);
                    }
                  },
                ),
                // 17/12/2026 (Aristide) : le zoom des listes et le tri de la préparation, gardés ; les boutons de la
                // préparation et des courses (loupe, A→Z) changent les mêmes réglages.
                ChoixDeroulant<int>(
                  key: const ValueKey('zoom-listes'),
                  libelle: 'Zoom',
                  valeur: etat.zoomListes,
                  choix: {for (var i = 0; i < Loupe.paliers.length; i++) i: Loupe.nom(i)},
                  onChange: etat.choisirZoomListes,
                ),
                ChoixDeroulant<String>(
                  key: const ValueKey('tri-preparation'),
                  libelle: 'Tri en préparation',
                  valeur: etat.triPreparation,
                  choix: const {'rayon': 'Rayons dans l\'ordre du catalogue', 'alpha': 'Rayons par ordre alphabétique'},
                  onChange: etat.choisirTriPreparation,
                ),
              ]),
            ]),
          ),
        ],
      ]),
      // 17/12/2026 (Aristide) : l'aperçu reste visible en bas de l'écran, quel que soit le nombre de réglages ; il
      // suit aussi le zoom et le tri choisis (au plus 40 % de la hauteur, avec son propre défilement).
      bas: [
        GroupeRetractable(cle: 'apparence/apercu', titre: 'Aperçu', icone: Icons.visibility_outlined, enfants: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 8),
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(Loupe.paliers[etat.zoomListes])),
                child: _ExempleListe(
                    icones: etat.iconesListes,
                    taille: Etat.tailleDebord(etat.debordIcones),
                    cadres: cadres,
                    palette: Charte.palette.nom,
                    alpha: etat.triPreparation == 'alpha'),
              ),
            ),
          ),
        ]),
      ],
    );
  }
}

/// Exemple d'une liste de courses, dessiné comme les listes (lignes d'article de 30 points, codes de promotion
/// et de packaging en couleur, quantité à droite), qui suit les trois choix de l'Apparence. 05/11/2026 (Aristide) :
/// sans cadre ni bandeau de titre, comme dans les listes.
class _ExempleListe extends StatelessWidget {
  // Les choix sont passés en paramètres : l'aperçu se redessine dès que l'un change (la case des icônes
  // ne le rafraîchissait pas, 03/11/2026).
  const _ExempleListe({required this.icones, required this.taille, required this.cadres, required this.palette, this.alpha = false});
  final bool alpha;
  final bool icones;
  final double taille;
  final (int, int, int) cadres;
  final String palette;

  @override
  Widget build(BuildContext context) {
    final promo = Color(cadres.$1), mesure = Color(cadres.$2), lot = Color(cadres.$3);
    final hauteur = Charte.ligne * MediaQuery.textScalerOf(context).scale(16) / 16;
    Widget code(String t, Color c) => Container(
          height: hauteur,
          constraints: const BoxConstraints(minWidth: 30),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Text(t, style: Charte.texte(13, gras: true, couleur: c)),
        );
    // Même dessin que LigneArticle (travail.dart).
    Widget ligne(String nom, int quantite, List<Widget> codes) => Container(
          height: hauteur,
          padding: const EdgeInsets.only(left: 6, right: 6),
          foregroundDecoration: BoxDecoration(border: Border(bottom: BorderSide(color: Charte.separateurLigne))),
          child: Row(children: [
            Expanded(child: Text(nom, maxLines: 1, overflow: TextOverflow.ellipsis, style: Charte.texte(16))),
            ...codes,
            SizedBox(
              width: 30,
              child: Text('$quantite',
                  textAlign: TextAlign.right,
                  style: Charte.texte(15, gras: quantite > 1, couleur: quantite > 1 ? Charte.encre : Charte.texteSecondaire)),
            ),
          ]),
        );
    List<Widget> section(String rayon, String secteur, List<Widget> lignes) {
      final picto = icones ? cleSecteur(rayon, secteur) : null;
      final enfants = [
        TitreGroupe(nom: secteur, pictoDebordant: picto, pictoGauche: 4, pictoTaille: taille, nombre: lignes.length),
        ...lignes,
      ];
      return picto == null ? enfants : [SectionDebordante(picto: picto, gauche: 4, taille: taille, enfants: enfants)];
    }

    if (alpha) {
      // 18/12/2026 : rayons par ordre alphabétique (Crèmerie avant Fruits et légumes), mêmes bandeaux.
      return Column(key: const ValueKey('exemple-apparence'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ...section('Crèmerie', 'Yaourts et desserts', [
          ligne('Yaourts nature', 1, [code('LOT3+1', promo), code('×12', lot)]),
        ]),
        ...section('Crèmerie', 'Lait', [
          ligne('Lait demi-écrémé', 2, [code('1l', mesure), code('×6', lot)]),
        ]),
        ...section('Fruits et légumes', 'Fruits', [
          ligne('Pommes Golden', 1, [code('kg', mesure)]),
          ligne('Bananes', 2, [code('PX1,99€', promo)]),
        ]),
      ]);
    }
    return Column(key: const ValueKey('exemple-apparence'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ligne('Bananes', 2, [code('PX1,99€', promo)]),
        ligne('Lait demi-écrémé', 2, [code('1l', mesure), code('×6', lot)]),
        ligne('Pommes Golden', 1, [code('kg', mesure)]),
        ligne('Yaourts nature', 1, [code('LOT3+1', promo), code('×12', lot)]),
      ]);
    }
    return Column(key: const ValueKey('exemple-apparence'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Rayons et secteurs du catalogue commun (V2 et suivantes), avec leurs icônes maison.
      ...section('Fruits et légumes', 'Fruits', [
        ligne('Pommes Golden', 1, [code('kg', mesure)]),
        ligne('Bananes', 2, [code('PX1,99€', promo)]),
      ]),
      ...section('Crèmerie', 'Yaourts et desserts', [
        ligne('Yaourts nature', 1, [code('LOT3+1', promo), code('×12', lot)]),
      ]),
      ...section('Crèmerie', 'Lait', [
        ligne('Lait demi-écrémé', 2, [code('1l', mesure), code('×6', lot)]),
      ]),
    ]);
  }
}

/// Un cadre titré (titre sur la bordure, comme les zones de saisie) qui regroupe des réglages (18/12/2026).
class _Cadre extends StatelessWidget {
  const _Cadre({required this.titre, required this.enfants});
  final String titre;
  final List<Widget> enfants;

  @override
  Widget build(BuildContext context) => InputDecorator(
        decoration: InputDecoration(
          labelText: titre,
          labelStyle: Charte.texte(17, gras: true, couleur: Charte.encre),
          floatingLabelBehavior: FloatingLabelBehavior.always,
          contentPadding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < enfants.length; i++) ...[if (i > 0) const SizedBox(height: 8), enfants[i]],
        ]),
      );
}

/// Les trois couleurs d'une palette des cadres, côte à côte.
class _EchantillonCadres extends StatelessWidget {
  const _EchantillonCadres(this.couleurs);
  final (int, int, int) couleurs;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final c in [couleurs.$1, couleurs.$2, couleurs.$3]) Container(width: 26, height: 22, color: Color(c)),
        ]),
      );
}

/// Gérer › Paramètres › Données : listes exemples, puis suppression automatique des archives.
class EcranDonnees extends _EcranVivant {
  const EcranDonnees({super.key});

  @override
  Widget construire(BuildContext context) {
    final etat = Etat.instance;
    return _page('Gérer › Paramètres', 'Données', Icons.storage_outlined, aide: Aides.donnees, [
      LigneMenu(
        key: const ValueKey('menu-sauvegardes'),
        icone: Icons.save_outlined,
        titre: 'Sauvegardes',
        sousTitre: 'Copies automatiques, sauvegarder maintenant, restaurer',
        onTap: () => Nav.aller<void>(context, const EcranSauvegardes()),
      ),
      LigneMenu(
        icone: Icons.playlist_add_check,
        titre: 'Mes achats habituels',
        sousTitre: 'Produits présents ${etat.prelistePresencesMin} fois sur les ${etat.prelisteSur} dernières courses',
        onTap: () => _reglerPreliste(context, etat),
      ),
      LigneMenu(
        icone: Icons.inventory_2_outlined,
        titre: 'Passage de l\'historique aux archives',
        sousTitre: etat.delaiHistorique == 0 ? 'Jamais : les courses restent dans l\'historique' : 'Après ${etat.delaiHistorique} mois',
        onTap: () async {
          final v = await choisirDansListe<int>(context,
              titre: 'Archiver les courses après', choix: const {1: '1 mois', 2: '2 mois', 3: '3 mois', 6: '6 mois', 12: '1 an', 0: 'Jamais'});
          if (v != null) etat.reglerDelaiHistorique(v);
        },
      ),
      LigneMenu(
        icone: Icons.timer_outlined,
        titre: 'Suppression automatique des archives',
        sousTitre: etat.delaiArchives == 0 ? 'Jamais : les archives sont gardées' : 'Après ${etat.delaiArchives} mois',
        onTap: () async {
          final v = await choisirDansListe<int>(context,
              titre: 'Supprimer les archives après', choix: const {0: 'Jamais', 6: '6 mois', 12: '1 an', 24: '2 ans', 60: '5 ans'});
          if (v != null) etat.reglerDelaiArchives(v);
        },
      ),
      LigneMenu(
        icone: Icons.receipt_long_outlined,
        titre: 'Journal de l\'appareil',
        sousTitre: 'Ouvertures et fermetures, avec l\'état de la base',
        onTap: () => _journal(context),
      ),
    ], actions: [
      ActionLigne(Icons.restore, 'Remettre les listes exemples', () => _exemples(context)),
    ]);
  }
}

Future<void> _reglerPreliste(BuildContext context, Etat etat) async {
  var presences = etat.prelistePresencesMin;
  var sur = etat.prelisteSur;
  final ok = await volet<bool>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, maj) => corpsVolet(
        titre: 'Mes achats habituels',
        contenu: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Un article fait partie de vos achats habituels s\'il figure au moins', style: Charte.texte(15)),
            _Compteur(valeur: presences, min: 1, max: sur, onChange: (v) => maj(() => presences = v)),
            Text('fois sur les dernières courses du magasin, au nombre de', style: Charte.texte(15)),
            _Compteur(valeur: sur, min: presences, max: 20, onChange: (v) => maj(() => sur = v)),
          ],
        ),
        boutons: [
          Bouton(texte: 'Annuler', onTap: () => Navigator.of(ctx).pop(false)),
          Bouton(texte: 'Valider', plein: true, onTap: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    ),
  );
  if (ok == true) etat.reglerPreliste(presences, sur);
}

class _Compteur extends StatelessWidget {
  const _Compteur({required this.valeur, required this.min, required this.max, required this.onChange});
  final int valeur;
  final int min;
  final int max;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: SelecteurQuantite(quantite: valeur, onChange: (v) => onChange(v.clamp(min, max))),
      );
}

/// Gérer › Courses › Types de promotion : chacun dans un petit cadre, tous de la couleur des promotions
/// (Gérer › Paramètres › Apparence). Touchez un type pour le modifier ou le supprimer.
class EcranTypesPromotion extends StatelessWidget {
  const EcranTypesPromotion({super.key});

  Future<void> _agir(BuildContext context, TypePromotion t) => menuActions(context, titre: t.nom, actions: [
        ActionLigne(Icons.edit_outlined, 'Modifier le nom et le code', () async {
          final etat = Etat.instance;
          final nom = await demanderTexte(context, titre: 'Nom du type de promotion', initial: t.nom);
          if (nom == null || nom.isEmpty || !context.mounted) return;
          final code = await demanderTexte(libelle: 'Code', context, titre: 'Code court (3 caractères)', initial: t.code);
          if (code == null || code.isEmpty) return;
          etat.modifierTypePromotion(t, nom: nom, code: code.length > 4 ? code.substring(0, 4) : code);
        }),
        ActionLigne(Icons.delete_outline, 'Supprimer ce type', () async {
          final ok = await confirmer(context,
              titre: 'Supprimer « ${t.nom} » ?',
              contenu: Text('Il ne sera plus proposé. Les listes déjà faites gardent leurs promotions.', style: Charte.texte(16)),
              plein: 'Garder',
              contour: 'Supprimer');
          if (ok == true) Etat.instance.supprimerTypePromotion(t);
        }, danger: true),
      ]);

  @override
  Widget build(BuildContext context) {
    final etat = Etat.instance;
    return ListenableBuilder(
      listenable: etat,
      builder: (context, _) => PageBase(
        entete: EnTeteFenetre(
          retour: true,
          icone: Icons.local_offer_outlined,
          sousTitre: 'Gérer › Courses',
          titre: 'Types de promotion',
          aide: Aides.typesPromotion,
          actions: [
            ActionLigne(Icons.add, '+ Nouveau type', () async {
              final nom = await demanderTexte(context, titre: 'Nouveau type de promotion', aide: 'Nom (ex. : Bon de réduction)');
              if (nom == null || nom.isEmpty || !context.mounted) return;
              final code = await demanderTexte(context,
                  titre: 'Code court (3 caractères)', initial: nom.substring(0, nom.length < 3 ? nom.length : 3).toUpperCase());
              if (code == null || code.isEmpty) return;
              etat.ajouterTypePromotion(code.length > 4 ? code.substring(0, 4) : code, nom, '');
            }),
          ],
        ),
        corps: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            for (final t in etat.typesPromotion)
              LigneMenu(
                titre: t.nom,
                sousTitre: 'code ${t.code}',
                onTap: () => _agir(context, t),
              ),
          ],
        ),
      ),
    );
  }
}

/// Petits cadres identiques, texte au centre, tous de la même couleur ; trois par ligne.
class GrilleCadres extends StatelessWidget {
  const GrilleCadres({super.key, required this.cadres, required this.couleur});
  final List<(String, VoidCallback)> cadres;
  final Color couleur;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          final largeur = (c.maxWidth - 16) / 3;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (texte, onTap) in cadres)
                SizedBox(
                  width: largeur,
                  height: 48,
                  child: Material(
                    color: Color.alphaBlend(couleur.withValues(alpha: 0.18), Charte.fond),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: BorderSide(color: couleur, width: 1.5)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onTap,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(texte,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Charte.texte(14, gras: true)),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
}

/// Petit carré de la couleur d'une famille de types (promotions, mesures, packagings).
class PastilleType extends StatelessWidget {
  const PastilleType(this.couleur, {super.key});
  final Color couleur;

  @override
  Widget build(BuildContext context) => Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: Color.alphaBlend(couleur.withValues(alpha: 0.25), Charte.fond),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: couleur, width: 1.5),
        ),
      );
}

String _pluriel(int n, String mot) => '$n $mot${n > 1 ? 's' : ''}';

/// Case à cocher d'une option, sur toute la largeur.
class _Option extends StatelessWidget {
  const _Option({required this.texte, required this.coche, required this.onChange});
  final String texte;

  // 02/11/2026 (Aristide) : les explications des options passent dans l'aide.
  final bool coche;
  final ValueChanged<bool> onChange;

  // 03/11/2026 (Aristide) : une case de réglage, entourée comme les zones de saisie.
  @override
  Widget build(BuildContext context) => CaseModale(texte: texte, coche: coche, onChange: onChange);
}


/// Gérer › Courses › Types de mesure (poids, volume, à la pièce…) ou Types de packaging (lots de 2 à 10…),
/// dans de petits cadres de la couleur choisie dans Gérer › Paramètres › Apparence.
class EcranTypesPackaging extends StatelessWidget {
  const EcranTypesPackaging({super.key, this.lots = true});

  /// Vrai : les packagings (lots) ; faux : les mesures.
  final bool lots;

  /// Actions sur un format : correction du libellé (pour tous ses articles), fusion, articles, suppression.
  Future<void> _agir(BuildContext context, Etat etat, String id) async {
    final k = etat.packaging(id);
    if (k == null) return;
    final n = etat.nbProduitsAvecPackaging(id);
    String? action;
    await menuActions(context, titre: k.libelle, actions: [
      ActionLigne(Icons.edit_outlined, 'Modifier le libellé (pour ses $n articles)', () => action = 'renommer'),
      ActionLigne(Icons.merge, 'Fusionner avec un autre', () => action = 'fusionner'),
      ActionLigne(Icons.list, 'Voir les $n articles', () => action = 'articles'),
      ActionLigne(Icons.delete_outline, 'Supprimer', () => action = 'supprimer', danger: true),
    ]);
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'renommer':
        final nom = await demanderTexte(libelle: 'Libellé', context, titre: 'Libellé', initial: k.libelle, aide: lots ? 'Ex. : Lot de 4' : 'Ex. : 500 g, 75 cl');
        if (nom != null && nom.isNotEmpty) etat.renommerPackaging(id, nom);
      case 'fusionner':
        final autres = lots ? etat.typesLot : etat.typesMesure;
        final cible = await choisirDansListe<String>(context,
            titre: 'Remplacer « ${k.libelle} » par', choix: {for (final x in autres) if (x != id) x: etat.packaging(x)?.libelle ?? ''});
        if (cible != null) etat.fusionnerPackaging(id, cible);
      case 'articles':
        await modale(
          context,
          titre: '${k.libelle} · $n articles',
          icone: lots ? Icons.inventory_2_outlined : Icons.scale_outlined,
          oui: null,
          non: null,
          contenu: (_, __) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final p in etat.produitsAvecPackaging(id))
                Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(p.nom, style: Charte.texte(15))),
            ],
          ),
        );
      case 'supprimer':
        final ok = await confirmer(context,
            titre: 'Supprimer « ${k.libelle} » ?',
            contenu: Text('Il ne sera plus proposé pour ses $n articles. Les listes déjà faites le gardent.', style: Charte.texte(16)),
            plein: 'Garder',
            contour: 'Supprimer');
        if (ok == true) etat.supprimerPackaging(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final etat = Etat.instance;
    return ListenableBuilder(
      listenable: etat,
      builder: (context, _) {
        final ids = lots ? etat.typesLot : etat.typesMesure;
        return PageBase(
          entete: EnTeteFenetre(
              retour: true,
              icone: lots ? Icons.inventory_2_outlined : Icons.scale_outlined,
              sousTitre: 'Gérer › Courses',
              titre: lots ? 'Types de packaging' : 'Types de mesure',
              aide: lots ? Aides.typesPackaging : Aides.typesMesure,
              actions: [
                ActionLigne(Icons.add, lots ? '+ Nouveau packaging' : '+ Nouvelle mesure', () async {
                  final nom = await demanderTexte(libelle: 'Libellé', context,
                      titre: lots ? 'Nouveau packaging' : 'Nouvelle mesure', aide: lots ? 'Ex. : Lot de 12' : 'Ex. : 500 g, 75 cl');
                  if (nom == null || nom.isEmpty) return;
                  // Un packaging est un lot : « 12 » devient « Lot de 12 ».
                  final libelle = lots && !Etat.estLot(nom) ? 'Lot de ${nom.replaceFirst(RegExp(r'^de\s+', caseSensitive: false), '')}' : nom;
                  etat.ajouterTypePackaging(libelle);
                  etat.trierTypesPackaging();
                }),
              ]),
          corps: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              for (final id in ids)
                if (etat.packaging(id) case final k?)
                  LigneMenu(
                    titre: k.libelle,
                    sousTitre: _pluriel(etat.nbProduitsAvecPackaging(id), 'article'),
                    onTap: () => _agir(context, etat, id),
                  ),
            ],
          ),
        );
      },
    );
  }
}

/// Pastille d'une palette : ses teintes, du plus foncé au plus pâle, et son nom.
/// Échantillon d'une palette : ses quatre niveaux, du plus foncé au plus clair (ceux de [Charte.niveau]).
class _Echantillon extends StatelessWidget {
  const _Echantillon(this.palette);
  final Palette palette;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), border: Border.all(color: palette.accent)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            // 02/11/2026 (Aristide) : sans la teinte sombre, les quatre niveaux clairs des bandeaux.
            for (final t in Charte.eclaircis) Container(width: 22, height: 22, color: Color.lerp(palette.accentFonce, Charte.blanc, t)),
          ]),
        ),
      );
}

/// Journal de l'appareil : à copier pour Claude quand des données semblent perdues.
Future<void> _journal(BuildContext context) async {
  final lignes = Etat.instance.journalAppareil;
  final copier = await confirmer(
    context,
    titre: 'Journal de l\'appareil',
    icone: Icons.receipt_long_outlined,
    contenu: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 420),
      child: SingleChildScrollView(
        child: SelectableText(lignes.isEmpty ? 'Rien encore.' : lignes.take(60).join('\n\n'),
            style: Charte.texte(12, couleur: Charte.texteSecondaire)),
      ),
    ),
    plein: 'Fermer',
    contour: 'Copier',
  );
  if (copier == true) await Clipboard.setData(ClipboardData(text: lignes.join('\n')));
}
