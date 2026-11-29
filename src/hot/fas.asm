; keys: edi = key | iv from traffic secret ebx: 32 bytes of key (of which AES-128 uses
; 16), 12 of iv (+20 junk bytes: expand writes 32)
keys:
        pushad
        xor edx, edx
        mov esi, L_KEY
        call expand
        add edi, 32
        mov esi, L_IV
        call expand
        popad
        ret

; ----------------------------------------------------------------------------
