#!/bin/bash
# After the upgrade: enable the disabled site, clean/restart, and a fresh create + delete on 8.4 and 8.6. Usage: post.sh <dir>
. /lane/final/common.sh; D=$1; mkdir -p $D; cd /tmp; L=post
W="--admin-user=admin --admin-email=a@example.com --admin-pass=Adm1nPass4161x"
ee site enable $DIS > $D/enable.txt 2>&1; chk "$L: ee site enable $DIS rc" 0 "$?"
sleep 3
chk "$L: $DIS php on php8.6:v4.16.1" "easyengine/php8.6:v4.16.1" "$(docker inspect -f '{{.Config.Image}}' $(cname $DIS)-php-1 2>&1)"
chk "$L: $DIS php runs 8.6.1" 8.6.1 "$(docker exec $(cname $DIS)-php-1 php -r 'echo PHP_VERSION;' 2>&1)"
chk "$L: $DIS HTTP /" 200 "$(hcode $DIS)"
CACHE=$DIS pagecache "$L-$DIS"
srch / > /dev/null; srch / > /dev/null
chk "$L: $CACHE page cache HIT before purge" HIT "$(srch /)"
ee site clean $CACHE > $D/clean.txt 2>&1; chk "$L: ee site clean $CACHE rc" 0 "$?"
chk "$L: $CACHE page keys after purge" 0 "$(docker exec $REDIS sh -c "redis-cli --scan --pattern '${CACHE}_page:*' | wc -l" 2>&1 | tr -d '\r' | tail -1)"
chk "$L: $CACHE first fetch after purge is a MISS" MISS "$(srch /)"
for s in $CACHE $LR; do ee site restart $s > $D/restart-$s.txt 2>&1; chk "$L: ee site restart $s rc" 0 "$?"; done
sleep 3
for s in $CACHE $LR; do chk "$L: $s HTTP after restart" 200 "$(hcode $s)"; done
pagecache post-restart
for v in 8.4 8.6; do s=r-new${v//./}.test
  ee site create $s --type=wp --php=$v --cache --title=f161new $W > $D/create-$s.txt 2>&1; chk "$L: ee site create $s --php=$v --cache rc" 0 "$?"
  chk "$L: $s HTTP" 200 "$(hcode $s)"
  chk "$L: $s php image" "easyengine/php$v:v4.16.1" "$(docker inspect -f '{{.Config.Image}}' $(cname $s)-php-1 2>&1)"
  CACHE=$s pagecache "$L-$s"
  dg=$(awk -v i=easyengine/php$v:v4.16.1 '$1==i{print $2}' /out/expected-digests.txt); chk "$L: php$v:v4.16.1 RepoDigest = published" "easyengine/php$v@$dg" "$(docker image inspect -f '{{join .RepoDigests " "}}' easyengine/php$v:v4.16.1)"
  ee site info $s > $D/site-info-$s.txt 2>&1; chk "$L: ee site info $s rc" 0 "$?"
  ee site delete $s --yes > $D/delete-$s.txt 2>&1; chk "$L: ee site delete $s rc" 0 "$?"; done
chk "$L: global proxy still on the new tag" "easyengine/nginx-proxy:v4.16.1" "$(docker inspect -f '{{.Config.Image}}' $PROXY)"
chk "$L: global redis still on the new tag" "easyengine/redis:v4.16.1" "$(docker inspect -f '{{.Config.Image}}' $REDIS)"
exit 0
