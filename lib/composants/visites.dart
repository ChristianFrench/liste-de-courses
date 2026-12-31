// Aide dynamique : la visite de chaque écran (23/12/2026, consignes d'Aristide).
// - Le message initial nomme la fonction de l'écran, en une phrase.
// - Les étapes vont du plus important au moins important.
// - Les textes sont brefs : la fonction essentielle d'un bouton ou d'une option, sans répéter ce qui se voit.
// - Les éléments sont ciblés précisément : texte affiché, info-bulle (« Chercher une recette ») ou repère
//   (« #onglets », « #recherche », « #titre », « #bas », « #corps »). Plusieurs cibles avec `ensemble` :
//   la zone qui les réunit toutes.
import 'entete.dart' show Aides;

class EtapeAide {
  const EtapeAide(this.cibles, this.titre, this.texte, {this.ensemble = false});
  final List<String> cibles;
  final String titre;
  final String texte;
  final bool ensemble;
}

class VisiteEcran {
  const VisiteEcran(this.fonction, this.etapes);
  final String fonction;
  final List<EtapeAide> etapes;
}

const _titre = EtapeAide(['#titre'], 'Le titre', 'Le toucher propose les actions de l\'écran.');

const visites = <String, VisiteEcran>{
  Aides.accueil: VisiteEcran('Accueil de l\'application et résumé des listes', [
    EtapeAide(['#onglets'], 'Les cinq boutons du bas',
        'Accueil : où en sont vos listes.\n'
        'Recettes : choisir des plats, leurs ingrédients vont dans la liste.\n'
        'Préparer : écrire les listes de courses.\n'
        'Courses : faire les courses en magasin, cocher le chariot.\n'
        'Gérer : foyer, magasins, catalogue et réglages.'),
    EtapeAide(['En préparation', 'À faire', 'Courses en cours', 'Recettes choisies', 'Terminées'], 'Vos listes',
        'Où en est chaque liste, en ce moment. Touchez-en une pour la reprendre.',
        ensemble: true),
    EtapeAide(['Je choisis mes recettes', 'Je prépare ma liste', 'Je la valide', 'Je fais mes courses'], 'Les quatre étapes',
        'Touchez-en une pour la découvrir.',
        ensemble: true),
    EtapeAide(['Chercher une recette'], 'Chercher une recette', 'Depuis n\'importe quel écran.'),
  ]),
  Aides.recettes: VisiteEcran('Choisir des recettes', [
    EtapeAide(['#recherche', 'Chercher une recette'], 'Chercher', 'Un mot du titre ou d\'un ingrédient.'),
    EtapeAide(['Type', 'Difficulté', 'Temps', 'De saison'], 'Filtres', 'Pour réduire la liste ; « Effacer les filtres » la rétablit.',
        ensemble: true),
    EtapeAide(['#corps'], 'Les recettes', 'Touchez-en une pour voir sa fiche. « notée » : déjà choisie.'),
  ]),
  Aides.ficheRecette: VisiteEcran('Fiche d\'une recette', [
    EtapeAide(['Noter les ingrédients', 'Mettre à jour la note'], 'Noter les ingrédients',
        'Les ingrédients cochés iront dans la liste en préparation.'),
    EtapeAide(['Ingrédients', 'Recette'], 'Ingrédients et recette', 'Les quantités, puis les étapes.', ensemble: true),
    EtapeAide(['Caractéristiques'], 'Caractéristiques', 'Changer le nombre de personnes recalcule les quantités.'),
  ]),
  Aides.preparer: VisiteEcran('Les listes en préparation', [
    EtapeAide(['Nouvelle liste'], 'Nouvelle liste', 'Choisir le magasin, puis la façon de la remplir.'),
    EtapeAide(['En préparation', 'Prêtes pour les courses'], 'Vos listes', 'Touchez une liste pour la reprendre.', ensemble: true),
  ]),
  Aides.courses: VisiteEcran('Les courses, de la liste prête au ticket', [
    EtapeAide(['À faire'], 'À faire', 'Touchez une liste pour partir faire les courses.'),
    EtapeAide(['En cours'], 'En cours', 'Les courses en pause, à reprendre.'),
    EtapeAide(['Terminées'], 'Terminées', 'Touchez une course pour joindre son ticket.'),
  ]),
  Aides.gerer: VisiteEcran('Réglages de l\'application', [
    EtapeAide(['Mon foyer'], 'Mon foyer', 'Partager les listes avec d\'autres personnes.'),
    EtapeAide(['Courses'], 'Courses', 'Magasins, catalogues des produits et des marques.'),
    EtapeAide(['Paramètres'], 'Paramètres', 'Apparence, sauvegardes, corbeille.'),
  ]),
  Aides.nouvelleListe: VisiteEcran('Créer une liste', [
    EtapeAide(['#corps'], 'Façons de remplir', 'Par secteur, simple, depuis une liste type, une course passée ou un texte.'),
    EtapeAide(['Magasin'], 'Magasin', 'Il range la liste dans l\'ordre de ses allées.'),
  ]),
  Aides.listeSimple: VisiteEcran('Une liste sans secteurs', [
    EtapeAide(['#recherche'], 'Ajouter un article', 'Trois lettres suffisent.'),
    EtapeAide(['Liste prête'], 'Liste prête', 'Elle peut alors être rangée par rayons pour le magasin.'),
  ]),
  Aides.enMagasin: VisiteEcran('Les courses en magasin', [
    EtapeAide(['#corps'], 'La liste', 'Toucher la case : dans le chariot. Appuis rapprochés : manquant, puis pas besoin. Pour décocher : garder le doigt un instant.'),
    EtapeAide(['Terminer'], 'Terminer', 'Voir ce qui manque, puis ranger la course.'),
    EtapeAide(['Pause'], 'Pause', 'Interrompre sans rien perdre.'),
  ]),
  Aides.consultation: VisiteEcran('Consulter une liste', [_titre]),
  Aides.foyer: VisiteEcran('Le foyer et ses membres', [
    EtapeAide(['Code de partage'], 'Code de partage', 'À saisir sur un autre appareil pour rejoindre le foyer.'),
    EtapeAide(['Membres'], 'Membres', 'Point vert : en ligne. Touchez un membre pour l\'inviter ou le retirer.'),
    _titre,
  ]),
  Aides.collaboration: VisiteEcran('Échanges entre membres du foyer', [
    EtapeAide(['Communication'], 'Communication', 'Une notification ou un mail à tout le foyer.'),
    EtapeAide(['Membres'], 'Membres', 'Les messages de chacun.'),
    EtapeAide(['Synchronisation'], 'Synchronisation', 'L\'état des échanges entre appareils.'),
  ]),
  Aides.historiqueMembre: VisiteEcran('Messages d\'un membre', [
    EtapeAide(['#corps'], 'Journal', 'Gardé sur cet appareil seulement.'),
  ]),
  Aides.synchronisation: VisiteEcran('Échanges entre les appareils du foyer', [
    EtapeAide(['#corps'], 'État', 'Le voyant, puis la dernière liaison de chaque appareil.'),
    EtapeAide(['Dépannage'], 'Dépannage', 'Tout renvoyer si un appareil n\'est pas à jour.'),
  ]),
  Aides.essaiMail: VisiteEcran('Envoyer un mail au foyer', [
    EtapeAide(['#corps'], 'Le mail', 'La réponse du service d\'envoi s\'affiche dessous.'),
  ]),
  Aides.magasins: VisiteEcran('Vos magasins', [
    EtapeAide(['#corps'], 'Magasins', 'Touchez-en un pour ses parcours, le renommer ou le supprimer.'),
    _titre,
  ]),
  Aides.parcours: VisiteEcran('Parcours appris dans ce magasin', [
    EtapeAide(['#corps'], 'Parcours', 'L\'ordre des secteurs, par membre ; il s\'affine à chaque course.'),
  ]),
  Aides.typesPromotion: VisiteEcran('Types de promotion', [
    EtapeAide(['#corps'], 'Types', 'Touchez-en un pour le modifier.'),
    _titre,
  ]),
  Aides.typesMesure: VisiteEcran('Mesures des produits', [
    EtapeAide(['#corps'], 'Mesures', 'Touchez-en une pour la modifier ou voir ses articles.'),
    _titre,
  ]),
  Aides.typesPackaging: VisiteEcran('Packagings des produits', [
    EtapeAide(['#corps'], 'Packagings', 'Touchez-en un pour le modifier ou voir ses articles.'),
    _titre,
  ]),
  Aides.catalogue: VisiteEcran('Catalogue des produits', [
    EtapeAide(['#corps'], 'Rayons et secteurs', 'Touchez un secteur pour ses produits ; le crayon modifie. Petit + : ajouté par le foyer.'),
  ]),
  Aides.produit: VisiteEcran('Fiche d\'un produit', [_titre]),
  Aides.marques: VisiteEcran('Marques par secteur', [
    EtapeAide(['#corps'], 'Marques', 'Touchez-en une pour la renommer partout ; glisser à gauche la retire.'),
  ]),
  Aides.historique: VisiteEcran('Courses passées', [
    EtapeAide(['#corps'], 'Courses', 'Touchez-en une pour son ticket ou en faire une liste type.'),
  ]),
  Aides.archives: VisiteEcran('Courses archivées', [
    EtapeAide(['#corps'], 'Archives', 'Touchez une course pour la remettre en historique.'),
  ]),
  Aides.ticket: VisiteEcran('Ticket de caisse d\'une course', [_titre]),
  Aides.apparence: VisiteEcran('Couleurs et présentation', [
    EtapeAide(['Aperçu'], 'Aperçu', 'Le résultat de vos choix, en direct.'),
    EtapeAide(['#corps'], 'Réglages', 'Palettes, icônes, zoom et tri.'),
  ]),
  Aides.donnees: VisiteEcran('Conservation des données', [
    EtapeAide(['#corps'], 'Réglages', 'Sauvegardes, seuil des achats habituels, archivage.'),
  ]),
  Aides.sauvegardes: VisiteEcran('Sauvegardes de l\'appareil', [
    EtapeAide(['Sauvegarder maintenant'], 'Sauvegarder maintenant', 'Une copie tout de suite.'),
    EtapeAide(['#corps'], 'Copies', 'Touchez-en une pour la restaurer.'),
  ]),
  Aides.corbeille: VisiteEcran('Éléments supprimés', [
    EtapeAide(['#corps'], 'Corbeille', 'Touchez un élément pour le restaurer.'),
    _titre,
  ]),
  Aides.bienvenue: VisiteEcran('Premier lancement', [
    EtapeAide(['Seul'], 'Seul', 'L\'application sur cet appareil uniquement.'),
    EtapeAide(['Créer un foyer'], 'Créer un foyer', 'Partager les listes avec d\'autres.'),
    EtapeAide(['Rejoindre un foyer'], 'Rejoindre un foyer', 'Avec le code reçu d\'un membre.'),
  ]),
  Aides.generale: VisiteEcran('Utiliser cet écran', [_titre]),
};
