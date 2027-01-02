"""Écrit build/web/hors_ligne.js : le service worker qui garde la version web sur l'appareil
(ouverture sans réseau, par exemple dans un magasin). Lancé par GitHub Actions après « flutter build web ».

18/12/2026 (Aristide) : la réserve est tenue FICHIER PAR FICHIER. Chaque fichier y est rangé sous son empreinte
(« adresse?v=empreinte ») ; une nouvelle version ne télécharge que les fichiers qui ont changé (avant : les 73 Mo
à chaque compilation, et « Recharger » attendait jusqu'à 60 s). Les illustrations des recettes (39 Mo) ne sont
plus téléchargées d'avance : chacune est gardée la première fois qu'elle s'affiche.
"""
import hashlib, json, pathlib, sys

WEB = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "build/web")
# Préfixe des réserves : la démonstration (même site, dossier demo/) a le sien, sinon chacune effacerait l'autre.
PREFIXE = sys.argv[2] if len(sys.argv) > 2 else "liste-de-courses-"


# Fichiers inutiles au rendu CanvasKit utilisé ici (symboles de débogage, autres moteurs)
def utile(nom):
    return not (nom.endswith(".symbols") or nom.endswith(".map") or nom.startswith("canvaskit/skwasm") or nom.startswith("canvaskit/wimp")
                or nom.startswith("canvaskit/webparagraph/") or nom in ("flutter_service_worker.js", "hors_ligne.js", "version.json"))


# Gardés à la demande (à leur premier affichage), pas d'avance.
def a_la_demande(nom):
    return nom.startswith("assets/assets/recettes/illustrations/")


fichiers = sorted(p.relative_to(WEB).as_posix() for p in WEB.rglob("*") if p.is_file())
fichiers = [f for f in fichiers if utile(f)]
empreintes = {f: hashlib.sha256((WEB / f).read_bytes()).hexdigest()[:12] for f in fichiers}
# La page d'accueil de l'application (« ./ ») est index.html.
if "index.html" in empreintes:
    empreintes["./"] = empreintes["index.html"]
avance = sorted(f for f in empreintes if not a_la_demande(f))
version = hashlib.sha256(json.dumps(empreintes, sort_keys=True).encode()).hexdigest()[:16]

modele = r"""'use strict';
// Écrit par outils/web/hors_ligne.py (version __VERSION__). Réserve tenue fichier par fichier : chaque fichier
// est rangé sous « adresse?v=empreinte » ; une nouvelle version ne télécharge que les fichiers changés.
const RESERVE = '__PREFIXE__fichiers';
const EMPREINTES = __EMPREINTES__;
const AVANCE = __AVANCE__;
const base = new URL('./', self.location).href;
const cle = (f) => new URL(f, base).href.split('?')[0] + '?v=' + EMPREINTES[f];

self.addEventListener('install', (e) => {
  e.waitUntil((async () => {
    const c = await caches.open(RESERVE);
    const manquants = [];
    for (const f of AVANCE) {
      if (!(await c.match(cle(f)))) manquants.push(f);
    }
    // Six téléchargements à la fois.
    for (let i = 0; i < manquants.length; i += 6) {
      await Promise.all(manquants.slice(i, i + 6).map(async (f) => {
        const r = await fetch(new URL(f, base).href, { cache: 'no-cache' });
        if (!r.ok) throw new Error(f + ' : ' + r.status);
        await c.put(cle(f), r);
      }));
    }
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', (e) => {
  e.waitUntil((async () => {
    // Anciennes réserves entières (avant le 18/12/2026), puis les fichiers des versions précédentes.
    for (const n of await caches.keys()) {
      if (n.startsWith('__PREFIXE__') && n !== RESERVE) await caches.delete(n);
    }
    const c = await caches.open(RESERVE);
    const voulues = new Set(Object.keys(EMPREINTES).map(cle));
    for (const r of await c.keys()) {
      if (!voulues.has(r.url)) await c.delete(r);
    }
    await self.clients.claim();
  })());
});

// Tout vient de la réserve ; à défaut, du réseau (et c'est gardé). Une page ouverte sans réseau
// reçoit la page d'accueil de l'application.
self.addEventListener('fetch', (e) => {
  const r = e.request;
  const url = new URL(r.url);
  if (r.method !== 'GET' || url.origin !== self.location.origin) return;
  // La fiche de version (mise à jour, 18/11/2026) vient toujours du réseau, jamais de la réserve.
  if (url.pathname.endsWith('/version.json')) return;
  const f = r.mode === 'navigate' ? './' : decodeURIComponent(url.href.split('?')[0].slice(base.length));
  if (!(f in EMPREINTES)) return;
  e.respondWith((async () => {
    const c = await caches.open(RESERVE);
    const garde = await c.match(cle(f));
    if (garde) return garde;
    try {
      const reponse = await fetch(r.mode === 'navigate' ? base : r);
      if (reponse.ok) c.put(cle(f), reponse.clone());
      return reponse;
    } catch (err) {
      if (r.mode === 'navigate') {
        const accueil = await c.match(cle('./'));
        if (accueil) return accueil;
      }
      throw err;
    }
  })());
});
"""
(WEB / "hors_ligne.js").write_text(
    modele.replace("__PREFIXE__", PREFIXE).replace("__VERSION__", version)
    .replace("__EMPREINTES__", json.dumps(empreintes, indent=0, ensure_ascii=False))
    .replace("__AVANCE__", json.dumps(avance, indent=0, ensure_ascii=False)), encoding="utf-8")
taille = sum((WEB / f).stat().st_size for f in avance if f != "./")
print(f"hors_ligne.js : {len(avance)} fichiers mis en réserve d'avance ({taille / 1e6:.1f} Mo), "
      f"{len(empreintes) - len(avance)} à la demande, version {version}")
