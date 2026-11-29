; binv: each of the NPOOL numbers at rbx (four limbs) becomes what `inv` makes of it in the
; field at rbp, with one `inv` for all: of their product (Montgomery's trick). POOLP gets
; the products of the first 1, 2, 3, ... of them; then, from the last one down, the
; inverse of the product so far times the product of those before is that one's inverse,
; and times the number itself the inverse of the product before. Clobbers everything.
binv:   mov esi, ebx
        mov edi, POOLP
        push 4
        pop rcx
        rep movsq
        mov ebx, esi
.f:     lea rsi, [rdi-32]
        call fmul
        add ebx, 32
        add edi, 32
        cmp edi, POOLP + NPOOL * 32
        jb .f
        lea esi, [rdi-32]
        push rbx
        call inv
        pop rbx
        mov edx, POOLP + (NPOOL - 1) * 32
.b:     sub ebx, 32
        sub edx, 32
        push rbx
        push rdx
        mov ebx, edx
        mov edi, R_T0
        mov esi, R_T1
        call fmul
        mov rbx, [rsp+8]
        mov edi, R_T1
        mov esi, edi
        call fmul
        mov edi, ebx
        mov esi, R_T0
        push 4
        pop rcx
        rep movsq
        pop rdx
        pop rbx
        cmp edx, POOLP
        ja .b
        lea edi, [rbx-32]
        mov esi, R_T1
        push 4
        pop rcx
        rep movsq
        ret

; sha256: edi = SHA-256 of ecx bytes at esi (which are left alone)
sha256:
        pushad
        push rdi
        push rsi
        push rcx
        mov esi, HT
        mov edi, SH
        push 8
        pop rcx
        rep movsd
        pop rcx
        pop rsi
        mov edx, ecx
        call shaend
        pop rdi
        call shaout
        popad
        ret

; shaout: the hash whose state is at SH to edi (clobbers eax, ecx, esi; edi moves on)
shaout: mov esi, SH
        push 8
        pop rcx
.o:     lodsd
        bswap eax
        stosd
        dec ecx
        jnz .o
        ret

; hmac: edi = HMAC-SHA256(key = 32 bytes at ebx, ecx <= 64 bytes at esi)
hmac:
        pushad
        push rdi
        push rcx
        mov edi, HB+64
        rep movsb
        mov esi, ebx
        mov edi, HB
        mov eax, 0x36363636
        movd xmm2, eax
        pshufd xmm2, xmm2, 0
        movdqu xmm0, [rsi]
        pxor xmm0, xmm2
        movdqu [rdi], xmm0
        movdqu xmm0, [rsi+16]
        pxor xmm0, xmm2
        movdqu [rdi+16], xmm0
        movdqu [rdi+32], xmm2
        movdqu [rdi+48], xmm2
        pop rcx
        add ecx, 64
        mov esi, HB
        lea edi, [rsi+64]
        call sha256             ; inner hash
        mov eax, 0x6A6A6A6A     ; 0x36 ^ 0x5c: turn the inner pad into the outer pad
        movd xmm1, eax
        pshufd xmm1, xmm1, 0
        mov esi, HB
        mov edi, HB
        push 4
        pop rcx
.o:     movdqu xmm0, [rsi]
        pxor xmm0, xmm1
        movdqu [rdi], xmm0
        add esi, 16
        add edi, 16
        dec ecx
        jnz .o
        mov esi, HB
        mov cl, 96
        pop rdi
        call sha256             ; outer hash
        popad
        ret
