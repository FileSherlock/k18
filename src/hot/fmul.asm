; stock: one step towards the next NPOOL nonces k with their r = x(k G) (POOLR) and R^2 / k
; (POOLK): either one more k and its k G, or, when all are there, the divisions: two for
; all of them (`binv`). The polling loop does a step whenever it has nothing else to do and
; the stock is empty, `sign` as many as it takes. Clobbers everything.
; k G is 64 additions from the table TABP, which holds (j + 1) 16^i G: starting from 2^255 G
; (an entry itself), for the nibbles of k - 2^255 - 0x1111...1 (ec.py says why). k is 256
; random bits, whatever number that is.
stock:  mov ebx, [POOLFILL]
        cmp ebx, NPOOL * 32
        je .all
        lea edi, [rbx+POOLK]
        push 4
        pop rcx
        call rand
%ifdef HOST
        mov al, [HKSET]         ; (the tests choose the nonce that is used first: HKSET = 1;
        mov esi, HK             ; or all of them: 2, and then they are at HK in the order
        cmp al, 2               ; they are made in, the one used first last)
        jne .one
        add esi, ebx
        jmp .mine
.one:   cmp ebx, (NPOOL - 1) * 32
        jne .k
        test al, al
        jz .k
.mine:  lea edi, [rbx+POOLK]
        mov cl, 4
        rep movsq
.k:
%endif
        add dword [POOLFILL], 32
        push rbx
        mov ebp, FN256
        lea esi, [rbx+POOLK]
        mov edi, KD
        mov ebx, KOFFV
        inc ecx
        call fas
        mov ebp, FP256
        mov esi, TABP + (63 * 16 + 7) * 64
        mov edi, R_E0
        push 8
        pop rcx
        rep movsq
        mov esi, X_INIT256
        call vm
        mov esi, TABP
        push 64
        pop rcx
        mov edx, X_MADD256
        mov ebx, KD
        call comb
        pop rbx
        lea edi, [rbx+POOLR]    ; X and Z of k G: r = X / Z^2 is still to come
        mov esi, R_X
        push 4
        pop rcx
        rep movsq
        lea edi, [rbx+POOLZ]
        mov esi, R_Z
        mov cl, 4
        rep movsq
        ret
.all:   mov ebp, FP256
        mov ebx, POOLZ
        call binv
        xor ebx, ebx
.r:     push rbx
        lea esi, [rbx+POOLZ]
        mov edi, R_T1
        push 4
        pop rcx
        rep movsq
        lea esi, [rbx+POOLR]
        mov edi, R_X
        mov cl, 4
        rep movsq
        mov esi, X_FIN256
        call vm
        pop rbx
        lea edi, [rbx+POOLR]
        mov esi, R_X
        push 4
        pop rcx
        rep movsq
        add ebx, 32
        cmp ebx, NPOOL * 32
        jb .r
        mov ebp, FN256
        mov ebx, POOLK
        call binv
        mov dword [POOLN], NPOOL
        and dword [POOLFILL], 0
        ret
