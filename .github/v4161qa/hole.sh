#!/bin/bash
# Puts a free address below global redis: stop redis, let a placeholder take its IP, start redis on the next one,
# reload the cache sites' nginx onto it, then remove the placeholder (as after a reboot where a site container started first).
. /lane/lib.sh; NET=ee-global-backend-network
ipof() { docker inspect -f "{{(index .NetworkSettings.Networks \"$NET\").IPAddress}}" $1 2>/dev/null; }
echo "redis before: $(ipof $REDIS)"
img=$(docker inspect -f '{{.Config.Image}}' $REDIS)
docker stop $REDIS > /dev/null
docker run -d --name redis-ip-hole --network $NET --entrypoint sleep $img infinity > /dev/null
echo "placeholder: $(ipof redis-ip-hole)"
docker start $REDIS > /dev/null
for i in $(seq 1 30); do [ "$(rcli ping)" = PONG ] && break; sleep 1; done
echo "redis now: $(ipof $REDIS) ping=$(rcli ping)"
for s in $(db "select site_url from sites where cache_host='global-redis'"); do docker exec $(cname $s)-nginx-1 sh -c 'nginx -t 2>/dev/null && nginx -s reload' && echo "reloaded $s"; done
docker rm -f redis-ip-hole > /dev/null && echo "placeholder removed"
