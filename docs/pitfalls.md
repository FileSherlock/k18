# Pitfalls, and what was tried and rejected

One or two lines each. Add to it when something costs an hour; delete what stops being true.

## Shell and tools
- `pkill -f` and `pgrep -f` match the shell that runs them, also over ssh: use
  `pkill -f "holdloo[p]"` or a pid file.
- Long commands with a here-document can be refused: write a script file.
- `perf` is not allowed here (`kernel.perf_event_paranoid`): use `make bench` or
  `DEBUG=1`'s cycle counts.
- `GROUPS=x` passes nothing (bash reserves it); hence `KEX`.
- Don't rewrite a script bash is running, or what a background run uses.
- `tcpdump` in tap.sh's namespace can't be killed from this shell (it exits on `ip link
  del`): use a packet socket in Python.
- tc: `gact drop random netrand drop 100` drops everything; use `gact pass random
  netrand drop 100`.
- Snap Firefox won't start through its launcher: `tools/ffcheck.py` runs the binary.
- `crontab` can't be written from Claude's shell: use a systemd user timer.
- Hetzner's web console garbles `|` and `[`: use ssh, with a known-hosts file per load
  generator (recycled addresses have old host keys).
- WSL exports NAME to every shell: make ignores a NAME equal to the host name.
- `'$(VAR)'` in a recipe is not quoting: a `'` in the value ends it (a CSP lost its
  `'self'`). Pass user text through the environment (`"$$VAR"`), also from `k18`.
- make can't take file names with spaces as prerequisites.

## nasm
- A non-local label ends the scope of `.local` labels. Read the first error.
- `K2`, `st4`, `XEND`, `XBEGIN`, `XTEST` are registers or instructions, not names.
- An `equ` used before it is defined costs passes until nasm gives up.
- A plain number is not rip-relative; a label plus a number is.
- nasm deletes its output when it fails: as root with `-o /dev/stdout` that is the
  device, and the next build writes the image, key included, into a file. Assemble into
  a file.
- `org` needs the load address (`DELTA`) on the first pass: what depends on where the
  code ends needs a separate assembly to find it.

## QEMU and the tests
- QEMU keeps the image open: rebuilding under a running VM changes nothing.
- make does not notice a changed `DEBUG`, `DHMAX` and the like: use another `B=` or `-o`
  per set of variables.
- slirp is slow and serial (a second's wait for one connection in 20): load tests go
  over tap.
- Every guest processor polls: `top` shows 100% whatever the load.
- A hung test leaves a `qemu-system` spinning; a killed load client leaves its sockets
  and the forwarded port in TIME-WAIT for a minute.
- netem drops a GSO packet as one loss, and Linux retries a lost first flight after 3 s
  then 6 s: at 5% loss a handshake can pass a 20 s timeout.
- For a rare failure, run the lossy test 16 times, and as many on the last commit.
- A lossy run can fail by the test's own loss. A Linux client whose SYN was lost has no
  round trip: it asks again after 3, 6, 12 and 24 s, and keeps what it doubled to until
  an exchange goes through at the first try (on the tap: a later fetch's first retry
  after 0.4 s, not 0.2). Five tries were tapc's 60 s, and at 3% each way one run of
  16,000 in 800 lost all five (`plain_loss3`, twice in 180): `taprunc.sh` gives lossy
  runs 200 s. A capture of the tap lacks what netem dropped; the client's IP ids count
  every packet its socket sent.
- netem's `limit` counts the packets it is only delaying: `rate 20mbit delay 25ms limit
  10` passes 10 packets in 25 ms whatever the rate. `bneck.sh`'s "queue of 10" was
  that, and took 34 s; a real one takes 4. The narrow place gets a qdisc of its own
  (tbf, under netem).
- Before a path is called slow, a Linux sender's time over it (`tools/bnecklin.sh`). At
  1% loss CUBIC and Reno take as long as we do.
- A test knob can break what it tests (forced sequence bits removed the SYN cookie's
  meaning): check a control far from the edge.
- A test's client has its own TCP rules: Linux takes a RST only at the exact next
  sequence number, and re-creates a connection that only got a SYN-ACK. Watch the wire.
- A new connection's answer must start at exactly its ISN + 1: one client's cookies are
  multiples of 2^14 apart.
- Test that clients are told apart with a small table: with millions of slots "every
  client is the same client" passed.
- A test's server must not say "yes, for a year" by accident: random DHCP answers
  silenced the client under test.
- A test that a byte can't be executed must execute a `ret` (anything else faults
  either way), in a site that begins where the code ends (`tools/wxtest.sh`).
- `-device loader,addr=A,data=D,data-len=N` puts bytes in memory before the BIOS runs;
  `-action shutdown=pause` keeps a stopped machine's memory readable.
- Test ports are shared with the suite: a QEMU that failed to start looked halted. "It
  ended" means by itself, no output, status 0.
- A test written beside the code knows what the code knows. Outside vectors and
  reviewers not told why a fix is right found what such tests missed.

## Code
- Compare sequence numbers by the sign of their difference (`js`/`jns` after `sub`),
  never `jl`/`jle`: those break across 2^31.
- `mulx` leaves 64 bits in rcx: `mov cl, n` after it is not a count.
- A register is not "still zero" after a call that returns in it or "clobbers" it
  (`find` put an IPv6 client's identity into the hash through esi). A helper called from
  a waiting loop must not touch its registers.
- r8 to r15 are crypto scratch, secret until set: set a register before it goes into a
  frame (a DHCP REQUEST carried r9).
- Memory we did not zero is not zero (the transmit lock; the page at 0x8000 held a piece
  of the site). Zero what is made executable first.
- BSS is per processor; shared state goes in low memory. The table space begins on a
  2 MiB boundary.
- Shared state that changes in more than one step is changed by one processor, or in
  one step: frames that change it go to one processor (`drain`).
- A count is no bound for a later walk another processor can change: every walk needs
  its own bound (`find`).
- A rare race is a race: a host can stop a processor for milliseconds anywhere. Test
  with one side held still (`RACE=n`, `tools/racetest.py`).
- A processor with no work must not do the idle work: its share of a shared table is
  another's (`tidle`, with three processors).
- A processor has an interrupt table unless given an empty one: ask QEMU (`info
  registers -a`).
- No GPT: its backup belongs in the disk's last sector, where `k18` keeps the machine's
  identity, and firmware writes one there. An MBR partition of type 0xEF instead.
- UEFI: the image's place is not free while the firmware runs (OVMF holds 8 MiB to past
  20 MiB), and its page tables are in use after exit: `src/efi.asm` copies the image
  last, paging off. `start` writes read-only pages before setting CR0.WP: WP must be
  clear on entry.
- An EFI application that returns an error to OVMF is started again, its first
  allocations still taken.
- Check the sequence number before the ack: a forged ack moved `C_ACK`.
- Compare a length before subtracting from it: an IP total length below 20 passed as
  4 GiB and crashed the machine. What a router would drop still arrives
  (`tools/rawtest.py`).
- Bound an echoed length where it is read (a long session ID wrapped at 256). A frame
  shorter than what is read of it exposes the previous frame.
- Find the key share by walking the ClientHello: extensions come in any order.
- Clients send a ChangeCipherSpec record before their second ClientHello.
- What a timer sends unprompted, other code takes as a signal: a resent SYN-ACK makes a
  distant client ack twice, which left it without a round-trip sample. Test at the
  round trip the change is about (`DELAY=300`).
- Waiting to send is no reason not to receive: drain the ring from every waiting loop.
  Under overload, frames wait in our own deep rings.
- Whatever is random in a request is new for each request (a DHCP renewal repeated its
  transaction ID forever).
- rdrand's success flag proves nothing: some processors returned all ones with success.
  `rand` compares each draw with the last.
- A segment past the edge of the client's window is dropped whole by Linux 6.17+ while
  it has data unread: round what may go down to whole records, never up.
- A window update is an ack that repeats; taken for a duplicate it was ignored and the
  client waited for our timer. The timer's frame is as old as its arming: let nothing
  new go by its window.
- A client can be further on than we expect (a request we would not take yet,
  `tcp.busy`): what an ack says of our data does not depend on where it comes from.
- A table two programs share needs a test that goes through both: pack.py flagged "one
  compressed form", `pick` read "gzip's", and brotli went to clients that take gzip.
  The unit test read site.json, which the server never sees.
- What a record says ends at its content type byte (23): a length check in front of a
  scan that stops there is 14 bytes of the same thing, and one with the wrong target
  answered two-byte records with a 405.
- An ack that reports a segment the client got twice (D-SACK) repeats, and is no sign of
  a loss: counted as one, three of them sent the next segment again and halved the
  window, and each segment sent in vain brought three more. 132 of 148 segments that
  went again over a 5 Mbit/s path had arrived.
- Two rules that send again must know of each other: the ack that moved on sent again
  the hole the SACK reports had just sent. One cursor says what has gone.
- Linux sends one ack for all that came out of order in a millisecond: count what its
  report holds, not the acks.
- While nothing new goes during a repair, all that is on its way drains, and what may be
  goes at once afterwards: into a queue of 30, 69 segments, of which 38 were lost.
- A repair ends where the flight ended when the loss was seen (`C_REC`), and sends
  nothing again beyond that: of what went later, an ack that stops short says nothing,
  and a report that shows it missing is the next loss. Without that mark, or with one
  that moved, 13 to 29 segments went again in vain in a download with 46 losses.

## Measuring
- Over tap, QEMU's packet path is the limit; on the server, the host's network path
  (bench/README.md). Neither can be seen from the guest.
- The load generator's `nstat` names the trouble: SynRetrans (a SYN or its answer lost),
  TCPTimeouts (data), TcpInErrs (a SYN-ACK of ours resent).
- A step at 1 s in the latencies is a SYN, at 200 ms a segment; a smooth tail is a
  queue.
- Over a lossy path one image's 6 MiB took 14 to 25 s: nine or more fetches each before
  changing a rule.
- A grade is what the grader says today: compare with a site that has it.
- tlsfuzzer's scripts fail early on our shortcuts (`tools/tlsfuzz.py`); they show the
  server stays up.
- A connection that fails at once is another program on the port: base ports below
  32768.
- `rdrand` costs from 41 to 3,530 cycles by processor (bench/README.md); `perf` charges
  it to the instructions after it.
- A routine timed in its own loop is not the routine in a handshake (P-256's addition:
  715 or 799 cycles by what ran before). Time two versions in turn, several times, on
  one core.
- Where a jump lies can cost 6% on Skylake and nothing on Zen 2 (`HOT`); a stale mask
  can look fine while the routine happens to sit well. Alignment gains in `make bench`
  on AMD vanished under load: check under load.
- Bytes saved in front of `vm` (which may begin 24 or 25 behind a boundary) go into its
  padding until there are 32 of them: six saved made one build no smaller and two
  builds 32 smaller. Measure DHCP, `IP` and `IP6`.

## Operating
- A tool meant for cron must do nothing on most days, and say so.
- A key stays where it is made: only a request travels to the server.
- After a deploy, check the headers of every kind of answer (200, 404, 301, 405).
- Which certificates a chain can do without depends on other people's trust stores.
- Content-Type for extensions `pack.py` doesn't know comes from Python's own table, not
  /etc/mime.types, so a site packs the same everywhere.
- A rescue system's ssh host keys prove nothing, nor does a key file (`openssl pkey
  -pubout` prints its pasted public key unchecked): ask for a signature (`proves`).
- Taking a machine down is the last step that can be refused: check before what can be
  known before; on a no after, restart the machine.
- `dd of=FILE` truncates a file but not a disk: use `conv=notrunc` so a file tests like a
  disk.

## Tried and rejected
- Compressed EC point in the leaf (Firefox refuses); subjectAltName not critical with an
  empty subject (Chrome); empty issuer (curl, Firefox); CA and leaf with one serial (NSS).
- virtio multiqueue: the server's card has one queue pair.
- `pdep` to mask without touching the carry: slow on Zen 2.
- Ephemeral secrets from a boot key, or a key share reused for a while: less forward
  secrecy.
- The private key mixed into every nonce through SHA-256: `stock` runs inside a
  handshake whose hash state it would need.
- Acks taken only on data and FIN segments: a forged ack still moved `C_ACK`.
- The SYN-ACK timer on every frame: under load it fired for answers waiting in our
  ring. It runs when idle.
- Dropping SYNs first when a ring fills: the wait moves into the clients' SYN timers.
- A fixed 10 segments in flight: 14 KB per round trip.
- The data timer in the SYNs' table: a SYN flood pushes real timers out.
- Delaying the ack of a request with a long response: clients give up.
- A window doubling past 64 KB without SACK: dozens lost at once on narrow paths, one
  recovered per round trip. (With every report read it doubles until the first loss.)
- Three bits for the client's window shift: Linux sends 10.
- `vm` dispatching through a table of addresses: the indirect call predicts worse, and
  signatures were slower.
- A squaring with two carry chains throughout, as OpenSSL: same cycles, 75 bytes more.
- Squarings only in the X25519 programs: P-256's addition is the same when timed in
  turn.
