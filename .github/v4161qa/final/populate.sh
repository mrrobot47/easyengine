#!/bin/bash
# Sites on the installed 4.16.0, one or more per PHP 8.1-8.6, with and without --cache. The enabled 8.6 site comes last, so every
# other site (the local-redis one and the 8.2-8.5 ones, whose images change) is migrated before the fault leg's php8.6 pull fails.
. /lane/final/common.sh; cd /tmp; fails=0
c() { ee "$@" </dev/null; local r=$?; echo "RC=$r ee $*"; [ $r -eq 0 ] || fails=$((fails+1)); }
W="--admin-user=admin --admin-email=a@example.com --admin-pass=Adm1nPass4161x"
c site create r-wplr.test --type=wp --php=8.1 --cache --with-local-redis --title=f161lr $W
c site create r-c81.test --type=wp --php=8.1 --cache --title=f161c81 $W
c site create r-w82.test --type=wp --php=8.2 --title=f161w82 $W
c site create r-w83c.test --type=wp --php=8.3 --cache --title=f161w83c $W
c site create r-w84.test --type=wp --php=8.4 --title=f161w84 $W
c site create r-w85c.test --type=wp --php=8.5 --cache --title=f161w85c $W
c site create r-dis.test --type=wp --php=8.6 --cache --title=f161dis $W
c site create r-w86.test --type=wp --php=8.6 --cache --title=f161w86 $W
c site disable r-dis.test
sleep 5
for c in $(docker ps -a --filter status=restarting --filter status=exited --format '{{.Names}}'); do
  echo "NOT-RUNNING $(docker inspect -f '{{.Name}} {{.State.Status}} exit={{.State.ExitCode}} restarts={{.RestartCount}}' $c)"; done
db "select id,site_url,php_version,site_enabled,cache_host from sites order by id"
exit $fails
