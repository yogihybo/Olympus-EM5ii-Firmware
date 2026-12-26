# Preset MF as an AF mode: S-AF's own values (290, 1019, 1024 = 0) plus our flag, setting 2001 = 1 (premf_get / premf_set
# keep it in the settings store; premf_on tests it). The same for the camera's second AF mode, in use with the Fn lever down
# (537, 538, 539 = 0 and 2002 = 1), with a distance of its own. "Side" below: 1 = lever up, 2 = lever down.
# PMF_FL bits: 0 / 3 = the lens was driven for side 1 / 2, 1 = the Preset MF screen's S-AF is ours to undo, 2 = it is side 2's. The P-MF icons and label under new image and string ids, and the SCP
# cell / bar-screen icon / INFO hooks.
	.equ NO_POS, 0x10000
	.text
	.global premf_dist, premf_save, premf_touch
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
	.ifdef EXT_BLOCK
	cmp CF_ICON,d1           # the Custom Features tab's icon, bright / dim (cf_icon; 0 until the menu built it)
	beq 4f
	cmp CF_ICON+1,d1
	beq 5f
	.endif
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
	.ifdef EXT_BLOCK
4:	clr d0
	bra 6f
5:	mov 4,d0
6:	mov (cf_area),a0
	cmp 0,a0
	beq 7f
	add 40,a0
	add d0,a0
7:	retf [],0
	.endif
premf_idx:                       # image item set-index 0x60cd8fa0 (call [d2,a2],12; a0 = item, d0 = index): the SCP's
	mov d0,d2                # AF cell (premf_scpl) and the bar screen's AF icon (premf_lvl) show entry 5, P-MF, while PreMF is set
	mov a0,a2
	cmp 0,a2
	beq 9f
	mov (136,a2),a0          # the item's image list: ours already, or the stock SCP one, or one of the six equal
	.ifdef EXT_BLOCK         # live-view ones. While PreMF is set the item gets our list and six entries, for good
	mov (big_ptr),a1         # (entries 0-4 are the stock ones). Ours are in the second block (ext/block.s)
	add B_SCPL,a1
	cmp a1,a0
	beq 4f
	add 96,a1                # B_LVL
	cmp a1,a0
	beq 4f
	.else
	cmp premf_scpl,a0
	beq 4f
	cmp premf_lvl,a0
	beq 4f
	.endif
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
	.ifdef EXT_BLOCK
3:	mov a1,a0
	bra 4f
2:	mov a1,a0
	add -96,a0
	.else
3:	mov premf_lvl,a0
	bra 4f
2:	mov premf_scpl,a0
	.endif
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
premf_still:                     # premf_on for stills only (setting 44 = 0, the stock test of 0x60ccd9dc; movie has its own AF mode)
	mov 44,d0
	call GETTER_W,[],4
	cmp 0,d0
	beq premf_on
	clr d0
	ret [],4
premf_touch:                     # getTouchAction's read of the AF mode in use (setting 25; 0x606e80ef, a call X,[],4): MF's 1 in
	call premf_still,[],4    # P-MF, so a tap moves the AF frame and doesn't focus, as in MF
	cmp 0,d0
	beq 1f
	mov 1,d0
	ret [],4
1:	mov 25,d0
	jmp GETTER_W
premf_on:                        # d0 = the side whose AF mode is in use and is PreMF (1 or 2), else 0; call [],4. Uses d0, d1, a0, a1
	add -4,sp                # (the getter keeps d2, d3, a2, a3). Setting 536: 0 = 290 is in use, 1 = 537
	mov 536,d0
	call GETTER_W,[],4
	cmp 0,d0
	beq 1f
	mov 1,d0
1:	inc d0
	mov d0,(4,sp)
	add FLAG_ID-1,d0         # (1 only with raw 290 or 537 = 0: premf_get)
	call GETTER_W,[],4
	cmp 0,d0
	beq 2f
	mov (4,sp),d0
2:	add 4,sp
	ret [],4
premf_word:                      # d0 = our 16 bits in property 0xe22 element 4 ("PM" + them; no tag = 0): bits 0 and 1 = the
	mov PROP_DESC,d0         # flags of side 1 and 2, bits 2-15 = side 2's distance (5 mm units; 0 = infinity). call [],4
	mov FLAG_IX,d1
	mov 0,a0
	call PROP_READ,[d2,d3],12
	mov d0,d1
	lsr 16,d1
	cmp 0x504d,d1
	beq 1f
	clr d0
1:	exthu d0
	ret [],4
premf_put:                       # element 4 := "PM" + d0. call [],4
	add 0x504d0000,d0
	mov d0,a1
	mov FLAG_IX,d1
	mov PROP_DESC,d0
	mov 0,a0
	call PROP_WRITE,[d2],28
	ret [],4
premf_dist:                      # d0 = a side -> d0 = its saved distance, 5 mm units, 0xffff = infinity or never set. call [],4
	cmp 2,d0
	beq 2f
	mov PROP_DESC,d0         # side 1: property 0xe22 element 3, "PM" + distance
	mov PROP_IX,d1
	mov 0,a0
	call PROP_READ,[d2,d3],12
	mov d0,d1
	lsr 16,d1
	cmp 0x504d,d1
	bne 8f
	exthu d0
	ret [],4
2:	call premf_word,[],4
	lsr 2,d0
	bne 9f
8:	mov 0xffff,d0
9:	ret [],4
premf_save:                      # d0 = a side, d1 = its new distance. call [d2],8
	mov d1,d2
	cmp 2,d0
	beq 2f
	mov d2,a1
	add 0x504d0000,a1
	mov PROP_DESC,d0
	mov PROP_IX,d1
	mov 0,a0
	call PROP_WRITE,[d2],28
	ret [d2],8
2:	cmp 0x3fff,d2            # 82 m and over: infinity
	bcs 3f
	clr d2
3:	asl2 d2
	call premf_word,[],4
	and 3,d0
	or d2,d0
	call premf_put,[],4
	ret [d2],8
premf_get:                       # the getter wrapper 0x602d6bcd (d0 = setting id): PreMF's flags, settings 2001 and 2002, a fourth
	mov d0,d1                # AF-group member after 290 / 1019 / 1024 and 537 / 538 / 539 (the store has neither), from
	exthu d1                 # premf_word. PreMF is S-AF's own {0, 0, 0} plus this flag, which reads 0 while 290 (537)
	cmp CF_FIRST,d1          # (Custom Features' rows, 2287-2292: block.s; only the stock Accessory Port rows read them)
	bcs 5f
	cmp CF_FIRST+6,d1
	bcc 6f
	mov d1,d0
	call cf_get,[d2,d3],12
	ret [d2,d3,a2],20
6:	cmp PK_ROW,d1            # the page Extra Look Packs: rows that only show a text (ext/packpage.s)
	bcs 5f
	cmp PK_ROW+7,d1
	bcs 0f
5:	cmp FLAG_ID,d1           # is not S-AF, so the camera's temporary MF (an Fn button; notes/45 §29) reads as MF and
	beq 2f                   # not as a mix no mode has
	cmp FLAG_ID+1,d1
	bne 1f
2:	add -(FLAG_ID-1),d1
	mov d1,d3
	call premf_word,[],4
	and d3,d0
	beq 0f
	mov 290,d0
	cmp 1,d3
	beq 3f
	mov 537,d0
3:	call GETTER_W,[],4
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
premf_set:                       # the setter 0x602d6c2e (d0 = id, d1 = value): 2001 and 2002 into premf_word's bits 0 and 1
	mov d0,d2
	exthu d2
	cmp CF_FIRST,d2          # Custom Features' pickers (block.s)
	bcs 5f
	cmp CF_FIRST+6,d2
	bcc 5f
	mov d2,d0
	call cf_set,[d2,d3],12
	ret [d2,d3,a2],20
5:	cmp FLAG_ID,d2
	beq 2f
	cmp FLAG_ID+1,d2
	bne 1f
2:	add -(FLAG_ID-1),d2
	mov d1,d3
	cmp 0,d3
	bne 3f
	movhu (0x615f7be0),d0    # a clear counts only from a chooser: the AF bar (panel 190), the SCP (27) or a menu (211
	cmp 190,d0               # and up; our screen's enter runs while the bar is up). Elsewhere it is the camera rewriting
	beq 3f                   # the group as MF (a live-view half-press, the return from playback: notes/45 §29), and
	cmp 27,d0                # P-MF's own values are MF's, so the flag stays
	beq 3f
	cmp 211,d0
	bcc 3f
	ret [d2,d3,a2],20
3:	call premf_word,[],4
	or d2,d0
	cmp 0,d3
	bne 4f
	xor d2,d0
4:	call premf_put,[],4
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
	call premf_still,[],4    # on the preset; the mode byte stays S-AF, so the focus ring is off. On the Preset MF screen P-MF's
                                 # flag is off: AF runs.
	cmp 0,d0
	beq 1f
	mov (0xa1c1ce60),a0
	mov 1,d0
	movbu d0,(5,a0)
	movbu (56,a0),d1         # byte 56 is what started the half-press. 4, the touch shutter, runs AF in S-AF whatever byte 5
	cmp 4,d1                 # says (0x60472abe); as 1, the shutter button, it is held too. release_ready_start stores it before
	bne 1f                   # this copy and reads it after
	movbu d0,(56,a0)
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
	.ifdef EXT_BLOCK
	mov (b2_msg),a0          # the second block's turn (ext/block2.s), if there is one
	cmp 0,a0
	beq 1f
	calls (a0)
1:
	.endif
	jmp PREMF_HOOK
premf_tick:                      # Step 6, the drive (notes/45 §6): on every GUI message, in live view (panel 10; the AF bar
	mov d0,(8,sp)            # applies the cursor's mode as it moves, so not there) with the still AF mode in use
	mov d1,(12,sp)           # (setting 44 = 0; movie has its own): when PreMF is set and an electronic lens is on,
	mov a0,(16,sp)           # drive it once to that side's distance. The driven bits fall to 0 when either goes, or on
	mov a1,(20,sp)           # leaving the Preset MF screen, so selecting PreMF, the Fn lever, a lens attach, power-on (they start
	mov mdr,d0               # at 0) and OK / MENU on the screen each drive once. Keeps every register.
	mov d0,(24,sp)           # Never while a drive is unanswered, nor with a lens that isn't ready (collapsed), nor once the
                                 # lens has gone 8 times since P-MF was last off: every request takes slots of the pool that the
                                 # camera's own lens commands, AF too, share (notes/45 §36)
	.ifdef EXT_BLOCK
	call ext_attach,[],0     # (the feature block: the two table pointers in RAM)
	.endif
	movhu (0x615f7be0),d0
	cmp 10,d0
	bne 9f
	call premf_still,[],4
	cmp 0,d0
	beq 8f
	mov d0,d2
	clr d0
	call LENS_INFO,[d2],8
	cmp 0,a0
	bne 3f
	clr d0                   # no lens: the next one gets its distance by command again, and no correction
	movbu d0,(premf_by)
	movhu d0,(premf_k)
	bra 7f
3:	mov a0,a2                # the lens record
	call LENS_STAT,[d2,a2],12 # bit 0 = not ready
	btst 1,d0
	bne 7f
	mov 1,d3                 # this side's driven bit
	cmp 1,d2
	beq 1f
	mov 8,d3
1:	movhu (premf_lost),d0    # a drive unanswered (0x100 up), or the lens lost too often
	cmp 8,d0
	bcc 9f
	mov d2,d0
	call premf_dist,[],4
	mov d0,d2
	mov a2,a0
	call premf_target,[d2,d3,a2,a3],24
	mov d0,a3                # (a3 comes back at the ret)
	movbu (premf_by),d0      # by motor position only for a lens that doesn't answer DST_ABS, and the Panasonic 12-32, known
	cmp 0,d0                 # for that (identity 02 00 20 10; model 0x14 too, the number may be decimal). The others find the
	bne 3f                   # distance better by themselves: the table put a 20 mm 4.75 m for 10 m (notes/45 §40)
	movbu (576,a2),d0
	cmp 2,d0
	bne 4f
	movbu (579,a2),d0
	cmp 0x10,d0
	bne 4f
	movbu (578,a2),d0
	cmp 0x20,d0
	beq 3f
	cmp 0x14,d0
	beq 3f
4:	mov NO_POS,a3
3:
	movbu (PMF_FL),d0
	and d3,d0
	bne 5f
	movbu d0,(premf_fixn)    # (0) a new drive: the correction may look again
	bra 2f
5:	cmp NO_POS,a3            # driven: again only when the position has changed, as it does with the zoom. 3 steps or
	beq 9f                   # less don't count. Without a table the lens keeps the distance itself
	call premf_fix,[d2,d3,a2,a3],24
	cmp 0,d0                 # the lens says it landed elsewhere: the position again, with the corrected table
	beq 5f
	mov d2,d0
	mov a2,a0
	call premf_target,[d2,d3,a2,a3],24
	mov d0,a3
5:	mov a3,d1
	movhu (premf_last),d0
	exth d0
	sub d0,d1
	add 3,d1
	cmp 6,d1
	bls 9f
2:	mov d2,d0
	mov a3,d1
	call premf_drive,[d2,d3,a2,a3],24
	cmp 0,d0                 # no request free: the next message tries again
	beq 9f
	mov a3,d0
	movhu d0,(premf_last)
	bclr 9,(PMF_FL)
	mov PMF_FL,a0
	bset d3,(a0)
	bra 9f
7:	btst 9,(PMF_FL)          # the lens has gone after a drive: count it
	beq 9f
	movbu (premf_lost),d0
	inc d0
	bra 6f
8:	clr d0
6:	movbu d0,(premf_lost)
	bclr 9,(PMF_FL)
9:	mov (24,sp),d0
	mov d0,mdr
	mov (8,sp),d0
	mov (12,sp),d1
	mov (16,sp),a0
	mov (20,sp),a1
	ret [d2,d3,a2,a3],44
premf_target:                    # d0 = distance in 5 mm units (0xffff = infinity), a0 = the lens record -> d0 = its focus motor position,
	mov d0,d2                # or NO_POS without a usable table. Record + 22: six u16, infinity and then evenly spaced in
	mov a0,a2                # 1 / distance up to the nearest focus (record + 654 + 16 x zoom step, mm), for the zoom as it
	clr d0                   # is (notes/45 §37). Straight lines between them: x = 5 x nearest / distance = nearest / units.
	call LENS_NATIVE,[],4    # (the lenses the camera's own code reads this table for.) call [d2,d3,a2,a3],24
	exthu d0
	cmp 0,d0
	beq 9f
	movbu (8,a2),d0
	asl 4,d0
	mov a2,a0
	add d0,a0
	movhu (654,a0),d3
	cmp 0,d3
	beq 9f
	movhu (premf_k),d0       # the correction premf_fix found, x 1/1024 (0 = none)
	cmp 0,d0
	beq 3f
	mul d0,d3
	lsr 10,d3
3:	mov a2,a3
	add 22,a3
	movhu (a3),d1
	exth d1
	movhu (2,a3),d0
	exth d0
	cmp d1,d0
	ble 9f
	movhu (8,a3),d1
	exth d1
	movhu (10,a3),d0
	exth d0
	cmp d1,d0
	ble 9f
	cmp 0xffff,d2
	beq 1f
	cmp 0,d2
	beq 1f
	clr d1
	mov d1,mdr
	mov d3,d0
	divu d2,d0
	cmp 5,d0
	bcc 2f
	mov mdr,d3               # the rest
	add d0,d0
	add d0,a3
	movhu (a3),d1
	exth d1
	movhu (2,a3),d0
	exth d0
	sub d1,d0
	mul d3,d0
	ext d0
	div d2,d0
	add d1,d0
	ret [d2,d3,a2,a3],24
2:	add 10,a3                # at or inside the nearest focus: there
1:	movhu (a3),d0
	exth d0
	ret [d2,d3,a2,a3],24
9:	mov NO_POS,d0
	ret [d2,d3,a2,a3],24
premf_fix:                       # d2 = distance (5 mm units), a2 = the lens record, a3 = the position driven to -> d0 = 1 when the
	movbu (8,a2),d0          # correction changed. Once the lens has got there (record + 38 within 3 steps), compare the distance
	movbu (premf_kz),d1      # it reports (record + 12, mm; what the bar shows) with the one set. More than 1/16 off: scale the
	cmp d1,d0                # nearest focus premf_target uses by reported / set. The Panasonic 12-32 at 12 mm lands 1.5 x too
	beq 1f                   # far with the table as it is (notes/45 §45). At most twice per drive and zoom step, between x 1/2
	movbu d0,(premf_kz)      # and x 2. Not for infinity or the nearest end, which the table holds as they are
	clr d0
	movbu d0,(premf_fixn)
1:	movbu (premf_fixn),d0
	cmp 2,d0
	bcc 9f
	cmp 0xffff,d2
	beq 9f
	cmp 0,d2
	beq 9f
	movhu (32,a2),d0
	exth d0
	cmp a3,d0
	beq 9f
	movhu (38,a2),d0
	exth d0
	movhu (premf_last),d1
	exth d1
	sub d1,d0
	add 3,d0
	cmp 6,d0
	bhi 9f
	mov (12,a2),d3           # reported, mm
	cmp 0,d3
	beq 9f
	cmp 0xfffe,d3
	bhi 9f
	mov d2,d1                # set, mm
	asl2 d1
	add d2,d1
	mov d3,d0
	sub d1,d0
	bcc 2f
	mov d1,d0
	sub d3,d0
2:	asl 4,d0
	cmp d1,d0
	bls 9f
	movbu (premf_fixn),d0
	inc d0
	movbu d0,(premf_fixn)
	movhu (premf_k),d0
	cmp 0,d0
	bne 3f
	mov 1024,d0
3:	mul d3,d0
	clr d2
	mov d2,mdr
	divu d1,d0
	cmp 512,d0
	bcc 4f
	mov 512,d0
4:	cmp 2048,d0
	bls 5f
	mov 2048,d0
5:	movhu d0,(premf_k)
	mov 1,d0
	ret [d2,d3,a2,a3],24
9:	clr d0
	ret [d2,d3,a2,a3],24
premf_go:                        # d1 = the position: autofocus's own move (0x60452680; notes/45 §37), command 0x60 with action 3. d0
	mov d1,d3                # and the frame as premf_drive, which jumps here
	call LENS_POLL,[d2],8    # only while live view polls the lens, as the camera's own senders check: otherwise nothing
	extbu d0                 # works the queue it goes to, and no answer ever comes (notes/45 §40). The next message tries again
	cmp 0,d0
	beq 0f
	mov 148,d0
	call LENS_ALLOC,[d2,d3,a2],28
	cmp 0,a0
	beq 0f
	mov a0,a2
	mov 37,d1
	clr d0
1:	mov d0,(a0)
	inc4 a0
	add -1,d1
	bne 1b
	mov premf_done,d0
	mov d0,(4,a2)
	mov 0x60,d0
	movhu d0,(16,a2)
	mov 0xffff,d0            # exposure delay: the camera's own value
	movhu d0,(26,a2)
	mov 254,d0               # aperture: as it is
	movbu d0,(25,a2)
	movhu d3,(40,a2)
	mov 3,d0
	movhu d0,(12,a2)
	movbu d0,(24,a2)         # LENS_FCS_ACT_MODE_ABS
	mov 1,d0
	movbu d0,(premf_busy)    # (1) a position
	mov a2,a0
	call LENS_ACT,[d2,d3,a2],24
	exthu d0
	cmp 0,d0
	beq 2f
	mov a2,a0                # not taken (lens power off): no callback comes
	mov premf_done,a1
	calls (a1)
0:	clr d0
	ret [d2,d3,a2,a3],24
2:	mov 1,d0
	ret [d2,d3,a2,a3],24
premf_drive:                     # d1 = motor position: premf_go. NO_POS: by distance,
	cmp NO_POS,d1
	bne premf_go
                                 # d0 = distance in 5 mm units (0xffff = infinity): one async DST_ABS request, posted as the
	mov d0,d2                # U_SHELL `lens focus` handler 0x60155b40 does (notes/45 §8, §22): alloc(96), {callback,
	mov -1,d3                # 0, u16 3, u32 mm}, post; mm = units x 5, or -1 for infinity. d0 = 1 when posted,
	cmp 0xffff,d2            # else 0. call [d2,d3,a2,a3],24. The GUI task never waits.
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
	movbu d0,(premf_busy)    # (3) until premf_done; before the post, which the lens task may answer at once
	call LENS_POST,[a2,a3],12
	mov 1,d0
	ret [d2,d3,a2,a3],24
0:	clr d0
	ret [d2,d3,a2,a3],24
premf_done:                      # the request's callback (the done-handler calls it with calls, a0 = the request, also for a
	add -8,sp                # refused or failed command): free it
	exthu d0
	cmp 0x6c20,d0            # the lens never answered DST_ABS: by position from here on, and at the next message
	bne 1f
	movbu (premf_busy),d0
	cmp 3,d0
	bne 1f
	movbu d0,(premf_by)
	mov 0x8000,d0
	movhu d0,(premf_last)
1:	clr d0
	movbu d0,(premf_busy)
	call LENS_FREE,[d2,d3],20
	add 8,sp
	rets
	.balign 2
premf_lost: .byte 0              # times the lens has gone after a drive since P-MF was last off
premf_busy: .byte 0              # a drive is unanswered. Read with premf_lost as one halfword
premf_last: .short 0             # the position last driven to
premf_by: .byte 0                # this lens is driven by position: it didn't answer DST_ABS
premf_fixn: .byte 0              # corrections since the last drive or zoom step (premf_fix)
premf_kz: .byte 0                # the zoom step they were for
	.balign 2
premf_k: .short 0                # the correction to the nearest focus, x 1/1024 (0 = none)
	.balign 2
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
	.ifdef EXT_BLOCK
	cmp 1270,d2              # the look's name (packs.s)
	beq 3f
	cmp 2323,d2
	beq 3f
	.endif
	jmp OSD_NEXT
	.ifdef EXT_BLOCK
3:	mov (b2_str),a0
	cmp 0,a0
	beq 4f
	jmp (a0)
4:	jmp OSD_NEXT
	.endif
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
