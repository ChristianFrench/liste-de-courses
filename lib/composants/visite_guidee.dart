// Aide dynamique (22/12/2026, Aristide, essai sur la préparation dans la démo) : une visite guidée sur le vrai
// écran. L'écran s'assombrit sauf un élément, entouré d'un halo, avec une bulle d'explication à côté ;
// « Suivant » (ou un appui n'importe où) passe à l'élément d'après, « Précédent » revient, la croix quitte.
// À la dernière étape, « Aide en texte » ouvre l'aide habituelle.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../donnees/import_texte.dart' show normaliser;
import '../theme.dart';
import 'visites.dart';

/// Une étape : l'élément montré (sa clé globale) et ce qu'on en dit.
class EtapeVisite {
  const EtapeVisite(this.cle, this.titre, this.texte, {this.zone});
  /// Élément montré ; sans élément (ni [zone]), la bulle s'affiche au milieu d'un écran assombri.
  final GlobalKey? cle;

  /// Rectangle montré quand l'élément a été trouvé par son texte (aide générale, 23/12/2026).
  final Rect? zone;
  final String titre;
  final String texte;
}

/// Lance la visite ; les étapes dont l'élément n'est pas à l'écran sont sautées.
void lancerVisite(BuildContext context, List<EtapeVisite> etapes, {VoidCallback? aideTexte}) {
  final visibles = [for (final e in etapes) if (e.cle == null || _rect(e.cle) != null) e];
  if (visibles.isEmpty) {
    aideTexte?.call();
    return;
  }
  final overlay = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry entree;
  entree = OverlayEntry(
    builder: (_) => _Visite(
      etapes: visibles,
      fermer: () => entree.remove(),
      aideTexte: aideTexte == null
          ? null
          : () {
              entree.remove();
              aideTexte();
            },
    ),
  );
  overlay.insert(entree);
}

Rect? _cible(EtapeVisite e) => e.zone ?? (e.cle == null ? null : _rect(e.cle));

Rect? _rect(GlobalKey? cle) {
  final c = cle?.currentContext;
  final r = c?.findRenderObject();
  if (r is! RenderBox || !r.hasSize || !r.attached) return null;
  return zoneDans(r, c!);
}

/// Zone d'un élément dans le repère de la couche du dessus (Overlay racine), où sont dessinés la visite et les
/// étiquettes volantes. 29/12/2026 : sur Windows (et navigateur de PC), l'application est réduite ou agrandie à la
/// taille d'un téléphone (FormatTelephone, FittedBox) : les coordonnées de la fenêtre ne conviennent pas.
Rect zoneDans(RenderBox r, BuildContext c) {
  final o = Overlay.maybeOf(c, rootOverlay: true)?.context.findRenderObject();
  final ancetre = o is RenderBox && o.attached ? o : null;
  return r.localToGlobal(Offset.zero, ancestor: ancetre) & r.size;
}

class _Visite extends StatefulWidget {
  const _Visite({required this.etapes, required this.fermer, this.aideTexte});
  final List<EtapeVisite> etapes;
  final VoidCallback fermer;
  final VoidCallback? aideTexte;

  @override
  State<_Visite> createState() => _VisiteState();
}

class _VisiteState extends State<_Visite> with TickerProviderStateMixin {
  var _i = 0;
  // Le halo palpite doucement ; le passage d'un élément à l'autre glisse.
  late final _pouls = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);
  late final _glisse = AnimationController(vsync: this, duration: const Duration(milliseconds: 350), value: 1);
  Rect? _depuis;

  @override
  void dispose() {
    _pouls.dispose();
    _glisse.dispose();
    super.dispose();
  }

  void _aller(int i) {
    if (i < 0) return;
    if (i >= widget.etapes.length) return widget.fermer();
    final c = widget.etapes[i].cle?.currentContext;
    if (c != null && widget.etapes[i].zone == null) {
      // L'élément peut être hors de l'écran (bas de la liste) : on l'y amène d'abord.
      Scrollable.maybeOf(c)?.position.ensureVisible(c.findRenderObject()!, alignment: 0.3);
    }
    setState(() {
      _depuis = _cible(widget.etapes[_i]);
      _i = i;
    });
    _glisse.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final taille = MediaQuery.sizeOf(context);
    final e = widget.etapes[_i];
    final derniere = _i == widget.etapes.length - 1;
    return AnimatedBuilder(
      animation: Listenable.merge([_pouls, _glisse]),
      builder: (context, _) {
        final vrai = _cible(e);
        final cible = vrai ?? Rect.fromCenter(center: Offset(taille.width / 2, taille.height * 0.3), width: 0, height: 0);
        final t = Curves.easeInOut.transform(_glisse.value);
        final trou = vrai == null && _depuis == null ? cible : Rect.lerp(_depuis ?? cible, cible, t)!.inflate(vrai == null ? 0 : 6);
        final enBas = vrai == null || trou.center.dy < taille.height * 0.55;
        final largeur = math.min(taille.width - 32, 380.0);
        final gauche = (trou.center.dx - largeur / 2).clamp(16.0, taille.width - largeur - 16);
        return Material(
          type: MaterialType.transparency,
          child: Stack(children: [
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('visite-fond'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _aller(_i + 1),
                child: CustomPaint(painter: _Voile(vrai == null && t >= 1 ? null : trou, _pouls.value, Charte.palette.accent)),
              ),
            ),
            Positioned(
              left: gauche,
              width: largeur,
              top: enBas ? math.min(trou.bottom + 14, taille.height - 230) : null,
              bottom: enBas ? null : math.min(taille.height - trou.top + 14, taille.height - 230),
              child: Opacity(
                opacity: t,
                child: _Bulle(
                  key: const ValueKey('visite-bulle'),
                  numero: '${_i + 1} / ${widget.etapes.length}',
                  titre: e.titre,
                  texte: e.texte,
                  precedent: _i == 0 ? null : () => _aller(_i - 1),
                  suivant: () => _aller(_i + 1),
                  derniere: derniere,
                  fermer: widget.fermer,
                  aideTexte: derniere ? widget.aideTexte : null,
                ),
              ),
            ),
          ]),
        );
      },
    );
  }
}

/// Voile sombre percé autour de l'élément, avec un halo qui palpite.
class _Voile extends CustomPainter {
  _Voile(this.trou, this.pouls, this.couleur);
  /// Sans élément à montrer : voile uni, sans halo.
  final Rect? trou;
  final double pouls;
  final Color couleur;

  @override
  void paint(Canvas canvas, Size size) {
    final trou = this.trou;
    if (trou == null || trou.width < 4) {
      canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xB3000000));
      return;
    }
    final rr = RRect.fromRectAndRadius(trou, const Radius.circular(12));
    final voile = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(rr)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(voile, Paint()..color = const Color(0xB3000000));
    canvas.drawRRect(
        rr.inflate(2 + 4 * pouls),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Color.lerp(Colors.white, couleur, pouls)!.withValues(alpha: 0.9 - 0.4 * pouls));
  }

  @override
  bool shouldRepaint(_Voile ancien) => ancien.trou != trou || ancien.pouls != pouls || ancien.couleur != couleur;
}

class _Bulle extends StatelessWidget {
  const _Bulle({
    super.key,
    required this.numero,
    required this.titre,
    required this.texte,
    required this.suivant,
    required this.derniere,
    required this.fermer,
    this.precedent,
    this.aideTexte,
  });
  final String numero;
  final String titre;
  final String texte;
  final VoidCallback? precedent;
  final VoidCallback suivant;
  final bool derniere;
  final VoidCallback fermer;
  final VoidCallback? aideTexte;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Charte.blanc,
      elevation: 3,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 6, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(titre, style: Charte.texte(18, gras: true, couleur: Charte.palette.accentFonce))),
            Text(numero, style: Charte.texte(13, couleur: Charte.texteSecondaire)),
            IconButton(
              key: const ValueKey('visite-quitter'),
              tooltip: 'Quitter la visite',
              icon: const Icon(Icons.close),
              onPressed: fermer,
            ),
          ]),
          if (texte.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(texte, style: Charte.texte(16)),
            ),
          const SizedBox(height: 6),
          Row(children: [
            if (aideTexte != null)
              TextButton(key: const ValueKey('visite-texte'), onPressed: aideTexte, child: const Text('Aide en texte')),
            const Spacer(),
            if (precedent != null)
              TextButton(key: const ValueKey('visite-precedent'), onPressed: precedent, child: const Text('Précédent')),
            FilledButton(
              key: const ValueKey('visite-suivant'),
              onPressed: suivant,
              style: FilledButton.styleFrom(backgroundColor: Charte.palette.accentFonce),
              child: Text(derniere ? 'Terminer' : 'Suivant'),
            ),
            const SizedBox(width: 8),
          ]),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Aide dynamique de tous les écrans (23/12/2026, Aristide : « la généraliser à toute l'application »).
// Les étapes viennent de l'aide en texte de l'écran (lignes « icône|Titre|Explication ») ; l'élément montré est
// cherché à l'écran par son texte (titre de groupe, bouton, onglet…), sinon par un repère posé dans le code
// (RepereAide : zone de recherche, en-tête, contenu, boutons du bas) ; à défaut, la bulle s'affiche seule.

/// Message initial (23/12/2026, Aristide) : la fonction de l'écran, en une phrase ; pas de mode d'emploi.
EtapeVisite introduction(String fonction) => EtapeVisite(null, fonction, '');

/// Repères de l'écran (fournis par PageBase).
class ReperesAide extends InheritedWidget {
  const ReperesAide({super.key, required this.cles, required super.child});
  final Map<String, GlobalKey> cles;

  static ReperesAide? de(BuildContext context) => context.getInheritedWidgetOfExactType<ReperesAide>();

  /// Repères hors d'une page (barre des onglets).
  static final globaux = <String, GlobalKey>{};

  @override
  bool updateShouldNotify(ReperesAide ancien) => false;
}

/// Pose un repère nommé pour l'aide dynamique.
class RepereAide extends StatefulWidget {
  const RepereAide(this.nom, {super.key, required this.child});
  final String nom;
  final Widget child;

  @override
  State<RepereAide> createState() => _RepereAideState();
}

class _RepereAideState extends State<RepereAide> {
  final _cle = GlobalKey();

  @override
  Widget build(BuildContext context) {
    (ReperesAide.de(context)?.cles ?? ReperesAide.globaux)[widget.nom] = _cle;
    return KeyedSubtree(key: _cle, child: widget.child);
  }
}

/// Lance la visite tirée d'une aide en texte ; [aideTexte] ouvre l'aide habituelle à la fin.
void visiteDepuisTexte(BuildContext context, String texte, {String? ecran, VoidCallback? aideTexte}) {
  final reperes = {...ReperesAide.globaux, ...?ReperesAide.de(context)?.cles};
  // Tout l'écran (barre des onglets comprise) ; seuls comptent les textes réellement touchables au premier plan.
  final racine = WidgetsBinding.instance.rootElement ?? context;
  final repere = Overlay.maybeOf(context, rootOverlay: true)?.context.findRenderObject();
  final textes = _textesVisibles(racine, MediaQuery.sizeOf(context), View.of(context).viewId, repere);
  final visite = visites[texte];
  if (visite != null) {
    final etapes = <EtapeVisite>[introduction(visite.fonction)];
    for (final e in visite.etapes) {
      final zones = <Rect>[];
      GlobalKey? cle;
      for (final c in e.cibles) {
        if (c.startsWith('#')) {
          final k = reperes[c.substring(1)];
          final r = _rect(k);
          if (r == null) continue;
          if (!e.ensemble) {
            cle = k;
            break;
          }
          zones.add(r);
        } else {
          final z = _chercher(textes, c, const []);
          if (z == null) continue;
          zones.add(z);
          if (!e.ensemble) break;
        }
      }
      if (cle == null && zones.isEmpty) {
        debugPrint('VISITE ${visite.fonction} : « ${e.titre} » non ciblée');
        continue; // élément absent de l'écran (liste vide, mode seul…) : étape sautée
      }
      final zone = zones.isEmpty ? null : zones.reduce((a, b) => a.expandToInclude(b));
      etapes.add(EtapeVisite(cle, e.titre, e.texte, zone: zone));
    }
    lancerVisite(context, etapes, aideTexte: aideTexte);
    return;
  }
  final lignes = texte.split('\n');
  final etapes = <EtapeVisite>[];
  var section = '';
  final dejaMontres = <Rect>[];
  for (final (i, ligne) in lignes.indexed) {
    if (ligne.trim().isEmpty) continue;
    if (ligne.startsWith('#')) {
      section = normaliser(ligne.substring(1));
      continue;
    }
    final champs = ligne.split('|');
    if (champs.length < 3) {
      if (i == 0) etapes.add(introduction(ligne));
      continue;
    }
    final (icone, titre, explication) = (champs[0], champs[1], champs.sublist(2).join('|'));
    Rect? zone;
    GlobalKey? cle = reperes[icone];
    if (_rect(cle) == null) cle = null;
    if (cle == null) {
      zone = _chercher(textes, titre, dejaMontres);
      if (zone != null) dejaMontres.add(zone);
    }
    if (cle == null && zone == null) {
      if (icone == 'fini' && _rect(reperes['bas']) != null) {
        cle = reperes['bas'];
      } else if (section.startsWith('a l') && _rect(reperes['corps']) != null) {
        cle = reperes['corps'];
      }
    }
    etapes.add(EtapeVisite(cle, titre, explication, zone: zone));
  }
  if (etapes.isEmpty) return aideTexte?.call();
  lancerVisite(context, etapes, aideTexte: aideTexte);
}

/// Les textes affichés sur l'écran courant (pas ceux des onglets cachés), avec la zone à montrer : la ligne ou le
/// bouton qui les porte quand il est touchable, sinon le texte lui-même.
List<(String, Rect)> _textesVisibles(BuildContext racine, Size ecran, int vue, RenderObject? repere) {
  final res = <(String, Rect)>[];
  // Zone dans le repère de la couche du dessus ; le test de premier plan se fait, lui, en coordonnées de fenêtre.
  Rect zoneDe(RenderBox r) => r.localToGlobal(Offset.zero, ancestor: repere) & r.size;
  Offset centreFenetre(RenderBox r) => r.localToGlobal(r.size.center(Offset.zero));
  void visiter(Element e, Element? touchable) {
    final w = e.widget;
    if (w is Offstage && w.offstage) return;
    if (w is TickerMode && !w.enabled) return;
    if (w is Visibility && !w.visible) return;
    if (w is InkWell || w is GestureDetector || w is InkResponse) touchable = e;
    if (w is Tooltip && w.message != null) {
      final r = e.findRenderObject();
      if (r is RenderBox && r.attached && r.hasSize) {
        final zone = zoneDe(r);
        if (zone.top >= 0 && zone.bottom <= ecran.height && zone.width > 0 && _auPremierPlan(r, centreFenetre(r), vue)) {
          res.add((normaliser(w.message!), zone));
        }
      }
    }
    final r = e.renderObject;
    if (r is RenderParagraph && r.attached && r.hasSize) {
      final texte = r.text.toPlainText().trim();
      final zone = zoneDe(r);
      if (texte.isNotEmpty && zone.top >= 0 && zone.bottom <= ecran.height && zone.width > 0 && _auPremierPlan(r, centreFenetre(r), vue)) {
        Rect montre = zone;
        final t = touchable?.renderObject;
        if (t is RenderBox && t.attached && t.hasSize) {
          final rt = zoneDe(t);
          if (rt.height <= 100 && rt.contains(zone.center)) montre = rt;
        }
        res.add((normaliser(texte), montre));
      }
    }
    if (w is IndexedStack) {
      final enfants = <Element>[];
      e.visitChildElements(enfants.add);
      // IndexedStack a un seul élément enfant (le Stack interne) : on descend jusqu'aux enfants indexés.
      for (final c in enfants) {
        final petits = <Element>[];
        c.visitChildElements(petits.add);
        final i = w.index ?? 0;
        if (petits.length > i) visiter(petits[i], touchable);
      }
      return;
    }
    e.visitChildElements((c) => visiter(c, touchable));
  }

  (racine as Element).visitChildElements((c) => visiter(c, null));
  return res;
}

/// Le texte est-il au premier plan (pas sous une autre page ni sous un volet) ?
bool _auPremierPlan(RenderObject r, Offset point, int vue) {
  final res = HitTestResult();
  WidgetsBinding.instance.hitTestInView(res, point, vue);
  for (final e in res.path) {
    if (e.target == r) return true;
  }
  // Un texte non touchable n'est pas dans le chemin : on vérifie qu'aucune autre page ne le couvre en regardant
  // si le chemin passe par un de ses ancêtres proches.
  RenderObject? a = r.parent;
  for (var i = 0; i < 6 && a != null; i++, a = a.parent) {
    for (final e in res.path) {
      if (e.target == a) return true;
    }
  }
  return false;
}

/// La zone dont le texte est le titre (ou commence par lui), la plus haute à l'écran, pas déjà montrée.
Rect? _chercher(List<(String, Rect)> textes, String titre, List<Rect> deja) {
  final t = normaliser(titre.replaceAll(RegExp(r'[«»“”"]'), ''));
  if (t.length < 3) return null;
  // D'abord le texte exact, sinon un texte qui commence par le titre suivi d'un séparateur (« À faire · 2 »).
  for (final exact in [true, false]) {
    Rect? meilleur;
    for (final (texte, zone) in textes) {
      final ok = exact ? texte == t : (texte.startsWith('$t ') && texte.length < t.length + 12);
      if (!ok || deja.contains(zone)) continue;
      if (meilleur == null || zone.top < meilleur.top) meilleur = zone;
    }
    if (meilleur != null) return meilleur;
  }
  return null;
}
