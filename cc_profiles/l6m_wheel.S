        .am33_2
# L6m: keep the stock "Quit [MENU]" hint on the Color Creator wheel next to the look name.
# The wheel's bottom-left label is one text item; stock fills it with string 1259 "Quit @A025@"
# (@A025@ = the MENU key icon), and hook 9b (cc_wheel_hook, 0x60fe23a4) replaced it with the look
# name ("01: Velvia", "BW 01: Acros", "BW: Slots 01-10"). These two stubs are reached by a `jmp`
# from the hook's two places that start the text at label+8, write the prefix "Quit @A025@ " there
# first, then replay the displaced instructions and jump back. t2_ascii_to_u16 (a0 = dst, a1 = ASCII
# src, d1 = count -> a0 past the copy; keeps d2, d3, a2, a3) is the hook's own copier.
# Longest label: 12 + "BW " 3 + "NN: " 4 + 12-char name = 31 chars + NUL = 64 B (the field holds 66).
        .text
        .global wq_name
wq_name:                                # <- jmp from 0x60fe241e (a2 = label base, a3 = &rec[48])
        mov     a2,a0
        add     8,a0
        mov     quit_pfx,a1
        mov     QUIT_LEN,d1
        call    t2_ascii_to_u16,[],4
        movbu   (-3,a3),d0              # displaced: rec[45] (class)
        jmp     WQ_NAME_BACK            # 0x60fe2424: cmp 1,d0

        .global wq_bw
wq_bw:                                  # <- jmp from 0x60fe23ed (a3 = label base)
        mov     a3,a0
        add     8,a0
        mov     quit_pfx,a1
        mov     QUIT_LEN,d1
        call    t2_ascii_to_u16,[],4
        mov     WH_BW_HINT,a1           # displaced: "BW: Slots 01-10", 15 chars
        mov     15,d1
        jmp     WQ_BW_BACK              # 0x60fe23f8: call t2_ascii_to_u16

quit_pfx:
        .ascii  "Quit @A025@ "
        .equ    QUIT_LEN, . - quit_pfx
