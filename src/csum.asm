; csum: eax = internet checksum of ecx bytes at esi (clobbers ecx, edx, esi).
; dec leaves CF alone, so the end-around carry rides through the loop in adc.
csum:
        shr ecx, 1
        adc ecx, 0               ; ceil(bytes / 2), including the padded odd tail
        xor edx, edx
        jecxz .done
.l:     lodsw
        adc dx, ax
        dec ecx
        jnz .l
.done:
        adc dx, 0
        not edx
        xchg eax, edx
        ret
