# Preset MF as an AF mode: S-AF's own values (290, 1019, 1024 = 0) plus our flag, setting 2001 = 1 (premf_get / premf_set
# keep it in the settings store; premf_on tests it). The P-MF icons and label under new image and string ids, and the SCP
# cell / bar-screen icon / INFO hooks.
	.text
	.global premf_ev, premf_tick, premf_drive, premf_get, premf_set, premf_lock, premf_judge, premf_mfs, premf_img, premf_on, premf_rec, premf_str, premf_idx, premf_scpl, premf_lvl, premf_info, premf_lvcode
premf_img:                       # d0 = image id; returns a0 = &table entry (callers load the record from it)
	mov d0,d1
	exthu d1
	cmp 0,d1
	beq 1f
	cmp PMF_ID,d1
	beq 2f
	cmp PMF_ID+1,d1
	beq 3f
	mov (0x615f553c),a0
	exthu d0
	asl2 d0
	add d0,a0
	retf [],0
1:	mov 0,a0
	retf [],0
2:	mov premf_entry,a0
	retf [],0
3:	mov premf_entry2,a0
	retf [],0
premf_idx:                       # image item set-index 0x60cd8fa0 (call [d2,a2],12; a0 = item, d0 = index): the SCP's
	mov d0,d2                # AF cell (premf_scpl) and the bar screen's AF icon (premf_lvl) show entry 5, P-MF, while PreMF is set
	mov a0,a2
	cmp 0,a2
	beq 9f
	mov (136,a2),a0          # the item's image list: ours already, or the stock SCP one, or one of the six equal
	cmp premf_scpl,a0        # live-view ones. While PreMF is set the item gets our list and six entries, for good
	beq 4f                   # (entries 0-4 are the stock ones)
	cmp premf_lvl,a0
	beq 4f
	cmp 0x60ec0b7c,a0
	beq 2f
	cmp 0x60f02608,a0
	beq 3f
	cmp 0x60e8813c,a0
	beq 3f
	cmp 0x60e88c64,a0
	beq 3f
	cmp 0x60e89a74,a0
	beq 3f
	cmp 0x60eb04fc,a0
	beq 3f
	cmp 0x60eb66b8,a0
	bne 1f
3:	mov premf_lvl,a0
	bra 4f
2:	mov premf_scpl,a0
4:	add -8,sp
	mov a0,(4,sp)
	call premf_on,[],4
	mov (4,sp),a0
	add 8,sp
	cmp 0,d0
	beq 1f
	mov a0,(136,a2)
	mov 6,d0
	movbu d0,(131,a2)
	mov 5,d2
1:	mov a2,a0
	jmp IDX_BACK
9:	jmp IDX_OUT
premf_on:                        # d0 = 1 when the AF mode in use is PreMF, else 0; call [],4. Uses d0, d1, a0, a1 (the getter keeps
	mov 536,d0               # d2, d3, a2, a3). 536 = 1: the Fn lever has the second AF mode (537) in use, which PreMF is not
	call GETTER_W,[],4
	cmp 0,d0
	bne 0f
	mov FLAG_ID,d0           # (1 only with raw 290 = 0: premf_get)
	call GETTER_W,[],4
	cmp 0,d0
	beq 0f
	mov 1,d0
	ret [],4
0:	clr d0
	ret [],4
premf_get:                       # the getter wrapper 0x602d6bcd (d0 = setting id): PreMF's flag, setting 2001, a fourth
	mov d0,d1                # AF-group member after 290 / 1019 / 1024 (the store has no 2001): read from the settings
	exthu d1                 # store, property 0xe22 element 4 ("PM" + 0 / 1; no tag = 0). PreMF is S-AF's own {0, 0, 0}
	cmp FLAG_ID,d1           # plus this flag, which reads 0 while 290 is not S-AF, so the camera's temporary MF (an Fn
	bne 1f                   # button; notes/45 §29) reads as MF and not as a mix no mode has
	mov PROP_DESC,d0
	mov FLAG_IX,d1
	mov 0,a0
	call PROP_READ,[d2,d3],12
	cmp 0x504d0001,d0
	bne 0f
	mov 290,d0
	call GETTER_W,[],4
	cmp 0,d0
	bne 0f
	mov 1,d0
	ret [d2,d3,a2],20
0:	clr d0
	ret [d2,d3,a2],20
1:	mov d0,d2                # the 5 bytes the jmp replaced
	clr d0
	mov d0,(4,sp)
	exthu d2
	jmp GET_BACK
premf_set:                       # the setter 0x602d6c2e (d0 = id, d1 = value): 2001 into the store as "PM" + 0 / 1
	mov d0,d2
	exthu d2
	cmp FLAG_ID,d2
	bne 1f
	mov d1,a1
	cmp 0,a1
	bne 2f
	movhu (0x615f7be0),d0    # a clear counts only from a chooser: the AF bar (panel 190), the SCP (27) or a menu (211
	cmp 190,d0               # and up; our screen's enter runs while the bar is up). Elsewhere it is the camera rewriting
	beq 0f                   # the group as MF (a live-view half-press, the return from playback: notes/45 §29), and
	cmp 27,d0                # P-MF's own values are MF's, so the flag stays
	beq 0f
	cmp 211,d0
	bcc 0f
	ret [d2,d3,a2],20
2:	mov 1,a1
0:	add 0x504d0000,a1
	mov PROP_DESC,d0
	mov FLAG_IX,d1
	mov 0,a0
	call PROP_WRITE,[d2],28
	ret [d2,d3,a2],20
1:	mov d1,a2                # the 7 bytes the jmp replaced
	mov d0,d2
	clr d0
	mov d0,(4,sp)
	exthu d2
	jmp SET_BACK
premf_lock:                      # the focus task's settings snapshot (0x6047d4f0: a0 = its state / clr d1 / movbu d0,(5,a0)), taken
	mov (0xa1c1ce60),a0      # before every half-press: byte 5 is setting 65, 1 in stock AEL/AFL mode 3, where S-AF's half-press
	movbu d0,(5,a0)          # and shutter press run no AF (0x604723aa, the branch MF takes). In P-MF it is 1, so the lens stays
	mov 44,d0                # on the preset; the mode byte stays S-AF, so the focus ring is off. Stills only (setting 44 = 0, the
	call GETTER_W,[],4       # stock test of 0x60ccd9dc). On the Preset MF screen P-MF's flag is off: AF runs.
	cmp 0,d0
	bne 1f
	call premf_on,[],4
	cmp 0,d0
	beq 1f
	mov (0xa1c1ce60),a0
	mov 1,d0
	movbu d0,(5,a0)
1:	clr d1
	jmp LOCK_BACK
premf_judge:                     # may the shutter release without focus (0x6047e226: movbu (6,a0),d1 / cmp d2,d1 / bne; d2 = 1,
	mov d0,d3                # d0 = property 0xf0c1, a0 = the module's state)? MF may, so P-MF does too
	call premf_on,[],4
	mov d0,d1
	mov d3,d0
	mov (0xa1c1ce60),a0
	cmp 0,d1
	bne 1f
	movbu (6,a0),d1
	cmp d2,d1
	beq 1f
	jmp JUDGE_NOT
1:	jmp JUDGE_MF
premf_mfs:                       # startMFsetting 0x6076f662 (the camera's temporary MF: saves the AF mode in 1518, sets MF,
	movhu (0x615f7be0),d1    # 1016 = 1; call [d2],16). On the camera a half-press on the Preset MF screen starts it, so
	cmp 240,d1               # the screen's S-AF became MF and no AF ran (notes/45 §29). With our panel up it is skipped
	bne 1f                   # (0 = done); endMFsetting then finds no temporary MF (0x6076f047) and does nothing.
	clr d0
	ret [d2],16
1:	call IS_MFS,[d2],16      # the 5-byte call the jmp replaced, and on
	jmp MFS_BACK
premf_ev:                        # the GUI event filter's hook site (jmp, a3 = the message): the drive check, then premf_hook
	call premf_tick,[d2,d3,a2,a3],44
	jmp PREMF_HOOK
premf_tick:                      # Step 6, the drive (notes/45 §6): on every GUI message, in live view (panel 10; the AF bar
	mov d0,(8,sp)            # applies the cursor's mode as it moves, so not there) with the still AF mode in use
	mov d1,(12,sp)           # (setting 44 = 0; movie has its own): when PreMF is set and an electronic lens is on,
	mov a0,(16,sp)           # drive it once to the saved distance. premf_armed falls to 0 when either goes, or on
	mov a1,(20,sp)           # leaving the Preset MF screen, so selecting PreMF, a lens attach, power-on (armed starts
	mov mdr,d0               # at 0) and OK / MENU on the screen each drive once. Keeps every register.
	mov d0,(24,sp)
	.ifdef EXT_BLOCK
	call ext_attach,[],0     # (the feature block: the two table pointers in RAM)
	.endif
	movhu (0x615f7be0),d0
	cmp 10,d0
	bne 9f
	mov 44,d0
	call GETTER_W,[],4
	cmp 0,d0
	bne 8f
	call premf_on,[],4
	cmp 0,d0
	beq 8f
	clr d0
	call LENS_INFO,[d2],8
	cmp 0,a0
	beq 8f
	btst 1,(PMF_FL)
	bne 9f
	mov PROP_DESC,d0         # the saved distance (property 0xe22 element 3, "PM" + 5 mm units; no tag = infinity)
	mov PROP_IX,d1
	mov 0,a0
	call PROP_READ,[d2,d3],12
	mov d0,d1
	lsr 16,d1
	cmp 0x504d,d1
	beq 1f
	mov 0xffff,d0
1:	exthu d0
	call premf_drive,[d2,d3,a2,a3],24   # arms when posted; if not (no request free), the next message tries again
	bra 9f
8:	bclr 1,(PMF_FL)
9:	mov (24,sp),d0
	mov d0,mdr
	mov (8,sp),d0
	mov (12,sp),d1
	mov (16,sp),a0
	mov (20,sp),a1
	ret [d2,d3,a2,a3],44
premf_drive:                     # d0 = distance in 5 mm units (0xffff = infinity): one async DST_ABS request, posted as the
	mov d0,d2                # U_SHELL `lens focus` handler 0x60155b40 does (notes/45 §8, §22): alloc(96), {callback,
	mov -1,d3                # 0, u16 3, u32 mm}, post; mm = units x 5, or -1 for infinity. d0 = 1 when posted (and
	cmp 0xffff,d2            # premf_armed set), else 0. call [d2,d3,a2,a3],24. The GUI task never waits.
	beq 1f
	mov d2,d3
	asl2 d3
	add d2,d3
1:	mov 96,d0
	call LENS_ALLOC,[d2,d3,a2],28
	cmp 0,a0
	beq 0f
	mov premf_done,d0
	mov d0,(a0)
	clr d0
	mov d0,(4,a0)
	mov 3,d0
	movhu d0,(8,a0)
	mov d3,(12,a0)
	call LENS_POST,[a2,a3],12
	mov 1,d0
	bset 1,(PMF_FL)
	ret [d2,d3,a2,a3],24
0:	clr d0
	ret [d2,d3,a2,a3],24
premf_done:                      # the request's callback (the done-handler calls it with calls, a0 = the request): free it
	add -8,sp
	call LENS_FREE,[d2,d3],20
	add 8,sp
	rets
	.balign 4
	.long 0
premf_lvcode:                    # the bar screen's AF icon (0x60c53a6c, jmp over movbu (a3),d0 / mov a0,a2 / cmp 0,d0):
	movbu (a3),d0            # its 1-based icon code is 0 (hidden) for an AF mode the stock table lacks; with PreMF
	mov a0,a2                # set, code 6 = entry 5 of premf_lvl, P-MF
	cmp 0,d0
	bne 1f
	call premf_on,[],4       # a0 (the item) is lost: back from a2 on both ways
	cmp 0,d0
	beq 2f
	mov 6,d0
1:	mov a2,a0
	jmp LV_SHOW
2:	mov a2,a0
	jmp LV_HIDE
premf_info:                      # INFO in the setting bar (FUNC_DIRECT 0x0407; a GUI handler, entered by calls): to the
	add -24,sp               # Preset MF screen only in the AF Mode bar (setting 262 = 290) with PreMF highlighted (the
	mov a0,(4,sp)            # bar applies the cursor's mode as it moves, so PreMF is set); else the stock handler
	mov d0,(8,sp)
	mov a1,(12,sp)
	mov d1,(16,sp)
	mov mdr,d0
	mov d0,(20,sp)
	call premf_on,[],4
	cmp 0,d0
	beq 1f
	mov 262,d0
	call GETTER_W,[],4
	cmp 290,d0
	bne 1f
	mov (20,sp),d0
	mov d0,mdr
	mov (4,sp),a0
	mov (8,sp),d0
	mov (12,sp),a1
	mov (16,sp),d1
	add 24,sp
	jmp GOTO                 # ours
1:
	mov (20,sp),d0
	mov d0,mdr
	mov (4,sp),a0
	mov (8,sp),d0
	mov (12,sp),a1
	mov (16,sp),d1
	add 24,sp
	jmp INFO_STOCK
premf_str:                       # GetString 0x60bc57e0 (entered by call with [d2],8; d0 = string id; returns a0 = UTF-16)
	mov d0,d2                # our ids first, then the L6 hook (osd_name_hook), which starts with the same mov
	exthu d2
	cmp STR_LABEL,d2
	beq 1f
	cmp STR_CELL,d2
	beq 2f
	jmp OSD_NEXT
1:	mov str_label,a0
	ret [d2],8
2:	mov str_cell,a0
	ret [d2],8
	.balign 2
str_label: .string16 "Preset MF@A028@"
str_cell:  .string16 "P-MF"
	.balign 4
premf_entry: .long premf_rec + 0x40000000      # the uncached alias, as the stock entries
premf_entry2: .long premf_rec2 + 0x40000000
	.ifndef EXT_BLOCK
premf_scpl: .space 96            # the SCP AF cell's image list: the 5 stock entries (copied at load) + P-MF
premf_lvl: .space 96             # the bar screen's AF icon list (stock 0x60f02608): the same, + P-MF (image PMF_ID)
	.endif
	.balign 4
premf_rec:
	.short 0x0e, 50, 38, 8
	.long 0, ICON_SIZE, premf_bits + 0x40000000
premf_bits:
	.incbin "pmf_icon.rle"
	.balign 4
premf_rec2:
	.short 0x0e, 64, 48, 8
	.long 0, ICON2_SIZE, premf_bits2 + 0x40000000
premf_bits2:
	.incbin "pmf_thin.rle"
	.balign 4
