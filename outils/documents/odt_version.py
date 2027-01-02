"""Fiche d'évolution et cahier de tests d'une version (ODT écrits à la main, styles repris du document précédent).
Usage : python3 outils/documents/odt_version.py
Écrit documents/Fiche d'evolution 1.0.2.odt (et 1.0.1) et documents/Cahier de tests.odt (le précédent reste dans l'historique ;
la fiche 1.0 se réécrit avec l'argument « 1.0 »).
"""
import io, os, sys, zipfile
from xml.sax.saxutils import escape

DOC = 'documents'
NS = ('xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
      'xmlns:meta="urn:oasis:names:tc:opendocument:xmlns:meta:1.0" xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" '
      'xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
      'xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0"')
CELL = ('<style:style style:name="CelluleCadre" style:family="table-cell"><style:table-cell-properties fo:border="0.5pt solid #555555" fo:padding="0.08cm"/></style:style>'
        '<style:style style:name="CelluleCadreEntete" style:family="table-cell"><style:table-cell-properties fo:border="0.5pt solid #555555" fo:padding="0.08cm" fo:background-color="#E6E6E6"/></style:style>'
        '<text:list-style style:name="Puces"><text:list-level-style-bullet text:level="1" text:bullet-char="•"><style:list-level-properties text:space-before="0.4cm" text:min-label-width="0.45cm"/></text:list-level-style-bullet></text:list-style>')


def p(t, style='Corps'):
    return f'<text:p text:style-name="{style}">{t}</text:p>'


def h(t):
    return f'<text:h text:outline-level="1" text:style-name="T1">{escape(t)}</text:h>'


def puces(items):  # (gras, suite) ou texte
    out = '<text:list text:style-name="Puces">'
    for it in items:
        t = f'<text:span text:style-name="Gras">{escape(it[0])}</text:span> {escape(it[1])}' if isinstance(it, tuple) else escape(it)
        out += f'<text:list-item>{p(t)}</text:list-item>'
    return out + '</text:list>'


class Tables:
    def __init__(self):
        self.styles, self.n = '', 0

    def table(self, largeurs, entete, lignes):
        self.n += 1
        nom = f'Tab{self.n}'
        self.styles += f'<style:style style:name="{nom}" style:family="table"><style:table-properties style:width="{sum(largeurs):.1f}cm" table:align="left"/></style:style>'
        cols = ''
        for i, l in enumerate(largeurs):
            self.styles += f'<style:style style:name="{nom}C{i}" style:family="table-column"><style:table-column-properties style:column-width="{l}cm"/></style:style>'
            cols += f'<table:table-column table:style-name="{nom}C{i}"/>'

        def ligne(cells, ent=False):
            s = 'CelluleCadreEntete' if ent else 'CelluleCadre'
            return '<table:table-row>' + ''.join(
                f'<table:table-cell table:style-name="{s}">{p(escape(c), "CelluleEntete" if ent else "Cellule")}</table:table-cell>' for c in cells) + '</table:table-row>'
        return f'<table:table table:name="{nom}" table:style-name="{nom}">{cols}{ligne(entete, True)}{"".join(ligne(l) for l in lignes)}</table:table>'


def ecrire(modele, sortie, corps, tables, titre):
    with zipfile.ZipFile(os.path.join(DOC, modele)) as z:
        styles = z.read('styles.xml')
    contenu = (f'<?xml version="1.0" encoding="UTF-8"?><office:document-content {NS} office:version="1.2">'
               f'<office:automatic-styles>{CELL}{tables.styles}</office:automatic-styles><office:body><office:text>{corps}</office:text></office:body></office:document-content>')
    meta = (f'<?xml version="1.0" encoding="UTF-8"?><office:document-meta {NS} office:version="1.2"><office:meta><meta:generator>outils/documents/odt_version.py</meta:generator>'
            f'<dc:title xmlns:dc="http://purl.org/dc/elements/1.1/">{escape(titre)}</dc:title></office:meta></office:document-meta>')
    manifest = (f'<?xml version="1.0" encoding="UTF-8"?><manifest:manifest {NS}><manifest:file-entry manifest:full-path="/" manifest:media-type="application/vnd.oasis.opendocument.text"/>'
                '<manifest:file-entry manifest:full-path="styles.xml" manifest:media-type="text/xml"/><manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>'
                '<manifest:file-entry manifest:full-path="meta.xml" manifest:media-type="text/xml"/></manifest:manifest>')
    tampon = io.BytesIO()
    with zipfile.ZipFile(tampon, 'w') as z:
        z.writestr(zipfile.ZipInfo('mimetype'), 'application/vnd.oasis.opendocument.text', compress_type=zipfile.ZIP_STORED)
        z.writestr('META-INF/manifest.xml', manifest, compress_type=zipfile.ZIP_DEFLATED)
        z.writestr('styles.xml', styles, compress_type=zipfile.ZIP_DEFLATED)
        z.writestr('content.xml', contenu, compress_type=zipfile.ZIP_DEFLATED)
        z.writestr('meta.xml', meta, compress_type=zipfile.ZIP_DEFLATED)
    open(os.path.join(DOC, sortie), 'wb').write(tampon.getvalue())
    print(sortie)


DATE = '28 novembre 2026'

# ------------------------------------------------------------------ Fiche d'évolution 1.0
CONTENU = [
    ('Nom et identité :', 'l\'application s\'appelle Emplettes, avec sa nouvelle icône (chariot et liste cochée sur fond vert), la signature dans l\'en-tête et une photo de fond sous la barre d\'état sur tous les écrans.'),
    ('Onglets :', 'Accueil, Recettes, Préparer, Courses, et Gérer (roue dentée). L\'accueil montre « Comment ça marche » en quatre étapes, de la recette aux courses, les listes en cours et les recettes choisies. La barre des onglets s\'efface en descendant une liste et revient en remontant.'),
    ('Recettes :', '596 recettes illustrées (celles du maître d\'ouvrage, reformulées, et celles écrites pour Emplettes), classées en 9 types et sous-types, avec temps, difficulté, régime, saison, coût, cuisson, occasion et origine ; recherche par titre ou ingrédient et filtres à icône ; fiche avec onglets Ingrédients et Recette, − et + sur le nombre de personnes. « Noter les ingrédients » : la recette va dans les « Recettes choisies » du foyer ; à la préparation, un appui ajoute ses ingrédients dans leurs secteurs avec « pour : la recette » ; ceux à choisir ou à placer restent sous la recette.'),
    ('Préparation :', 'une seule vue condensée ; recherche dès trois lettres (marques comprises) ; « Autres produits » du secteur, les achats habituels d\'abord ; détail de l\'article dans un volet (marque, promotion, mesure, lot, consigne) ; volet Promo à la validation d\'un article trouvé ; nombre à acheter dans le volet Promo ; double appui sur une liste ; liste rectificative ; liste depuis un mail.'),
    ('Courses :', 'la case tourne par appuis rapprochés : cochée, manquant, pas besoin, vide (délai 1,5 s) ; appui long pour le détail ; liste figée pendant les courses ; parcours appris et lissé ; groupe « Terminées » ; bilan avec manquants, pas besoin et non cochés ; résumé au foyer envoyé directement par mail ; fin des courses immédiate.'),
    ('Catalogue commun :', 'un seul catalogue ouvert à tous les foyers, avec ses domaines, rayons et secteurs, environ 2 575 produits et 2 480 marques ; publié signé par la console, numéroté (complément 3.1, majeure 4.0) ; chaque foyer reçoit les nouveautés au lancement (fenêtre de totaux, sans longue liste). Marques à plat, déclinaisons du produit générique, enrichies par l\'usage. Icônes du maître d\'ouvrage pour les domaines, rayons et secteurs.'),
    ('Foyer et partage :', 'serveur Emplettes (OVH, emplettes.eu) pour le partage, les messages et les mails ; état du foyer gardé sur le serveur ; chiffrement par foyer ; messages du foyer en notification Android, même application fermée.'),
    ('Aide :', 'sur chaque écran, un point d\'interrogation : la fonction de l\'écran, « À l\'écran » et « Vous pouvez » en quelques points à icône ; les gestes derrière une icône en haut à droite.'),
    ('Apparence :', 'icônes Noto 3D en couleur et icônes du maître d\'ouvrage, 17 palettes, zones de saisie homogènes (libellé sur le cadre), dates au calendrier, barre d\'état Android toujours visible.'),
    ('Données :', 'sauvegardes automatiques et « Sauvegarder maintenant », corbeille, archives ; index de la base (lenteurs corrigées).'),
    ('Mises à jour :', 'applications servies par le serveur OVH (dépôt d\'essai et dépôt officiel) ; mise à jour proposée dans l\'application (Android : autorisation demandée avant le téléchargement) ; installateur Windows.'),
    ('Démonstration :', 'version web de démonstration (famille Martin) et APK « Emplettes démo » séparée, sans toucher aux vraies données.'),
    ('Console Windows (Emplettes · catalogues) :', 'éditeur des trois catalogues (produits, marques, recettes) aux normes Windows, historique et retour à une étape, publication signée ; installateur à part, protégé.'),
    ('Site emplettes.eu :', 'pages Accueil, Découvrir, Télécharger, Aide, Essayer ; chiffres lus dans le catalogue publié ; vidéo de 89 s ; installation sur iPhone et iPad par Safari ; mode d\'emploi et dépliant en PDF.'),
]
OUVERTS = [
    'Internationalisation : prévue après la 1.0 (textes de l\'interface, puis l\'anglais, puis le catalogue).',
    'Notifications automatiques (étude d\'ensemble des actes déclencheurs) : reportées par le maître d\'ouvrage.',
    'Récupération automatique des promotions des magasins : abandonnée (prospectus en images).',
    'Le site annonce la version 1.0 ; la page Télécharger renvoie l\'iPhone et l\'iPad vers l\'application web complète, à la demande du maître d\'ouvrage (la règle « démonstration seule » du 11 novembre ne vaut plus pour ce cas).',
]
t = Tables()
corps = p('Fiche d\'évolution — version 1.0', 'Titre') + p(f'Emplettes — la liste de courses du foyer, de la recette au chariot — {DATE}', 'SousTitre')
corps += t.table([4, 13], ['Rubrique', 'Contenu'], [
    ['Version', '1.0.0'],
    ['Date', DATE],
    ['Origine', 'Retours et demandes du maître d\'ouvrage du 27 octobre au 28 novembre 2026, traités au fil de l\'eau (environ 170 livraisons), puis « Générer toutes les applications en 1.0 »'],
    ['Plateformes', 'Android (APK et APK de démonstration), Windows (installateur), web (navigateur, iPhone, iPad, PC), console Windows du catalogue.'],
    ['Version précédente', '0.7.0 — 27 octobre 2026'],
])
corps += p('') + h('1. Contenu livré') + puces(CONTENU)
corps += h('2. Contradictions signalées') + p(escape('Aucune contradiction en suspens. Les choix faits au fil des retours ont été validés par le maître d\'ouvrage.'))
corps += h('3. Écarts et points ouverts') + puces(OUVERTS)
if sys.argv[1:] == ['1.0']:
    ecrire('Fiche d\'evolution 0.7.odt', 'Fiche d\'evolution 1.0.odt', corps, t, 'Fiche d\'évolution 1.0')

# ------------------------------------------------------------------ Fiche d'évolution 1.0.1
DATE = '10 décembre 2026'
CONTENU_101 = [
    ('Mise à jour dans toutes les applications :', 'le bandeau « Mettre à jour » est proposé sur Android et Windows (et plus seulement dans la démonstration) ; hors démonstration, seulement vers une version clôturée plus récente, jamais vers une version d\'essai.'),
    ('Icônes du maître d\'ouvrage :', 'la liste et le livre pour l\'onglet Recettes et les recettes choisies, le livre de cuisine à la place de la marmite partout (application, console, site).'),
    ('Recherche des recettes :', 'tous les mots tapés doivent figurer dans le titre (logique « et ») ; les mots de liaison (au, avec, à, les, des…) sont ignorés, ainsi que les accents, les majuscules et les pluriels ; les ingrédients ne comptent plus (« poisson en croûte de sel »). Application et console.'),
    ('Recherches généralisées :', 'la même règle pour le catalogue de Gérer (nom et marques), la console (catalogue, marques, icônes) et la recherche des articles (pluriels acceptés, mêmes mots de liaison).'),
    ('Recherche des articles :', 'tous les articles trouvés s\'affichent directement dans la liste qui défile, avec sa barre de défilement (fin de « Voir plus (nn) »).'),
    ('Messages du foyer :', 'un message envoyé sans réseau ou quand le service répond mal n\'est plus perdu : il attend sur l\'appareil et repart toutes les 30 s, à l\'ouverture suivante et à chaque nouvel envoi, dans l\'ordre (abandon après 24 h) ; Collaboration indique les envois en attente.'),
    ('Synchronisation :', 'pendant une réception en nombre (au moins 20 modifications d\'un coup, par exemple l\'historique d\'un appareil longtemps hors ligne), une fenêtre « Synchronisation du foyer » bloque l\'écran jusqu\'à 2 s après la dernière modification intégrée (90 s au plus), pour ne pas manipuler des listes dans un état provisoire.'),
]
OUVERTS_101 = [
    'Fenêtre de synchronisation : cas difficile à reproduire, accepté sans essai réel par le maître d\'ouvrage (« on va faire confiance »).',
    'Démarrage de la version web : mesures faites le 1er décembre (moteur Flutter, puis étape « Affichage ») ; allègements proposés, reportés par le maître d\'ouvrage.',
    'Menus à thème (inspiration de plats et de recettes) : conception proposée, en attente de la liste des menus.',
    'Internationalisation et notifications automatiques : toujours reportées.',
]
t = Tables()
corps = p('Fiche d\'évolution — version 1.0.1', 'Titre') + p(f'Emplettes — la liste de courses du foyer, de la recette au chariot — {DATE}', 'SousTitre')
corps += t.table([4, 13], ['Rubrique', 'Contenu'], [
    ['Version', '1.0.1'],
    ['Date', DATE],
    ['Origine', 'Retours et demandes du maître d\'ouvrage du 29 novembre au 10 décembre 2026, puis « Générez toutes les versions en 1.0.1 »'],
    ['Plateformes', 'Android (APK et APK de démonstration), Windows (installateur), web (navigateur, iPhone, iPad, PC), console Windows du catalogue.'],
    ['Version précédente', '1.0.0 — 28 novembre 2026'],
])
corps += p('') + h('1. Contenu livré') + puces(CONTENU_101)
corps += h('2. Contradictions signalées') + p(escape('Aucune contradiction en suspens.'))
corps += h('3. Écarts et points ouverts') + puces(OUVERTS_101)
ecrire('Fiche d\'evolution 1.0.odt', 'Fiche d\'evolution 1.0.1.odt', corps, t, 'Fiche d\'évolution 1.0.1')

# ------------------------------------------------------------------ Fiche d'évolution 1.0.2
DATE = '17 décembre 2026'
CONTENU_102 = [
    ('Serveur en France :', 'le serveur Emplettes (emplettes.eu) a quitté le Canada pour un serveur OVH à Gravelines ; temps de réponse 25 ms au lieu de 110 ms ; réglage réseau BBR : téléchargement des applications à la vitesse de la ligne (3,3 → 8,3 Mo/s mesurés).'),
    ('Synchronisation :', 'la fenêtre « Synchronisation du foyer » ne s\'ouvre plus pour une modification faite en direct sur un autre appareil (suppression d\'un article pendant un usage simultané) : elle ne compte que le rattrapage (réponse à l\'arrivée, état gardé par le serveur).'),
    ('Messages de synchronisation :', 'chaque ligne de liste garde son rang ; supprimer ou ajouter un article n\'envoie plus toutes les lignes suivantes, seulement celle qui change.'),
    ('Préparation :', 'bouton « A→Z » entre le livre de recettes et la loupe : les articles par ordre alphabétique, sans bandeaux de rayon ; un second appui revient au rangement par rayon.'),
    ('Recettes choisies :', 'fixées en haut de la préparation, sous la recherche, même après le choix de leurs ingrédients ; en courses, en début de liste au-dessus des articles (au plus un tiers de l\'écran, bandeau repliable).'),
]
OUVERTS_102 = [
    'Ancien serveur du Canada : à résilier par le maître d\'ouvrage.',
    'Mascotte « Emplettes » (52 attitudes animées) et vidéo « La pire journée de courses » : prêtes, hors application, pas encore publiées sur le site.',
    'Démarrage de la version web, menus à thème, internationalisation, notifications automatiques : toujours reportés.',
]
t = Tables()
corps = p('Fiche d\'évolution — version 1.0.2', 'Titre') + p(f'Emplettes — la liste de courses du foyer, de la recette au chariot — {DATE}', 'SousTitre')
corps += t.table([4, 13], ['Rubrique', 'Contenu'], [
    ['Version', '1.0.2'],
    ['Date', DATE],
    ['Origine', 'Retours et demandes du maître d\'ouvrage du 11 au 17 décembre 2026, puis « Faites évoluer en 1.0.2 toutes les versions »'],
    ['Plateformes', 'Android (APK et APK de démonstration), Windows (installateur), web (navigateur, iPhone, iPad, PC), console Windows du catalogue.'],
    ['Version précédente', '1.0.1 — 10 décembre 2026'],
])
corps += p('') + h('1. Contenu livré') + puces(CONTENU_102)
corps += h('2. Contradictions signalées') + p(escape('Aucune contradiction en suspens.'))
corps += h('3. Écarts et points ouverts') + puces(OUVERTS_102)
ecrire('Fiche d\'evolution 1.0.1.odt', 'Fiche d\'evolution 1.0.2.odt', corps, t, 'Fiche d\'évolution 1.0.2')
# ------------------------------------------------------------------ Fiche d'évolution 1.0.3
DATE = '18 décembre 2026'
CONTENU_103 = [
    ('Préparation, tri A→Z :', 'le tri porte sur le nom du secteur affiché, tous rayons confondus (Fruits, Lait, Yaourts et desserts…), avec les mêmes bandeaux ; le choix est gardé sur l\'appareil.'),
    ('Paramètres › Apparence :', 'réglages sur une seule page, sans bandeau ni cadres : palette, images de fond, palette des promotions/mesures/packagings, icônes des titres (un seul choix : sans icône, normale, réduite, minimum), zoom des listes, tri en préparation ; l\'aperçu, juste sous les réglages, suit le zoom et le tri choisis.'),
    ('Recherche :', 'un article n\'apparaît plus deux fois dans les propositions (même nom, même secteur, même marque).'),
    ('Synchronisation :', 'la fenêtre de rattrapage affiche « Synchronisation en cours » et les catégories de données reçues (Catalogue, Magasins, Listes, Foyer), sans nombres ; le journal (Gérer › Dépannage) garde pour chaque rattrapage la durée totale, le temps de réception, le temps d\'intégration et le nombre d\'objets par catégorie et par table.'),
    ('Version web :', 'mise en réserve hors ligne fichier par fichier : après une nouvelle version, seuls les fichiers changés sont retéléchargés ; illustrations des recettes gardées quand elles sont affichées (40 Mo au premier passage au lieu de 73 Mo) ; erreur « RenderBox was not laid out » au démarrage corrigée.'),
]
OUVERTS_103 = [
    'Démarrage de la version web : lecture de toute la base à l\'ouverture (liste des tables remise le 18/12) ; le maître d\'ouvrage arrête là les travaux de performance.',
    'Mot de passe des versions d\'essai (telechargements/essai/) : script outils/vps/liberer_essai.sh à lancer par le maître d\'ouvrage.',
    'Vidéo de présentation du site : inchangée (les écrans modifiés n\'y figurent pas) ; mascotte et vidéo « La pire journée de courses » toujours hors site.',
]
t = Tables()
corps = p('Fiche d\'évolution — version 1.0.3', 'Titre') + p(f'Emplettes — la liste de courses du foyer, de la recette au chariot — {DATE}', 'SousTitre')
corps += t.table([4, 13], ['Rubrique', 'Contenu'], [
    ['Version', '1.0.3'],
    ['Date', DATE],
    ['Origine', 'Retours du maître d\'ouvrage des 17 et 18 décembre 2026, puis « Vous pouvez tout générer, toutes les versions en 1.0.3 »'],
    ['Plateformes', 'Android (APK et APK de démonstration), Windows (installateur), web (navigateur, iPhone, iPad, PC), console Windows du catalogue.'],
    ['Version précédente', '1.0.2 — 17 décembre 2026'],
])
corps += p('') + h('1. Contenu livré') + puces(CONTENU_103)
corps += h('2. Contradictions signalées') + p(escape('Aucune contradiction en suspens.'))
corps += h('3. Écarts et points ouverts') + puces(OUVERTS_103)
ecrire('Fiche d\'evolution 1.0.2.odt', 'Fiche d\'evolution 1.0.3.odt', corps, t, 'Fiche d\'évolution 1.0.3')
# ------------------------------------------------------------------ Fiche d'évolution 1.0.4
DATE = '22 décembre 2026'
CONTENU_104 = [
    ('Préparation, présentation :', 'articles regroupés par rayon (par défaut) ou par secteur, au choix par un bouton de l\'en-tête ; le tri A→Z s\'applique aux deux ; « Autres produits » proposé aussi par rayon.'),
    ('Préparation, deux boutons à droite de la recherche :', 'l\'un pour les recettes choisies, l\'autre pour les oubliés et manquants ; chacun ouvre son volet (un seul à la fois, aucun par défaut), avec une pastille rouge quand il y a quelque chose à voir ; cadre de la couleur foncée de la palette, bouton enfoncé en couleur claire ; toucher la recherche replie le volet.'),
    ('Oubliés et manquants :', 'les articles non cochés et manquants des dernières courses dans le même magasin (pas les « pas besoin »), cochés s\'ils sont déjà dans la liste ; cocher les reprend, décocher les retire.'),
    ('Recettes choisies :', 'petite liste ; un appui déplie les ingrédients d\'une seule recette, à cocher ou décocher comme les oubliés, sans passer par la page de la recette ; une recette est propre à chaque liste : l\'ignorer ou la retirer d\'une liste ne la retire pas des autres.'),
    ('Ajout et retrait visibles :', 'la liste se place sur l\'article ; à l\'ajout, une étiquette à son nom vole de l\'endroit touché (ou de la recherche, après le choix de la promotion) jusqu\'à sa ligne, qui s\'allume ; au retrait, l\'étiquette quitte la ligne, qui se replie, et s\'efface ; le nom choisi s\'affiche dans la zone de recherche jusqu\'à l\'arrivée.'),
    ('Clavier :', 'en préparation, il recouvre le bas de l\'écran sans rien déplacer.'),
    ('Renommer une liste :', 'nom libre facultatif, suivi ou non du magasin et de la date (« Anniversaire · Intermarché du 21/12/2026 »), qui suivent un changement de magasin ou de date.'),
    ('Mail de la liste :', 'contenu présenté comme dans l\'application (rayon ou secteur, même tri).'),
    ('Préparation :', 'plus de saisie de consigne depuis la recherche (consigne à « Liste prête »).'),
]
OUVERTS_104 = [
    'Quand cesser de présenter recettes et oubliés : proposition faite le 21/12 (recettes jusqu\'au départ en courses, oubliés jusqu\'aux courses suivantes dans le magasin), en attente de décision.',
    'Icône tirée de la mascotte : choisie, usage non décidé.',
    'Versions de base et premium : discussion en cours, rien de programmé.',
]
t = Tables()
corps = p('Fiche d\'évolution — version 1.0.4', 'Titre') + p(f'Emplettes — la liste de courses du foyer, de la recette au chariot — {DATE}', 'SousTitre')
corps += t.table([4, 13], ['Rubrique', 'Contenu'], [
    ['Version', '1.0.4'],
    ['Date', DATE],
    ['Origine', 'Retours du maître d\'ouvrage du 19 au 22 décembre 2026, puis « pouvez vous générer tout : applications, demo, web, video, etc ... avec version 1.0.4 »'],
    ['Plateformes', 'Android (APK et APK de démonstration), Windows (installateur), web (navigateur, iPhone, iPad, PC), console Windows du catalogue.'],
    ['Version précédente', '1.0.3 — 18 décembre 2026'],
])
corps += p('') + h('1. Contenu livré') + puces(CONTENU_104)
corps += h('2. Contradictions signalées') + p(escape('Aucune contradiction en suspens.'))
corps += h('3. Écarts et points ouverts') + puces(OUVERTS_104)
ecrire('Fiche d\'evolution 1.0.3.odt', 'Fiche d\'evolution 1.0.4.odt', corps, t, 'Fiche d\'évolution 1.0.4')
# ------------------------------------------------------------------ Fiche d'évolution 1.0.5
DATE = '23 décembre 2026'
CONTENU_105 = [
    ('Mise à jour Android :', 'l\'installation passe par le programme d\'installation du système ; elle n\'échoue plus parce que l\'application est ouverte.'),
    ('Mise à jour Windows :', 'l\'installateur attend la fermeture de l\'application avant de la remplacer, puis la relance.'),
    ('Ajout d\'un article :', 'la nouvelle ligne reste sans libellé jusqu\'à l\'arrivée de l\'étiquette volante.'),
    ('Préparation par rayon :', 'dans chaque rayon, articles rangés par secteur puis par ordre alphabétique, sans bandeaux de secteur ; le mail suit le même ordre.'),
    ('Aide dynamique (démonstration et version web) :', 'le « ? » lance une visite de l\'écran réel : un message initial nomme la fonction de l\'écran, puis chaque élément important est éclairé à sa place avec une explication brève, du plus important au moins important ; l\'aide en texte reste accessible à la fin. Les applications Android et Windows gardent l\'aide en texte.'),
]
OUVERTS_105 = [
    'Aide dynamique : à étendre aux applications Android et Windows après essai sur la démonstration et le web.',
    'Quand cesser de présenter recettes et oubliés : proposition faite le 21/12, en attente de décision.',
    'Icône tirée de la mascotte : choisie, usage non décidé.',
    'Versions de base et premium : discussion en cours, rien de programmé.',
]
t = Tables()
corps = p('Fiche d\'évolution — version 1.0.5', 'Titre') + p(f'Emplettes — la liste de courses du foyer, de la recette au chariot — {DATE}', 'SousTitre')
corps += t.table([4.0, 13.0], ['Rubrique', 'Valeur'], [
    ['Version', '1.0.5'],
    ['Date', DATE],
    ['Origine', 'Retours du maître d\'ouvrage des 22 et 23 décembre 2026, puis « Générez tout, le site et ses images, vidéos, commentaires… Toutes les versions de l\'application apk, web, windows en essai, démo, officiel »'],
    ['Plateformes', 'Android (APK et APK de démonstration), Windows (installateur), web (navigateur, iPhone, iPad, PC), console Windows du catalogue.'],
    ['Version précédente', '1.0.4 — 22 décembre 2026'],
])
corps += p('') + h('1. Contenu livré') + puces(CONTENU_105)
corps += h('2. Contradictions signalées') + p(escape('Aucune contradiction en suspens.'))
corps += h('3. Écarts et points ouverts') + puces(OUVERTS_105)
ecrire('Fiche d\'evolution 1.0.4.odt', 'Fiche d\'evolution 1.0.5.odt', corps, t, 'Fiche d\'évolution 1.0.5')
# ------------------------------------------------------------------ Fiche d'évolution 1.0.6
DATE = '28 décembre 2026'
CONTENU_106 = [
    ('Aide dynamique dans toutes les versions :', 'le « ? » lance la visite de l\'écran réel aussi dans les applications Android et Windows ; message initial nommant la fonction de l\'écran, éléments éclairés à leur place, du plus important au moins important, textes brefs ; l\'aide en texte reste accessible à la fin.'),
    ('Aide de l\'accueil :', 'la première étape donne le rôle de chacun des cinq boutons du bas (Accueil, Recettes, Préparer, Courses, Gérer).'),
    ('Retrait d\'un article :', 'l\'étiquette quitte la ligne, qui se replie, vole jusqu\'à la zone de recherche puis se brise en petits débris qui disparaissent vite ; la liste n\'est modifiée qu\'après l\'animation, pour qu\'elle reste fluide.'),
    ('Promotion à l\'ajout :', 'un toucher sur l\'article trouvé l\'ajoute sans proposer de promotion ; deux touchers rapides l\'ajoutent et ouvrent son volet de promotion.'),
]
OUVERTS_106 = [
    'Quand cesser de présenter recettes et oubliés : proposition faite le 21/12, en attente de décision.',
    'Icône tirée de la mascotte : choisie, usage non décidé.',
    'Versions de base et premium : discussion en cours, rien de programmé.',
]
t = Tables()
corps = p('Fiche d\'évolution — version 1.0.6', 'Titre') + p(f'Emplettes — la liste de courses du foyer, de la recette au chariot — {DATE}', 'SousTitre')
corps += t.table([4.0, 13.0], ['Rubrique', 'Valeur'], [
    ['Version', '1.0.6'],
    ['Date', DATE],
    ['Origine', 'Retours du maître d\'ouvrage du 26 au 27 décembre 2026, puis « Généraliser à toutes les versions. Générer tout »'],
    ['Plateformes', 'Android (APK et APK de démonstration), Windows (installateur), web (navigateur, iPhone, iPad, PC), console Windows du catalogue.'],
    ['Version précédente', '1.0.5 — 23 décembre 2026'],
])
corps += p('') + h('1. Contenu livré') + puces(CONTENU_106)
corps += h('2. Contradictions signalées') + p(escape('Aucune contradiction en suspens.'))
corps += h('3. Écarts et points ouverts') + puces(OUVERTS_106)
ecrire('Fiche d\'evolution 1.0.5.odt', 'Fiche d\'evolution 1.0.6.odt', corps, t, 'Fiche d\'évolution 1.0.6')
# ------------------------------------------------------------------ Fiche d'évolution 1.0.7
DATE = '29 décembre 2026'
CONTENU_107 = [
    ('Titre de l\'écran :', 'le toucher (ou sa flèche) rouvre son volet comme avant : les actions de l\'écran suivies d\'« Aide », ou l\'aide en texte s\'il n\'y a pas d\'action ; l\'aide dynamique se lance par le « ? ».'),
    ('Windows et navigateur de PC :', 'l\'aide dynamique éclaire les bons éléments et les étiquettes volantes arrivent à la bonne place, malgré la mise à l\'échelle de l\'écran au format téléphone.'),
    ('Recettes :', 'l\'aide dynamique éclaire tout le champ de recherche.'),
]
OUVERTS_107 = OUVERTS_106
t = Tables()
corps = p('Fiche d\'évolution — version 1.0.7', 'Titre') + p(f'Emplettes — la liste de courses du foyer, de la recette au chariot — {DATE}', 'SousTitre')
corps += t.table([4.0, 13.0], ['Rubrique', 'Valeur'], [
    ['Version', '1.0.7'],
    ['Date', DATE],
    ['Origine', 'Retours du maître d\'ouvrage des 28 et 29 décembre 2026 (menu du titre, cadrage de l\'aide sur Windows), puis « ok » pour le dépôt officiel'],
    ['Plateformes', 'Android (APK et APK de démonstration), Windows (installateur), web (navigateur, iPhone, iPad, PC), console Windows du catalogue.'],
    ['Version précédente', '1.0.6 — 28 décembre 2026'],
])
corps += p('') + h('1. Contenu livré') + puces(CONTENU_107)
corps += h('2. Contradictions signalées') + p(escape('Aucune contradiction en suspens.'))
corps += h('3. Écarts et points ouverts') + puces(OUVERTS_107)
ecrire('Fiche d\'evolution 1.0.6.odt', 'Fiche d\'evolution 1.0.7.odt', corps, t, 'Fiche d\'évolution 1.0.7')
# ------------------------------------------------------------------ Fiche d'évolution 1.0.8
DATE = '31 décembre 2026'
CONTENU_108 = [
    ('Synchronisation allégée :', 'chaque appareil garde sur le serveur un petit sommaire de son état ; à l\'ouverture, seules les parts qui ont changé depuis la dernière réception sont reçues (avant : tout l\'état de chaque appareil, à chaque ouverture et après chaque modification).'),
    ('Arrivée d\'un appareil :', 'chaque appareil en ligne ne lui envoie que ses propres modifications, et à lui seul (avant : chacun renvoyait tout le foyer, à tous).'),
    ('Sans blocage :', 'plus de fenêtre « Synchronisation en cours » : une fine barre en haut de l\'écran ; ce qui arrive en nombre est intégré en une seule fois, à la fin.'),
    ('Dépannage :', 'messages et octets envoyés et reçus par genre ; nombre de touches ignorées pendant les courses.'),
    ('Courses, téléphone dans la poche :', 'une case faite ne se vide que par un appui maintenu, relâché sans bouger ; un appui bref sur une case faite, deux cases touchées à moins de 0,6 s ou plusieurs doigts posés sont ignorés. Le détail : appui de plus de 1,5 s.'),
]
OUVERTS_108 = OUVERTS_106 + [
    'Temps de synchronisation réels à relever dans Dépannage (compteurs) ; essai en poche à confirmer pendant les courses (sinon : capteur de proximité).',
    'Les appareils restés sur une version antérieure reçoivent et envoient comme avant, sans les gains.',
]
t = Tables()
corps = p('Fiche d\'évolution — version 1.0.8', 'Titre') + p(f'Emplettes — la liste de courses du foyer, de la recette au chariot — {DATE}', 'SousTitre')
corps += t.table([4.0, 13.0], ['Rubrique', 'Valeur'], [
    ['Version', '1.0.8'],
    ['Date', DATE],
    ['Origine', 'Demandes du maître d\'ouvrage des 30 et 31 décembre 2026 (temps de synchronisation, interface bloquée, coches décrochées dans la poche), puis clôture en version officielle'],
    ['Plateformes', 'Android (APK et APK de démonstration), Windows (installateur), web (navigateur, iPhone, iPad, PC), console Windows du catalogue.'],
    ['Version précédente', '1.0.7 — 29 décembre 2026'],
])
corps += p('') + h('1. Contenu livré') + puces(CONTENU_108)
corps += h('2. Contradictions signalées') + p(escape('Aucune contradiction en suspens.'))
corps += h('3. Écarts et points ouverts') + puces(OUVERTS_108)
ecrire('Fiche d\'evolution 1.0.7.odt', 'Fiche d\'evolution 1.0.8.odt', corps, t, 'Fiche d\'évolution 1.0.8')
# ------------------------------------------------------------------ Cahier de tests 1.0
ESSAIS = [  # (procédure, résultat attendu, auto)
    ('Premier lancement sur un appareil neuf : choisir « Seul ».', 'Catalogue commun, enseignes et listes d\'exemple ; Accueil avec « Comment ça marche ».', 'Oui'),
    ('Premier lancement : « En foyer », créer un foyer ; sur un second appareil, le rejoindre avec son code.', 'Les deux appareils voient les mêmes magasins, listes et recettes choisies ; le nuage passe au vert.', '—'),
    ('Couper le réseau, modifier une liste, rétablir le réseau.', 'La modification passe à l\'autre appareil, sans perte.', '—'),
    ('Onglet Recettes : chercher « quiche », filtrer par saison puis par temps.', 'La liste se réduit ; « Effacer les filtres » la rétablit.', 'Oui'),
    ('Onglet Recettes : chercher « poisson en croûte de sel », puis « Poissons croute ».', 'Seules les recettes dont le titre contient poisson, croûte et sel ; accents, pluriels et mots de liaison sans effet.', 'Oui'),
    ('Ouvrir une recette, changer le nombre de personnes, passer à l\'onglet Recette.', 'Les quantités suivent ; les étapes sont numérotées.', 'Oui'),
    ('Sur la fiche : cocher des ingrédients, « Noter les ingrédients ».', 'Message « notée » ; la recette apparaît dans les Recettes choisies de l\'accueil et de la préparation.', 'Oui'),
    ('En préparation, toucher la recette choisie, puis « Ajouter à la liste ».', 'Les ingrédients vont dans leurs secteurs avec « pour : la recette » ; ceux à choisir ou à placer restent sous la recette.', 'Partiel'),
    ('Préparation : bouton de présentation de l\'en-tête, puis « A→Z ».', 'Articles regroupés par rayon, puis par secteur ; le tri A→Z s\'applique aux deux ; le choix est gardé.', '—'),
    ('Préparation : toucher le bouton des oubliés, cocher puis décocher un oubli.', 'Le volet s\'ouvre (aucun par défaut) ; l\'étiquette vole jusqu\'à la ligne ajoutée ; au décochage, la ligne se replie et l\'étiquette s\'efface.', 'Partiel'),
    ('Préparation : bouton des recettes, toucher une recette, cocher un ingrédient.', 'Les ingrédients d\'une seule recette se déplient ; l\'ingrédient va dans la liste, sans passer par la page de la recette.', 'Partiel'),
    ('Ignorer une recette dans une liste ; ouvrir une autre liste en préparation.', 'La recette reste à traiter dans l\'autre liste.', 'Oui'),
    ('Toucher la zone de recherche, ajouter un article d\'un toucher, puis un autre de deux touchers rapides.', 'Le volet ouvert se replie ; le clavier recouvre le bas sans le déplacer ; le premier s\'ajoute sans promotion, le second ouvre son volet de promotion ; le nom s\'affiche dans la zone, puis l\'étiquette vole jusqu\'à la ligne.', 'Oui'),
    ('Retirer un article (− à 1, ou décocher un oubli).', 'La ligne se replie ; l\'étiquette vole jusqu\'à la recherche, sans saccade, et s\'y brise en petits débris ; « retiré » s\'affiche ensuite avec « Annuler ».', '—'),
    ('Renommer une liste : nom libre avec, puis sans « Ajouter le magasin et la date ».', '« Anniversaire · Magasin du jj/mm/aaaa », puis « Anniversaire » ; nom vide = magasin et date.', '—'),
    ('Préparation : toucher « A→Z », puis le toucher de nouveau.', 'Secteurs par ordre alphabétique de leur nom, avec leurs bandeaux, puis de nouveau dans l\'ordre du catalogue ; le choix est retrouvé au lancement suivant.', '—'),
    ('Préparation : chercher un article courant (ex. « lait »).', 'Chaque article n\'est proposé qu\'une fois (même nom, même secteur, même marque).', '—'),
    ('Choisir une recette, ajouter ses ingrédients en préparation, puis faire les courses.', 'Les recettes choisies restent en haut de la préparation, puis en début de liste pendant les courses.', 'Oui'),
    ('Préparer › Nouvelle liste ; taper trois lettres, ajouter un article.', 'L\'article se range sous son secteur, dans l\'ordre du parcours ; volet Promo à la validation.', 'Oui'),
    ('Taper « tomates », puis trois lettres qui trouvent beaucoup d\'articles.', 'Tomate trouvée ; tous les articles trouvés dans la liste qui défile, sans « Voir plus ».', 'Oui'),
    ('Toucher une ligne : marque, promotion, mesure, lot, consigne.', 'Les choix s\'affichent sur la ligne.', 'Oui'),
    ('« Autres produits » sur un bandeau de secteur.', 'Les achats habituels d\'abord ; cocher les ajoute.', 'Oui'),
    ('Nouvelle liste depuis une liste type, une course passée, un mail collé.', 'La liste est créée et reste modifiable.', 'Oui'),
    ('« Liste prête », puis Courses › « Faire les courses ».', 'Choix du membre, du magasin et du parcours ; la liste suit l\'ordre des allées.', 'Oui'),
    ('En magasin : toucher une case, puis par appuis rapprochés.', 'Cochée, manquant (croix rouge), pas besoin (tiret gris), vide ; après 1,5 s le secteur se range.', 'Oui'),
    ('En magasin : toucher brièvement une case cochée, puis y garder le doigt un instant ; mettre le téléphone en poche.', 'Un appui bref ne décoche pas ; l\'appui maintenu vide la case ; aucune coche décrochée dans la poche ; Dépannage compte les touches ignorées.', 'Partiel'),
    ('Pendant les courses, essayer de modifier la liste depuis un autre appareil.', 'La liste en cours ne change pas ; les changements vont dans la préparation du jour.', 'Oui'),
    ('« Terminer » : bilan, montant, résumé au foyer.', 'Manquants, pas besoin et non cochés listés ; le mail part ; la course passe dans Terminées.', 'Partiel'),
    ('Refaire une course dans le même magasin.', 'Le parcours appris range la liste dans l\'ordre des coches précédentes.', 'Oui'),
    ('Toucher « ? » sur plusieurs écrans, puis l\'icône des gestes.', 'L\'aide décrit l\'écran en points à icône ; les gestes s\'affichent.', 'Oui'),
    ('Toucher le titre d\'un écran avec actions, puis d\'un écran sans action (Préparer).', 'Volet des actions suivies d\'« Aide » ; sans action, l\'aide en texte.', 'Oui'),
    ('Toucher « ? » sur l\'Accueil, la préparation, les courses, Gérer (toutes versions, Windows compris).', 'Message initial nommant la fonction de l\'écran ; chaque élément éclairé à sa place (barre du bas en premier sur l\'Accueil) ; textes brefs ; « Aide en texte » à la fin.', '—'),
    ('Préparation présentée par rayon.', 'Dans chaque rayon, articles par secteur puis A→Z, sans bandeaux de secteur ; le mail suit cet ordre.', '—'),
    ('Mise à jour Android ou Windows avec l\'application ouverte.', 'L\'installation aboutit ; l\'application redémarre dans la nouvelle version.', '—'),
    ('Descendre puis remonter une longue liste.', 'La barre des onglets s\'efface puis revient.', 'Oui'),
    ('Gérer › Foyer › Messages : envoyer un message.', 'Notification sur l\'autre appareil Android, même application fermée.', '—'),
    ('Couper le réseau, envoyer un message au foyer, rétablir le réseau.', '« Envoi en attente » dans Collaboration ; le message part dans les 30 s.', 'Oui'),
    ('Deux appareils sur la même liste : supprimer des articles sur l\'un.', 'L\'autre suit aussitôt, sans fenêtre « Synchronisation du foyer ».', '—'),
    ('Laisser un appareil hors ligne pendant de nombreuses modifications, puis le reconnecter ; ouvrir ensuite Gérer › Dépannage.', 'Fine barre « Synchronisation » en haut, sans bloquer l\'écran ; seules les parts changées sont reçues ; le journal donne durées et nombres, les compteurs les messages et octets par genre.', 'Partiel'),
    ('Fermer puis rouvrir l\'application sans rien changer ailleurs ; Gérer › Dépannage.', 'Aucune part de l\'état reçue à la réouverture.', 'Oui'),
    ('Console : publier une nouvelle version du catalogue.', 'Les appareils affichent la fenêtre des nouveautés (totaux) au lancement.', 'Partiel'),
    ('Gérer › Catalogue des produits et des marques : ajouter un produit, une marque.', 'Trouvés dans la recherche, marqués comme ajoutés par le foyer.', 'Oui'),
    ('Gérer › Apparence : changer de palette, d\'icônes des titres, de zoom et de tri.', 'Toute l\'application change de couleurs ; l\'aperçu, juste sous les réglages, suit chaque choix ; la loupe et « A→Z » de la préparation reprennent le zoom et le tri choisis.', 'Oui'),
    ('Gérer › Données : « Sauvegarder maintenant », puis restaurer ; corbeille et archives.', 'Fichier de sauvegarde obtenu ; éléments restaurés à leur place.', 'Partiel'),
    ('Mise à jour proposée dans l\'application (Android, Windows).', 'Téléchargement après autorisation, installation, données conservées.', '—'),
    ('iPhone ou iPad : Safari › emplettes.eu/web › Partager › « Sur l\'écran d\'accueil ».', 'L\'icône Emplettes s\'ouvre comme une application, même sans réseau.', '—'),
    ('Version web : ouvrir une première fois, puis après une nouvelle version, « Recharger ».', 'Le second démarrage est rapide (quelques secondes) ; la mise à jour ne retélécharge que les fichiers changés ; l\'application s\'ouvre sans réseau.', 'Partiel'),
    ('Site emplettes.eu : Accueil (chiffres, vidéo), Découvrir sur téléphone, Essayer.', 'Chiffres à jour ; écran lisible avec son explication ; la démonstration s\'ouvre.', '—'),
]
t = Tables()
corps = p('Cahier de tests — Emplettes', 'Titre') + p(f'Version testée : 1.0.8 — {DATE}', 'SousTitre')
corps += h('1. Mode d\'emploi')
corps += p(escape('Ce cahier remplace celui de la version 1.0 (conservé dans l\'historique du dépôt). Il reprend les fonctions décrites dans les fiches d\'évolution 1.0, 1.0.1, 1.0.2, 1.0.3, 1.0.4, 1.0.5, 1.0.6, 1.0.7 et 1.0.8.'))
corps += p(escape('Colonne « Auto » : « Oui » = rejoué par GitHub à chaque compilation ; « Partiel » = en partie ; « — » = manuel. Colonnes Windows, Android et Web : « OK » ou « KO ». Les essais de foyer demandent deux appareils.'))
corps += h('2. Essais') + t.table([1.0, 5.4, 5.0, 1.2, 1.5, 1.5, 1.4], ['N°', 'Procédure', 'Résultat attendu', 'Auto', 'Windows', 'Android', 'Web'],
                                  [[f'T{i}', a, b, c, '', '', ''] for i, (a, b, c) in enumerate(ESSAIS, 1)])
corps += h('3. Observations') + t.table([1.4, 2.4, 8.6, 4.6], ['N°', 'Plateforme', 'Constat', 'Suite donnée'], [['', '', '', ''] for _ in range(8)])
ecrire('Cahier de tests.odt', 'Cahier de tests.odt', corps, t, 'Cahier de tests 1.0.8')
