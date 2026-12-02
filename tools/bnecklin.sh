#!/usr/bin/env bash
# What a Linux sender takes over a path of tools/bneck.sh: before one of ours is called
# slow there. A veth pair in the guest's place with python3's http.server behind it, in a
# network namespace of its own, the same qdiscs (see bneck.sh), curl as there:
#
#   unshare -Urn tools/bnecklin.sh FILE [N]        (FILE: build-bn/www/big.bin, say)
#   BRATE BQUEUE BDELAY BLOSS BREORDER BGAP BSEED as for bneck.sh
#   CC=cubic (or reno; bbr if the host has it)   QD=fq (a paced sender; default: none)
#
# It fetches FILE N times (1) over plain HTTP and says how long each took, what the sender
# sent again, and how many packets the path dropped so far. (A segment a packet: no TSO.)
set -euo pipefail
RATE=${BRATE:-20} QUEUE=${BQUEUE:-60} DELAY=${BDELAY:-25} LOSSP=${BLOSS:-0} SEED=${BSEED:-} REORDER=${BREORDER:-}
FILE=$1 N=${2:-1} CC=${CC:-cubic}
unshare -n sleep 3600 & NS=$!
HP=
trap 'kill $NS $HP 2>/dev/null || true' EXIT
sleep 0.3
srv() { nsenter -t $NS -n "$@"; }
ip link add name vS1 type veth peer name vS0
ip link set vS0 netns $NS
ip link add name vA type veth peer name vB
ip link add br0 type bridge
ip link set br0 type bridge stp_state 0 forward_delay 0
ip link set vS1 master br0
ip link set vA master br0
ip addr add 10.0.3.2/24 dev vB
for d in br0 vA vB vS1; do ip link set $d up; ethtool -K $d tso off gso off gro off >/dev/null 2>&1 || true; done
srv ip link set lo up
srv ip addr add 10.0.3.15/24 dev vS0
srv ip link set vS0 up
srv ethtool -K vS0 tso off gso off gro off >/dev/null 2>&1 || true
srv sysctl -qw net.ipv4.tcp_congestion_control="$CC" net.ipv4.tcp_no_metrics_save=1
[[ -n ${QD:-} ]] && srv tc qdisc add dev vS0 root $QD
L=
[[ $LOSSP != 0 ]] && L="loss $LOSSP%"
S=(); [[ -n $SEED ]] && S=(seed "$SEED")
R=(); [[ -n $REORDER && $REORDER != 0% ]] && R=(reorder "$REORDER" gap "${BGAP:-5}")
tc qdisc add dev vA root handle 1: netem delay "${DELAY}ms" limit 100000 $L "${R[@]}" "${S[@]}"
tc qdisc add dev vA parent 1:1 handle 2: tbf rate "${RATE}mbit" burst 1600 limit $((QUEUE * 1514))
tc qdisc add dev vB root netem delay "${DELAY}ms" limit 100000
( cd "$(dirname "$FILE")" && exec nsenter -t $NS -n python3 -m http.server -b 10.0.3.15 8080 >/dev/null 2>&1 ) & HP=$!
sleep 1
for _ in $(seq 1 "$N"); do
  T=$(curl -s --max-time 180 --interface 10.0.3.2 -o /dev/null -w '%{time_total} s' "http://10.0.3.15:8080/$(basename "$FILE")") || T="download failed"
  echo "linux $CC${QD:+ $QD}: $T; sender $(srv nstat -az 2>/dev/null | awk '$1 ~ /^(TcpRetransSegs|TcpExtTCPTimeouts|TcpExtTCPDSACKRecv)$/ {printf "%s=%s ", $1, $2}'); path drops=$(tc -s qdisc show dev vA | sed -n 's/.*dropped \([0-9]*\).*/\1/p' | head -1)"
done
