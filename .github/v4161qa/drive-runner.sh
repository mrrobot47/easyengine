#!/bin/bash
# Runner driver of the v4.16.1 upgrade lane (4.16.0 -> 4.16.1 on the published images), run as root directly on the runner.
# Legs: php8.6:v4.16.1 pull failure mid-run (rollback), global redis IP change, real upgrade, post-upgrade checks, WordPress matrix.
# Expects /lane (this dir), /out (results) and /phars/{ee-new.phar,ee-old.phar}. Usage: drive-runner.sh
set -uo pipefail
export RES=/out/results.txt PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
PH=/phars/ee-new.phar
step() { echo "=== $(date -u +%T) $*"; }
. /lane/final/common.sh
step start; df -h / | tail -1; sha512sum $PH /phars/ee-old.phar
step install 4.16.0
php -r 'echo file_get_contents("phar:///phars/ee-old.phar/img-versions.json");' > /out/img-versions-old.json
bash /lane/prepull.sh /out/img-versions-old.json plain
# A fresh install pulls every php image: skip those (the sites pull their own on create).
printf '%s\n' '#!/bin/sh' 'case "$1 $2" in "pull easyengine/php"*) echo "lane: skipped $1 $2" >&2; exit 0 ;; esac' 'exec /usr/bin/docker "$@"' > /usr/local/bin/docker && chmod 0755 /usr/local/bin/docker
install -m 0755 /phars/ee-old.phar /usr/local/bin/ee && ee cli version && ee cli info > /out/install.txt 2>&1; r=$?
rm -f /usr/local/bin/docker; tail -3 /out/install.txt
chk "install: ee cli info of 4.16.0" 0 "$r"
chk "install: ee cli version" "EE 4\.16\.0" "$(ee cli version)"
info "install: docker-compose $(docker-compose version --short 2>&1) at $(command -v docker-compose), docker $(docker version --format '{{.Server.Version}}')"
step populate; bash /lane/final/populate.sh 2>&1 | tee /out/populate.txt | grep -E '^RC=|NOT-RUNNING|\|'
chk "populate: every site created" 0 "$(grep -c '^RC=[1-9]' /out/populate.txt)"
step baseline; bash /lane/final/state.sh /out/before0 >/dev/null; bash /lane/final/func.sh before /out/func-before | grep -v ^PASS
step "leg 1: php8.6:v4.16.1 pull failure"; bash /lane/final/fault-site.sh on r-w86.test
bash /lane/final/upgrade.sh /out/failphp $PH | tail -n 5
bash /lane/final/fault-site.sh off; cat /var/tmp/r161-fault-fired.txt
bash /lane/final/state.sh /out/after-failphp >/dev/null; bash /lane/final/failcheck.sh /out/before0 /out/failphp /out/after-failphp | grep -v ^PASS
bash /lane/final/func.sh failphp /out/func-failphp | grep -v ^PASS
# Drop the v4.16.1 images the failed run pulled, so the real upgrade pulls them again.
for i in $(docker images --format "{{.Repository}}:{{.Tag}}" | grep ":v4.16.1$"); do echo "lane rmi $i $(docker image inspect -f "{{join .RepoDigests \" \"}}" $i)"; docker rmi $i >/dev/null; done | tee /out/failphp-pulled.txt
step "leg 2: redis IP change"; bash /lane/hole.sh | tee /out/hole.txt; bash /lane/measure.sh /out/m-hole >/dev/null
bash /lane/final/state.sh /out/before >/dev/null
bash /lane/final/wpm.sh mark $SITES
step "leg 3: real upgrade"; bash /lane/final/upgrade.sh /out/upgrade $PH | tail -n 5
bash /lane/final/state.sh /out/after >/dev/null; bash /lane/measure.sh /out/m-after >/dev/null
bash /lane/final/checks.sh /out/before /out/upgrade /out/after | grep -v ^PASS
bash /lane/final/func.sh after /out/func-after | grep -v ^PASS
step "error logs of the upgraded sites (from the baseline to now)"; bash /lane/final/wpm.sh collect upgraded $SITES
step post; bash /lane/final/post.sh /out/post | grep -v ^PASS
for v in 8.1 8.2 8.3 8.4 8.5 8.6; do step "WordPress matrix php $v on 4.16.1"; bash /lane/final/wpm.sh batch $v | grep -v ^PASS
  bash /lane/final/wpm.sh delete m${v//./}c.test m${v//./}n.test; done
step "PHP switch chain 8.1 -> 8.4 -> 8.6 -> 8.2 -> 8.5 -> 8.3 (cache and non-cache)"
for c in 1 0; do bash /lane/final/wpm.sh create-sw sw$c.test 8.1 $c | grep -v ^PASS; done
p=8.1; for v in 8.4 8.6 8.2 8.5 8.3; do for c in 1 0; do bash /lane/final/wpm.sh switch sw$c.test $p $v $c | grep -v ^PASS; done; p=$v; done
cat /out/wpm-results.txt >> $RES
echo "TOTAL PASS $(grep -c ^PASS $RES) FAIL $(grep -c ^FAIL $RES)"; df -h / | tail -1
step done
