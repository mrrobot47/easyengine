#!/bin/bash
# Pull-failure leg: a docker-compose wrapper (/usr/local/sbin, ahead of /usr/local/bin) that, once ee.log's last step is
# "Executing upgrade-<site>-containers...", rejects the lane's outbound HTTPS (Docker Hub) until `fault-site.sh off`.
# Every image the run needs before that step is already local, so the only pull that fails is that site's new php image.
# Usage: fault-site.sh on <site> | off
W=/usr/local/sbin/docker-compose; FIRED=/var/tmp/r161-fault-fired.txt; IF=$(ip route show default | awk '{print $5; exit}'); RULE="OUTPUT -o ${IF:-eth0} -p tcp --dport 443 -j REJECT --reject-with tcp-reset"
case $1 in
on) printf '#!/bin/bash\nSTEP="Executing upgrade-%s-containers..."; FIRED=%s; RULE="%s"\n' "$2" "$FIRED" "$RULE" > $W
  cat >> $W <<'WR'
last=$(grep -oE '(Executing|Reverting) [^ ]+' /opt/easyengine/logs/ee.log 2>/dev/null | tail -1)
if [ "$last" = "$STEP" ] && [[ " $* " == *" up "* ]] && ! iptables -C $RULE 2>/dev/null; then
  iptables -I $RULE && echo "$(date -u +%T.%N) fault fired: Docker Hub blocked before docker-compose $*" >> $FIRED; fi
exec /usr/local/bin/docker-compose "$@"
WR
  chmod 0755 $W; rm -f $FIRED ;;
off) rm -f $W; while iptables -C $RULE 2>/dev/null; do iptables -D $RULE; done; echo "fault off, rule present: $(iptables -C $RULE 2>/dev/null && echo yes || echo no)" ;;
esac
