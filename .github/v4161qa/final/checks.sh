#!/bin/bash
# Real-upgrade expectations. Usage: checks.sh <before> <upgrade> <after>
. /lane/final/common.sh; B=$1; U=$2; A=$3; L=upgrade
CHANGED="nginx-proxy redis php8.2 php8.3 php8.4 php8.5 php8.6"
read crc urc < $U/rc.txt
chk "$L: cli info rc" 0 "$crc"; chk "$L: replace rc (whole simulated ee cli update)" 0 "$urc"
img_exp=$(for i in $CHANGED; do awk -F'\t' -v i="easyengine/$i:" 'index($6,i)==1{print $1}' $B/containers.txt; done | sort -u)
# A site whose php or redis image changed is migrated as a whole project, so all its containers are new.
exp=$( { echo "$img_exp"; for c in $img_exp; do case $c in services_global*) ;; *) cut -f1 $B/containers.txt | grep "^${c%-*-1}-" ;; esac; done; } | grep . | sort -u | tr '\n' ' ' | sed 's/ $//')
info "$L: containers expected to be recreated: $exp"
changed=$(join -t$'\t' -j1 <(cut -f1,2 $B/containers.txt) <(cut -f1,2 $A/containers.txt) | awk -F'\t' '$2!=$3{print $1}' | sort | tr '\n' ' ' | sed 's/ $//')
chk "$L: containers: exactly those got new IDs" "$exp" "$changed"
restarted=$(join -t$'\t' -j1 <(cut -f1,4 $B/containers.txt) <(cut -f1,4 $A/containers.txt) | awk -F'\t' '$2!=$3{print $1}' | grep -vxF -f <(echo "$exp" | tr ' ' '\n'; echo services_global-cron_1) | tr '\n' ' ')
chk "$L: nothing else restarted (StartedAt; cron excluded, restarted by every migration run)" "" "$restarted"
chk "$L: same set of container names" "$(cut -f1 $B/containers.txt | tr '\n' ' ')" "$(cut -f1 $A/containers.txt | tr '\n' ' ')"
chk "$L: all containers running" "" "$(awk -F'\t' '$3!="running"{print $1":"$3}' $A/containers.txt | tr '\n' ' ')"
for c in $img_exp; do chk "$L: $c on the new tag" "easyengine/[a-z0-9.-]+:v4\.16\.1" "$(awk -F'\t' -v c=$c '$1==c{print $6}' $A/containers.txt)"; done
chk "$L: $C81 containers untouched (ID + StartedAt)" "$(grep "^$(cname $C81)-" $B/containers.txt | cut -f1,2,4 | tr '\n' ' ')" "$(grep "^$(cname $C81)-" $A/containers.txt | cut -f1,2,4 | tr '\n' ' ')"
chk "$L: $C81 php still php8.1:v4.16.0" "easyengine/php8\.1:v4\.16\.0" "$(awk -F'\t' -v c=$(cname $C81)-php-1 '$1==c{print $6}' $A/containers.txt)"
chk "$L: proxy nginx -v" "nginx version: nginx/1\.31\.11" "$(cat $A/nginx-v.txt)"; info "$L: proxy before: $(cat $B/nginx-v.txt)"
chk "$L: global redis-server --version" "Redis server v=8\.12\.2 .*" "$(cat $A/redis-v.txt)"
chk "$L: global redis running INFO" "redis_version:8\.12\.2" "$(cat $A/redis-info.txt)"
chk "$L: local redis ($LR) redis-server --version" "Redis server v=8\.12\.2 .*" "$(cat $A/lr-redis-v.txt)"; info "$L: redis before: $(cat $B/redis-v.txt) | local $(cat $B/lr-redis-v.txt)"
chk "$L: proxy /version.conf" 'add_header X-Powered-By "EasyEngine v4\.16\.1";' "$(cat $A/version-conf.txt)"
chk "$L: X-Powered-By on $CACHE" "EasyEngine v4\.16\.1" "$(grep -i '^x-powered-by' $A/headers.txt | head -1 | cut -d' ' -f2- | tr -d '\r')"
for i in $CHANGED; do chk "$L: DB options easyengine/$i" v4.16.1 "$(db "select value from options where key='easyengine/$i'")"; done
chk "$L: DB options easyengine/php8.1 unchanged (4.16.0 installs have no php8.1 row)" "$(grep '^easyengine/php8.1|' $B/options.txt | cut -d'|' -f2)" "$(db "select value from options where key='easyengine/php8.1'")"
chk "$L: DB options version" 4.16.1 "$(db "select value from options where key='version'")"
d=$(diff $B/migrations.txt $A/migrations.txt | tr '\n' ' '); chk "$L: migration rows unchanged" "" "$d"
skip="^(version$(for i in $CHANGED; do printf '|easyengine/%s' $i; done))\|"
d=$(diff <(grep -vE "$skip" $B/options.txt) <(grep -vE "$skip" $A/options.txt) | tr '\n' ' '); chk "$L: other options rows unchanged" "" "$d"
d=$(diff $B/sites.txt $A/sites.txt | tr '\n' ' '); chk "$L: sites table unchanged" "" "$d"
for i in nginx-proxy:v4.14.1 redis:v4.14.0 php8.2:v4.16.0 php8.3:v4.16.0 php8.4:v4.16.0 php8.5:v4.16.0 php8.6:v4.15.0; do chk "$L: old image easyengine/$i pruned" pruned "$(grep -q "^easyengine/$i	" $A/images.txt && echo present || echo pruned)"; done
chk "$L: easyengine/php8.1:v4.16.0 kept (in use)" kept "$(grep -q '^easyengine/php8.1:v4.16.0	' $A/images.txt && echo kept || echo gone)"
info "$L: images removed: $(comm -23 <(cut -f1 $B/images.txt) <(cut -f1 $A/images.txt) | tr '\n' ' ')| added: $(comm -13 <(cut -f1 $B/images.txt) <(cut -f1 $A/images.txt) | tr '\n' ' ')"
while read -r img dg; do chk "$L: $img RepoDigest = published index digest" "easyengine/[a-z0-9.-]+@$dg" "$(awk -v i=$img '$1==i{print $2}' $A/digests.txt)"; done < /out/expected-digests.txt
d=$(diff $B/http.txt $A/http.txt | tr '\n' ' '); chk "$L: HTTP codes of every site identical" "" "$d"
chk "$L: ee cli version" "EE 4\.16\.1" "$(cat $A/cli-version.txt)"
d=$(diff $B/site-list.txt $A/site-list.txt | tr '\n' ' '); chk "$L: ee site list unchanged" "" "$d"
chk "$L: ee site info rc 0 for every site" "" "$(grep -v 'rc=0' $A/site-info-rc.txt | tr '\n' ' ')"
for kv in 8.2=8.2.37 8.3=8.3.38 8.4=8.4.29 8.5=8.5.14 8.6=8.6.1 8.1=8.1.; do v=${kv%%=*}; for s in $(awk -v v="$v." 'index($2, v)==1{print $1}' $B/php-versions.txt); do
  chk "$L: php of $s ($v)" "${kv#*=}.*" "$(awk -v s=$s '$1==s{print $2}' $A/php-versions.txt)"; done; done
info "$L: php before: $(tr '\n' ';' < $B/php-versions.txt) after: $(tr '\n' ';' < $A/php-versions.txt)"
d=$(diff $B/php-modules.txt $A/php-modules.txt | tr '\n' ' '); chk "$L: php -m of every site unchanged" "" "$d"
chk "$L: disabled $DIS compose on php8.6:v4.16.1" 1 "$(grep -c 'easyengine/php8.6:v4.16.1' $A/dis-images.txt)"
chk "$L: disabled $DIS compose has no old tag of a changed image" 0 "$(grep -cE 'php8.6:v4.15.0|redis:v4.14.0|nginx-proxy:v4.14.1' $A/dis-images.txt)"
info "$L: disabled compose images before: $(tr '\n' ' ' < $B/dis-images.txt)| after: $(tr '\n' ' ' < $A/dis-images.txt)"
info "$L: global redis IP before: $(cat $B/redis-ip.txt)| after: $(cat $A/redis-ip.txt)"
info "$L: $C81 srcache + s before: $(tr '\n' ';' < $B/c81-cache.txt) after: $(tr '\n' ';' < $A/c81-cache.txt)"
chk "$L: $C81 page cache HIT after the upgrade" HIT "$(tail -1 $A/c81-cache.txt | cut -d' ' -f1)"
chk "$L: $C81 cached response under 1 s (no stale redis upstream)" '0\.[0-9]+' "$(tail -1 $A/c81-cache.txt | cut -d' ' -f2)"
awk '{bad=0; for(i=2;i<=NF;i++){split($i,a,"=");c=a[2]; if(c=="000"||c ~ /^5/) bad=1} if(bad){n++; if(!f)f=$1; l=$1}} END{printf "%d failed rounds", n; if(n) printf ", first %s last %s span %.2f s", f, l, l-f; print ""}' $U/probe.txt > $U/downtime.txt
fastgap $U/fastprobe.txt > $U/fastgap.txt
info "$L: probe all sites (0.25 s): $(cat $U/downtime.txt) of $(wc -l < $U/probe.txt)"
info "$L: PROXY DOWNTIME fast probe $C81 (0.05 s): $(cat $U/fastgap.txt)"
grep -E " ($PROXY|$REDIS) " $U/docker-events.txt | grep -E ' (kill|die|stop|destroy|create|start) ' | awk '{printf "%.3f %s %s %s\n", $1/1e9, $2, $3, $4}' > $U/global-events.txt
info "$L: global container events: $(tr '\n' ';' < $U/global-events.txt)"
info "$L: ee.log reloads: $(grep -o 'Reloading nginx of [^ ]*' $U/ee.log.part | sort | uniq -c | tr -s ' \n' ' ')"
eelog_checks $L $U/ee.log.part
grep -iE 'nginx-proxy|redis|migrat|prune|pull|Error|Warning|ready after|Reloading' $U/ee.log.part | tail -100 > $U/ee-log-key.txt
exit 0
