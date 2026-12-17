# shellcheck shell=bash
# Final v4.16.1 lane on the published images: sites and helpers (sourced inside the DinD container).
export SITES="r-wplr.test r-c81.test r-w82.test r-w83c.test r-w84.test r-w85c.test r-w86.test" CACHE=r-w86.test LR=r-wplr.test C81=r-c81.test
DIS=r-dis.test; W86=r-w86.test; FIRED=/var/tmp/r161-fault-fired.txt
. /lane/lib.sh
# fastgap <probe file>: failed rounds and the longest wall gap from the last OK to the next OK around a failure.
fastgap() { awk '{ok=($2 ~ /^[23]/)} ok{if(fails){g=$1-last; if(g>max)max=g; runs++} last=$1; fails=0; next} {fails++; n++}
  END{printf "%d failed probes in %d runs, longest gap %.3f s, probes %d\n", n, runs, max, NR}' "$1"; }
