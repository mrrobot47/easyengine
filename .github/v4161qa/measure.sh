#!/bin/bash
# Usage: measure.sh <dir>: global redis IP, srcache status + time of 3 GETs per cache site, redis lines of each site's nginx error.log.
. /lane/lib.sh; D=$1; mkdir -p $D; NET=ee-global-backend-network
docker inspect -f "{{(index .NetworkSettings.Networks \"$NET\").IPAddress}}" $REDIS > $D/redis-ip.txt
docker inspect -f '{{.Config.Image}}' $REDIS >> $D/redis-ip.txt
for s in $(db "select site_url from sites order by site_url"); do for i in 1 2 3; do echo "$s $(sctime $s)"; done; done > $D/cache.txt
for s in $(db "select site_url from sites order by site_url"); do echo "== $s $(grep -c 'redis' $SITES_DIR/$s/logs/nginx/error.log 2>/dev/null)"; grep redis $SITES_DIR/$s/logs/nginx/error.log 2>/dev/null | tail -2 | cut -c1-260; done > $D/errlog.txt
for s in $(db "select site_url from sites order by site_url"); do echo "$s $(docker inspect -f '{{.Id}}' $(cname $s)-nginx-1 | cut -c1-12) $(docker inspect -f '{{.State.StartedAt}}' $(cname $s)-nginx-1)"; done > $D/nginx-ids.txt
echo "redis: $(cat $D/redis-ip.txt | tr '\n' ' ')"; cat $D/cache.txt
