#!/bin/bash
# Comparable EE state into dir $1.
. /lane/final/common.sh; D=$1; mkdir -p $D
db "select key,value from options where key not in ('global-db','self-signed-secret') order by key" > $D/options.txt
db "select id,migration,type from migrations order by id" > $D/migrations.txt
db "select site_url,site_type,php_version,site_enabled,site_ssl,cache_nginx_fullpage,cache_host from sites order by site_url" > $D/sites.txt 2>&1
for c in $(docker ps -aq); do docker inspect -f '{{.Name}}	{{.Id}}	{{.State.Status}}	{{.State.StartedAt}}	{{.RestartCount}}	{{.Config.Image}}	{{.Image}}' $c; done | sed 's#^/##' | sort > $D/containers.txt
docker images --format '{{.Repository}}:{{.Tag}}	{{.ID}}' | sort > $D/images.txt
for i in $(docker images --format '{{.Repository}}:{{.Tag}}' | grep ':v4.16.1$'); do echo "$i $(docker image inspect -f '{{join .RepoDigests " "}}' $i)"; done | sort > $D/digests.txt
(cd /opt/easyengine && md5sum services/docker-compose.yml sites/*/docker-compose*.yml 2>/dev/null) > $D/compose.md5
grep -h 'image:' $SITES_DIR/$DIS/docker-compose.yml | sed 's/^ *//' | sort > $D/dis-images.txt
ee site list > $D/site-list.txt 2>&1
ee cli version > $D/cli-version.txt 2>&1
docker exec $PROXY nginx -v > $D/nginx-v.txt 2>&1
docker exec $PROXY cat /version.conf > $D/version-conf.txt 2>&1
docker exec $REDIS redis-server --version > $D/redis-v.txt 2>&1
rcli INFO server | grep -E '^redis_version' > $D/redis-info.txt
docker exec $(cname $LR)-redis-1 redis-server --version > $D/lr-redis-v.txt 2>&1
for s in $SITES; do echo "$s http=$(hcode $s) login=$(hcode $s /wp-login.php)"; done > $D/http.txt
curl -s -m 20 -D - -o /dev/null --resolve "$CACHE:80:127.0.0.1" "http://$CACHE/" > $D/headers.txt 2>&1
for s in $SITES; do ee site info $s > $D/site-info-$s.txt 2>&1; echo "$s rc=$?"; done > $D/site-info-rc.txt
for s in $SITES; do echo "$s $(docker exec $(cname $s)-php-1 php -r 'echo PHP_VERSION;' 2>&1)"; done > $D/php-versions.txt
for s in $SITES; do docker exec $(cname $s)-php-1 php -m 2>&1 | sed "s/^/$s /"; done > $D/php-modules.txt
docker inspect -f '{{range $k, $v := .NetworkSettings.Networks}}{{$k}}={{$v.IPAddress}} {{end}}' $REDIS > $D/redis-ip.txt
for i in 1 2 3; do sctime $C81; done > $D/c81-cache.txt
cat $D/http.txt
exit 0
