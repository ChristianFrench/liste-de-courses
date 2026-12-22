// Aide dynamique (22/12/2026, Aristide, essai sur la préparation dans la démo) : une visite guidée sur le vrai
// écran. L'écran s'assombrit sauf un élément, entouré d'un halo, avec une bulle d'explication à côté ;
// « Suivant » (ou un appui n'importe où) passe à l'élément d'après, « Précédent » revient, la croix quitte.
// À la dernière étape, « Aide en texte » ouvre l'aide habituelle.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Une étape : l'élément montré (sa clé globale) et ce qu'on en dit.
class EtapeVisite {
  const EtapeVisite(this.cle, this.titre, this.texte);
  final GlobalKey cle;
  final String titre;
  final String texte;
}

/// Lance la visite ; les étapes dont l'élément n'est pas à l'écran sont sautées.
void lancerVisite(BuildContext context, List<EtapeVisite> etapes, {VoidCallback? aideTexte}) {
  final visibles = [for (final e in etapes) if (_rect(e.cle) != null) e];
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

Rect? _rect(GlobalKey cle) {
  final c = cle.currentContext;
  final r = c?.findRenderObject();
  if (r is! RenderBox || !r.hasSize || !r.attached) return null;
  return r.localToGlobal(Offset.zero) & r.size;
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
    final r = _rect(widget.etapes[i].cle);
    if (r != null) {
      // L'élément peut être hors de l'écran (bas de la liste) : on l'y amène d'abord.
      final c = widget.etapes[i].cle.currentContext;
      if (c != null) Scrollable.maybeOf(c)?.position.ensureVisible(c.findRenderObject()!, alignment: 0.3);
    }
    setState(() {
      _depuis = _rect(widget.etapes[_i].cle);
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
        final cible = _rect(e.cle) ?? Rect.fromCenter(center: taille.center(Offset.zero), width: 0, height: 0);
        final t = Curves.easeInOut.transform(_glisse.value);
        final trou = Rect.lerp(_depuis ?? cible, cible, t)!.inflate(6);
        final enBas = trou.center.dy < taille.height * 0.55;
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
                child: CustomPaint(painter: _Voile(trou, _pouls.value, Charte.palette.accent)),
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
  final Rect trou;
  final double pouls;
  final Color couleur;

  @override
  void paint(Canvas canvas, Size size) {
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
