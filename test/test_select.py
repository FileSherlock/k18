#!/usr/bin/env python3
"""Guard the constant-time, four-way-unrolled P-256 table scan shape."""

from pathlib import Path
import re


source = Path(__file__).resolve().parents[1] / "src" / "curves.asm"
text = source.read_text()
select = text.split("\nselect:", 1)[1].split('\n%include "hot/fas.asm"', 1)[0]

# Each four-way iteration must visit four fixed-stride entries. Together with the
# four loop iterations this scans the full 16-entry row for either nibble value.
entry_block = re.compile(
    r"movdqa xmm3, xmm1\s+pcmpeqd xmm3, xmm0.*?"
    r"movdqa xmm4, \[r8\]\s+"
    r"pand xmm4, xmm3\s+por xmm5, xmm4\s+"
    r"pand xmm3, \[r8\+16\]\s+por xmm6, xmm3\s+"
    r"paddd xmm1, xmm2\s+add r8, rcx",
    re.DOTALL,
)
assert len(entry_block.findall(select)) == 4, "select must contain four fixed-address entry visits per loop"
assert re.search(r"mov dl, 4\s+\.(?:e|scan):", select), "select loop must run four times"
loop = select.split(".e:", 1)[1].split("dec dl", 1)[0]
assert "mov dl" not in loop, "select loop counter must not be reset inside the loop"
assert "jnz .e" in select or "jnz .scan" in select

