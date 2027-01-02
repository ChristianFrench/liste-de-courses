#!/bin/bash
# Réglage réseau du serveur : algorithme d'envoi BBR + file « fq » + tampons TCP plus grands.
# Accélère les téléchargements (APK, exe) sur un seul flux.
#   sudo bash reseau_bbr.sh           → applique le réglage (immédiat, gardé au redémarrage)
#   sudo bash reseau_bbr.sh annuler   → revient aux réglages d'origine de Debian
set -e
[ "$(id -u)" = 0 ] || { echo "À lancer avec sudo."; exit 1; }
F=/etc/sysctl.d/90-emplettes-reseau.conf

echo "Avant : $(sysctl -n net.ipv4.tcp_congestion_control), file $(sysctl -n net.core.default_qdisc)"
if [ "${1:-}" = annuler ]; then
  rm -f "$F"
  sysctl -w net.ipv4.tcp_congestion_control=cubic net.core.default_qdisc=pfifo_fast >/dev/null
  sysctl --system >/dev/null
  echo "Réglage annulé."
else
  modprobe tcp_bbr 2>/dev/null || true
  grep -qw bbr /proc/sys/net/ipv4/tcp_available_congestion_control || { echo "BBR indisponible sur ce noyau : rien changé."; exit 1; }
  echo tcp_bbr > /etc/modules-load.d/emplettes-bbr.conf
  cat > "$F" <<'EOF'
# Emplettes : envoi plus rapide sur un seul flux (outils/vps/reseau_bbr.sh)
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.ipv4.tcp_rmem = 4096 131072 16777216
net.ipv4.tcp_wmem = 4096 65536 16777216
net.ipv4.tcp_slow_start_after_idle = 0
EOF
  sysctl --system >/dev/null
  # La nouvelle file ne s'applique qu'aux interfaces recréées : on la pose tout de suite sur l'interface principale.
  IF=$(ip route show default | awk '{print $5; exit}')
  [ -n "$IF" ] && tc qdisc replace dev "$IF" root fq 2>/dev/null || true
  systemctl reload nginx 2>/dev/null || true
  echo "Réglage appliqué."
fi
echo "Après : $(sysctl -n net.ipv4.tcp_congestion_control), file $(sysctl -n net.core.default_qdisc)"
