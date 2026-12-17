#!/bin/bash
# Functional checks: object + page cache on global redis (8.6 and 8.1 sites) and on the local redis, HTTP, site info, logs.
# Usage: func.sh <label> <dir>
. /lane/final/common.sh; L=$1; D=$2; mkdir -p $D; cd /tmp
objcache $L; pagecache $L
CACHE=$LR REDIS=$(cname $LR)-redis-1 objcache "$L-localredis"
CACHE=$LR REDIS=$(cname $LR)-redis-1 pagecache "$L-localredis"
CACHE=$C81 pagecache "$L-php81"
for s in $SITES; do chk "$L: $s HTTP /" 200 "$(hcode $s)"; chk "$L: $s HTTP /wp-login.php" 200 "$(hcode $s /wp-login.php)"; done
for s in $SITES; do ee site info $s > $D/site-info-$s.txt 2>&1; chk "$L: ee site info $s rc" 0 "$?"; done
chk "$L: redis PING" PONG "$(rcli PING)"
docker logs $REDIS > $D/redis.log 2>&1
chk "$L: redis log has no load/format errors" 0 "$(grep -ciE 'bad file format|short read|wrong signature|can.t handle rdb|fatal error' $D/redis.log)"
docker logs $PROXY > $D/proxy.log 2>&1
chk "$L: proxy log has no worker crash (exited on signal)" 0 "$(grep -c 'exited on signal' $D/proxy.log)"
chk "$L: proxy nginx -t" 0 "$(docker exec $PROXY nginx -t > $D/proxy-nginx-t.txt 2>&1; echo $?)"
exit 0
