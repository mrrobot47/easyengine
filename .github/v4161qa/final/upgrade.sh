#!/bin/bash
# Installs <phar> the way `ee cli update` does after its download and md5 check, with probes and docker events running:
# every site over HTTP every ~0.25 s, and $C81 (never recreated, page-cache HIT) every 0.05 s for the proxy downtime.
# Usage: upgrade.sh <dir> <phar>
. /lane/final/common.sh; D=$1; NEW=$2; mkdir -p $D; rm -f /tmp/f161-stop
mark=$(eelog_mark)
docker events --format '{{.TimeNano}} {{.Type}} {{.Action}} {{.Actor.Attributes.name}} {{.Actor.Attributes.image}}' > $D/docker-events.txt 2>&1 & EP=$!
( while [ ! -e /tmp/f161-stop ]; do t=$(date +%s.%N); line="$t"; for s in $SITES; do line="$line h:$s=$(curl -s -m 3 -o /dev/null -w '%{http_code}' --resolve "$s:80:127.0.0.1" "http://$s/")"; done; echo "$line" >> $D/probe.txt; sleep 0.25; done ) & PP=$!
( while [ ! -e /tmp/f161-stop ]; do echo "$(date +%s.%N) $(curl -s --connect-timeout 0.2 -m 1 -o /dev/null -w '%{http_code}' --resolve "$C81:80:127.0.0.1" "http://$C81/")" >> $D/fastprobe.txt; sleep 0.05; done ) & FP=$!
sleep 3
T=/tmp/ee_$(date +%s%N).phar; cp "$NEW" $T
echo "START $(ts) free=$(df -BM --output=avail /var/lib/docker | tail -1 | tr -d ' ')" > $D/cmd.txt; s=$(date +%s.%N)
php $T cli info > $D/cliinfo.out 2> $D/cliinfo.err; rc=$?
if [ $rc -ne 0 ] || ! grep -qi 'EE version' $D/cliinfo.out; then echo "Error: The downloaded PHAR is broken, try running ee cli update again." > $D/update.out; rm -f $T; urc=1
else chmod $(stat -c %a /usr/local/bin/ee) $T && mv $T /usr/local/bin/ee && echo "Success: Updated EE." > $D/update.out; urc=$?; fi
e=$(date +%s.%N)
echo "END $(ts) cli-info-rc=$rc update-rc=$urc wall=$(awk "BEGIN{printf \"%.1f\", $e - $s}")s free=$(df -BM --output=avail /var/lib/docker | tail -1 | tr -d ' ')" >> $D/cmd.txt
echo "$rc $urc" > $D/rc.txt; echo "$s $e" > $D/window.txt
sleep 10; touch /tmp/f161-stop; wait $PP $FP 2>/dev/null; kill $EP 2>/dev/null
eelog_since "$mark" > $D/ee.log.part
cat $D/cmd.txt $D/update.out; tail -5 $D/cliinfo.err
