part of '../travail.dart';


/// Écran 3 — Construction par secteur. Chaque action est enregistrée ; quitter ne perd rien.
class EcranConstruction extends StatefulWidget {
  const EcranConstruction({super.key, required this.listeId});
  final String listeId;

  /// Après un ajout par la recherche, le volet « Promo » s'ouvre (04/11/2026) ; coupé par certains essais.
  static bool promoApresRecherche = true;

  /// 15/11/2026 : le bouton « Recette » (ingrédients d'une recette à cocher) ; démonstration d'abord, puis toutes
  /// les versions le 17/11/2026 (Aristide). Coupé par certains essais.
  static bool recettes = true;

  /// 17/12/2026 (Aristide) : bouton du bandeau, à côté de « Recette » et de la loupe ; 18/12 : les secteurs par
  /// ordre alphabétique de leur nom (mêmes bandeaux de secteur) ; un second appui revient à l'ordre du catalogue. Réglage gardé,
  /// aussi dans Gérer › Paramètres › Apparence.
  static bool get alphabetique => Etat.instance.triPreparation == 'alpha';
  static set alphabetique(bool a) => Etat.instance.choisirTriPreparation(a ? 'alpha' : 'rayon');

  /// 20/12/2026 (Aristide) : les articles regroupés par rayon (par défaut, un bandeau par rayon) ou par secteur ;
  /// bouton de l'en-tête et Gérer › Paramètres › Apparence. Le tri A→Z porte alors sur le nom du rayon.
  static bool get parRayon => Etat.instance.presentationPreparation == 'rayon';
  static set parRayon(bool r) => Etat.instance.choisirPresentationPreparation(r ? 'rayon' : 'secteur');

  @override
  State<EcranConstruction> createState() => _EcranConstructionState();
}

/// Préparation : la recherche, puis la liste condensée, la même que pendant les courses : de minces bandeaux
/// de secteur dans l'ordre du parcours (liste simple : sans bandeaux, dans l'ordre de saisie), des lignes de 30.
/// Toucher une ligne ouvre son volet (packaging, promotion, consigne) ; − et + règlent la quantité ;
/// un appui long (ou la quantité 0) retire l'article.
class _EcranConstructionState extends State<EcranConstruction> {
  final etat = Etat.instance;
  final _defilement = ScrollController();
  final _lignes = <String, GlobalKey>{};

  /// Article signalé après une recherche (fond coloré quelques secondes).
  String? _surligne;

  /// 21/12/2026 (Aristide) : l'article ajouté ou retiré se voit : flash de sa ligne (couleur de la palette à
  /// l'ajout ; gris puis repli au retrait). Produit → (numéro du flash, retrait).
  final _flashs = <String, (int, bool)>{};
  int _numeroFlash = 0;

  void _flasher(String produitId, {bool retrait = false}) {
    if (mounted) setState(() => _flashs[produitId] = (++_numeroFlash, retrait));
  }

  final _cleRecherche = GlobalKey();

  /// Éléments montrés par la visite guidée (aide dynamique, 22/12/2026).
  final _cleVisite = {for (final n in ['recette', 'recettes', 'oublies', 'presentation', 'tri', 'prete']) n: GlobalKey()};

  /// Aide dynamique : visite guidée de la préparation, sur l'écran réel (essai dans la démo, 22/12/2026).
  void _visite(Liste l) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_panneau != null) setState(() => _panneau = null);
    // Premier bandeau et première ligne visibles de la liste.
    GlobalKey? bandeau, ligne;
    for (final k in _bandeaux.values) {
      final r = _rectDe(k.currentContext);
      if (r != null && (bandeau == null || r.top < _rectDe(bandeau.currentContext)!.top)) bandeau = k;
    }
    for (final g in l.lignes) {
      final k = _lignes[g.produitId];
      final r = _rectDe(k?.currentContext);
      if (k != null && r != null && (ligne == null || r.top < _rectDe(ligne.currentContext)!.top)) ligne = k;
    }
    final parRayon = EcranConstruction.parRayon;
    lancerVisite(context, [
      introduction('Préparer une liste de courses'),
      EtapeVisite(_cleRecherche, 'Ajouter un article', 'Trois lettres, puis touchez l\'article ; deux touchers : avec sa promotion.'),
      if (ligne != null)
        EtapeVisite(ligne, 'Un article', '− et + : la quantité. Toucher la ligne : marque, promotion, consigne.'),
      EtapeVisite(_cleVisite['prete']!, 'Liste prête', 'Valider la liste : elle part dans les courses.'),
      EtapeVisite(_cleVisite['recettes']!, 'Recettes choisies', 'Leurs ingrédients, à cocher.'),
      EtapeVisite(_cleVisite['oublies']!, 'Oubliés et manquants', 'Ceux des dernières courses dans ce magasin, à reprendre.'),
      if (bandeau != null)
        EtapeVisite(bandeau, 'Autres produits', 'Ce que vous achetez d\'habitude dans ${parRayon ? 'ce rayon' : 'ce secteur'}.'),
      EtapeVisite(_cleVisite['presentation']!, parRayon ? 'Par rayon' : 'Par secteur', 'Changer le regroupement des articles.'),
      EtapeVisite(_cleVisite['tri']!, 'A→Z', 'Ordre du magasin ou ordre alphabétique.'),
      EtapeVisite(_cleVisite['recette']!, 'Recette', 'Ajouter d\'un coup les ingrédients d\'une recette.'),
    ], aideTexte: () => montrerAide(context, etat.nomListe(l), Aides.preparation));
  }

  /// Articles dont l'étiquette volante n'est pas encore arrivée : leur ligne est sans libellé (22/12/2026).
  final _enVol = <String>{};

  /// Texte de l'étiquette affiché dans la zone de recherche, du choix jusqu'à l'arrivée dans la liste.
  String? _annonce;

  /// 21/12/2026 (Aristide, proposition 3) : à l'ajout, une étiquette au nom de l'article vole de l'endroit touché
  /// jusqu'à sa ligne dans la liste, qui s'allume à l'arrivée.
  /// Retrait (26/12/2026, Aristide) : l'étiquette part de la ligne, qui se replie, vole jusqu'au titre et éclate.
  void _voler(String produitId, Rect? depuis, {bool retrait = false}) {
    final ligne = _rectDe(_lignes[produitId]?.currentContext);
    final nom = etat.produit(produitId)?.nom;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    // Retrait (26/12/2026, Aristide) : l'étiquette vole jusqu'à la zone de recherche, en haut de la liste, où elle
    // éclate.
    final autre = retrait ? _rectDe(_cleRecherche.currentContext) : depuis;
    if (autre == null || ligne == null || nom == null || overlay == null) {
      _enVol.remove(produitId);
      if (_annonce != null) setState(() => _annonce = null);
      return _flasher(produitId, retrait: retrait);
    }
    late final OverlayEntry entree;
    entree = OverlayEntry(
      builder: (_) => _EtiquetteVolante(
        nom: nom,
        depuis: retrait ? ligne : autre,
        vers: retrait ? autre : ligne,
        retrait: retrait,
        fin: () {
          entree.remove();
          _enVol.remove(produitId);
          if (!retrait) _flasher(produitId);
          if (mounted && _annonce != null) setState(() => _annonce = null);
        },
      ),
    );
    overlay.insert(entree);
    if (retrait) _flasher(produitId, retrait: true);
  }

  Liste? get liste => etat.liste(widget.listeId);

  /// 20/12/2026 (Aristide) : à chaque ouverture de la préparation, les recettes choisies et les manquants des
  /// dernières courses sont recalculés (à chaque affichage) et leurs bandeaux rouverts, pour ne rien manquer.
  @override
  void initState() {
    super.initState();
    Retractables.i.fixer(const ['preparer/recettes', 'preparer/manquants'], true);
  }

  @override
  void dispose() {
    _defilement.dispose();
    _filtreRecettes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: etat,
      builder: (context, _) {
        final l = liste;
        if (l == null) {
          return PageBase(
            entete: const EnTeteFenetre(retour: true, titre: 'Liste'),
            corps: Center(child: Text("Cette liste n'existe plus.", style: Charte.texte(16))),
          );
        }
        final simple = etat.estSimple(l);
        final n = l.lignes.length;
        String ou(Produit p) {
          final s = etat.secteurDe(l.magasinId, p.id);
          if (s == null) return 'Non placé dans ce magasin';
          return '${etat.rayon(s.rayonId)?.nom ?? ''} › ${s.nom}';
        }

        return PageBase(
          clavierParDessus: true,
          entete: EnTeteFenetre(
            retour: true,
            titre: etat.nomListe(l),
            sousTitre: '${simple ? 'Liste simple · ' : ''}$n article${n > 1 ? 's' : ''} · '
                '${etat.coursesPrevues(l).isEmpty ? etat.creeeLe(l) : etat.coursesPrevues(l)}',
            aide: simple ? Aides.listeSimple : Aides.preparation,
            // 22/12/2026 (Aristide) : aide dynamique ; la préparation a sa visite détaillée (23/12 : partout).
            onAide: simple || !aideDynamiqueActive ? null : () => _visite(l),
            // 15/11/2026 (Aristide) : bouton « Recette » en bas à droite de l'en-tête (toutes les versions depuis le 17/11/2026).
            droite: EcranConstruction.recettes
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    KeyedSubtree(
                      key: _cleVisite['recette'],
                      child: KeyedSubtree(
                      key: const ValueKey('bouton-recette'),
                      child: _BoutonBascule(
                        actif: false,
                        image: 'assets/recettes/livre-de-cuisine.png', // 30/11/2026 : livre d'Aristide
                        libelle: 'Ajouter les ingrédients d\'une recette',
                        onTap: () => _recette(l),
                      ),
                    ),
                    ),
                    _boutonPresentation(),
                    _boutonAlphabetique(),
                    boutonLoupe(() => setState(() {})),
                  ])
                : Row(mainAxisSize: MainAxisSize.min,
                    children: [_boutonPresentation(), _boutonAlphabetique(), boutonLoupe(() => setState(() {}))]),
            actions: [
              ActionLigne(Icons.event_outlined, 'Changer le magasin ou la date', () => changerMagasinEtDate(context, l)),
              ActionLigne(Icons.mail_outline, 'Envoyer par mail', () async {
                final a = await choisirDestinataires(context);
                if (a == null) return;
                final r = messageEnvoi(await envoyerListe(etat, l, a: a), a.length);
                if (r != null && context.mounted) Nav.message(context, r);
              }),
            ],
          ),
          haut: [
            KeyedSubtree(
              key: _cleRecherche,
              child: ChampRecherche(
              key: ValueKey('recherche-${l.id}'),
              produits: () => etat.produitsVisibles,
              detail: ou,
              aide: 'Ajouter un article',
              annonce: _annonce,
              onFocus: () {
                if (_panneau != null) setState(() => _panneau = null);
              }, // raccourci : le bouton des consignes est à droite (21/12/2026)
              // 27/12/2026 (Aristide) : un toucher ajoute l'article sans proposer de promotion ; deux touchers
              // rapides l'ajoutent et ouvrent sa promotion.
              onChoix: (p) => _ajouter(l, p),
              onDoubleChoix: (p) => _ajouter(l, p, avecPromo: true),
              // « nut » → Pâte à tartiner chocolat · Nutella : l'article générique, avec sa marque.
              onMarque: (p, marque) {
                if (etat.ligne(l, p.id) == null) etat.ajouterLigne(l, p.id);
                _ajouter(l, etat.changerMarque(l, p, marque));
              },
              onDoubleMarque: (p, marque) {
                if (etat.ligne(l, p.id) == null) etat.ajouterLigne(l, p.id);
                _ajouter(l, etat.changerMarque(l, p, marque), avecPromo: true);
              },
              onNouveau: (nom) async {
                final p = await nouveauProduit(context, nom: nom);
                if (p == null || !mounted) return;
                _ajouter(l, p);
              },
              droite: Row(mainAxisSize: MainAxisSize.min, children: [
                KeyedSubtree(key: _cleVisite['recettes'], child: _boutonPanneau(l, 'recettes')),
                const SizedBox(width: 6),
                KeyedSubtree(key: _cleVisite['oublies'], child: _boutonPanneau(l, 'oublies')),
              ]),
            ),
            ),
            Container(height: 1, color: Charte.separateurZone),
            // 21/12/2026 (Aristide) : deux boutons poussoirs à droite de la recherche, chacun ouvre son panneau (au plus
            // la moitié de l'écran) : les recettes choisies, ou les oubliés et manquants ; la liste garde toute la place.
            if (_panneau case final pn?)
              ConstrainedBox(
                key: ValueKey('panneau-$pn'),
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height / 2),
                child: DecoratedBox(
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Charte.cadre, width: 2))),
                  child: SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                      ..._contenuPanneau(l, pn),
                    ]),
                  ),
                ),
              ),
          ],
          corps: l.lignes.isEmpty
              ? ListView(children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('Tapez le début du nom d\'un article dans le champ ci-dessus et touchez-le : il s\'ajoute à la liste.',
                        style: Charte.texte(16, couleur: Charte.texteSecondaire)),
                  ),
                ])
              : avecLoupe(
                  context,
                  ListView(
                  controller: _defilement,
                  padding: const EdgeInsets.only(bottom: 16),
                  children: simple
                      ? [for (final g in l.lignes) _ligne(l, g)]
                      : EcranConstruction.parRayon
                          ? _parRayon(l)
                          : [
                          // 12/11/2026 (Aristide) : en préparation, les secteurs dans l'ordre du catalogue (univers,
                          // rayons, secteurs), pas dans celui du parcours, qui ne sert qu'aux courses.
                          for (final x in etat.etapes(l, null,
                              ordreBase: EcranConstruction.alphabetique ? secteursOrdreAlphabetique(etat) : secteursOrdreCatalogue(etat)))
                           ...sectionSecteur(pictoEtape(x), 4, [
                            TitreGroupe(
                              key: _bandeaux.putIfAbsent(x.id, GlobalKey.new),
                              nom: x.nom,
                              nonPlace: x.nonPlace,
                              pictoDebordant: pictoEtape(x),
                              pictoGauche: 4,
                              // 13/11/2026 (Aristide) : plus le nombre d'articles commandés, mais un bouton « + N » :
                              // les articles du secteur pas encore commandés, à cocher pour les ajouter.
                              apres: _boutonAutres(l, x),
                              onTap: x.nonPlace
                                  ? () => placerNonPlaces(context, [for (final g in x.lignes) if (etat.produit(g.produitId) case final p?) p], liste: l)
                                  : null,
                            ),
                            for (final g in x.lignes) _ligne(l, g),
                            if (_proposes == x.id)
                              for (final p in _autres(l, x)) _ligneProposee(l, p),
                          ]),
                        ],
                ),
                ),
          bas: [
            KeyedSubtree(
                key: _cleVisite['prete'],
                child: BarreAction(boutons: [Bouton(texte: 'Liste prête', icone: Icons.check, plein: true, onTap: () => _valider(l))])),
          ],
        );
      },
    );
  }

  /// Présentation par rayon (20/12/2026) : un bandeau par rayon (ordre du catalogue, ou nom du rayon avec A→Z),
  /// ses articles dessous dans l'ordre de ses secteurs ; les articles non placés à la fin, comme par secteur.
  List<Widget> _parRayon(Liste l) {
    final etapes = etat.etapes(l, null, ordreBase: secteursOrdreCatalogue(etat));
    final ordre = <String>[];
    final lignes = <String, List<LigneListe>>{};
    final secteursDe = <String, List<Etape>>{};
    Etape? nonPlace;
    for (final x in etapes) {
      final r = x.secteur?.rayonId;
      if (r == null) {
        nonPlace = x;
        continue;
      }
      if (!lignes.containsKey(r)) ordre.add(r);
      (secteursDe[r] ??= []).add(x);
      lignes[r] ??= [];
    }
    if (EcranConstruction.alphabetique) {
      String nom(String id) => normaliser(etat.rayon(id)?.nom ?? '');
      ordre.sort((a, b) => nom(a).compareTo(nom(b)));
    }
    // 22/12/2026 (Aristide) : dans un rayon, les articles par secteur (ordre du parcours, ou A→Z), puis par ordre
    // alphabétique dans chaque secteur : les fruits de A à Z, puis les légumes de A à Z.
    String nomProduit(LigneListe g) => normaliser(etat.produit(g.produitId)?.nom ?? '');
    for (final r in ordre) {
      final secteurs = secteursDe[r]!;
      if (EcranConstruction.alphabetique) secteurs.sort((a, b) => normaliser(a.nom).compareTo(normaliser(b.nom)));
      for (final x in secteurs) {
        lignes[r]!.addAll([...x.lignes]..sort((a, b) => nomProduit(a).compareTo(nomProduit(b))));
      }
    }
    return [
      for (final r in ordre)
        ...() {
          final nom = etat.rayon(r)?.nom ?? '';
          final image = etat.iconesListes ? (picto.cleMaisonRayon(nom) ?? picto.cleRayon(nom)) : null;
          final cle = 'rayon-$r';
          // 20/12/2026 (Aristide) : « Autres produits » aussi par rayon : les articles de tous ses secteurs.
          return sectionSecteur(image, 4, [
            TitreGroupe(
                key: _bandeaux.putIfAbsent(cle, GlobalKey.new),
                nom: nom,
                pictoDebordant: image,
                pictoGauche: 4,
                apres: _boutonAutresDe(cle, nom, () => _autresRayon(l, r))),
            for (final g in lignes[r]!) _ligne(l, g),
            if (_proposes == cle)
              for (final p in _autresRayon(l, r)) _ligneProposee(l, p),
          ]);
        }(),
      if (nonPlace case final x?)
        TitreGroupe(
          key: _bandeaux.putIfAbsent(x.id, GlobalKey.new),
          nom: x.nom,
          nonPlace: true,
          onTap: () => placerNonPlaces(context, [for (final g in x.lignes) if (etat.produit(g.produitId) case final p?) p], liste: l),
        ),
      if (nonPlace case final x?)
        for (final g in x.lignes) _ligne(l, g),
    ];
  }

  /// Panneau ouvert : 'recettes', 'oublies' ou aucun ; décidé à la première image de la préparation.
  String? _panneau;

  /// Recette dont les ingrédients sont dépliés dans le panneau (une seule à la fois).
  String? _recetteOuverte;

  /// Contenu d'un panneau (vide : un mot pour le dire).
  List<Widget> _contenuPanneau(Liste l, String pn) {
    final w = pn == 'recettes' ? _recettesChoisies(l) : _manquants(l);
    if (w.isNotEmpty) return w;
    return [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Text(pn == 'recettes' ? 'Aucune recette choisie.' : 'Aucun oubli ni manquant aux dernières courses dans ce magasin.',
            style: Charte.texte(16, couleur: Charte.texteSecondaire)),
      ),
    ];
  }

  /// Ce qui reste à voir dans un panneau : recettes à traiter, ou oubliés et manquants pas encore repris.
  int _aVoir(Liste l, String pn) {
    if (pn == 'recettes') return etat.recettesDeListe(l).where((n) => n.etat == NoteRecette.aTraiter).length;
    final m = etat.manquantsDernieresCourses(l);
    return m == null ? 0 : m.$2.where((g) => etat.ligne(l, g.produitId) == null).length;
  }

  /// Bouton poussoir à droite de la recherche (21/12/2026, Aristide) : l'icône des recettes choisies ou celle des
  /// oubliés ; le chiffre dit ce qui reste à voir. Un seul panneau ouvert à la fois ; à l'arrivée dans la
  /// préparation, celui qui a quelque chose à voir s'ouvre seul (les recettes d'abord).
  Widget _boutonPanneau(Liste l, String pn) {
    // 21/12/2026 (Aristide) : aucun panneau ouvert par défaut.
    final n = _aVoir(l, pn);
    final ouvert = _panneau == pn;
    return Tooltip(
      message: pn == 'recettes' ? 'Recettes choisies' : 'Oubliés et manquants des dernières courses',
      child: InkWell(
        key: ValueKey('bouton-$pn'),
        borderRadius: BorderRadius.circular(22),
        onTap: () => setState(() => _panneau = ouvert ? null : pn),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            // 21/12/2026 (Aristide) : cadre foncé de la palette ; enfoncé, fond clair de la palette.
            color: ouvert ? Charte.niveau(1) : Charte.blanc,
            border: Border.all(color: Charte.cadre, width: 2),
          ),
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            imageCritere(pn == 'recettes' ? 'recettes-choisies' : 'articles-manquants', 32),
            if (n > 0)
              Positioned(
                right: -4,
                top: -4,
                child: Container(
                  key: ValueKey('pastille-$pn'),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: Charte.rouge, borderRadius: BorderRadius.circular(10)),
                  child: Text('$n', style: Charte.texte(12, gras: true, couleur: Charte.blanc)),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _boutonPresentation() => KeyedSubtree(
      key: _cleVisite['presentation'],
      child: KeyedSubtree(
        key: const ValueKey('bouton-presentation'),
        child: BoutonBasculeIcone(
          actif: !EcranConstruction.parRayon,
          icone: Icons.view_list_outlined,
          libelle: EcranConstruction.parRayon ? 'Présenter par secteur' : 'Présenter par rayon',
          onTap: () => setState(() => EcranConstruction.parRayon = !EcranConstruction.parRayon),
        ),
      ));

  /// 20/12/2026 (Aristide) : à la manière des recettes choisies, les articles oubliés et manquants aux dernières courses
  /// dans le magasin de la liste, cochés s'ils sont déjà dans la liste en cours ; cocher en ajoute un (avec sa
  /// marque et sa quantité), décocher le retire de la liste.
  List<Widget> _manquants(Liste l) {
    final m = etat.manquantsDernieresCourses(l);
    if (m == null) return const [];
    final (derniere, lignes) = m;
    return [
      BandeauRecettes(
        cle: 'preparer/manquants',
        cleBandeau: const ValueKey('manquants-dernieres-courses'),
        titre: 'Oubliés et manquants du ${jjmm(etat.dateCourses(derniere))}',
        icone: Icons.remove_shopping_cart_outlined,
        image: imageCritere('articles-manquants', 40), // icône d'Aristide (20/12/2026)
        lignes: [
          for (final g in lignes)
            if (etat.produit(g.produitId) case final p?)
              () {
                final dans = etat.ligne(l, p.id) != null;
                return Builder(builder: (cLigne) => InkWell(
                  key: ValueKey('manquant-${p.id}'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    if (dans) {
                      _retirerEnVue(l, p.id, depuis: _rectDe(cLigne));
                    } else {
                      final depuis = _rectDe(cLigne);
                      etat.reprendreManquant(l, g);
                      _amener(p.id, essais: 4, flash: _Effet.ajout, depuis: depuis);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                    child: Row(children: [
                      Icon(dans ? Icons.check_box : Icons.check_box_outline_blank,
                          key: ValueKey('manquant-case-${p.id}-${dans ? 'cochee' : 'vide'}'),
                          size: 22,
                          color: dans ? Charte.cadre : Charte.texteSecondaire),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                            [p.nom, if (etat.marque(g.marqueId)?.nom case final mq?) mq].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Charte.texte(16)),
                      ),
                    ]),
                  ),
                ));
              }(),
        ],
      ),
    ];
  }

  Widget _boutonAlphabetique() => KeyedSubtree(
      key: _cleVisite['tri'],
      child: KeyedSubtree(
        key: const ValueKey('bouton-alphabetique'),
        child: BoutonBasculeIcone(
          actif: EcranConstruction.alphabetique,
          icone: Icons.sort_by_alpha,
          libelle: EcranConstruction.alphabetique ? 'Ordre du catalogue' : 'Par ordre alphabétique',
          onTap: () => setState(() => EcranConstruction.alphabetique = !EcranConstruction.alphabetique),
        ),
      ));

  /// « Recettes choisies » (21/11/2026, Aristide) : en tête de la liste, sous la forme des secteurs, une ligne
  /// par recette de la note préparée du foyer : à traiter (toucher : ses ingrédients notés, pré-cochés), traitée
  /// (ajoutée à cette liste), ignorée (on a changé d'avis). Un appui long propose les autres gestes.
  List<Widget> _recettesChoisies(Liste l) {
    // Démonstration d'abord (avec les onglets Recettes et Cuisiner).
    final notes = Nav.avecCuisiner ? etat.recettesDeListe(l) : const <NoteRecette>[];
    if (notes.isEmpty) return const [];
    return [
      BandeauRecettes(cle: 'preparer/recettes', nombre: notes.length, lignes: [
        // 21/12/2026 (Aristide) : une petite liste de recettes ; toucher une recette déplie ses ingrédients (une
        // seule à la fois), à cocher ou décocher ici même, comme les oubliés.
        for (final n in notes) ...[
          _ligneRecette(l, n),
          if (_recetteOuverte == n.id) _IngredientsRecette(note: n, liste: l, etatEcran: this),
        ],
      ]),
    ];
  }

  /// Le même choix que la recherche quand elle trouve plusieurs articles (21/11/2026, Aristide) : les articles
  /// possibles avec leur rayon et secteur, puis « Créer », et « Ne pas l'acheter ».
  Future<void> _regler(Liste l, NoteRecette n, Map<String, dynamic> x) async {
    final nom = '${x['n']}';
    final vus = <String>{};
    final possibles = [
      for (final id in (x['c'] as List? ?? const [])) if (etat.produit('$id') case final p?) p,
      ...chercherProduits(etat.produitsVisibles, nom, max: 12),
    ].where((p) => vus.add(p.id)).toList();
    String ou(Produit p) {
      final s = etat.secteurCatalogue(p.id);
      return s == null ? 'Non placé' : '${etat.rayon(s.rayonId)?.nom ?? ''} › ${s.nom}';
    }

    final choix = await volet<Object>(
      context,
      builder: (ctx) => corpsVolet(
        titre: nom,
        contenu: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${x['t']}', style: Charte.texte(14, couleur: Charte.texteSecondaire)),
            const SizedBox(height: 6),
            for (final (i, p) in possibles.indexed)
              LigneMenu(key: ValueKey('regler-$i'), titre: p.nom, sousTitre: ou(p), onTap: () => Navigator.of(ctx).pop(p)),
            LigneMenu(
                key: const ValueKey('regler-creer'),
                titre: 'Créer « $nom »',
                icone: Icons.add_circle_outline,
                onTap: () => Navigator.of(ctx).pop('creer')),
            LigneMenu(
                key: const ValueKey('regler-abandon'),
                titre: 'Ne pas l\'acheter',
                icone: Icons.cancel_outlined,
                onTap: () => Navigator.of(ctx).pop('abandon')),
          ],
        ),
      ),
    );
    if (!mounted || choix == null) return;
    Produit? p;
    if (choix is Produit) {
      p = choix;
    } else if (choix == 'creer') {
      p = await nouveauProduit(context, nom: nom);
      if (p == null || !mounted) return;
    }
    etat.reglerIngredient(n, x);
    if (p == null) return;
    ajouterPourRecette(l, p, n.titre);
    _amener(p.id, essais: 4, flash: _Effet.ajout);
  }

  Widget _ligneRecette(Liste l, NoteRecette n) {
    final ignoree = n.etat == NoteRecette.ignoree;
    final actions = [
      if (n.etat == NoteRecette.aTraiter) ...[
        ActionLigne(Icons.cancel_outlined, 'Ignorer (j\'ai changé d\'avis)', () => etat.marquerRecette(n, NoteRecette.ignoree, l)),
      ],
      if (ignoree) ActionLigne(Icons.undo, 'Reprendre', () => etat.marquerRecette(n, NoteRecette.aTraiter, l)),
      ActionLigne(Icons.menu_book_outlined, 'Voir la recette', () => voirRecetteNotee(context, n)),
      // 21/12/2026 (Aristide) : une recette à traiter se retire de cette liste seulement.
      if (n.etat == NoteRecette.aTraiter)
        ActionLigne(Icons.remove_circle_outline, 'Retirer de cette liste', () => etat.masquerRecette(n, l))
      else
        ActionLigne(Icons.delete_outline, 'Effacer la recette', () => effacerRecetteChoisie(context, n), danger: true),
    ];
    return LigneRecetteChoisie(
      note: n,
      onTap: () => setState(() => _recetteOuverte = _recetteOuverte == n.id ? null : n.id),
      onLongPress: () => menuActions(context, titre: n.titre, actions: actions),
    );
  }

  Future<void> _traiterRecette(Liste l, NoteRecette n) async {
    final r = await recetteNotee(n);
    if (!mounted) return;
    if (r == null) {
      Nav.message(context, 'Cette recette n\'est plus dans le catalogue des recettes');
      return;
    }
    final (_, premier) = await cocherIngredientsRecette(context, l, r, note: n);
    if (!mounted || premier == null) return;
    // 21/11/2026 (Aristide) : l'écran va sur le premier ingrédient ajouté, sans le laisser en couleur.
    setState(() => _proposes = null);
    _amener(premier, essais: 4, flash: _Effet.ajout);
  }
  /// Secteur dont les articles non commandés sont déployés (un seul à la fois).
  String? _proposes;

  /// Bandeaux des secteurs, pour amener en haut de l'écran celui dont on déploie les autres produits.
  final _bandeaux = <String, GlobalKey>{};

  /// Articles du secteur qui ne sont pas dans la liste. 13/11/2026 (Aristide) : les habituels d'abord (déjà mis
  /// dans des listes, tous magasins ; les plus souvent pris en tête), puis les autres par ordre alphabétique.
  List<Produit> _autres(Liste l, Etape x) {
    final s = x.secteur;
    if (s == null) return const [];
    return _rangerAutres([for (final p in etat.produitsDuSecteur(s)) if (etat.ligne(l, p.id) == null) p]);
  }

  /// Articles du rayon (tous ses secteurs) qui ne sont pas dans la liste, même ordre que par secteur.
  List<Produit> _autresRayon(Liste l, String rayonId) {
    final vus = <String>{};
    return _rangerAutres([
      for (final s in etat.secteursVisibles(rayonId))
        for (final p in etat.produitsDuSecteur(s))
          if (etat.ligne(l, p.id) == null && vus.add(p.id)) p
    ]);
  }

  List<Produit> _rangerAutres(List<Produit> res) => res
    ..sort((a, b) {
      final u = b.nbUtilisations.compareTo(a.nbUtilisations);
      return u != 0 ? u : normaliser(a.nom).compareTo(normaliser(b.nom));
    });

  /// Bouton « Autres produits » du bandeau : un toucher déploie les articles non commandés, un autre les replie.
  Widget? _boutonAutres(Liste l, Etape x) => x.nonPlace ? null : _boutonAutresDe(x.id, x.nom, () => _autres(l, x));

  Widget? _boutonAutresDe(String id, String nomGroupe, List<Produit> Function() autres) {
    final ouvert = _proposes == id;
    if (!ouvert && autres().isEmpty) return null;
    // 17/11/2026 (Aristide) : le bouton occupe toute la hauteur du bandeau sans la changer : il prend dans la
    // rangée la place du texte du titre et déborde sur les marges haute et basse (4 + 4) du bandeau.
    final titre = TextPainter(
      text: TextSpan(text: 'Ag', style: Charte.texte(14, gras: true)),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
    )..layout();
    final place = titre.height;
    titre.dispose();
    final bande = place + 8;
    final libelle = TextPainter(
      text: TextSpan(text: 'Autres produits', style: Charte.texte(13, gras: true)),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
    )..layout();
    // 17/11/2026 : marge d'arrondi ; le libellé ne passe jamais à la ligne (il était coupé sous Windows).
    final largeur = libelle.width.ceilToDouble() + 24 + 6;
    libelle.dispose();
    return SizedBox(
      width: largeur,
      height: place,
      child: OverflowBox(
        minHeight: bande,
        maxHeight: bande,
        child: Semantics(
          button: true,
          label: ouvert ? 'Replier les autres produits de $nomGroupe' : 'Autres produits de $nomGroupe',
          child: Material(
            color: ouvert ? Charte.cadre : Charte.blanc,
            shape: StadiumBorder(side: BorderSide(color: Charte.cadre, width: 1.5)),
            child: InkWell(
              key: ValueKey('autres-$id'),
              customBorder: const StadiumBorder(),
              onTap: () {
                setState(() => _proposes = ouvert ? null : id);
                // 13/11/2026 (Aristide) : le secteur déployé vient en haut de l'écran.
                if (!ouvert) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    final c = _bandeaux[id]?.currentContext;
                    if (c != null && c.mounted) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 250));
                  });
                }
              },
              child: Center(
                widthFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('Autres produits',
                      maxLines: 1, softWrap: false, overflow: TextOverflow.visible,
                      style: Charte.texte(13, gras: true, couleur: ouvert ? Charte.blanc : Charte.cadre)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Article du secteur pas encore commandé : case vide ; la cocher l'ajoute (quantité 1).
  Widget _ligneProposee(Liste l, Produit p) {
    final hauteur = Charte.ligne * MediaQuery.textScalerOf(context).scale(16) / 16;
    return InkWell(
      key: ValueKey('propose-${p.id}'),
      onTap: () {
        HapticFeedback.selectionClick();
        etat.ajouterLigne(l, p.id);
      },
      child: SizedBox(
        height: hauteur,
        child: Row(children: [
          const SizedBox(width: 8),
          Icon(Icons.check_box_outline_blank, size: 22, color: Charte.texteSecondaire),
          const SizedBox(width: 10),
          Expanded(
            child: Text(p.nom, maxLines: 1, overflow: TextOverflow.ellipsis, style: Charte.texte(16, couleur: Charte.texteSecondaire)),
          ),
        ]),
      ),
    );
  }

  /// L'article trouvé s'ajoute (s'il n'y est pas) ; l'écran va sur lui et le signale quelques secondes.
  /// 15/11/2026 (Aristide) : une recette (mes recettes, lien internet ou texte) propose ses ingrédients à cocher ;
  /// les produits du placard sont décochés au départ ; les cochés complètent la liste, avec la consigne « pour : … ».
  Future<void> _recette(Liste l) async {
    final source = await choisirDansListe<int>(context, titre: 'Ingrédients d\'une recette', choix: {
      0: 'Mes recettes',
      1: 'Lien d\'une page internet',
      2: 'Texte de la recette',
    });
    if (source == null || !mounted) return;
    _filtreRecettes.clear();
    // 17/11/2026 (Aristide) : « Annuler » sur les ingrédients d'une recette de « Mes recettes » ramène à la liste
    // des recettes.
    while (mounted && !await _recetteChoisie(l, source)) {
      if (source != 0) return;
    }
  }

  /// Une recette, puis ses ingrédients à cocher. Rend faux si l'on a annulé la fenêtre des ingrédients.
  Future<bool> _recetteChoisie(Liste l, int source) async {
    RecetteLue? r;
    if (source == 0) {
      r = await _choisirRecette();
    } else if (source == 1) {
      final lien = await demanderTexte(context,
          titre: 'Lien de la recette', libelle: 'Adresse de la page', valider: 'Lire la recette',
          cleChamp: const ValueKey('lien-recette'));
      if (lien == null || lien.trim().isEmpty || !mounted) return true;
      try {
        Nav.message(context, 'Lecture de la page…');
        r = await recetteDepuisLien(lien);
      } catch (_) {
        if (mounted) {
          Nav.message(context, 'Cette page ne peut pas être lue ici. Copiez le texte de la recette, '
              'puis choisissez « Texte de la recette ».');
        }
        return true;
      }
    } else {
      final texte = TextEditingController();
      final lire = await modale(
        context,
        titre: 'Texte de la recette',
        icone: Icons.notes,
        oui: 'Lire les ingrédients',
        contenu: (context, maj) => TextField(
          key: const ValueKey('texte-recette'),
          controller: texte,
          minLines: 12,
          maxLines: 20,
          style: Charte.texte(15),
          decoration: const InputDecoration(
              labelText: 'Recette (titre, ingrédients…)', hintText: 'Quiche lorraine\n200 g de lardons\n3 œufs\n20 cl de crème…'),
        ),
      );
      if (!lire || texte.text.trim().isEmpty) return true;
      r = lireRecetteTexte(texte.text);
    }
    if (r == null || !mounted) return true;
    final (ok, premier) = await cocherIngredientsRecette(context, l, r);
    if (!ok) return false;
    if (!mounted || premier == null) return true;
    // 21/11/2026 (Aristide) : l'écran va sur le premier ingrédient ajouté, sans le laisser en couleur.
    setState(() => _proposes = null);
    _amener(premier, essais: 4, flash: _Effet.ajout);
    return true;
  }

  /// Le filtre de « Mes recettes », gardé quand on y revient depuis les ingrédients (Annuler).
  final _filtreRecettes = TextEditingController();
  final _criteresRecettes = FiltreRecettes();

  /// Le catalogue de recettes : la recherche (titre ou ingrédient), les filtres combinables (20/11/2026), puis
  /// les titres par ordre alphabétique.
  Future<RecetteLue?> _choisirRecette() async {
    final toutes = await recettesFournies();
    if (!mounted) return null;
    RecetteLue? choix;
    final filtre = _criteresRecettes..texte = _filtreRecettes.text;
    await modale(
      context,
      titre: 'Mes recettes',
      oui: null,
      contenu: (context, maj) {
        final vues = [for (final r in toutes) if (filtre.garde(r)) r];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 17/11/2026 : place au-dessus du cadre pour le libellé, posé sur le bord (il était coupé).
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ChampRechercheRecette(
                champ: _filtreRecettes,
                cle: const ValueKey('filtre-recettes'),
                onTexte: (v) => maj(() => filtre.texte = v),
              ),
            ),
            const SizedBox(height: 4),
            FiltresRecettes(
              filtre: filtre,
              nombre: vues.length,
              onChange: () => maj(() {}),
              onEffacer: () => maj(() {
                filtre.effacer();
                _filtreRecettes.clear();
                filtre.texte = '';
              }),
            ),
            for (final r in vues)
              InkWell(
                key: ValueKey('recette-${r.titre}'),
                onTap: () {
                  choix = r;
                  Navigator.of(context).pop(true);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                  child: Row(children: [
                    // 20/11/2026 (Aristide) : l'icône du type de recette devant le titre.
                    imageCritere(imageDuType(r.types), 30),
                    const SizedBox(width: 8),
                    Expanded(child: Text.rich(TextSpan(children: [
                    TextSpan(text: r.titre, style: Charte.texte(16)),
                    TextSpan(
                        text: '  ${[if (r.types.isNotEmpty) FiltreRecettes.libelle(r.types.first), if (r.tempsTotal case final t?) duree(t), if (r.difficulte != null) r.difficulte!].join(' · ')}',
                        style: Charte.texte(13, couleur: Charte.texteSecondaire)),
                  ]))),
                  ]),
                ),
              ),
            if (vues.isEmpty) Text('Aucune recette', style: Charte.texte(15, couleur: Charte.texteSecondaire)),
          ],
        );
      },
    );
    return choix;
  }

  void _ajouter(Liste l, Produit p, {bool avecPromo = false}) {
    if (etat.ligne(l, p.id) == null) etat.ajouterLigne(l, p.id);
    // Une nouvelle recherche referme les articles proposés d'un secteur.
    setState(() {
      _proposes = null;
      _annonce = '✓ ${p.nom}';
      _enVol.add(p.id);
    });
    // 04/11/2026 (Aristide) : la promotion se propose aussitôt, dans son volet (« Sans promo » le ferme).
    // 27/12/2026 (Aristide) : seulement après deux touchers rapides sur l'article trouvé.
    // 21/12/2026 (Aristide) : l'étiquette volante part après le choix de la promotion.
    final g = etat.ligne(l, p.id);
    if (avecPromo && EcranConstruction.promoApresRecherche && g != null && g.promotion == null) {
      _amener(p.id, essais: 4);
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await proposerPromo(context, l, g);
        if (mounted) _amener(p.id, essais: 4, flash: _Effet.ajout);
      });
    } else {
      _amener(p.id, essais: 4, flash: _Effet.ajout);
    }
  }

  /// Fait venir la ligne d'un article à l'écran ; si elle n'est pas encore construite (loin dans la liste),
  /// on descend d'abord par estimation, puis on ajuste.
  /// 21/12/2026 (Aristide) : un article décoché dans un panneau (oublié, ingrédient) est d'abord amené à l'écran,
  /// puis retiré un instant après, pour qu'on le voie partir.
  Future<void> _retirerEnVue(Liste l, String produitId, {Rect? depuis}) async {
    _amener(produitId, essais: 4, flash: _Effet.retrait, depuis: depuis);
    // Défilement (≤ 0,35 s) puis flash gris et repli de la ligne (_Flash.dureeRetrait).
    await Future<void>.delayed(const Duration(milliseconds: 350) + _EtiquetteVolante.dureeRetrait);
    _flashs.remove(produitId);
    if (!mounted || etat.ligne(l, produitId) == null) return;
    etat.basculer(l, produitId);
  }

  /// [flash] : null, [_Effet.ajout] ou [_Effet.retrait], joué une fois la ligne à l'écran.
  /// [depuis] : à l'ajout, l'endroit touché (case d'un panneau) d'où part l'étiquette volante ; sinon la zone de
  /// recherche.
  void _amener(String produitId, {int essais = 1, _Effet? flash, Rect? depuis, bool depuisHaut = false}) {
    if (flash == _Effet.ajout) _enVol.add(produitId);
    void flasher() {
      if (flash == _Effet.retrait) return _voler(produitId, depuis, retrait: true);
      if (flash == _Effet.ajout) _voler(produitId, depuis ?? _rectDe(_cleRecherche.currentContext));
    }

    // 21/12/2026 (Aristide) : la ligne doit être vraiment visible, pas sous les titres épinglés ni sous le bas de
    // l'écran ; sinon elle est placée vers le milieu.
    Future<void> verifier(BuildContext c) async {
      final ligne = _rectDe(c);
      final vue = _defilement.hasClients ? _rectDe(_defilement.position.context.notificationContext) : null;
      if (ligne != null && vue != null && (ligne.top < vue.top + 80 || ligne.bottom > vue.bottom - 8) && c.mounted) {
        await Scrollable.ensureVisible(c, alignment: 0.45, duration: const Duration(milliseconds: 150));
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = _lignes[produitId]?.currentContext;
      if (c != null && c.mounted) {
        // 13/11/2026 (Aristide) : le secteur de l'article en haut de l'écran, l'article visible dessous.
        final l = liste;
        final s = l == null ? null : etat.secteurDe(l.magasinId, produitId);
        final b = s == null ? null : _bandeaux[s.id]?.currentContext;
        () async {
          if (b == null || !b.mounted) {
            await Scrollable.ensureVisible(c, alignment: 0.4, duration: const Duration(milliseconds: 200));
          } else {
            await Scrollable.ensureVisible(b, duration: const Duration(milliseconds: 200));
            if (mounted && c.mounted) {
              await Scrollable.ensureVisible(c,
                  alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
                  duration: const Duration(milliseconds: 150));
            }
          }
          if (mounted && c.mounted) await verifier(c);
          if (mounted) flasher();
        }();
        return;
      }
      if (!_defilement.hasClients) return flasher();
      final p = _defilement.position;
      // Ligne pas encore construite : elle peut être au-dessus comme en dessous. On repart du haut, puis on descend.
      if (!depuisHaut) {
        _defilement.jumpTo(0);
        return _amener(produitId, essais: math.max(essais, 15), flash: flash, depuis: depuis, depuisHaut: true);
      }
      if (essais <= 0 || p.pixels >= p.maxScrollExtent) return flasher();
      _defilement.jumpTo((p.pixels + p.viewportDimension * 0.8).clamp(0, p.maxScrollExtent));
      _amener(produitId, essais: essais - 1, flash: flash, depuis: depuis, depuisHaut: true);
    });
  }

  /// Appui long (ou quantité 0) : l'article quitte la liste, « Annuler » le remet.
  void _retirer(Liste l, Produit p) {
    final g = etat.ligne(l, p.id);
    if (g == null) return;
    HapticFeedback.mediumImpact();
    _voler(p.id, null, retrait: true);
    // 27/12/2026 (Aristide) : la liste n'est modifiée (base, message « retiré ») qu'après le vol et l'éclatement,
    // pour que rien ne vienne saccader l'animation ; la ligne reste repliée en attendant.
    Future<void>.delayed(_EtiquetteVolante.dureeRetrait, () {
      _flashs.remove(p.id);
      if (!mounted) return;
      if (etat.ligne(l, p.id) != g) return setState(() {});
      final i = l.lignes.indexOf(g);
      etat.quantite(l, p.id, 0);
      Nav.message(context, '« ${p.nom} » retiré de la liste', annuler: () => etat.remettreLigne(l, g, i));
    });
  }

  /// Petit bouton − ou + de la ligne.
  Widget _petitBouton(String signe, String libelle, Key cle, VoidCallback onTap) => Semantics(
        button: true,
        label: libelle,
        child: InkWell(
          key: cle,
          onTap: onTap,
          child: SizedBox(
            width: 30,
            height: Charte.ligne,
            child: Center(child: Text(signe, style: Charte.texte(20, gras: true, couleur: Charte.cadre))),
          ),
        ),
      );

  Widget _ligne(Liste l, LigneListe g) {
    final p = etat.produit(g.produitId);
    if (p == null) return const SizedBox.shrink();
    final f = _flashs[p.id];
    return _Flash(
      key: _lignes.putIfAbsent(p.id, GlobalKey.new),
      numero: f?.$1 ?? 0,
      retrait: f?.$2 ?? false,
      child: LigneArticle(
      cle: ValueKey('condense-${p.id}'),
      ligne: g,
      produit: p,
      surligne: _surligne == p.id,
      sansLibelle: _enVol.contains(p.id),
      onPromo: () => proposerPromo(context, l, g),
      onTap: () => ouvrirFeuillePromotion(context, l, g),
      onDetail: () => ouvrirFeuillePromotion(context, l, g),
      // Appui long : retirer ; un produit ajouté par le foyer se corrige aussi (renommer, déplacer, supprimer).
      onLongPress: etat.estAjoute(p)
          ? () => menuActions(context, titre: p.nom, actions: [
                ActionLigne(Icons.remove_circle_outline, 'Retirer de la liste', () => _retirer(l, p)),
                ...actionsNonPlace(context, p, liste: l),
              ])
          : () => _retirer(l, p),
      reglage: Row(mainAxisSize: MainAxisSize.min, children: [
        // − N + : à 0, l'article quitte la liste (« Annuler » le remet).
        _petitBouton('−', 'Moins', ValueKey('moins-${p.id}'),
            () => g.quantite <= 1 ? _retirer(l, p) : etat.quantite(l, p.id, g.quantite - 1)),
        SizedBox(
          width: 20,
          child: Text('${g.quantite}',
              key: ValueKey('quantite-${p.id}'),
              textAlign: TextAlign.center,
              style: Charte.texte(15, gras: g.quantite > 1, couleur: g.quantite > 1 ? Charte.encre : Charte.texteSecondaire)),
        ),
        _petitBouton('+', 'Plus', ValueKey('plus-${p.id}'), () => etat.quantite(l, p.id, g.quantite + 1)),
      ]),
    ),
    );
  }

  /// Fenêtre modale « Liste prête » : récapitulatif, envoi par mail éventuel, puis la liste passe dans Courses.
  Future<void> _valider(Liste l) async {
    final r = etat.rectificativeDe(l);
    if (r != null && (r.enRedaction || r.enAttente)) return _validerRectificative(l, r);
    var envoyer = false;
    var pourCourses = true;
    var enListeType = false;
    final simple = etat.estSimple(l);
    var ranger = etat.estRangee(l);
    final nomType = TextEditingController(text: etat.nomListe(l));
    final commentaire = TextEditingController(text: etat.commentaire(l) ?? '');
    final nbSecteurs = {for (final g in l.lignes) etat.secteurDe(l.magasinId, g.produitId)?.id}.length;
    final ok = await modale(
      context,
      titre: 'Fin de la liste',
      oui: 'Valider',
      non: 'Continuer la préparation',
      fermable: false,
      contenu: (context, maj) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${etat.nomListe(l)} : ${l.lignes.length} article${l.lignes.length > 1 ? 's' : ''} '
              'dans $nbSecteurs secteur${nbSecteurs > 1 ? 's' : ''}.', style: Charte.texte(16)),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('commentaire-liste'),
            controller: commentaire,
            style: Charte.texte(16),
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
                labelText: 'Commentaire (facultatif)', hintText: 'Ex. : passer aussi à la pharmacie'),
          ),
          const SizedBox(height: 6),
          if (simple)
            CaseModale(
              texte: 'Ranger par rayons et secteurs',
              aide: 'Pendant les courses, la liste suivra l\'ordre du magasin. Sinon, elle garde l\'ordre de saisie. '
                  'En préparation, elle reste une liste simple.',
              coche: ranger,
              onChange: (v) => maj(() => ranger = v),
            ),
          CaseModale(
            texte: 'Prête pour les courses',
            aide: 'Elle passe en instance de courses ; vous pourrez encore la remettre en préparation.',
            coche: pourCourses,
            onChange: (v) => maj(() => pourCourses = v),
          ),
          CaseModale(
            texte: 'Enregistrer comme liste type',
            aide: 'Proposée ensuite dans « Liste type » pour une nouvelle liste.',
            coche: enListeType,
            onChange: (v) => maj(() => enListeType = v),
          ),
          if (enListeType)
            Padding(
              padding: const EdgeInsets.only(left: 38, bottom: 6),
              child: TextField(
                key: const ValueKey('nom-liste-type'),
                controller: nomType,
                style: Charte.texte(16),
                decoration: const InputDecoration(labelText: 'Nom de la liste type'),
              ),
            ),
          if (pourCourses)
            CaseModale(
              texte: 'Envoyer la liste par mail',
              aide: etat.envoiFoyer ? 'À tout le foyer' : null,
              coche: envoyer,
              onChange: (v) => maj(() => envoyer = v),
            ),
        ],
      ),
    );
    final nom = nomType.text.trim();
    if (!ok || !mounted) return;
    etat.commenter(l, commentaire.text);
    if (simple) etat.ranger(l, ranger);
    if (enListeType && nom.isNotEmpty) etat.enregistrerListeType(l, nom);
    if (!pourCourses) {
      if (enListeType && nom.isNotEmpty) Nav.message(context, 'Liste type « $nom » enregistrée');
      return;
    }
    final a = envoyer ? await choisirDestinataires(context) : null;
    if (!mounted) return;
    final envoi = a != null ? messageEnvoi(await envoyerListe(etat, l, a: a), a.length) : null;
    etat.listePrete(l);
    Nav.i.retourOnglet(Nav.courses);
    if (mounted) {
      Nav.message(context, '${enListeType && nom.isNotEmpty ? 'Liste type « $nom » enregistrée. ' : ''}'
          'Liste prête : elle est dans l\'onglet Courses${envoi == null ? '' : '. $envoi'}');
    }
  }

  /// Fin d'une liste rectificative : ajoutée à la liste visée si ses courses n'ont pas commencé, envoyée à
  /// celui qui les fait sinon ; les courses finies, elle passe en « À faire ».
  Future<void> _validerRectificative(Liste l, Rectificative r) async {
    final cible = etat.liste(r.cibleId);
    final commentaire = TextEditingController(text: etat.commentaire(l) ?? '');
    final pour = cible == null || cible.statut == StatutListe.terminee
        ? 'Les courses visées sont terminées : elle ira dans « À faire ».'
        : cible.statut == StatutListe.enCours
            ? 'Pour ${etat.nomListe(cible)}, en cours de courses par ${etat.membre(cible.membreId)?.nomAffiche ?? '?'} : '
                'il l\'acceptera ou la refusera.'
            : 'Ses articles seront ajoutés à ${etat.nomListe(cible)}.';
    final ok = await modale(
      context,
      titre: 'Liste rectificative',
      oui: 'Valider',
      non: 'Continuer la préparation',
      fermable: false,
      contenu: (context, maj) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${l.lignes.length} article${l.lignes.length > 1 ? 's' : ''}. $pour', style: Charte.texte(16)),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('commentaire-liste'),
            controller: commentaire,
            style: Charte.texte(16),
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Commentaire (facultatif)'),
          ),
        ],
      ),
    );
    if (!ok || !mounted) return;
    etat.commenter(l, commentaire.text);
    final nomCible = cible == null ? '' : etat.nomListe(cible);
    final fait = etat.validerRectificative(l);
    Nav.i.retourOnglet(fait == 'envoyee' ? Nav.preparer : Nav.courses);
    if (!mounted) return;
    Nav.message(
        context,
        switch (fait) {
          'envoyee' => 'Liste rectificative envoyée à ${etat.membre(cible?.membreId)?.nomAffiche ?? 'celui qui fait les courses'}',
          'fusionnee' => 'Articles ajoutés à $nomCible',
          _ => 'Liste rectificative mise dans « À faire »',
        });
  }
}

/// Les ingrédients d'une recette à cocher, ajoutés à la liste [l] avec la consigne « pour : <recette> ». Même
/// fenêtre pour le bouton « Recette » (coches standard : placard et inconnus décochés) et pour une recette de la
/// note préparée (21/11/2026, Aristide : les ingrédients notés pré-cochés). La recette est alors marquée traitée
/// pour cette liste. Rend (faux, null) si l'on annule, sinon (vrai, premier produit ajouté).
/// 0 : reconnu sans doute ; 1 : présent dans plusieurs secteurs (à choisir) ; 2 : inconnu du catalogue (à placer).
int groupeIngredient(IngredientLu a) => a.produit == null ? 2 : (a.aChoisir && Nav.avecCuisiner ? 1 : 0);

/// Ajoute [p] à la liste avec la consigne « pour : <recette> ».
void ajouterPourRecette(Liste l, Produit p, String titre) {
  final etat = Etat.instance;
  etat.ajouterLigne(l, p.id);
  final c = etat.ligne(l, p.id)?.consigne;
  final pour = 'pour : $titre';
  if (c == null || !c.contains(pour)) etat.definirConsigne(l, p.id, c == null ? pour : '$c · $pour');
}

Future<(bool, String?)> cocherIngredientsRecette(BuildContext context, Liste l, RecetteLue r,
    {int? personnes, NoteRecette? note}) async {
  final etat = Etat.instance;
  final lus = analyserIngredients(etat, r.ingredients);
  final deja = [for (final a in lus) if (a.candidats.any((p) => etat.ligne(l, p.id) != null)) a];
  final aChoisir = [for (final a in lus) if (!deja.contains(a)) a];
  void traitee(List<String> lignes, [List<Map<String, dynamic>> aRegler = const []]) {
    if (note != null) {
      etat.marquerRecette(note, NoteRecette.traitee, l);
      etat.definirARegler(note, aRegler);
    } else if (Nav.avecCuisiner) {
      etat.recetteTraitee(l,
          recette: r.id, titre: r.titre, personnes: personnes ?? r.personnes, ingredients: lignes, aRegler: [...aRegler]);
    }
  }

  if (aChoisir.isEmpty) {
    Nav.message(context, deja.isEmpty ? 'Aucun ingrédient trouvé dans cette recette' : 'Tous les ingrédients sont déjà dans la liste');
    if (deja.isNotEmpty) traitee(const []);
    return (true, null);
  }
  final notes = note == null ? null : {for (final x in note.ingredients) x.trim()};
  final choisis = {
    for (var i = 0; i < aChoisir.length; i++)
      if (notes != null ? notes.contains(aChoisir[i].texte) : !aChoisir[i].placard && (aChoisir[i].produit != null || Nav.avecCuisiner)) i
  };
  final titre = r.titre;
  // 20/11/2026 (Aristide) : deux onglets, « Ingrédients » (les cases à cocher) et « Recette » (étapes, conseils).
  var ongletRecette = false;
  final avecTexte = r.etapes.isNotEmpty || r.conseils.isNotEmpty;
  // 20/11/2026 (Aristide) : − / + sur le nombre de personnes, les quantités suivent.
  personnes ??= note?.personnes ?? r.personnes;
  Map<String, String> lignesPour(int? n) {
    final p = r.ingredientsPour(n);
    return {for (var i = 0; i < p.length; i++) r.ingredients[i].trim(): p[i]};
  }

  final ok = await modale(
    context,
    titre: titre,
    oui: 'Ajouter à la liste',
    contenu: (context, maj) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 17/11/2026 (Aristide) : l'illustration de la recette en haut, 720 × 480, au plus un tiers de l'écran.
        IllustrationRecette(recette: r, cle: const ValueKey('illustration-recette')),
        VoletCaracteristiques(recette: r, personnes: personnes, onPersonnes: (n) => maj(() => personnes = n)),
        if (avecTexte) OngletsRecette(recette: ongletRecette, onChange: (v) => maj(() => ongletRecette = v)) else const SizedBox(height: 8),
        if (ongletRecette)
          TexteRecette(recette: r)
        else ...[
          Text(
              note != null
                  ? 'Les ingrédients notés sont cochés.'
                  : 'Cochez ce qu\'il faut acheter. Les produits du placard (sel, poivre, huile…) et ceux inconnus '
                      'du catalogue sont décochés.',
              style: Charte.texte(15, couleur: Charte.texteSecondaire)),
          const SizedBox(height: 8),
          // 21/11/2026 (Aristide) : les ingrédients reconnus sans doute d'abord ; ceux présents dans plusieurs
          // secteurs (à choisir) et ceux que le catalogue ne connaît pas (à placer) à part. Cochés, ils iront sous
          // la recette, en tête de la liste, pour être choisis ou placés.
          for (final (groupe, titreGroupe) in [
            (0, ''),
            (1, 'Dans plusieurs secteurs : à choisir dans la liste'),
            (2, 'Non trouvés dans le catalogue : à placer dans la liste'),
          ]) ...[
            if (groupe > 0 && aChoisir.any((a) => groupeIngredient(a) == groupe))
              Padding(
                key: ValueKey('ingredients-groupe-$groupe'),
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(titreGroupe, style: Charte.texte(15, gras: true, couleur: Charte.texteSecondaire)),
              ),
            for (var i = 0; i < aChoisir.length; i++)
              if (groupeIngredient(aChoisir[i]) == groupe)
                CaseModale(
                  key: ValueKey('ingredient-$i'),
                  texte: groupe == 0 ? aChoisir[i].produit!.nom : aChoisir[i].nom,
                  aide: lignesPour(personnes)[aChoisir[i].texte] ?? aChoisir[i].texte,
                  coche: choisis.contains(i),
                  onChange: (v) => maj(() => v ? choisis.add(i) : choisis.remove(i)),
                  encadree: false,
                ),
          ],
          if (deja.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Déjà dans la liste : ${deja.map((a) => a.produit!.nom).join(', ')}.',
                  style: Charte.texte(14, couleur: Charte.texteSecondaire)),
            ),
        ],
      ],
    ),
  );
  if (!ok) return (false, null);
  if (!context.mounted) return (true, null);
  String? premier;
  final aRegler = <Map<String, dynamic>>[];
  for (final i in choisis.toList()..sort()) {
    final a = aChoisir[i];
    if (Nav.avecCuisiner && groupeIngredient(a) > 0) {
      aRegler.add({'t': a.texte, 'n': a.nom, if (a.candidats.isNotEmpty) 'c': [for (final p in a.candidats) p.id]});
      continue;
    }
    final p = a.produit ?? etat.creerProduit(a.nom);
    ajouterPourRecette(l, p, titre);
    premier ??= p.id;
  }
  traitee([for (final i in choisis.toList()..sort()) aChoisir[i].texte], aRegler);
  if (aRegler.isNotEmpty && context.mounted) Retractables.i.fixer(['preparer/recettes'], true);
  if (choisis.isNotEmpty) {
    Nav.message(context, '${choisis.length} produit${choisis.length > 1 ? 's' : ''} ajouté${choisis.length > 1 ? 's' : ''} pour « $titre »');
  }
  return (true, premier);
}

/// Bandeau pliable « Recettes choisies » (21/11/2026, Aristide), en tête de la préparation et des courses.
class BandeauRecettes extends StatelessWidget {
  const BandeauRecettes(
      {super.key, required this.cle, required this.lignes, this.nombre, this.titre, this.icone, this.image, this.cleBandeau});
  final String cle;

  /// Autre usage du même bandeau (20/12/2026) : les manquants des dernières courses.
  final String? titre;
  final IconData? icone;
  final Widget? image;
  final Key? cleBandeau;
  final int? nombre;
  final List<Widget> lignes;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Retractables.i,
        builder: (context, _) {
          final ouvert = Retractables.i.ouvert(cle);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            TitreGroupe(
              key: cleBandeau ?? const ValueKey('recettes-choisies'),
              nom: titre ?? 'Recettes choisies',
              icone: icone ?? Icons.menu_book_outlined,
              signeImage: image ?? (titre == null ? imageCritere('recettes-choisies', 40) : null),
              nombre: nombre ?? lignes.length,
              ouvert: ouvert,
              onTap: () => Retractables.i.basculer(cle),
            ),
            if (ouvert) ...lignes,
          ]);
        },
      );
}

/// Une recette de la note : son état (à traiter, ajoutée, ignorée) par une icône, son titre.
class LigneRecetteChoisie extends StatelessWidget {
  const LigneRecetteChoisie({super.key, required this.note, this.onTap, this.onLongPress, this.courses = false});
  final NoteRecette note;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Pendant les courses : seulement le titre et le nombre de personnes.
  final bool courses;

  @override
  Widget build(BuildContext context) {
    final n = note;
    // 23/11/2026 : icônes d'Aristide des trois états.
    final (icone, etatTexte) = switch (n.etat) {
      NoteRecette.traitee => ('recette-traitee', courses ? (n.personnes == null ? '' : 'pour ${n.personnes} pers.') : 'ajoutée à la liste'),
      NoteRecette.ignoree => ('recette-ignoree', 'ignorée'),
      _ => ('recette-a-traiter', '${n.ingredients.length} ingrédient${n.ingredients.length > 1 ? 's' : ''} à ajouter'),
    };
    final ignoree = n.etat == NoteRecette.ignoree;
    return InkWell(
      key: ValueKey('recette-choisie-${n.id}'),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(children: [
          imageCritere(icone, 28),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(
                  text: n.titre,
                  style: Charte.texte(16, couleur: ignoree ? Charte.texteSecondaire : Charte.encre)
                      .copyWith(decoration: ignoree ? TextDecoration.lineThrough : null)),
              TextSpan(text: '  $etatTexte', style: Charte.texte(13, couleur: Charte.texteSecondaire)),
            ])),
          ),
        ]),
      ),
    );
  }
}

/// La recette d'une note, dans le catalogue des recettes (null si elle n'y est plus).
Future<RecetteLue?> recetteNotee(NoteRecette n) async {
  final toutes = await recettesFournies();
  return toutes.where((r) => n.recette != null ? r.id == n.recette : r.titre == n.titre).firstOrNull;
}

Future<void> voirRecetteNotee(BuildContext context, NoteRecette n) async {
  final r = await recetteNotee(n);
  if (r != null && context.mounted) await Nav.aller<void>(context, FicheRecette(recette: r));
}

/// Efface une recette choisie (23/11/2026, Aristide) ; si sa liste est en préparation et contient des articles
/// ajoutés pour elle, propose (coché) de les retirer aussi.
Future<void> effacerRecetteChoisie(BuildContext context, NoteRecette n) async {
  final etat = Etat.instance;
  final l = etat.liste(n.liste);
  final enPreparation = l != null && l.statut == StatutListe.enConstruction;
  final articles = l == null ? const <LigneListe>[] : etat.articlesDeRecette(l, n.titre);
  var retirer = enPreparation && articles.isNotEmpty;
  final ok = await modale(
    context,
    titre: 'Effacer « ${n.titre} »',
    oui: 'Effacer',
    contenu: (context, maj) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('La recette quitte les recettes choisies du foyer.', style: Charte.texte(16)),
      if (enPreparation && articles.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text('Attention : ses ingrédients ont été ajoutés à la liste « ${etat.nomListe(l)} », en préparation.',
            style: Charte.texte(16, gras: true, couleur: Charte.orange)),
        CaseModale(
          key: const ValueKey('retirer-articles'),
          texte: 'Retirer aussi ${articles.length} article${articles.length > 1 ? 's' : ''} de la liste',
          aide: articles.map((g) => etat.produit(g.produitId)?.nom ?? '').where((x) => x.isNotEmpty).join(', '),
          coche: retirer,
          onChange: (v) => maj(() => retirer = v),
          encadree: false,
        ),
      ] else if (l != null && !enPreparation && articles.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text('Sa liste « ${etat.nomListe(l)} » n\'est plus en préparation : ses articles y restent.',
            style: Charte.texte(15, couleur: Charte.texteSecondaire)),
      ],
    ]),
  );
  if (!ok) return;
  final n2 = etat.effacerRecette(n, retirerArticles: retirer);
  if (context.mounted) {
    Nav.message(context, '« ${n.titre} » effacée${n2 > 0 ? ', $n2 article${n2 > 1 ? 's' : ''} retiré${n2 > 1 ? 's' : ''}' : ''}');
  }
}

/// Les ingrédients d'une recette choisie, dépliés dans le panneau des recettes (21/12/2026, Aristide) : cochés
/// s'ils sont dans la liste ; cocher ajoute l'article (« pour : la recette ») et l'amène à l'écran, décocher
/// l'amène puis le retire ; un ingrédient à choisir ou à placer ouvre le choix de l'article.
class _IngredientsRecette extends StatelessWidget {
  const _IngredientsRecette({required this.note, required this.liste, required this.etatEcran});
  final NoteRecette note;
  final Liste liste;
  final _EcranConstructionState etatEcran;

  @override
  Widget build(BuildContext context) {
    if (note.ingredients.isNotEmpty) return _lignes(context, note.ingredients);
    return FutureBuilder<RecetteLue?>(
      future: recetteNotee(note),
      builder: (context, f) => f.connectionState != ConnectionState.done
          ? const SizedBox(height: 32)
          : _lignes(context, f.data?.ingredients ?? const []),
    );
  }

  Widget _lignes(BuildContext context, List<String> lignes) {
    final etat = Etat.instance;
    final l = liste;
    final lus = analyserIngredients(etat, lignes);
    if (lus.isEmpty) {
      return Padding(
          padding: const EdgeInsets.fromLTRB(42, 4, 8, 8),
          child: Text('Aucun ingrédient', style: Charte.texte(15, couleur: Charte.texteSecondaire)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      for (final a in lus)
        () {
          final dans = [a.produit, ...a.candidats].whereType<Produit>().where((p) => etat.ligne(l, p.id) != null).firstOrNull;
          final groupe = groupeIngredient(a);
          return Builder(builder: (cLigne) => InkWell(
            key: ValueKey('ingredient-${note.id}-${a.texte}'),
            onTap: () async {
              HapticFeedback.selectionClick();
              if (dans != null) {
                await etatEcran._retirerEnVue(l, dans.id, depuis: _rectDe(cLigne));
                return;
              }
              if (note.etat == NoteRecette.aTraiter) etat.marquerRecette(note, NoteRecette.traitee, l);
              if (groupe == 0 && a.produit != null) {
                final depuis = _rectDe(cLigne);
                ajouterPourRecette(l, a.produit!, note.titre);
                etatEcran._amener(a.produit!.id, essais: 4, flash: _Effet.ajout, depuis: depuis);
              } else {
                await etatEcran._regler(l, note, {'t': a.texte, 'n': a.nom, if (a.candidats.isNotEmpty) 'c': [for (final p in a.candidats) p.id]});
              }
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(42, 3, 8, 3),
              child: Row(children: [
                Icon(dans != null ? Icons.check_box : Icons.check_box_outline_blank,
                    key: ValueKey('ingredient-case-${a.texte}-${dans != null ? 'cochee' : 'vide'}'),
                    size: 22,
                    color: dans != null ? Charte.cadre : Charte.texteSecondaire),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: dans?.nom ?? (groupe == 0 ? a.produit!.nom : a.nom), style: Charte.texte(16)),
                      TextSpan(text: '  ${a.texte}', style: Charte.texte(13, couleur: Charte.texteSecondaire)),
                      if (dans == null && groupe > 0)
                        TextSpan(text: groupe == 1 ? '  à choisir' : '  à placer', style: Charte.texte(13, couleur: Charte.orange)),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ]),
            ),
          ));
        }(),
    ]);
  }
}

enum _Effet { ajout, retrait }

/// Rectangle d'un widget à l'écran (null s'il n'est pas affiché).
Rect? _rectDe(BuildContext? c) {
  final r = c != null && c.mounted ? c.findRenderObject() : null;
  if (r is! RenderBox || !r.hasSize || !r.attached) return null;
  // Repère de la couche du dessus, où vole l'étiquette (juste aussi sur Windows, où l'écran est mis à l'échelle).
  return zoneDans(r, c!);
}

/// 21/12/2026 (Aristide, proposition 3) : étiquette au nom de l'article ajouté qui vole de l'endroit touché (case
/// d'un panneau, zone de recherche) jusqu'à sa ligne dans la liste, en 0,7 s.
class _EtiquetteVolante extends StatefulWidget {
  const _EtiquetteVolante(
      {required this.nom, required this.depuis, required this.vers, required this.fin, this.retrait = false});

  /// Retrait : vol (0,7 s) puis éclatement (0,35 s).
  static const dureeRetrait = Duration(milliseconds: 1050);

  final String nom;
  final bool retrait;
  final Rect depuis;
  final Rect vers;
  final VoidCallback fin;

  @override
  State<_EtiquetteVolante> createState() => _EtiquetteVolanteState();
}

class _EtiquetteVolanteState extends State<_EtiquetteVolante> with SingleTickerProviderStateMixin {
  // Retrait : léger déplacement et effacement progressif sur 1 s (21/12/2026, Aristide).
  // Retrait : l'étiquette, et sa place exacte au moment d'éclater (27/12/2026, Aristide).
  final _cleEtiquette = GlobalKey();
  final _zone = <Rect>[];
  Offset? _dernier;
  late final _anim = AnimationController(vsync: this, duration: widget.retrait ? _EtiquetteVolante.dureeRetrait : const Duration(milliseconds: 700))
    ..forward().whenComplete(() {
      if (mounted) widget.fin();
    });

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Départ : à gauche de l'endroit touché ; arrivée : sur le nom de la ligne.
    final a = Offset(widget.depuis.left + (widget.retrait ? 8 : 24), widget.depuis.center.dy - 16);
    final b = Offset(widget.vers.left + (widget.retrait ? 24 : 8), widget.vers.center.dy - 16);
    if (widget.retrait) return _retrait(context);
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, enfant) {
          final t = (widget.retrait ? Curves.easeOut : Curves.easeInOutCubic).transform(_anim.value);
          final o = Offset.lerp(a, b, t)!;
          return Stack(children: [
            Positioned(
              left: o.dx,
              top: o.dy,
              // Retrait : l'étiquette s'efface progressivement.
              child: Opacity(
                opacity: widget.retrait ? 1 - _anim.value : 1,
                child: Transform.scale(
                    scale: widget.retrait ? 1 : 1 + 0.15 * math.sin(t * math.pi),
                    alignment: Alignment.centerLeft,
                    child: enfant),
              ),
            ),
          ]);
        },
        child: Material(
          color: Charte.palette.accentFonce,
          elevation: 6,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: math.max(120, widget.vers.width - 40)),
              child: Text('${widget.retrait ? '✗' : '✓'} ${widget.nom}',
                  key: const ValueKey('etiquette-volante'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Charte.texte(16, gras: true, couleur: Charte.blanc)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Retrait (26/12/2026, Aristide) : vol de la ligne jusqu'à la zone de recherche, aussi fluide qu'à l'ajout
/// (0,7 s, ligne droite), puis l'étiquette se brise en petits débris qui disparaissent vite (0,35 s).
extension on _EtiquetteVolanteState {
  Widget _retrait(BuildContext context) {
    final a = Offset(widget.depuis.left + 110, widget.depuis.center.dy);
    final b = widget.vers.center;
    const finVol = 0.67;
    final eclats = RepaintBoundary(
      child: SizedBox.expand(
        child: CustomPaint(painter: _Eclats(b, _anim, finVol, Charte.palette.accentFonce, _cleEtiquette, _zone)),
      ),
    );
    return IgnorePointer(
      child: Stack(children: [
        Positioned.fill(child: eclats),
        AnimatedBuilder(
          animation: _anim,
          builder: (context, enfant) {
            final v = _anim.value;
            final t = Curves.easeInOutCubic.transform((v / finVol).clamp(0.0, 1.0));
            final e = ((v - finVol) / (1 - finVol)).clamp(0.0, 1.0);
            // En fin de vol, l'étiquette est centrée sur b : on relève sa taille pour que les débris partent
            // exactement d'elle (27/12/2026, Aristide).
            // Les débris partent de la dernière place où l'étiquette a été dessinée (27/12/2026, Aristide).
            if (e > 0 && _zone.isEmpty) {
              final r = _cleEtiquette.currentContext?.findRenderObject();
              if (r is RenderBox && r.attached && r.hasSize) {
                _zone.add(Rect.fromCenter(center: _dernier ?? b, width: r.size.width, height: r.size.height));
              }
            }
            if (e >= 0.2) return const SizedBox.shrink();
            final o = Offset.lerp(a, b, t)!;
            if (e == 0) _dernier = o;
            return Positioned(
              left: o.dx,
              top: o.dy,
              child: FractionalTranslation(
                translation: const Offset(-0.5, -0.5),
                child: Transform.scale(
                  scale: 1 + 0.15 * math.sin(t * math.pi) + 0.3 * e,
                  child: Opacity(opacity: e > 0 ? 1 - e / 0.2 : 1, child: enfant),
                ),
              ),
            );
          },
          child: Material(
            key: _cleEtiquette,
            color: Charte.palette.accentFonce,
            elevation: 6,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: Text('✗ ${widget.nom}',
                    key: const ValueKey('etiquette-volante'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Charte.texte(16, gras: true, couleur: Charte.blanc)),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Éclatement de l'étiquette supprimée (27/12/2026, Aristide) : de petits débris partent de toute la largeur de
/// l'étiquette, à faible distance, et disparaissent vite ; pas d'anneau.
class _Eclats extends CustomPainter {
  _Eclats(this.centre, this.anim, this.debut, this.couleur, this.etiquette, this.zone) : super(repaint: anim);
  final Offset centre;
  final GlobalKey etiquette;
  final List<Rect> zone;
  final Animation<double> anim;
  final double debut;
  final Color couleur;

  static const _couleurs = [Color(0xFFE53935), Color(0xFFFB8C00), Color(0xFFFDD835)];

  @override
  void paint(Canvas canvas, Size size) {
    final brut = (anim.value - debut) / (1 - debut);
    if (brut <= 0 || brut >= 1) return;
    // Place de l'étiquette en fin de vol, relevée par _retrait (à défaut, une taille moyenne).
    if (zone.isEmpty) {
      zone.add(Rect.fromCenter(center: centre, width: 140, height: 30));
    }
    final z = zone.first;
    final t = Curves.easeOutCubic.transform(brut);
    final reste = 1 - brut * brut;
    final n = (z.width / 6).round().clamp(18, 40);
    // Tirage fixe (même graine à chaque image) : chaque débris garde sa place et sa direction.
    final hasard = math.Random(7);
    for (var i = 0; i < n; i++) {
      // Point de départ réparti au hasard sur toute l'étiquette.
      final depart = Offset(z.left + z.width * hasard.nextDouble(), z.top + z.height * hasard.nextDouble());
      final angle = hasard.nextDouble() * 2 * math.pi;
      final portee = (8.0 + 18 * hasard.nextDouble()) * t;
      final o = depart + Offset(math.cos(angle) * portee, math.sin(angle) * portee);
      final cote = (4.0 + 3 * hasard.nextDouble()) * (1 - 0.5 * t);
      final p = Paint()..color = (i % 3 == 0 ? _couleurs[i % 2] : couleur).withValues(alpha: reste);
      canvas.save();
      canvas.translate(o.dx, o.dy);
      canvas.rotate(angle + t * 5);
      canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: cote * 1.4, height: cote), p);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Eclats ancien) => ancien.centre != centre || ancien.couleur != couleur;
}

/// 21/12/2026 (Aristide) : flash d'une ligne d'article. Ajout : fond de la couleur de la palette qui s'efface en
/// une demi-seconde, à l'arrivée de l'étiquette volante (_EtiquetteVolante). Retrait : la ligne se replie pendant
/// que son étiquette s'envole et disparaît.
class _Flash extends StatefulWidget {
  const _Flash({super.key, required this.numero, required this.retrait, required this.child});

  static const dureeAjout = Duration(milliseconds: 600);
  static const dureeRetrait = Duration(milliseconds: 400);

  /// Change à chaque nouveau flash (0 : aucun).
  final int numero;
  final bool retrait;
  final Widget child;

  @override
  State<_Flash> createState() => _FlashState();
}

class _FlashState extends State<_Flash> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, value: 1);

  @override
  void didUpdateWidget(_Flash ancien) {
    super.didUpdateWidget(ancien);
    if (widget.numero != ancien.numero && widget.numero > 0) {
      _anim.duration = widget.retrait ? _Flash.dureeRetrait : _Flash.dureeAjout;
      _anim.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _anim,
        child: widget.child,
        builder: (context, enfant) {
          final t = _anim.value;
          if (t >= 1 && !widget.retrait) return enfant!;
          if (!widget.retrait) {
            return ColoredBox(
                color: Color.lerp(Charte.niveau(1), Colors.transparent, Curves.easeIn.transform(t))!, child: enfant);
          }
          // Retrait : la ligne se replie pendant que son étiquette s'envole.
          final repli = Curves.easeIn.transform(t);
          return ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: 1 - repli,
              child: Opacity(opacity: 1 - repli, child: enfant),
            ),
          );
        },
      );
}
