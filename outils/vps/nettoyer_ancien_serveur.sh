#!/usr/bin/env bash
# Emplettes — ménage sur l'ANCIEN serveur, après un déménagement (migrer.sh).
# Arrête et efface tout ce qu'Emplettes avait installé : services, mots de passe, clés, certificats,
# données des foyers, site, sauvegardes, archive de déménagement, comptes deploiement et sauvegarde.
# Laisse le système, le pare-feu et votre compte d'administration (pour pouvoir encore vous connecter).
# Refuse de tourner si le domaine pointe encore sur ce serveur (protection du serveur en service).
#
# Sur l'ANCIEN serveur seulement :
#   curl -fsSL https://raw.githubusercontent.com/ChristianFrench/liste-de-courses/main/outils/vps/nettoyer_ancien_serveur.sh -o nettoyer.sh
#   sudo bash nettoyer.sh
set -uo pipefail
vert() { printf '\n\033[1;32m== %s\033[0m\n' "$*"; }
stop() { printf '\n\033[1;31mArrêt : %s\033[0m\n' "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || stop "lancez le script avec sudo : sudo bash nettoyer.sh"

DOMAINE="$(sed -n 's/^DOMAINE=//p' /etc/emplettes/installation.conf 2>/dev/null | tr -d "'\"" | head -1)"
DOMAINE="${DOMAINE:-emplettes.eu}"
ICI="$(hostname -I 2>/dev/null) $(curl -4 -fsS --max-time 8 https://api.ipify.org 2>/dev/null)"
vert "Vérification : ce serveur n'est plus celui de $DOMAINE"
for nom in "$DOMAINE" "www.$DOMAINE" "mqtt.$DOMAINE" "ntfy.$DOMAINE"; do
  for ip in $(getent ahostsv4 "$nom" | awk '{print $1}' | sort -u); do
    for moi in $ICI; do
      [ "$ip" = "$moi" ] && stop "$nom pointe encore sur CE serveur ($ip). C'est le serveur en service : rien n'a été touché."
    done
    echo "   $nom → $ip (un autre serveur) : bon"
  done
done
echo "   Adresses de ce serveur : $ICI"

printf '\nTout ce qu'\''Emplettes a installé ici va être effacé définitivement.\nTapez EFFACER pour continuer : '
read -r REPONSE </dev/tty
[ "$REPONSE" = "EFFACER" ] || stop "abandon, rien n'a été touché."

vert "1/4 Arrêt des services"
for s in emplettes-sauvegarde.timer emplettes-sauvegarde.service relais-mail mosquitto ntfy nginx certbot.timer; do
  systemctl disable --now "$s" >/dev/null 2>&1 && echo "   arrêté  $s"
done

vert "2/4 Effacement des mots de passe, clés, certificats et données"
rm -f /home/*/emplettes-demenagement.tar.gz /root/emplettes-demenagement.tar.gz
rm -rf /etc/emplettes /etc/letsencrypt /etc/mosquitto/motsdepasse /etc/nginx/emplettes-*.htpasswd \
       /var/lib/mosquitto/* /var/lib/ntfy /var/cache/ntfy /srv/emplettes /var/backups/emplettes \
       /etc/systemd/system/relais-mail.service /etc/systemd/system/emplettes-sauvegarde.* \
       /usr/local/sbin/emplettes-sauvegarde /etc/ssh/sshd_config.d/20-sauvegarde.conf
systemctl daemon-reload

vert "3/4 Suppression des comptes deploiement et sauvegarde"
for u in deploiement sauvegarde; do
  pkill -u "$u" 2>/dev/null; id "$u" >/dev/null 2>&1 && userdel -r "$u" 2>/dev/null; echo "   $u supprimé"
done
systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null

vert "4/4 Contrôle"
reste=0
for f in /etc/emplettes /etc/letsencrypt /srv/emplettes /var/backups/emplettes /home/deploiement /home/sauvegarde; do
  [ -e "$f" ] && { echo "   RESTE  $f"; reste=1; }
done
ls /home/*/emplettes-demenagement.tar.gz 2>/dev/null && reste=1
[ "$reste" = 0 ] && vert "Ménage terminé. Vous pouvez résilier ce serveur chez OVH." || stop "il reste des éléments (voir ci-dessus)."
