#!/usr/bin/env bash
# A response on its way through a path that is narrower than the window (tools/bneck.sh):
# 6 MiB through 20 Mbit/s with a queue of 60 packets and a round trip of 50 ms, and through
# 5 Mbit/s with a queue of 30 and a round trip of 100 ms, twice each. They must arrive as
# they are, and in no more than 4 s and 13 s: the paths themselves take 2.6 s and 10.1 s,
# a Linux sender 2.9 s and 11.0 s (tools/bnecklin.sh), this one 3.0 s and 11.3 s. A window
# that doubles until the first loss loses more than a hundred segments at once on the
# first and seventy on the second. A sender that mends them a round trip at a time, takes
# a report of a segment got twice for a loss, or lets all that may be on its way go at
# once when they are mended takes 3.7 s and 14 to 20 s.
cd "$(dirname "$0")/.." || exit 1
export B=${B:-build-bn}
mkdir -p "$B"
python3 tools/mksite.py "$B/www" 6 >/dev/null || exit 1
make -s B="$B" SITE="$B/www" NOTSO=1 >/dev/null || { echo "BUILD FAILED"; exit 1; }
bad=0
shape() {  # rate, queue, delay, seconds allowed
  local out
  out=$(BRATE=$1 BQUEUE=$2 BDELAY=$3 timeout 200 unshare -Urn ./tap.sh tools/bneck.sh /big.bin 2 2>&1 | grep '^/big.bin')
  while read -r line; do
    t=$(sed -n 's/^\/big.bin: \([0-9.]*\) s.*/\1/p' <<<"$line")
    if [[ -n $t && $line != *"NOT THE FILE"* ]] && python3 -c "import sys; sys.exit(0 if float('$t') <= $4 else 1)"; then
      echo "ok   $1 Mbit/s, a queue of $2, $((2 * $3)) ms: $t s (no more than $4)"
    else
      echo "FAIL $1 Mbit/s, a queue of $2, $((2 * $3)) ms: ${line:-nothing came}"; bad=1
    fi
  done <<<"$out"
}
shape 20 60 25 4
shape 5 30 50 13
exit $bad
