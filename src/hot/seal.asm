; sign: an ECDSA signature of the 32-byte hash at rsi under our key: r to R_X, s = (hash +
; r d) / k to R_Y, both canonical. The half that needs no hash, r = x(k G) and 1 / k for a
; fresh random nonce k, is taken from a stock that `stock` makes: each is used once.
sign:   pushad
        push rsi
.more:  mov eax, [POOLN]
        test eax, eax
        jnz .have
        call stock
        call bdrain
        jmp .more
.have:  dec eax
        mov [POOLN], eax
        shl eax, 5
        lea esi, [rax+POOLR]
        mov edi, R_X
        push 4
        pop rcx
        rep movsq
        lea esi, [rax+POOLK]
        mov edi, R_T1
        mov cl, 4
        rep movsq
        mov ebp, FN256
        pop rsi
        mov edi, R_E0
        mov cl, 32              ; the hash as a number
.rev:   mov al, [rsi+rcx-1]
        stosb
        loop .rev
        mov esi, X_SIGN
        call vm
        popad
        ret
