; curves.asm: X25519 and ECDSA on P-256. A part of os.asm, which includes it.
; ----------------------------------------------------------------------------
; Elliptic curves: 256-bit arithmetic mod m in four limbs of 64 bits, weakly reduced, in a
; 16-register machine. tools/ec.py has the programs, the bounds that make this safe, and a
; model of all of it. rbp points at the field in use (F_...; all three are built at boot).
; None of this branches on, or indexes with, anything secret.
R_E0    equ REGS + 0*32         ; a table entry lands here; the client's u; the hash to sign
R_E1    equ REGS + 1*32         ; our public key after xdh's XPOST
R_X     equ REGS + 3*32         ; the point at hand; the shared secret; r after `sign`
R_Y     equ REGS + 4*32         ; s after `sign`
R_Z     equ REGS + 5*32
R_T0    equ REGS + 7*32
R_T1    equ REGS + 8*32
R_ONE   equ REGS + 12*32
R_A24   equ REGS + 13*32
R_D     equ REGS + 14*32
R_C     equ REGS + 15*32
%define fadd19 fas.a19        ; add and subtract mod 2^255 - 19, without `fas` asking which
%define fsub19 fas.s19

        HOT 0x03000000
; vm: run the program at rsi in the field at rbp. Returns rsi = after the program; clobbers
; all else but rbp. In the image a program is 2 bytes per operation (a << 4 | b, op << 4 |
; dst; a zero byte ends it: tools/ec.py); what runs is what boot made of that (`ecinit`,
; from XP on, X_name for each): the three registers' addresses and the operation less 1,
; a dword each, and a zero dword to end it.
vm:     mov edi, [rsi]
        test edi, edi
        jz .end
        mov ebx, [rsi+8]
        mov ecx, [rsi+12]       ; 0 add, 1 subtract, 2 multiply, 3 multiply (a has one
        push rsi                ; limb), 4 square
        mov esi, [rsi+4]
        cmp ecx, 2
        je .mul
        ja .more
        call fas
        jmp .next
.mul:   call fmul
.next:  pop rsi
        add rsi, 16
        jmp vm
.more:  cmp ecx, 4
        je .sqr
        call fmul1
        jmp .next
.sqr:   call fsqr
        jmp .next
.end:   add rsi, 4
        ret


; xdh: our X25519 key share for the secret E (clamped as in RFC 7748: a multiple of 8, so
; every point of small order makes R_X = 0) to rdi (which moves on 32 bytes), and R_X = the
; secret we share with the client whose key share is at rsi.
; Our share is E times the base point: 64 additions from the table TABE. The secret is E
; times the client's point: the ladder. Both end in a division, which they share.
; (Keeps the eight old registers, as do `sign` and the hashes: r8-r15 are scratch.)
xdh:    pushad
        mov ebp, F25519
        push rdi
        push rsi
        mov esi, X_INITED
        call vm
        mov esi, TABE
        push 96
        pop rcx
        mov edx, X_MADDED
        mov ebx, E
        and byte [rbx], 0xF8
        and byte [rbx+31], 0x7F
        or byte [rbx+31], 0x40
        call comb
        mov esi, X_KEYED
        call vm
        pop rsi
        mov edi, R_E0
        push 4
        pop rcx
        rep movsq               ; the client's u,
        and byte [rdi-1], 0x7F  ; which has 255 bits (RFC 7748)
        mov esi, X_INIT25519
        call vm
        xor edx, edx            ; The ladder, from the top bit down. The two points change
        mov ecx, 254            ; RFC 7748: the clamped scalar's top bit is bit 254.
.l:     JUMPH 5                 ; (every jump of this loop is kept off the 32-byte boundaries
        test cl, 63             ; where it stands, by JUMPH: the routine may begin anywhere)
        jnz .step
        JUMPH 5
        call bdrain             ; (four times on the way: see `drain`)
.step:  xor eax, eax
        bt [E], ecx
        adc eax, eax
        push rax
        push rcx
        xor edx, eax
        JUMPH 5
        call cswap
%include "step.inc"             ; (the step: tools/ec.py's STEP25519, as calls)
        pop rcx
        pop rdx
        JUMPH 8
        dec ecx
        jns .l
        call cswap
        mov esi, X_XPRE
        call vm
        push rsi                ; (XPOST follows XPRE)
        mov esi, R_T0
        call inv
        pop rsi
        call vm
        pop rdi
        mov esi, R_E1
        call freeze
        mov [rsp], rdi
        mov edi, R_X
        mov esi, edi
        call freeze
        popad
        ret

        HOT 0xFFFFFFF8
; cswap: swap (X, Y) with (Z, T) if edx = 1, not if edx = 0 (clobbers rcx, rdx, rdi,
; xmm0-xmm3)
cswap:  neg edx
        movd xmm0, edx
        pshufd xmm0, xmm0, 0    ; all ones, or nothing
        mov edi, R_X
        push 4
        pop rcx
.s:     movdqa xmm1, [rdi]
        movdqa xmm2, [rdi+64]
        movdqa xmm3, xmm1
        pxor xmm3, xmm2         ; what the two differ in, if they are to be swapped
        pand xmm3, xmm0
        pxor xmm1, xmm3
        pxor xmm2, xmm3
        movdqa [rdi], xmm1
        movdqa [rdi+64], xmm2
        add edi, 16              ; R_X is below 4 GiB
        dec ecx
        jnz .s
        ret

; A per-processor AES-128 CTR_DRBG state, in space not used by the network tables.
DRBGK   equ NV + 224           ; Key, then V; AES-128 CTR_DRBG, no derivation function
DRBGV   equ DRBGK + 16
DRBGN   equ DRBGK + 32         ; Generate requests since the last reseed
DRBGR   equ DRBGK + 36         ; 0 until initialized
DRBGT   equ DRBGK + 48         ; Update's 32-byte temporary value
DRBGS   equ DRBGK + 80         ; 256 bits from the hardware during init/reseed

        HOT 0xE0F80E0F
; comb: to the point in X.. are added, for i = 0 .. 63, entry number (nibble i of the 32 bytes
; at rbx) of the 16 entries (ecx bytes each) of window i of the table at rsi, each by the
; program at rdx. Clobbers all but rbp.
comb:   xor eax, eax
.w:     push rax
        push rdx
        push rbx
        mov edx, eax
        shr edx, 1
        movzx edx, byte [rbx+rdx]
        test al, 1              ; (which nibble of the byte: no secret)
        jz .lo
        shr edx, 4
.lo:    and edx, 15
        call select             ; (leaves rsi at the next window)
        push rsi
        push rcx
        mov rsi, [rsp+24]
        call vm
        pop rcx
        pop rsi
        pop rbx
        pop rdx
        pop rax
        inc eax
        cmp al, 64
        jb .w
        ret

        HOT 0xE1FEE7FF
; select: entry number edx of the 16 entries (ecx bytes each, a multiple of 32) at rsi to the
; registers from E0 on. All 16 are read, and what is kept is picked with masks: which one it
; was shows neither in time nor in what the cache holds. 32 bytes of an entry at a time,
; gathered in two registers over the 16 (through memory, each of them waits for the store
; before: 355 cycles where this takes 110). rsi moves on past the 16; clobbers rax, rdx,
; rdi, r8, xmm0-xmm6.
select: mov edi, REGS
        movd xmm0, edx
        pshufd xmm0, xmm0, 0    ; the number wanted
        pcmpeqd xmm2, xmm2
        psrld xmm2, 31          ; 1
        xor eax, eax            ; where in an entry
.u:     pxor xmm1, xmm1         ; the number of the entry at hand
        pxor xmm5, xmm5
        pxor xmm6, xmm6
        lea r8, [rsi+rax]
        mov dl, 4
.e:     movdqa xmm3, xmm1
        pcmpeqd xmm3, xmm0      ; all ones for the one wanted
        movdqa xmm4, [r8]
        pand xmm4, xmm3
        por xmm5, xmm4
        pand xmm3, [r8+16]
        por xmm6, xmm3
        paddd xmm1, xmm2
        add r8, rcx
        movdqa xmm3, xmm1
        pcmpeqd xmm3, xmm0
        movdqa xmm4, [r8]
        pand xmm4, xmm3
        por xmm5, xmm4
        pand xmm3, [r8+16]
        por xmm6, xmm3
        paddd xmm1, xmm2
        add r8, rcx
        movdqa xmm3, xmm1
        pcmpeqd xmm3, xmm0
        movdqa xmm4, [r8]
        pand xmm4, xmm3
        por xmm5, xmm4
        pand xmm3, [r8+16]
        por xmm6, xmm3
        paddd xmm1, xmm2
        add r8, rcx
        movdqa xmm3, xmm1
        pcmpeqd xmm3, xmm0
        movdqa xmm4, [r8]
        pand xmm4, xmm3
        por xmm5, xmm4
        pand xmm3, [r8+16]
        por xmm6, xmm3
        paddd xmm1, xmm2
        add r8, rcx
        dec dl
        jnz .e
        movdqa [rdi+rax], xmm5
        movdqa [rdi+rax+16], xmm6
        add eax, 32
        cmp eax, ecx
        jb .u
        mov eax, ecx
        shl eax, 4
        add rsi, rax
        ret

%include "hot/fas.asm"
        HOT 0x0001F7CF
; fas: the four limbs at rdi = those at rsi + those at rbx if ecx = 0, minus them if ecx = 1,
; in the field at rbp: weakly reduced, as its operands are. (Clobbers rax, rcx, rdx, rsi,
; r8-r15.) If the sum left [0, 2^256) (a carry adding, a borrow subtracting), M is taken
; off, which is adding 2^256 - M, or put back; and once more if that was not enough,
; which shows in the carry of that correction (ec.py: it can take two). Both corrected
; values are made whatever the case, and one of the three is kept. For 2^255 - 19, where
; 2^256 - M is 38, the same comes shorter: the carry or borrow is 38 to add or take off,
; and what that carries or borrows is 38 once more (the number is then below 38 or within
; 38 of 2^256: only its lowest limb changes).
fas:    cmp qword [rbp+F_INV], 0
        jne .any
        test ecx, ecx
        jnz .s19
.a19:   mov r8, [rsi]           ; (`fadd19`, as the ladder's step calls it)
        mov r9, [rsi+8]
        mov r10, [rsi+16]
        mov r11, [rsi+24]
        add r8, [rbx]
        adc r9, [rbx+8]
        adc r10, [rbx+16]
        adc r11, [rbx+24]
        sbb eax, eax
        and eax, 38
        add r8, rax
        adc r9, 0
        adc r10, 0
        adc r11, 0
        sbb eax, eax
        and eax, 38
        add r8, rax
        jmp .put
.s19:   mov r8, [rsi]           ; (`fsub19`)
        mov r9, [rsi+8]
        mov r10, [rsi+16]
        mov r11, [rsi+24]
        sub r8, [rbx]
        sbb r9, [rbx+8]
        sbb r10, [rbx+16]
        sbb r11, [rbx+24]
        sbb eax, eax
        and eax, 38
        sub r8, rax
        sbb r9, 0
        sbb r10, 0
        sbb r11, 0
        sbb eax, eax
        and eax, 38
        sub r8, rax
.put:   mov [rdi], r8
        mov [rdi+8], r9
        mov [rdi+16], r10
        mov [rdi+24], r11
        ret
.any:   mov r8, [rsi]
        mov r9, [rsi+8]
        mov r10, [rsi+16]
        mov r11, [rsi+24]
        mov rdx, rbp            ; (2^256 - M, to add)
        test ecx, ecx
        jnz .sub
        add r8, [rbx]
        adc r9, [rbx+8]
        adc r10, [rbx+16]
        adc r11, [rbx+24]
        jmp .fix
.sub:   sub r8, [rbx]
        sbb r9, [rbx+8]
        sbb r10, [rbx+16]
        sbb r11, [rbx+24]
        lea rdx, [rbp+F_M]
.fix:   sbb eax, eax            ; -1: out of range
        mov r12, r8
        mov r13, r9
        mov r14, r10
        mov r15, r11
        add r12, [rdx]
        adc r13, [rdx+8]
        adc r14, [rdx+16]
        adc r15, [rdx+24]
        sbb esi, esi            ; that correction's carry: adding, it says "still too much",
        neg ecx                 ; subtracting, "enough"
        xor esi, ecx
        test eax, eax
        cmovnz r8, r12
        cmovnz r9, r13
        cmovnz r10, r14
        cmovnz r11, r15
        add r12, [rdx]
        adc r13, [rdx+8]
        adc r14, [rdx+16]
        adc r15, [rdx+24]
        and eax, esi
        cmovnz r8, r12
        cmovnz r9, r13
        cmovnz r10, r14
        cmovnz r11, r15
        jmp .put

; fmul: the four limbs at rdi = those at rsi times those at rbx in the field at rbp: mod
; 2^255 - 19, or divided by 2^256 mod M for the Montgomery fields; below 2^256 either way.
; (Clobbers rax, rcx, rdx, rsi, r8-r15.)
; ROW: %5:%4:%3:%2:%1 = %4:%3:%2:%1 + rdx * the four limbs at rsi, with two chains of
; carries at once (adcx, adox); %5 is not looked at before. (Clobbers rax, rcx.)
%macro ROW 5
        xor %5, %5
        mulx rcx, rax, [rsi]
        adcx %1, rax
        adox %2, rcx
        mulx rcx, rax, [rsi+8]
        adcx %2, rax
        adox %3, rcx
        mulx rcx, rax, [rsi+16]
        adcx %3, rax
        adox %4, rcx
        mulx rcx, rax, [rsi+24]
        adcx %4, rax
        adox %5, rcx
        adc %5, 0
%endmacro
%include "hot/fmul.asm"
        HOT 0xFF00000F
fmul:   mov r13, rsi
        mov rsi, rbx
        mov rdx, [r13]          ; the product, eight limbs, a row for each limb of the one
        mulx r9, r8, [rsi]      ; factor: r8 r9 r10 r11 | r12 r14 r15 r13
        mulx r10, rax, [rsi+8]
        add r9, rax
        mulx r11, rax, [rsi+16]
        adc r10, rax
        mulx r12, rax, [rsi+24]
        adc r11, rax
        adc r12, 0
        mov rdx, [r13+8]
        ROW r9, r10, r11, r12, r14
        mov rdx, [r13+16]
        ROW r10, r11, r12, r14, r15
        mov rdx, [r13+24]
        ROW r11, r12, r14, r15, r13
.red:   mov rdx, [rbp+F_INV]    ; (`fsqr` and `fmul1` come here with their eight limbs)
        test rdx, rdx
        jnz .mont
        mov dl, 38              ; 2^255 - 19: what is above 2^256 counts 38 times,
        xor eax, eax
        mulx rcx, rax, r12
        adcx r8, rax
        adox r9, rcx
        mulx rcx, rax, r14
        adcx r9, rax
        adox r10, rcx
        mulx rcx, rax, r15
        adcx r10, rax
        adox r11, rcx
        mulx rcx, rax, r13
        adcx r11, rax
        mov eax, 0
        adox rcx, rax
        adcx rcx, rax
        imul ecx, ecx, 38       ; and so does what that brought above it,
        add r8, rcx
        adc r9, rax
        adc r10, rax
        adc r11, rax
        sbb eax, eax            ; and the last carry (to a number that is small now)
        and eax, 38
        add r8, rax
        jmp .done
.mont:  push r13                ; Montgomery: four times, add the multiple of M that makes
        push r15                ; the lowest limb zero, and drop that limb (the high half
        push r14                ; comes in from the stack, a limb at a time)
        push r12
        lea rsi, [rbp+F_M]
        xor r14d, r14d          ; (the carry out of the top)
        mov r15b, 4
.r:     mov rdx, r8
        cmp qword [rbp+F_INV], 1
        je .p
        imul rdx, [rbp+F_INV]
        ROW r8, r9, r10, r11, r12
.t:     mov r8, r9
        mov r9, r10
        mov r10, r11
        pop r11
        xor eax, eax
        add r12, r14
        adc eax, eax
        add r11, r12
        adc eax, 0
        mov r14d, eax
        dec r15b
        jnz .r
        neg r14                 ; below 2^256 + M: if it left 2^256, take M off
        mov r12, [rbp]
        mov r13, [rbp+8]
        mov r15, [rbp+24]
        and r12, r14
        and r13, r14
        and r15, r14
        and r14, [rbp+16]
        add r8, r12
        adc r9, r13
        adc r10, r14
        adc r11, r15
.done:  mov [rdi], r8
        mov [rdi+8], r9
        mov [rdi+16], r10
        mov [rdi+24], r11
        ret
.p:     mov rax, r8             ; p of P-256, where -1/M is 1 and M is 2^64 - 1, 2^32 - 1, 0
        shl rax, 32             ; and a limb to multiply by: the multiple is the lowest limb's,
        mov rcx, r8             ; and with the limb it cancels it comes to that limb times
        shr rcx, 32             ; 2^32 from the second limb on and times M's last from the
        add r9, rax             ; fourth on
        adc r10, rcx
        mulx r12, rax, [rsi+24]
        adc r11, rax
        adc r12, 0
        jmp .t

%include "hot/fsqr.asm"
        HOT 0x83FFFFFF
; fsqr: the four limbs at rdi = those at rsi, squared, in the field at rbp: what `fmul`
; makes of a number and itself (and clobbers what it does), with ten products for sixteen:
; the six of two different limbs once, doubled, and the four squares added.
fsqr:   mov rdx, [rsi]
        mulx r10, r9, [rsi+8]   ; a0 a1, a0 a2, a0 a3: r9 r10 r11 r12
        mulx r11, rax, [rsi+16]
        add r10, rax
        mulx r12, rax, [rsi+24]
        adc r11, rax
        adc r12, 0
        mov rdx, [rsi+8]
        mulx rcx, rax, [rsi+16] ; a1 a2 from r11 on, a1 a3 from r12 on (r14 above)
        add r11, rax
        adc r12, rcx
        mulx r14, rax, [rsi+24]
        adc r14, 0
        add r12, rax
        adc r14, 0
        mov rdx, [rsi+16]
        mulx r15, rax, [rsi+24] ; a2 a3 from r14 on (r15 above): below 2^448 in all,
        add r14, rax
        adc r15, 0
        xor r13d, r13d          ; twice,
        add r9, r9
        adc r10, r10
        adc r11, r11
        adc r12, r12
        adc r14, r14
        adc r15, r15
        adc r13, r13
        mov rdx, [rsi]          ; and the squares, two limbs each from r8 on
        mulx rcx, r8, rdx
        add r9, rcx
        mov rdx, [rsi+8]
        mulx rcx, rax, rdx
        adc r10, rax
        adc r11, rcx
        mov rdx, [rsi+16]
        mulx rcx, rax, rdx
        adc r12, rax
        adc r14, rcx
        mov rdx, [rsi+24]
        mulx rcx, rax, rdx
        adc r15, rax
        adc r13, rcx
        jmp fmul.red

        HOT 0xFFFF07FF
; fmul1: as `fmul`, for a number at rsi that has one limb: the first of its four rows.
fmul1:  mov rdx, [rsi]
        mulx r9, r8, [rbx]
        mulx r10, rax, [rbx+8]
        add r9, rax
        mulx r11, rax, [rbx+16]
        adc r10, rax
        mulx r12, rax, [rbx+24]
        adc r11, rax
        adc r12, 0
        xor r14d, r14d
        xor r15d, r15d
        xor r13d, r13d
        jmp fmul.red

        HOT 0x60000790
; inv: T1 = (the four limbs at rsi) ^ (m - 2) in the field at rbp: the inverse, or for a
; Montgomery field R^2 / it of a raw number, 1 / it of a stored one. Clobbers T0 (and for
; 2^255 - 19 T2 and T3) and all registers but rbp. (The exponent is no secret.) Mod 2^255
; - 19 by the addition chain of tools/ec.py, the others bit by bit.
inv:    mov edi, R_T0
        push 4
        pop rcx
        rep movsq               ; T0 = x
        cmp ebp, F25519
        je .chain
        lea rsi, [rdi-32]
        mov cl, 4
        rep movsq               ; T1 = x (bit 0 of m - 2 is set)
        inc ecx                 ; bit 1
.l:     push rcx
        mov edi, R_T0
        mov esi, edi
        mov ebx, edi
        call fsqr               ; T0 = T0^2
        pop rcx
        bt [rbp+F_EXP], ecx
        jnc .s
        push rcx
        mov edi, R_T1
        mov esi, edi
        call fmul               ; T1 = T1 * T0
        pop rcx
.s:     inc cl
        jnz .l
.ret:   ret
.chain: mov esi, X_INV25519     ; (unpacked as `vm` has programs: dst, a, b, and for the op
.op:    mov edi, [rsi]          ; its count of squarings in NSQ)
        test edi, edi
        jz .ret
        mov ebx, [rsi+8]
        mov ecx, [rsi+12]
        movzx ecx, byte [rcx+NSQ]
        push rsi
        mov esi, [rsi+4]
        jrcxz .m
.sq:    push rcx
        call fsqr               ; dst = a^2, then dst = dst^2 so often,
        pop rcx
        mov esi, edi
        loop .sq
.m:     call fmul               ; then dst = that * b
        pop rsi
        add esi, 16
        jmp .op

%ifdef HOST
bdrain: ret                     ; (the tests have no device)
echost: pushad                  ; (for the tests: C wants its registers back)
        call ecinit
        popad
        ret
; (for test/bench.c: one operation, or one program, in the field number ecx)
        global select, cswap, hstep, hfmul, hfsqr, hfmul1, hfas, hfsub, hvm, hinv, F25519, HK, HKSET, POOLN, hstock, HAAD, HAADN, hctr_test_seed, hctr_test_generate, hrand_check
HK      equ BSS + 0x18000       ; (nonces for the signatures after the next `stock`: see there)
HKSET   equ HK + NPOOL * 32
HAAD    equ HKSET + 16          ; (16 bytes to make a tag over in place of a record's header,
HAADN   equ HAAD + 16           ; if HAADN is not 0: then so many of them count, less 1)
; haad (`seal`, before it makes the tag of the ebp blocks at rsi; rax = where the lengths
; are): Wycheproof's vectors for AES-128-GCM have data of their own where a record has
; its header, or none: then the header's block is not part of what is hashed.
haad:   movzx edx, byte [HAADN]
        dec edx
        js .no
        jnz .some
        add esi, 16
        dec ebp
.some:  movdqu xmm5, [HAAD]
        movdqa [SB], xmm5
        shl edx, 3
        mov [rax+7], dl
.no:    ret
hstock: pushad
        call stock
        popad
        ret
hctr_test_seed:
        push rax
        push rsi
        mov qword [DRBGK], 0
        mov qword [DRBGK+8], 0
        mov qword [DRBGV], 0
        mov qword [DRBGV+8], 0
        mov dword [DRBGN], 0
        mov dword [DRBGR], 1
        mov rsi, rdi
        call hctr_update
        pop rsi
        pop rax
        ret
hctr_test_generate:
        push rax
        push rsi
        call hctr_generate
        pop rsi
        pop rax
        ret
hrand_check:
        push rsi
        mov esi, 0x12345678
        call rand
        xor eax, eax
        cmp esi, 0x12345678
        sete al
        pop rsi
        ret
hfield: imul ebp, ecx, FSIZE
        add ebp, F25519
        ret
hfmul:  pushad
        call hfield
        call fmul
        popad
        ret
hstep:  pushad                  ; (the ladder's step alone, for test/bench.c)
        mov ebp, F25519
%include "step.inc"
        popad
        ret
hfsqr:  pushad
        call hfield
        call fsqr
        popad
        ret
hfmul1: pushad
        call hfield
        call fmul1
        popad
        ret
hfas:   pushad
        call hfield
        xor ecx, ecx
        call fas
        popad
        ret
hfsub:  pushad
        call hfield
        push 1
        pop rcx
        call fas
        popad
        ret
hvm:    pushad
        call hfield
        call vm
        popad
        ret
hinv:   pushad
        call hfield
        call inv
        popad
        ret
%endif
