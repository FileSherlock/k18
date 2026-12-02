#!/usr/bin/env python3
"""sacktest.py: what a client's reports (SACK) make us send again, and what they don't.

    B=build-site-notso unshare -Urn ./tap.sh python3 tools/sacktest.py     (the suite's `sack`; seconds)

A client made of frames of our own, from an address nobody has (so this machine's TCP has
no part in it), with Python's TLS on top: it asks for the large file and then says what a
client with losses would say, an ack at a time, while we count what comes a second time.
An image without TSO, so that a frame is a segment.
- A report that begins before its ack (the client got a segment twice, D-SACK) is no sign
  of a loss: three of them send nothing again. (They used to: the segment at the ack, and
  half as many on their way, and every such segment brought three more reports.)
- After such a report, late is taken for lost less readily: three acks that repeat with
  one segment each reported beyond them send nothing; six segments' worth do.
- What is lost in several places goes again as the acks that repeat report it: not one
  place a round trip.
- An ack that moves on in the middle of all that does not send again what has gone
  again already, and does send what it asks for if nothing is reported beyond it.
- While a loss is mended, new segments go as the reports say that others have arrived,
  once more is reported than the loss took off what may be on its way; so when it is
  mended that many are on their way, and they do not all go at once then.
Each step comes within 0.2 s of an ack that moved on: the timer for what we sent waits a
quarter of a second at least, and what it sends again is not what is looked at here.
"""
import os
import socket
import ssl
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
os.environ.setdefault("B", "build-site-notso")
from acktest import M, OURS, TAP, check, failed, frame, parse  # noqa: E402
from hellofuzz import alive  # noqa: E402
from tlsclient import NAME, context  # noqa: E402

SEG = 1440                      # what we cut our segments to for a client that takes 1460
PATH = os.environ.get("FILE", "/big.bin")


class Client:
    ports = iter(range(53000, 54000))

    def __init__(self, s, mac):
        self.s, self.sport = s, next(Client.ports)
        self.eth = b"\xff" * 6 + mac + b"\x08\x00"
        self.src = socket.inet_aton("10.64.0.2")
        self.seq = 7000 * self.sport
        self.count = {}             # segment of the response -> how often it came
        self.top = 0                # so many segments of the response have been seen
        self.base = None
        for _ in range(3):
            self.raw(0x02, 0, opts=b"\x02\x04\x05\xb4\x04\x02\x01\x03\x03\x07\x01\x01")   # 1460, SACK, window << 7
            syn = [p for p in self.frames(1.0, quiet=0.2) if p[0] & 0x12 == 0x12]
            if syn:
                break
        self.seq += 1
        self.rcv = (syn[0][1] + 1) & M
        self.raw(0x10, self.rcv)
        self.inc, self.out = ssl.MemoryBIO(), ssl.MemoryBIO()
        self.tls = context().wrap_bio(self.inc, self.out, server_hostname=NAME)
        while True:                 # the handshake, in order, nothing lost: a tap loses nothing
            try:
                self.tls.do_handshake()
                break
            except ssl.SSLWantReadError:
                self.flush()
                self.take(0.3)
        self.tls.write(b"GET " + PATH.encode() + b" HTTP/1.1\r\nHost: " + NAME.encode() + b"\r\n\r\n")
        self.base = self.rcv        # the response begins here
        self.flush()

    def raw(self, flags, ack, body=b"", opts=b""):
        self.s.send(frame(self.eth, self.src, self.sport, 443, flags, self.seq, ack, body, opts))

    def flush(self):
        data = self.out.read()
        for at in range(0, len(data), 1400):
            self.raw(0x18, self.rcv, data[at:at + 1400])
            self.seq += len(data[at:at + 1400])

    def frames(self, wait, quiet=None):
        """what the guest sends this connection within `wait` seconds (or until it has been quiet for `quiet`)"""
        end = time.time() + wait
        while True:
            left = end - time.time()
            if quiet is not None:
                left = min(left, quiet)
            if left <= 0:
                return
            self.s.settimeout(left)
            try:
                p = parse(self.s.recv(65536))
            except TimeoutError:
                if quiet is not None:
                    return
                continue
            if p and p[0] == OURS and p[1] == self.src and p[2] == 443 and p[3] == self.sport:
                yield p[4:8]

    def take(self, wait):
        """the handshake's segments, in order, each acknowledged"""
        for _, seq, _, data in self.frames(wait, quiet=0.05):
            if data and seq == self.rcv:
                self.inc.write(data)
                self.rcv = (self.rcv + len(data)) & M
                self.raw(0x10, self.rcv)

    def see(self, wait=0.03, quiet=None):
        """the response's segments that come within `wait`: their numbers, those that came before marked"""
        came = []
        for _, seq, _, data in self.frames(wait, quiet):
            if not data:
                continue
            n, odd = divmod((seq - self.base) & M, SEG)
            if odd:
                came.append(("part", n))
                continue
            self.count[n] = self.count.get(n, 0) + 1
            came.append(("again", n) if n < self.top else n)
            self.top = max(self.top, n + 1)
        return came

    def ack(self, n, *blocks):
        """an ack for the response up to segment n, reporting these (first, behind) runs of segments beyond it"""
        opts = b""
        if blocks:
            opts = b"\x01\x01\x05" + bytes([2 + 8 * len(blocks)])
            for a, b in blocks:
                opts += struct.pack(">II", (self.base + a * SEG) & M, (self.base + b * SEG) & M)
        self.raw(0x10, (self.base + n * SEG) & M, opts=opts)

    def close(self):
        self.raw(0x14, self.rcv)    # (a RST where our acks have said: that was the connection)


def again(came):
    return sorted(n for what, n in (c for c in came if isinstance(c, tuple)) if what == "again")


def opened(s, mac, want):
    """a connection with the response's first segments here and acknowledged up to `want`, and what followed"""
    c = Client(s, mac)
    first = c.see(0.3, quiet=0.03)
    c.ack(want)
    more = c.see()
    return c, first, more


def twice(s, mac):
    c, first, more = opened(s, mac, 10)
    check("the response begins with ten segments, and their ack lets twenty more go",
          first == list(range(10)) and more == list(range(10, 30)), f"{first} then {more}")
    for _ in range(3):
        c.ack(10, (9, 10))
    came = c.see(0.05)
    check("three acks that repeat and report a segment the client got twice send nothing again", came == [], str(came))
    c.ack(11)                                           # (it moves on: the timer waits anew)
    new = c.see()
    c.ack(11, (16, 17))
    c.ack(11, (21, 22), (16, 17))
    c.ack(11, (26, 27), (21, 22), (16, 17))
    came = c.see(0.05)
    check("after that, three acks that repeat with a segment each reported beyond them send nothing again",
          again(came) == [], str(came))
    c.ack(11, (12, 18))
    came = c.see()
    check("  and six segments reported beyond a hole send it again, once", again(came) == [11] and c.count[11] == 2, str(came))
    c.ack(c.top)
    came = c.see()
    check("  and when the client has it all, the response goes on", bool(came) and again(came) == [], f"{new} {came}")
    c.close()


def places(s, mac):
    c, _, _ = opened(s, mac, 10)                        # 10 to 29 are on their way
    c.ack(10, (11, 12))
    c.ack(10, (13, 14), (11, 12))
    came = c.see()
    check("two acks that repeat send nothing again", again(came) == [], str(came))
    c.ack(10, (15, 16), (13, 14), (11, 12))
    came = c.see()
    check("the third does, with three segments reported beyond the hole: the segment it asks for", again(came) == [10], str(came))
    c.ack(10, (15, 20), (13, 14), (11, 12))
    came = c.see()
    check("the next ack that repeats sends again the two other holes its report shows, though no ack has moved on",
          again(came) == [12, 14], str(came))
    c.ack(12, (15, 20), (13, 14))                       # (the first of them arrived)
    c.ack(14, (15, 20))
    came = c.see()
    check("acks that move on to holes that have gone again send nothing again", again(came) == [], str(came))
    c.ack(20)                                           # (20 to 29 not come, and nothing reported beyond)
    came = c.see()
    check("an ack that moves on to a hole with nothing reported beyond it sends that segment again at once",
          again(came) == [20], str(came))
    check("  and each of these segments has gone twice, no more", [c.count[n] for n in (10, 12, 14, 20)] == [2, 2, 2, 2],
          str({n: k for n, k in c.count.items() if k > 1}))
    c.ack(c.top)
    came = c.see()
    check("  and when the client has it all, the response goes on", bool(came) and again(came) == [], str(came))
    c.close()


def together(s, mac):
    c, _, _ = opened(s, mac, 10)
    c.ack(10, (12, 13))
    c.ack(10, (12, 14))
    c.ack(10, (12, 15))
    came = c.see()
    check("two segments lost side by side, three reported beyond them: both go again", again(came) == [10, 11], str(came))
    c.ack(11, (21, 30), (12, 20))                       # (the first arrived; and 20 is missing)
    came = c.see()
    check("the ack for the first of them does not send the second again, and does send the hole its report shows",
          again(came) == [20], str(came))
    c.ack(20, (21, 30))
    came = c.see()
    check("  nor does the ack that moves on to that hole", again(came) == [], str(came))
    c.ack(c.top)
    came = c.see()
    check("  and when the client has it all, the response goes on", bool(came) and again(came) == [], str(came))
    c.close()


def mending(s, mac):
    c, _, _ = opened(s, mac, 10)                        # 10 to 29 are on their way: twenty
    for n in (12, 13, 14):
        c.ack(10, (11, n))
    came = c.see()
    check("a hole with three segments reported beyond it goes again, and nothing else", came == [("again", 10)], str(came))
    for n in range(15, 22):                             # (ten may be on their way now, and ten of the twenty are reported)
        c.ack(10, (11, n))
    came = c.see()
    check("while it is mended, nothing new goes before more is reported than may no longer be on its way",
          came == [], str(came))
    for n in range(22, 31):
        c.ack(10, (11, n))
    came = c.see()
    check("  and after that a new segment for each one more that is reported", came == list(range(30, 39)), str(came))
    c.ack(30)                                           # (the hole is filled; the nine new ones have not arrived)
    came = c.see()
    check("when it is mended, as many are on their way as may be: one or two more go, not ten at once",
          again(came) == [] and 1 <= len(came) <= 2, str(came))
    c.ack(31)                                           # (and the next loss on this connection: 31)
    c.see()
    for n in (33, 34, 35):
        c.ack(31, (32, n))
    came = c.see()
    check("a second loss on the connection is mended like the first", again(came) == [31], str(came))
    c.close()


def main():
    s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0003))
    s.bind((TAP, 0))
    mac = s.getsockname()[4]
    twice(s, mac)
    places(s, mac)
    together(s, mac)
    mending(s, mac)
    check("the machine is there", alive())
    print("all ok" if not failed else f"FAILED: {len(failed)}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
