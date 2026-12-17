# shellcheck shell=bash
# Shared settings for the v4.16.1 RC upgrade lane (sourced inside the DinD container).
export LC_ALL=C
F=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
LANE_PHP=${LANE_PHP:-8.5}  # the PHP version every lane site runs
SITES=${SITES:-"r-wpc.test r-wps.test r-php.test r-wpd.test r-wplr.test r-c81.test"}
LR=${LR:-r-wplr.test}   # --cache --with-local-redis
C81=${C81:-r-c81.test}   # --cache on PHP 8.1, created after a non-cache site that is deleted before the upgrade
CACHE=${CACHE:-r-wpc.test}
SSL=${SSL:-r-wps.test}
PD=${PD:-r-wpd.test}
PROXY=services_global-nginx-proxy_1
REDIS=services_global-redis_1
EE_LOG=/opt/easyengine/logs/ee.log
ts() { date -u +%T.%N | cut -c1-12; }
db() { sqlite3 /opt/easyengine/db/ee.sqlite "$@"; }
# chk <label> <expected-regex> <actual>
chk() { local r=FAIL; [[ "$3" =~ ^($2)$ ]] && r=PASS; echo "$r | $1 | exp $2 | got $3" | tee -a "${RES:-/dev/null}"; }
info() { echo "INFO | $*" | tee -a "${RES:-/dev/null}"; }
hcode() { curl -s -m 20 -o /dev/null -w '%{http_code}' --resolve "$1:80:127.0.0.1" "http://$1${2:-/}"; }
scode() { curl -sk --http2 -m 20 -o /dev/null -w '%{http_version} %{http_code}' --resolve "$1:443:127.0.0.1" "https://$1${2:-/}"; }
# ee.log since a mark (ee-setup-logrotate may rename ee.log at the end of a migration run).
eelog_mark() { echo "$(stat -c %i $EE_LOG 2>/dev/null || echo 0) $(stat -c %s $EE_LOG 2>/dev/null || echo 0)"; }
eelog_since() { local ino=${1%% *} off=${1##* } f
  if [ "$(stat -c %i $EE_LOG 2>/dev/null)" = "$ino" ]; then tail -c +$((off+1)) $EE_LOG; return; fi
  for f in $EE_LOG.1 $EE_LOG.2; do [ "$(stat -c %i $f 2>/dev/null)" = "$ino" ] && { tail -c +$((off+1)) $f; [ $f = $EE_LOG.2 ] && cat $EE_LOG.1; cat $EE_LOG 2>/dev/null; return; }; done
  cat $EE_LOG 2>/dev/null; }
SITES_DIR=/opt/easyengine/sites
cname() { echo "${1//./}"; }
hbody() { curl -s -m 20 --resolve "$1:80:127.0.0.1" "http://$1${2:-/}"; }
# wpx <site> <wp args>: WP-CLI as www-data in the site's php service (as the Behat suites do).
wpx() { (cd "$SITES_DIR/$1" && docker-compose exec -T --user=www-data php sh -c "wp $2"); }
srch() { curl -s -m 20 -D - -o /dev/null --resolve "$CACHE:80:127.0.0.1" "http://$CACHE$1" | tr -d '\r' | awk 'tolower($1)=="x-srcache-fetch-status:"{print $2}'; }
# sctime <site>: "<X-SRCache-Fetch-Status> <time_total>" of one GET /.
sctime() { curl -s -m 70 -D - -o /dev/null -w 'T=%{time_total}\n' --resolve "$1:80:127.0.0.1" "http://$1/" | tr -d '\r' | awk 'tolower($1)=="x-srcache-fetch-status:"{s=$2} /^T=/{t=substr($1,3)} END{print (s?s:"none"), t}'; }
rcli() { docker exec $REDIS redis-cli "$@" 2>&1 | tr -d '\r'; }
# objcache <label>: phpredis loaded, WP uses the external object cache, a fresh key reaches a second process and the global redis.
objcache() { local L=$1 s=$CACHE v; v=r161-$L-$(date +%s%N)
  chk "$L: $s class_exists('Redis')" 'bool\(true\)' "$(wpx $s "eval 'var_dump(class_exists(\"Redis\"));'" 2>&1 | tr -d '\r' | tail -1)"
  chk "$L: $s wp_using_ext_object_cache()" 'bool\(true\)' "$(wpx $s "eval 'var_dump(wp_using_ext_object_cache());'" 2>&1 | tr -d '\r' | tail -1)"
  wpx $s "cache set r161probe $v r161 600" > /dev/null 2>&1
  chk "$L: $s wp cache get (second process) returns the value just set" "$v" "$(wpx $s 'cache get r161probe r161' 2>&1 | tr -d '\r' | tail -1)"
  chk "$L: global redis holds the object-cache key ${s}_obj:*r161probe" '[1-9][0-9]*' "$(docker exec $REDIS sh -c "redis-cli --scan --pattern '${s}_obj:*r161probe' | wc -l" 2>&1 | tr -d '\r' | tail -1)"; }
# pagecache <label>: drop the site's page keys, expect MISS then HIT.
pagecache() { local L=$1 first hit i
  docker exec $REDIS sh -c "redis-cli --scan --pattern '${CACHE}_page:*' | xargs -r redis-cli del" > /dev/null 2>&1
  first=$(srch /); for i in $(seq 1 20); do hit=$(srch /); [ "$hit" = HIT ] && break; sleep 1; done
  info "$L: $CACHE page cache first fetch after clearing: ${first:-<no header>}"
  chk "$L: $CACHE page cache X-SRCache-Fetch-Status HIT within 20 s" HIT "$hit"
  chk "$L: global redis holds page keys for $CACHE" '[1-9][0-9]*' "$(docker exec $REDIS sh -c "redis-cli --scan --pattern '${CACHE}_page:*' | wc -l" 2>&1 | tr -d '\r' | tail -1)"; }
# tls <label>: TLS 1.3 + HTTP/1.1 keep-alive (two requests, one connection) and HTTP/2 on the self-signed site.
tls() { local L=$1 o
  o=$(curl -sk -m 20 --tlsv1.3 --http1.1 -v --resolve "$SSL:443:127.0.0.1" "https://$SSL/" "https://$SSL/wp-login.php" -o /dev/null -o /dev/null 2>&1)
  chk "$L: $SSL negotiates TLSv1.3" 1 "$(grep -c 'SSL connection using TLSv1.3' <<< "$o")"
  chk "$L: $SSL HTTP/1.1 keep-alive reuses the connection for the 2nd request" '[1-9]' "$(grep -c 'Re-using existing\|Reusing existing' <<< "$o")"
  chk "$L: $SSL both keep-alive responses 200" 2 "$(grep -c '< HTTP/1.1 200' <<< "$o")"
  chk "$L: $SSL HTTPS over h2" "2 200" "$(scode $SSL)"
  chk "$L: $SSL TLS 1.2 still accepted" "200" "$(curl -sk -m 20 --tlsv1.2 --tls-max 1.2 -o /dev/null -w '%{http_code}' --resolve "$SSL:443:127.0.0.1" "https://$SSL/")"; }
eelog_checks() { local L=$1 S=$2
  chk "$L: ee.log has no ee.ERROR/ee.WARNING lines" 0 "$(grep -cE 'ee\.(ERROR|WARNING|CRITICAL|ALERT|EMERGENCY):' "$S")"
  grep -E 'ee\.(ERROR|WARNING|CRITICAL|ALERT|EMERGENCY):' "$S" | head -5 | cut -c1-300 | while read -r l; do info "$L: ee.log: $l"; done
  chk "$L: ee.log has no Reverting (rollback) lines" 0 "$(grep -c 'Reverting' "$S")"
  grep -iE 'error|fatal' "$S" | grep -vE 'No such object: services_global-(newrelic-daemon)_1|ee\.(ERROR|WARNING)' | head -10 | cut -c1-300 | while read -r l; do info "$L: ee.log error-like line: $l"; done; }
