#!/bin/bash
# State after the php pull failure (fault off). Expected: rc 1, old phar kept, everything reverted: the globals and the local-redis
# site already on the new images back on the old ones, DB, compose files and HTTP as before. Usage: failcheck.sh <before> <fail> <after-fail>
. /lane/final/common.sh; B=$1; U=$2; A=$3; L=failphp
read -r crc urc < $U/rc.txt
chk "$L: cli info rc (failed)" '[1-9][0-9]*' "$crc"
chk "$L: update rc (phar not replaced)" 1 "$urc"
chk "$L: fault fired at upgrade-$W86-containers" 1 "$(grep -c 'fault fired' $FIRED 2>/dev/null)"
chk "$L: the php8.6:v4.16.1 pull failed" '[1-9][0-9]*' "$(grep -ciE 'php8.6.*(error|fail|denied|refused|reset)|(error|fail).*php8.6|php Error Get \"https://registry' $U/ee.log.part)"
for st in upgrade-services_global-redis_1-container upgrade-services_global-nginx-proxy_1-container upgrade-r-wplr.test-containers; do
  chk "$L: ee.log: $st had completed before the fault" '[1-9][0-9]*' "$(grep -c "Executed $st" $U/ee.log.part)"; done
for st in upgrade-services_global-redis_1-container backup-global-docker-compose-file disable-r-wplr.test-containers disable-r-w86.test-containers update-disabled-r-dis.test-docker-compose; do
  chk "$L: ee.log: $st reverted" '[1-9][0-9]*' "$(grep -c "Reverting $st" $U/ee.log.part)"; done
chk "$L: ee cli version" "EE 4\.16\.0" "$(cat $A/cli-version.txt)"
for f in options migrations sites php-versions php-modules http site-list dis-images; do d=$(diff $B/$f.txt $A/$f.txt | tr '\n' ' '); chk "$L: $f identical to before" "" "$d"; done
d=$(diff $B/compose.md5 $A/compose.md5 | tr '\n' ' '); chk "$L: global and site compose files identical (md5, incl. the disabled site)" "" "$d"
d=$(diff <(cut -f1,6 $B/containers.txt) <(cut -f1,6 $A/containers.txt) | tr '\n' ' '); chk "$L: every container on its image from before" "" "$d"
chk "$L: containers all running" "" "$(awk -F'\t' '$3!="running"{print $1":"$3}' $A/containers.txt | tr '\n' ' ')"
chk "$L: no support containers left" "" "$(cut -f1 $A/containers.txt | grep -i support | tr '\n' ' ')"
chk "$L: no pending global compose snapshot left" absent "$([ -e /opt/easyengine/.backup/services/docker-compose.yml.backup.pending ] && echo present || echo absent)"
chk "$L: proxy nginx -v back" "$(cat $B/nginx-v.txt)" "$(cat $A/nginx-v.txt)"
chk "$L: redis back on the old server" "$(cat $B/redis-info.txt)" "$(cat $A/redis-info.txt)"
chk "$L: local redis back" "$(cat $B/lr-redis-v.txt)" "$(cat $A/lr-redis-v.txt)"
chk "$L: $C81 containers untouched (ID + StartedAt)" "$(grep "^$(cname $C81)-" $B/containers.txt | cut -f1,2,4 | tr '\n' ' ')" "$(grep "^$(cname $C81)-" $A/containers.txt | cut -f1,2,4 | tr '\n' ' ')"
chk "$L: $C81 page cache HIT after the rollback" HIT "$(tail -1 $A/c81-cache.txt | cut -d' ' -f1)"
chk "$L: $C81 cached response under 1 s after the rollback" '0\.[0-9]+' "$(tail -1 $A/c81-cache.txt | cut -d' ' -f2)"
info "$L: global redis IP before: $(cat $B/redis-ip.txt)| after: $(cat $A/redis-ip.txt)"
info "$L: site containers whose ID changed: $(join -t$'\t' -j1 <(cut -f1,2 $B/containers.txt) <(cut -f1,2 $A/containers.txt) | awk -F'\t' '$2!=$3{print $1}' | tr '\n' ' ')"
awk '{bad=0; for(i=2;i<=NF;i++){split($i,a,"=");c=a[2]; if(c=="000"||c ~ /^5/) bad=1} if(bad){n++}} END{print n+0 " failed probe rounds of " NR}' $U/probe.txt > $U/downtime.txt
info "$L: probe (all sites, 0.25 s): $(cat $U/downtime.txt); fast probe $C81: $(fastgap $U/fastprobe.txt); $(tail -1 $U/cmd.txt)"
grep -E 'Error|Reverting|Warning|fault|Reloading nginx' $U/ee.log.part | cut -c1-250 > $U/ee-log-key.txt
exit 0
