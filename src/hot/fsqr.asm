; freeze: the number at rsi (four limbs, below 2^256) mod 2^255 - 19, to rdi (which moves on)
freeze: mov r8, [rsi]
        mov r9, [rsi+8]
        mov r10, [rsi+16]
        mov r11, [rsi+24]
        mov rax, r11            ; bit 255 is worth 19
        shr rax, 63
        imul eax, eax, 19
        btr r11, 63
        add r8, rax
        adc r9, 0
        adc r10, 0
        adc r11, 0              ; below 2^255 + 19 now. If that plus 19 reaches 2^255, it was
        mov rax, r8             ; 2^255 - 19 or more, and that sum less 2^255 is the answer
        mov rcx, r9
        mov rdx, r10
        mov r12, r11
        add rax, 19
        adc rcx, 0
        adc rdx, 0
        adc r12, 0
        btr r12, 63
        cmovc r8, rax
        cmovc r9, rcx
        cmovc r10, rdx
        cmovc r11, r12
        ; fall through
; put4: the four limbs r8-r11 to rdi (which moves on)
put4:    mov [rdi], r8
        mov [rdi+8], r9
        mov [rdi+16], r10
        mov [rdi+24], r11
        add rdi, 32
        ret
