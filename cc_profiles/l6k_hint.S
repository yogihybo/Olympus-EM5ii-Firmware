        .am33_2
# L6k UP hint: in the Picture Mode bar, string 1270 ("Color Creator" or the look name from hook 9)
# gets " @A067@" appended, which the UI font draws as the UP-arrow key icon.
# Entered by `jmp` from GetString 0x60bc57e0 (whose first instruction is our L6g `jmp 0x605f6440`):
# the caller did `call 0x60bc57e0,[d2],8` with d0 = string id; the answer is a0 = UTF-16LE string.
# d1, a1 and mdr are kept, as hook 9 keeps them. Stores go only to the LOOKS heap P (+7072..7135).
        .equ    ID_CC,     1270
        .equ    BUF,       7072
        .equ    MAXCH,     24
        .text
        .global hint_hook
hint_hook:
        cmp     ID_CC,d0
        beq     .Lmine
.Lchain:
        jmp     chain                   # 0x605f6440: pb_name_hook -> hook 9 -> stock
.Lmine:
        movm    [d3,a2,a3],(sp)
        add     -16,sp                  # (4) d1  (8) a1  (12) mdr
        mov     d1,(4,sp)
        mov     a1,(8,sp)
        mov     mdr,d1
        mov     d1,(12,sp)
        mov     d0,d3                   # id
        mov     (0x615e9970),a0         # GUI state: BE u16 at *ptr
        cmp     0,a0
        beq     .Lpass
        movbu   (a0),d1
        cmp     4,d1
        bne     .Lpass
        movbu   (1,a0),d1
        cmp     7,d1
        bne     .Lpass
        mov     262,d0                  # the bar is Picture Mode's
        call    getset,[d2,a2],24
        cmp     0x6f,d0
        bne     .Lpass
        mov     d3,d0
        call    chain,[d2],8            # a0 = what the bar would show
        mov     a0,a2
        mov     (0xa1c18afc),a3         # P (LOOKS heap), 0 before LOOKS.BIN
        cmp     0,a3
        beq     .Lstatic
        cmp     0,a2
        beq     .Lstatic
        add     BUF,a3
        mov     a3,a1                   # a1 = start of our copy
        mov     MAXCH,d1
.Lcopy:
        movhu   (a2),d0
        cmp     0,d0
        beq     .Lsuffix
        movhu   d0,(a3)
        add     2,a2
        add     2,a3
        add     -1,d1
        bne     .Lcopy
.Lsuffix:
        mov     suffix,a2
.Lsfx:
        movhu   (a2),d0
        movhu   d0,(a3)
        add     2,a2
        add     2,a3
        cmp     0,d0
        bne     .Lsfx
        mov     a1,a0
        bra     .Lout
.Lstatic:
        mov     full,a0
.Lout:
        mov     (12,sp),d1
        mov     d1,mdr
        mov     (8,sp),a1
        mov     (4,sp),d1
        add     16,sp
        movm    (sp),[d3,a2,a3]
        ret     [d2],8                  # leave GetString with a0
.Lpass:
        mov     d3,d0
        mov     (12,sp),d1
        mov     d1,mdr
        mov     (8,sp),a1
        mov     (4,sp),d1
        add     16,sp
        movm    (sp),[d3,a2,a3]
        jmp     chain

        .balign 2
suffix: .short  ' ','@','A','0','6','7','@',0
full:   .short  'C','o','l','o','r',' ','C','r','e','a','t','o','r',' ','@','A','0','6','7','@',0
