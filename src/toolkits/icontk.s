;;; ============================================================
;;; Icon ToolKit
;;; ============================================================

.scope icontk
        ITKEntry := *

;;; ============================================================
;;; Zero Page usage (saved/restored around calls)

        zp_start := $06
        kMaxZPAddress = $50
        kMaxCommandDataSize = 11

PARAM_BLOCK, zp_start
;;; Initially points at the call site, then at passed params
params_addr     .addr

;;; Copy of the passed params
command_data    .res    kMaxCommandDataSize

;;; Other ZP usage
generic_ptr     .addr

icon_ptr        .addr           ; Set by `SetIconPtr`, used everywhere
res_ptr         .addr           ; Set by `CalcIconRects`

poly_coords     .tag    MGTK::Point ; used in `DragHighlighted`
last_coords     .tag    MGTK::Point ; used in `DragHighlighted`

clip_coords     .tag    MGTK::Point ; Used for clipped drawing
clip_bounds     .tag    MGTK::Rect  ; Used for clipped drawing

bitmap_rect     .tag    MGTK::Rect  ; populated by `CalcIconRects`
label_rect      .tag    MGTK::Rect  ; populated by `CalcIconRects`
bounding_rect   .tag    MGTK::Rect  ; populated by `CalcIconBoundingRect`
rename_rect     .tag    MGTK::Rect  ; populated by `CalcIconRects`

;;; For size calculation, not actually used
zp_end          .byte
END_PARAM_BLOCK

        .assert zp_end <= kMaxZPAddress, error, "too big"
        kBytesToSave = zp_end - zp_start

;;; ============================================================

        .assert ITKEntry = Dispatch, error, "dispatch addr"
.proc Dispatch
        ;; Adjust stack/stash
        pla
        sta     params_lo
        clc
        adc     #<3
        tax
        pla
        sta     params_hi
        adc     #>3
        phax

        ;; Save ZP
        PUSH_BYTES kBytesToSave, zp_start

        ;; Point `params_addr` at the call site
        params_lo := *+1
        lda     #SELF_MODIFIED_BYTE
        sta     params_addr
        params_hi := *+1
        lda     #SELF_MODIFIED_BYTE
        sta     params_addr+1

        ;; Grab command number
        ldy     #1              ; Note: rts address is off-by-one
        lda     (params_addr),y
        tax
        copylohi jump_table_lo,x, jump_table_hi,x, dispatch

        ;; Point `params_addr` at actual params
        iny
        lda     (params_addr),y
        tax
        iny
        lda     (params_addr),y
        sta     params_addr+1
        stx     params_addr

.ifdef DEBUG
        ;; Bad if param block overlaps our zero page usage
    IF u16 params_addr < #zp_end
        brk
    END_IF
.endif ; DEBUG

        ;; Copy param data to `command_data`
        ldy     #kMaxCommandDataSize-1
:       copy8   (params_addr),y, command_data,y
        dey
        bpl     :-

        ;; Invoke the command
        dispatch := *+1
        jsr     SELF_MODIFIED
        tay                     ; A = result

        ;; Restore ZP
        POP_BYTES kBytesToSave, zp_start

        tya                     ; A = result
        rts

jump_table_lo:
        .lobytes   InitToolKitImpl
        .lobytes   AllocIconImpl
        .lobytes   HighlightIconImpl
        .lobytes   DrawIconRawImpl
        .lobytes   FreeIconImpl
        .lobytes   FreeAllImpl
        .lobytes   FindIconImpl
        .lobytes   DragHighlightedImpl
        .lobytes   UnhighlightIconImpl
        .lobytes   DrawAllImpl
        .lobytes   IconInRectImpl
        .lobytes   EraseIconImpl
        .lobytes   GetIconBoundsImpl
        .lobytes   DrawIconImpl
        .lobytes   GetIconEntryImpl
        .lobytes   GetRenameRectImpl
        .lobytes   GetBitmapRectImpl
        .lobytes   OffsetAllImpl
        .lobytes   GetAllBoundsImpl
        .lobytes   HighlightAllImpl
        .lobytes   UnhighlightAllImpl
        .lobytes   DimIconImpl
        .lobytes   UndimIconImpl

jump_table_hi:
        .hibytes   InitToolKitImpl
        .hibytes   AllocIconImpl
        .hibytes   HighlightIconImpl
        .hibytes   DrawIconRawImpl
        .hibytes   FreeIconImpl
        .hibytes   FreeAllImpl
        .hibytes   FindIconImpl
        .hibytes   DragHighlightedImpl
        .hibytes   UnhighlightIconImpl
        .hibytes   DrawAllImpl
        .hibytes   IconInRectImpl
        .hibytes   EraseIconImpl
        .hibytes   GetIconBoundsImpl
        .hibytes   DrawIconImpl
        .hibytes   GetIconEntryImpl
        .hibytes   GetRenameRectImpl
        .hibytes   GetBitmapRectImpl
        .hibytes   OffsetAllImpl
        .hibytes   GetAllBoundsImpl
        .hibytes   HighlightAllImpl
        .hibytes   UnhighlightAllImpl
        .hibytes   DimIconImpl
        .hibytes   UndimIconImpl

        ASSERT_EQUALS *-jump_table_hi, jump_table_hi-jump_table_lo
.endproc ; Dispatch

;;; ============================================================

kPolySize = 8

.params poly
num_vertices:   .byte   kPolySize
lastpoly:       .byte   0       ; 0 = last poly
vertices:
        DEFINE_POINT v0, 0, 0
        DEFINE_POINT v1, 0, 0
        DEFINE_POINT v2, 0, 0
        DEFINE_POINT v3, 0, 0
        DEFINE_POINT v4, 0, 0
        DEFINE_POINT v5, 0, 0
        DEFINE_POINT v6, 0, 0
        DEFINE_POINT v7, 0, 0
.endparams

;;; ============================================================

.params icon_paintbits_params
        DEFINE_POINT viewloc, 0, 0
mapbits:        .addr   0
mapwidth:       .byte   0
reserved:       .byte   0
        DEFINE_RECT maprect, 0, 0, 0, 0
        REF_MAPINFO_MEMBERS
.endparams

.params mask_paintbits_params
        DEFINE_POINT viewloc, 0, 0
mapbits:        .addr   0
mapwidth:       .byte   0
reserved:       .byte   0
        DEFINE_RECT maprect, 0, 0, 0, 0
        REF_MAPINFO_MEMBERS
.endparams

.params stringwidth_params
stringptr:      .addr   label_buffer
result:         .word   0
.endparams
settextbg_params    := stringwidth_params::result + 1 ; re-used

settextbg_white:
        .byte   MGTK::textbg_white

label_buffer:
        .res    1 + 15 + 2, 0 ; length byte + `kMaxIconNameLength` + leading/trailing spaces

white_pattern:
        .byte   %11111111
        .byte   %11111111
        .byte   %11111111
        .byte   %11111111
        .byte   %11111111
        .byte   %11111111
        .byte   %11111111
        .byte   %11111111

dark_pattern:
        .byte   %00010001
        .byte   %01000100
        .byte   %00010001
        .byte   %01000100
        .byte   %00010001
        .byte   %01000100
        .byte   %00010001
        .byte   %01000100

penOR:  .byte   MGTK::penOR
penXOR: .byte   MGTK::penXOR
penBIC: .byte   MGTK::penBIC

;;; ============================================================

;;; Used by `DrawAllImpl` and `EraseIconCommon` (which are not
;;; mutually re-entrant)
.params icon_in_rect_params
icon:   .byte   0
rect:   .tag    MGTK::Rect
.endparams

;;; ============================================================
;;; Icon (i.e. file, volume) details

num_icons:  .byte   0
icon_list:  .res    (::kMaxIconCount+1), 0   ; list of allocated icons (index 0 not used)

icon_ptrs_low:  .res    (::kMaxIconCount+1), 0 ; addresses of icon details (index 0 not used)
icon_ptrs_high: .res    (::kMaxIconCount+1), 0 ; addresses of icon details (index 0 not used)

;;; Input: A = icon number
;;; Output: `icon_ptr` = A,X = address of IconEntry
.proc SetIconPtr
        tay
        ldx     icon_ptrs_high,y
        lda     icon_ptrs_low,y
        stax    icon_ptr
        rts
.endproc ; SetIconPtr


;;; ============================================================
;;; Initialization parameters passed by client

;;; Vertical offset within windows
header_height:  .byte   0

;;; Polygon holding the composite outlines of all icons being dragged.
;;; Re-use the "save area" ($800-$1AFF) since menus won't show during
;;; this operation.
polybuf_addr:           .addr   0
max_draggable_icons:    .byte   0

;;; Mapping of `IconEntry::type` to `IconResource`
typemap_large_addr:     .addr   0 ; large icons
typemap_small_addr:     .addr   0 ; small icons

;;; ============================================================

.params peekevent_params
kind:   .byte   0               ; spills into next block
.endparams

;;; `findwindow_params::window_id` is used as first part of
;;; GetWinPtr params structure including `window_ptr`.
.params findwindow_params
mousex:         .word   0
mousey:         .word   0
which_area:     .byte   0
window_id:      .byte   0
.endparams
window_ptr:     .word   0       ; do not move this; see above
        ASSERT_EQUALS window_ptr, findwindow_params::window_id + 1, "struct moved"

.params findcontrol_params
mousex:         .word   0
mousey:         .word   0
which_ctl:      .byte   0
which_part:     .byte   0
window_id:      .byte   0       ; For FindControlEx
.endparams

;;; GrafPort used to draw icon outlines during drag. Set up with the
;;; correct pen and pattern. Does not include the menu bar area.
.params drag_outline_grafport
viewloc:        .word   0, kMenuBarHeight
mapbits:        .addr   MGTK::screen_mapbits
mapwidth:       .byte   MGTK::screen_mapwidth
reserved:       .byte   0
maprect:        .word   0, kMenuBarHeight, kScreenWidth-1, kScreenHeight-1
pattern:        .byte   %01010101
                .byte   %10101010
                .byte   %01010101
                .byte   %10101010
                .byte   %01010101
                .byte   %10101010
                .byte   %01010101
                .byte   %10101010
colormasks:     .byte   MGTK::colormask_and, MGTK::colormask_or
penloc:         .word   0, 0
penwidth:       .byte   1
penheight:      .byte   1
penmode:        .byte   MGTK::penXOR
textback:       .byte   MGTK::textbg_black
textfont:       .addr   0
        REF_GRAFPORT_MEMBERS
.endparams
        ASSERT_EQUALS .sizeof(drag_outline_grafport), .sizeof(MGTK::GrafPort)
desktop_bounds := drag_outline_grafport::maprect


.params getwinport_params
window_id:      .byte   0
a_grafport:     .addr   icon_grafport
.endparams

icon_grafport:  .tag    MGTK::GrafPort

;;; ============================================================
;;; InitToolKit

.proc InitToolKitImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
headersize      .byte
a_polybuf       .addr
bufsize         .word
a_large_typemap .addr
a_small_typemap .addr
a_heap          .addr
END_PARAM_BLOCK

        copy8   params::headersize, header_height
        copy16  params::a_polybuf, polybuf_addr
        copy16  params::a_large_typemap, typemap_large_addr
        copy16  params::a_small_typemap, typemap_small_addr

        ;; --------------------------------------------------
        ;; Populate `icon_ptrs_low/high` table

        table_ptr := params::a_heap
        ldx     #1
    DO
        ;; Populate table entry
        copy8   table_ptr, icon_ptrs_low,x
        copy8   table_ptr+1, icon_ptrs_high,x

        ;; Next entry
        add16_8 table_ptr, #.sizeof(IconEntry)
    WHILE inx : X <> #kMaxIconCount+1 ; allow up to the maximum

        ;; --------------------------------------------------
        ;; MaxDraggableItems = BufferSize / kIconPolySize

        bufsize := params::bufsize
        ldy     #0
    DO
        sub16_8 bufsize, #kIconPolySize
        bit     bufsize+1
        BREAK_IF NS
    WHILE iny : NOT_ZERO              ; always
        sty     max_draggable_icons

        rts

.endproc ; InitToolKitImpl

;;; ============================================================
;;; AllocIcon

.proc AllocIconImpl
.struct AllocIconParams
        icon    .byte           ; out
        entry   .addr           ; out
.endstruct

        jsr     AllocateIcon
        ldy     #AllocIconParams::icon
        sta     (params_addr),y

        ;; Add it to `icon_list`
        ldx     num_icons
        sta     icon_list,x
        inc     num_icons

        ;; Grab the `IconEntry`, to return it and update it
        jsr     SetIconPtr
        ldy     #AllocIconParams::entry
        sta     (params_addr),y
        txa
        iny
        sta     (params_addr),y

        ;; Initialize IconEntry::flags/state
        lda     #0
        ;; ldy     #IconEntry::flags
        ASSERT_EQUALS IconEntry::flags, 0
        tay
        sta     (icon_ptr),y
        ASSERT_EQUALS IconEntry::win_state, 1
        iny
        sta     (icon_ptr),y

        rts
.endproc ; AllocIconImpl

;;; ============================================================
;;; Tests if the passed icon id is in `icon_list`
;;; Inputs: A = icon id
;;; Outputs: Z=1 if found (and X = index), Z=0 otherwise
;;; A is unmodified, X is trashed
.ifdef DEBUG
.proc IsInIconList
        ldx     num_icons
:       dex
        bmi     done            ; X=#$FF, Z=0
        cmp     icon_list,x
        bne     :-              ; not found

done:   rts
.endproc ; IsInIconList
.endif

;;; ============================================================
;;; HighlightIcon

.proc HighlightIconImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte
END_PARAM_BLOCK

        ;; Pointer to IconEntry
        lda     params::icon
        pha                     ; A = icon

        ;; Mark highlighted
        jsr     GetIconState    ; A = state, sets `icon_ptr` too
        ora     #kIconEntryStateHighlighted
        sta     (icon_ptr),y

        pla                     ; A = icon
        bne     MaybeMoveIconToTop ; always
.endproc ; HighlightIconImpl

;;; ============================================================
;;; HighlightAll / UnhighlightAll

.proc HighlightAllImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
window_id       .byte
END_PARAM_BLOCK

        ldx     num_icons
        dex
    DO
        txa
        pha

        CALL    GetIconWin, A=icon_list,x ; A = window_id
      IF A = params::window_id
        ldy     #IconEntry::win_state
        ora     #kIconEntryStateHighlighted
        sta     (icon_ptr),y
      END_IF

        pla
        tax
    WHILE dex : POS
        rts
.endproc ; HighlightAllImpl

;;; ============================================================
;;; UnhighlightAll

.proc UnhighlightAllImpl
        ldx     num_icons
        dex
    DO
        txa
        pha

        CALL    GetIconState, A=icon_list,x
        and     #AS_BYTE{~kIconEntryStateHighlighted}
        sta     (icon_ptr),y

        pla
        tax
    WHILE dex : POS
        rts
.endproc ; UnhighlightAllImpl

;;; ============================================================
;;; DimIcon

.proc DimIconImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte
END_PARAM_BLOCK

        ;; Pointer to IconEntry
        lda     params::icon
        pha                     ; A = icon

        ;; Mark dimmed
        jsr     GetIconState    ; A = state, sets `icon_ptr` too
        ora     #kIconEntryStateDimmed
        sta     (icon_ptr),y

        pla                        ; A = icon
        bne     MaybeMoveIconToTop ; always
.endproc ; DimIconImpl

;;; ============================================================
;;; UndimIcon

.proc UndimIconImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte
END_PARAM_BLOCK

        ;; Pointer to IconEntry
        lda     params::icon
        pha                     ; A = icon

        ;; Mark not dimmed
        jsr     GetIconState    ; A = state, sets `icon_ptr` too
        and     #AS_BYTE{~kIconEntryStateDimmed}
        sta     (icon_ptr),y

        pla                        ; A = icon
        bne     MaybeMoveIconToTop ; always
.endproc ; UndimIconImpl

;;; ============================================================
;;; FreeIcon

.proc FreeIconImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte
END_PARAM_BLOCK

        lda     params::icon

.ifdef DEBUG
        ;; Is it in `icon_list`?
        jsr     IsInIconList
        IF NOT_ZERO \
          RETURN A=#1            ; Not found
.endif ; DEBUG

        jsr     FreeIconCommon  ; A = icon id
        RETURN  A=#0
.endproc ; FreeIconImpl

;;; ============================================================
;;; Remove the icon
;;; Inputs: A = icon id

.proc FreeIconCommon
        ;; Remove it
        jsr     RemoveIconFromList ; returns A unchanged
        dec     num_icons

        ;; Mark it as free
        jmp     FreeIcon
.endproc ; FreeIconCommon

;;; ============================================================

;;; Remove icon from `icon_list` and compact list, but don't
;;; modify `num_icons`; the last entry of the list will be garbage.
;;; Input: A = icon
;;; Output: A unchanged, X = `num_icons`
;;; Assert: icon is in `icon_list`
.proc RemoveIconFromList
        pha                     ; A = icon

        ;; Find index
        ldx     num_icons
    DO
        dex
    WHILE A <> icon_list,x

        ;; Shift items down
    DO
        copy8   icon_list+1,x, icon_list,x
    WHILE inx : X <> num_icons

        pla                     ; A = icon
        rts
.endproc ; RemoveIconFromList

;;; ============================================================

;;; Move icon to end of `icon_list`, i.e. top of z-order, unless
;;; it has `kIconEntryFlagsFixed`.
;;; Input: A = icon
;;; Scrambles: `icon_ptr`
;;; Assert: icon is in `icon_list`
.proc MaybeMoveIconToTop
        pha                     ; A = icon
        jsr     GetIconFlags
        and     #kIconEntryFlagsFixed
    IF NOT_ZERO
        pla                     ; discard
        rts
    END_IF

        pla                     ; A = icon
        jsr     RemoveIconFromList ; returns with A unchanged, X = `num_icons`
        sta     icon_list-1,x
        rts
.endproc ; MaybeMoveIconToTop

;;; ============================================================
;;; EraseIcon

.proc EraseIconImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte
END_PARAM_BLOCK

        ;; Pointer to IconEntry
        TAIL_CALL EraseIconCommon, A=params::icon, X=#$80, C=1 ; X = do clip, C = do redraw
.endproc ; EraseIconImpl

;;; ============================================================
;;; FreeAll

.proc FreeAllImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
window_id       .byte
END_PARAM_BLOCK

        ldx     num_icons
        dex
    DO
        txa
        pha

        CALL    GetIconWin, A=icon_list,x ; A = window_id
      IF A = params::window_id
        pla
        pha
        tax
        CALL    FreeIconCommon, A=icon_list,x  ; A = icon id
      END_IF

        pla
        tax
    WHILE dex : POS
        rts
.endproc ; FreeAllImpl

;;; ============================================================
;;; FindIcon

.proc FindIconImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
coords          .tag MGTK::Point
result          .byte           ; out
window_id       .byte
END_PARAM_BLOCK

        MGTK_CALL MGTK::MoveTo, params::coords

        ldx     num_icons
    IF NOT_ZERO

      DO
        dex
        txa
        pha

        ;; Check the icon
        CALL    GetIconWin, A=icon_list,x ; A = window_id, sets `icon_ptr` too

        ;; Matching window?
       IF A = params::window_id
        ;; In poly?
        jsr     CalcIconPoly    ; requires `icon_ptr` set
        MGTK_CALL MGTK::InRect, bounding_rect
        IF NOT_ZERO
        MGTK_CALL MGTK::InPoly, poly
        bne     inside          ; yes!
        END_IF
       END_IF

        ;; Nope, next
        pla
        tax
      WHILE NOT_ZERO
    END_IF

        ;; Nothing found
        lda     #0
        beq     finish          ; always

        ;; Found one!
inside: pla
        tax
        lda     icon_list,x

finish:
        ldy     #params::result - params
        sta     (params_addr),y
        rts
.endproc ; FindIconImpl

;;; ============================================================
;;; DragHighlighted

.proc DragHighlightedImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte                   ; in/out
coords  .tag    MGTK::Point

;;; local variables on ZP:
headery .word
END_PARAM_BLOCK

        initial_coords := params::coords

        poly_dx := poly_coords + MGTK::Point::xcoord
        poly_dy := poly_coords + MGTK::Point::ycoord

        ;; Copy initial coords to `last_coords`
        COPY_STRUCT MGTK::Point, initial_coords, last_coords

        lda     #0
        sta     highlight_icon_id
        sta     move_only_flag

;;; Determine if it's a drag or just a click
.scope _DragDetectImpl

peek:   MGTK_CALL MGTK::PeekEvent, peekevent_params
    IF u8 peekevent_params::kind <> #MGTK::EventKind::drag
        TAIL_CALL exit_with_a, A=#IconTK::kDragResultNotADrag
    END_IF

        kDragDelta = 5

        ;; Compute mouse delta
        ldx     #2              ; loop over dimensions
    DO
        lda     findwindow_params,x
        sec
        sbc     z:last_coords,x
        tay
        lda     findwindow_params+1,x
        sbc     z:last_coords+1,x
      IF NEG
        cpy     #AS_BYTE{-kDragDelta}
        bcc     is_drag         ; above threshold, so drag
        CONTINUE_IF CS          ; always
      END_IF
        cpy     #kDragDelta     ; above threshold, so drag
        bcs     is_drag

    WHILE dex : dex : POS
        bmi     peek            ; always
.endscope ; _DragDetectImpl

        ;; --------------------------------------------------
        ;; Meets the threshold - it is a drag, not just a click.
is_drag:

        ;; Count number of highlighted icons
        copy8   #0, highlight_count

        INVOKE_WITH_LAMBDA _IterateHighlightedIcons
        ;; Count this one, and remember as potentially last
        inc     highlight_count
        sta     last_highlighted_icon

        ;; Also check if Trash, and set flag appropriately
        jsr     GetIconFlags
        and     #kIconEntryFlagsNotDropSource
    IF NOT_ZERO
        copy8   #$80, move_only_flag
    END_IF
        rts
        END_OF_LAMBDA

        ;; Assert: there are highlighted icons

        ;; Make sure there's room
        IF u8 highlight_count > max_draggable_icons JUMP exit_canceled

        CALL    GetIconWin, A=last_highlighted_icon
        sta     source_window_id

        ;; --------------------------------------------------
        ;; Build drag polygon

        poly_ptr := generic_ptr
        copy16  polybuf_addr, poly_ptr
        copy8   #$80, poly::lastpoly  ; more to follow

        INVOKE_WITH_LAMBDA _IterateHighlightedIcons

        jsr     CalcIconPoly    ; sets `res_ptr`

        ;; Copy poly into place
        ldy     #kIconPolySize-1
    DO
        copy8   poly,y, (poly_ptr),y
    WHILE dey : POS

        add16_8 poly_ptr, #kIconPolySize
        rts
        END_OF_LAMBDA

        ;; Mark last icon
        sub16_8 poly_ptr, #kIconPolySize
        ldy     #1              ; MGTK Polygon "not last" flag
        copy8   #0, (poly_ptr),y ; last polygon

        copy8   #0, poly::lastpoly ; restore default

        ;; --------------------------------------------------

        jsr     _XDrawOutline
    REPEAT
        MGTK_CALL MGTK::PeekEvent, peekevent_params
      IF u8 peekevent_params::kind <> #MGTK::EventKind::drag
        jmp     not_drag
      END_IF

        ;; Escape key? (MGTK doesn't process keys during drag)
      IF u8 KBD = #CHAR_ESCAPE | $80
        bit     KBDSTRB         ; consume the keypress
        copy8   #MGTK::EventKind::key_down, peekevent_params::kind
        jmp     not_drag
      END_IF

        ;; Coords changed?
        ldx     #.sizeof(MGTK::Point)-1
      DO
        IF u8 findwindow_params,x <> last_coords,x GOTO moved
      WHILE dex : POS
        REDO_IF NEG             ; always

        ;; --------------------------------------------------
        ;; Mouse moved - check for (un)highlighting, and
        ;; update the drag outline.
moved:
        jsr     _XDrawOutline

        ;; Check for highlighting changes
        bit     move_only_flag      ; not drop-able, so skip if in selection
        bmi     update_poly

        jsr     _FindIconValidateWindow
        cmp     highlight_icon_id
        beq     update_poly     ; no change

        ;; No longer over the highlighted icon - unhighlight it
        pha
        lda     highlight_icon_id
      IF NOT_ZERO
        jsr     _UnhighlightIcon
        copy8   #0, highlight_icon_id
      END_IF

        ;; Is the new icon valid?
        pla
        beq     update_poly
        jsr     _ValidateTargetAndHighlight

update_poly:
        ;; Update poly coordinates
        ldx     #2              ; loop over dimensions
      DO
        sub16   findwindow_params,x, last_coords,x, poly_coords,x
      WHILE dex : dex : POS     ; next dimension
        COPY_STRUCT MGTK::Point, findwindow_params::mousex, last_coords

        copy16  polybuf_addr, poly_ptr
ploop:  ldy     #2              ; offset in poly to first vertex
      DO
        add16   (poly_ptr),y, poly_dx, (poly_ptr),y
        iny
        add16   (poly_ptr),y, poly_dy, (poly_ptr),y
      WHILE iny : Y <> #kIconPolySize

        ldy     #1              ; MGTK Polygon "not last" flag
        lda     (poly_ptr),y
      IF NOT_ZERO
        ;; This is an `add16_8` but with a nonstandard branch
        lda     poly_ptr
        clc
        adc     #kIconPolySize
        sta     poly_ptr
        bcc     ploop
        inc     poly_ptr+1
        bcs     ploop           ; always
      END_IF
        jsr     _XDrawOutline
    FOREVER

        ;; --------------------------------------------------
        ;; End of the drag - figure out how to finish up
not_drag:
        jsr     _XDrawOutline

        lda     highlight_icon_id
    IF NOT_ZERO
        jsr     _UnhighlightIcon
    END_IF

        ;; Drag ended by a keystroke?
        IF u8 peekevent_params::kind = #MGTK::EventKind::key_down JUMP exit_canceled ; cancel?

        ;; Drag ended over an icon?
        lda     highlight_icon_id
        jne     exit_drop

        ;; Drag ended over a window or desktop?
        MGTK_CALL MGTK::FindWindow, findwindow_params
        lda     findwindow_params::window_id
        pha
        ora     #$80
        sta     highlight_icon_id
        pla

    IF A <> source_window_id
        IF bit move_only_flag : NS \
          JUMP exit_canceled

        jmp     exit_drop
    END_IF

        ;; Drag within same window (or desktop)
        ldx     #$80            ; clip (if desktop)
        lda     findwindow_params::which_area
        ASSERT_EQUALS MGTK::Area::desktop, 0
        beq     move_ok

        IF A <> #MGTK::Area::content JUMP exit_canceled ; don't move

        jsr     _CheckRealContentArea
        bcs     exit_canceled   ; don't move

        CALL    GetIconFlags, A=last_highlighted_icon
        and     #kIconEntryFlagsFixed
        bne     exit_canceled   ; don't move

        ;; --------------------------------------------------
        ;; Probably a move within the same window...

        ldx     #0              ; don't clip (not desktop; unnecessary)
move_ok:
        stx     ::drag_highlighted_lambda_clip_flag

        ;; ... but skip if modifier(s) down; allows other gestures.
        lda     BUTN0
        ora     BUTN1
    IF NS
        lda     #IconTK::kDragResultMoveModified
        ASSERT_NOT_EQUALS IconTK::kDragResultMoveModified, 0
        bne     exit_with_a     ; always
    END_IF

        INVOKE_WITH_LAMBDA _IterateHighlightedIcons
        ::drag_highlighted_lambda_clip_flag := *+1
        ldx     #SELF_MODIFIED_BYTE
        TAIL_CALL EraseIconCommon, C=0 ; A = icon id, X = clip flag, C = don't redraw
        END_OF_LAMBDA

        ;; --------------------------------------------------
        ;; Update icons with new positions (based on delta)

        ldx     #2              ; loop over dimensions
    DO
        sub16   findwindow_params,x, initial_coords,x, poly_coords,x
    WHILE dex : dex : POS       ; next dimension

        INVOKE_WITH_LAMBDA _IterateHighlightedIcons
        jsr     SetIconPtr

        ldy     #IconEntry::iconx
        add16   (icon_ptr),y, poly_dx, (icon_ptr),y
        iny
        add16   (icon_ptr),y, poly_dy, (icon_ptr),y
        rts
        END_OF_LAMBDA

        FALL_THROUGH_TO exit_with_a, A=#IconTK::kDragResultMove

        ;; --------------------------------------------------

exit_with_a:
        tax                     ; A = return value
        ldy     #params::icon - params
        copy8   highlight_icon_id, (params_addr),y
        txa                     ; A = return value
        rts

exit_drop:
        lda     #IconTK::kDragResultDrop
        ASSERT_EQUALS IconTK::kDragResultDrop, 0
        beq     exit_with_a

exit_canceled:
        lda     #IconTK::kDragResultCanceled
        ASSERT_NOT_EQUALS IconTK::kDragResultCanceled, 0
        bne     exit_with_a


;;; ============================================================

        ;; IconTK::HighlightIcon params
        ;; also used as the return value
highlight_icon_id:  .byte   $00

source_window_id:       .byte   0 ; source window of drag (0=desktop)
move_only_flag:         .byte   0 ; e.g. if Trash is included in selection

highlight_count:
        .byte   0
last_highlighted_icon:
        .byte   0

;;; Inputs: A,X = proc; called with A = icon id
;;;
.proc _IterateHighlightedIcons
        stax    proc

        ldx     #0
        stx     index
    DO
        CALL    GetIconState, A=icon_list,x
        and     #kIconEntryStateHighlighted
      IF NOT_ZERO
        ldx     index
        lda     icon_list,x

        proc := *+1
        jsr     SELF_MODIFIED
      END_IF

        inc     index
        index := *+1
        ldx     #SELF_MODIFIED_BYTE
    WHILE X <> num_icons

        rts
.endproc ; _IterateHighlightedIcons



;;; Like `FindIcon`, but validates that the passed coordinates are
;;; in the true content area of the window (not scrollbars/grow box/header)
;;;
;;; Inputs: `findwindow_params` mouse coords populated
;;; Outputs: A = icon (0 if none found), `findwindow_params::window_id` populated
;;; Scrambles: `generic_ptr`

.proc _FindIconValidateWindow
        MGTK_CALL MGTK::FindWindow, findwindow_params
        lda     findwindow_params::which_area
        ASSERT_EQUALS MGTK::Area::desktop, 0
        beq     desktop

        ;; --------------------------------------------------
        ;; In a window - ensure it's in the content area
        cmp     #MGTK::Area::content
        bne     fail            ; menubar, titlebar, etc

        jsr     _CheckRealContentArea
        bcc     find_icon

fail:   RETURN  A=#0            ; no icon

        ;; --------------------------------------------------
        ;; On desktop - A=0, note that as window_id
desktop:
        sta     findwindow_params::window_id

        ;; --------------------------------------------------
        ;; Is there an icon there?
find_icon:
        ITK_CALL IconTK::FindIcon, findwindow_params
        RETURN  A=findwindow_params::which_area ; Icon ID
.endproc ; _FindIconValidateWindow

;;; Dig deeper into FindWindow results to ensure it's really content.
;;; Input: `findwindow_params` populated
;;; Output: C=0 if content, C=1 if non-content
;;; Assert: `FindWindow` was called and returned `Area::content`
;;; Scrambles: `generic_ptr`
.proc _CheckRealContentArea
        COPY_STRUCT MGTK::Point, findwindow_params::mousex, findcontrol_params::mousex
        copy8   findwindow_params::window_id, findcontrol_params::window_id
        MGTK_CALL MGTK::FindControlEx, findcontrol_params
    IF ZERO AND u8 findcontrol_params::which_ctl = #MGTK::Ctl::not_a_control ; skip if scrollbar, etc.
        ;; Ignore if y coord < window's header height
        MGTK_CALL MGTK::GetWinPtr, findwindow_params::window_id
        win_ptr := generic_ptr
        copy16  window_ptr, z:win_ptr
        ldy     #MGTK::Winfo::port + MGTK::GrafPort::viewloc + MGTK::Point::ycoord
        lda     (win_ptr),y
        copy16  (win_ptr),y, params::headery
        add16_8 params::headery, header_height
        IF u16 findwindow_params::mousey >= params::headery \
          RETURN C=0
    END_IF

fail:   RETURN  C=1

.endproc ; _CheckRealContentArea

.proc _ValidateTargetAndHighlight
        ;; Over an icon
        sta     icon_num

        ;; Highlighted? (not valid if it's being dragged)
        jsr     GetIconState    ; A = state, sets `icon_ptr` too
        ;;and     #kIconEntryStateHighlighted
        ASSERT_EQUALS ::kIconEntryStateHighlighted, ::N_FLAG_MASK>>1
        asl
    IF NC
        ;; Is it a drop target?
        ldy     #IconEntry::flags
        lda     (icon_ptr),y
        ;;and     #kIconEntryFlagsDropTarget
        ASSERT_EQUALS ::kIconEntryFlagsDropTarget, ::N_FLAG_MASK>>1
        asl
      IF NS
        ;; Highlight it!
        icon_num := *+1
        lda     #SELF_MODIFIED_BYTE
        sta     highlight_icon_id
        jsr     _HighlightIcon
      END_IF
    END_IF

        rts
.endproc ; _ValidateTargetAndHighlight

.proc _XDrawOutline
        copy16  polybuf_addr, addr
        MGTK_CALL MGTK::SetPort, drag_outline_grafport
        ;; With multiple icons selected, the implicit cursor shielding
        ;; tests on each stroke make dragging notably slower, so just
        ;; hide the cursor. Since the user is moving it near the poly
        ;; anyway it will likely flicker anyway.
        MGTK_CALL MGTK::HideCursor
        MGTK_CALL MGTK::FramePoly, SELF_MODIFIED, addr
        MGTK_CALL MGTK::ShowCursor
        rts
.endproc ; _XDrawOutline

.proc _HighlightIcon
        ITK_CALL IconTK::HighlightIcon, highlight_icon_id
        ITK_CALL IconTK::DrawIcon, highlight_icon_id
        rts
.endproc ; _HighlightIcon

.proc _UnhighlightIcon
        ITK_CALL IconTK::UnhighlightIcon, highlight_icon_id
        ITK_CALL IconTK::DrawIcon, highlight_icon_id
        rts
.endproc ; _UnhighlightIcon

.endproc ; DragHighlightedImpl

;;; ============================================================

;;; Input: A = icon number
;;; Output: A = window id (0=desktop), `icon_ptr` set
.proc GetIconWin
        jsr     GetIconState
        and     #kIconEntryWinIdMask
        rts
.endproc ; GetIconWin

;;; Input: A = icon number
;;; Output: A = flags, Y = IconEntry::flags, `icon_ptr` set
.proc GetIconFlags
        jsr     SetIconPtr
        ldy     #IconEntry::flags
        RETURN  A=(icon_ptr),y
.endproc ; GetIconFlags

;;; Input: A = icon number
;;; Output: A = state (including window), Y = IconEntry::state, `icon_ptr` set
.proc GetIconState
        jsr     SetIconPtr
        ldy     #IconEntry::win_state
        RETURN  A=(icon_ptr),y
.endproc ; GetIconState

;;; ============================================================
;;; UnhighlightIcon

.proc UnhighlightIconImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte
END_PARAM_BLOCK

        ;; Pointer to IconEntry
        lda     params::icon
        pha                     ; A = icon

        ;; Mark not highlighted
        jsr     GetIconState    ; A = state, sets `icon_ptr` too
        and     #AS_BYTE{~kIconEntryStateHighlighted}
        sta     (icon_ptr),y

        pla                     ; A = icon
        jmp     MaybeMoveIconToTop
.endproc ; UnhighlightIconImpl

;;; ============================================================
;;; IconInRect

.proc IconInRectImplImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte
rect    .tag    MGTK::Rect
END_PARAM_BLOCK

start:
        CALL    SetIconPtr, A=params::icon
        jsr     CalcIconRects

        ;; Compare the rect against both the bitmap and label rects

        ;; --------------------------------------------------
        ;; Bitmap
        ldx     #2              ; loop over dimensions
    DO
        ;; top/left of bitmap > bottom/right of rect --> outside
        IF s16 params::rect+MGTK::Rect::bottomright,x < bitmap_rect+MGTK::Rect::topleft,x GOTO done_bitmap

        ;; bottom/right of bitmap < top/left of rect --> outside
        IF s16 bitmap_rect+MGTK::Rect::bottomright,x < params::rect+MGTK::Rect::topleft,x GOTO done_bitmap

    WHILE dex : dex : POS       ; next dimension
        bmi     inside          ; always

done_bitmap:

        ;; --------------------------------------------------
        ;; Label

        ldx     #2              ; loop over dimensions
    DO
        ;; top/left of text > bottom/right of rect --> outside
        IF s16 params::rect+MGTK::Rect::bottomright,x < label_rect+MGTK::Rect::topleft,x GOTO outside

        ;; bottom/right of text < top/left of rect --> outside
        IF s16 label_rect+MGTK::Rect::bottomright,x < params::rect+MGTK::Rect::topleft,x GOTO outside

    WHILE dex : dex : POS       ; next dimension

inside:
        RETURN  A=#1

outside:
        RETURN  A=#0
.endproc ; IconInRectImplImpl
IconInRectImpl := IconInRectImplImpl::start

;;; ============================================================
;;; GetIconBounds

.proc GetIconBoundsImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte
rect    .tag    MGTK::Rect ; out
END_PARAM_BLOCK

        ;; Calc icon bounds
        CALL    SetIconPtr, A=params::icon
        jsr     CalcIconBoundingRect

        ASSERT_EQUALS params::rect - params, 1
        FALL_THROUGH_TO CopyBoundingRectIntoOutParams
.endproc ; GetIconBoundsImpl

;;; Assert: out rect is at offset 1
.proc CopyBoundingRectIntoOutParams
        ;; Copy rect into out params
        ldx     #.sizeof(MGTK::Rect)-1
        ldy     #1 + .sizeof(MGTK::Rect)-1
    DO
        copy8   bounding_rect,x, (params_addr),y
    WHILE dey : dex : POS

        rts
.endproc ; CopyBoundingRectIntoOutParams

;;; ============================================================
;;; GetRenameRect

.proc GetRenameRectImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte
rect    .tag    MGTK::Rect ; out
END_PARAM_BLOCK

        ;; Calc icon bounds
        ASSERT_EQUALS params::icon, icontk::command_data
        jsr     GetXYZRectImplHelper

        ;; Copy rect into out params
        ldx     #.sizeof(MGTK::Rect)-1
        ldy     #(params::rect - params) + .sizeof(MGTK::Rect)-1
    DO
        copy8   rename_rect,x, (params_addr),y
    WHILE dey : dex : POS

        rts
.endproc ; GetRenameRectImpl

;;; ============================================================
;;; GetBitmapRect

.proc GetBitmapRectImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte
rect    .tag    MGTK::Rect ; out
END_PARAM_BLOCK

        ;; Calc icon bounds
        ASSERT_EQUALS params::icon, icontk::command_data
        jsr     GetXYZRectImplHelper

        ;; Copy rect into out params
        ldx     #.sizeof(MGTK::Rect)-1
        ldy     #(params::rect - params) + .sizeof(MGTK::Rect)-1
    DO
        copy8   bitmap_rect,x, (params_addr),y
    WHILE dey : dex : POS

        rts
.endproc ; GetBitmapRectImpl

.proc GetXYZRectImplHelper
        CALL    SetIconPtr, A=command_data ; a.k.a. `params::icon`
        jmp     CalcIconRects
.endproc ; GetXYZRectImplHelper

;;; ============================================================

;;; Used by `DrawIcon` and `EraseIcon`. Has bit7 = 0 on first call
;;; to `CalcWindowIntersections` to signal the start of a clipping
;;; sequence. Set bit7 if a subsequent call is needed, and clear
;;; once all drawing is complete.
more_drawing_needed_flag:
        .byte   0

;;; Set by some callers of `DrawIconCommon` and `EraseIconCommon`
clip_icons_flag:
        .byte   0

;;; Window containing the icon, used during clipping/redrawing
clip_window_id:
        .byte   0

;;; ============================================================
;;; DrawIconRaw

;;; * Assumes correct grafport already selected/maprect specified
;;; * Does not erase background

.proc DrawIconRawImpl
        TAIL_CALL DrawIconCommon, A=#0 ; `clip_icons_flag`
.endproc ; DrawIconRawImpl

;;; ============================================================
;;; DrawIcon

;;; * Draws icon clipping against any overlapping windows.
;;; * Does not erase background

.proc DrawIconImpl
        jsr     InitSetIconPort

        FALL_THROUGH_TO DrawIconCommon, A=#$80 ; `clip_icons_flag`
.endproc ; DrawIconImpl

;;; ============================================================

.proc DrawIconCommon
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
        icon    .byte

;;; local variables on ZP:
        win_state       .byte
END_PARAM_BLOCK

        sta     clip_icons_flag

        ;; Slow enough that events should be checked; this allows
        ;; double-clicks during icon repaints (e.g. deselects)
        MGTK_CALL MGTK::CheckEvents

        ;; Pointer to IconEntry
        CALL    SetIconPtr, A=params::icon

        jsr     CalcIconBoundingRect ; sets `res_ptr`, needed below

        ;; Stash some state
        ldy     #IconEntry::win_state
        copy8   (icon_ptr),y, params::win_state

        ;; For quick access
        and     #kIconEntryWinIdMask
        sta     clip_window_id

        ;; copy icon definition bits
        ldy     #.sizeof(MGTK::MapInfo) - .sizeof(MGTK::Point) - 1
    DO
        lda     (res_ptr),y
        sta     icon_paintbits_params::mapbits,y
        sta     mask_paintbits_params::mapbits,y
    WHILE dey : POS

        ;; Icon definition is followed by pointer to mask address.
        ldy     #.sizeof(MGTK::MapInfo) - .sizeof(MGTK::Point)
        copy16  (res_ptr),y, mask_paintbits_params::mapbits

        ;; Avoid cursor flashing
        MGTK_CALL MGTK::ShieldCursor, bounding_rect
        jsr     rest
        MGTK_CALL MGTK::UnshieldCursor
        rts

rest:
        ;; Determine if we want clipping, based on icon type and flags.
        bit     clip_icons_flag
        bpl     _DoPaint        ; no clipping, just paint

        ;; Needed for `SetPortForXyzIcon`
        jsr     CalcIconBoundingRectFromBitmapAndLabelRects

        ;; Set up clipping structs and port
        lda     clip_window_id
    IF ZERO
        jsr     SetPortForVolIcon
    ELSE
        jsr     SetPortForWinIcon
        bne     ret             ; obscured
    END_IF

        ;; Paint icon iteratively, handling overlapping windows
    DO
        jsr     CalcWindowIntersections
        BREAK_IF CS             ; nothing remaining to draw

        jsr     OffsetPortAndIcon
        jsr     _DoPaint
        jsr     OffsetPortAndIcon

    WHILE bit more_drawing_needed_flag : NS

ret:    rts

.proc _DoPaint
        label_pos := generic_ptr

        ;; Prep coords
        copy16  label_rect+MGTK::Rect::x1, label_pos+MGTK::Point::xcoord
        add16   label_rect+MGTK::Rect::y1, #kSystemFontHeight-1, label_pos+MGTK::Point::ycoord

        ldx     #.sizeof(MGTK::Point)-1
    DO
        lda     bitmap_rect+MGTK::Rect::topleft,x
        sta     icon_paintbits_params::viewloc,x
        sta     mask_paintbits_params::viewloc,x
    WHILE dex : POS

        ;; Set text background color
        lda     #MGTK::textbg_white
        ASSERT_EQUALS ::kIconEntryStateHighlighted, ::V_FLAG_MASK
    IF bit params::win_state : VS       ; highlighted?
        lda     #MGTK::textbg_black
    END_IF
        sta     settextbg_params
        MGTK_CALL MGTK::SetTextBG, settextbg_params

        ;; --------------------------------------------------
        ;; Icon

        ;; Shade (XORs background)
        ASSERT_EQUALS ::kIconEntryStateDimmed, ::N_FLAG_MASK
    IF bit params::win_state : NS
        MGTK_CALL MGTK::SetPattern, dark_pattern
        jsr     _Shade
    END_IF

        ;; Mask (cleared to white or black)
        ASSERT_EQUALS ::kIconEntryStateHighlighted, ::V_FLAG_MASK
    IF bit params::win_state : VS
        MGTK_CALL MGTK::SetPenMode, penBIC
    ELSE
        MGTK_CALL MGTK::SetPenMode, penOR
    END_IF
        MGTK_CALL MGTK::PaintBits, mask_paintbits_params

        ;; Shade again (restores background)
        ASSERT_EQUALS ::kIconEntryStateDimmed, ::N_FLAG_MASK
    IF bit params::win_state : NS
        jsr     _Shade
    END_IF

        ;; Icon (drawn in black or white)
        ASSERT_EQUALS ::kIconEntryStateHighlighted, ::V_FLAG_MASK
    IF bit params::win_state : VS
        MGTK_CALL MGTK::SetPenMode, penOR
    ELSE
        MGTK_CALL MGTK::SetPenMode, penBIC
    END_IF
        MGTK_CALL MGTK::PaintBits, icon_paintbits_params

        ;; --------------------------------------------------
        ;; Label

        MGTK_CALL MGTK::MoveTo, label_pos

        MGTK_CALL MGTK::DrawString, label_buffer

        MGTK_CALL MGTK::SetTextBG, settextbg_white

        RETURN  A=#0

.proc _Shade
        MGTK_CALL MGTK::SetPenMode, penXOR
        MGTK_CALL MGTK::PaintRect, bitmap_rect
        rts
.endproc ; _Shade

.endproc ; _DoPaint
.endproc ; DrawIconCommon

;;; ============================================================

;;; Input: `icon_ptr` points at icon
;;; Output: Populates `bitmap_rect` and `label_rect` and `label_buffer`
;;; Sets `res_ptr`
.proc CalcIconRects
        ;; Copy, pad, and measure name
        jsr     PrepareName

        ;; Pick table based on size
        ldy     #IconEntry::flags
        lda     (icon_ptr),y
        and     #kIconEntryFlagsSmall
    IF NOT ZERO
        ldax    typemap_small_addr
    ELSE
        ldax    typemap_large_addr
    END_IF
        stax    res_ptr         ; re-use `res_ptr` temporarily

        ;; Set `res_ptr` based on `icon_ptr`
        ldy     #IconEntry::type
        lda     (icon_ptr),y         ; A = type
        asl                          ; *= 2
        tay                          ; Y = table offset
        lda     (res_ptr),y
        tax
        iny
        lda     (res_ptr),y
        sta     res_ptr+1
        stx     res_ptr

        ;; Bitmap top/left - copy from icon entry
        ldy     #IconEntry::iconx+3
        ldx     #3
    DO
        copy8   (icon_ptr),y, bitmap_rect+MGTK::Rect::topleft,x
    WHILE dey : dex : POS

        ;; Bitmap bottom/right
        ldy     #IconResource::maprect + MGTK::Rect::x2
        add16   bitmap_rect+MGTK::Rect::x1, (res_ptr),y, bitmap_rect+MGTK::Rect::x2
        iny
        add16   bitmap_rect+MGTK::Rect::y1, (res_ptr),y, bitmap_rect+MGTK::Rect::y2

        ldy     #IconEntry::flags
        lda     (icon_ptr),y
        and     #kIconEntryFlagsSmall
    IF NOT_ZERO
        ;; ----------------------------------------
        ;; Small icon

        ;; Label top
        copy16  bitmap_rect+MGTK::Rect::y1, label_rect+MGTK::Rect::y1

        ;; Label bottom
        add16   label_rect+MGTK::Rect::y1, #kSystemFontHeight+1, label_rect+MGTK::Rect::y2

        ;; Left edge of label
        add16   bitmap_rect+MGTK::Rect::x2, #kListViewIconGap-2, label_rect+MGTK::Rect::x1

        jsr     stash_rename_rect

        ;; Force bitmap bottom to same height
        copy16  label_rect+MGTK::Rect::y2, bitmap_rect+MGTK::Rect::y2
    ELSE
        ;; ----------------------------------------
        ;; Regular icon

        ;; Label top
        add16   bitmap_rect+MGTK::Rect::y2, #kIconLabelGapV, label_rect+MGTK::Rect::y1

        ;; Label bottom
        add16   label_rect+MGTK::Rect::y1, #kSystemFontHeight, label_rect+MGTK::Rect::y2

        ;; Center horizontally

        ;; Left edge of label
        ;;  text_left = icon_left + icon_width/2 - text_width/2
        ;;            = (icon_left*2 + icon_width - text_width) / 2
        ;; NOTE: Left is computed before right to match rendering code
        add16   bitmap_rect+MGTK::Rect::x1, #1, label_rect+MGTK::Rect::x1 ; rounded
        asl16   label_rect+MGTK::Rect::x1
        ldy     #IconResource::maprect + MGTK::Rect::x2
        add16   label_rect+MGTK::Rect::x1, (res_ptr),y, label_rect+MGTK::Rect::x1
        jsr     stash_rename_rect
        sub16   label_rect+MGTK::Rect::x1, stringwidth_params::result, label_rect+MGTK::Rect::x1
        asr16   label_rect+MGTK::Rect::x1 ; signed

        sub16   rename_rect+MGTK::Rect::x1, #kIconRenameLineEditWidth, rename_rect+MGTK::Rect::x1
        asr16   rename_rect+MGTK::Rect::x1

    END_IF

        ;; Label right
        add16   label_rect+MGTK::Rect::x1, stringwidth_params::result, label_rect+MGTK::Rect::x2

        add16   rename_rect+MGTK::Rect::x1, #kIconRenameLineEditWidth, rename_rect+MGTK::Rect::x2
        dec16   rename_rect+MGTK::Rect::y1

        rts

stash_rename_rect:
        COPY_STRUCT MGTK::Rect, label_rect, rename_rect
        rts
.endproc ; CalcIconRects

;;; Input: `icon_ptr` points at icon
;;; Output: Populates `bitmap_rect` and `label_rect` and `bounding_rect`
;;; Sets `res_ptr`
.proc CalcIconBoundingRect
        jsr     CalcIconRects

from_bitmap_and_label_rects:

        COPY_BLOCK bitmap_rect, bounding_rect

        ;; Union of rectangles (expand `bounding_rect` to encompass `label_rect`)
        MGTK_CALL MGTK::UnionRects, unionrects_label_bounding

        rts
.endproc ; CalcIconBoundingRect
CalcIconBoundingRectFromBitmapAndLabelRects := CalcIconBoundingRect::from_bitmap_and_label_rects

.params unionrects_label_bounding
        .addr   label_rect
        .addr   bounding_rect
.endparams

kIconPolySize = (8 * .sizeof(MGTK::Point)) + 2

;;; Input: `icon_ptr` points at icon
;;; Output: Populates `bitmap_rect` and `label_rect` and `bounding_rect`
;;;         and (of course) `poly`
.proc CalcIconPoly
        jsr     CalcIconBoundingRect

        .assert bitmap_rect < $100, error, "assumes zero page"
        .assert label_rect < $100, error, "assumes zero page"

        ldy     #IconEntry::flags
        lda     (icon_ptr),y
        and     #kIconEntryFlagsSmall
    IF NOT_ZERO
        ;; Small icon
        ldy     #.sizeof(MGTK::Point)*8-1
      DO
        ldx     smicon_poly_map,y
        copy8   $00,x, poly::vertices,y
      WHILE dey : POS
        rts
   END_IF

        ;; Regular icon
        ldy     #.sizeof(MGTK::Point)*8-1
   DO
        ldx     icon_poly_map,y
        copy8   $00,x, poly::vertices,y
   WHILE dey : POS
        rts

.macro MAP_POINT xsrc, ysrc
        .byte   xsrc+0
        .byte   xsrc+1
        .byte   ysrc+0
        .byte   ysrc+1
.endmacro

        ;; ----------------------------------------
        ;; Small icon

        ;;      v0/v1/v2/v3/v4             v5
        ;;        +-----------------------+
        ;;        |                       |
        ;;        |                       |
        ;;        +-----------------------+
        ;;      v7                         v6

smicon_poly_map:
        MAP_POINT bitmap_rect+MGTK::Rect::x1, bitmap_rect+MGTK::Rect::y1 ; v0
        MAP_POINT bitmap_rect+MGTK::Rect::x1, bitmap_rect+MGTK::Rect::y1 ; v1
        MAP_POINT bitmap_rect+MGTK::Rect::x1, bitmap_rect+MGTK::Rect::y1 ; v2
        MAP_POINT bitmap_rect+MGTK::Rect::x1, bitmap_rect+MGTK::Rect::y1 ; v3
        MAP_POINT bitmap_rect+MGTK::Rect::x1, bitmap_rect+MGTK::Rect::y1 ; v4
        MAP_POINT label_rect+MGTK::Rect::x2,  bitmap_rect+MGTK::Rect::y1 ; v5
        MAP_POINT label_rect+MGTK::Rect::x2,  bitmap_rect+MGTK::Rect::y2 ; v6
        MAP_POINT bitmap_rect+MGTK::Rect::x1, bitmap_rect+MGTK::Rect::y2 ; v7
        ASSERT_RECORD_TABLE_SIZE smicon_poly_map, 8, .sizeof(MGTK::Point)

        ;; ----------------------------------------
        ;; Normal icon

        ;;              v0          v1
        ;;               +----------+
        ;;               |          |
        ;;               |          |
        ;;               |          |
        ;;            v7 |          | v2
        ;;      v6 +-----+          +-----+ v3
        ;;         |                      |
        ;;      v5 +----------------------+ v4

icon_poly_map:
        MAP_POINT bitmap_rect+MGTK::Rect::x1, bitmap_rect+MGTK::Rect::y1 ; v0
        MAP_POINT bitmap_rect+MGTK::Rect::x2, bitmap_rect+MGTK::Rect::y1 ; v1
        MAP_POINT bitmap_rect+MGTK::Rect::x2, label_rect+MGTK::Rect::y1 ; v2
        MAP_POINT label_rect+MGTK::Rect::x2,  label_rect+MGTK::Rect::y1 ; v3
        MAP_POINT label_rect+MGTK::Rect::x2,  label_rect+MGTK::Rect::y2 ; v4
        MAP_POINT label_rect+MGTK::Rect::x1,  label_rect+MGTK::Rect::y2 ; v5
        MAP_POINT label_rect+MGTK::Rect::x1,  label_rect+MGTK::Rect::y1 ; v6
        MAP_POINT bitmap_rect+MGTK::Rect::x1, label_rect+MGTK::Rect::y1 ; v7
        ASSERT_RECORD_TABLE_SIZE icon_poly_map, 8, .sizeof(MGTK::Point)

.endproc ; CalcIconPoly

;;; Copy name from IconEntry (`icon_ptr`) to `label_buffer`,
;;; with leading/trailing spaces, and measure it.

.proc PrepareName
        ;; Copy IconEntry's name into `label_buffer`, offset by one
        ldy     #IconEntry::name + kMaxIconNameLength
        ldx     #kMaxIconNameLength
    DO
        copy8   (icon_ptr),y, label_buffer + 1,x
    WHILE dey : dex : POS

        ldy     label_buffer + 1 ; copied length
        iny                      ; pad start / end with spaces
        iny
        sty     label_buffer    ; updated length

        lda     #' '
        sta     label_buffer + 1        ; pad start
        sta     label_buffer,y          ; pad end

        MGTK_CALL MGTK::StringWidth, stringwidth_params

        rts
.endproc ; PrepareName

;;; ============================================================
;;; DrawAll

.proc DrawAllImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
window_id       .byte
END_PARAM_BLOCK

        ;; Get current clip rect
        port_ptr := generic_ptr
        MGTK_CALL MGTK::GetPort, port_ptr
        ldx     #.sizeof(MGTK::Rect)-1
        ldy     #MGTK::MapInfo::maprect + .sizeof(MGTK::Rect)-1
    DO
        copy8   (port_ptr),y, icon_in_rect_params::rect,x
    WHILE dey : dex : POS

        ;; Loop over all icons
        ldx     #AS_BYTE{-1}
    DO
        inx
        BREAK_IF X = num_icons
        txa
        pha

        copy8   icon_list,x, icon_in_rect_params::icon

        ;; Is it in the target window?
        jsr     GetIconWin      ; A = window_id, sets `icon_ptr` too
      IF A = params::window_id
        ;; In maprect?
        ITK_CALL IconTK::IconInRect, icon_in_rect_params
       IF NOT_ZERO
        ITK_CALL IconTK::DrawIconRaw, icon_in_rect_params::icon
       ELSE
        MGTK_CALL MGTK::CheckEvents
       END_IF
      END_IF

        pla
        tax
    WHILE POS                   ; always

        rts
.endproc ; DrawAllImpl

;;; ============================================================
;;; OffsetAll

.proc OffsetAllImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
window_id       .byte
delta_x         .word
delta_y         .word
END_PARAM_BLOCK

        ldx     num_icons
    DO
        dex
        RTS_IF NEG
        txa
        pha

        CALL    GetIconWin, A=icon_list,x ; A = window_id, sets `icon_ptr` too
      IF A = params::window_id
        ldy     #IconEntry::iconx
        add16   (icon_ptr),y, params::delta_x, (icon_ptr),y
        iny
        add16   (icon_ptr),y, params::delta_y, (icon_ptr),y
      END_IF

        pla
        tax
    WHILE POS                   ; always

        rts
.endproc ; OffsetAllImpl

;;; ============================================================
;;; GetAllBounds

.proc GetAllBoundsImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
window_id       .byte
rect            .tag    MGTK::Rect ; out
END_PARAM_BLOCK

        COPY_STRUCT MGTK::Rect, initial_rect, bounding_rect

        ldx     num_icons
    DO
        dex
        BREAK_IF NEG
        txa
        pha

        CALL    GetIconWin, A=icon_list,x ; A = window_id, sets `icon_ptr` too
      IF A = params::window_id
        jsr     CalcIconRects

        ;; Hack inherited from DeskTop: treat large icons as if they
        ;; always have a full-height bitmap. When combined with
        ;; careful default window size and icon placement calculations
        ;; in DeskTop means that icons stay vertically aligned as
        ;; windows are scrolled to the top and bottom.
        ldy     #IconEntry::flags
        lda     (icon_ptr),y
        and     #kIconEntryFlagsSmall
       IF ZERO
        sub16   bitmap_rect+MGTK::Rect::y2, #kMaxIconBitmapHeight, bitmap_rect+MGTK::Rect::y1
       END_IF

        MGTK_CALL MGTK::UnionRects, unionrects_bitmap_bounding
        MGTK_CALL MGTK::UnionRects, unionrects_label_bounding
      END_IF

        pla
        tax
    WHILE POS                   ; always

        ASSERT_EQUALS params::rect - params, 1
        jmp     CopyBoundingRectIntoOutParams

.params unionrects_bitmap_bounding
        .addr   bitmap_rect
        .addr   bounding_rect
.endparams

;;; Rect that will overwritten by anything unioned with it
.params initial_rect
        .word   $7FFF
        .word   $7FFF
        .word   $8000
        .word   $8000
.endparams

.endproc ; GetAllBoundsImpl

;;; ============================================================
;;; GetIconEntry

.proc GetIconEntryImpl
PARAM_BLOCK params, icontk::command_data, kMaxCommandDataSize
icon    .byte           ; in
entry   .addr           ; out
END_PARAM_BLOCK

        CALL    SetIconPtr, A=params::icon

        ldy     #params::entry - params
        sta     (params_addr),y
        txa
        iny
        sta     (params_addr),y

        rts
.endproc ; GetIconEntryImpl

;;; ============================================================
;;; Erase an icon; redraws overlapping icons as needed
;;; Inputs: A = icon id, X = clip_icons_flag, C = redraw highlighted flag
.proc EraseIconCommon
        sta     erase_icon_id
        stx     clip_icons_flag
        ror     redraw_highlighted_flag ; shift C into high bit

        jsr     SetIconPtr
        jsr     CalcIconPoly

        jsr     InitSetIconPort

        ldy     #IconEntry::win_state
        lda     (icon_ptr),y
        and     #kIconEntryWinIdMask
        sta     clip_window_id
        sta     getwinport_params::window_id

    IF ZERO
        jsr     SetPortForVolIcon
        MGTK_CALL MGTK::GetDeskPat, addr
        MGTK_CALL MGTK::SetPattern, SELF_MODIFIED, addr
    ELSE
        jsr     SetPortForWinIcon
        RTS_IF NOT_ZERO         ; obscured!
        MGTK_CALL MGTK::SetPattern, white_pattern
    END_IF

        MGTK_CALL MGTK::ShieldCursor, bounding_rect

    IF bit clip_icons_flag : NC
        MGTK_CALL MGTK::PaintPoly, poly
    ELSE
      DO
        jsr     CalcWindowIntersections
        BREAK_IF CS             ; nothing remaining to draw
        MGTK_CALL MGTK::PaintPoly, poly
      WHILE bit more_drawing_needed_flag : NS
    END_IF

        MGTK_CALL MGTK::UnshieldCursor

        FALL_THROUGH_TO _RedrawIconsAfterErase

;;; ============================================================
;;; After erasing an icon, redraw any overlapping icons

.proc _RedrawIconsAfterErase
        COPY_STRUCT MGTK::Rect, bounding_rect, icon_in_rect_params::rect

        ldx     num_icons
    DO
        dex                     ; any icons to draw?
        RTS_IF NEG

        txa
        pha
        lda     icon_list,x
        cmp     erase_icon_id
        beq     next

        sta     icon_in_rect_params::icon
        jsr     GetIconWin      ; A = window_id, sets `icon_ptr` too

        ;; Same window?
        cmp     clip_window_id
        bne     next

      IF bit redraw_highlighted_flag : NC
        ldy     #IconEntry::win_state
        lda     (icon_ptr),y
        and     #kIconEntryStateHighlighted
        bne     next
      END_IF

        ITK_CALL IconTK::IconInRect, icon_in_rect_params
      IF NOT_ZERO
        lda     clip_window_id
       IF ZERO
        ITK_CALL IconTK::DrawIcon, icon_in_rect_params::icon
       ELSE
        ITK_CALL IconTK::DrawIconRaw, icon_in_rect_params::icon
       END_IF
      END_IF

next:   pla
        tax
    WHILE POS                   ; always

.endproc ; _RedrawIconsAfterErase

        ;; For `_RedrawIconsAfterErase`
redraw_highlighted_flag:
        .byte   0
erase_icon_id:
        .byte   0
.endproc ; EraseIconCommon


;;; ============================================================
;;; This handles drawing icons "behind" windows. It is
;;; done by comparing the bounding rect of the icon (including
;;; label) with windows, and returning a reduced clipping rect.
;;; Since the overlap may be concave, multiple calls may be
;;; necessary; a flag is set if another call is required.
;;;
;;; The algorithm is as follows:
;;;
;;; * Take the bounding box for the icon+label (bounds_*), and
;;;    use it as an initial clipping rect.
;;; * Test each corner of the rect.
;;; * If the corner is inside a window, compute the window bounds.
;;;    (Complicated by title bars, scroll bars, and borders.)
;;; * Consider each case where a window and rect overlap. There
;;;    are 9 cases (8 interesting, one degenerate).
;;; * Reduce the clipping rect to the leftmost exposed portion.
;;; * Recheck the corners, since another window may be overlapped.
;;; * Once a minimal rect is achieved, set a flag indicating if
;;;    another call is needed, and return.
;;; * Caller draws the icon into the clipping rect. If flag was
;;;    set, the caller calls in again.
;;; * On re-entry, return to the initial bounding box but with
;;;    an updated left edge.
;;;
;;; ============================================================

.params portbits
        DEFINE_POINT viewloc, 0, 0
mapbits:        .addr   MGTK::screen_mapbits
mapwidth:       .byte   MGTK::screen_mapwidth
reserved:       .byte   0
        DEFINE_RECT maprect, 0, 0, 0, 0
        REF_MAPINFO_MEMBERS
.endparams

;;; ============================================================

;;; Assert: `CalcIconBoundingRect` has been called
.proc SetPortForVolIcon
        ;; Will need to clip to screen bounds
        COPY_STRUCT MGTK::Rect, desktop_bounds, portbits::maprect

        jmp     DuplicateClipStructsAndSetPortBits
.endproc ; SetPortForVolIcon

;;; ============================================================

;;; Assert: `CalcIconBoundingRect` has been called
.proc SetPortForWinIcon
        ;; Get window clip rect (in screen space)
        copy8   clip_window_id, getwinport_params::window_id
        MGTK_CALL MGTK::GetWinPort, getwinport_params ; into `icon_grafport`
        RTS_IF NOT_ZERO                               ; obscured

        viewloc := icon_grafport+MGTK::GrafPort::viewloc
        maprect := icon_grafport+MGTK::GrafPort::maprect

        ldx     #2              ; loop over dimensions
    DO
        ;; Stash, needed to offset port when drawing to get correct patterns
        sub16   maprect+MGTK::Rect::topleft,x, viewloc,x, clip_coords,x

        ;; Adjust `icon_grafport` so that `viewloc` and `maprect` are just
        ;; a clipping rectangle in screen coords.
        sub16   maprect+MGTK::Rect::bottomright,x, maprect+MGTK::Rect::topleft,x, portbits::maprect+MGTK::Rect::bottomright,x
        copy16  viewloc,x, portbits::maprect::topleft,x
        add16   portbits::maprect+MGTK::Rect::topleft,x, portbits::maprect+MGTK::Rect::bottomright,x, portbits::maprect+MGTK::Rect::bottomright,x

    WHILE dex : dex : POS       ; next dimension

        ;; For window's items/used/free space bar
        add16_8 portbits::maprect+MGTK::Rect::y1, header_height

        FALL_THROUGH_TO DuplicateClipStructsAndSetPortBits
.endproc ; SetPortForWinIcon

;;; Call with these populated:
;;; * `portbits::maprect` - screen space clip rect
;;; * `bounding_rect` - screen space icon bounds
;;; Output: Z=1 if ready to paint, Z=0 if nothing to draw

.proc DuplicateClipStructsAndSetPortBits
        ;; Intersect `portbits::maprect` with `bounding_rect`

        ldx     #2              ; loop over dimensions
    DO

      IF s16 bounding_rect+MGTK::Rect::topleft,x > portbits::maprect::topleft,x
        copy16  bounding_rect+MGTK::Rect::topleft,x, portbits::maprect::topleft,x
      END_IF

      IF s16 bounding_rect+MGTK::Rect::bottomright,x < portbits::maprect::bottomright,x
        copy16  bounding_rect+MGTK::Rect::bottomright,x, portbits::maprect::bottomright,x
      END_IF

        ;; Is there anything left?
        IF s16 portbits::maprect::bottomright,x < portbits::maprect::topleft,x GOTO empty

    WHILE dex : dex : POS       ; next dimension

        ;; Duplicate structs needed for clipping
        COPY_BLOCK portbits::maprect, clip_bounds
        COPY_STRUCT portbits::maprect::topleft, portbits::viewloc

        MGTK_CALL MGTK::SetPortBits, portbits
        rts

empty:  RETURN  A=#$FF
.endproc ; DuplicateClipStructsAndSetPortBits

;;; ============================================================

;;; Returns C=0 if a non-degenerate clipping rect is returned, so a
;;; paint call is needed, and `more_drawing_needed_flag` bit7 = 1
;;; if another call to this proc is needed after the paint. Returns
;;; C=1 if no clipping rect remains, so no drawing is needed.
.proc CalcWindowIntersectionsImpl

.params cwi_findwindow_params
mousex:         .word   0
mousey:         .word   0
which_area:     .byte   0
window_id:      .byte   0
.endparams

pt_num: .byte   0

;;; Points at corners of icon's bounding rect
;;; pt1 +----+ pt2
;;;     |    |
;;; pt4 +----+ pt3
        DEFINE_POINT pt1, 0, 0
        DEFINE_POINT pt2, 0, 0
        DEFINE_POINT pt3, 0, 0
        DEFINE_POINT pt4, 0, 0

.params getwinframerect_params
window_id:      .byte   0
        DEFINE_RECT rect, 0, 0, 0, 0
.endparams

stash_r: .word   0


        ;; Viewport/Cliprect to adjust
        vx := portbits::viewloc::xcoord
        vy := portbits::viewloc::ycoord
        cr_l := portbits::maprect::x1
        cr_t := portbits::maprect::y1
        cr_r := portbits::maprect::x2
        cr_b := portbits::maprect::y2

start:  bit     more_drawing_needed_flag
        bpl     reclip

        ;; --------------------------------------------------
        ;; Re-entry - pick up where we left off

reentry:
        ;; cr_l = cr_r + 1
        ldxy    cr_r
        inxy
        stxy    cr_l

        ;; cr_t = clip_bounds::y1
        ;; cr_r = clip_bounds::x2
        ;; cr_b = clip_bounds::y2
        COPY_BYTES 6, clip_bounds+MGTK::Rect::y1, cr_t

        ;; vy = cr_t

        ;; Are we (re)starting with a degenerate width? If so we are
        ;; completely done with this icon.
        jsr     is_degenerate
    IF NEG
        CLEAR_BIT7_FLAG more_drawing_needed_flag
        RETURN  C=1
    END_IF

        ;; --------------------------------------------------
        ;; Reduce the clip rect to the next minimal chunk to paint;
        ;; may be called multiple times before returning to caller.

reclip:
        ;; Did we end up with a degenerate width? If so, this clipping
        ;; rect was exhausted. Start with the next chunk.
        jsr     is_degenerate
        bmi     reentry

        ;; Corners of bounding rect (clockwise from upper-left)
        ;; pt1::xcoord = pt4::xcoord = cr_l
        ;; pt1::ycoord = pt2::ycoord = cr_t
        ;; pt2::xcoord = pt3::xcoord = cr_r
        ;; pt3::ycoord = pt4::ycoord = cr_b

        lda     cr_l
        sta     pt1::xcoord
        sta     pt4::xcoord
        lda     cr_l+1
        sta     pt1::xcoord+1
        sta     pt4::xcoord+1
        lda     cr_t
        sta     pt1::ycoord
        sta     pt2::ycoord
        lda     cr_t+1
        sta     pt1::ycoord+1
        sta     pt2::ycoord+1
        lda     cr_r
        sta     pt2::xcoord
        sta     pt3::xcoord
        lda     cr_r+1
        sta     pt2::xcoord+1
        sta     pt3::xcoord+1
        lda     cr_b
        sta     pt3::ycoord
        sta     pt4::ycoord
        lda     cr_b+1
        sta     pt3::ycoord+1
        sta     pt4::ycoord+1

        copy8   #0, pt_num

next_pt:
        ;; Done all 4 points?
        IF u8 pt_num <> #4 GOTO do_pt

        ;; --------------------------------------------------
        ;; Finish up

        copy16  cr_l, vx
        copy16  cr_t, vy

        scmp16  cr_r, clip_bounds+MGTK::Rect::x2 ; result in N / A's bit7
        ;; if (cr_r < clip_bounds::x2) more drawing is needed
        sta     more_drawing_needed_flag ; update bit7

        MGTK_CALL MGTK::SetPortBits, portbits
        RETURN  C=0             ; C=0 means clipping rect is valid

        ;; ==================================================
        ;; Find window at Nth point, and compute bounds

do_pt:  lda     pt_num
        asl     a               ; *4 (.sizeof(Point))
        asl     a
        tax

        ;; Look up window at Nth point
        ldy     #0
    DO
        copy8   pt1::xcoord,x, cwi_findwindow_params,y
    WHILE iny : inx : Y <> #4

        inc     pt_num
        MGTK_CALL MGTK::FindWindow, cwi_findwindow_params
        IF u8 cwi_findwindow_params::window_id = clip_window_id GOTO next_pt

        ;; --------------------------------------------------
        ;; Compute window edges (including non-content area)

        win_l := getwinframerect_params::rect::x1
        win_t := getwinframerect_params::rect::y1
        win_r := getwinframerect_params::rect::x2
        win_b := getwinframerect_params::rect::y2

        copy8   cwi_findwindow_params::window_id, getwinframerect_params::window_id
        MGTK_CALL MGTK::GetWinFrameRect, getwinframerect_params

        ;; ==================================================
        ;; At this point, win_r/t/l/b are the window edges,
        ;; cr_r/t/l/b are the rect we know has at least one
        ;; corner overlapping the window.
        ;;
        ;; Cases (#=icon, %=result, :=window)
        ;;
        ;; .  1 ::::    4 ::::    7 ::::
        ;; .    ::::      ::::      ::::
        ;; .    :::##     :##:     %#:::
        ;; .       %#      %%      %#
        ;; .
        ;; .  2 ::::    5 ::::    8 ::::
        ;; .    :::#%     :##:     %#:::
        ;; .    :::#%     :##:     %#:::
        ;; .    ::::      ::::      ::::
        ;; .
        ;; .       %#      %%      %#
        ;; .  3 :::##   6 :##:   9 %#:::
        ;; .    ::::      ::::      ::::
        ;; .    ::::      ::::      ::::

        copy16  cr_r, stash_r   ; in case this turns out to be case 2

        ;; Cases 7/8/9 (and done)
        ;; if (win_l > cr_l)
        ;; . cr_r = win_l - 1
    IF s16 win_l > cr_l
        sub16   win_l, #1, cr_r
        jmp     reclip
    END_IF

        ;; Cases 1/2/3 (and continue below)
        ;; if (cr_r > win_r)
        ;; . cr_r = win_r
    IF s16 cr_r > win_r
        copy16  win_r, cr_r
        ;; in case 2 this will be reset
    END_IF

        ;; Cases 3/6 (and done)
        ;; if (win_t > cr_t)
        ;; . cr_b = win_t - 1
    IF s16 win_t > cr_t
        sub16   win_t, #1, cr_b
        jmp     reclip
    END_IF

        ;; Cases 1/4 (and done)
        ;; if (win_b < cr_b)
        ;; . cr_t = win_b + 1
    IF s16 win_b < cr_b
        ldxy    win_b
        inxy
        stxy    cr_t
        jmp     reclip
    END_IF

        ;; Case 2
        ;; if (win_r < stash_r)
        ;; . cr_l = win_r + 1
        ;; . cr_r = stash_r
    IF s16 win_r <= stash_r
        ldxy    win_r
        inxy
        stxy    cr_l
        copy16  stash_r, cr_r
        jmp     reclip
    END_IF

        ;; Case 5 - done!
        ;; ... with this clip rect, but whole icon may need more painting.
        jmp     reentry

        ;; --------------------------------------------------

is_degenerate:
        scmp16  cr_r, cr_l      ; result in N
        rts

.endproc ; CalcWindowIntersectionsImpl
CalcWindowIntersections := CalcWindowIntersectionsImpl::start

;;; ============================================================
;;; Used when doing clipped drawing to map viewport and icon
;;; being drawn back to window coordinates, so that shade
;;; patterns are correct.

.proc OffsetPortAndIcon
        lda     clip_window_id
        RTS_IF ZERO

        clip_dx := clip_coords + MGTK::Point::xcoord
        clip_dy := clip_coords + MGTK::Point::ycoord

        ldxy    clip_dx
        addxy   portbits::maprect::x1
        addxy   portbits::maprect::x2
        addxy   bitmap_rect+MGTK::Rect::x1
        addxy   bitmap_rect+MGTK::Rect::x2 ; `bitmap_rect` used for dimming
        addxy   label_rect+MGTK::Rect::x1  ; x2 not used for clipping

        ldxy    clip_dy
        addxy   portbits::maprect::y1
        addxy   portbits::maprect::y2
        addxy   bitmap_rect+MGTK::Rect::y1
        addxy   bitmap_rect+MGTK::Rect::y2 ; `bitmap_rect` used for dimming
        addxy   label_rect+MGTK::Rect::y1  ; y2 not used for clipping

        MGTK_CALL MGTK::SetPortBits, portbits

        ;; Invert for the next call
        ldx     #2              ; loop over dimensions
    DO
        sub16   #0, clip_coords,x, clip_coords,x
    WHILE dex : dex : POS       ; next dimension
        rts
.endproc ; OffsetPortAndIcon

;;; ============================================================
;;; Used/Free icon map
;;; ============================================================

;;; Find first available free icon in the map; if
;;; available, mark it and return index+1.

.proc AllocateIcon
        ;; Search for first byte with a set (available) bit
        ldx     #0
    DO
        lda     free_icon_map,x
        BREAK_IF NOT_ZERO
        inx
    WHILE NOT_ZERO              ; always

        ;; X has byte offset - turn into index
        pha                     ; A = table byte
        txa                     ; X = offset
        asl                     ; *= 8
        asl
        asl
        tax                     ; X = index

        ;; Add in the bit offset
        pla                     ; A = table byte
        dex
    DO
        inx
        ror
    WHILE CC                    ; clear = in use
        txa

        ;; Mark it used
        pha
        jsr     IconMapIndexToOffsetMask
        eor     #$FF
        and     free_icon_map,x ; clear bit to mark used
        sta     free_icon_map,x

        pla
        rts
.endproc ; AllocateIcon

;;; Mark the specified icon as free

.proc FreeIcon
        jsr     IconMapIndexToOffsetMask
        ora     free_icon_map,x ; set bit to mark free
        sta     free_icon_map,x
        rts
.endproc ; FreeIcon

;;; Input: A = icon num (1...127)
;;; Output: X = index in `free_icon_map`, A = bit mask (e.g. %0001000)
.proc IconMapIndexToOffsetMask
        pha                     ; A = index
        and     #7
        tax
        ldy     table,x         ; Y = mask

        pla                     ; A = index
        lsr                     ; /= 8
        lsr
        lsr
        tax                     ; X = offset

        tya                     ; A = mask
        rts

table:  .byte   1<<0, 1<<1, 1<<2, 1<<3, 1<<4, 1<<5, 1<<6, 1<<7

.endproc ; IconMapIndexToOffsetMask

;;; Each byte represents 8 icons. id 0 is unused.
free_icon_map:
        .byte   $FE, $FF, $FF, $FF, $FF, $FF, $FF, $FF
        .byte   $FF, $FF, $FF, $FF, $FF, $FF, $FF, $FF
        ASSERT_TABLE_SIZE free_icon_map, (::kMaxIconCount + 7)/8

;;; ============================================================

.proc InitSetIconPort
        MGTK_CALL MGTK::InitPort, icon_grafport
        MGTK_CALL MGTK::SetPort, icon_grafport
        rts
.endproc ; InitSetIconPort

;;; ============================================================

.endscope ; icontk
