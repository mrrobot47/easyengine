#!/bin/bash
# WordPress matrix on the upgraded 4.16.1 lane. Usage: wpm.sh batch <ver...> | switch <site> <from> <to> | create-sw <site> <cache 0|1> | delete <site...>
# Results go to $RES (/out/wpm-results.txt), logs and findings to /out/wpm/<label>/.
. /lane/final/common.sh; cd /tmp; export RES=/out/wpm-results.txt; O=/out/wpm; mkdir -p $O
W="--admin-user=admin --admin-email=a@example.com --admin-pass=Adm1nPass4161x"
tag() { [ "$1" = 8.1 ] && echo v4.16.0 || echo v4.16.1; }
declare -A PV=([8.1]=8.1.34 [8.2]=8.2.37 [8.3]=8.3.38 [8.4]=8.4.29 [8.5]=8.5.14 [8.6]=8.6.1)
# Lines that are lifecycle chatter, not findings.
# Seen on images this release doesn't change (php8.1:v4.16.0, postfix, nginx) and at every site create/restart: reported, not counted.
KNOWN='\[emerg\].*(conf\.d/main\.conf" failed|host not found in upstream "[^"]*_php:9000")|.(user|group). directive is ignored when FPM is not running as root|warning: not owned by root: /var/spool/postfix/\.|Error running notify command: nginx -s reload, exit status 1|setrlimit\(RLIMIT_NOFILE, [0-9]+\) failed|TRUST_DOWNSTREAM_PROXY|custom dhparam\.pem file was provided|Unknown file ./purge_all_cache\.lua. found in data dir'
BENIGN='NOTICE: (fpm is running|ready to handle connections|Terminating|exiting, bye-bye|Finishing|using inherited socket)|docker-entrypoint|Configuration complete; ready for start up|ee\.(DEBUG|INFO)'
dbg() { echo $SITES_DIR/$1/app/htdocs/wp-content/debug.log; }
lmark() { local s=$1; date -u +%Y-%m-%dT%H:%M:%S.%NZ > /tmp/wpm-$s.ts
  { find -L $SITES_DIR/$s/logs -type f -printf '%p %s\n' 2>/dev/null; echo "$(dbg $s) $(stat -c %s $(dbg $s) 2>/dev/null || echo 0)"; } > /tmp/wpm-$s.sz; eelog_mark > /tmp/wpm-$s.ee; }
# lcollect <site> <label>: everything logged since lmark; findings = warning/error-like lines (minus chatter), 5xx in access logs, ee.log ERROR/WARNING.
lcollect() { local s=$1 L=$2 D=$O/$2/logs-$1 f off c; mkdir -p $D
  for f in $(find -L $SITES_DIR/$s/logs -type f 2>/dev/null) $(dbg $s); do [ -f $f ] || continue; off=$(awk -v f=$f '$1==f{print $2}' /tmp/wpm-$s.sz); off=${off:-0}
    [ "$(stat -c %s $f)" -lt "$off" ] && off=0; tail -c +$((off+1)) $f > $D/file_$(echo ${f#$SITES_DIR/$s/} | tr / _); done
  for c in $(docker ps -a --format '{{.Names}}' | grep "^$(cname $s)-") $PROXY $REDIS; do docker logs --since $(cat /tmp/wpm-$s.ts) $c > $D/docker_$c.log 2>&1; done
  eelog_since "$(cat /tmp/wpm-$s.ee)" > $D/ee.part
  { grep -HiE 'warn|error|fatal|notice|deprecat|crit|alert|emerg|exception|segfault|exited on signal' $(ls $D/file_* $D/docker_* 2>/dev/null | grep -v access) | grep -vE "$BENIGN"
    grep -HE '" 5[0-9][0-9] ' $D/file_*access* 2>/dev/null; grep -HE 'ee\.(ERROR|WARNING|CRITICAL):' $D/ee.part; } > $D/all.txt
  grep -E "$KNOWN" $D/all.txt > $D/known.txt; grep -vE "$KNOWN" $D/all.txt > $D/findings.txt
  info "$L: $s known pre-existing startup lines: $(wc -l < $D/known.txt)"
  chk "$L: $s logs clean (nginx, php, wp debug.log, docker logs, proxy/redis, ee.log)" 0 "$(wc -l < $D/findings.txt)"
  head -5 $D/findings.txt | cut -c1-300 | while read -r l; do info "$L: $s finding: $l"; done; }
# web <site> <label> <cache 0|1> <ver>: pages, REST, cron, media, checksums, php, cache.
web() { local s=$1 L=$2 cache=$3 v=$4 id mid url
  id=$(wpx $s "post create --post_title=wpm-$L --post_content=hello --post_status=publish --porcelain" 2>&1 | tr -d '\r' | tail -1)
  chk "$L: $s wp post create" '[0-9]+' "$id"
  chk "$L: $s GET /" 200 "$(hcode $s /)"; url=$(wpx $s "eval 'echo get_permalink($id);'" 2>&1 | tr -d '\r' | tail -1); chk "$L: $s GET a post ${url#http://$s}" 200 "$(hcode $s "${url#http://$s}")"
  chk "$L: $s GET /wp-admin/ (redirect to login)" 302 "$(hcode $s /wp-admin/)"; chk "$L: $s GET /wp-login.php" 200 "$(hcode $s /wp-login.php)"
  chk "$L: $s GET /wp-json/" 200 "$(hcode $s /wp-json/)"; chk "$L: $s GET /wp-cron.php" 200 "$(hcode $s /wp-cron.php)"
  chk "$L: $s REST post JSON has the title" 1 "$(hbody $s "/wp-json/wp/v2/posts/$id" | grep -c "wpm-$L")"
  mid=$(ee shell $s --command='wp media import /var/www/htdocs/wp-admin/images/wordpress-logo.png --porcelain' 2>&1 | tr -d '\r' | grep -E '^[0-9]+$' | tail -1)
  chk "$L: $s ee shell wp media import" '[0-9]+' "$mid"
  url=$(wpx $s "eval 'echo wp_get_attachment_url($mid);'" 2>&1 | tr -d '\r' | tail -1); chk "$L: $s uploaded media served" 200 "$(hcode $s "${url#http://$s}")"
  chk "$L: $s ee shell wp core verify-checksums" 1 "$(ee shell $s --command='wp core verify-checksums' 2>&1 | grep -c 'Success: WordPress installation verifies against checksums')"
  chk "$L: $s php image" "easyengine/php$v:$(tag $v)" "$(docker inspect -f '{{.Config.Image}}' $(cname $s)-php-1)"
  chk "$L: $s php -v" "PHP ${PV[$v]//./\\.} .*" "$(docker exec $(cname $s)-php-1 php -v | head -1)"
  docker exec $(cname $s)-php-1 php -m > $O/$L/php-m-$s.txt 2>&1; info "$L: $s php -m: $(grep -c . $O/$L/php-m-$s.txt) lines"
  if [ $cache = 1 ]; then CACHE=$s objcache "$L"; CACHE=$s pagecache "$L"
    ee site clean $s > $O/$L/clean-$s.txt 2>&1; chk "$L: $s ee site clean rc" 0 "$?"
    chk "$L: $s first fetch after clean is a MISS" MISS "$(CACHE=$s srch /)"
  else chk "$L: $s no cache headers (x-srcache*)" 0 "$(curl -s -m 20 -D - -o /dev/null --resolve "$s:80:127.0.0.1" "http://$s/" | grep -ci '^x-srcache')"; fi; }
create() { local s=$1 v=$2 cache=$3 L=$4 f=""; [ $cache = 1 ] && f=--cache
  ee site create $s --type=wp --php=$v $f --title=wpm $W > $O/$L/create-$s.txt 2>&1; chk "$L: ee site create $s --php=$v $f rc" 0 "$?"
  for k in "WP_DEBUG true" "WP_DEBUG_LOG true" "WP_DEBUG_DISPLAY false"; do wpx $s "config set ${k% *} ${k#* } --raw" > /dev/null 2>&1; done
  chk "$L: $s WP_DEBUG_LOG on" true "$(wpx $s 'config get WP_DEBUG_LOG' 2>&1 | tr -d '\r' | tail -1 | tr A-Z a-z | sed 's/^1$/true/')"; }
case $1 in
batch) shift; L=batch-${*// /-}; mkdir -p $O/$L
  for v in "$@"; do for cache in 1 0; do s=m${v//./}$([ $cache = 1 ] && echo c || echo n).test; lmark $s; create $s $v $cache $L; web $s $L $cache $v; lcollect $s $L; done; done
  for v in "$@"; do d=$(diff $O/$L/php-m-m${v//./}c.test.txt $O/$L/php-m-m${v//./}n.test.txt | wc -l); chk "$L: php $v php -m same on both sites" 0 "$d"; done ;;
create-sw) s=$2; v=$3; cache=$4; L=switch; mkdir -p $O/$L; lmark $s; create $s $v $cache $L; web $s "$L-$v" $cache $v; mkdir -p $O/$L-$v; lcollect $s "$L-$v" ;;
switch) s=$2; from=$3; to=$4; cache=$5; L=switch-$from-$to; mkdir -p $O/$L; lmark $s
  ee site update $s --php=$to > $O/$L/update-$s.txt 2>&1; chk "$L: ee site update $s --php=$to rc" 0 "$?"
  chk "$L: $s DB php_version" $to "$(db "select php_version from sites where site_url='$s'")"
  chk "$L: no container of $s left on php$from" "" "$(docker ps -a --format '{{.Names}} {{.Image}}' | grep "^$(cname $s)-" | grep "php$from:" | tr '\n' ' ')"
  chk "$L: $s containers all running" "" "$(docker ps -a --format '{{.Names}} {{.State}}' | grep "^$(cname $s)-" | grep -v running | tr '\n' ' ')"
  web $s $L $cache $to; lcollect $s $L ;;
mark) shift; for s in "$@"; do lmark $s; done ;;
collect) L=$2; shift 2; mkdir -p $O/$L; for s in "$@"; do lcollect $s $L; done ;;
delete) shift; for s in "$@"; do ee site delete $s --yes > /dev/null 2>&1; echo "delete $s rc=$?"; done ;;
esac
exit 0
