        .am33_2
# L6k GUI half (the menu half is the bar's 0x9713 slot, see make_l6k.py): UP in the picture-mode bar with Color Creator highlighted opens the CC wheel.
# Installed as the handler of UP's entry (0x01000006, entry 4) in the GUI table 0x60dccfcc
# (handler word 0x60dcd018, stock 0). Called by 0x60ba4554 as `calls (a2)`, a0/a1 as for any
# entry handler (same contract as the Multifunction-release handler 0x60b9b528).
# Does what 0x60b9b528 does for a Multifunction release with Color Creator chosen:
#   0x60ba071a(d0 = 0x2e, a0, a1); if ((96,a1) == 1) 0x60b93fc7(d0 = 7, a0, a1)
# Gate: GUI state == 0x0407, setting 262 == 0x6f, setting 0x6f == 21.
        .text
        .global up_gui
up_gui:
        movm    [d2,d3,a2,a3],(sp)
        add     -8,sp
        mov     a0,a3
        mov     a1,a2
        mov     (0x615e9970),a0         # GUI state: big-endian u16 at *ptr
        movbu   (a0),d0
        cmp     4,d0
        bne     out
        movbu   (1,a0),d0
        cmp     7,d0
        bne     out
        mov     262,d0                  # the SCP item whose bar is open
        call    getset,[d2,a2],24
        cmp     0x6f,d0
        bne     out
        mov     0x6f,d0                 # picture mode
        call    getset,[d2,a2],24
        cmp     21,d0                   # Color Creator
        bne     out
        mov     a3,a0
        mov     a2,a1
        mov     0x2e,d0                 # Multifunction function code for Color Creator (0x60b8d03b: 437=6 -> 0x2e)
        call    mfa_setup,[d2,d3,a2,a3],64
        mov     (96,a2),d0
        cmp     1,d0
        bne     out
        mov     a3,a0
        mov     a2,a1
        mov     7,d0
        call    gui_goto,[d2,d3,a2,a3],68
out:
        ret     [d2,d3,a2,a3],24
