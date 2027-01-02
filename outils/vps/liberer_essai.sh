#!/bin/bash
# Retire le mot de passe du dossier des versions d'essai (17/12/2026, Aristide) :
#   https://<domaine>/telechargements/essai/   devient libre, comme le dépôt officiel.
# La console d'administration (telechargements/console/) reste protégée : elle contient le code éditeur.
#
# À lancer une fois sur le serveur, connecté en ssh :
#   sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/ChristianFrench/liste-de-courses/<commit>/outils/vps/liberer_essai.sh)"
# Pour remettre la protection : relancer proteger_telechargements.sh (garder les mots de passe : O).
set -euo pipefail
echo "Versions d'essai sans mot de passe (script du 17/12/2026)"
[ "$(id -u)" = 0 ] || { echo "À lancer avec sudo."; exit 1; }
CONF=/etc/nginx/sites-available/emplettes
[ -f "$CONF" ] || { echo "Configuration Nginx introuvable : $CONF"; exit 1; }
cp "$CONF" "$CONF.avant-liberation"
python3 - "$CONF" <<'PY'
import sys
p = sys.argv[1]
t = open(p).read()
a = 'auth_basic "Emplettes - essais"; auth_basic_user_file /etc/nginx/emplettes-essai.htpasswd;'
if a in t:
    t = t.replace(a, '')
    open(p, 'w').write(t)
    print('Nginx : dossier essai/ libre ; console/ toujours protégée.')
else:
    print('Le dossier essai/ n\'était pas protégé : rien à changer.')
PY
if nginx -t 2>/dev/null; then
  systemctl reload nginx
else
  nginx -t || true
  cp "$CONF.avant-liberation" "$CONF"; systemctl reload nginx
  echo "Erreur dans la configuration : rien n'a changé."; exit 1
fi
echo "C'est fait."
