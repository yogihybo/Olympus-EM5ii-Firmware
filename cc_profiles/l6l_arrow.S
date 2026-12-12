        .am33_2
# L6l UP hint: a yellow-green UP arrow (stock image 747, 24 x 10, the colour of the bar's end arrows) above the
# highlighted Color Creator icon in the Super Control Panel's Picture Mode bar, where UP opens the
# wheel (L6k). Two entries:
#
# arrow_post  <- `jmp` from the end of hud_hook (0x60d94b37, L6i's GUI event hook), after the stock
#               GUI event filter, with stack and registers as the stock caller expects at EVF_RESUME
#               (0x60bb43e3). In a bar state (GUI state 0x04xx) it finds the strip panel (current
#               panel -> container 3842 -> panel 178) and, if they are not there yet, creates the seven
#               arrow widgets (ids ARROW_ID+k, one above icon slot k at x = 127 + 67k) and at once
#               shows or hides each from its slot's current image (the word SetHandle stored at +172).
#               They are created visible: on the camera an image item created hidden never draws,
#               even when shown later (RAM test 2026-12-13); hiding one that was created visible works.
# sh_hook     <- the set-image-by-id helper 0x60cd8fca (a0 = image item, d0 = entry, d1 = image id),
#               which the strip calls for every slot when it redraws, after the filter: its
#               `call 0x60bf082c,[d2,d3,a2,a3],24` (SetHandle's body, a1 = image record word) at
#               0x60cd8fe9 now calls sh_hook with the same registers and frame. For a strip slot
#               (id 3999 + 2k, parent panel 178) it shows arrow k when the slot's new image is 3440
#               (the highlighted Color Creator icon), the GUI state is 0x0407 and the bar is Picture
#               Mode's (setting 262 == 0x6f), and hides it otherwise; then goes on into 0x60bf082c
#               with the frame the call made.
# want (d0 = image record word -> d0 = 1 to show) is the one test both use.
# Both keep d0..d3, a0..a3 and mdr. The GUI erases and redraws a widget whose visibility changes;
# nothing is drawn here, and nothing is stored outside the stack and the GUI's own calls.
        .equ    ARROW_ID,  0x7a00
        .equ    SLOT_ID0,  3999          # strip slots 3999, 4001, ... 4011 (64 x 48 at y 422)
        .equ    STRIP_ID,  178
        .equ    IMG_SEL,   3440          # the highlighted Color Creator icon (64 x 48)
        .equ    NSLOT,     7
        .equ    DESC_SIZE, 88
        .text
        .global arrow_post
arrow_post:
        movm    [d2,d3,a2,a3],(sp)
        add     -40,sp                  # (16) d0 (20) d1 (24) a0 (28) a1 (32) mdr (36) widget; 0..15 left to callees
        mov     d0,(16,sp)
        mov     d1,(20,sp)
        mov     a0,(24,sp)
        mov     a1,(28,sp)
        mov     mdr,d0
        mov     d0,(32,sp)

        mov     (0x615e9970),a0         # GUI state: big-endian u16 at *ptr
        cmp     0,a0
        beq     .Lout
        movbu   (a0),d0
        cmp     4,d0
        bne     .Lout

        call    GetGScreen,[],0
        cmp     0,a0
        beq     .Lout
        mov     (412,a0),a0             # current panel
        cmp     0,a0
        beq     .Lout
        mov     3842,d0
        call    GetChild,[],0           # its container 3842
        cmp     0,a0
        beq     .Lout
        mov     STRIP_ID,d0
        call    GetChild,[],0           # the strip panel 178
        cmp     0,a0
        beq     .Lout
        mov     a0,a3                   # a3 = panel 178

        mov     ARROW_ID,d0             # create the arrows once per panel
        call    GetChild,[],0
        cmp     0,a0
        bne     .Lout
        clr     d2
        mov     descs,a2
.Lmake:
        movhu   (a2),d0                 # class from the descriptor
        mov     a3,d1
        mov     a2,a1
        call    CreateInstance,[d2,a2,a3],24
        cmp     0,a0
        beq     .Lmade
        mov     a0,(36,sp)
        mov     a0,a1
        mov     a3,a0
        call    AddChild,[a2],8
        mov     (36,sp),a0
        mov     a3,a1
        call    OnCreate,[],0
.Lmade:
        add     DESC_SIZE,a2
        inc     d2
        cmp     NSLOT,d2
        bcs     .Lmake

        clr     d2                      # show / hide each from its slot's current image
.Lsync:
        mov     d2,d0
        add     d2,d0
        add     SLOT_ID0,d0
        mov     a3,a0
        call    GetChild,[],0           # slot k
        cmp     0,a0
        beq     .Lsnext
        mov     (172,a0),d0             # its image record word (entry 0)
        mov     d0,(36,sp)
        mov     d2,d0
        add     ARROW_ID,d0
        mov     a3,a0
        call    GetChild,[],0           # arrow k
        cmp     0,a0
        beq     .Lsnext
        mov     a0,a2
        mov     (36,sp),d0
        call    want,[d2],24
        mov     a2,a0
        call    SetVisible,[d2,d3,a2],16
.Lsnext:
        inc     d2
        cmp     NSLOT,d2
        bcs     .Lsync

.Lout:
        mov     (32,sp),d0
        mov     d0,mdr
        mov     (28,sp),a1
        mov     (24,sp),a0
        mov     (20,sp),d1
        mov     (16,sp),d0
        add     40,sp
        movm    (sp),[d2,d3,a2,a3]
        jmp     EVF_RESUME

        .global sh_hook
sh_hook:                                # d2, d3, a2, a3 are saved by the call; its 8-B frame is SetHandle's
        add     -40,sp                  # (16) d0 (20) d1 (24) a0 (28) a1 (32) mdr
        mov     d0,(16,sp)
        mov     d1,(20,sp)
        mov     a0,(24,sp)
        mov     a1,(28,sp)
        mov     mdr,d1
        mov     d1,(32,sp)

        cmp     0,a0
        beq     .Lsh_out
        movhu   (6,a0),d2               # widget id: a strip slot 3999 + 2k?
        add     -SLOT_ID0,d2
        cmp     2*NSLOT-1,d2
        bhi     .Lsh_out
        btst    1,d2
        bne     .Lsh_out
        lsr     1,d2                    # d2 = k
        mov     (20,a0),a3              # parent: the strip panel 178?
        cmp     0,a3
        beq     .Lsh_out
        movhu   (6,a3),d0
        cmp     STRIP_ID,d0
        bne     .Lsh_out

        mov     d2,d0                   # a2 = arrow k (none yet: nothing to do)
        add     ARROW_ID,d0
        mov     a3,a0
        call    GetChild,[],0
        cmp     0,a0
        beq     .Lsh_out
        mov     a0,a2

        mov     (28,sp),d0              # the slot's new image record word
        call    want,[d2],24
        mov     d0,d3                   # d3 = show?
        movbu   (16,a2),d1              # bit 0: visible
        and     1,d1
        cmp     d3,d1
        beq     .Lsh_out
        mov     a2,a0
        mov     d3,d0
        call    SetVisible,[d2,d3,a2],16

.Lsh_out:
        mov     (32,sp),d0
        mov     d0,mdr
        mov     (28,sp),a1
        mov     (24,sp),a0
        mov     (20,sp),d1
        mov     (16,sp),d0
        add     40,sp
        jmp     SH_BODY                 # 0x60bf082c, the call's target

# want: d0 = a slot's image record word -> d0 = 1 if its arrow should show: the image is 3440 (the
# highlighted Color Creator icon), the GUI state is 0x0407 and the bar is Picture Mode's.
want:
        mov     (0x615f553c),d1         # image table; record word of image i = table + 4i
        add     IMG_SEL*4,d1
        cmp     d1,d0
        bne     .Lno
        mov     (0x615e9970),a0         # GUI state 0x0407
        cmp     0,a0
        beq     .Lno
        movbu   (a0),d0
        cmp     4,d0
        bne     .Lno
        movbu   (1,a0),d0
        cmp     7,d0
        bne     .Lno
        mov     262,d0                  # the bar is Picture Mode's
        call    getset,[d2,a2],24
        cmp     0x6f,d0
        bne     .Lno
        mov     1,d0
        ret     [d2],24
.Lno:
        clr     d0
        ret     [d2],24

# Arrow rects: two per widget (as the stock descriptor has), 24 x 10 at y 412, centred over slot k
# (x = 127 + 67k + 20), just under the bar's top line (y 410), above the icons (y 422).
        .balign 4
        .global rects
rects:
        .irp    k,0,1,2,3,4,5,6
        .short  147+67*\k,412,24,10, 147+67*\k,412,24,10
        .endr
# Seven 88-B image-item descriptors, filled at build time from the stock descriptor 0x60e39d90
# (id 2228, images 747 / 749, index 0 = 747) with id ARROW_ID+k, rect rects+16k and flags 9 (visible); see make_l6l.py.
        .balign 4
        .global descs
descs:
        .space  NSLOT*DESC_SIZE
