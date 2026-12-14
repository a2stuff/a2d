;;; ============================================================
;;; MouseGraphics ToolKit
;;; ============================================================

.scope mgtk
        MGTKEntry := *

kScreenWidth    = 560
kScreenHeight   = 192

;;; ============================================================

;;; ZP Usage

        params_addr     := $80

        ;; $8A initialized same way as current port (see $01 IMPL)


        ;; $A8          - Menu count

        ;; $A9-$AA      - Address of current winfo
        ;; $AB-...      - Copy of first 12 bytes of current winfo

        ;; $D0-$F3      - Current GrafPort
        ;;  $D0-$DF      - portmap
        ;;   $D0-D3       - viewloc (x/y words)
        ;;   $D4-D5       - mapbits - screen address = $2000
        ;;   $D6-D7       - mapwidth - screen stride = $80
        ;;   $D8-DF       - maprect (x1/y1/x2/y2)
        ;;  $E0-$E7      - penpattern
        ;;  $E8-$E9      - colormasks (AND, OR)
        ;;  $EA-$ED      - penloc (x/y words)
        ;;  $EE-$EF      - penwidth/penheight
        ;;  $F0          - penmode
        ;;  $F1          - textback
        ;;  $F2-$F3      - textfont

        ;;  $F4-$F5      - Active port (???)
        ;;  $F6-$FA      - fill_eor_mask/x_offset/y_offset
        ;;  $FB-$FC      - glyph widths
        ;;  $FD          - font type (0=regular, $80=double width)
        ;;  $FE          - last glyph index (count is this + 1)
        ;;  $FF          - glyph height

        current_grafport          := $D0
        current_portmap           := $D0
        current_viewloc_x         := $D0
        current_viewloc_y         := $D2
        current_mapbits           := $D4
        current_mapwidth          := $D6
        current_maprect_x1        := $D8
        current_maprect_y1        := $DA
        current_maprect_x2        := $DC
        current_maprect_y2        := $DE
        current_penpattern        := $E0
        current_colormasks        := $E8
        current_colormask_and     := $E8
        current_colormasks_or     := $E9
        current_penloc            := $EA
        current_penloc_x          := $EA
        current_penloc_y          := $EC
        current_pensize           := $EE
        current_penwidth          := $EE
        current_penheight         := $EF
        current_penmode           := $F0
        current_textback          := $F1
        current_textfont          := $F2

        active_port     := $F4  ; address of live port block

        fill_eor_mask   := $F6
        x_offset        := $F7
        y_offset        := $F9

        glyph_widths    := $FB  ; address
        glyph_type      := $FD  ; 0=regular, $80=double width
        glyph_last      := $FE  ; last glyph index
        glyph_height_p  := $FF  ; glyph height


;;; ============================================================
;;; MGTK

.proc Dispatch
        lda     LOWSCR
        sta     SET80STORE

    IF bit preserve_zp_flag : NS ; save ZP?
        ;; Save $80...$FF, swap in what MGTK needs at $F4...$FF
        COPY_BYTES $80, $80, zp_saved
        COPY_BYTES $C, active_saved, active_port
        jsr     ApplyActivePortToPort
    END_IF

        ;; Adjust stack to account for params and stash address at
        ;; params_addr.
        pla
        sta     params_addr
        clc
        adc     #<3
        tax
        pla
        sta     params_addr+1
        adc     #>3
        phax

        tsx
        stx     stack_ptr_stash

        ldy     #1              ; Command index
        lda     (params_addr),y
        asl     a
        tax                     ; X = command index * 2
        copy16  jump_table,x, jump_addr
                                ; not copylohi because parm table
                                ; is cleaner as words not bytes
        iny                     ; Point params_addr at params
        lda     (params_addr),y
        pha
        iny
        lda     (params_addr),y
        sta     params_addr+1
        pla
        sta     params_addr

        ;; Param length format is a byte pair;
        ;; * first byte is ZP address to copy bytes to
        ;; * second byte's high bit is "hide cursor" flag
        ;; * rest of second byte is # bytes to copy

        ldy     param_lengths+1,x ; Check "hide cursor" flag
    IF NS
      IF bit desktop_initialized_flag : NS
        txa                     ; if high bit was set, stash
        pha                     ; registers and params_addr and then
        tya                     ; hide cursor
        pha

       IF bit cursor_shield_count : NC; unless globally overridden!
        lda     params_addr
        pha
        lda     params_addr+1
        pha
        dec     autohide_cursor_flag ; set flag
        jsr     HideCursorImpl
        pla
        sta     params_addr+1
        pla
        sta     params_addr
       END_IF

        pla
        and     #$7F            ; clear high bit in length count
        tay                     ; Y = length
        pla
        tax                     ; X = command index * 2
      END_IF
    END_IF

        ;; Copy params (X = index * 2, Y = length)
        lda     param_lengths,x ; ZP offset for params
    IF NOT ZERO
        sta     store_addr
        dey
      DO
        lda     (params_addr),y
        store_addr := *+1
        sta     SELF_MODIFIED_BYTE,y
      WHILE dey : POS
    END_IF

        jump_addr := *+1
        jsr     $FFFF           ; the actual call

        ;; Exposed for routines to call directly
cleanup:

    IF bit desktop_initialized_flag : NS
      IF bit autohide_cursor_flag : NS
        inc     autohide_cursor_flag ; clear flag
        jsr     ShowCursorImpl
      END_IF
    END_IF

    IF bit preserve_zp_flag : NS
        jsr     ApplyPortToActivePort
        COPY_BYTES $C, active_port, active_saved
        COPY_BYTES $80, zp_saved, $80
    END_IF

        ;; default is to return with A=0
        lda     #0

rts1:   rts

autohide_cursor_flag:
        .byte   0
.endproc ; Dispatch

;;; ============================================================
;;; Routines can jmp here to exit with A set

exit_with_a:
        pha
        jsr     Dispatch::cleanup
        pla
        ldx     stack_ptr_stash
        txs
        ldy     #$FF
        rts

        ;; Macro for exit_with_a

.macro EXIT_CALL arg
        lda     #arg
        jmp     exit_with_a
.endmacro

;;; ============================================================
;;; Copy port params (36 bytes) to/from active port addr

.proc ApplyActivePortToPort
        ldy     #.sizeof(MGTK::GrafPort)-1
:       lda     (active_port),y
        sta     current_grafport,y
        dey
        bpl     :-
        rts
.endproc ; ApplyActivePortToPort

.proc ApplyPortToActivePort
        ldy     #.sizeof(MGTK::GrafPort)-1
:       lda     current_grafport,y
        sta     (active_port),y
        dey
        bpl     :-
        rts
.endproc ; ApplyPortToActivePort

;;; ============================================================
;;; Jump table for MGTK entry point calls

        ;; jt_rts can be used if the only thing the
        ;; routine needs to do is copy params into
        ;; the zero page (port)
        jt_rts := Dispatch::rts1

jump_table:
        .addr   jt_rts              ; $00 NoOp

        ;; ----------------------------------------
        ;; Graphics Primitives


        ;; Initialization Commands
        .addr   InitGrafImpl        ; $01 InitGraf
        .addr   SetSwitchesImpl     ; $02 SetSwitches

        ;; GrafPort Commands
        .addr   InitPortImpl        ; $03 InitPort
        .addr   SetPortImpl         ; $04 SetPort
        .addr   GetPortImpl         ; $05 GetPort
        .addr   SetPortBitsImpl     ; $06 SetPortBits
        .addr   SetPenModeImpl      ; $07 SetPenMode
        .addr   SetPatternImpl      ; $08 SetPattern
        .addr   jt_rts              ; $09 SetColorMasks
        .addr   jt_rts              ; $0A SetPenSize
        .addr   SetFontImpl         ; $0B SetFont
        .addr   jt_rts              ; $0C SetTextBG

        ;; Drawing Commands
        .addr   MoveImpl            ; $0D Move
        .addr   jt_rts              ; $0E MoveTo
        .addr   LineImpl            ; $0F Line
        .addr   LineToImpl          ; $10 LineTo
        .addr   PaintRectImpl       ; $11 PaintRect
        .addr   FrameRectImpl       ; $12 FrameRect
        .addr   InRectImpl          ; $13 InRect
        .addr   PaintBitsImpl       ; $14 PaintBits
        .addr   PaintPolyImpl       ; $15 PaintPoly
        .addr   FramePolyImpl       ; $16 FramePoly
        .addr   InPolyImpl          ; $17 InPoly

        ;; Text Commands
        .addr   TextWidthImpl       ; $18 TextWidth
        .addr   DrawTextImpl        ; $19 DrawText

        ;; Utility Commands
        .addr   SetZP1Impl          ; $1A SetZP1
        .addr   SetZP2Impl          ; $1B SetZP2
        .addr   VersionImpl         ; $1C Version

        ;; ----------------------------------------
        ;; MouseGraphics ToolKit

        ;; Initialization Calls
        .addr   StartDeskTopImpl    ; $1D StartDeskTop
        .addr   StopDeskTopImpl     ; $1E StopDeskTop
        .addr   SetUserHookImpl     ; $1F SetUserHook
        .addr   AttachDriverImpl    ; $20 AttachDriver
        .addr   ScaleMouseImpl      ; $21 ScaleMouseImpl
        .addr   KeyboardMouse       ; $22 KeyboardMouse
        .addr   GetIntHandlerImpl   ; $23 GetIntHandler

        ;; Cursor Manager Calls
        .addr   SetCursorImpl       ; $24 SetCursor
        .addr   ShowCursorImpl      ; $25 ShowCursor
        .addr   HideCursorImpl      ; $26 HideCursor
        .addr   ObscureCursorImpl   ; $27 ObscureCursor
        .addr   GetCursorAdrImpl    ; $28 GetCursorAdr

        ;; Event Manager Calls
        .addr   CheckEventsImpl     ; $29 CheckEvents
        .addr   GetEventImpl        ; $2A GetEvent
        .addr   FlushEventsImpl     ; $2B FlushEvents
        .addr   PeekEventImpl       ; $2C PeekEvent
        .addr   PostEventImpl       ; $2D PostEvent
        .addr   SetKeyEventImpl     ; $2E SetKeyEvent

        ;; Menu Manager Calls
        .addr   InitMenuImpl        ; $2F InitMenu
        .addr   SetMenuImpl         ; $30 SetMenu
        .addr   MenuSelectImpl      ; $31 MenuSelect
        .addr   MenuKeyImpl         ; $32 MenuKey
        .addr   HiliteMenuImpl      ; $33 HiliteMenu
        .addr   DisableMenuImpl     ; $34 DisableMenu
        .addr   DisableItemImpl     ; $35 DisableItem
        .addr   CheckItemImpl       ; $36 CheckItem
        .addr   SetMarkImpl         ; $37 SetMark

        ;; Window Manager Calls
        .addr   OpenWindowImpl      ; $38 OpenWindow
        .addr   CloseWindowImpl     ; $39 CloseWindow
        .addr   CloseAllImpl        ; $3A CloseAll
        .addr   GetWinPtrImpl       ; $3B GetWinPtr
        .addr   GetWinPortImpl      ; $3C GetWinPort
        .addr   SetWinPortImpl      ; $3D SetWinPort
        .addr   BeginUpdateImpl     ; $3E BeginUpdate
        .addr   EndUpdateImpl       ; $3F EndUpdate
        .addr   FindWindowImpl      ; $40 FindWindow
        .addr   FrontWindowImpl     ; $41 FrontWindow
        .addr   SelectWindowImpl    ; $42 SelectWindow
        .addr   TrackGoAwayImpl     ; $43 TrackGoAway
        .addr   DragWindowImpl      ; $44 DragWindow
        .addr   GrowWindowImpl      ; $45 GrowWindow
        .addr   ScreenToWindowImpl  ; $46 ScreenToWindow
        .addr   WindowToScreenImpl  ; $47 WindowToScreenImpl

        ;; Control Manager Calls
        .addr   FindControlImpl     ; $48 FindControl
        .addr   SetCtlMaxImpl       ; $49 SetCtlMax
        .addr   TrackThumbImpl      ; $4A TrackThumb
        .addr   UpdateThumbImpl     ; $4B UpdateThumb
        .addr   ActivateCtlImpl     ; $4C ActivateCtl

        ;; ----------------------------------------
        ;; Extra Calls

        .addr   BitBltImpl          ; $4D BitBlt
        .addr   GetDeskPatImpl      ; $4E GetDeskPat
        .addr   SetDeskPatImpl      ; $4F SetDeskPat
        .addr   DrawMenuBarImpl     ; $50 DrawMenuBar
        .addr   GetWinFrameRectImpl ; $51 GetWinFrameRect
        .addr   RedrawDeskTopImpl   ; $52 RedrawDeskTop
        .addr   FindControlExImpl   ; $53 FindControlEx
        .addr   FlashMenuBarImpl    ; $54 FlashMenuBar
        .addr   SaveScreenRectImpl  ; $55 SaveScreenRect
        .addr   RestoreScreenRectImpl ; $56 RestoreScreenRect
        .addr   InflateRectImpl     ; $57 InflateRect
        .addr   UnionRectsImpl      ; $58 UnionRects
        .addr   MulDivImpl          ; $59 MulDiv
        .addr   ShieldCursorImpl    ; $5A ShieldCursor
        .addr   UnshieldCursorImpl  ; $5B UnshieldCursor
        .addr   StringWidthImpl     ; $5C StringWidth
        .addr   DrawStringImpl      ; $5D DrawString
        .addr   WaitVBLImpl         ; $5E WaitVBL
        .addr   DrawTextRightImpl   ; $5F DrawTextRight
        .addr   DrawStringRightImpl ; $60 DrawStringRight
        .addr   DrawTextCenteredImpl   ; $61 DrawTextCentered
        .addr   DrawStringCenteredImpl ; $62 DrawStringCentered

        ;; Entry point param lengths
        ;; (length, ZP destination, hide cursor flag)
param_lengths:

.macro PARAM_DEFN length, zp, cursor
        .byte zp, ((length) | ((cursor) << 7))
.endmacro

        ;; Primitives that draw must either hide or shield the cursor.
        kCursorIgnore = 0       ; does not draw, or non-primitive
        kCursorHide   = 1
        kCursorShield = 0       ; for documentation purposes

        ;; ----------------------------------------
        ;; Graphics Primitives
        PARAM_DEFN  0, $00, kCursorIgnore                ; $00 NoOp

        ;; Initialization
        PARAM_DEFN  0, $00, kCursorIgnore                ; $01 InitGraf
        PARAM_DEFN  1, $82, kCursorIgnore                ; $02 SetSwitches

        ;; GrafPort
        PARAM_DEFN  0, $00, kCursorIgnore                ; $03 InitPort
        PARAM_DEFN 36, current_grafport, kCursorIgnore   ; $04 SetPort
        PARAM_DEFN  0, $00, kCursorIgnore                ; $05 GetPort
        PARAM_DEFN 16, current_portmap, kCursorIgnore    ; $06 SetPortBits
        PARAM_DEFN  1, current_penmode, kCursorIgnore    ; $07 SetPenMode
        PARAM_DEFN  8, current_penpattern, kCursorIgnore ; $08 SetPattern
        PARAM_DEFN  2, current_colormasks, kCursorIgnore ; $09 SetColorMasks
        PARAM_DEFN  2, current_pensize, kCursorIgnore    ; $0A SetPenSize
        PARAM_DEFN  0, $00, kCursorIgnore                ; $0B SetFont
        PARAM_DEFN  1, current_textback, kCursorIgnore   ; $0C SetTextBG

        ;; Drawing
        PARAM_DEFN  4, $A1, kCursorIgnore                ; $0D Move
        PARAM_DEFN  4, current_penloc, kCursorIgnore     ; $0E MoveTo
        PARAM_DEFN  4, $A1, kCursorHide                  ; $0F Line
        PARAM_DEFN  4, $92, kCursorHide                  ; $10 LineTo
        PARAM_DEFN  8, $92, kCursorShield                ; $11 PaintRect
        PARAM_DEFN  8, $9F, kCursorShield                ; $12 FrameRect
        PARAM_DEFN  8, $92, kCursorIgnore                ; $13 InRect
        PARAM_DEFN 16, $8A, kCursorShield                ; $14 PaintBits
        PARAM_DEFN  0, $00, kCursorHide                  ; $15 PaintPoly
        PARAM_DEFN  0, $00, kCursorHide                  ; $16 FramePoly
        PARAM_DEFN  0, $00, kCursorIgnore                ; $17 InPoly

        ;; Text
        PARAM_DEFN  3, $A1, kCursorIgnore                ; $18 TextWidth
        PARAM_DEFN  3, $A1, kCursorShield                ; $19 DrawText

        ;; Utility
        PARAM_DEFN  1, $82, kCursorIgnore                ; $1A SetZP1
        PARAM_DEFN  1, $82, kCursorIgnore                ; $1B SetZP2
        PARAM_DEFN  0, $00, kCursorIgnore                ; $1C Version

        ;; ----------------------------------------
        ;; MouseGraphics ToolKit Calls

        ;; Initialization
        PARAM_DEFN 12, $82, kCursorIgnore                ; $1D StartDeskTop
        PARAM_DEFN  0, $00, kCursorIgnore                ; $1E StopDeskTop
        PARAM_DEFN  3, $82, kCursorIgnore                ; $1F SetUserHook
        PARAM_DEFN  2, $82, kCursorIgnore                ; $20 AttachDriver
        PARAM_DEFN  2, $82, kCursorIgnore                ; $21 ScaleMouse
        PARAM_DEFN  0, $00, kCursorIgnore                ; $22 KeyboardMouse
        PARAM_DEFN  0, $00, kCursorIgnore                ; $23 GetIntHandler

        ;; Cursor Manager
        PARAM_DEFN  0, $00, kCursorIgnore                ; $24 SetCursor
        PARAM_DEFN  0, $00, kCursorIgnore                ; $25 ShowCursor
        PARAM_DEFN  0, $00, kCursorIgnore                ; $26 HideCursor
        PARAM_DEFN  0, $00, kCursorIgnore                ; $27 ObscureCursor
        PARAM_DEFN  0, $00, kCursorIgnore                ; $28 GetCursorAdr

        ;; Event Manager
        PARAM_DEFN  0, $00, kCursorIgnore                ; $29 CheckEvents
        PARAM_DEFN  0, $00, kCursorIgnore                ; $2A GetEvent
        PARAM_DEFN  0, $00, kCursorIgnore                ; $2B FlushEvents
        PARAM_DEFN  0, $00, kCursorIgnore                ; $2C PeekEvent
        PARAM_DEFN  5, $82, kCursorIgnore                ; $2D PostEvent
        PARAM_DEFN  1, $82, kCursorIgnore                ; $2E SetKeyEvent

        ;; Menu Manager
        PARAM_DEFN  4, $82, kCursorIgnore                ; $2F InitMenu
        PARAM_DEFN  0, $00, kCursorIgnore                ; $30 SetMenu
        PARAM_DEFN  0, $00, kCursorIgnore                ; $31 MenuSelect
        PARAM_DEFN  4, $C7, kCursorIgnore                ; $32 MenuKey
        PARAM_DEFN  1, $C7, kCursorIgnore                ; $33 HiliteMenu
        PARAM_DEFN  2, $C7, kCursorIgnore                ; $34 DisableMenu
        PARAM_DEFN  3, $C7, kCursorIgnore                ; $35 DisableItem
        PARAM_DEFN  3, $C7, kCursorIgnore                ; $36 CheckItem
        PARAM_DEFN  4, $C7, kCursorIgnore                ; $37 SetMark

        ;; Window Manager
        PARAM_DEFN  0, $00, kCursorIgnore                ; $38 OpenWindow
        PARAM_DEFN  1, $82, kCursorIgnore                ; $39 CloseWindow
        PARAM_DEFN  0, $00, kCursorIgnore                ; $3A CloseAll
        PARAM_DEFN  1, $82, kCursorIgnore                ; $3B GetWinPtr
        PARAM_DEFN  3, $82, kCursorIgnore                ; $3C GetWinPort
        PARAM_DEFN  2, $82, kCursorIgnore                ; $3D SetWinPort
        PARAM_DEFN  1, $82, kCursorIgnore                ; $3E BeginUpdate
        PARAM_DEFN  1, $82, kCursorIgnore                ; $3F EndUpdate
        PARAM_DEFN  4, current_penloc, kCursorIgnore     ; $40 FindWindow
        PARAM_DEFN  0, $00, kCursorIgnore                ; $41 FrontWindow
        PARAM_DEFN  1, $82, kCursorIgnore                ; $42 SelectWindow
        PARAM_DEFN  0, $00, kCursorIgnore                ; $43 TrackGoAway
        PARAM_DEFN  5, $82, kCursorIgnore                ; $44 DragWindow
        PARAM_DEFN  5, $82, kCursorIgnore                ; $45 GrowWindow
        PARAM_DEFN  5, $82, kCursorIgnore                ; $46 ScreenToWindow
        PARAM_DEFN  5, $82, kCursorIgnore                ; $47 WindowToScreen

        ;; Control Manager
        PARAM_DEFN  4, current_penloc, kCursorIgnore     ; $48 FindControl
        PARAM_DEFN  2, $82, kCursorIgnore                ; $49 SetCtlMax
        PARAM_DEFN  5, $82, kCursorIgnore                ; $4A TrackThumb
        PARAM_DEFN  2, $8C, kCursorIgnore                ; $4B UpdateThumb
        PARAM_DEFN  2, $8C, kCursorIgnore                ; $4C ActivateCtl

        ;; ----------------------------------------
        ;; Extra Calls

        PARAM_DEFN 16, $8A, kCursorShield                ; $4D BitBlt*
        PARAM_DEFN  0, $00, kCursorIgnore                ; $4E GetDeskPat
        PARAM_DEFN  0, $00, kCursorIgnore                ; $4F SetDeskPat
        PARAM_DEFN  0, $00, kCursorIgnore                ; $50 DrawMenuBar
        PARAM_DEFN  5, $82, kCursorIgnore                ; $51 GetWinFrameRect
        PARAM_DEFN  0, $00, kCursorIgnore                ; $52 RedrawDeskTop
        PARAM_DEFN  7, $82, kCursorIgnore                ; $53 FindControlEx
        PARAM_DEFN  0, $00, kCursorIgnore                ; $54 FlashMenuBar
        PARAM_DEFN  8, $92, kCursorShield                ; $55 SaveScreenRect*
        PARAM_DEFN  8, $92, kCursorShield                ; $56 RestoreScreenRect*
        PARAM_DEFN  6, $82, kCursorIgnore                ; $57 InflateRect
        PARAM_DEFN  4, $82, kCursorIgnore                ; $58 UnionRects
        PARAM_DEFN  6, $82, kCursorIgnore                ; $59 MulDiv
        PARAM_DEFN  8, $92, kCursorIgnore                ; $5A ShieldCursor
        PARAM_DEFN  0, $00, kCursorIgnore                ; $5B UnshieldCursor
        PARAM_DEFN  2, $A1, kCursorIgnore                ; $5C StringWidth*
        PARAM_DEFN  0, $00, kCursorShield                ; $5D DrawString*
        PARAM_DEFN  0, $00, kCursorIgnore                ; $5E WaitVBL
        PARAM_DEFN  3, $A1, kCursorShield                ; $5F DrawTextRight*
        PARAM_DEFN  0, $00, kCursorShield                ; $60 DrawStringRight*
        PARAM_DEFN  3, $A1, kCursorShield                ; $5F DrawTextCentered*
        PARAM_DEFN  0, $00, kCursorShield                ; $60 DrawStringCentered*

        ;; * = conceptually a graphics primitive

;;; ============================================================
;;; Pre-Shift Tables

shift_1_aux:
        .byte   $00,$02,$04,$06,$08,$0A,$0C,$0E
        .byte   $10,$12,$14,$16,$18,$1A,$1C,$1E
        .byte   $20,$22,$24,$26,$28,$2A,$2C,$2E
        .byte   $30,$32,$34,$36,$38,$3A,$3C,$3E
        .byte   $40,$42,$44,$46,$48,$4A,$4C,$4E
        .byte   $50,$52,$54,$56,$58,$5A,$5C,$5E
        .byte   $60,$62,$64,$66,$68,$6A,$6C,$6E
        .byte   $70,$72,$74,$76,$78,$7A,$7C,$7E
        .byte   $00,$02,$04,$06,$08,$0A,$0C,$0E
        .byte   $10,$12,$14,$16,$18,$1A,$1C,$1E
        .byte   $20,$22,$24,$26,$28,$2A,$2C,$2E
        .byte   $30,$32,$34,$36,$38,$3A,$3C,$3E
        .byte   $40,$42,$44,$46,$48,$4A,$4C,$4E
        .byte   $50,$52,$54,$56,$58,$5A,$5C,$5E
        .byte   $60,$62,$64,$66,$68,$6A,$6C,$6E
        .byte   $70,$72,$74,$76,$78,$7A,$7C,$7E

shift_1_main:
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $01,$01,$01,$01,$01,$01,$01,$01

shift_2_aux:
        .byte   $00,$04,$08,$0C,$10,$14,$18,$1C
        .byte   $20,$24,$28,$2C,$30,$34,$38,$3C
        .byte   $40,$44,$48,$4C,$50,$54,$58,$5C
        .byte   $60,$64,$68,$6C,$70,$74,$78,$7C
        .byte   $00,$04,$08,$0C,$10,$14,$18,$1C
        .byte   $20,$24,$28,$2C,$30,$34,$38,$3C
        .byte   $40,$44,$48,$4C,$50,$54,$58,$5C
        .byte   $60,$64,$68,$6C,$70,$74,$78,$7C
        .byte   $00,$04,$08,$0C,$10,$14,$18,$1C
        .byte   $20,$24,$28,$2C,$30,$34,$38,$3C
        .byte   $40,$44,$48,$4C,$50,$54,$58,$5C
        .byte   $60,$64,$68,$6C,$70,$74,$78,$7C
        .byte   $00,$04,$08,$0C,$10,$14,$18,$1C
        .byte   $20,$24,$28,$2C,$30,$34,$38,$3C
        .byte   $40,$44,$48,$4C,$50,$54,$58,$5C
        .byte   $60,$64,$68,$6C,$70,$74,$78,$7C

shift_2_main:
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $02,$02,$02,$02,$02,$02,$02,$02
        .byte   $02,$02,$02,$02,$02,$02,$02,$02
        .byte   $02,$02,$02,$02,$02,$02,$02,$02
        .byte   $02,$02,$02,$02,$02,$02,$02,$02
        .byte   $03,$03,$03,$03,$03,$03,$03,$03
        .byte   $03,$03,$03,$03,$03,$03,$03,$03
        .byte   $03,$03,$03,$03,$03,$03,$03,$03
        .byte   $03,$03,$03,$03,$03,$03,$03,$03

shift_3_aux:
        .byte   $00,$08,$10,$18,$20,$28,$30,$38
        .byte   $40,$48,$50,$58,$60,$68,$70,$78
        .byte   $00,$08,$10,$18,$20,$28,$30,$38
        .byte   $40,$48,$50,$58,$60,$68,$70,$78
        .byte   $00,$08,$10,$18,$20,$28,$30,$38
        .byte   $40,$48,$50,$58,$60,$68,$70,$78
        .byte   $00,$08,$10,$18,$20,$28,$30,$38
        .byte   $40,$48,$50,$58,$60,$68,$70,$78
        .byte   $00,$08,$10,$18,$20,$28,$30,$38
        .byte   $40,$48,$50,$58,$60,$68,$70,$78
        .byte   $00,$08,$10,$18,$20,$28,$30,$38
        .byte   $40,$48,$50,$58,$60,$68,$70,$78
        .byte   $00,$08,$10,$18,$20,$28,$30,$38
        .byte   $40,$48,$50,$58,$60,$68,$70,$78
        .byte   $00,$08,$10,$18,$20,$28,$30,$38
        .byte   $40,$48,$50,$58,$60,$68,$70,$78

shift_3_main:
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $02,$02,$02,$02,$02,$02,$02,$02
        .byte   $02,$02,$02,$02,$02,$02,$02,$02
        .byte   $03,$03,$03,$03,$03,$03,$03,$03
        .byte   $03,$03,$03,$03,$03,$03,$03,$03
        .byte   $04,$04,$04,$04,$04,$04,$04,$04
        .byte   $04,$04,$04,$04,$04,$04,$04,$04
        .byte   $05,$05,$05,$05,$05,$05,$05,$05
        .byte   $05,$05,$05,$05,$05,$05,$05,$05
        .byte   $06,$06,$06,$06,$06,$06,$06,$06
        .byte   $06,$06,$06,$06,$06,$06,$06,$06
        .byte   $07,$07,$07,$07,$07,$07,$07,$07
        .byte   $07,$07,$07,$07,$07,$07,$07,$07

shift_4_aux:
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70
        .byte   $00,$10,$20,$30,$40,$50,$60,$70

shift_4_main:
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $01,$01,$01,$01,$01,$01,$01,$01
        .byte   $02,$02,$02,$02,$02,$02,$02,$02
        .byte   $03,$03,$03,$03,$03,$03,$03,$03
        .byte   $04,$04,$04,$04,$04,$04,$04,$04
        .byte   $05,$05,$05,$05,$05,$05,$05,$05
        .byte   $06,$06,$06,$06,$06,$06,$06,$06
        .byte   $07,$07,$07,$07,$07,$07,$07,$07
        .byte   $08,$08,$08,$08,$08,$08,$08,$08
        .byte   $09,$09,$09,$09,$09,$09,$09,$09
        .byte   $0A,$0A,$0A,$0A,$0A,$0A,$0A,$0A
        .byte   $0B,$0B,$0B,$0B,$0B,$0B,$0B,$0B
        .byte   $0C,$0C,$0C,$0C,$0C,$0C,$0C,$0C
        .byte   $0D,$0D,$0D,$0D,$0D,$0D,$0D,$0D
        .byte   $0E,$0E,$0E,$0E,$0E,$0E,$0E,$0E
        .byte   $0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F

shift_5_aux:
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60
        .byte   $00,$20,$40,$60,$00,$20,$40,$60

shift_5_main:
        .byte   $00,$00,$00,$00,$01,$01,$01,$01
        .byte   $02,$02,$02,$02,$03,$03,$03,$03
        .byte   $04,$04,$04,$04,$05,$05,$05,$05
        .byte   $06,$06,$06,$06,$07,$07,$07,$07
        .byte   $08,$08,$08,$08,$09,$09,$09,$09
        .byte   $0A,$0A,$0A,$0A,$0B,$0B,$0B,$0B
        .byte   $0C,$0C,$0C,$0C,$0D,$0D,$0D,$0D
        .byte   $0E,$0E,$0E,$0E,$0F,$0F,$0F,$0F
        .byte   $10,$10,$10,$10,$11,$11,$11,$11
        .byte   $12,$12,$12,$12,$13,$13,$13,$13
        .byte   $14,$14,$14,$14,$15,$15,$15,$15
        .byte   $16,$16,$16,$16,$17,$17,$17,$17
        .byte   $18,$18,$18,$18,$19,$19,$19,$19
        .byte   $1A,$1A,$1A,$1A,$1B,$1B,$1B,$1B
        .byte   $1C,$1C,$1C,$1C,$1D,$1D,$1D,$1D
        .byte   $1E,$1E,$1E,$1E,$1F,$1F,$1F,$1F

shift_6_aux:
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40
        .byte   $00,$40,$00,$40,$00,$40,$00,$40

shift_6_main:
        .byte   $00,$00,$01,$01,$02,$02,$03,$03
        .byte   $04,$04,$05,$05,$06,$06,$07,$07
        .byte   $08,$08,$09,$09,$0A,$0A,$0B,$0B
        .byte   $0C,$0C,$0D,$0D,$0E,$0E,$0F,$0F
        .byte   $10,$10,$11,$11,$12,$12,$13,$13
        .byte   $14,$14,$15,$15,$16,$16,$17,$17
        .byte   $18,$18,$19,$19,$1A,$1A,$1B,$1B
        .byte   $1C,$1C,$1D,$1D,$1E,$1E,$1F,$1F
        .byte   $20,$20,$21,$21,$22,$22,$23,$23
        .byte   $24,$24,$25,$25,$26,$26,$27,$27
        .byte   $28,$28,$29,$29,$2A,$2A,$2B,$2B
        .byte   $2C,$2C,$2D,$2D,$2E,$2E,$2F,$2F
        .byte   $30,$30,$31,$31,$32,$32,$33,$33
        .byte   $34,$34,$35,$35,$36,$36,$37,$37
        .byte   $38,$38,$39,$39,$3A,$3A,$3B,$3B
        .byte   $3C,$3C,$3D,$3D,$3E,$3E,$3F,$3F

div7_table:
        .byte   $00,$00,$00,$00,$00,$00,$00
        .byte   $01,$01,$01,$01,$01,$01,$01,$02
        .byte   $02,$02,$02,$02,$02,$02,$03,$03
        .byte   $03,$03,$03,$03,$03,$04,$04,$04
        .byte   $04,$04,$04,$04,$05,$05,$05,$05
        .byte   $05,$05,$05,$06,$06,$06,$06,$06
        .byte   $06,$06,$07,$07,$07,$07,$07,$07
        .byte   $07,$08,$08,$08,$08,$08,$08,$08
        .byte   $09,$09,$09,$09,$09,$09,$09,$0A
        .byte   $0A,$0A,$0A,$0A,$0A,$0A,$0B,$0B
        .byte   $0B,$0B,$0B,$0B,$0B,$0C,$0C,$0C
        .byte   $0C,$0C,$0C,$0C,$0D,$0D,$0D,$0D
        .byte   $0D,$0D,$0D,$0E,$0E,$0E,$0E,$0E
        .byte   $0E,$0E,$0F,$0F,$0F,$0F,$0F,$0F
        .byte   $0F,$10,$10,$10,$10,$10,$10,$10
        .byte   $11,$11,$11,$11,$11,$11,$11,$12
        .byte   $12,$12,$12,$12,$12,$12,$13,$13
        .byte   $13,$13,$13,$13,$13,$14,$14,$14
        .byte   $14,$14,$14,$14,$15,$15,$15,$15
        .byte   $15,$15,$15,$16,$16,$16,$16,$16
        .byte   $16,$16,$17,$17,$17,$17,$17,$17
        .byte   $17,$18,$18,$18,$18,$18,$18,$18
        .byte   $19,$19,$19,$19,$19,$19,$19,$1A
        .byte   $1A,$1A,$1A,$1A,$1A,$1A,$1B,$1B
        .byte   $1B,$1B,$1B,$1B,$1B,$1C,$1C,$1C
        .byte   $1C,$1C,$1C,$1C,$1D,$1D,$1D,$1D
        .byte   $1D,$1D,$1D,$1E,$1E,$1E,$1E,$1E
        .byte   $1E,$1E,$1F,$1F,$1F,$1F,$1F,$1F
        .byte   $1F,$20,$20,$20,$20,$20,$20,$20
        .byte   $21,$21,$21,$21,$21,$21,$21,$22
        .byte   $22,$22,$22,$22,$22,$22,$23,$23
        .byte   $23,$23,$23,$23,$23,$24,$24,$24
        .byte   $24

mod7_table:
        .byte   $00,$01,$02,$03
        .byte   $04,$05,$06,$00,$01,$02,$03,$04
        .byte   $05,$06,$00,$01,$02,$03,$04,$05
        .byte   $06,$00,$01,$02,$03,$04,$05,$06
        .byte   $00,$01,$02,$03,$04,$05,$06,$00
        .byte   $01,$02,$03,$04,$05,$06,$00,$01
        .byte   $02,$03,$04,$05,$06,$00,$01,$02
        .byte   $03,$04,$05,$06,$00,$01,$02,$03
        .byte   $04,$05,$06,$00,$01,$02,$03,$04
        .byte   $05,$06,$00,$01,$02,$03,$04,$05
        .byte   $06,$00,$01,$02,$03,$04,$05,$06
        .byte   $00,$01,$02,$03,$04,$05,$06,$00
        .byte   $01,$02,$03,$04,$05,$06,$00,$01
        .byte   $02,$03,$04,$05,$06,$00,$01,$02
        .byte   $03,$04,$05,$06,$00,$01,$02,$03
        .byte   $04,$05,$06,$00,$01,$02,$03,$04
        .byte   $05,$06,$00,$01,$02,$03,$04,$05
        .byte   $06,$00,$01,$02,$03,$04,$05,$06
        .byte   $00,$01,$02,$03,$04,$05,$06,$00
        .byte   $01,$02,$03,$04,$05,$06,$00,$01
        .byte   $02,$03,$04,$05,$06,$00,$01,$02
        .byte   $03,$04,$05,$06,$00,$01,$02,$03
        .byte   $04,$05,$06,$00,$01,$02,$03,$04
        .byte   $05,$06,$00,$01,$02,$03,$04,$05
        .byte   $06,$00,$01,$02,$03,$04,$05,$06
        .byte   $00,$01,$02,$03,$04,$05,$06,$00
        .byte   $01,$02,$03,$04,$05,$06,$00,$01
        .byte   $02,$03,$04,$05,$06,$00,$01,$02
        .byte   $03,$04,$05,$06,$00,$01,$02,$03
        .byte   $04,$05,$06,$00,$01,$02,$03,$04
        .byte   $05,$06,$00,$01,$02,$03,$04,$05
        .byte   $06,$00,$01,$02,$03,$04,$05,$06
        .byte   $00,$01,$02,$03

;;; ============================================================

hires_table_lo:
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $80,$80,$80,$80,$80,$80,$80,$80
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $80,$80,$80,$80,$80,$80,$80,$80
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $80,$80,$80,$80,$80,$80,$80,$80
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $80,$80,$80,$80,$80,$80,$80,$80
        .byte   $28,$28,$28,$28,$28,$28,$28,$28
        .byte   $A8,$A8,$A8,$A8,$A8,$A8,$A8,$A8
        .byte   $28,$28,$28,$28,$28,$28,$28,$28
        .byte   $A8,$A8,$A8,$A8,$A8,$A8,$A8,$A8
        .byte   $28,$28,$28,$28,$28,$28,$28,$28
        .byte   $A8,$A8,$A8,$A8,$A8,$A8,$A8,$A8
        .byte   $28,$28,$28,$28,$28,$28,$28,$28
        .byte   $A8,$A8,$A8,$A8,$A8,$A8,$A8,$A8
        .byte   $50,$50,$50,$50,$50,$50,$50,$50
        .byte   $D0,$D0,$D0,$D0,$D0,$D0,$D0,$D0
        .byte   $50,$50,$50,$50,$50,$50,$50,$50
        .byte   $D0,$D0,$D0,$D0,$D0,$D0,$D0,$D0
        .byte   $50,$50,$50,$50,$50,$50,$50,$50
        .byte   $D0,$D0,$D0,$D0,$D0,$D0,$D0,$D0
        .byte   $50,$50,$50,$50,$50,$50,$50,$50
        .byte   $D0,$D0,$D0,$D0,$D0,$D0,$D0,$D0

hires_table_hi:
        .byte   $00,$04,$08,$0C,$10,$14,$18,$1C
        .byte   $00,$04,$08,$0C,$10,$14,$18,$1C
        .byte   $01,$05,$09,$0D,$11,$15,$19,$1D
        .byte   $01,$05,$09,$0D,$11,$15,$19,$1D
        .byte   $02,$06,$0A,$0E,$12,$16,$1A,$1E
        .byte   $02,$06,$0A,$0E,$12,$16,$1A,$1E
        .byte   $03,$07,$0B,$0F,$13,$17,$1B,$1F
        .byte   $03,$07,$0B,$0F,$13,$17,$1B,$1F
        .byte   $00,$04,$08,$0C,$10,$14,$18,$1C
        .byte   $00,$04,$08,$0C,$10,$14,$18,$1C
        .byte   $01,$05,$09,$0D,$11,$15,$19,$1D
        .byte   $01,$05,$09,$0D,$11,$15,$19,$1D
        .byte   $02,$06,$0A,$0E,$12,$16,$1A,$1E
        .byte   $02,$06,$0A,$0E,$12,$16,$1A,$1E
        .byte   $03,$07,$0B,$0F,$13,$17,$1B,$1F
        .byte   $03,$07,$0B,$0F,$13,$17,$1B,$1F
        .byte   $00,$04,$08,$0C,$10,$14,$18,$1C
        .byte   $00,$04,$08,$0C,$10,$14,$18,$1C
        .byte   $01,$05,$09,$0D,$11,$15,$19,$1D
        .byte   $01,$05,$09,$0D,$11,$15,$19,$1D
        .byte   $02,$06,$0A,$0E,$12,$16,$1A,$1E
        .byte   $02,$06,$0A,$0E,$12,$16,$1A,$1E
        .byte   $03,$07,$0B,$0F,$13,$17,$1B,$1F
        .byte   $03,$07,$0B,$0F,$13,$17,$1B,$1F

;;; ============================================================
;;; Routines called during PaintRect etc based on
;;; current_penmode

        ;; ZP usage
        src_addr             := $82        ; pointer to source bitmap
        vid_addr             := $84        ; pointer to video memory
        left_bytes           := $86        ; offset of leftmost coordinate in chars (0-39)
        bits_addr            := $8E        ; pointer to pattern/bitmap
        left_mod14           := $87        ; starting x-coordinate mod 14
        left_sidemask        := $88        ; bitmask applied to clip left edge of rect
        right_sidemask       := $89        ; bitmask applied to clip right edge of rect
        src_y_coord          := $8C

        src_mapwidth         := $90        ; source stride; $80 = DHGR layout
        width_bytes          := $91        ; width of rectangle in chars

        left_masks_table     := $92        ; bitmasks for left edge indexed by page (0=main, 1=aux)
        right_masks_table    := $96        ; bitmasks for right edge indexed by page (0=main, 1=aux)

        left                 := $92
        top                  := $94        ; top/starting/current y-coordinate
        right                := $96
        bottom               := $98        ; bottom/ending/maximum y-coordinate

        clipped_left         := $9B        ; number of bits clipped off left side
        clipped_top          := $9D        ; number of bits clipped off top side

        fixed_div_dividend   := $A1        ; parameters used by FixedDiv proc
        fixed_div_divisor    := $A3
        fixed_div_quotient   := $9F        ; fixed 16.16 format

        ;; Text page usage (main/aux)
        pattern_buffer  := $0400        ; buffer for currently selected pattern (page-aligned)
        bitmap_buffer   := $0601        ; scratchpad area for drawing bitmaps/patterns

        poly_maxima_links := $0428
        poly_maxima_prev_vertex := $0468
        poly_maxima_next_vertex := $04A8
        poly_maxima_slope0 := $0528
        poly_maxima_slope1 := $04E8
        poly_maxima_slope2 := $0568
        poly_maxima_slope3 := $05A8
        poly_maxima_yl_table := $05E8

        poly_vertex_prev_link := $0680
        poly_vertex_next_link := $06BC

        poly_xl_buffer  := $0700
        poly_xh_buffer  := $073C
        poly_yl_buffer  := $0780
        poly_yh_buffer  := $07BC

        ;; Only used between `PreDrawCursor` and `FinishDrawCursor`
        cursor_drawmask := $0700 ; 12*3 bytes
        cursor_drawbits := $0780 ; 12*3 bytes

        .assert <pattern_buffer = 0, error, "pattern_buffer must be page-aligned"


.proc FillmodeCopy
        lda     (vid_addr),y
        eor     (bits_addr),y
        eor     fill_eor_mask
        and     right_sidemask
        eor     (vid_addr),y
        bcc     :+
loop:   lda     (bits_addr),y
        eor     fill_eor_mask
:       and     current_colormask_and
        ora     current_colormasks_or
        sta     (vid_addr),y
        dey
        bne     loop
.endproc ; FillmodeCopy
.proc FillmodeCopyOnechar
        lda     (vid_addr),y
        eor     (bits_addr),y
        eor     fill_eor_mask
        and     left_sidemask
        eor     (vid_addr),y
        and     current_colormask_and
        ora     current_colormasks_or
        sta     (vid_addr),y
        rts
.endproc ; FillmodeCopyOnechar

.proc FillmodeOr
        lda     (bits_addr),y
        eor     fill_eor_mask
        and     right_sidemask
        bcc     :+
loop:   lda     (bits_addr),y
        eor     fill_eor_mask
:       ora     (vid_addr),y
        and     current_colormask_and
        ora     current_colormasks_or
        sta     (vid_addr),y
        dey
        bne     loop
.endproc ; FillmodeOr
.proc FillmodeOrOnechar
        lda     (bits_addr),y
        eor     fill_eor_mask
        and     left_sidemask
        ora     (vid_addr),y
        and     current_colormask_and
        ora     current_colormasks_or
        sta     (vid_addr),y
        rts
.endproc ; FillmodeOrOnechar

.proc Fillmode2XOR
        lda     (bits_addr),y
        eor     fill_eor_mask
        and     right_sidemask
        bcc     :+
loop:   lda     (bits_addr),y
        eor     fill_eor_mask
:       eor     (vid_addr),y
        and     current_colormask_and
        ora     current_colormasks_or
        sta     (vid_addr),y
        dey
        bne     loop
.endproc ; Fillmode2XOR
.proc Fillmode2XOROnechar
        lda     (bits_addr),y
        eor     fill_eor_mask
        and     left_sidemask
        eor     (vid_addr),y
        and     current_colormask_and
        ora     current_colormasks_or
        sta     (vid_addr),y
        rts
.endproc ; Fillmode2XOROnechar

.proc FillmodeBIC
        lda     (bits_addr),y
        eor     fill_eor_mask
        and     right_sidemask
        bcc     :+
loop:   lda     (bits_addr),y
        eor     fill_eor_mask
:       eor     #$FF
        and     (vid_addr),y
        and     current_colormask_and
        ora     current_colormasks_or
        sta     (vid_addr),y
        dey
        bne     loop
.endproc ; FillmodeBIC
.proc FillmodeBICOnechar
        lda     (bits_addr),y
        eor     fill_eor_mask
        and     left_sidemask
        eor     #$FF
        and     (vid_addr),y
        and     current_colormask_and
        ora     current_colormasks_or
        sta     (vid_addr),y
        rts
.endproc ; FillmodeBICOnechar


        ;; Main fill loop.

.proc FillNextLine
        cpx     bottom                  ; fill done?
        beq     :+
        inx

get_srcbits_jmp:
get_srcbits_jmp_addr := *+1
        jmp     start_fill_jmp          ; patched to *_get_srcbits if there
                                        ; is a source bitmap
:       rts
.endproc ; FillNextLine

        ;; Copy a line of source data from a non-display bitmap buffer to
        ;; the staging buffer at $0601.

.proc NDBMGetSrcbits
        lda     load_addr
        adc     src_mapwidth
        sta     load_addr
        bcc     :+
        inc     load_addr+1

:       ldy     src_width_bytes

:
load_addr       := *+1
        lda     $FFFF,y                 ; off-screen BMP will be patched here
        and     #$7F
        sta     bitmap_buffer,y
        dey
        bpl     :-
        bmi     shift_bits_clc_jmp
.endproc ; NDBMGetSrcbits

        ;; Copy a line of source data from the DHGR screen to the staging
        ;; buffer at $0601.

.proc DHGRGetSrcbits
        index         := $81
        src_byte_off  := $8A        ; char offset within source line

        ldy     src_y_coord
        inc     src_y_coord
        lda     hires_table_hi,y
        ora     $80
        sta     src_addr+1
        lda     hires_table_lo,y
        adc     src_byte_off
        sta     src_addr

get_bits:
        stx     index
        ldy     #0
        ldx     #0
loop:   sta     HISCR
        lda     (src_addr),y
        and     #$7F
        sta     LOWSCR

offset1_addr    := *+1
        sta     bitmap_buffer,x
        lda     (src_addr),y
        and     #$7F

offset2_addr    := *+1
        sta     bitmap_buffer+1,x
        iny
        inx
        inx
        cpx     src_width_bytes
        bcc     loop
        beq     loop
        ldx     index

shift_bits_clc_jmp:
        clc

shift_bits_jmp:
shift_bits_jmp_addr := *+1
        jmp     shift_line_jmp  ; patched to DHGRShiftBits when needed
.endproc ; DHGRGetSrcbits


shift_bits_clc_jmp := DHGRGetSrcbits::shift_bits_clc_jmp


        ;; Subprocedure used to shift bitmap data by a number of bits.

.proc DHGRShiftBits
        index   := $82

        stx     index
        ldy     src_width_bytes
        lda     #$00
loop:   ldx     bitmap_buffer,y

shift_main_addr := *+1
        ora     shift_1_main,x
offset2_addr := *+1
        sta     bitmap_buffer+1,y
shift_aux_addr := *+1
        lda     shift_1_aux,x
        dey
        bpl     loop
offset1_addr := *+1
        sta     bitmap_buffer
        ldx     index

shift_line_jmp:
shift_line_jmp_addr := *+1
        jmp     DHGRNextLine    ; patched to DHGRShiftLine when needed
.endproc ; DHGRShiftBits


shift_line_jmp := DHGRShiftBits::shift_line_jmp


        ;; Subprocedure used to shift bitmap data by an integral number of
        ;; chars.

.proc DHGRShiftLine
        index   := $82

        stx     index
        ldx     #0
        ldy     #0
loop:
offset1_addr := *+1
        lda     bitmap_buffer,x
        sta     HISCR
        sta     bitmap_buffer,y
        sta     LOWSCR

offset2_addr := *+1
        lda     bitmap_buffer+1,x
        sta     bitmap_buffer,y
        inx
        inx
        iny
        cpy     width_bytes
        bcc     loop
        beq     loop

        ldx     index
        jmp     DHGRNextLine
.endproc ; DHGRShiftLine


        ;; Entry point to start bit blit operation.

.proc BitBlit
        ldx     top
        clc
        jmp     FillNextLine::get_srcbits_jmp
.endproc ; BitBlit


        ;; Entry point to start fill after fill mode and destination have
        ;; been set.

.proc DoFill
        ldx     no_srcbits_addr                         ; Disable srcbits fetching
        stx     FillNextLine::get_srcbits_jmp_addr    ; for fill operation.
        ldx     no_srcbits_addr+1
        stx     FillNextLine::get_srcbits_jmp_addr+1

        ldx     top
        FALL_THROUGH_TO start_fill_jmp
.endproc ; DoFill

start_fill_jmp:
start_fill_jmp_addr := *+1
        jmp     DHGRStartFill         ; patched to *_start_fill


        ;; Start a fill targeting a non-display bitmap (NDBM)

.proc NDBMStartFill
        txa                     ; pattern y-offset
        ldx     #src_addr
        jsr     StartFillCommon
        jmp     DHGRGetSrcbits::get_bits
.endproc ; NDBMStartFill


        ;; Start a fill targeting the DHGR screen.

.proc DHGRStartFill
        txa                     ; pattern y-offset
        ldx     #bits_addr
        jsr     StartFillCommon

next_line_jmp_addr := *+1
        jmp     DHGRNextLine
.endproc ; DHGRStartFill

.proc StartFillCommon
        pha
        ror     a
        ror     a
        ror     a
        and     #$C0            ; to high 2 bits
        ora     left_bytes
        sta     $0,x

        lda     #>pattern_buffer
        adc     #0
        sta     $1,x
        pla
        tax
        rts
.endproc ; StartFillCommon


        ;; Advance to the next line and fill (non-display bitmap
        ;; destination.)

.proc NDBMNextLine
        ;; This is an `add16_8` with a nonstandard branch
        lda     vid_addr
        clc
        adc     current_mapwidth
        sta     vid_addr
        bcc     :+              ; branch over the CLC as well (to save cycles)
        inc     vid_addr+1
        clc
:       ldy     width_bytes

        jsr     fillmode_jmp
        jmp     FillNextLine
.endproc ; NDBMNextLine


        ;; Set vid_addr for the next line and fill (DHGR destination.)

.proc DHGRNextLine
        lda     hires_table_hi,x
        ora     current_mapbits+1
        sta     vid_addr+1
        lda     hires_table_lo,x
        clc
        adc     left_bytes
        sta     vid_addr

        ldy     #1                      ; aux mem
        jsr     DHGRFillLine
        ldy     #0                      ; main mem
        jsr     DHGRFillLine
        jmp     FillNextLine
.endproc ; DHGRNextLine


        ;; Fill one line in either main or aux screen memory.

.proc DHGRFillLine
        sta     LOWSCR,y

        lda     left_masks_table,y
        ora     #$80
        sta     left_sidemask

        lda     right_masks_table,y
        ora     #$80
        sta     right_sidemask

        ldy     width_bytes
        FALL_THROUGH_TO fillmode_jmp
.endproc ; DHGRFillLine

fillmode_jmp:
        jmp     FillmodeCopy       ; modified with fillmode routine

        ;; Address of jump used when drawing from a pattern rather than
        ;; source data bits.
no_srcbits_addr:
        .addr   start_fill_jmp

main_right_masks:
        .byte   $00,$00,$00,$00,$00,$00,$00
aux_right_masks:
        .byte   $01,$03,$07,$0F,$1F,$3F,$7F

main_left_masks:
        .byte   $7F,$7F,$7F,$7F,$7F,$7F,$7F
aux_left_masks:
        .byte   $7F,$7E,$7C,$78,$70,$60,$40
        .byte   $00,$00,$00,$00,$00,$00,$00


        ;; Tables used for fill modes

        ; Fill routines that handle >1 char between left and right limits.
fill_mode_table_low:
        .byte   <FillmodeCopy,<FillmodeOr,<Fillmode2XOR,<FillmodeBIC
        .byte   <FillmodeCopy,<FillmodeOr,<Fillmode2XOR,<FillmodeBIC
fill_mode_table_high:
        .byte   >FillmodeCopy,>FillmodeOr,>Fillmode2XOR,>FillmodeBIC
        .byte   >FillmodeCopy,>FillmodeOr,>Fillmode2XOR,>FillmodeBIC

        ; Fill routines that handle only 1 char.
fill_mode_table_onechar_low:
        .byte   <FillmodeCopyOnechar,<FillmodeOrOnechar,<Fillmode2XOROnechar,<FillmodeBICOnechar
        .byte   <FillmodeCopyOnechar,<FillmodeOrOnechar,<Fillmode2XOROnechar,<FillmodeBICOnechar
fill_mode_table_onechar_high:
        .byte   >FillmodeCopyOnechar,>FillmodeOrOnechar,>Fillmode2XOROnechar,>FillmodeBICOnechar
        .byte   >FillmodeCopyOnechar,>FillmodeOrOnechar,>Fillmode2XOROnechar,>FillmodeBICOnechar

;;; ============================================================
;;; SetPenMode

.proc SetPenModeImpl
        lda     current_penmode
        ldx     #0
    IF A >= #4
        ldx     #$7F
    END_IF
        stx     fill_eor_mask
        ;; NOTE: `UpdateThumbImpl` implicitly depends on the return value here
        rts
.endproc ; SetPenModeImpl

        ;; Called from PaintRect, DrawText, etc to configure
        ;; fill routines from mode.

.proc SetUpFillMode
        x1      := left
        x2      := right

        x1_bytes := $86
        x2_bytes := $82

        jsr     OffsetRect

        lda     x2+1
        ldx     x2
        jsr     DivMod7
        sta     x2_bytes
        tya
        rol     a
        tay
        lda     aux_right_masks,y
        sta     right_masks_table+1
        lda     main_right_masks,y
        sta     right_masks_table

        lda     x1+1
        ldx     x1
        jsr     DivMod7
        sta     x1_bytes
        tya
        rol     a
        tay
        sty     left_mod14
        lda     aux_left_masks,y
        sta     left_masks_table+1
        lda     main_left_masks,y
        sta     left_masks_table
        lda     x2_bytes
        sec
        sbc     x1_bytes

set_width:                                      ; Set width for destination.
        sta     width_bytes
        ldx     current_penmode
        cmp     #0
        bne     :+                              ; Check if one or more than one is needed

        lda     left_masks_table+1              ; Only one char is needed, so combine
        and     right_masks_table+1             ; the left and right masks and use the
        sta     left_masks_table+1              ; one-char fill subroutine.
        sta     right_masks_table+1
        lda     left_masks_table
        and     right_masks_table
        sta     left_masks_table
        sta     right_masks_table

        copylohi  fill_mode_table_onechar_low,x, fill_mode_table_onechar_high,x, fillmode_jmp+1
        rts

:       copylohi  fill_mode_table_low,x, fill_mode_table_high,x, fillmode_jmp+1
        rts
.endproc ; SetUpFillMode

.proc OffsetRect
        ldx     #2              ; loop over dimensions
    DO
        add16   x_offset,x, left,x, left,x
        add16   x_offset,x, right,x, right,x
    WHILE dex : dex : POS
        rts
.endproc ; OffsetRect

;;; Inputs: X = x lo, A = x hi
;;; Outputs: A = (x/2) / 7, Y = (x/2) % 7
.proc DivMod7
        lsr     a
        bne     :+

        ;; x < 512
        txa
        ror     a
        tax
        RETURN  A=div7_table,x, Y=mod7_table,x

        ;; x >= 512
:       txa
        ror     a
        tax
        ldy     mod7_table+4,x
        lda     div7_table+4,x
        bcc     :+
        adc     #$23
        sec
        rts
:
        adc     #$24            ; keep C=0 for x < 560
        rts
.endproc ; DivMod7

        ;; Set up destination (for either on-screen or off-screen bitmap.)

.proc SetDest
kDestNDBM       = 0             ; draw to off-screen bitmap
kDestDHGR       = 1             ; draw to DHGR screen

        lda     left_bytes
        ldx     top
        ldy     current_mapwidth
        jsr     NDBMCalcDest
        clc
        adc     current_mapbits
        sta     vid_addr
        tya
        adc     current_mapbits+1
        sta     vid_addr+1

        lda     #2*kDestDHGR
        tax
        tay
        bit     current_mapwidth
        bmi     on_screen               ; negative for on-screen destination

        copy16  #bitmap_buffer, bits_addr

        jsr     ndbm_fix_width
        txa
        inx
        stx     src_width_bytes
        jsr     SetUpFillMode::set_width

        copy16  shift_line_jmp_addr, DHGRGetSrcbits::shift_bits_jmp_addr
        lda     #2*kDestNDBM
        tax
        tay

on_screen:
        pha
        lda     next_line_table,x
        sta     DHGRStartFill::next_line_jmp_addr
        lda     next_line_table+1,x
        sta     DHGRStartFill::next_line_jmp_addr+1
        pla
        tax
        copy16  start_fill_table,x, start_fill_jmp+1
        copy16  shift_line_table,y, DHGRShiftBits::shift_line_jmp_addr
        rts
.endproc ; SetDest


        ;; Fix up the width and masks for an off-screen destination,

ndbm_fix_width:
        lda     width_bytes
        asl     a
        tax
        inx

        lda     left_masks_table+1
        bne     :+
        dex
        inc     bits_addr
        inc16   vid_addr
        lda     left_masks_table
:       sta     left_sidemask

        lda     right_masks_table
        bne     :+
        dex
        lda     right_masks_table+1
:       sta     right_sidemask
        rts

;;              kDestNDBM        kDestDHGR
shift_line_jmp_addr:
        .addr   shift_line_jmp

start_fill_table:
        .addr   NDBMStartFill, DHGRStartFill
next_line_table:
        .addr   NDBMNextLine,  DHGRNextLine
shift_line_table:
        .addr   NDBMNextLine,  DHGRShiftLine


        ;; Set source for bitmap transfer (either on-screen or off-screen bitmap.)

.proc SetSource
kSrcNDBM        = 0
kSrcDHGR        = 1

        ldx     src_y_coord
        ldy     src_mapwidth
        bmi     :+
        jsr     MultXY

:       clc
        adc     bits_addr
        sta     NDBMGetSrcbits::load_addr
        tya
        adc     bits_addr+1
        sta     NDBMGetSrcbits::load_addr+1

        ldx     #2*kSrcDHGR
        bit     src_mapwidth
        bmi     :+

        ldx     #2*kSrcNDBM
:       copy16  get_srcbits_table,x, FillNextLine::get_srcbits_jmp_addr
        rts

;;              kSrcNDBM           kSrcDHGR
get_srcbits_table:
        .addr   NDBMGetSrcbits,  DHGRGetSrcbits
.endproc ; SetSource


        ;; Calculate destination for off-screen bitmap.

.proc NDBMCalcDest
        bmi     on_screen        ; do nothing for on-screen destination
        asl     a

MultXY:
        stx     $82
        sty     $83
        ldx     #8
loop:   lsr     $83
        bcc     :+
        clc
        adc     $82
:       ror     a
        ror     vid_addr
        dex
        bne     loop

        sty     $82
        tay
        lda     vid_addr
        sec
        sbc     $82
        bcs     on_screen
        dey
on_screen:
        rts
.endproc ; NDBMCalcDest


MultXY := NDBMCalcDest::MultXY


;;; ============================================================
;;; SetPattern

;; Expands the pattern to 8 rows of DHGR-style bitmaps at
;; $0400, $0440, $0480, $04C0, $0500, $0540, $0580, $05C0
;; (using both main and aux mem.)

.proc SetPatternImpl
        ;; Since expanding the pattern takes ~16000 cycles,
        ;; make sure it is necessary - compare to what we
        ;; already have expanded and expand if different.
        ldx     #7
:       lda     current_penpattern,x
        cmp     expanded_pattern,x
        bne     expand          ; no, expand it
        dex
        bpl     :-
        rts                     ; yes, skip!

:       lda     current_penpattern,x
expand:
        sta     expanded_pattern,x
        dex
        bpl     :-

        lda     #<pattern_buffer
        sta     bits_addr

        lda     y_offset
        and     #7
        lsr     a
        ror     bits_addr
        lsr     a
        ror     bits_addr
        adc     #>pattern_buffer
        sta     bits_addr+1

        ldx     #7
loop:   txa
        pha

        lda     x_offset
        and     #7
        tay

        lda     current_penpattern,x
:       dey
        bmi     :+
        cmp     #$80
        rol     a
        bne     :-

:       ldy     #$27
:       tax
        lsr     a
        sta     LOWSCR
        sta     (bits_addr),y
        txa
        ror     a
        tax
        lsr     a
        sta     HISCR
        sta     (bits_addr),y
        txa
        ror     a
        dey
        bpl     :-

        lda     bits_addr
        sec
        sbc     #$40
        sta     bits_addr
        bcs     next

        ldy     bits_addr+1
        dey
        cpy     #>pattern_buffer
        bcs     :+
        ldy     #>pattern_buffer+1
:       sty     bits_addr+1

next:   pla
        tax
        dex
        bpl     loop
        sta     LOWSCR
        rts


expanded_pattern:
        ;; Randomly selected; just needs to not match any initial pattern.
        .byte   19, 121, 11, 204, 183, 106, 212, 5
        .assert * - expanded_pattern = 8, error, "pattern size"
.endproc ; SetPatternImpl


;;; ============================================================
;;; FrameRect

;;; 8 bytes of params, copied to $9F

.proc FrameRectImpl
        left   := $9F
        top    := $A1
        right  := $A3
        bottom := $A5

        ldy     #3
rloop:  COPY_BYTES 8, left, left_masks_table
        ldx     rect_sides,y
        lda     left,x
        pha
        lda     $A0,x
        ldx     rect_coords,y
        sta     $93,x
        pla
        sta     left_masks_table,x
        sty     frect_ctr
        jsr     DrawLine
frect_ctr := * + 1
        ldy     #0
        dey
        bpl     rloop
        COPY_BYTES 4, left, current_penloc
.endproc ; FrameRectImpl
prts:   rts

rect_sides:
        .byte   0,2,4,6
rect_coords:
        .byte   4,6,0,2

.proc DrawLine
        ;; right += penwidth - 1
        ldx     current_penwidth    ; Also: draw horizontal line $92 to $96 at $98
        beq     prts
        dex
        txa
        clc
        adc     right
        sta     right
        bcc     :+
        inc     right+1
:
        ;; bottom += penheight - 1
        ldx     current_penheight
        beq     prts
        dex
        txa
        clc
        adc     bottom
        sta     bottom
        bcc     :+
        inc     bottom+1
:
        FALL_THROUGH_TO PaintRectImpl
.endproc ; DrawLine


;;; ============================================================
;;; PaintRect

;;; 8 bytes of params, copied to $92

.proc PaintRectImpl
        jsr     CheckRect
DoPaint:
        jsr     ClipRect
        bcc     prts

        jsr     ShieldCursorImpl

        jsr     SetUpFillMode
        jsr     SetDest
        jsr     DoFill

        jmp     UnshieldCursorImpl

.endproc ; PaintRectImpl


;;; ============================================================
;;; InRect

;;; 8 bytes of params, copied to $92

.proc InRectImpl
        jsr     CheckRect
        ldax    current_penloc_x
        cpx     left+1
        bmi     fail
        bne     :+
        cmp     left
        bcc     fail

:       cpx     right+1
        bmi     :+
        bne     fail
        cmp     right
        bcc     :+
        bne     fail

:       ldax    current_penloc_y
        cpx     top+1
        bmi     fail
        bne     :+
        cmp     top
        bcc     fail

:       cpx     bottom+1
        bmi     :+
        bne     fail
        cmp     bottom
        bcc     :+
        bne     fail
:       EXIT_CALL MGTK::inrect_inside           ; success!

fail:   rts
.endproc ; InRectImpl

;;; ============================================================
;;; SetPortBits

.proc SetPortBitsImpl
        sub16   current_viewloc_x, current_maprect_x1, x_offset
        sub16   current_viewloc_y, current_maprect_y1, y_offset
        rts
.endproc ; SetPortBitsImpl

;;; ============================================================

;;; Clip `left`, `top`, `right`, `bottom` against `current_maprect`
;;; Output: C=0 if degenerate; Y=clipped edge flags

.proc ClipRect
        lda     current_maprect_x2+1
        cmp     left+1
        bmi     fail
        bne     in_left
        lda     current_maprect_x2
        cmp     left
        bcs     in_left
fail:   clc
fail2:  rts

in_left:
        lda     right+1
        cmp     current_maprect_x1+1
        bmi     fail
        bne     in_right
        lda     right
        cmp     current_maprect_x1
        bcc     fail2

in_right:
        lda     current_maprect_y2+1
        cmp     top+1
        bmi     fail
        bne     in_bottom
        lda     current_maprect_y2
        cmp     top
        bcc     fail2

in_bottom:
        lda     bottom+1
        cmp     current_maprect_y1+1
        bmi     fail
        bne     in_top
        lda     bottom
        cmp     current_maprect_y1
        bcc     fail2

in_top: ldy     #0              ; clip flags
        lda     left
        sec
        sbc     current_maprect_x1
        tax
        lda     left+1
        sbc     current_maprect_x1+1
        bpl     :+

        stx     clipped_left
        sta     clipped_left+1
        copy16  current_maprect_x1, left
        iny                     ; ORA %0001

:       lda     current_maprect_x2
        sec
        sbc     right
        tax
        lda     current_maprect_x2+1
        sbc     right+1
        bpl     :+

        copy16  current_maprect_x2, right
        tya
        ora     #%0100
        tay

:       lda     top
        sec
        sbc     current_maprect_y1
        tax
        lda     top+1
        sbc     current_maprect_y1+1
        bpl     :+

        stx     clipped_top
        sta     clipped_top+1
        copy16  current_maprect_y1, top
        iny                     ; ORA %0010
        iny

:       lda     current_maprect_y2
        sec
        sbc     bottom
        tax
        lda     current_maprect_y2+1
        sbc     bottom+1
        bpl     :+
        copy16  current_maprect_y2, bottom
        tya
        ora     #%1000
        tay

:       sty     $9A
        RETURN  C=1
.endproc ; ClipRect

;;; ============================================================

.proc CheckRect
        ;; `right` >= `left` ?
        sec
        lda     right
        sbc     left
        lda     right+1
        sbc     left+1
        bmi     bad_rect

        ;; `bottom` >= `top` ?
        sec
        lda     bottom
        sbc     top
        lda     bottom+1
        sbc     top+1
        bmi     bad_rect
        rts

bad_rect:
        EXIT_CALL MGTK::Error::empty_object
.endproc ; CheckRect


;;; ============================================================

;;; 16 bytes of params, copied to $8A

src_width_bytes:
        .byte   0               ; width of source data in chars

.proc PaintBitsImpl

        dbi_left   := $8A
        dbi_top    := $8C
        dbi_bitmap := $8E     ; aka bits_addr
        dbi_stride := $90     ; aka src_mapwidth
        dbi_hoff   := $92     ; aka left
        dbi_voff   := $94     ; aka top
        dbi_width  := $96     ; aka right
        dbi_height := $98     ; aka bottom

        dbi_x      := $9B
        dbi_y      := $9D

        offset     := $82


        ldx     #3         ; copy left/top to $9B/$9D
:       lda     dbi_left,x ; and hoff/voff to $8A/$8C (overwriting left/top)
        sta     dbi_x,x
        lda     dbi_hoff,x
        sta     dbi_left,x
        dex
        bpl     :-

        sub16   dbi_width, dbi_hoff, offset
        lda     dbi_x
        sta     left

        clc
        adc     offset
        sta     right
        lda     dbi_x+1
        sta     left+1
        adc     offset+1
        sta     right+1

        sub16   dbi_height, dbi_voff, offset
        lda     dbi_y
        sta     top
        clc
        adc     offset
        sta     bottom
        lda     dbi_y+1
        sta     top+1
        adc     offset+1
        sta     bottom+1
        FALL_THROUGH_TO BitBltImpl
.endproc ; PaintBitsImpl

;;; ============================================================

;;; $4D BitBlt

;;; 16 bytes of params, copied to $8A

        src_byte_off      := $8A        ; char offset within source line
        bit_offset        := $9B
        shift_bytes       := $81

.proc BitBltImpl
        lda     #0
        sta     clipped_left
        sta     clipped_left+1
        sta     clipped_top

        lda     bits_addr+1
        sta     $80

        jsr     ClipRect
        RTS_IF CC

        jsr     ShieldCursorImpl

        jsr     SetUpFillMode
        lda     width_bytes
        asl     a
        ldx     left_masks_table+1      ; need left mask on aux?
        cpx     #1                      ; set carry if >= 1
        adc     #0
        ldx     right_masks_table       ; need right mask on main?
        cpx     #1                      ; set carry if >= 1
        adc     #0
        sta     src_width_bytes         ; adjusted width in chars

        lda     #2
        sta     shift_bytes
        lda     #0                      ; Calculate starting Y-coordinate
        sec                             ;  = dbi_top - clipped_top
        sbc     clipped_top
        clc
        adc     PaintBitsImpl::dbi_top
        sta     PaintBitsImpl::dbi_top

        lda     #0                      ; Calculate starting X-coordinate
        sec                             ;  = dbi_left - clipped_left
        sbc     clipped_left
        tax
        lda     #0
        sbc     clipped_left+1
        tay

        txa
        clc
        adc     PaintBitsImpl::dbi_left
        tax
        tya
        adc     PaintBitsImpl::dbi_left+1

        jsr     DivMod7
        sta     src_byte_off
        tya                             ; bit offset between src and dest
        rol     a
        cmp     #7
        ldx     #1
        bcc     :+
        dex
        sbc     #7

:       stx     DHGRGetSrcbits::offset1_addr
        inx
        stx     DHGRGetSrcbits::offset2_addr
        sta     bit_offset

        lda     src_byte_off
        rol     a

        jsr     SetSource
        jsr     SetDest
        copy16  #bitmap_buffer, bits_addr
        ldx     #1
        lda     left_mod14

        sec
        sbc     #7
        bcc     :+
        sta     left_mod14
        dex
:       stx     DHGRShiftLine::offset1_addr
        inx
        stx     DHGRShiftLine::offset2_addr

        lda     left_mod14
        sec
        sbc     bit_offset
        bcs     :+
        adc     #7
        inc     src_width_bytes
        dec     shift_bytes
:       tay                                     ; check if bit shift required
        bne     :+
        ;;ldx     #2*kBitsNoBitShift
        .assert <kBitsNoBitShift = 0, error, "kBitsNoBitShift must be 0"
        tax
        beq     no_bitshift

:       copylohi shift_table_main_low,y, shift_table_main_high,y, DHGRShiftBits::shift_main_addr

        copylohi shift_table_aux_low,y, shift_table_aux_high,y, DHGRShiftBits::shift_aux_addr

        ldy     shift_bytes
        sty     DHGRShiftBits::offset2_addr
        dey
        sty     DHGRShiftBits::offset1_addr

        ldx     #2*kBitsBitShift
no_bitshift:
        copy16  shift_bits_table,x, DHGRGetSrcbits::shift_bits_jmp_addr
        jsr     BitBlit
        jmp     UnshieldCursorImpl

kBitsNoBitShift = 0
kBitsBitShift   = 1

;;              kBitsNoBitShift    kBitsBitShift
shift_bits_table:
        .addr   shift_line_jmp,    DHGRShiftBits
.endproc ; BitBltImpl


        shift_table_aux_low := *-1
        .byte   <shift_1_aux,<shift_2_aux,<shift_3_aux
        .byte   <shift_4_aux,<shift_5_aux,<shift_6_aux

        shift_table_aux_high := *-1
        .byte   >shift_1_aux,>shift_2_aux,>shift_3_aux
        .byte   >shift_4_aux,>shift_5_aux,>shift_6_aux

        shift_table_main_low := *-1
        .byte   <shift_1_main,<shift_2_main,<shift_3_main
        .byte   <shift_4_main,<shift_5_main,<shift_6_main

        shift_table_main_high := *-1
        .byte   >shift_1_main,>shift_2_main,>shift_3_main
        .byte   >shift_4_main,>shift_5_main,>shift_6_main

        vertex_limit     := $B3
        vertices_count   := $B4
        poly_oper        := $BA       ; positive = paint; negative = test
        start_index      := $AE

        kPolyOperPaint   := $00
        kPolyOperTest    := $80


.proc LoadPoly
        point_index      := $82
        low_point        := $A7

        kMaxPolyPoints   = 60

        stx     $B0
        asl     a
        asl     a               ; # of vertices * 4 = length
        sta     vertex_limit

        ;; Initialize rect to first point of polygon.
        ldy     #3              ; Copy params_addr... to $92... and $96...
:       lda     (params_addr),y
        sta     left,y
        sta     right,y
        dey
        bpl     :-

        copy16  top, low_point  ; y coord

        iny
        stx     start_index
loop:   stx     point_index

        lda     (params_addr),y
        sta     poly_xl_buffer,x
        pha
        iny
        lda     (params_addr),y
        sta     poly_xh_buffer,x
        tax
        pla
        iny

        cpx     left+1
        bmi     :+
        bne     in_left
        cmp     left
        bcs     in_left

:       stax    left
        bcc     in_right

in_left:
        cpx     right+1
        bmi     in_right
        bne     :+
        cmp     right
        bcc     in_right

:       stax    right

in_right:
        ldx     point_index
        lda     (params_addr),y
        sta     poly_yl_buffer,x
        pha
        iny
        lda     (params_addr),y
        sta     poly_yh_buffer,x
        tax
        pla
        iny

        cpx     top+1
        bmi     :+
        bne     in_top
        cmp     top
        bcs     in_top

:       stax    top
        bcc     in_bottom

in_top: cpx     bottom+1
        bmi     in_bottom
        bne     :+
        cmp     bottom
        bcc     in_bottom

:       stax    bottom

in_bottom:
        cpx     low_point+1
        stx     low_point+1
        bmi     set_low_point
        bne     :+
        cmp     low_point
        bcc     set_low_point
        beq     set_low_point

:       ldx     point_index
        stx     start_index

set_low_point:
        sta     low_point

        ldx     point_index
        inx
        cpx     #kMaxPolyPoints
        beq     bad_poly
        cpy     vertex_limit
        bcc     loop

        lda     top
        cmp     bottom
        bne     :+
        lda     top+1
        cmp     bottom+1
        beq     bad_poly

:       stx     vertex_limit
        bit     poly_oper
        bpl     :+
        RETURN  C=1

:       jmp     ClipRect
.endproc ; LoadPoly


.proc NextPoly
        lda     vertices_count
        bpl     orts
        asl     a
        asl     a
        adc     params_addr
        sta     params_addr
        bcc     ora_2_param_bytes
        inc     params_addr+1
        FALL_THROUGH_TO ora_2_param_bytes
.endproc ; NextPoly

        ;; ORAs together first two bytes at (params_addr) and stores
        ;; in $B4, then advances params_addr
ora_2_param_bytes:
        ldy     #0
        lda     (params_addr),y
        iny
        ora     (params_addr),y
        sta     vertices_count
        inc16   params_addr
        inc16   params_addr
        ldy     #$80
orts:   rts

;;; ============================================================
;;; InPoly

InPolyImpl:
        lda     #kPolyOperTest
        bne     PaintPolyImpl_entry2

;;; ============================================================
;;; PaintPoly

        ;; also called from the end of LineToImpl

        num_maxima       := $AD
        kMaxNumMaxima    = 8

        low_vertex       := $B0


.proc PaintPolyImpl

        lda     #kPolyOperPaint
entry2: sta     poly_oper
        ldx     #0
        stx     num_maxima
        jsr     ora_2_param_bytes

loop:   jsr     LoadPoly
        bcs     ProcessPoly
        ldx     low_vertex
next:   jsr     NextPoly
        bmi     loop

        jmp     FillPolys

bad_poly:
        EXIT_CALL MGTK::Error::bad_object
.endproc ; PaintPolyImpl


        temp_yh        := $83
        next_vertex    := $AA
        current_vertex := $AC
        loop_ctr       := $AF


.proc ProcessPoly
        ldy     #1
        sty     loop_ctr         ; do 2 iterations of the following loop

        ldy     start_index      ; starting vertex
        cpy     low_vertex       ; lowest vertex
        bne     :+
        ldy     vertex_limit     ; highest vertex
:       dey
        sty     $AB              ; one before starting vertex

        php
loop:   sty     current_vertex   ; current vertex
        iny
        cpy     vertex_limit
        bne     :+
        ldy     low_vertex

:       sty     next_vertex      ; next vertex
        cpy     start_index      ; have we come around complete circle?
        bne     :+
        dec     loop_ctr         ; this completes one loop

:       lda     poly_yl_buffer,y
        ldx     poly_yh_buffer,y
        stx     temp_yh
vloop:  sty     $A9              ; starting from next vertex, search ahead
        iny                      ; for a subsequent vertex with differing y
        cpy     vertex_limit
        bne     :+
        ldy     low_vertex
:
        cmp     poly_yl_buffer,y
        bne     :+
        ldx     poly_yh_buffer,y
        cpx     temp_yh
        beq     vloop

:       ldx     $AB              ; find y difference with current vertex
        sec
        sbc     poly_yl_buffer,x
        lda     temp_yh
        sbc     poly_yh_buffer,x
        bmi     y_less

        lda     $A9              ; vertex before new vertex

        plp                      ; check maxima flag
        bmi     new_maxima       ; if set, go create new maxima

        tay
        sta     poly_vertex_prev_link,x   ; link current vertex -> vertex before new vertex
        lda     next_vertex
        sta     poly_vertex_next_link,x   ; link current vertex -> next vertex
        bpl     next

new_maxima:
        ldx     num_maxima
        cpx     #2*kMaxNumMaxima         ; too many maxima points (documented limitation)
        bcs     bad_poly

        sta     poly_maxima_prev_vertex,x ; vertex before new vertex
        lda     next_vertex
        sta     poly_maxima_next_vertex,x ; current vertex

        ldy     $AB
        lda     poly_vertex_prev_link,y
        sta     poly_maxima_prev_vertex+1,x
        lda     poly_vertex_next_link,y
        sta     poly_maxima_next_vertex+1,x

        lda     poly_yl_buffer,y
        sta     poly_maxima_yl_table,x
        sta     poly_maxima_yl_table+1,x

        lda     poly_yh_buffer,y
        sta     poly_maxima_yh_table,x
        sta     poly_maxima_yh_table+1,x

        lda     poly_xl_buffer,y
        sta     poly_maxima_xl_table+1,x
        lda     poly_xh_buffer,y
        sta     poly_maxima_xh_table+1,x

        ldy     current_vertex
        lda     poly_xl_buffer,y
        sta     poly_maxima_xl_table,x
        lda     poly_xh_buffer,y
        sta     poly_maxima_xh_table,x
        inx
        inx
        stx     num_maxima
        ldy     $A9
        bpl     next

y_less: plp                         ; check maxima flag
        bmi     :+
        lda     #$80
        sta     poly_vertex_prev_link,x             ; link current vertex -> #$80

:       ldy     next_vertex
        txa
        sta     poly_vertex_prev_link,y             ; link next vertex -> current vertex
        lda     current_vertex
        sta     poly_vertex_next_link,y
        lda     #$80                ; set negative flag so next iteration captures a maxima

next:   php
        sty     $AB
        ldy     $A9
        bit     loop_ctr
        jpl     loop
        plp
        ldx     vertex_limit
        jmp     PaintPolyImpl::next
.endproc ; ProcessPoly


        scan_y       := $A9
        lr_flag      := $AB
        start_maxima := $B1

.proc FillPolys
        ldx     #0
        stx     start_maxima
        lda     #$80
        sta     poly_maxima_links
        sta     $B2

loop:   inx
        cpx     num_maxima
        bcc     :+
        beq     links_done
        rts

:       lda     start_maxima
next_link:
        tay
        lda     poly_maxima_yl_table,x
        cmp     poly_maxima_yl_table,y
        bcs     x_ge_y
        tya                            ; poly_maxima_y[xReg] < poly_maxima_y[yReg]
        sta     poly_maxima_links,x    ; then xReg linked to yReg
        cpy     start_maxima
        beq     :+                     ; if yReg was the start, set the start to xReg
        ldy     $82
        txa
        sta     poly_maxima_links,y    ; else $82 linked to xReg
        jmp     loop

:       stx     start_maxima           ; set start to xReg
        bcs     loop                   ; always

x_ge_y: sty     $82                    ; poly_maxima_y[xReg] >= poly_maxima_y[yReg]
        lda     poly_maxima_links,y
        bpl     next_link              ; if yReg was the end
        sta     poly_maxima_links,x    ; then set xReg as end
        txa
        sta     poly_maxima_links,y    ; and link yReg to xReg
        bpl     loop                   ; always
links_done:

        ldx     start_maxima
        lda     poly_maxima_yl_table,x
        sta     scan_y
        sta     top
        lda     poly_maxima_yh_table,x
        sta     scan_y+1
        sta     top+1

scan_loop:
        ldx     start_maxima
        bmi     L5534
scan_next:
        lda     poly_maxima_yl_table,x
        cmp     scan_y
        bne     L5532
        lda     poly_maxima_yh_table,x
        cmp     scan_y+1
        bne     L5532

        lda     poly_maxima_links,x
        sta     $82
        jsr     CalcSlope

        lda     $B2
        bmi     L5517

L54E0:  tay
        lda     poly_maxima_xh_table,x
        cmp     poly_maxima_xh_table,y
        bmi     L5520
        bne     :+

        lda     poly_maxima_xl_table,x
        cmp     poly_maxima_xl_table,y
        bcc     L5520
        bne     :+

        lda     poly_maxima_x_frach,x
        cmp     poly_maxima_x_frach,y
        bcc     L5520
        bne     :+

        lda     poly_maxima_x_fracl,x
        cmp     poly_maxima_x_fracl,y
        bcc     L5520

:       sty     $83
        lda     poly_maxima_links,y
        bpl     L54E0
        sta     poly_maxima_links,x
        txa
        sta     poly_maxima_links,y
        bpl     L552E

L5517:  sta     poly_maxima_links,x
        stx     $B2
        jmp     L552E

done:   rts

L5520:  tya
        cpy     $B2
        beq     L5517
        sta     poly_maxima_links,x
        txa
        ldy     $83
        sta     poly_maxima_links,y

L552E:  ldx     $82
        bpl     scan_next

L5532:  stx     $B1
L5534:  lda     #0
        sta     lr_flag

        lda     $B2
        sta     $83
        bmi     done

scan_loop2:
        tax
        lda     scan_y
        cmp     poly_maxima_yl_table,x
        bne     scan_point
        lda     scan_y+1
        cmp     poly_maxima_yh_table,x
        bne     scan_point

        ldy     poly_maxima_prev_vertex,x
        lda     poly_vertex_prev_link,y
        bpl     shift_point

        cpx     $B2
        beq     :+

        ldy     $83
        lda     poly_maxima_links,x
        sta     poly_maxima_links,y
        jmp     scan_next_link

:       lda     poly_maxima_links,x
        sta     $B2
        jmp     scan_next_link

shift_point:
        sta     poly_maxima_prev_vertex,x
        lda     poly_xl_buffer,y
        sta     poly_maxima_xl_table,x
        lda     poly_xh_buffer,y
        sta     poly_maxima_xh_table,x
        lda     poly_vertex_next_link,y
        sta     poly_maxima_next_vertex,x

        jsr     CalcSlope

scan_point:
        stx     current_vertex
        ldy     poly_maxima_xh_table,x
        lda     poly_maxima_xl_table,x
        tax

        lda     lr_flag            ; alternate flag left/right
        eor     #$FF
        sta     lr_flag
        bpl     :+

        stx     left
        sty     left+1
        bmi     skip_rect

:       stx     right
        sty     right+1

        cpy     left+1
        bmi     :+
        bne     no_swap_lr
        cpx     left
        bcs     no_swap_lr

:       lda     left
        stx     left
        sta     right
        lda     left+1
        sty     left+1
        sta     right+1

no_swap_lr:
        lda     scan_y
        sta     top
        sta     bottom
        lda     scan_y+1
        sta     top+1
        sta     bottom+1

        bit     poly_oper
        bpl     DoPaint

        jsr     InRectImpl
        jmp     skip_rect

DoPaint:
        jsr     PaintRectImpl::DoPaint

skip_rect:
        ldx     current_vertex

        lda     poly_maxima_x_fracl,x
        clc
        adc     poly_maxima_slope0,x
        sta     poly_maxima_x_fracl,x
        lda     poly_maxima_x_frach,x
        adc     poly_maxima_slope1,x
        sta     poly_maxima_x_frach,x

        lda     poly_maxima_xl_table,x
        adc     poly_maxima_slope2,x
        sta     poly_maxima_xl_table,x
        lda     poly_maxima_xh_table,x
        adc     poly_maxima_slope3,x
        sta     poly_maxima_xh_table,x

        lda     poly_maxima_links,x
scan_next_link:
        jpl     scan_loop2
        inc16   scan_y
        jmp     scan_loop
.endproc ; FillPolys


.proc CalcSlope
        index   := $84

        ldy     poly_maxima_next_vertex,x

        lda     poly_yl_buffer,y
        sta     poly_maxima_yl_table,x
        sec
        sbc     scan_y
        sta     fixed_div_divisor
        lda     poly_yh_buffer,y
        sta     poly_maxima_yh_table,x
        sbc     scan_y+1
        sta     fixed_div_divisor+1

        lda     poly_xl_buffer,y
        sec
        sbc     poly_maxima_xl_table,x
        sta     fixed_div_dividend
        lda     poly_xh_buffer,y
        sbc     poly_maxima_xh_table,x
        sta     fixed_div_dividend+1

        php
        bpl     :+
        sub16   #0, fixed_div_dividend, fixed_div_dividend

:       stx     index
        jsr     fixed_div2
        ldx     index
        plp
        bpl     :+

        sub16   #0, fixed_div_quotient, fixed_div_quotient
        lda     #0
        sbc     fixed_div_quotient+2
        sta     fixed_div_quotient+2
        lda     #0
        sbc     fixed_div_quotient+3
        sta     fixed_div_quotient+3

:       lda     fixed_div_quotient+3
        sta     poly_maxima_slope3,x
        cmp     #$80
        ror     a
        pha
        lda     fixed_div_quotient+2
        sta     poly_maxima_slope2,x
        ror     a
        pha
        lda     fixed_div_quotient+1
        sta     poly_maxima_slope1,x
        ror     a
        pha
        lda     fixed_div_quotient
        sta     poly_maxima_slope0,x
        ror     a
        sta     poly_maxima_x_fracl,x
        pla
        clc
        adc     #$80
        sta     poly_maxima_x_frach,x

        pla
        adc     poly_maxima_xl_table,x
        sta     poly_maxima_xl_table,x
        pla
        adc     poly_maxima_xh_table,x
        sta     poly_maxima_xh_table,x
        rts
.endproc ; CalcSlope

PaintPolyImpl_entry2 := PaintPolyImpl::entry2
bad_poly := PaintPolyImpl::bad_poly


.proc FixedDiv
        dividend   := $A1       ; 16.0 format
        divisor    := $A3       ; 16.0 format
        quotient   := $9F       ; 16.16 format
        temp       := $A5

        lda     dividend+1
entry2: ora     dividend
        bne     :+

        sta     quotient
        sta     quotient+1
        sta     dividend
        sta     dividend+1
        beq     done            ; always

:       ldy     #32
        lda     #0
        sta     quotient
        sta     quotient+1
        sta     temp
        sta     temp+1

loop:   asl     quotient
        rol     quotient+1
        rol     dividend
        rol     dividend+1
        rol     temp
        rol     temp+1

        lda     temp
        sec
        sbc     divisor
        tax
        lda     temp+1
        sbc     divisor+1
        bcc     :+
        stx     temp
        sta     temp+1
        inc     quotient
:
        dey
        bne     loop

done:   rts
.endproc ; FixedDiv

fixed_div2 := FixedDiv::entry2



;;; ============================================================
;;; FramePoly

.proc FramePolyImpl
        lda     #0
        sta     poly_oper
        jsr     ora_2_param_bytes

        ptr := $B7
        draw_line_params := $92

poly_loop:
        copy16  params_addr, ptr

        lda     vertices_count             ; ORAd param bytes
        sta     $B6
        ldx     #0
        jsr     LoadPoly
        bcc     next

        lda     $B3
        sta     $B5             ; loop counter

        ;; Loop for drawing
        ldy     #0
loop:   ldx     #0
        dec     $B5
        beq     endloop
        sty     $B9

:       lda     (ptr),y
        sta     draw_line_params,x
        iny
        inx
        cpx     #8
        bne     :-
        jsr     DRAW_LINE_ABS_IMPL_do_draw_line

        lda     $B9
        clc
        adc     #4
        tay
        bne     loop
        tax

endloop:
        ;; Draw from last point back to start
:       lda     (ptr),y
        sta     draw_line_params,x
        iny
        inx
        cpx     #4
        bne     :-
        ldy     #3
:       lda     (ptr),y
        sta     draw_line_params+4,y
        sta     current_penloc,y
        dey
        bpl     :-
        jsr     DRAW_LINE_ABS_IMPL_do_draw_line

        ;; Handle multiple segments, e.g. when drawing outlines for multi icons?

next:   ldx     #1
:       lda     ptr,x
        sta     $80,x
        lda     $B5,x
        sta     $B3,x
        dex
        bpl     :-

        jsr     NextPoly        ; Advance to next polygon in list
        bmi     poly_loop
        rts
.endproc ; FramePolyImpl

;;; ============================================================
;;; Move

;;; 4 bytes of params, copied to $A1

.proc MoveImpl
        xdelta := $A1
        ydelta := $A3

        ldax    xdelta
        jsr     AdjustXPos
        lda     ydelta
        clc
        adc     current_penloc_y
        sta     current_penloc_y
        lda     ydelta+1
        adc     current_penloc_y+1
        sta     current_penloc_y+1
        rts
.endproc ; MoveImpl

        ;; Adjust current_penloc_x by (X,A)
.proc AdjustXPos
        clc
        adc     current_penloc_x
        sta     current_penloc_x
        txa
        adc     current_penloc_x+1
        sta     current_penloc_x+1
        rts
.endproc ; AdjustXPos

;;; ============================================================
;;; LineImpl

;;; 4 bytes of params, copied to $A1

.proc LineImpl

        xdelta := $A1
        ydelta := $A2

        ldx     #2              ; Convert relative x/y to absolute x/y at $92,$94
loop:   add16   xdelta,x, current_penloc_x,x, $92,x
        dex
        dex
        bpl     loop
        FALL_THROUGH_TO LineToImpl
.endproc ; LineImpl

;;; ============================================================
;;; LineTo

;;; 4 bytes of params, copied to $92

.proc LineToImpl

        params  := $92

        pt1     := $92
        x1      := pt1
        y1      := pt1+2

        pt2     := $96
        x2      := pt2
        y2      := pt2+2

        loop_ctr := $82
        temp_pt  := $83


        ldx     #3
:       lda     current_penloc,x     ; move pos to $96, assign params to pos
        sta     pt2,x
        lda     pt1,x
        sta     current_penloc,x
        dex
        bpl     :-

        ;; Called from elsewhere; draw $92,$94 to $96,$98; values modified
do_draw_line:
        ;; Compare y1 and y2
        lda     y2+1
        cmp     y1+1
        bmi     swap_start_end  ; y1 > y2, so swap
        bne     y_ordered       ; y1 < y2, so draw
        lda     y2
        cmp     y1
        bcc     swap_start_end  ; y1 > y2, so swap
        bne     y_ordered       ; y1 < y2, so draw

        ;; y1 == y2, so shortcut
        lda     x1
        ldx     x1+1
        cpx     x2+1
        bmi     draw_line_jmp   ; x1 < x2, so draw
        bne     swap_x          ; x1 > x2 so swap
        cmp     x2
        bcc     draw_line_jmp   ; x1 < x2, so draw

swap_x:
        ldy     x2              ; swap so x1 < x2
        sta     x2
        sty     x1
        ldy     x2+1
        stx     x2+1
        sty     x1+1
draw_line_jmp:
        jmp     DrawLine

        ;; y1 > y2, so swap
swap_start_end:
        ldx     #.sizeof(MGTK::Point)-1 ; Swap start/end
:       ldy     pt1,x
        lda     pt2,x
        sta     pt1,x
        tya
        sta     pt2,x
        dex
        bpl     :-

        ;; y1 < y2
y_ordered:
        ldx     current_penwidth
        dex
        stx     $A2
        lda     current_penheight
        sta     $A4
        lda     #0
        sta     $A1
        sta     $A3

        ;; Compare x1 and x2
        lda     x1
        ldx     x1+1
        cpx     x2+1
        bmi     construct_poly  ; x1 < x2
        bne     L57E1           ; x1 > x2
        cmp     x2
        bcc     construct_poly  ; x1 < x2
        bne     L57E1           ; x1 > x2
        jmp     DrawLine        ; x1 == x2, so shortcut

L57E1:  lda     $A1
        ldx     $A2
        sta     $A2
        stx     $A1

        ;; Construct a hexagon representing the stroked line:
        ;; 0 +---+ 5
        ;;   |    \
        ;; 1 +     \
        ;;    \     \
        ;;     \     \
        ;;      \     \
        ;;       \     + 4
        ;;        \    |
        ;;       2 +---+ 3

construct_poly:
        ldy     #5                ; do 6 points
loop:   sty     loop_ctr
        ldx     pt_offsets,y      ; offset into the pt1,pt2 structure
        ldy     #3
:       lda     pt1,x
        sta     temp_pt,y
        dex
        dey
        bpl     :-

        ldy     loop_ctr
        ldx     penwidth_flags,y  ; when =1, will add the current_penwidth
        ;; This is an `add16_8` with the args swapped
        lda     $A1,x
        clc
        adc     temp_pt
        sta     temp_pt
        bcc     :+
        inc     temp_pt+1
:
        ldx     penheight_flags,y ; when =2, will add the current_penheight
        ;; This is an `add16_8` with the args swapped
        lda     $A3,x
        clc
        adc     temp_pt+2
        sta     temp_pt+2
        bcc     :+
        inc     temp_pt+3
:
        tya
        asl     a
        asl     a
        tay

        ldx     #0
:       lda     temp_pt,x
        sta     paint_poly_points,y
        iny
        inx
        cpx     #4
        bne     :-

        ldy     loop_ctr
        dey
        bpl     loop

        copy16  paint_poly_params_addr, params_addr
        jmp     PaintPolyImpl

paint_poly_params_addr:
        .addr   paint_poly_params

;;       Points  0  1  2  3  4  5
pt_offsets:
        .byte    3, 3, 7, 7, 7, 3
penwidth_flags:
        .byte    0, 0, 0, 1, 1, 1
penheight_flags:
        .byte    0, 1, 1, 1, 0, 0

        ;; params for a PaintPoly call
paint_poly_params:
        .byte   6         ; number of points
        .byte   0
paint_poly_points:
        .res    6*.sizeof(MGTK::Point) ; points

.endproc ; LineToImpl
        DRAW_LINE_ABS_IMPL_do_draw_line := LineToImpl::do_draw_line

;;; ============================================================
;;; SetFont

.define kMaxFontHeight 16

.proc SetFontImpl
        copy16  params_addr, current_textfont ; set font to passed address

        ;; Compute addresses of each row of the glyphs.
prepare_font:
        ldy     #0              ; copy first 3 bytes of font defn (type, lastchar, height) to $FD-$FF
:       lda     (current_textfont),y
        sta     $FD,y
        iny
        cpy     #3
        bne     :-

        cmp     #kMaxFontHeight+1       ; if height >= 17, skip this next bit
        bcs     end

        ldax    current_textfont
        addax8  #3
        stax    glyph_widths    ; set $FB/$FC to start of widths

        sec
        adc     glyph_last
        bcc     :+
        inx

:       ldy     #0              ; loop 0... height-1
loop:   sta     glyph_row_lo,y
        pha
        txa
        sta     glyph_row_hi,y
        pla

        sec
        adc     glyph_last
        bcc     :+
        inx

:       bit     glyph_type   ; ($80 = double width, so double the offset)
        bpl     :+

        sec
        adc     glyph_last
        bcc     :+
        inx

:       iny
        cpy     glyph_height_p
        bne     loop
        rts

end:    EXIT_CALL MGTK::Error::font_too_big
.endproc ; SetFontImpl

glyph_row_lo:
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
glyph_row_hi:
        .byte   $00,$00,$00,$00,$00,$00,$00,$00
        .byte   $00,$00,$00,$00,$00,$00,$00,$00

;;; ============================================================
;;; TextWidth

;;; 3 bytes of params, copied to $A1

.proc TextWidthImpl
        jsr     MeasureText
        ldy     #3              ; Store result (X,A) at params+3
        sta     (params_addr),y
        txa
        iny
        sta     (params_addr),y
        rts
.endproc ; TextWidthImpl

        ;; Call with data at ($A1), length in $A3, result in (A,X)
.proc MeasureText
        data   := $A1
        length := $A3

        accum  := $82           ; hi
        pos    := $83

        ldx     #0              ; X=lo
        ldy     #0
        sty     accum
loop:   sty     pos
        lda     (data),y
        tay
        txa
        clc
        adc     (glyph_widths),y
        bcc     :+
        inc     accum
:       tax
        ldy     pos
        iny
        cpy     length
        bne     loop
        txa                     ; now A=lo
        RETURN  X=accum         ; A,X
.endproc ; MeasureText

;;; ============================================================
;;; StringWidth

;;; 2 bytes of params, copied to $A1

.proc StringWidthImpl
        jsr     StringToText
        jsr     MeasureText
        ldy     #2              ; Store result (X,A) at params+2
        sta     (params_addr),y
        txa
        iny
        sta     (params_addr),y
        rts
.endproc ; StringWidthImpl

;;; Convert `DrawString` args to `DrawText` args
.proc PreDrawString
        copy16  params_addr, text_addr
        FALL_THROUGH_TO StringToText
.endproc ; PreDrawString

;;; Convert "String" params (Pascal string at $A1) to "Text" params
;;; (text address at $A1, length at $A3)
.proc StringToText
        ldy     #0
        lda     ($A1),y
        sta     $A3
        inc16   $A1
        rts
.endproc ; StringToText

;;; ============================================================

        ;; Turn the current penloc into left, right, top, and bottom.
        ;;
        ;; Inputs:
        ;;    A,X = width
        ;;    `glyph_height_p` = height
        ;;
.proc PenlocToBounds
        subax8  #1
        clc
        adc     current_penloc_x
        sta     right
        txa
        adc     current_penloc_x+1
        sta     right+1

        copy16  current_penloc_x, left

        lda     current_penloc_y
        sta     bottom
        ldx     current_penloc_y+1
        stx     bottom+1
        addax8  #1
        subax8  glyph_height_p
        stax    top
        rts
.endproc ; PenlocToBounds

;;; ============================================================

        text_addr := $A1        ; param
        text_len  := $A3        ; param
        text_width := $A4       ; computed

.proc DrawStringImpl
        jsr     PreDrawString   ; convert `DrawString` args to `DrawText` args
        FALL_THROUGH_TO DrawTextImpl
.endproc ; DrawStringImpl

;;; 3 bytes of params, copied to $A1
.proc DrawTextImpl
        jsr     PreDrawText     ; prepare `text_width`
        jsr     DrawTextCore
        TAIL_CALL AdjustXPos, AX=text_width
.endproc ; DrawTextImpl

;;; --------------------------------------------------

.proc DrawStringRightImpl
        jsr     PreDrawString   ; convert `DrawString` args to `DrawText` args
        FALL_THROUGH_TO DrawTextRightImpl
.endproc ; DrawStringRightImpl

;;; 3 bytes of params, copied to $A1
.proc DrawTextRightImpl
        jsr     PreDrawText     ; prepare `text_width`
        sub16   current_penloc_x, text_width, current_penloc_x
        jmp     DrawTextCore
.endproc ; DrawTextRightImpl

;;; --------------------------------------------------

.proc DrawStringCenteredImpl
        jsr     PreDrawString   ; convert `DrawString` args to `DrawText` args
        FALL_THROUGH_TO DrawTextCenteredImpl
.endproc ; DrawStringCenteredImpl

;;; 3 bytes of params, copied to $A1
.proc DrawTextCenteredImpl
        jsr     PreDrawText     ; prepare `text_width`

        ;; `current_penloc_x` -= `text_width`/2
        tmpw := $80
        lda     text_width+1
        lsr
        sta     tmpw+1
        lda     text_width
        ror
        sta     tmpw
        sub16   current_penloc_x, tmpw, current_penloc_x

        jmp     DrawTextCore
.endproc ; DrawTextCenteredImpl

;;; --------------------------------------------------

;;; Prepare ZP and measure text before drawing
.proc PreDrawText
        jsr     MeasureText
        stax    text_width
        rts
.endproc ; PreDrawText

;;; Inputs: `text_addr`, `text_len`, `text_width` set
.proc DrawTextCore
        text_bits_buf := $00
        vid_addrs_table := $20

        shift_aux_ptr := $40
        shift_main_ptr := $42

        blit_mask := $80
        doublewidth_flag := $81

        remaining_width := $9A
        vid_page := $9C
        text_index := $9F

        jsr     maybe_stash_low_zp
        ldax    text_width

        ldy     #0
        sty     text_index
        sty     $A0
        sty     clipped_left
        sty     clipped_top
        jsr     PenlocToBounds
        jsr     ClipRect
        bcc     text_clipped

        tya
        pha                     ; A = clipping flags
        jsr     ShieldCursorImpl
        pla                     ; A = clipping flags

        ror     a
        bcc     no_left_clip

        ldy     #0
        ldx     vid_page
left_clip_loop:
        sty     text_index
        lda     (text_addr),y
        tay
        lda     (glyph_widths),y
        clc
        adc     clipped_left             ; exit loop when first partially or
        bcc     :+                       ; fully visible glyph is found
        inx
        beq     no_left_clip
:       sta     clipped_left
        ldy     text_index
        iny
        bne     left_clip_loop

no_left_clip:
        jsr     SetUpFillMode
        jsr     SetDest

        lda     left_mod14
        clc
        adc     clipped_left
        bpl     :+
        ;; Fix for https://github.com/a2stuff/a2d/issues/505
        ;; Left clipping of a glyph needed, so need to inc `width_bytes`.
        ;; But don't want to double this, so defer the inc until later.
        ;; $A0 is used as a flag.
        dec     $A0
        adc     #14
:       sta     left_mod14

        lda     width_bytes
        inc     width_bytes
        ldy     current_mapwidth
        bpl     text_clip_ndbm

        ;; For an on-screen destination, width_bytes is set up for the
        ;; pattern blitter, which thinks in terms of double (main & aux)
        ;; transfers. We actually want single transfers here, so we need to
        ;; double it and restore the carry.
        asl     a
        tax
        lda     left_mod14
        cmp     #7
        bcs     :+
        inx
:       lda     right
        beq     :+
        inx
:       stx     width_bytes

text_clip_ndbm:
        ;; If we identified a left clip above, increase `width_bytes` now that
        ;; we're past the potential doubling.
        bit     $A0
        bpl     :+
        inc     width_bytes
:
        lda     left_mod14
        sec
        sbc     #7
        bcc     :+
        sta     left_mod14
:
        lda     #0
        rol     a              ; if left_mod14 was >= 7, then A=1 else A=0
        eor     #1             ; if left_mod14 <7, then A=1 (aux) else A=0 (main)
        sta     vid_page
        tax
        sta     LOWSCR,x       ; set starting page
        jsr     do_draw
        sta     LOWSCR

        jsr     UnshieldCursorImpl

text_clipped:
        jmp     maybe_unstash_low_zp

do_draw:
        lda     bottom
        sec
        sbc     top
        tax

        ;; Calculate offsets to the draw and blit routines so that they draw
        ;; the exact number of needed lines.
        lda     shifted_draw_line_table_low,x
        sta     shifted_draw_jmp_addr
        lda     shifted_draw_line_table_high,x
        sta     shifted_draw_jmp_addr+1

        lda     unshifted_draw_line_table_low,x
        sta     unshifted_draw_jmp_addr
        lda     unshifted_draw_line_table_high,x
        sta     unshifted_draw_jmp_addr+1

        lda     unmasked_blit_line_table_low,x
        sta     unmasked_blit_jmp_addr
        lda     unmasked_blit_line_table_high,x
        sta     unmasked_blit_jmp_addr+1

        lda     masked_blit_line_table_low,x
        sta     masked_blit_jmp_addr
        lda     masked_blit_line_table_high,x
        sta     masked_blit_jmp_addr+1

        sec
        stx     $80
        stx     $81
        lda     #0
        sbc     clipped_top
        sta     clipped_top
        tay

        ldx     #(kMaxFontHeight-1)*kShiftedDrawLineSize
        sec

:       lda     glyph_row_lo,y
        sta     shifted_draw_linemax+1,x
        lda     glyph_row_hi,y
        sta     shifted_draw_linemax+2,x
        txa
        sbc     #kShiftedDrawLineSize
        tax
        iny
        dec     $80
        bpl     :-

        ldy     clipped_top
        ldx     #(kMaxFontHeight-1)*kUnshiftedDrawLineSize
        sec
:       lda     glyph_row_lo,y
        sta     unshifted_draw_linemax+1,x
        lda     glyph_row_hi,y
        sta     unshifted_draw_linemax+2,x
        txa
        sbc     #kUnshiftedDrawLineSize
        tax
        iny
        dec     $81
        bpl     :-

        ldy     top
        ldx     #0

        ;; Populate the pointers in vid_addrs_table for the lines we are
        ;; going to be drawing to.
text_dest_loop:
        bit     current_mapwidth
        bmi     text_dest_dhgr

        lda     vid_addr
        clc
        adc     current_mapwidth
        sta     vid_addr
        sta     vid_addrs_table,x

        lda     vid_addr+1
        adc     #0
        sta     vid_addr+1
        sta     vid_addrs_table+1,x
        bne     text_dest_next

text_dest_dhgr:
        lda     hires_table_lo,y
        clc
        adc     left_bytes
        sta     vid_addrs_table,x

        lda     hires_table_hi,y
        ora     current_mapbits+1
        sta     vid_addrs_table+1,x

text_dest_next:
        cpy     bottom
        beq     :+
        iny
        inx
        inx
        bne     text_dest_loop
:

        ldx     #15
        lda     #0
:       sta     text_bits_buf,x
        dex
        bpl     :-
        sta     doublewidth_flag
        sta     shift_aux_ptr               ; zero
        lda     #$80
        sta     shift_main_ptr

        ldy     text_index
next_glyph:
        lda     (text_addr),y
        tay

        bit     doublewidth_flag
        bpl     :+
        sec
        adc     glyph_last
:
        tax
        lda     (glyph_widths),y
        beq     zero_width_glyph

        ldy     left_mod14
        bne     shifted_draw

        ;; Transfer one column of one glyph into the text_bits_buf[0..15]

unshifted_draw_jmp_addr := *+1
        jmp     unshifted_draw_linemax           ; patched to jump into following block


        ;; Unrolled loop from kMaxFontHeight-1 down to 0
unshifted_draw_linemax:
        .repeat kMaxFontHeight, line
        .ident (.sprintf ("unshifted_draw_line_%d", kMaxFontHeight-line-1)):
:       lda     $FFFF,x
        sta     text_bits_buf+kMaxFontHeight-line-1

        .ifndef kUnshiftedDrawLineSize
        kUnshiftedDrawLineSize := * - :-
        .else
        .assert kUnshiftedDrawLineSize = * - :-, error, "kUnshiftedDrawLineSize inconsistent"
        .endif

        .endrepeat


zero_width_glyph:
        jmp     do_blit


        ;; Transfer one column of one glyph, shifting it into
        ;; text_bits_buf[0..15] and text_bits_buf[16..31] by left_mod14 bits.

shifted_draw:
        copylohi shift_table_aux_low,y, shift_table_aux_high,y, shift_aux_ptr
        copylohi shift_table_main_low,y, shift_table_main_high,y, shift_main_ptr

shifted_draw_jmp_addr := *+1
        jmp     shifted_draw_linemax      ; patched to jump into following block


        ;; Unrolled loop from kMaxFontHeight-1 down to 0
shifted_draw_linemax:
        .repeat kMaxFontHeight, line
        .ident (.sprintf ("shifted_draw_line_%d", kMaxFontHeight-line-1)):

:       ldy     $FFFF,x             ; All of these $FFFFs are modified
        lda     (shift_main_ptr),y
        sta     text_bits_buf+16+kMaxFontHeight-line-1
        lda     (shift_aux_ptr),y
        ora     text_bits_buf+kMaxFontHeight-line-1
        sta     text_bits_buf+kMaxFontHeight-line-1

        .ifndef kShiftedDrawLineSize
        kShiftedDrawLineSize := * - :-
        .else
        .assert kShiftedDrawLineSize = * - :-, error, "kShiftedDrawLineSize inconsistent"
        .endif

        .endrepeat


do_blit:
        bit     doublewidth_flag
        bpl     :+

        inc     text_index             ; completed a double-width glyph
        lda     #0
        sta     doublewidth_flag
        lda     remaining_width
        bne     advance_x              ; always

:       txa
        tay
        lda     (glyph_widths),y
        cmp     #8
        bcs     :+
        inc     text_index             ; completed a single-width glyph
        bcc     advance_x

:       sbc     #7
        sta     remaining_width
        ror     doublewidth_flag       ; will set to negative
        lda     #7                     ; did the first 7 pixels of a
                                       ; double-width glyph
advance_x:
        clc
        adc     left_mod14
        cmp     #7
        bcs     advance_byte
        sta     left_mod14

L5BFF:  ldy     text_index
        cpy     text_len
        jne     next_glyph
        ldy     $A0

jmp_last_blit:
        jmp     last_blit

advance_byte:
        sbc     #7
        sta     left_mod14

        ldy     $A0
        jeq     first_blit
        bmi     next_byte
        dec     width_bytes
        beq     jmp_last_blit

unmasked_blit:
unmasked_blit_jmp_addr := *+1
        jmp     unmasked_blit_linemax        ; patched to jump into block below


;;; Per JB: "looks like the quickdraw fast-path draw unclipped pattern slab"

        ;; Unrolled loop from kMaxFontHeight-1 down to 0
unmasked_blit_linemax:
        .repeat kMaxFontHeight, line
        .ident (.sprintf ("unmasked_blit_line_%d", kMaxFontHeight-line-1)):
:       lda     text_bits_buf+kMaxFontHeight-line-1
        eor     current_textback
        sta     (vid_addrs_table + 2*(kMaxFontHeight-line-1)),y

        .ifndef kUnmaskedBlitLineSize
        kUnmaskedBlitLineSize := * - :-
        .else
        .assert kUnmaskedBlitLineSize = * - :-, error, "kUnmaskedBlitLineSize inconsistent"
        .endif

        .endrepeat


next_byte:
        bit     current_mapwidth
        bpl     text_ndbm

        lda     vid_page
        eor     #1
        tax
        sta     vid_page
        sta     LOWSCR,x
        beq     :+
text_ndbm:
        inc     $A0
:
        COPY_BYTES 16, text_bits_buf+16, text_bits_buf
        jmp     L5BFF


        ;; This is the first (left-most) blit, so it needs masks. If this is
        ;; also the last blit, apply the right mask as well.
first_blit:
        ldx     vid_page
        lda     left_masks_table,x
        dec     width_bytes
        beq     single_byte_blit

        jsr     masked_blit
        jmp     next_byte

single_byte_blit:                      ; a single byte length blit; i.e. start
        and     right_masks_table,x    ; and end bytes are the same
        bne     masked_blit
        rts


        ;; This is the last (right-most) blit, so we have to set up masking.
last_blit:
        ldx     vid_page
        lda     right_masks_table,x
masked_blit:
        ora     #$80
        sta     blit_mask

masked_blit_jmp_addr := *+1
        jmp     masked_blit_linemax


;;; Per JB: "looks like the quickdraw slow-path draw clipped pattern slab"

        ;; Unrolled loop from kMaxFontHeight-1 down to 0
masked_blit_linemax:
        .repeat kMaxFontHeight, line
        .ident (.sprintf ("masked_blit_line_%d", kMaxFontHeight-line-1)):
:       lda     text_bits_buf+kMaxFontHeight-line-1
        eor     current_textback
        eor     (vid_addrs_table + 2*(kMaxFontHeight-line-1)),y
        and     blit_mask
        eor     (vid_addrs_table + 2*(kMaxFontHeight-line-1)),y
        sta     (vid_addrs_table + 2*(kMaxFontHeight-line-1)),y

        .ifndef kMaskedBlitLineSize
        kMaskedBlitLineSize := * - :-
        .else
        .assert kMaskedBlitLineSize = * - :-, error, "kMaskedBlitLineSize inconsistent"
        .endif

        .endrepeat

        rts


shifted_draw_line_table_low:
        .repeat kMaxFontHeight, line
        .byte   <.ident (.sprintf ("shifted_draw_line_%d", line))
        .endrepeat

shifted_draw_line_table_high:
        .repeat kMaxFontHeight, line
        .byte   >.ident (.sprintf ("shifted_draw_line_%d", line))
        .endrepeat

unshifted_draw_line_table_low:
        .repeat kMaxFontHeight, line
        .byte   <.ident (.sprintf ("unshifted_draw_line_%d", line))
        .endrepeat

unshifted_draw_line_table_high:
        .repeat kMaxFontHeight, line
        .byte   >.ident (.sprintf ("unshifted_draw_line_%d", line))
        .endrepeat

unmasked_blit_line_table_low:
        .repeat kMaxFontHeight, line
        .byte   <.ident (.sprintf ("unmasked_blit_line_%d", line))
        .endrepeat

unmasked_blit_line_table_high:
        .repeat kMaxFontHeight, line
        .byte   >.ident (.sprintf ("unmasked_blit_line_%d", line))
        .endrepeat

masked_blit_line_table_low:
        .repeat kMaxFontHeight, line
        .byte   <.ident (.sprintf ("masked_blit_line_%d", line))
        .endrepeat

masked_blit_line_table_high:
        .repeat kMaxFontHeight, line
        .byte   >.ident (.sprintf ("masked_blit_line_%d", line))
        .endrepeat

.endproc ; DrawTextCore

;;; ============================================================

low_zp_stash_buffer:
poly_maxima_yh_table:
        .res    16

poly_maxima_x_frach:
        .res    16

poly_maxima_x_fracl:
        .res    16

poly_maxima_xl_table:
        .res    16

poly_maxima_xh_table:
        .res    16


;;; ============================================================
;;; InitGraf

.proc InitGrafImpl

        lda     #$71            ; %0001 lo nibble = HiRes, Page 1, Full, Graphics
        sta     $82             ; (why is high nibble 7 ???)
        jsr     SetSwitchesImpl

        ;; Initialize port
        ldx     #.sizeof(MGTK::GrafPort)-1
    DO
        lda     standard_port,x
        sta     $8A,x
        sta     current_grafport,x
    WHILE dex : POS

        ldax    #saved_port
        jsr     assign_and_prepare_port

        copy8   #$7F, fill_eor_mask
        jsr     PaintRectImpl
        copy8   #$00, fill_eor_mask
        rts
.endproc ; InitGrafImpl

;;; ============================================================
;;; SetSwitches

;;; 1 byte param, copied to $82

;;; Toggle display softswitches
;;;   bit 0: LoRes if clear, HiRes if set
;;;   bit 1: Page 1 if clear, Page 2 if set
;;;   bit 2: Full screen if clear, split screen if set
;;;   bit 3: Graphics if clear, text if set

.proc SetSwitchesImpl
        PARAM_BLOCK params, $82
switches        .byte
        END_PARAM_BLOCK

        lda     DHIRESON        ; enable dhr graphics
        sta     SET80VID

        ldx     #3
loop:   lsr     params::switches ; shift low bit into carry
        lda     table,x
        rol     a
        tay                     ; y = table[x] * 2 + carry
        bcs     store

        lda     $C000,y         ; why load vs. store ???
        bcc     :+

store:  sta     $C000,y

:       dex
        bpl     loop
        rts

table:  .byte   <(TXTCLR / 2), <(MIXCLR / 2), <(LOWSCR / 2), <(LORES / 2)
.endproc ; SetSwitchesImpl

;;; ============================================================
;;; SetPort

.proc SetPortImpl
        FALL_THROUGH_TO assign_and_prepare_port, AX=params_addr
.endproc ; SetPortImpl

        ;; Call with port address in (X,A)
assign_and_prepare_port:
        stax    active_port
        FALL_THROUGH_TO prepare_port

        ;; Initializes font (if needed), port, pattern, and fill mode
prepare_port:
        lda     current_textfont+1
    IF NOT ZERO                 ; only prepare font if necessary
        jsr     SetFontImpl::prepare_font
    END_IF
        jsr     SetPortBitsImpl
        jsr     SetPatternImpl
        jmp     SetPenModeImpl

;;; ============================================================
;;; GetPort

.proc GetPortImpl
        jsr     ApplyPortToActivePort
        FALL_THROUGH_TO store_xa_at_params, AX=active_port
.endproc ; GetPortImpl

        ;; Store result (X,A) at params
store_xa_at_params:
        ldy     #0

        ;; Store result (X,A) at params+Y
store_xa_at_y:
        sta     (params_addr),y
        txa
        iny
        sta     (params_addr),y
        rts

;;; ============================================================
;;; InitPort

.proc InitPortImpl
        ldy     #.sizeof(MGTK::GrafPort)-1 ; Store 36 bytes at params
loop:   lda     standard_port,y
        sta     (params_addr),y
        dey
        bpl     loop
.endproc ; InitPortImpl
rts3:   rts

;;; ============================================================
;;; SetZP1

;;; 1 byte of params, copied to $82

.proc SetZP1Impl
        PARAM_BLOCK params, $82
flag    .byte
        END_PARAM_BLOCK

        lda     params::flag
        cmp     preserve_zp_flag
        beq     :+
        ;; TODO: Why not do this unconditionally?
        sta     preserve_zp_flag
:       rts
.endproc ; SetZP1Impl

;;; ============================================================
;;; SetZP2

;;; 1 byte of params, copied to $82

;;; Sets or clears `low_zp_stash_flag`, controlling whether ZP bytes
;;; $00...$43 are preserved across `DrawText` (etc) calls. Although it
;;; may seem counter-intuitive, when a call disables preservation
;;; (e.g. at the start of a drawing sequence) the ZP bytes are
;;; immediately stashed, and when a later call re-enables preservation
;;; (e.g. at the end of a drawing sequence) the bytes are immediately
;;; restored.

.proc SetZP2Impl
        PARAM_BLOCK params, $82
flag    .byte
        END_PARAM_BLOCK

        lda     params::flag
        cmp     low_zp_stash_flag
        beq     rts3
        sta     low_zp_stash_flag
        bcc     stash

maybe_unstash:
        bit     low_zp_stash_flag
        bpl     end

        ;; Copy buffer to ZP $00-$43
unstash:  COPY_BYTES $44, low_zp_stash_buffer, $00

end:    rts

maybe_stash:
        bit     low_zp_stash_flag
        bpl     end

        ;; Copy ZP $00-$43 to buffer
stash:
        COPY_BYTES $44, $00, low_zp_stash_buffer
        rts
.endproc ; SetZP2Impl
        maybe_unstash_low_zp := SetZP2Impl::maybe_unstash
        maybe_stash_low_zp := SetZP2Impl::maybe_stash

;;; ============================================================
;;; Version

.proc VersionImpl
        ldy     #5              ; Store 6 bytes at params
    DO
        lda     version,y
        sta     (params_addr),y
    WHILE dey : POS
        rts

.params version
major:  .byte   1               ; 1.1.0
minor:  .byte   1
patch:  .byte   0
status: .byte   'A'             ; A = Alpha, B = Beta, F = Final
release:.byte   1               ; ???
        .byte   0               ; ???
.endparams
.endproc ; VersionImpl

;;; ============================================================

preserve_zp_flag:         ; if high bit set, ZP saved during MGTK calls
        .byte   $80

low_zp_stash_flag:
        .byte   $80

stack_ptr_stash:
        .byte   0

;;; ============================================================

;;; Standard GrafPort

.params standard_port
viewloc:        .word   0, 0
mapbits:        .addr   MGTK::screen_mapbits
mapwidth:       .byte   MGTK::screen_mapwidth
reserved:       .byte   0
maprect:        .word   0, 0, kScreenWidth-1, kScreenHeight-1
pattern:        .res    8, $FF
colormasks:     .byte   MGTK::colormask_and, MGTK::colormask_or
penloc:         .word   0, 0
penwidth:       .byte   1
penheight:      .byte   1
penmode:        .byte   0
textback:       .byte   MGTK::textbg_black
textfont:       .addr   0
        REF_GRAFPORT_MEMBERS
.endparams

;;; ============================================================

.params saved_port
viewloc:        .word   0, 0
mapbits:        .addr   MGTK::screen_mapbits
mapwidth:       .byte   MGTK::screen_mapwidth
reserved:       .byte   0
maprect:        .word   0, 0, kScreenWidth-1, kScreenHeight-1
pattern:        .res    8, $FF
colormasks:     .byte   MGTK::colormask_and, MGTK::colormask_or
penloc:         .word   0, 0
penwidth:       .byte   1
penheight:      .byte   1
penmode:        .byte   0
textback:       .byte   MGTK::textbg_black
textfont:       .addr   0
        REF_GRAFPORT_MEMBERS
.endparams

active_saved:           ; saved copy of $F4...$FF when ZP swapped
        .addr   saved_port
        .res    10, 0

zp_saved:               ; top half of ZP for when preserve_zp_flag set
        .res    128, 0

        ;; cursor shown/hidden flags/counts
cursor_flag:                    ; high bit clear if cursor drawn, set if not drawn
        .byte   0
cursor_count:
        .byte   $FF             ; decremented on hide, incremented on shown; 0 = visible

        DEFINE_POINT cursor_pos, 0, 0

mouse_state:
mouse_x:        .word   0
mouse_y:        .word   0
mouse_status:   .byte   0       ; bit 7 = is down, bit 6 = was down, still down

mouse_scale_x:  .byte   $00
mouse_scale_y:  .byte   $00

mouse_hooked_flag:              ; High bit set if mouse is "hooked", and calls
        .byte   0               ; bypassed; never appears to be set.

mouse_hook:
        .addr   0

cursor_hotspot_x:  .byte   $00
cursor_hotspot_y:  .byte   $00

cursor_savebits:
        .res    3*MGTK::cursor_height           ; Saved 3 screen bytes per row.

        kCursorDrawDataSize = 3 ; col, y1, y2 - not clamped
cursor_restore_data:
        .res    kCursorDrawDataSize             ; Saved values of `cursor_col`..`cursor_y2`.
cursor_draw_data:
        .res    kCursorDrawDataSize             ; Saved values of `cursor_col`..`cursor_y2`.

pointer_cursor:
        PIXELS  ".............."
        PIXELS  ".#............"
        PIXELS  ".##..........."
        PIXELS  ".###.........."
        PIXELS  ".####........."
        PIXELS  ".#####........"
        PIXELS  ".######......."
        PIXELS  ".#.##........."
        PIXELS  "....##........"
        PIXELS  "....##........"
        PIXELS  ".....##......."
        PIXELS  ".............."

        PIXELS  "##............"
        PIXELS  "###..........."
        PIXELS  "####.........."
        PIXELS  "#####........."
        PIXELS  "######........"
        PIXELS  "#######......."
        PIXELS  "########......"
        PIXELS  "########......"
        PIXELS  "#######......."
        PIXELS  "...####......."
        PIXELS  "....####......"
        PIXELS  "....####......"

        .byte   1,1

ibeam_cursor:
        PIXELS  ".............."
        PIXELS  ".##...##......"
        PIXELS  "...#.#........"
        PIXELS  "....#........."
        PIXELS  "....#........."
        PIXELS  "....#........."
        PIXELS  "....#........."
        PIXELS  "....#........."
        PIXELS  "...#.#........"
        PIXELS  ".##...##......"
        PIXELS  ".............."
        PIXELS  ".............."

        PIXELS  ".##...##......"
        PIXELS  "####.####....."
        PIXELS  ".#######......"
        PIXELS  "...###........"
        PIXELS  "...###........"
        PIXELS  "...###........"
        PIXELS  "...###........"
        PIXELS  "...###........"
        PIXELS  ".#######......"
        PIXELS  "####.####....."
        PIXELS  ".##...##......"
        PIXELS  ".............."

        .byte   4,5

watch_cursor:
        PIXELS  "..#######....."
        PIXELS  "..#######....."
        PIXELS  "..#######....."
        PIXELS  ".#.......#...."
        PIXELS  ".#....#..#...."
        PIXELS  ".#..##...##..."
        PIXELS  ".#.......#...."
        PIXELS  ".#.......#...."
        PIXELS  "..#######....."
        PIXELS  "..#######....."
        PIXELS  "..#######....."
        PIXELS  ".............."

        PIXELS  "..#######....."
        PIXELS  "..#######....."
        PIXELS  "..#######....."
        PIXELS  ".#########...."
        PIXELS  ".#########...."
        PIXELS  ".##########..."
        PIXELS  ".#########...."
        PIXELS  ".#########...."
        PIXELS  "..#######....."
        PIXELS  "..#######....."
        PIXELS  "..#######....."
        PIXELS  ".............."

        .byte   5,5

system_cursor_table_lo: .byte   <pointer_cursor, <ibeam_cursor, <watch_cursor
system_cursor_table_hi: .byte   >pointer_cursor, >ibeam_cursor, >watch_cursor

.proc SetPointerCursor
        ldx     #$FF
        stx     cursor_count
        inx                     ; X = 0
        stx     cursor_flag
        copy16  #pointer_cursor, params_addr
        FALL_THROUGH_TO SetCursorImpl
.endproc ; SetPointerCursor

;;; ============================================================
;;; SetCursor


.proc SetCursorImpl
        php
        sei

        ;; SystemCursor?
        lda     params_addr+1
    IF ZERO
        ldx     params_addr
        copy8   system_cursor_table_lo-1,x, params_addr
        copy8   system_cursor_table_hi-1,x, params_addr+1
    END_IF

        ldax    params_addr

        ;; No-op if same
        cmp     active_cursor
        bne     :+
        cpx     active_cursor+1
        bne     :+
        bit     cursor_flag
        bpl     finish
:
        stax    active_cursor
        addax8  #MGTK::Cursor::mask
        stax    active_cursor_mask

        ldy     #MGTK::Cursor::hotspot
        lda     (params_addr),y
        sta     cursor_hotspot_x
        iny
        lda     (params_addr),y
        sta     cursor_hotspot_y

        jsr     RestoreCursorBackground
        jsr     DrawCursor

finish:
        plp
        rts
.endproc ; SetCursorImpl

;;; ============================================================

;;; Cursor updating is split into three part - a "pre-draw" phase, a
;;; "restore" phase, and a "finish draw" phase. This is because there
;;; is a limited time budget within the vertical blanking interval to
;;; avoid tearing/flicker. By doing all of the computations in advance
;;; the actual restore/draw can be kept under the budget.

        cursor_bytes      := $82 ; `kCursorDrawDataSize` bytes here hold state for draw/restore
        cursor_col        := $82 ; column (0...39)
        cursor_y1         := $83 ; top row of cursor - 1
        cursor_y2         := $84 ; bottom row of cursor

        vid_ptr           := $88

;;; Do all of the calculations and shifting for the cursor bytes,
;;; without actually drawing.
.proc PreDrawCursor
        ;; ZP locations
        drawbits_index  := $92
        savebits_index  := $93
        cursor_bits     := $94  ; 3 bytes
        cursor_mask     := $97  ; 3 bytes
        cursor_mod7     := $9A
        tmp_y           := $9B

        ;; Compute rows to draw
        lda     cursor_pos::ycoord
        clc
        sbc     cursor_hotspot_y
        sta     cursor_y1
        clc
        adc     #MGTK::cursor_height
    IF A >= #192
        lda     #191
    END_IF
        sta     cursor_y2

        ;; Compute bytes to draw, and pre-shift table
        sec
        sbc     cursor_y1       ; number of lines
        asl                     ; *= 2
        sbc     #0              ; -1
        sta     drawbits_index  ; index into `active_cursor`/`active_cursor_mask`

        ;; Ensure we don't try to draw above screen row 0
        lda     cursor_y1
    IF A >= #192
        copy8   #AS_BYTE{-1}, cursor_y1
    END_IF

        lda     cursor_pos::xcoord
        sec
        sbc     cursor_hotspot_x
        tax
        lda     cursor_pos::xcoord+1
        sbc     #0
    IF NEG
        txa                            ; X-coord is negative: X-reg = X-coord + 256
        ror     a                      ; Will shift in zero:  X-reg = X-coord/2 + 128
        tax                            ; Negative mod7 table starts at 252 (since 252%7 = 0), and goes backwards
        ldy     mod7_table+252-128,x   ; Index (X-coord / 2 = X-reg - 128) relative to mod7_table+252
        lda     #$FF                   ; Char index = -1
        bmi     set_divmod             ; always
    END_IF
        ;; "else"
        jsr     DivMod7

set_divmod:
        sta     cursor_col             ; char index in line

        tya
        rol     a
        cmp     #7
        bcc     :+
        sbc     #7
:       tay

        sty     cursor_mod7
        copylohi shift_table_main_low,y, shift_table_main_high,y, cursor_shift_main_addr
        copylohi shift_table_aux_low,y, shift_table_aux_high,y, cursor_shift_aux_addr

        ;; Set up loop invariants (for here, actual draw, and restore
        ;; code) Note that even though we don't write to the graphics
        ;; screen here, the pre-computed cursor mask/bits are stashed
        ;; in a buffer on text page 1, so we need to match main/aux
        ;; pages for when `FinishDrawCursor` reading/writing, so we
        ;; still twiddle `LOWSCR`/`HISCR` here.
        lda     #<LOWSCR/2
        rol     a                      ; if mod >= 7, then will be HISCR, else LOWSCR
        sta     switch_sta2
        sta     finish_switch_sta2
        eor     #1
        sta     switch_sta1
        sta     finish_switch_sta1

        ldx     #OPC_NOP
        and     #1
    IF NOT_ZERO
        ldx     #OPC_DEY
    END_IF
        stx     switch_dey
        stx     finish_switch_dey

        ;; Stash calculations for later use in `FinishDrawCursor` and `RestoreCursorBackground`
        COPY_BYTES kCursorDrawDataSize, cursor_bytes, cursor_draw_data

        ;; --------------------------------------------------
        ;; Iterate from bottom of cursor to the top

        ldx     #(MGTK::cursor_height * 3) - 1 ; index into `cursor_savebits`
        ldy     cursor_y2
    DO
        sty     cursor_y2
        stx     savebits_index

        ;; Look up the cursor bits/mask for this row, stash in `cursor_bits`/`cursor_mask`
        ldy     drawbits_index
        ldx     #MGTK::cursor_width - 1
      DO
        active_cursor := * + 1
        lda     SELF_MODIFIED,y
        sta     cursor_bits,x
        active_cursor_mask := * + 1
        lda     SELF_MODIFIED,y
        sta     cursor_mask,x
      WHILE dey : dex : POS
        sty     drawbits_index
        lda     #0              ; third byte starts off empty
        sta     cursor_bits+2
        sta     cursor_mask+2

        ;; If needed, expand `cursor_bits`/`cursor_mask` to 3 bytes
        ldx     cursor_mod7
      IF NOT ZERO
        ASSERT_EQUALS cursor_bits + 3, cursor_mask
        ;; Enter this loop with A=`cursor_mask+2` from above (i.e. 0)
        ldx     #(3 + 3) - 1    ; do both bits and mask in the loop
       DO
        ldy     cursor_bits-1,x

        cursor_shift_main_addr := * + 1
        ora     SELF_MODIFIED,y
        sta     cursor_bits,x

        cursor_shift_aux_addr := * + 1
        lda     SELF_MODIFIED,y
       WHILE dex : NOT ZERO
        sta     cursor_bits
      END_IF

        ;; Now record `cursor_mask` and `cursor_bits` into
        ;; `cursor_drawmask` and `cursor_drawbits` for
        ;; `FinishDrawCursor` to use later.

        ldx     savebits_index
        ldy     cursor_col

        ;; First byte
        switch_sta1 := *+1
        sta     $C0FF
        lda     #0
        jsr     do_byte

        ;; Third byte (on same page)
        iny
        lda     #2
        jsr     do_byte

        ;; Second byte
        switch_dey := *
        dey
        switch_sta2 := *+1
        sta     $C0FF
        lda     #1
        jsr     do_byte

        ldy     cursor_y2
    WHILE dey : Y <> cursor_y1
        sta     LOWSCR
        rts

do_byte:
        cpy     #40
      IF CC
        sty     tmp_y
        tay

        ;; The shifted mask/bits are stashed in a buffer on text page 1
        ;; (main or aux, depending on page switching)

        .assert cursor_drawmask >= $400 && cursor_drawmask <= $800, error, "on text page"
        lda     cursor_mask,y
        sta     cursor_drawmask,x

        .assert cursor_drawbits >= $400 && cursor_drawbits <= $800, error, "on text page"
        lda     cursor_bits,y
        sta     cursor_drawbits,x

        ldy     tmp_y
        dex
      END_IF
        rts
.endproc ; PreDrawCursor

active_cursor        := PreDrawCursor::active_cursor
active_cursor_mask   := PreDrawCursor::active_cursor_mask

;;; Entry point for simple drawing, without worrying about vertical
;;; blanking.
.proc DrawCursor
        jsr     PreDrawCursor
        FALL_THROUGH_TO FinishDrawCursor
.endproc ; DrawCursor

;;; Assumes `PreDrawCursor` has been called. This does the actual
;;; drawing using the stashed `cursor_draw_data`, `cursor_drawmask`
;;; and `cursor_drawbits`. Prepares `cursor_savebits` and
;;; `cursor_restore_data` for next call to `RestoreCursorBackground`.
.proc FinishDrawCursor
        lda     #0
        sta     cursor_count
        sta     cursor_flag

        ;; Unstash calculations from `DrawCursor`
        ldx     #kCursorDrawDataSize-1
    DO
        lda     cursor_draw_data,x
        sta     cursor_bytes,x  ; for us to use
        sta     cursor_restore_data,x ; for next `RestoreCursorBackground` call
    WHILE dex : POS

        ;; SMC `RestoreCursorBackground` to match us
        copy8   switch_sta2, restore_switch_sta2
        copy8   switch_sta1, restore_switch_sta1
        copy8   switch_dey, restore_switch_dey

        ;; --------------------------------------------------
        ;; Iterate from bottom of cursor to the top

        ldx     #(MGTK::cursor_height * 3) - 1 ; index into `cursor_savebits`
        ldy     cursor_y2
    DO
        lda     hires_table_lo,y
        sta     vid_ptr
        lda     hires_table_hi,y
        ora     #$20
        sta     vid_ptr+1

        sty     cursor_y2
        ldy     cursor_col

        ;; First byte
        switch_sta1 := *+1
        sta     $C0FF
        jsr     do_byte

        ;; Third byte (on same page)
        iny
        jsr     do_byte

        ;; Second byte
        switch_dey := *
        dey
        switch_sta2 := *+1
        sta     $C0FF
        jsr     do_byte

        ldy     cursor_y2
    WHILE dey : Y <> cursor_y1
        sta     LOWSCR
        rts

do_byte:
        cpy     #40
    IF CC
        lda     (vid_ptr),y
        sta     cursor_savebits,x
        ora     cursor_drawmask,x
        eor     cursor_drawbits,x
        sta     (vid_ptr),y
        dex
    END_IF
        rts
.endproc ; FinishDrawCursor
finish_switch_sta1 := FinishDrawCursor::switch_sta1
finish_switch_sta2 := FinishDrawCursor::switch_sta2
finish_switch_dey := FinishDrawCursor::switch_dey

;;; Erase the previously drawn cursor, using `cursor_restore_data`
;;; calculated in `PreDrawCursor` and the `cursor_savebits` captured
;;; in `FinishDrawCursor`.
.proc RestoreCursorBackground
        lda     cursor_count    ; already hidden?
        bne     ret
        bit     cursor_flag
        bmi     ret

        ;; Unstash calculations from `FinishDrawCursor`
        COPY_BYTES kCursorDrawDataSize, cursor_restore_data, cursor_bytes

        ;; --------------------------------------------------
        ;; Iterate from bottom of cursor to the top

        ldx     #(MGTK::cursor_height * 3) - 1 ; index into `cursor_savebits`
        ldy     cursor_y2
    DO
        lda     hires_table_lo,y
        sta     vid_ptr
        lda     hires_table_hi,y
        ora     #$20
        sta     vid_ptr+1

        sty     cursor_y2

        ldy     cursor_col

        ;; First byte
        switch_sta1 := *+1
        sta     $C0FF
        jsr     do_byte

        ;; Third byte (on same page)
        iny
        jsr     do_byte

        ;; Second byte
        switch_dey := *
        dey
        switch_sta2 := *+1
        sta     $C0FF
        jsr     do_byte

        ldy     cursor_y2
    WHILE dey : Y <> cursor_y1
        sta     LOWSCR
ret:    rts

do_byte:
        cpy     #40
      IF CC
        lda     cursor_savebits,x
        sta     (vid_ptr),y
        dex
      END_IF
        rts

.endproc ; RestoreCursorBackground
restore_switch_sta1 := RestoreCursorBackground::switch_sta1
restore_switch_sta2 := RestoreCursorBackground::switch_sta2
restore_switch_dey := RestoreCursorBackground::switch_dey

;;; ============================================================
;;; ShowCursor

.proc ShowCursorImpl
        php
        sei
        ;; If count is already 0, do nothing. (Unbalanced calls!)
        lda     cursor_count
        beq     done
        inc     cursor_count
        bmi     done
        beq     :+
        dec     cursor_count    ; TODO: Is this necessary?
:
    IF bit cursor_flag : NC
        jsr     DrawCursor
    END_IF

done:
        plp
        rts
.endproc ; ShowCursorImpl

;;; ============================================================
;;; ObscureCursor

.proc ObscureCursorImpl
        php
        sei
        jsr     RestoreCursorBackground
        lda     #$80
        sta     cursor_flag
        plp
        rts
.endproc ; ObscureCursorImpl

;;; ============================================================
;;; HideCursor

.proc HideCursorImpl
        php
        sei
        jsr     RestoreCursorBackground
        dec     cursor_count
        plp
.endproc ; HideCursorImpl
mrts:   rts

;;; ============================================================

cursor_throttle:
        .byte   0

.proc MoveCursor
        bit     use_interrupts
        bpl     :+

        .assert kKeyboardMouseStateInactive = 0, error, "kKeyboardMouseStateInactive must be 0"
        lda     kbd_mouse_state
        bne     :+
        dec     cursor_throttle
        lda     cursor_throttle
        bpl     mrts
        lda     #2
        sta     cursor_throttle
:

        ;; --------------------------------------------------

        bit     no_mouse_flag
        bmi     :+
        jsr     ReadMousePos

:       bit     no_mouse_flag
        bpl     :+
        lda     #0
        sta     mouse_status

        .assert kKeyboardMouseStateInactive = 0, error, "kKeyboardMouseStateInactive must be 0"
:       lda     kbd_mouse_state
        beq     :+
        jsr     HandleKeyboardMouse
:

        ;; --------------------------------------------------

        ldx     #2
:       lda     mouse_x,x
        cmp     cursor_pos,x
        bne     mouse_moved
        dex
        bpl     :-
        bmi     no_move

        ;; --------------------------------------------------

mouse_moved:
        ;; Updated position
        ldx     #2
:       lda     mouse_x,x
        sta     cursor_pos,x
        dex
        bpl     :-

        lda     cursor_count
        bne     no_move

        ;; Pre-calculate the cursor coordinates, shifted bits and mask bytes
        jsr     PreDrawCursor

        jsr     WaitVBLImpl

        ;; NTSC VBI budget is 4550 cycles (70 rows x 65 cycles/row)
        ;; The below is ~3778 cycles, which is sufficient to avoid
        ;; tearing. It can be reduced to at least ~2903 by inlining,
        ;; at the expense of size.

        jsr     RestoreCursorBackground
        jsr     FinishDrawCursor

no_move:
.endproc ; MoveCursor
rts4:   rts

;;; ============================================================

.proc ReadMousePos
        ldy     #READMOUSE
        jsr     CallMouse
    IF bit mouse_hooked_flag : NC
        ldx     mouse_firmware_hi
        lda     MOUSE_X_LO->$C000,x
        sta     mouse_x
        lda     MOUSE_X_HI->$C000,x
        sta     mouse_x+1
        lda     MOUSE_Y_LO->$C000,x
        sta     mouse_y
    END_IF

        ;; Scale X
        ldy     mouse_scale_x
    IF NOT ZERO
      DO
        asl     mouse_x
        rol     mouse_x+1
      WHILE dey : NOT ZERO
    END_IF

        ;; Scale Y
        ldy     mouse_scale_y
    IF NOT ZERO
        lda     mouse_y
      DO
        asl     a
      WHILE dey : NOT ZERO
        sta     mouse_y
    END_IF

    IF bit mouse_hooked_flag : NC
        lda     MOUSE_STATUS->$C000,x
        sta     mouse_status
    END_IF

        rts
.endproc ; ReadMousePos

;;; ============================================================
;;; GetCursorAdr

.proc GetCursorAdrImpl
        ldax    active_cursor
        jmp     store_xa_at_params
.endproc ; GetCursorAdrImpl

;;; ============================================================

;;; Inputs: Y = routine
;;; NOTE: C does not reflect call result

.proc CallMouseWithROMBankedIn
        ;; Mouse firmware inspects ROM `VERSION` byte
        bit     RDLCRAM
        php
        bit     ROMIN2          ; Bank ROM in unconditionally

        jsr     CallMouse

        plp
    IF NS
        bit     LCBANK1         ; Bank RAM back in if needed
        bit     LCBANK1
    END_IF

        rts
.endproc ; CallMouseWithROMBankedIn

;;; ============================================================

        ;; Call mouse firmware, operation in Y, param in A
.proc CallMouse
        proc_ptr          := $88

        bit     no_mouse_flag
        bmi     rts4

    IF bit mouse_hooked_flag : NC
        pha
        ldx     mouse_firmware_hi ; set `proc_ptr` to $Cn00
        stx     proc_ptr+1
        lda     #$00
        sta     proc_ptr
        lda     (proc_ptr),y
        sta     proc_ptr        ; set `proc_ptr` to $CnXX
        pla
        ldy     mouse_operand
        jmp     (proc_ptr)
    END_IF

        jmp     (mouse_hook)
.endproc ; CallMouse


;;; Init parameters

machid: .byte   0
subid:  .byte   0
op_sys: .byte   $00
slot_num:
        .byte   $00
use_interrupts:
        .byte   $00

always_handle_irq:
        .byte   $00

savebehind_size:
        .word   0
savebehind_usage:
        .word   0

desktop_initialized_flag:
        .byte   0

save_p_reg:
        .byte   $00


;;; ============================================================
;;; StartDeskTop

;;; 12 bytes of params, copied to $82

.proc StartDeskTopImpl
        PARAM_BLOCK params, $82
machine         .byte
subid           .byte
op_sys          .byte
slot_num        .byte
use_irq         .byte
sysfontptr      .addr
savearea        .addr
savesize        .word
        END_PARAM_BLOCK

        php
        pla
        sta     save_p_reg

        COPY_BYTES 5, params::machine, machid

        lda     #$7F
        sta     standard_port::textback

        copy16  params::sysfontptr, standard_port::textfont
        copy16  params::savearea, savebehind_buffer
        copy16  params::savesize, savebehind_size

        jsr     SetIRQMode
        jsr     SetOpSys

        ldy     #MGTK::Font::height
        lda     (params::sysfontptr),y
        tax
        stx     sysfont_height
        dex
        dex
        dex
        stx     goaway_height                 ; goaway height = font height - 3

        tax
        inx
        inx
        stx     hilite_menu_rect + MGTK::Rect::y2 ; menu bar height = font height + 2

        inx
        stx     wintitle_height               ; win title height = font height + 3

        stx     menu_bar_rect + MGTK::Rect::y2
        stx     menu_hittest_rect + MGTK::Rect::y1
        stx     menu_fill_rect + MGTK::Rect::y1

        inx                                   ; font height + 4: top of desktop area
        stx     set_port_viewloc+MGTK::Point::ycoord
        stx     winframe_top
        stx     desktop_mapinfo+MGTK::MapInfo::viewloc+MGTK::Point::ycoord
        stx     desktop_mapinfo+MGTK::MapInfo::maprect+MGTK::Rect::y1

        stx     menu_item_y_table
        dex
        dex

        clc
        ldy     #$00
    DO
        txa
        adc     menu_item_y_table,y
        iny
        sta     menu_item_y_table,y
    WHILE Y < #MGTK::max_menu_items

        ldx     #0
        stx     mouse_scale_y
        inx
        stx     mouse_scale_x

        ;; --------------------------------------------------
        ;; With ROM banked in, determine mouse scaling and VBL

        bit     RDLCRAM
        php
        bit     ROMIN2          ; Bank ROM

        ldax    #vbl_iie_proc   ; default
    IF bit subid : VC
        ;; Per Technical Note: Apple IIc #1: Mouse Differences on IIe and IIc
        ;; https://web.archive.org/web/2007/http://web.pdx.edu/~heiss/technotes/aiic/tn.aiic.1.htm
        inc     mouse_scale_x
        inc     mouse_scale_y

        ldax    #vbl_iic_proc

        ;; Franklin ACE 500?
        ldy     $FB1E
      IF Y = #$AD
        ;; From testing on real hardware, ACE 500 (unlike ACE 2x00)
        ;; does not seem to support either IIe-like or IIc-like VBL.
        ldax    #vbl_none_proc
      END_IF
    ELSE
        ;; IIe or IIgs?

        CALL    IDROUTINE, C=1
      IF CC
        ;; IIgs
        ldax    #vbl_iigs_proc
      END_IF

        ldy     IDBYTEMACIIE
      IF Y = #$02
        ;; Macintosh IIe Option Card
        ;; RDVBLBAR exists and per @mgcaret allows 60Hz timing but is
        ;; not sync'd to the actual video refresh, so ignore it. It is
        ;; also buggy on v2.2.2d1 per @peterferrie and never fires so
        ;; we would hang.
        ldax    #vbl_none_proc
      END_IF

    END_IF
        stax    vbl_proc_addr

        plp
      IF NS
        bit     LCBANK1         ; Bank RAM back in if needed
        bit     LCBANK1
      END_IF

        ;; --------------------------------------------------

        ldx     slot_num
        jsr     FindMouse

        bit     slot_num
        bpl     found_mouse
        txa
    IF ZERO
        EXIT_CALL MGTK::Error::no_mouse
    END_IF

        lda     slot_num
        and     #$7F
        beq     found_mouse
        cpx     slot_num
        beq     found_mouse
        EXIT_CALL $91

found_mouse:
        stx     slot_num

        lda     #$80
        sta     desktop_initialized_flag

        ldy     slot_num
        bne     no_mouse
        bit     use_interrupts
        bpl     no_mouse
        asl
        sta     use_interrupts
no_mouse:

        ldy     #params::slot_num - params
        lda     slot_num
        sta     (params_addr),y
        iny
        lda     use_interrupts
        sta     (params_addr),y
        bit     use_interrupts
        bpl     no_irq
        bit     op_sys
        bpl     no_irq

        MLI_CALL ALLOC_INTERRUPT, alloc_interrupt_params

no_irq:
        ldy     #SETMOUSE
        lda     #1

        bit     use_interrupts
        bpl     :+
        cli
        ora     #8
:
        jsr     CallMouseWithROMBankedIn ; ensure `VERSION` is accurate

        jsr     InitGrafImpl
        jsr     SetPointerCursor
        jsr     FlushEventsImpl

        lda     #0
        sta     current_window+1

reset_desktop:
        jsr     SaveParamsAndStack ; restored by call below
        jsr     SetDesktopPort

        ;; TODO: Consider clearing `KBDSTRB` to avoid lingering keypresses.

        ;; Fills the desktop background on startup (menu left black)
        MGTK_CALL MGTK::SetPattern, desktop_pattern
        MGTK_CALL MGTK::PaintRect, desktop_mapinfo+MGTK::MapInfo::maprect
        jmp     RestoreParamsAndStack
.endproc ; StartDeskTopImpl

        DEFINE_ALLOC_INTERRUPT_PARAMS alloc_interrupt_params, InterruptHandler
        DEFINE_DEALLOC_INTERRUPT_PARAMS dealloc_interrupt_params


.proc SetIRQMode
        lda     #0
        sta     always_handle_irq

        lda     use_interrupts
        beq     irts
        ldy     #$80

        cmp     #1
        beq     irq_on
        cmp     #3
        bne     irq_err

        sty     always_handle_irq
irq_on:
        sty     use_interrupts
irts:   rts

irq_err:
        EXIT_CALL MGTK::Error::invalid_irq_setting
.endproc ; SetIRQMode

.proc SetOpSys
        lda     op_sys
        beq     is_prodos
        lsr
        beq     is_pascal

        EXIT_CALL MGTK::Error::invalid_op_sys

is_prodos:
        lda     #$80
        sta     op_sys
is_pascal:
        rts
.endproc ; SetOpSys

;;; ============================================================
;;; StopDeskTop

.proc StopDeskTopImpl
        ldy     #SETMOUSE
        lda     #MOUSE_MODE_OFF
        jsr     CallMouse
        ldy     #SERVEMOUSE
        jsr     CallMouse

    IF bit use_interrupts : NS
      IF bit op_sys : NS
        copy8   alloc_interrupt_params::int_num, dealloc_interrupt_params::int_num
        MLI_CALL DEALLOC_INTERRUPT, dealloc_interrupt_params
      END_IF
    END_IF

        lda     save_p_reg
        pha
        plp
        copy8   #0, desktop_initialized_flag
        rts
.endproc ; StopDeskTopImpl

;;; ============================================================
;;; SetUserHook

;;; 3 bytes of params, copied to $82

before_events_hook := before_events_hook_jmp + 1
after_events_hook := after_events_hook_jmp + 1
.proc SetUserHookImpl
        PARAM_BLOCK params, $82
hook_id         .byte
routine_ptr     .addr
        END_PARAM_BLOCK

        lda     params::hook_id
        cmp     #1
        bne     :+

        lda     params::routine_ptr+1
        bne     clear_before_events_hook
        sta     before_events_hook+1
        lda     params::routine_ptr
        sta     before_events_hook
        rts

:       cmp     #2
        bne     invalid_hook

        lda     params::routine_ptr+1
        bne     clear_after_events_hook
        sta     after_events_hook+1
        lda     params::routine_ptr
        sta     after_events_hook
        rts

clear_before_events_hook:
        lda     #0
        sta     before_events_hook
        sta     before_events_hook+1
        rts

clear_after_events_hook:
        lda     #0
        sta     after_events_hook
        sta     after_events_hook+1
        rts

invalid_hook:
        EXIT_CALL MGTK::Error::invalid_hook
.endproc ; SetUserHookImpl


.proc CallBeforeEventsHook
        lda     before_events_hook+1
    IF NOT ZERO
        jsr     SaveParamsAndStack ; restored by call below

        jsr     before_events_hook_jmp
        php
        jsr     RestoreParamsAndStack
        plp
    END_IF

        rts
.endproc ; CallBeforeEventsHook
before_events_hook_jmp:
        jmp     $0000


.proc CallAfterEventsHook
        lda     after_events_hook+1
        beq     :+
        jsr     SaveParamsAndStack ; restored by call below

        jsr     after_events_hook_jmp
        php
        jsr     RestoreParamsAndStack
        plp
:       rts
.endproc ; CallAfterEventsHook
after_events_hook_jmp:
        jmp     $0000


params_addr_save:
        .addr   0

stack_ptr_save:
        .byte   0

.proc SaveParamsAndStack
        copy16  params_addr, params_addr_save
        copy8   stack_ptr_stash, stack_ptr_save
        lsr     preserve_zp_flag
        rts
.endproc ; SaveParamsAndStack

.proc RestoreParamsAndStack
        ;; Note that `FindWindowImpl` has an optimized copy of this
        ;; code that doesn't bother restoring stack and port.
        asl     preserve_zp_flag
        copy16  params_addr_save, params_addr

        FALL_THROUGH_TO SetAndPreparePort, AX=active_port
.endproc ; RestoreParamsAndStack

.proc SetAndPreparePort
        stax    $82
        copy8   stack_ptr_save, stack_ptr_stash

        ldy     #.sizeof(MGTK::GrafPort)-1
    DO
        copy8   ($82),y, current_grafport,y
    WHILE dey : POS

        jmp     prepare_port
.endproc ; SetAndPreparePort


.proc SetStandardPort
        ldax    #standard_port
        bne     SetAndPreparePort ; always
.endproc ; SetStandardPort

.proc SetDesktopPort
        jsr     SetStandardPort
        MGTK_CALL MGTK::SetPortBits, desktop_mapinfo
        rts
.endproc ; SetDesktopPort


.params desktop_mapinfo
        ;; `viewloc` and `maprect` initialized by `StartDeskTopImpl`
        DEFINE_POINT viewloc, 0, 13
mapbits:        .word   $2000
mapwidth:       .byte   $80
reserved:       .res    1
        DEFINE_RECT maprect, 0, 0, kScreenWidth-1, kScreenHeight-1
        REF_MAPINFO_MEMBERS
.endparams

desktop_pattern:
        .byte   %01010101
        .byte   %10101010
        .byte   %01010101
        .byte   %10101010
        .byte   %01010101
        .byte   %10101010
        .byte   %01010101
        .byte   %10101010

checkerboard_pattern:
        .byte   %01010101
        .byte   %10101010
        .byte   %01010101
        .byte   %10101010
        .byte   %01010101
        .byte   %10101010
        .byte   %01010101
        .byte   %10101010

;;; ============================================================
;;; AttachDriver

;;; 2 bytes of params, copied to $82

.proc AttachDriverImpl
        PARAM_BLOCK params, $82
hook         .addr
mouse_state  .word
        END_PARAM_BLOCK

    IF bit desktop_initialized_flag : NC
        copy16  params::hook, mouse_hook

        ldax    #mouse_state
        ldy     #2
        jmp     store_xa_at_y
    END_IF

        EXIT_CALL MGTK::Error::desktop_already_initialized
.endproc ; AttachDriverImpl

;;; ============================================================
;;; PeekEvent / GetEvent

.proc PeekOrGetEventImpl
peek:   clc
        .byte   OPC_BCS         ; mask next byte
get:    sec

        ;; C=0 for `PeekEvent`, C=1 for `GetEvent`

        php
        bit     use_interrupts
        bpl     :+
        sei
        bmi     no_check

:       jsr     CheckEventsImpl

no_check:
        jsr     NextEvent
        bcs     no_event

        plp
        php
        bcc     :+              ; skip advancing tail mark if in peek mode
        sta     eventbuf_tail

:       tax
        ldy     #0              ; Store 5 bytes at params
:       lda     eventbuf,x
        sta     (params_addr),y
        inx
        iny
        cpy     #4
        bne     :-
        lda     #0
        sta     (params_addr),y
        beq     ret

no_event:
        jsr     ReturnMoveEvent

ret:    plp
        bit     use_interrupts
        bpl     :+
        cli
:       rts
.endproc ; PeekOrGetEventImpl
PeekEventImpl := PeekOrGetEventImpl::peek
GetEventImpl := PeekOrGetEventImpl::get

;;; ============================================================

;;; 5 bytes of params, copied to $82

.proc PostEventImpl
        PARAM_BLOCK params, $82
kind    .byte
xcoord  .word                  ; also used for key/modifiers/window id
ycoord  .word
        END_PARAM_BLOCK

        php
        sei
        lda     params::kind
        bmi     event_ok

        cmp     #MGTK::EventKind::update
        bcs     bad_event
        cmp     #MGTK::EventKind::key_down
        beq     event_ok

        ldx     params::xcoord
        ldy     params::xcoord+1
        lda     params::ycoord
        jsr     SetMouseCoords
        jsr     SetMousePos

event_ok:
        jsr     PutEvent
        bcs     no_room
        tax

        ldy     #0
:       lda     (params_addr),y
        sta     eventbuf,x
        inx
        iny
        cpy     #MGTK::short_event_size
        bne     :-

        plp
        rts

bad_event:
        lda     #MGTK::Error::invalid_event
        bmi     error_return

no_room:
        lda     #MGTK::Error::event_queue_full
error_return:
        plp
        jmp     exit_with_a
.endproc ; PostEventImpl


        ;; Return a no_event (if mouse up) or drag event (if mouse down)
        ;; and report the current mouse position.
.proc ReturnMoveEvent
        lda     #MGTK::EventKind::no_event
        .assert MGTK::EventKind::no_event = 0, error, "MGTK::EventKind::no_event is not zero"
        tay

    IF bit mouse_status : NS
        lda     #MGTK::EventKind::drag
    END_IF

        ;; Y = 0
        sta     (params_addr),y         ; Store 5 bytes at params
        iny
    DO
        lda     cursor_pos-1,y
        sta     (params_addr),y
    WHILE iny : Y <> #MGTK::event_size
        rts
.endproc ; ReturnMoveEvent


;;; ============================================================
;;; CheckEvents


.params input
state:  .byte   0

key        := *
kmods      := * + 1

xpos       := *
ypos       := * + 2
modifiers  := * + 3

        .res    4, 0
.endparams

.proc CheckEventsImpl
        bit     use_interrupts
        bpl     irq_entry
        EXIT_CALL MGTK::Error::irq_in_use

irq_entry:
        sec                     ; called from interrupt handler
        jsr     CallBeforeEventsHook
        bcc     end

        jsr     ComputeModifiers
        sta     input::modifiers

        jsr     MoveCursor      ; will consume keypress if in `kbd_mouse_state`
        lda     mouse_status    ; bit 7 = is down, bit 6 = was down, still down
        asl     a
        eor     mouse_status
        bmi     mouse           ; N = (is down & !was down)
        bcs     end             ; C = is down

        ;; --------------------------------------------------
        ;; Keyboard event?

        bit     check_kbd_flag
        bpl     mouse

        .assert kKeyboardMouseStateInactive = 0, error, "kKeyboardMouseStateInactive must be 0"
        lda     kbd_mouse_state
        bne     mouse           ; key consumed in `MoveCursor`

        lda     KBD
        bpl     end             ; no key
        and     #CHAR_MASK
        sta     input::key
        bit     KBDSTRB         ; clear strobe

        ;; Check if "MouseKeys" mode should be activated
        jsr     CheckActivateMouseKeys
        bcc     end

        lda     input::modifiers
        sta     input::kmods
        lda     #MGTK::EventKind::key_down
        sta     input::state
        bne     put_key_event   ; always

        ;; --------------------------------------------------
        ;; Mouse event?

mouse:
        bcc     up
        lda     input::modifiers
        beq     :+
        lda     #MGTK::EventKind::apple_key
        bne     set_state       ; always

:       lda     #MGTK::EventKind::button_down
        bne     set_state       ; always

up:     bit     mouse_status
        bvc     end
        lda     #MGTK::EventKind::button_up

set_state:
        sta     input::state

        COPY_BYTES 3, cursor_pos, input::key

put_key_event:
        jsr     PutEvent
        tax                     ; X = offset in `eventbuf`
        ldy     #0
    DO
        copy8   input,y, eventbuf,x
    WHILE inx : iny : Y <> #MGTK::short_event_size

end:    jmp     CallAfterEventsHook
.endproc ; CheckEventsImpl

;;; ============================================================
;;; Interrupt Handler

int_stash_zp:
        .res    9, 0
int_stash_rdpage2:
        .byte   0
int_stash_rd80store:
        .byte   0

.proc InterruptHandler
        cld                     ; required for interrupt handlers

body:                           ; returned by GetIntHandler

        lda     RDPAGE2         ; record softswitch state
        sta     int_stash_rdpage2
        lda     RD80STORE
        sta     int_stash_rd80store
        lda     LOWSCR
        sta     SET80STORE

        COPY_BYTES 9, $82, int_stash_zp ; preserve 9 bytes of ZP

        ldy     #SERVEMOUSE
        jsr     CallMouse
        bcs     :+
        jsr     CheckEventsImpl::irq_entry
        clc
:
        bit     always_handle_irq
        bpl     :+
        clc                     ; carry clear if interrupt handled

:       COPY_BYTES 9, int_stash_zp, $82 ; restore ZP

        lda     LOWSCR          ;  restore soft switches
        sta     CLR80STORE
        lda     int_stash_rdpage2
    IF NS
        lda     HISCR
    END_IF

        lda     int_stash_rd80store
    IF NS
        sta     SET80STORE
    END_IF

        rts
.endproc ; InterruptHandler

;;; ============================================================
;;; GetIntHandler

.proc GetIntHandlerImpl
        ldax    #InterruptHandler::body
        jmp     store_xa_at_params
.endproc ; GetIntHandlerImpl

;;; ============================================================
;;; FlushEvents

;;; This is called during init by the DAs, just before
;;; entering the event loop.

eventbuf_tail:  .byte   0
eventbuf_head:  .byte   0

kEventBufSize   = 33              ; max # of events in queue

eventbuf:
        .scope  eventbuf
        kind      := *
        key       := *+1
        modifiers := *+2
        window_id := *+1
.endscope ; eventbuf

        .res    kEventBufSize*MGTK::short_event_size

.proc FlushEventsImpl
        php
        sei
        lda     #0
        sta     eventbuf_tail
        sta     eventbuf_head
        ;; TODO: Consider clearing `KBDSTRB` to avoid a race where the
        ;; keypress hasn't been seen yet when `FlushEvents` is called.
        plp
        rts
.endproc ; FlushEventsImpl

        ;; called during PostEvent and a few other places
.proc PutEvent
        lda     eventbuf_head   ; if head is not at end, advance

    IF A = #(kEventBufSize-1)*MGTK::short_event_size
        lda     #-MGTK::short_event_size & 255 ; otherwise reset and then add
    END_IF

        clc
        adc     #MGTK::short_event_size
        cmp     eventbuf_tail           ; did head catch up with tail?
        beq     rts_with_carry_set
        sta     eventbuf_head           ; nope, maybe next time
        clc
.endproc ; PutEvent

rts_with_carry_set:
        rts

        ;; called during GetEvent
.proc NextEvent
        lda     eventbuf_tail           ; equal?
        cmp     eventbuf_head
        beq     rts_with_carry_set
    IF A = #$80
        lda     #-MGTK::short_event_size & 255
    END_IF

        clc
        adc     #MGTK::short_event_size
        RETURN  C=0
.endproc ; NextEvent


;;; ============================================================
;;; SetKeyEvent

;;; 1 byte of params, copied to $82

check_kbd_flag:  .byte   $80

.proc SetKeyEventImpl
        PARAM_BLOCK params, $82
handle_keys     .byte
        END_PARAM_BLOCK

        asl     check_kbd_flag
        ror     params::handle_keys
        ror     check_kbd_flag
        rts
.endproc ; SetKeyEventImpl

;;; ============================================================

;;; Menu drawing metrics

;;; Minimum sizing for an item with a shortcut:
;;; |       _   __                               __     |
;;; |   _  //  /  \  _ __  ___  _ _        _/_  /  \    |
;;; |   \\//  | () || '_ \/ -_)| ' \      (   (| () |   |
;;; |    \/    \__/ | .__/\___||_||_|      \__/ \__/    |
;;; |<---A--->      |_|                                 |
;;; |   mark  text...................     shortcut...   |
;;; |pad    p2                       space           pad|

;;; Minimum sizing for an item without a shortcut:
;;; |          ___       _     _          |
;;; |         | _ ) ___ | | __| |         |
;;; |         | _ \/ _ \| |/ _  |         |
;;; |         |___/\___/|_|\____|         |
;;; |<---A--->                   <---A--->|
;;; |         text...............         |

kMenuMetricPad               = 4 ; left edge<->mark, shortcut<->right edge
kMenuMetricP2                = 2 ; mark<->text
kMenuMetricSpace             = 14 ; text<->shortcut (minimum)

kSWFont = 7
kDWFont = 14
kMenuMetricOffsetCheckmark   = kMenuMetricPad
kMenuMetricOffsetTextSW      = kMenuMetricPad + kSWFont + kMenuMetricP2
kMenuMetricOffsetTextDW      = kMenuMetricPad + kDWFont + kMenuMetricP2
kMenuMetricOffsetShortcutSW  = (kSWFont * 2) + kMenuMetricPad
kMenuMetricOffsetShortcutDW  = (kDWFont * 2) + kMenuMetricPad
kMenuMetricShortcutWidthSW   = kMenuMetricOffsetShortcutSW + kMenuMetricSpace
kMenuMetricShortcutWidthDW   = kMenuMetricOffsetShortcutDW + kMenuMetricSpace

;;; Updated in `InitMenuImpl`; assumes single-width font
offset_checkmark:   .byte   kMenuMetricOffsetCheckmark   ; delta from left to mark
offset_text:        .byte   kMenuMetricOffsetTextSW      ; delta from left to text
offset_shortcut:    .byte   kMenuMetricOffsetShortcutSW  ; delta from right to shortcut
shortcut_width:     .byte   kMenuMetricShortcutWidthSW   ; extra width needed w/ shortcut
sysfont_height:     .byte   0

;;; With no mark and no shortcut, the padding between the menu item
;;; text and the left/right menu edges is kept symmetrical. Since
;;; marks can be added dynamically the left padding is sized to
;;; accommodate this, and the right padding is therefore the same.
no_shortcut_width := offset_text



active_menu:
        .addr   0

        ;; Modified by `StartDeskTopImpl`
        DEFINE_RECT menu_bar_rect, AS_WORD{-1}, AS_WORD{-1}, kScreenWidth, $C

        ;; Modified by `StartDeskTopImpl` and `HiliteMenu`
        DEFINE_RECT hilite_menu_rect, 0, 0, 0, 0

savebehind_buffer:
        .word   0

        DEFINE_RECT menu_hittest_rect, 0, 0, 0, 0

        DEFINE_RECT menu_fill_rect, 0, 0, 0, 0

menu_item_y_table:
        .res    MGTK::max_menu_items+1 ; last entry represents height of menu

menu_glyphs:
open_apple_glyph:
        .byte   $1F
solid_apple_glyph:
        .byte   $1E
        .assert (solid_apple_glyph - open_apple_glyph) = 1, error, "solid_apple_glyph must follow open_apple_glyph immediately"
checkmark_glyph:
        .byte   $1D
controlkey_glyph:
        .byte   $01

shortcut_text:
        .byte   2              ; length
        .byte   $1E
        .byte   $FF

mark_text:
        .byte   1              ; length
        .byte   $1D

        menu_index        := $A7
        menu_count        := $A8
        menu_item_index   := $A9
        menu_item_count   := $AA
        menu_ptr          := $AB
        menu_item_ptr     := $AD


        PARAM_BLOCK curmenu, $AF
        ;; Public members
menu_id     .byte
disabled    .byte
title       .addr
menu_items  .addr

        ;; Reserved area in menu
x_penloc   .word
x_min      .word
x_max      .word
        END_PARAM_BLOCK


        PARAM_BLOCK curmenuinfo, $BB
        ;; Reserved area before first menu item
x_min      .word
x_max      .word
        END_PARAM_BLOCK


        PARAM_BLOCK curmenuitem, $BF
        ;; Public members
options    .byte
mark_char  .byte
shortcut1  .byte
shortcut2  .byte
name       .addr
        END_PARAM_BLOCK


.proc GetMenuCount
        copy16  active_menu, $82
        ldy     #0
        lda     ($82),y
        sta     menu_count
        rts
.endproc ; GetMenuCount


;;; Input: X = menu index
.proc GetMenu
        stx     menu_index
        lda     #2
        clc
    DO
        dex
        BREAK_IF NEG
        adc     #12
    WHILE NOT ZERO

        adc     active_menu
        sta     menu_ptr
        lda     active_menu+1
        adc     #0
        sta     menu_ptr+1

        ldy     #.sizeof(MGTK::MenuBarItem)-1
    DO
        copy8   (menu_ptr),y, curmenu,y
    WHILE dey : POS

        ldy     #.sizeof(MGTK::MenuItem)-1
    DO
        copy8   (curmenu::menu_items),y, curmenuinfo-1,y
    WHILE dey : NOT ZERO

        copy8   (curmenu::menu_items),y, menu_item_count
        rts
.endproc ; GetMenu


.proc PutMenu
        ldy     #.sizeof(MGTK::MenuBarItem)-1
    DO
        copy8   curmenu,y, (menu_ptr),y
    WHILE dey : POS

        ldy     #.sizeof(MGTK::MenuItem)-1
    DO
        copy8   curmenuinfo-1,y, (curmenu::menu_items),y
    WHILE dey : NOT ZERO

        rts
.endproc ; PutMenu


.proc GetMenuItem
        stx     menu_item_index
        lda     #.sizeof(MGTK::MenuItem)
        clc
    DO
        dex
        BREAK_IF NEG
        adc     #.sizeof(MGTK::MenuItem)
    WHILE NOT ZERO

        adc     curmenu::menu_items
        sta     menu_item_ptr
        lda     curmenu::menu_items+1
        adc     #0
        sta     menu_item_ptr+1

        ldy     #.sizeof(MGTK::MenuItem)-1
    DO
        copy8   (menu_item_ptr),y, curmenuitem,y
    WHILE dey : POS

        rts
.endproc ; GetMenuItem

.proc PutMenuItem
        ldy     #.sizeof(MGTK::MenuItem)-1
    DO
        copy8   curmenuitem,y, (menu_item_ptr),y
    WHILE dey : POS

        rts
.endproc ; PutMenuItem

        ;; Set penloc to X=AX, Y=Y
.proc SetPenloc
        sty     current_penloc_y
        ldy     #0
        sty     current_penloc_y+1
set_x:  stax    current_penloc_x
        rts
.endproc ; SetPenloc

.proc SetFillModeXOR
        FALL_THROUGH_TO SetFillMode, A=#MGTK::penXOR
.endproc ; SetFillModeXOR

        ;; Set fill mode to A
.proc SetFillMode
        sta     current_penmode
        jmp     SetPenModeImpl
.endproc ; SetFillMode

.proc DoMeasureText
        jsr     PrepareTextParams
        jmp     MeasureText
.endproc ; DoMeasureText

.proc DrawText
        jsr     PrepareTextParams
        jmp     DrawTextImpl
.endproc ; DrawText

        ;; Prepare $A1,$A2 as params for TextWidth/DrawText call
        ;; ($A3 is length)
.proc PrepareTextParams
        temp_ptr := $82

        stax    temp_ptr
        tay
        iny
        bne     :+
        inx
:       styx    MeasureText::data
        ldy     #0
        lda     (temp_ptr),y
        sta     MeasureText::length
        rts
.endproc ; PrepareTextParams

.proc GetAndReturnEvent
        PARAM_BLOCK event, $82
kind       .byte
.union
mouse_pos  .tag MGTK::Point
.struct
key        .byte
modifiers  .byte
.endstruct
.endunion
        END_PARAM_BLOCK

        MGTK_CALL MGTK::GetEvent, event
        RETURN  A=event
.endproc ; GetAndReturnEvent


;;; ============================================================
;;; SetMenu

need_savebehind:
        .word   0

.proc SetMenuImpl
        temp      := $82
        max_width := $C5

        copy16  params_addr, active_menu

draw_menu:
        lda     #0
        sta     savebehind_usage
        sta     savebehind_usage+1

        jsr     GetMenuCount    ; into menu_count
        jsr     SaveParamsAndStack ; restored by call below
        jsr     SetStandardPort

        CALL    FillAndFrameRect, AX=#menu_bar_rect

        ldax    #12
        ldy     sysfont_height
        iny
        jsr     SetPenloc

        ldx     #0
    DO
        jsr     GetMenu
        ldax    current_penloc_x
        stax    curmenu::x_penloc
        subax8  #8
        stax    curmenu::x_min
        stax    curmenuinfo::x_min

        ;; Compute width of menu
        ldx     #0
        stx     max_width
        stx     max_width+1

      DO
        jsr     GetMenuItem
        bit     curmenuitem::options
        .assert MGTK::MenuOpt::item_is_filler = V_FLAG_MASK, error, "bad constant"
        bvs     filler          ; bit 6 - is filler

        ldax    curmenuitem::name
        jsr     DoMeasureText
        stax    temp

        lda     curmenuitem::options
        and     #3              ; OA+SA
        ora     curmenuitem::shortcut1
        .assert MGTK::no_shortcut & N_FLAG_MASK = N_FLAG_MASK, error, "bad constant"
       IF NS
        lda     no_shortcut_width
        bne     got_shortcut_adjust
       END_IF
        lda     shortcut_width
got_shortcut_adjust:

        clc
        adc     temp
        sta     temp
        bcc     :+
        inc     temp+1
:
        sec
        sbc     max_width
        lda     temp+1
        sbc     max_width+1
       IF POS
        copy16  temp, max_width ; calculate max width
       END_IF

filler: ldx     menu_item_index
      WHILE inx : X <> menu_item_count

        add16_8 max_width, offset_text

        lda     menu_item_count
        tax
        ldy     sysfont_height
        iny
        iny
        iny
        jsr     MultXY          ; num items * (sysfont_height+3)
        pha

        copy16  max_width, FixedDiv::dividend
        copy16  #7, FixedDiv::divisor
        jsr     FixedDiv                ; max width / 7

        ldy     FixedDiv::quotient+2
        iny
        iny
        pla
        tax
        jsr     MultXY          ; total height * ((max width / 7)+2)

        sta     need_savebehind
        sty     need_savebehind+1
        sec
        sbc     savebehind_usage
        tya
        sbc     savebehind_usage+1
    IF POS
        copy16  need_savebehind, savebehind_usage ; calculate max savebehind data needed
    END_IF

        add16   curmenuinfo::x_min, max_width, curmenuinfo::x_max

        jsr     PutMenu

        ldax    curmenu::title
        jsr     DrawText
        jsr     GetMenuAndMenuItem

        ldax    current_penloc_x
        addax8  #8
        stax    curmenu::x_max

        jsr     PutMenu

        ldax    #12
        jsr     AdjustXPos

        ldx     menu_index
    WHILE inx : X <> menu_count

        jsr     RestoreParamsAndStack
        sec
        lda     savebehind_size
        sbc     savebehind_usage
        lda     savebehind_size+1
        sbc     savebehind_usage+1
    IF NEG
        EXIT_CALL MGTK::Error::insufficient_savebehind_area
    END_IF

        rts
.endproc ; SetMenuImpl
        DrawMenuBarImpl := SetMenuImpl::draw_menu

.proc GetMenuAndMenuItem
        ldx     menu_index
        jsr     GetMenu

        ldx     menu_item_index
        jmp     GetMenuItem
.endproc ; GetMenuAndMenuItem


        ;; Fills rect (params at X,A) then inverts border
.proc FillAndFrameRect
        stax    fill_params
        stax    draw_params
        lda     #MGTK::pencopy
        jsr     SetFillMode

        MGTK_CALL MGTK::PaintRect, 0, fill_params
        lda     #MGTK::notpencopy
        jsr     SetFillMode
        MGTK_CALL MGTK::FrameRect, 0, draw_params
        rts
.endproc ; FillAndFrameRect


.proc FindMenuByIdOrFail
        jsr     FindMenuById
    IF ZERO
        EXIT_CALL MGTK::Error::menu_not_found
    END_IF
        rts
.endproc ; FindMenuByIdOrFail


        find_mode             := $C6

        kFindModeByID         := $00        ; find menu/menu item by id
        find_menu_id          := $C7
        find_menu_item_id     := $C8

        kFindModeByCoord      := $80        ; find menu by x-coord/menu item by y-coord
                                            ; coordinate is in `cursor_pos`

        kFindModeByShortcut   := $C0        ; find menu and menu item by shortcut key
        find_shortcut         := $C9
        find_options          := $CA


.proc FindMenuById
        FALL_THROUGH_TO FindMenu, A=#kFindModeByID
.endproc ; FindMenuById

.proc FindMenu
        sta     find_mode

        jsr     GetMenuCount
        ldx     #0
    DO
        jsr     GetMenu         ; X is menu index
        bit     find_mode
        bvs     by_shortcut
        bmi     by_coord

        lda     curmenu::menu_id          ; search by menu id
        cmp     find_menu_id
        bne     next

found:  RETURN  A=curmenu::menu_id ; reload to clear Z flag

by_coord:
        ldax    cursor_pos::xcoord ; search by x coordinate bounds
        cpx     curmenu::x_min+1
        bcc     next
        bne     :+
        cmp     curmenu::x_min
        bcc     next
:       cpx     curmenu::x_max+1
        bcc     found
        bne     next
        cmp     curmenu::x_max
        bcs     next
        bcc     found

by_shortcut:
        jsr     FindMenuItem
        bne     found

next:   ldx     menu_index
    WHILE inx : X <> menu_count
        RETURN  A=#0
.endproc ; FindMenu


.proc FindMenuItem
        ldx     #0
    DO
        jsr     GetMenuItem
        ldx     menu_item_index
        inx
        bit     find_mode
        bvs     by_shortcut
        bmi     by_coord

        CONTINUE_IF X <> find_menu_item_id
        rts

by_coord:
        lda     menu_item_y_table,x
        CONTINUE_IF A < cursor_pos::ycoord
        rts

by_shortcut:
        lda     find_shortcut
        and     #CHAR_MASK
      IF A IN curmenuitem::shortcut1, curmenuitem::shortcut2

        cmp     #$20             ; is control char
        bcc     found

        lda     curmenuitem::options
        and     #MGTK::MenuOpt::disable_flag | MGTK::MenuOpt::item_is_filler
       IF ZERO
        lda     curmenuitem::options
        and     find_options
        bne     found
       END_IF
      END_IF

    WHILE X <>menu_item_count

        ldx     #0
found:  rts
.endproc ; FindMenuItem


;;; ============================================================
;;; HiliteMenu

;;; 2 bytes of params, copied to $C7

.proc HiliteMenuImpl
        menu_param := $C7

        lda     menu_param
    IF ZERO
        lda     cur_open_menu_id
        sta     menu_param
    END_IF

        jsr     FindMenuByIdOrFail

do_hilite:
        jsr     SaveParamsAndStack ; restored by call below
        jsr     SetStandardPort
        jsr     HiliteMenu
        jmp     RestoreParamsAndStack
.endproc ; HiliteMenuImpl

        ;; Highlight/Unhighlight top level menu item
.proc HiliteMenu
        ldx     #1
loop:   lda     curmenu::x_min,x
        sta     hilite_menu_rect+MGTK::Rect::x1,x
        lda     curmenu::x_max,x
        sta     hilite_menu_rect+MGTK::Rect::x2,x

        lda     curmenuinfo::x_min,x
        sta     menu_hittest_rect+MGTK::Rect::x1,x
        sta     menu_fill_rect+MGTK::Rect::x1,x

        lda     curmenuinfo::x_max,x
        sta     menu_hittest_rect+MGTK::Rect::x2,x
        sta     menu_fill_rect+MGTK::Rect::x2,x

        dex
        bpl     loop

        jsr     SetFillModeXOR
        MGTK_CALL MGTK::PaintRect, hilite_menu_rect
        rts
.endproc ; HiliteMenu

;;; ============================================================
;;; MenuKey

;;; 4 bytes of params, copied to $C7

.proc MenuKeyImpl
        PARAM_BLOCK params, $C7
menu_id    .byte
menu_item  .byte
which_key  .byte
key_mods   .byte
        END_PARAM_BLOCK
        .assert params::menu_id = find_menu_id, error, "zp usage"
        .assert params::menu_item = find_menu_item_id, error, "zp usage"
        .assert params::which_key = find_shortcut, error, "zp usage"
        .assert params::key_mods = find_options, error, "zp usage"

        lda     params::which_key
    IF A = #CHAR_ESCAPE
        lda     params::key_mods
      IF ZERO
        jsr     KeyboardMouse
        jmp     MenuSelectImpl
      END_IF
    END_IF

        CALL    FindMenu, A=#kFindModeByShortcut
        beq     not_found

        lda     curmenu::disabled
        bmi     not_found

        lda     curmenuitem::options
        and     #MGTK::MenuOpt::disable_flag | MGTK::MenuOpt::item_is_filler
        bne     not_found

        copy8   curmenu::menu_id, cur_open_menu_id
        bne     found

not_found:
        lda     #0
        tax
found:
        ldy     #0
        sta     (params_addr),y
        iny
        txa
        sta     (params_addr),y
        bne     HiliteMenuImpl::do_hilite
        rts
.endproc ; MenuKeyImpl


.proc FindMenuItemOrFail
        jsr     FindMenuByIdOrFail
        jsr     FindMenuItem
        RTS_IF X <> #0
        EXIT_CALL MGTK::Error::menu_item_not_found
.endproc ; FindMenuItemOrFail


;;; ============================================================
;;; DisableItem

;;; 3 bytes of params, copied to $C7

.proc DisableItemImpl
        PARAM_BLOCK params, $C7
menu_id    .byte
menu_item  .byte
disable    .byte
        END_PARAM_BLOCK


        jsr     FindMenuItemOrFail

        asl     curmenuitem::options
        ror     params::disable
        ror     curmenuitem::options

        jmp     PutMenuItem
.endproc ; DisableItemImpl

;;; ============================================================
;;; CheckItem

;;; 3 bytes of params, copied to $C7

.proc CheckItemImpl
        PARAM_BLOCK params, $C7
menu_id    .byte
menu_item  .byte
check      .byte
        END_PARAM_BLOCK

        jsr     FindMenuItemOrFail

        lda     params::check
    IF NOT ZERO
        lda     #MGTK::MenuOpt::item_is_checked
        ora     curmenuitem::options
        bne     set_options            ; always
    END_IF

        lda     #AS_BYTE{~MGTK::MenuOpt::item_is_checked}
        and     curmenuitem::options

set_options:
        sta     curmenuitem::options
        jmp     PutMenuItem
.endproc ; CheckItemImpl

;;; ============================================================
;;; DisableMenu

;;; 2 bytes of params, copied to $C7

.proc DisableMenuImpl
        PARAM_BLOCK params, $C7
menu_id    .byte
disable    .byte
        END_PARAM_BLOCK

        jsr     FindMenuByIdOrFail

        asl     curmenu::disabled
        ror     params::disable
        ror     curmenu::disabled

        ldx     menu_index
        jmp     PutMenu
.endproc ; DisableMenuImpl

;;; ============================================================
;;; MenuSelect

cur_open_menu_id:
        .byte   0

cur_hilited_menu_item:
        .byte   0

was_in_menu_flag:
        .byte   0

.proc MenuSelectImpl
        PARAM_BLOCK params, $C7
menu_id    .byte
menu_item  .byte
        END_PARAM_BLOCK

        jsr     GetMenuCount
        jsr     SaveParamsAndStack ; restored by calls below
        jsr     SetStandardPort

        lda     #0
        sta     cur_open_menu_id
        sta     cur_hilited_menu_item
        sta     was_in_menu_flag
        sta     movement_cancel

        ;; Initiated with mouse or keyboard?
        bit     kbd_mouse_state
        jpl     in_menu_bar     ; use mouse coords for menu

        copy8   #kKeyboardMouseStateInactive, kbd_mouse_state
        COPY_BYTES kLastCursorPosLen, cursor_pos::xcoord, last_cursor_pos
        ldx     #0
        jsr     GetMenu         ; X = index
        lda     curmenu::menu_id
        jmp     imb_change

        ;; --------------------------------------------------

event_loop:
        COPY_BYTES kLastCursorPosLen, cursor_pos::xcoord, last_cursor_pos

        ;; After `ShowMenu` (which can be slow), check for updated cursor
        ;; position.
event_loop_recheck:
        jsr     GetAndReturnEvent

        ;; --------------------

        cmp     #MGTK::EventKind::button_down
        jeq     handle_click

        ;; --------------------

    IF A = #MGTK::EventKind::button_up
        bit     was_in_menu_flag
        jmi     handle_click
        lda     cur_open_menu_id
        bne     event_loop_recheck
        jeq     handle_click    ; always
    END_IF

        ;; --------------------

    IF A = #MGTK::EventKind::key_down
        ;; Set up `sel_menu_*`
        lda     menu_index    ; TODO: Verify this is valid
        sta     sel_menu_index
        sta     last_menu_index
        lda     cur_hilited_menu_item
        sta     sel_menu_item_index

        ;; Process the key
        lda     GetAndReturnEvent::event::modifiers
        sta     menu_key_modifiers
        lda     GetAndReturnEvent::event::key
        jsr     HandleMenuKey

        ;; Done?
      IF bit movement_cancel : NS
        ;; Menu selection or cancel
        jsr     close_menu
        jsr     RestoreParamsAndStack

        lda     sel_menu_item_index
       IF ZERO
        ;; Cancel - just exit with 0,0
        tax
        jmp     store_xa_at_params
       END_IF

        ldx     sel_menu_index
        jsr     GetMenu
        lda     curmenu::menu_id
        pha                     ; A = menu id
        ldx     cur_hilited_menu_item ; left non-zero if selected
       IF ZERO
        sta     HiliteMenuImpl::menu_param
        jsr     HiliteMenuImpl
       END_IF
        pla                     ; A = menu id
        ldx     sel_menu_item_index
        jmp     store_xa_at_params
      END_IF

        ;; Did `sel_menu_index` change?
        ldx     sel_menu_index
      IF X <> last_menu_index
        copy8   #0, cur_hilited_menu_item
        jsr     GetMenu         ; X = index
        lda     curmenu::menu_id
        jmp     imb_change
      END_IF

        ;; Did `sel_menu_item_index` change?
        ldx     sel_menu_item_index
      IF X <> cur_hilited_menu_item
        jmp     imi_change
      END_IF

        jmp     event_loop
    END_IF

        ;; --------------------

    IF A NOT_IN #MGTK::EventKind::drag, #MGTK::EventKind::no_event
        jmp     event_loop
    END_IF

        ;; Was there a move?
        ldx     #kLastCursorPosLen-1
    DO
        lda     cursor_pos,x
        cmp     last_cursor_pos,x
        bne     :+
    WHILE dex : POS
        jmp     event_loop      ; no move, ignore
:
        ;; Moved - mouse pos dominates
        MGTK_CALL MGTK::MoveTo, mouse_state
        MGTK_CALL MGTK::InRect, menu_bar_rect
        bne     in_menu_bar
        lda     cur_open_menu_id
        jeq     event_loop

        MGTK_CALL MGTK::InRect, menu_hittest_rect     ; test in menu
        bne     in_menu_item
        jsr     UnhiliteCurMenuItem
        jmp     event_loop

        ;; --------------------------------------------------
        ;; Tear down menu

handle_click:
        jsr     close_menu
        FALL_THROUGH_TO restore

        ;; --------------------------------------------------
        ;; Exit menu loop
restore:
        jsr     RestoreParamsAndStack

        lda     #0
        ldx     cur_hilited_menu_item
    IF NOT ZERO
        lda     cur_open_menu_id
    END_IF
        jmp     store_xa_at_params

        ;; --------------------------------------------------
        ;; Over an item in the menu bar
in_menu_bar:
        jsr     UnhiliteCurMenuItem

        CALL    FindMenu, A=#kFindModeByCoord

        cmp     cur_open_menu_id
        jeq     event_loop
imb_change:
        pha
        jsr     HideMenu
        MGTK_CALL MGTK::CheckEvents
        pla
        sta     cur_open_menu_id

        jsr     ShowMenu
        jmp     event_loop_recheck

        ;; --------------------------------------------------
        ;; Over an item the current menu
in_menu_item:
        lda     #kFindModeByCoord
        sta     was_in_menu_flag
        sta     find_mode
        jsr     FindMenuItem
        cpx     cur_hilited_menu_item
        jeq     event_loop

imi_change:
        lda     curmenu::disabled
        ora     curmenuitem::options
        and     #MGTK::MenuOpt::disable_flag | MGTK::MenuOpt::item_is_filler
    IF NOT ZERO
        ldx     #0
    END_IF
        txa
        pha
        jsr     HiliteMenuItem
        pla
        sta     cur_hilited_menu_item
        jsr     HiliteMenuItem

        jmp     event_loop

        ;; --------------------------------------------------

close_menu:
        lda     cur_hilited_menu_item
        jeq     HideMenu        ; unhilite menu bar item

        ldx     menu_index
        jsr     GetMenu
        jsr     SetStandardPort
        jmp     RestoreMenuSavebehind

        ;; --------------------------------------------------

        ;; Keyboard navigation of menu
.proc HandleMenuKey
        pha
        ldx     sel_menu_index
        jsr     GetMenu
        pla

    IF A = #CHAR_ESCAPE
        ;; Escape - exit menu loop with no selection
        lda     #0
        sta     sel_menu_index
        sta     sel_menu_item_index
        sta     cur_hilited_menu_item ; ignore it
        lda     #$80
        sta     movement_cancel
        rts
    END_IF

    IF A = #CHAR_RETURN
        ;; Return - exit menu loop with selection
        lda     #$80
        sta     movement_cancel
        rts
    END_IF

    IF A = #CHAR_UP
      DO
        bit     curmenu::disabled
        bmi     zero

        dec     sel_menu_item_index
       IF NEG
        ldx     menu_item_count
        stx     sel_menu_item_index
       END_IF

        ldx     sel_menu_item_index
        BREAK_IF ZERO
        dex
        jsr     GetMenuItem

        lda     curmenuitem::options
        and     #MGTK::MenuOpt::disable_flag | MGTK::MenuOpt::item_is_filler
      WHILE NOT ZERO

        jmp     finish
    END_IF

    IF A = #CHAR_DOWN
      DO
        bit     curmenu::disabled
        bmi     zero

        inc     sel_menu_item_index

        lda     sel_menu_item_index
        cmp     menu_item_count
        bcc     :+              ; TODO: `BLE` ?
        beq     :+

zero:   lda     #0
        sta     sel_menu_item_index

:       ldx     sel_menu_item_index
        BREAK_IF ZERO
        dex
        jsr     GetMenuItem
        lda     curmenuitem::options
        and     #MGTK::MenuOpt::disable_flag | MGTK::MenuOpt::item_is_filler
      WHILE NOT ZERO

        jmp     finish
    END_IF

    IF A = #CHAR_RIGHT
        copy8   #0, sel_menu_item_index

        inc     sel_menu_index
        ldx     sel_menu_index
      IF X >= menu_count
        sta     sel_menu_index
      END_IF

        jmp     finish
    END_IF

    IF A = #CHAR_LEFT
        copy8   #0, sel_menu_item_index

        dec     sel_menu_index
      IF NEG
        ldx     menu_count
        dex
        stx     sel_menu_index
      END_IF

        jmp     finish
    END_IF

        jsr     KbdMenuByShortcut
    IF CS
        copy8   #$80, movement_cancel
        copy8   #0, cur_hilited_menu_item ; ignore it
    END_IF

        ldx     sel_menu_index
        jsr     GetMenu

finish: rts
.endproc ; HandleMenuKey

.proc KbdMenuByShortcut
        sta     find_shortcut
        lda     menu_key_modifiers
        and     #3
        sta     find_options

        lda     cur_open_menu_id
        pha
        lda     cur_hilited_menu_item
        pha

        CALL    FindMenu, A=#kFindModeByShortcut
        beq     fail

        stx     sel_menu_item_index
        lda     curmenu::disabled
        bmi     fail

        lda     curmenuitem::options
        and     #MGTK::MenuOpt::disable_flag | MGTK::MenuOpt::item_is_filler
        bne     fail

        lda     z:menu_index
        sta     sel_menu_index
        sec
        .byte   OPC_BCC         ; mask next byte (clc)

fail:   clc
        pla
        sta     cur_hilited_menu_item
        pla
        sta     cur_open_menu_id
        sta     find_menu_id
        rts
.endproc ; KbdMenuByShortcut

;;; Used to track selection changes via keyboard. These are only valid
;;; for the duration of a `MenuSelectImpl` call, while processing
;;; an `EventKind::key_down` event.
sel_menu_index:
        .byte   0
sel_menu_item_index:
        .byte   0
last_menu_index:
        .byte   0

kLastCursorPosLen = 3           ; don't bother with Y high byte
last_cursor_pos:
        .res    kLastCursorPosLen
.endproc ; MenuSelectImpl

;;; ============================================================

        savebehind_left_bytes := $82
        savebehind_bottom := $83

        savebehind_buf_addr := $8E
        savebehind_vid_addr := $84
        savebehind_mapwidth := $90


;;; Output: X = top
.proc SetUpMenuSavebehind
        lda     curmenuinfo::x_min+1
        ldx     curmenuinfo::x_min
        jsr     DivMod7
        sta     savebehind_left_bytes

        lda     curmenuinfo::x_max+1
        ldx     curmenuinfo::x_max
        jsr     DivMod7
        sec
        sbc     savebehind_left_bytes
        sta     savebehind_mapwidth

        copy16  savebehind_buffer, savebehind_buf_addr

        ldy     menu_item_count
        ldx     menu_item_y_table,y ; height of menu
        inx
        stx     savebehind_bottom
        stx     menu_fill_rect+MGTK::Rect::y2
        stx     menu_hittest_rect+MGTK::Rect::y2

        ldx     sysfont_height
        inx
        inx
        inx
        stx     menu_fill_rect+MGTK::Rect::y1
        stx     menu_hittest_rect+MGTK::Rect::y1
        rts
.endproc ; SetUpMenuSavebehind

;;; Output: X = top
.proc SetUpRectSavebehind
        rect := $92

        lda     rect+MGTK::Rect::x1+1
        ldx     rect+MGTK::Rect::x1
        jsr     DivMod7
        sta     savebehind_left_bytes

        lda     rect+MGTK::Rect::x2+1
        ldx     rect+MGTK::Rect::x2
        jsr     DivMod7
        sec
        sbc     savebehind_left_bytes
        sta     savebehind_mapwidth

        copy16  savebehind_buffer, savebehind_buf_addr

        lda     rect+MGTK::Rect::y2
        sta     savebehind_bottom

        RETURN  X=rect+MGTK::Rect::y1
.endproc ; SetUpRectSavebehind

;;; Input: X = row
.proc SavebehindGetVidaddr
        lda     hires_table_lo,x
        clc
        adc     savebehind_left_bytes
        sta     savebehind_vid_addr
        lda     hires_table_hi,x
        ora     #$20
        sta     savebehind_vid_addr+1
        rts
.endproc ; SavebehindGetVidaddr

;;; ============================================================

.proc SaveScreenRectImpl
        jsr     SetUpRectSavebehind
        FALL_THROUGH_TO DoSavebehind
.endproc ; SaveScreenRectImpl

;;; Input: X = top
.proc DoSavebehind
        FALL_THROUGH_TO DoSaveRestore, A=#savebehind_vid_addr, Y=#savebehind_buf_addr
.endproc ; DoSavebehind

;;; Input: A = src ptr address, Y = dst ptr address, X = top
.proc DoSaveRestore
        sta     src_ptr_address
        sty     dst_ptr_address

        jsr     SavebehindShieldCursor ; returns X unchanged
loop:   jsr     SavebehindGetVidaddr

        sta     HISCR
        jsr     row
        sta     LOWSCR
        jsr     row

        inx
        cpx     savebehind_bottom
        bcc     loop            ; TODO: `BLE` ?
        beq     loop

        TAIL_CALL SavebehindUnshieldCursor

row:    ldy     savebehind_mapwidth
    DO
        src_ptr_address := *+1
        lda     (SELF_MODIFIED_BYTE),y
        dst_ptr_address := *+1
        sta     (SELF_MODIFIED_BYTE),y
    WHILE dey : POS

        lda     savebehind_buf_addr
        sec                     ; note: extra +1
        adc     savebehind_mapwidth
        sta     savebehind_buf_addr
        bcc     :+
        inc     savebehind_buf_addr+1
:       rts
.endproc ; DoSaveRestore

.proc RestoreMenuSavebehind
        jsr     SetUpMenuSavebehind
        jmp     RestoreSavebehind
.endproc ; RestoreMenuSavebehind

.proc RestoreScreenRectImpl
        jsr     SetUpRectSavebehind
        FALL_THROUGH_TO RestoreSavebehind
.endproc ; RestoreScreenRectImpl

;;; Input: X = top
.proc RestoreSavebehind
        TAIL_CALL DoSaveRestore, A=#savebehind_buf_addr, Y=#savebehind_vid_addr
.endproc ; RestoreSavebehind

;;; Input: X = top
;;; Output: X unchanged
.proc SavebehindShieldCursor
        ;; Same logic as `ShieldCursorImpl`
        dec     cursor_shield_count
        bit     cursor_count
        RTS_IF NS

        txa                     ; A = top
        pha                     ; need to return X = top

        ;; Values used to restore cursor (note: not clamped!)
        cursor_col := cursor_restore_data+0
        cursor_y1  := cursor_restore_data+1
        cursor_y2  := cursor_restore_data+2

        ;; --------------------------------------------------
        ;; Y tests

        ;; top row of rect > bottom byte of cursor?
        cmp     cursor_y2
        beq     :+
        bcs     outside

        ;; bottom row of rect < top row of cursor?
        lda     cursor_y1
    IF A >= #192
        ;; Underflow via hotspot, so clamp
        lda     #0
    END_IF
        cmp     savebehind_bottom
        bcs     outside
:

        ;; --------------------------------------------------
        ;; X tests

        cursor_b1 := $80
        cursor_b2 := $81

        ;; Determine cursor columns
        lda     cursor_col
        sta     cursor_b1
        pha
        clc
        adc     #2              ; cursor save/restore is 3 bytes wide
        sta     cursor_b2
        pla
    IF NEG
        inc     cursor_b1       ; min of 0
    END_IF

        ;; left byte of rect > right byte of cursor?
        lda     savebehind_left_bytes
        cmp     cursor_b2
        beq     inside
        bcs     outside

        ;; right byte of rect < left byte of cursor?
        clc
        adc     savebehind_mapwidth
        cmp     cursor_b1
        bcc     outside

inside:
        SET_BIT7_FLAG cursor_shielded_flag

        ;; "Save Behind" logic and `RestoreCursorBackground` both use
        ;; $82...$89 so preserve them.
        PUSH_BYTES 8, $82
        jsr     HideCursorImpl
        POP_BYTES 8, $82

outside:
        pla
        tax                     ; return X = top

        rts
.endproc ; SavebehindShieldCursor

;;; `UnshieldCursorImpl` does everything we need
SavebehindUnshieldCursor := UnshieldCursorImpl

.proc HideOrShowMenuImpl
dmrts:  rts

hide_menu:
        clc
        .byte   OPC_BCS         ; mask next byte
show_menu:
        sec

        lda     cur_open_menu_id
        beq     dmrts
        php

        sta     find_menu_id
        jsr     FindMenuById
        jsr     HiliteMenu

        plp
        jcc     RestoreMenuSavebehind

        jsr     SetUpMenuSavebehind
        jsr     DoSavebehind

        jsr     SetStandardPort

        CALL    FillAndFrameRect, AX=#menu_hittest_rect
        inc16   menu_fill_rect+MGTK::Rect::x1
        dec16   menu_fill_rect+MGTK::Rect::x2

        jsr     GetMenuAndMenuItem

        ;; --------------------------------------------------
        ;; Loop over all items

        ldx     #0
loop:   jsr     GetMenuItem

        ;; Make `menu_fill_rect` bound the item. This is used for
        ;; * Shielding the cursor
        ;; * Dimming the item (if needed)
        ;; * Drawing item as a filler (if needed)
        ldx     menu_item_index
        ldy     menu_item_y_table,x
        iny
        sty     menu_fill_rect+MGTK::Rect::y1
        lda     menu_item_y_table+1,x
        sta     menu_fill_rect+MGTK::Rect::y2

        MGTK_CALL MGTK::CheckEvents

        ;; ----------------------------------------
        ;; Filler?

        .assert MGTK::MenuOpt::item_is_filler = V_FLAG_MASK, error, "bad constant"
    IF bit curmenuitem::options : VS
        jsr     DrawFiller
        jmp     next
    END_IF

        ;; ----------------------------------------
        ;; Check mark
        lda     curmenuitem::options
        and     #MGTK::MenuOpt::item_is_checked
    IF NOT ZERO
        lda     offset_checkmark
        jsr     MovetoMenuitem

        lda     checkmark_glyph
        sta     mark_text+1

        lda     curmenuitem::options
        and     #MGTK::MenuOpt::item_has_mark
      IF NOT ZERO
        copy8   curmenuitem::mark_char, mark_text+1
      END_IF

        CALL    DrawText, AX=#mark_text
        jsr     GetMenuAndMenuItem ; restore state
    END_IF

        ;; ----------------------------------------
        ;; Name
        lda     offset_text
        jsr     MovetoMenuitem

        CALL    DrawText, AX=curmenuitem::name
        jsr     GetMenuAndMenuItem ; restore state

        ;; ----------------------------------------
        ;; Shortcut
        lda     #2              ; default is modifier + character
        sta     shortcut_text

        lda     curmenuitem::options
        and     #MGTK::MenuOpt::open_apple | MGTK::MenuOpt::solid_apple
        .assert MGTK::MenuOpt::open_apple = 1, error, "MGTK::MenuOpt::open_apple must be 1"
        .assert MGTK::MenuOpt::solid_apple = 2, error, "MGTK::MenuOpt::solid_apple must be 2"
        bne     oa_sa

        lda     curmenuitem::shortcut1
        .assert MGTK::no_shortcut & N_FLAG_MASK = N_FLAG_MASK, error, "bad constant"
        bmi     no_shortcut

        ;; Special case: if both the same, use glyph at that code point
    IF A = curmenuitem::shortcut2
        dec     shortcut_text   ; just use single character
        sta     shortcut_text+1
        bne     offset          ; always
    END_IF

        ldx     controlkey_glyph
        stx     shortcut_text+1
        ora     #$40            ; control -> uppercase
        bne     sst             ; always

oa_sa:  cmp     #MGTK::MenuOpt::open_apple | MGTK::MenuOpt::solid_apple
        bne     :+
        lda     #MGTK::MenuOpt::open_apple ; just show OA
:       tax
        lda     open_apple_glyph-MGTK::MenuOpt::open_apple,x
        sta     shortcut_text+1

        lda     curmenuitem::shortcut1
sst:    sta     shortcut_text+2

offset:
        ;; Move to the given distance from the right side of the menu.
        ldax    curmenuinfo::x_max
        subax8  offset_shortcut
        jsr     SetPenloc::set_x

        CALL    DrawText, AX=#shortcut_text
        jsr     GetMenuAndMenuItem ; restore state

no_shortcut:

        ;; ----------------------------------------
        ;; Disabled?

        lda     curmenu::disabled
        ora     curmenuitem::options
        .assert MGTK::MenuOpt::disable_flag = N_FLAG_MASK, error, "bad constant"
    IF NS
        jsr     DimMenuItem
    END_IF

        ;; ----------------------------------------
next:
        ldx     menu_item_index
        inx
        cpx     menu_item_count
        jne     loop
        rts
.endproc ; HideOrShowMenuImpl
HideMenu := HideOrShowMenuImpl::hide_menu
ShowMenu := HideOrShowMenuImpl::show_menu

.proc MovetoMenuitem
        ldx     menu_item_index
        ldy     menu_item_y_table+1,x ; ???
        dey
        ldx     curmenuinfo::x_min+1
        addax8  curmenuinfo::x_min
        jmp     SetPenloc
.endproc ; MovetoMenuitem

.proc DimMenuItem
        MGTK_CALL MGTK::SetPattern, checkerboard_pattern

        lda     #MGTK::penOR
ep2:    jsr     SetFillMode

        MGTK_CALL MGTK::PaintRect, menu_fill_rect
        MGTK_CALL MGTK::SetPattern, standard_port::pattern

        jmp     SetFillModeXOR
.endproc ; DimMenuItem

.proc DrawFiller
        ldy     sysfont_height
        iny                     ; /= 2, but round up
        tya
        lsr
        clc
        adc     menu_fill_rect+MGTK::Rect::y1
        sta     menu_fill_rect+MGTK::Rect::y1
        sta     menu_fill_rect+MGTK::Rect::y2

        MGTK_CALL MGTK::SetPattern, checkerboard_pattern

        lda     #MGTK::pencopy
        beq     DimMenuItem::ep2 ; always
.endproc ; DrawFiller

.proc UnhiliteCurMenuItem
        jsr     HiliteMenuItem
        copy8   #0, cur_hilited_menu_item
        FALL_THROUGH_TO hmrts
.endproc ; UnhiliteCurMenuItem
hmrts:  rts

.proc HiliteMenuItem
        ldx     cur_hilited_menu_item
        beq     hmrts
        ldy     menu_item_y_table-1,x
        sty     menu_fill_rect+MGTK::Rect::y1
        ldy     menu_item_y_table,x
        sty     menu_fill_rect+MGTK::Rect::y2

        jsr     SetFillModeXOR
        MGTK_CALL MGTK::PaintRect, menu_fill_rect
        rts
.endproc ; HiliteMenuItem

;;; ============================================================
;;; InitMenu

;;; 4 bytes of params, copied to $82

.proc InitMenuImpl
        PARAM_BLOCK params, $82
solid_char      .byte
open_char       .byte
check_char      .byte
control_char    .byte
        END_PARAM_BLOCK

        COPY_BYTES 4, params, menu_glyphs

        copy16  standard_port::textfont, params

        ;; Set C=1 if double width
        ldy     #MGTK::Font::fonttype
        lda     (params),y
        asl

        ;; Single width
        ldx     #kMenuMetricOffsetTextSW
        ldy     #kMenuMetricOffsetShortcutSW
        lda     #kMenuMetricShortcutWidthSW

    IF CS
        ;; Double width
        ldx     #kMenuMetricOffsetTextDW
        ldy     #kMenuMetricOffsetShortcutDW
        lda     #kMenuMetricShortcutWidthDW
    END_IF

        ;; `offset_checkmark` statically assigned `kMenuMetricOffsetCheckmark`
        stx     offset_text
        sty     offset_shortcut
        sta     shortcut_width

        rts
.endproc ; InitMenuImpl

;;; ============================================================
;;; SetMark

;;; 4 bytes of params, copied to $C7

.proc SetMarkImpl
        PARAM_BLOCK params, $C7
menu_id    .byte
menu_item  .byte
set_char   .byte
mark_char  .byte
        END_PARAM_BLOCK


        jsr     FindMenuItemOrFail

        lda     params::set_char
        beq     :+

        lda     #MGTK::MenuOpt::item_has_mark
        ora     curmenuitem::options
        sta     curmenuitem::options

        lda     params::mark_char
        sta     curmenuitem::mark_char
        jmp     PutMenuItem

:       lda     #$FF^MGTK::MenuOpt::item_has_mark
        and     curmenuitem::options
        sta     curmenuitem::options
        jmp     PutMenuItem
.endproc ; SetMarkImpl

.struct Bitmap
xcoord  .word
ycoord  .word
width   .byte
height  .byte
bits    .addr
.endstruct

.params up_scroll_params
xcoord: .word   0
ycoord: .word   0
        .byte   19,10
        .addr   up_scroll_bitmap
.endparams

.params down_scroll_params
xcoord: .word   0
ycoord: .word   0
        .byte   19,10
        .addr   down_scroll_bitmap
.endparams

.params left_scroll_params
xcoord: .word   0
ycoord: .word   0
        .byte   20,9
        .addr   left_scroll_bitmap
.endparams

.params right_scroll_params
xcoord: .word   0
ycoord: .word   0
        .byte   18,9
        .addr   right_scroll_bitmap
.endparams

.params resize_box_params
xcoord: .word   0
ycoord: .word   0
        .byte   20,10
        .addr   resize_box_bitmap
.endparams

        ;;  Up Scroll
up_scroll_bitmap:
        PIXELS  "....................."
        PIXELS  "..........##........."
        PIXELS  "........##..##......."
        PIXELS  "......##......##....."
        PIXELS  "....##..........##..."
        PIXELS  "..######......######."
        PIXELS  "......##......##....."
        PIXELS  "......##......##....."
        PIXELS  "......##########....."
        PIXELS  "....................."
        PIXELS  ".####################"

        ;; Down Scroll
down_scroll_bitmap:
        PIXELS  ".####################"
        PIXELS  "....................."
        PIXELS  "......##########....."
        PIXELS  "......##......##....."
        PIXELS  "......##......##....."
        PIXELS  "..######......######."
        PIXELS  "....##..........##..."
        PIXELS  "......##......##....."
        PIXELS  "........##..##......."
        PIXELS  "..........##........."
        PIXELS  "....................."

        ;;  Left Scroll
left_scroll_bitmap:
        PIXELS  "....................."
        PIXELS  "..........##........#"
        PIXELS  "........####........#"
        PIXELS  "......##..########..#"
        PIXELS  "....##..........##..#"
        PIXELS  "..##............##..#"
        PIXELS  "....##..........##..#"
        PIXELS  "......##..########..#"
        PIXELS  "........####........#"
        PIXELS  "..........##........#"

        ;; Right Scroll
right_scroll_bitmap:
        PIXELS  "....................."
        PIXELS  "#........##.........."
        PIXELS  "#........####........"
        PIXELS  "#..########..##......"
        PIXELS  "#..##..........##...."
        PIXELS  "#..##............##.."
        PIXELS  "#..##..........##...."
        PIXELS  "#..########..##......"
        PIXELS  "#........####........"
        PIXELS  "#........##.........."

        ;; Resize Box
resize_box_bitmap:
        PIXELS  "#####################"
        PIXELS  "#...................#"
        PIXELS  "#..##########.......#"
        PIXELS  "#..##......#######..#"
        PIXELS  "#..##......##...##..#"
        PIXELS  "#..##......##...##..#"
        PIXELS  "#..##########...##..#"
        PIXELS  "#....##.........##..#"
        PIXELS  "#....#############..#"
        PIXELS  "#...................#"
        PIXELS  "#####################"

current_window:
        .word   0

sel_window_id:
        .byte   0

found_window:
        .word   0

target_window_id:
        .byte   0

        ;; The root window is not a real window, but a structure whose
        ;; nextwinfo field lines up with current_window.
root_window := current_window - MGTK::Winfo::nextwinfo


        which_control        := $8C
        kWhichControlHoriz   := $00
        kWhichControlVert    := $80

        previous_window      := $A7
        window               := $A9


        ;; First 12 bytes of winfo only
        PARAM_BLOCK current_winfo, $AB
id         .byte
options    .byte
title      .addr
hscroll    .byte
vscroll    .byte
hthumbmax  .byte
hthumbpos  .byte
vthumbmax  .byte
vthumbpos  .byte
status     .byte
reserved   .byte
        END_PARAM_BLOCK


        ;; First 16 bytes of win's grafport only
        PARAM_BLOCK current_winport, $B7
viewloc    .tag MGTK::Point
mapbits    .addr
mapwidth   .byte
reserved   .byte
maprect    .tag MGTK::Rect
        END_PARAM_BLOCK

        PARAM_BLOCK winrect, $C7
x1         .word
y1         .word
x2         .word
y2         .word
        END_PARAM_BLOCK


.proc TopWindow
        copy16  #root_window, previous_window
        ldax    current_window
        bne     set_found_window
end:    rts
.endproc ; TopWindow

        ;; Look up next window in chain. $A9/$AA will point at
        ;; window params block (also returned in X,A).
.proc NextWindow
        copy16  window, previous_window
        ldy     #MGTK::Winfo::nextwinfo+1
        lda     (window),y
        beq     TopWindow::end  ; if high byte is 0, end of chain
        tax
        dey
        lda     (window),y
set_found_window:
        stax    found_window
        FALL_THROUGH_TO GetWindow
.endproc ; NextWindow

        ;; Load/refresh the ZP window data areas at $AB and $B7.
.proc GetWindow
        ldax    found_window
get_from_ax:
        stax    window

        ldy     #11             ; copy first 12 bytes of window definition to
:       lda     (window),y         ; to $AB
        sta     current_winfo,y
        dey
        bpl     :-

        ; copy first 16 bytes of grafport to $B7
        ldy     #MGTK::Winfo::port + MGTK::GrafPort::pattern-1
:       lda     (window),y
        sta     current_winport - MGTK::Winfo::port,y
        dey
        cpy     #MGTK::Winfo::port-1
        bne     :-

return_window:
        RETURN  AX=window
.endproc ; GetWindow
        set_found_window := NextWindow::set_found_window


        ;; Look up window state by id (in $82); $A9/$AA will point at
        ;; winfo (also X,A).
.proc WindowById
        jsr     TopWindow
        beq     end
loop:   lda     current_winfo::id
        cmp     $82
        beq     GetWindow::return_window
        jsr     NextWindow
        bne     loop
end:    rts
.endproc ; WindowById

        ;; Look up window state by id (in $82); $A9/$AA will point at
        ;; winfo (also X,A).
        ;; This will exit the MGTK call directly (restoring stack, etc)
        ;; if the window is not found.
.proc WindowByIdOrExit
        jsr     WindowById
        RTS_IF NOT_ZERO

        EXIT_CALL MGTK::Error::window_not_found
.endproc ; WindowByIdOrExit

.proc PaintWinRect
        MGTK_CALL MGTK::PaintRect, winrect
        rts
.endproc ; PaintWinRect

.proc FrameWinRect
        MGTK_CALL MGTK::FrameRect, winrect
        rts
.endproc ; FrameWinRect

.proc InWinRect
        MGTK_CALL MGTK::InRect, winrect
        rts
.endproc ; InWinRect

        ;; Retrieve the rectangle of the current window and put it in winrect.
        ;;
        ;; The rectangle is defined by placing the top-left corner at the viewloc
        ;; of the window and setting the width and height matching the width
        ;; and height of the maprect of the window's port.
        ;;
.proc GetWinRect
        COPY_BLOCK current_winport::viewloc, winrect ; copy viewloc to left/top of winrect

        ldx     #2
:       lda     current_winport::maprect + MGTK::Rect::x2,x ; x2/y2
        sec
        sbc     current_winport::maprect + MGTK::Rect::x1,x ; x1/y1
        tay
        lda     current_winport::maprect + MGTK::Rect::x2+1,x
        sbc     current_winport::maprect + MGTK::Rect::x1+1,x
        pha

        tya
        clc
        adc     winrect::x1,x   ; x1/y1
        sta     winrect::x2,x   ; x2/y2
        pla
        adc     winrect::x1+1,x
        sta     winrect::x2+1,x
        dex
        dex
        bpl     :-
        FALL_THROUGH_TO return_winrect
.endproc ; GetWinRect
return_winrect:
        RETURN  AX=#winrect

kVScrollBarWidth  = 20
kHScrollBarHeight = 10
kVScrollArrowHeight = 11
kHScrollArrowWidth  = 21

        ;; Return the window's rect including framing: title bar and scroll
        ;; bars.
.proc GetWinFrameRect
        jsr     GetWinRect

        ;; Left

        dec16   winrect::x1     ; left border

        ;; Right

        bit     current_winfo::vscroll
        bmi     vert_scroll

        lda     current_winfo::options
        and     #MGTK::Option::grow_box
        bne     vert_scroll
        lda     #1              ; only right border
        bne     :+              ; always

vert_scroll:
        lda     #kVScrollBarWidth + 1 ; including right border
:       clc
        adc     winrect::x2
        sta     winrect::x2
        bcc     :+
        inc     winrect::x2+1
:
        ;; Bottom

        lda     #1              ; only bottom border

        bit     current_winfo::hscroll
        bpl     :+

        lda     #kHScrollBarHeight + 1 ; including bottom border
:       clc
        adc     winrect::y2
        sta     winrect::y2
        bcc     :+
        inc     winrect::y2+1
:
        ;; Top

        lda     #MGTK::Option::dialog_box
        and     current_winfo::options
        bne     :+
        lda     winframe_top
:       sta     $82

        ;; This is a `sub16_8` with a nonstandard branch
        lda     winrect::y1
        sec
        sbc     $82
        sta     winrect::y1
        bcs     return_winrect
        dec     winrect::y1+1
        bcc     return_winrect
.endproc ; GetWinFrameRect


.proc GetWinVertScrollRect
        jsr     GetWinFrameRect
        ldax    winrect::x2
        subax8  #kVScrollBarWidth
        stax    winrect::x1

        lda     current_winfo::options
        ;;and     #MGTK::Option::dialog_box
        ;;bne     return_winrect
        .assert MGTK::Option::dialog_box = 1, error, "dialog_box must be 1"
        lsr
        bcs     return_winrect

        ;; This is an `add16_8` with a nonstandard branch
        lda     winrect::y1
        clc
        adc     wintitle_height
        sta     winrect::y1
        bcc     return_winrect
        inc     winrect::y1+1
        bcs     return_winrect
.endproc ; GetWinVertScrollRect


.proc GetWinHorizScrollRect
        jsr     GetWinFrameRect
get_rect:
        ldax    winrect::y2
        subax8  #kHScrollBarHeight
        stax    winrect::y1
        jmp     return_winrect
.endproc ; GetWinHorizScrollRect


.proc GetWinGrowBoxRect
        jsr     GetWinVertScrollRect
        jmp     GetWinHorizScrollRect::get_rect
.endproc ; GetWinGrowBoxRect


.proc GetWinTitleBarRect
        jsr     GetWinFrameRect
        add16_8 winrect::y1, wintitle_height, winrect::y2
        jmp     return_winrect
.endproc ; GetWinTitleBarRect


.proc GetWinGoAwayRect
        jsr     GetWinTitleBarRect

        ldax    winrect::x1
        addax8  #kGoAwayLeft
        stax    winrect::x1
        addax8  #kGoAwayWidth
        stax    winrect::x2

        ldax    winrect::y1
        addax8  #kGoAwayTop
        stax    winrect::y1
        addax8  goaway_height
        stax    winrect::y2

        jmp     return_winrect
.endproc ; GetWinGoAwayRect


.proc DrawWindow
        jsr     GetWinFrameRect
        jsr     FillAndFrameRect

preserve_content:
        lda     current_winfo::options
        ;;and     #MGTK::Option::dialog_box
        ;;bne     no_titlebar
        .assert MGTK::Option::dialog_box = 1, error, "dialog_box must be 1"
        lsr
        bcs     no_titlebar

        jsr     GetWinTitleBarRect
        jsr     FillAndFrameRect
        jsr     CenterTitleText

        inc16   current_penloc_y ; bias glyphs downwards
        ldax    current_winfo::title
        jsr     DrawText

no_titlebar:
        jsr     GetWindow

        bit     current_winfo::vscroll
        bpl     no_vert_scroll

        jsr     GetWinVertScrollRect
        jsr     FrameWinRect

no_vert_scroll:
        bit     current_winfo::hscroll
        bpl     :+

        jsr     GetWinHorizScrollRect
        jsr     FrameWinRect

:       lda     current_winfo::options
        and     #MGTK::Option::grow_box
        beq     :+

        jsr     GetWinGrowBoxRect
        jsr     FrameWinRect
        jsr     GetWinVertScrollRect
        jsr     FrameWinRect

:       jsr     GetWindow

        lda     current_winfo::id
        cmp     sel_window_id
        bne     :+

        jsr     SetDesktopPort
        jmp     DrawWinframe
:       rts
.endproc ; DrawWindow
DrawWindowPreserveContent := DrawWindow::preserve_content

        ;;  Drawing title bar, maybe?
draw_erase_mode:
        .byte   1

stripes_pattern:
stripes_pattern_alt := *+1
        .byte   %11111111
        .byte   %00000000
        .byte   %11111111
        .byte   %00000000
        .byte   %11111111
        .byte   %00000000
        .byte   %11111111
        .byte   %00000000
        .byte   %11111111

;;; Also sets `top` and `bottom` using "go away" rect
.proc SetStripesPattern
        jsr     GetWinGoAwayRect
        jsr     SetTopAndBottomFromWinRect

        lda     winrect::y1
        ror
        bcc     :+
        MGTK_CALL MGTK::SetPattern, stripes_pattern
        rts

:       MGTK_CALL MGTK::SetPattern, stripes_pattern_alt
        rts
.endproc ; SetStripesPattern

.proc SetTopAndBottomFromWinRect
        copy16  winrect::y1, top
        copy16  winrect::y2, bottom
        rts
.endproc ; SetTopAndBottomFromWinRect

.proc DrawOrEraseWinFrameImpl

erase:
        lda     #MGTK::penOR
        ldx     #0
        beq     :+              ; always

draw:
        lda     #MGTK::penBIC
        ldx     #1

:       stx     draw_erase_mode
        jsr     SetFillMode

        lda     current_winfo::options
        and     #MGTK::Option::go_away_box | MGTK::Option::dialog_box
        .assert MGTK::Option::go_away_box = 2, error, "go_away_box must be 2"
        .assert MGTK::Option::dialog_box = 1, error, "dialog_box must be 1"
        lsr
        bcs     no_goaway
        beq     no_goaway

        ;; --------------------------------------------------
        ;; Draw "go away" box

        jsr     GetWinGoAwayRect
        jsr     FrameWinRect

        ;; --------------------------------------------------
        ;; Draw stripes to left of "go away" box

        jsr     SetStripesPattern ; also inits `top` and `bottom`

        kStripesXInset = 3
        kTitleXInset = 10

        ;; Left edge
        ldax    winrect::x1
        subax8  #kGoAwayLeft - kStripesXInset
        stax    left

        ;; Right edge
        addax8  #(kGoAwayLeft - kStripesXInset) - kStripesXInset
        stax    right

        jsr     PaintRectImpl

no_goaway:
        lda     current_winfo::options
        ;;and     #MGTK::Option::dialog_box
        ;;bne     no_titlebar
        .assert MGTK::Option::dialog_box = 1, error, "dialog_box must be 1"
        lsr
        bcs     no_titlebar

        ;; --------------------------------------------------
        ;; Measure title

        jsr     GetWinTitleBarRect
        jsr     CenterTitleText
        jsr     PenlocToBounds  ; inits `left` and `right`

        ;; --------------------------------------------------
        ;; Draw stripes to left of title

        jsr     SetStripesPattern ; sets `winrect` to "go away" box, inits `top` and `bottom`

        ;; Calculate A,X = left edge (to right of "go away" box, if necessary)
        ldax    winrect::x2     ; right edge of "go away" box
        addax8  #kStripesXInset
        tay

        lda     current_winfo::options
        and     #MGTK::Option::go_away_box
    IF ZERO
        ;; There was no "go away" box, so further offset left
        tya
        subax8  #kGoAwayLeft + kGoAwayWidth
        tay
    END_IF
        tya

        ;; Stash right edge of title text temporarily in `winrect::x2`
        ldy     right
        sty     winrect::x2
        ldy     right+1
        sty     winrect::x2+1

        ;; Set `right` to left edge of title text
        ldy     left
        sty     right
        ldy     left+1
        sty     right+1

        ;; Set `left` as calculated
        stax    left

        ;; Add padding to left of title
        sub16_8 right, #kTitleXInset

        ;; Paint (if not degenerate)
    IF s16 right >= left
        jsr     PaintRectImpl
    END_IF

        ;; --------------------------------------------------
        ;; Draw stripes to right of title

        jsr     SetTopAndBottomFromWinRect

        ;; Use stashed right edge of title text, with padding, as `left`
        add16   winrect::x2, #kTitleXInset, left
        jsr     GetWinTitleBarRect

        ;; Use right edge of window, inset, as `right`
        sub16   winrect::x2, #kStripesXInset, right

        jsr     PaintRectImpl
        MGTK_CALL MGTK::SetPattern, standard_port::pattern

        ;; --------------------------------------------------
no_titlebar:
        jsr     GetWindow

        bit     current_winfo::vscroll
        bpl     no_vscroll

        jsr     GetWinVertScrollRect
        ldx     #.sizeof(MGTK::Point)-1
:       lda     winrect,x
        sta     up_scroll_params,x
        sta     down_scroll_params,x
        dex
        bpl     :-

        inc     up_scroll_params::ycoord
        ldax    winrect::y2
        subax8  #kHScrollBarHeight
        tay
        lda     current_winfo::options
        and     #MGTK::Option::grow_box
        bne     :+

        bit     current_winfo::hscroll
        bpl     no_hscroll

:       tya
        subax8  #kHScrollBarHeight+1
        tay

no_hscroll:
        styx    down_scroll_params::ycoord

        CALL    DrawIcon, AX=#down_scroll_params
        CALL    DrawIcon, AX=#up_scroll_params

no_vscroll:
        bit     current_winfo::hscroll
        bpl     no_hscrollbar

        jsr     GetWinHorizScrollRect
        ldx     #.sizeof(MGTK::Point)-1
:       lda     winrect,x
        sta     left_scroll_params,x
        sta     right_scroll_params,x
        dex
        bpl     :-

        inc16   left_scroll_params::xcoord
        ldax    winrect::x2
        subax8  #kVScrollBarWidth
        tay
        lda     current_winfo::options
        and     #MGTK::Option::grow_box
        bne     :+

        bit     current_winfo::vscroll
        bpl     no_vscroll2

:       tya
        subax8  #kVScrollBarWidth+1
        tay

no_vscroll2:
        styx    right_scroll_params

        CALL    DrawIcon, AX=#right_scroll_params
        CALL    DrawIcon, AX=#left_scroll_params

no_hscrollbar:
        lda     #MGTK::pencopy
        jsr     SetFillMode

        lda     current_winfo::vscroll
        lsr
        bcc     :+

        lda     #kWhichControlVert
        sta     which_control
        lda     draw_erase_mode
        jsr     DrawOrEraseScrollbar
        jsr     GetWindow

:       lda     current_winfo::hscroll
        lsr
        bcc     :+

        lda     #kWhichControlHoriz
        sta     which_control
        lda     draw_erase_mode
        jsr     DrawOrEraseScrollbar
        jsr     GetWindow

:       lda     current_winfo::options
        and     #MGTK::Option::grow_box
        beq     ret

        jsr     GetWinGrowBoxRect
        lda     draw_erase_mode
        bne     draw_resize
        ldax    #winrect
        jmp     FillAndFrameRect

        ;; Draw resize box
draw_resize:
        ldx     #3
:       lda     winrect,x
        sta     resize_box_params,x
        dex
        bpl     :-

        lda     #MGTK::notpencopy
        jsr     SetFillMode
        TAIL_CALL DrawIcon, AX=#resize_box_params
ret:    rts
.endproc ; DrawOrEraseWinFrameImpl
EraseWinframe := DrawOrEraseWinFrameImpl::erase
DrawWinframe := DrawOrEraseWinFrameImpl::draw


.proc CenterTitleText
        text_width = $82

        ;; Measure title into `text_width`
        ldax    current_winfo::title
        jsr     DoMeasureText
        stax    text_width

        ;; Y,X = midpoint of window
        lda     winrect::x1
        clc
        adc     winrect::x2
        tay

        lda     winrect::x1+1
        adc     winrect::x2+1
        tax

        ;; `current_penloc_x` = Y,X - `text_width`/2
        tya
        sec
        sbc     text_width
        sta     current_penloc_x

        txa
        sbc     text_width+1
        cmp     #$80
        ror     a
        sta     current_penloc_x+1
        ror     current_penloc_x

        ;; `current_penloc_y` = window title rect bottom - 2
        ldax    winrect::y2
        subax8  #2
        stax    current_penloc_y

        RETURN  AX=text_width
.endproc ; CenterTitleText

;;; ============================================================

;;; 4 bytes of params, copied to current_penloc

.proc FindWindowImpl
        PARAM_BLOCK params, $EA
mousex      .word
mousey      .word
which_area  .byte
window_id   .byte
        END_PARAM_BLOCK

        jsr     SaveParamsAndStack ; restored by explicit code below

        MGTK_CALL MGTK::InRect, menu_bar_rect ; check if in menubar
        beq     not_menubar

        lda     #MGTK::Area::menubar
return_no_window:
        ldx     #0
return_result:
        phax

        ;; `RestoreParamsAndStack` isn't needed, and is
        ;; very slow, so do the minimum here.
        asl     preserve_zp_flag
        copy16  params_addr_save, params_addr

        plax
        ldy     #params::which_area - params
        jmp     store_xa_at_y

not_menubar:
        lda     #0              ; first window we see is the selected one
        sta     not_selected

        jsr     TopWindow
        beq     no_windows

loop:   jsr     GetWinFrameRect
        jsr     InWinRect
        bne     in_window

        jsr     NextWindow
        stx     not_selected    ; set to non-zero for subsequent windows
        bne     loop

no_windows:
        lda     #MGTK::Area::desktop
        beq     return_no_window

in_window:
        lda     current_winfo::options
        ;;and     #MGTK::Option::dialog_box
        ;;bne     in_content
        .assert MGTK::Option::dialog_box = 1, error, "dialog_box must be 1"
        lsr
        bcs     in_content

        jsr     GetWinTitleBarRect
        jsr     InWinRect
        beq     in_content

        lda     not_selected
        bne     :+

        lda     current_winfo::options
        and     #MGTK::Option::go_away_box
        beq     :+

        jsr     GetWinGoAwayRect
        jsr     InWinRect
        beq     :+
        lda     #MGTK::Area::close_box
        bne     return_window

:       lda     #MGTK::Area::dragbar
        bne     return_window

in_content:
        lda     not_selected
        bne     :+

        lda     current_winfo::options
        and     #MGTK::Option::grow_box
        beq     :+

        jsr     GetWinGrowBoxRect
        jsr     InWinRect
        beq     :+
        lda     #MGTK::Area::grow_box
return_window:
        ldx     current_winfo::id
        bne     return_result

:       lda     #MGTK::Area::content
        bne     return_window

not_selected:
        .byte   0

.endproc ; FindWindowImpl

;;; ============================================================
;;; OpenWindow

;;; params points to a winfo structure

.proc OpenWindowImpl
        win_id := $82

        copy16  params_addr, window

        ldy     #MGTK::Winfo::window_id
        lda     (window),y
        bne     :+
        EXIT_CALL MGTK::Error::window_id_required

:       sta     win_id
        jsr     WindowById
        beq     :+
        EXIT_CALL MGTK::Error::window_already_exists

:       copy16  params_addr, window

        ldy     #MGTK::Winfo::status
        lda     (window),y
        ora     #$80
        sta     (window),y
        bmi     do_select_win
.endproc ; OpenWindowImpl


;;; ============================================================
;;; SelectWindow

;;; 1 byte of params, copied to $82

.proc SelectWindowImpl
        jsr     WindowByIdOrExit
    IF A = current_window
        RTS_IF X = current_window+1
    END_IF

        jsr     LinkWindow
do_select_win:
        ldy     #MGTK::Winfo::nextwinfo
        lda     current_window
        sta     (window),y
        iny
        lda     current_window+1
        sta     (window),y

        lda     window
        pha
        lda     window+1
        pha
        jsr     SaveParamsAndStack ; restored by call below
        jsr     SetDesktopPort

        jsr     TopWindow
    IF NOT ZERO
        jsr     EraseWinframe
    END_IF
        pla
        sta     current_window+1
        pla
        sta     current_window

        jsr     TopWindow
        lda     current_winfo::id
        sta     sel_window_id

        jsr     SetDesktopPort
        jsr     DrawWindow
        jmp     RestoreParamsAndStack
.endproc ; SelectWindowImpl

do_select_win   := SelectWindowImpl::do_select_win


.proc LinkWindow
        ldy     #MGTK::Winfo::nextwinfo
        lda     (window),y
        sta     (previous_window),y
        iny
        lda     (window),y
        sta     (previous_window),y
        rts
.endproc ; LinkWindow


;;; ============================================================
;;; GetWinPtr

;;; 1 byte of params, copied to $82

.proc GetWinPtrImpl
        ptr := $A9

        jsr     WindowByIdOrExit
        ldax    ptr
        ldy     #1
        jmp     store_xa_at_y
.endproc ; GetWinPtrImpl

;;; ============================================================
;;; BeginUpdate

;;; 1 byte of params, copied to $82

previous_port:
        .addr   0

update_port:
        .tag    MGTK::GrafPort

.proc BeginUpdateImpl
        lda     $82
        bne     win

        ;; Desktop
        jsr     SaveParamsAndStack ; restored via code below
        jsr     SetDesktopPort
        MGTK_CALL MGTK::SetPortBits, set_port_params
        copy16  active_port, previous_port
        CALL    assign_and_prepare_port, AX=#update_port
        asl     preserve_zp_flag ; since `RestoreParamsAndStack` is not called
        rts

        ;; Window
win:    jsr     WindowByIdOrExit

        lda     current_winfo::id
    IF A = target_window_id
        inc     matched_target
    END_IF

        jsr     SaveParamsAndStack ; restored via code below
        jsr     SetDesktopPort
        lda     matched_target
    IF ZERO
        MGTK_CALL MGTK::SetPortBits, set_port_params
    END_IF

        jsr     DrawWindow
        jsr     SetDesktopPort
        lda     matched_target
    IF ZERO
        MGTK_CALL MGTK::SetPortBits, set_port_params
    END_IF

        jsr     GetWindow
        copy16  active_port, previous_port

        jsr     PrepareWinport
        php
        CALL    assign_and_prepare_port, AX=#update_port

        asl     preserve_zp_flag ; since `RestoreParamsAndStack` is not called
        plp
        RTS_IF CS

        jsr     EndUpdateImpl
        FALL_THROUGH_TO err_obscured
.endproc ; BeginUpdateImpl

err_obscured:
        EXIT_CALL MGTK::Error::window_obscured

;;; ============================================================
;;; EndUpdate

;;; 1 byte of params, copied to $82

.proc EndUpdateImpl
        ldax    previous_port
        stax    active_port
        jmp     SetAndPreparePort
.endproc ; EndUpdateImpl

;;; ============================================================
;;; GetWinPort

;;; 3 bytes of params, copied to $82

.proc GetWinPortImpl
        PARAM_BLOCK params, $82
win_id    .byte
win_port  .addr
        END_PARAM_BLOCK


        jsr     ApplyPortToActivePort

        jsr     WindowByIdOrExit
        copy16  params::win_port, params_addr

        COPY_STRUCT MGTK::Rect, desktop_mapinfo+MGTK::MapInfo::maprect, current_maprect_x1

        jsr     PrepareWinport
        bcc     err_obscured

        ldy     #.sizeof(MGTK::GrafPort)-1
:       lda     current_grafport,y
        sta     (params_addr),y
        dey
        bpl     :-

        jmp     ApplyActivePortToPort
.endproc ; GetWinPortImpl


.proc PrepareWinport
        jsr     GetWinRect

        ldx     #7
        lda     #0
:       sta     clipped_left,x
        ldy     winrect,x
        sty     left,x
        dex
        bpl     :-

        jsr     ClipRect
        RTS_IF CC

        ;; Load window's grafport into current_grafport.
        ldy     #MGTK::Winfo::port
:       lda     (window),y
        sta     current_grafport - MGTK::Winfo::port,y
        iny
        cpy     #MGTK::Winfo::port + .sizeof(MGTK::GrafPort)
        bne     :-

        ldx     #2
:       lda     left,x
        sta     current_viewloc_x,x
        lda     left+1,x
        sta     current_viewloc_x+1,x
        lda     right,x
        sec
        sbc     left,x
        sta     $82,x
        lda     right+1,x
        sbc     left+1,x
        sta     $83,x

        lda     current_maprect_x1,x
        ;;sec
        sbc     clipped_left,x
        sta     current_maprect_x1,x
        lda     current_maprect_x1+1,x
        sbc     clipped_left+1,x
        sta     current_maprect_x1+1,x

        add16   current_maprect_x1,x, $82,x, current_maprect_x2,x

        dex
        dex
        bpl     :-

        RETURN  C=1
.endproc ; PrepareWinport

;;; ============================================================
;;; SetWinPort

;;; 2 bytes of params, copied to $82

        ;; This updates win grafport from params ???
        ;; The math is weird; $82 is the window id so
        ;; how does ($82),y do anything useful - is
        ;; this buggy ???

        ;; It seems like it's trying to update a fraction
        ;; of the drawing port (from `pattern` to `font`)

.proc SetWinPortImpl
        ptr := window

        jsr     WindowByIdOrExit
        add16_8 ptr, #MGTK::Winfo::port

        ldy     #.sizeof(MGTK::GrafPort)-1
loop:   lda     ($82),y
        sta     (ptr),y
        dey
        cpy     #$10
        bcs     loop
        rts
.endproc ; SetWinPortImpl

;;; ============================================================
;;; FrontWindow

.proc FrontWindowImpl
        jsr     TopWindow
        beq     nope
        lda     current_winfo::id
        bne     :+

nope:   lda     #0
:       ldy     #0
        sta     (params_addr),y
        rts
.endproc ; FrontWindowImpl

;;; ============================================================
;;; TrackGoAway

in_close_box:  .byte   0

.proc TrackGoAwayImpl
        jsr     TopWindow
        beq     end

        jsr     GetWinGoAwayRect
        jsr     SaveParamsAndStack ; restored by call below
        jsr     SetDesktopPort

        lda     #$80
toggle: sta     in_close_box

        jsr     SetFillModeXOR
        jsr     PaintWinRect

loop:   jsr     GetAndReturnEvent

    IF A <> #MGTK::EventKind::button_up
        MGTK_CALL MGTK::MoveTo, cursor_pos
        jsr     InWinRect
        eor     in_close_box
        bpl     loop
        lda     in_close_box
        eor     #$80
        jmp     toggle
    END_IF

        jsr     RestoreParamsAndStack
        ldy     #0
        lda     in_close_box
        asl
        rol
end:    sta     (params_addr),y
        rts
.endproc ; TrackGoAwayImpl

;;; ============================================================

.params drag_initialpos
xcoord: .word   0
ycoord: .word   0
.endparams

.params drag_curpos
xcoord: .word   0
ycoord: .word   0
.endparams

.params drag_delta
xdelta: .word   0
ydelta: .word   0
.endparams

        ;; High bit set if window is being resized, clear if moved.
drag_resize_flag:
        .byte   0

;;; ============================================================

;;; 5 bytes of params, copied to $82

GrowWindowImpl:
        lda     #$80
        bmi     DragWindowImpl_drag_or_grow

;;; ============================================================

;;; 5 bytes of params, copied to $82

.proc DragWindowImpl
        PARAM_BLOCK params, $82
window_id  .byte
dragx      .word
dragy      .word
moved      .byte
        END_PARAM_BLOCK

        lda     #0
drag_or_grow:
        sta     drag_resize_flag
        jsr     KbdMouseInitTracking

        ldx     #3
:       lda     params::dragx,x
        sta     drag_initialpos,x
        sta     drag_curpos,x
        lda     #0
        sta     drag_delta,x
        dex
        bpl     :-

        jsr     WindowByIdOrExit

        bit     kbd_mouse_state
        bpl     :+
        jsr     KbdWinDragOrGrow

:       jsr     SaveParamsAndStack ; restored by `EraseWindow` or in `canceled`
        jsr     WinframeToSetPort

        jsr     SetFillModeXOR
        MGTK_CALL MGTK::SetPattern, checkerboard_pattern

loop:   jsr     GetWindow
        jsr     UpdateWinForDrag

        jsr     GetWinFrameRect
        jsr     FrameWinRect

no_change:
        jsr     GetAndReturnEvent
        cmp     #MGTK::EventKind::button_up
        bne     dragging

        jsr     FrameWinRect

        bit     movement_cancel
        bmi     canceled

        ldx     #3
:       lda     drag_delta,x
        bne     changed
        dex
        bpl     :-

canceled:
        jsr     RestoreParamsAndStack
        lda     #0
return_moved:
        ldy     #params::moved - params
        sta     (params_addr),y
        rts

changed:
        ldy     #MGTK::Winfo::port
    DO
        lda     current_winport - MGTK::Winfo::port,y
        sta     (window),y
    WHILE iny : Y <> #MGTK::Winfo::port + .sizeof(MGTK::MapInfo)

        lda     current_winfo::id
        jsr     EraseWindow
        lda     #$80
        bne     return_moved

dragging:
        jsr     CheckIfChanged
        beq     no_change

        jsr     FrameWinRect
        jmp     loop
.endproc ; DragWindowImpl


.proc UpdateWinForDrag
        win_width := $82

        PARAM_BLOCK content, $C7
minwidth   .word
minheight  .word
maxwidth   .word
maxheight  .word
        END_PARAM_BLOCK


        ;; Copy mincontwidth..maxcontheight from the window to content
        ldy     #MGTK::Winfo::port-1
:       lda     (window),y
        sta     content - MGTK::Winfo::mincontwidth,y
        dey
        cpy     #MGTK::Winfo::mincontwidth-1
        bne     :-

        ldx     #0
        stx     force_tracking_change
        bit     drag_resize_flag
        bmi     grow

:       add16   current_winport::viewloc + MGTK::Point::xcoord,x, drag_delta,x, current_winport::viewloc + MGTK::Point::xcoord,x
        inx
        inx
        cpx     #4
        bne     :-

        ;; TODO: menu bar height? `hilite_menu_rect::y2`
        lda     #$12
        cmp     current_winport::viewloc + MGTK::Point::ycoord
        bcc     :+
        sta     current_winport::viewloc + MGTK::Point::ycoord
:       rts

grow:   CLEAR_BIT7_FLAG grew_flag
loop:   add16   current_winport::maprect + MGTK::Rect::x2,x, drag_delta,x, current_winport::maprect + MGTK::Rect::x2,x
        sub16   current_winport::maprect + MGTK::Rect::x2,x, current_winport::maprect + MGTK::Rect::x1,x, win_width

        ;;sec
        lda     win_width
        sbc     content::minwidth,x
        lda     win_width+1
        sbc     content::minwidth+1,x
        bpl     :+

        add16   content::minwidth,x, current_winport::maprect + MGTK::Rect::x1,x, current_winport::maprect + MGTK::Rect::x2,x
        bcc     set_grew        ; always

:       sec
        lda     content::maxwidth,x
        sbc     win_width
        lda     content::maxwidth+1,x
        sbc     win_width+1
        bpl     next

        add16   content::maxwidth,x, current_winport::maprect + MGTK::Rect::x1,x, current_winport::maprect + MGTK::Rect::x2,x

set_grew:
        SET_BIT7_FLAG grew_flag

next:   inx
        inx
        cpx     #4
        bne     loop
        jmp     FinishGrow
.endproc ; UpdateWinForDrag


        ;; Return with Z=1 if the drag position was not changed, or Z=0
        ;; if the drag position was changed or `force_tracking_change` is set.
.proc CheckIfChanged
        ldx     #2
        ldy     #0

loop:   lda     GetAndReturnEvent::event::mouse_pos+1,x
        cmp     drag_curpos+1,x
        bne     :+
        iny
:
        lda     GetAndReturnEvent::event::mouse_pos,x
        cmp     drag_curpos,x
        bne     :+
        iny
:       sta     drag_curpos,x

        sec
        sbc     drag_initialpos,x
        sta     drag_delta,x

        lda     GetAndReturnEvent::event::mouse_pos+1,x
        sta     drag_curpos+1,x
        sbc     drag_initialpos+1,x
        sta     drag_delta+1,x

        dex
        dex
        bpl     loop

        cpy     #4
        bne     :+
        lda     force_tracking_change
:       rts
.endproc ; CheckIfChanged

DragWindowImpl_drag_or_grow := DragWindowImpl::drag_or_grow


;;; ============================================================
;;; CloseWindow

;;; 1 byte of params, copied to $82

.proc CloseWindowImpl
        jsr     WindowByIdOrExit

        jsr     SaveParamsAndStack ; restored by `EraseWindow` or explicitly below

        jsr     WinframeToSetPort
        php                     ; Save C=1 if valid port
        jsr     LinkWindow

        ldy     #MGTK::Winfo::status
        lda     (window),y
        and     #$7F
        sta     (window),y

        jsr     TopWindow
        lda     current_winfo::id
        sta     sel_window_id

        plp
    IF CC
        ;; Port was not valid; the window was entirely offscreen, so
        ;; erasing and posting updates is not required. But newly
        ;; active window may need redrawing.
        jsr     TopWindow
      IF NOT_ZERO
        jsr     SetDesktopPort
        jsr     DrawWindowPreserveContent
      END_IF
        jmp     RestoreParamsAndStack
    END_IF

        lda     #0
        beq     EraseWindow     ; always
.endproc ; CloseWindowImpl

;;; ============================================================
;;; CloseAll

.proc CloseAllImpl
        jsr     TopWindow
        beq     :+

        ldy     #MGTK::Winfo::status
        lda     (window),y
        and     #$7F
        sta     (window),y
        jsr     LinkWindow

        jmp     CloseAllImpl
:       jmp     StartDeskTopImpl::reset_desktop
.endproc ; CloseAllImpl


.proc WinframeToSetPort
        jsr     SetDesktopPort
        jsr     GetWinFrameRect

        COPY_BLOCK winrect, left
        jsr     ClipRect

        ldx     #.sizeof(MGTK::Point)-1
:       lda     left,x
        sta     set_port_maprect+MGTK::Rect::topleft,x
        sta     set_port_viewloc,x
        lda     right,x
        sta     set_port_maprect+MGTK::Rect::bottomright,x
        dex
        bpl     :-

        rts
.endproc ; WinframeToSetPort


matched_target:
        .byte   0

        ;; Erases window after destruction
.proc EraseWindow
        sta     target_window_id
        lda     #0
        sta     matched_target
        MGTK_CALL MGTK::SetPortBits, set_port_params

        lda     #MGTK::pencopy
        jsr     SetFillMode

        MGTK_CALL MGTK::SetPattern, desktop_pattern
        MGTK_CALL MGTK::PaintRect, set_port_maprect

        jsr     RestoreParamsAndStack

        php
        sei
        jsr     FlushEventsImpl

        ;; Update for the desktop
        jsr     PutEvent
        bcs     plp_ret
        tax
        lda     #MGTK::EventKind::update
        sta     eventbuf::kind,x
        lda     #0
        sta     eventbuf::window_id,x

        ;; Updates for windows
        jsr     TopWindow
        beq     plp_ret

:       jsr     NextWindow
        bne     :-

loop:   jsr     PutEvent
        bcs     plp_ret
        tax

        lda     #MGTK::EventKind::update
        sta     eventbuf::kind,x
        lda     current_winfo::id
        sta     eventbuf::window_id,x

        lda     current_winfo::id
        cmp     sel_window_id
        beq     plp_ret

        sta     $82
        jsr     WindowById

        ldax    previous_window
        jsr     GetWindow::get_from_ax
        jmp     loop

plp_ret:
        plp
        rts
.endproc ; EraseWindow


kGoAwayLeft     = 12
kGoAwayWidth    = 12
kGoAwayTop      = 3

goaway_height:  .word   6       ; font height - 3
wintitle_height:.word  12       ; font height + 3
winframe_top:   .word  13       ; font height + 4

.params set_port_params
        DEFINE_POINT viewloc, 0, kMenuBarHeight
mapbits:        .addr   MGTK::screen_mapbits
mapwidth:       .byte   MGTK::screen_mapwidth
reserved:       .byte   0
        DEFINE_RECT maprect, 0,0,0,0
        REF_MAPINFO_MEMBERS
.endparams
        set_port_viewloc  := set_port_params::viewloc
        set_port_maprect  := set_port_params::maprect

;;; ============================================================
;;; WindowToScreen

        ;; $83/$84 += $B7/$B8
        ;; $85/$86 += $B9/$BA

.proc WindowToScreenImpl
        PARAM_BLOCK params, $82
window_id       .byte
windowx         .word
windowy         .word
screenx         .word           ; out
screeny         .word           ; out
        END_PARAM_BLOCK

        jsr     WindowByIdOrExit

        ldx     #2
loop:   add16   params::windowx,x, current_winport::viewloc,x, params::windowx,x
        dex
        dex
        bpl     loop
        bmi     CopyMapResults                  ; always
.endproc ; WindowToScreenImpl

;;; ============================================================
;;; ScreenToWindow

;;; 5 bytes of params, copied to $82

.proc ScreenToWindowImpl
        PARAM_BLOCK params, $82
window_id       .byte
screenx         .word
screeny         .word
windowx         .word           ; out
windowy         .word           ; out
        END_PARAM_BLOCK

        jsr     WindowByIdOrExit

        ldx     #2
:       sub16   params::screenx,x, current_winport::viewloc,x, params::screenx,x
        dex
        dex
        bpl     :-
        FALL_THROUGH_TO CopyMapResults
.endproc ; ScreenToWindowImpl

.proc CopyMapResults
        ldy     #ScreenToWindowImpl::params::windowx - ScreenToWindowImpl::params
:       lda     ScreenToWindowImpl::params + (ScreenToWindowImpl::params::screenx - ScreenToWindowImpl::params::windowx),y
        sta     (params_addr),y
        iny
        cpy     #.sizeof(ScreenToWindowImpl::params)      ; results are 2 words (x, y) at params_addr+5
        bne     :-
        rts
.endproc ; CopyMapResults

;;; ============================================================


        ;; Used to draw scrollbar arrows and resize box
.proc DrawIcon
        icon_ptr := $82

        stax    icon_ptr

        ldy     #.sizeof(MGTK::Point)-1
:       lda     #0
        sta     PaintBitsImpl::dbi_left,y
        lda     (icon_ptr),y
        sta     left,y
        dey
        bpl     :-

        iny
        sty     $91             ; zero

        ldy     #Bitmap::width
        lda     (icon_ptr),y
        tax
        lda     div7_table+7,x
        sta     src_mapwidth

        txa
        ldx     left+1
        addax8  left
        stax    right

        iny
        lda     (icon_ptr),y    ; height
        ldx     top+1
        addax8  top
        stax    bottom

        iny
        lda     (icon_ptr),y
        sta     bits_addr
        iny
        lda     (icon_ptr),y
        sta     bits_addr+1
        jmp     BitBltImpl
.endproc ; DrawIcon

;;; ============================================================
;;; ActivateCtl

;;; 2 bytes of params, copied to $8C

.proc ActivateCtlImpl
        PARAM_BLOCK params, $8C
which_ctl  .byte
activate   .byte
        END_PARAM_BLOCK


        lda     #kWhichControlVert
        ldx     which_control
        cpx     #MGTK::Ctl::vertical_scroll_bar
        beq     activate

        ;;lda     #kWhichControlHoriz
        .assert kWhichControlVert = $80, error, "kWhichControlVert must be $80"
        .assert kWhichControlHoriz = 0, error, "kWhichControlHoriz must be 0"
        asl
        cpx     #MGTK::Ctl::horizontal_scroll_bar
        beq     activate

        rts

activate:
        sta     which_control
        jsr     TopWindow

        ldy     #MGTK::Winfo::vscroll
        bit     which_control
        bpl     :+

        lda     current_winfo::vscroll
        bne     toggle

:       lda     current_winfo::hscroll
        ;;ldy     #MGTK::Winfo::hscroll
        .assert (MGTK::Winfo::vscroll - MGTK::Winfo::hscroll) = 1, error, "hscroll must be 1 less than vscroll"
        dey

toggle: eor     params::activate
        and     #1
        eor     (window),y
        RTS_IF A = (window),y   ; no-op if no change
        sta     (window),y

        jsr     SaveParamsAndStack ; restored by call below
        CALL    DrawOrEraseScrollbar, A=params::activate
        jmp     RestoreParamsAndStack
.endproc ; ActivateCtlImpl

;;; Z=1 to erase, Z=0 to draw
.proc DrawOrEraseScrollbar
    IF ZERO
        ;; erase
        jsr     GetScrollbarScrollArea
        jsr     SetStandardPort
        jmp     PaintWinRect
    END_IF

        ;; ----------------------------------------
        ;; track

        bit     which_control
        bmi     vert_scrollbar
        bit     current_winfo::hscroll
        bmi     has_scroll
ret:    rts

vert_scrollbar:
        bit     current_winfo::vscroll
        bpl     ret
has_scroll:
        jsr     SetStandardPort
        jsr     GetScrollbarScrollArea

        MGTK_CALL MGTK::SetPattern, light_speckles_pattern
        jsr     PaintWinRect
        MGTK_CALL MGTK::SetPattern, standard_port::pattern

        ;; ----------------------------------------
        ;; thumb

        bit     which_control
        bmi     vert_thumb

        bit     current_winfo::hscroll
        bvs     has_thumb
ret2:   rts

vert_thumb:
        bit     current_winfo::vscroll
        bvc     ret2
has_thumb:
        jsr     GetThumbRect
        jmp     FillAndFrameRect
.endproc ; DrawOrEraseScrollbar


light_speckles_pattern:
        .byte   %11011101
        .byte   %01110111
        .byte   %11011101
        .byte   %01110111
        .byte   %11011101
        .byte   %01110111
        .byte   %11011101
        .byte   %01110111

.proc GetScrollbarScrollArea
        bit     which_control
        bpl     horiz

        jsr     GetWinVertScrollRect

        add16_8 winrect::y1, #kVScrollArrowHeight+1
        sub16_8 winrect::y2, #kVScrollArrowHeight

        lda     current_winfo::options
        and     #MGTK::Option::grow_box
        bne     :+

        bit     current_winfo::hscroll
        bpl     v_noscroll

:
        sub16_8 winrect::y2, #kHScrollBarHeight+1

v_noscroll:
        inc16   winrect::x1
        dec16   winrect::x2
        jmp     return_winrect_jmp


horiz:  jsr     GetWinHorizScrollRect
        add16_8 winrect::x1, #kHScrollArrowWidth+1
        sub16_8 winrect::x2, #kHScrollArrowWidth

        lda     current_winfo::options
        and     #MGTK::Option::grow_box
        bne     :+

        bit     current_winfo::vscroll
        bpl     h_novscroll

:       sub16_8 winrect::x2, #kVScrollBarWidth+1

h_novscroll:
        inc16   winrect::y1
        dec16   winrect::y2

return_winrect_jmp:
        jmp     return_winrect
.endproc ; GetScrollbarScrollArea


        thumb_max := $A3
        thumb_pos := $A1

        kXThumbWidth  = 20
        kYThumbHeight = 12


.proc GetThumbRect
        thumb_coord := $82

        jsr     GetScrollbarScrollArea

        jsr     GetThumbVals
        jsr     FixedDiv

        lda     fixed_div_quotient+2    ; 8.0 integral part
        pha
        jsr     CalcCtlBounds
        jsr     SetUpThumbDivision
        pla
        tax

        lda     thumb_max
        ldy     thumb_max+1

        ;;cpx     #1              ; 100%
        dex
        beq     :+

        ldx     fixed_div_quotient+1    ; 0.8 fractional part
        jsr     GetThumbCoord

:       sta     thumb_coord
        sty     thumb_coord+1

        ldx     #0              ; x-coords
        lda     #kXThumbWidth

        bit     which_control
        bpl     :+

        ldx     #2              ; y-coords
        lda     #kYThumbHeight
:       pha
        add16   winrect,x, thumb_coord, winrect,x
        pla
        ;;clc
        adc     winrect::x1,x
        sta     winrect::x2,x
        lda     winrect::x1+1,x
        adc     #0
        sta     winrect::x2+1,x
        jmp     return_winrect
.endproc ; GetThumbRect

;;; ============================================================
;;; FindControl

;;; 4 bytes of params, copied to current_penloc

.proc FindControlImpl
        jsr     SaveParamsAndStack ; restore via `FindWindow::return_result`

        jsr     TopWindow
        bne     :+
        EXIT_CALL MGTK::Error::no_active_window
:

ep:
        bit     current_winfo::vscroll
        bpl     no_vscroll

        jsr     GetWinVertScrollRect
        jsr     InWinRect
        beq     no_vscroll

        ldx     #0
        lda     current_winfo::vscroll
        lsr
        bcc     vscrollbar

        lda     #kWhichControlVert
        sta     which_control

        jsr     GetScrollbarScrollArea
        jsr     InWinRect
        beq     in_arrows

        bit     current_winfo::vscroll
        bvc     return_dead_zone

        jsr     GetThumbRect
        jsr     InWinRect
        beq     no_thumb

        ldx     #MGTK::Part::thumb
        bne     vscrollbar

in_arrows:
        lda     #MGTK::Part::up_arrow
        bne     :+

no_thumb:
        lda     #MGTK::Part::page_up
:       pha
        jsr     GetThumbRect
        pla
        tax
        lda     current_penloc_y
        cmp     winrect::y1
        bcc     :+
        inx                     ; part_down_arrow / part_page_down
:
vscrollbar:
        lda     #MGTK::Ctl::vertical_scroll_bar
        bne     return_result

no_vscroll:
        bit     current_winfo::hscroll
        bpl     no_hscroll

        jsr     GetWinHorizScrollRect
        jsr     InWinRect
        beq     no_hscroll

        ldx     #0
        lda     current_winfo::hscroll
        lsr
        bcc     hscrollbar

        lda     #kWhichControlHoriz
        sta     which_control

        jsr     GetScrollbarScrollArea
        jsr     InWinRect
        beq     in_harrows

        bit     current_winfo::hscroll
        bvc     return_dead_zone

        jsr     GetThumbRect
        jsr     InWinRect
        beq     no_hthumb

        ldx     #MGTK::Part::thumb
        bne     hscrollbar

in_harrows:
        lda     #MGTK::Part::left_arrow
        bne     :+

no_hthumb:
        lda     #MGTK::Part::page_left
:       pha
        jsr     GetThumbRect
        pla
        tax
        scmp16  current_penloc_x, winrect::x1
        bmi     hscrollbar
        inx

hscrollbar:
        lda     #MGTK::Ctl::horizontal_scroll_bar
        bne     return_result

no_hscroll:
        jsr     GetWinRect
        jsr     InWinRect
        beq     return_dead_zone

        lda     #MGTK::Ctl::not_a_control
        beq     return_result

return_dead_zone:
        lda     #MGTK::Ctl::dead_zone
return_result:
        jmp     FindWindowImpl::return_result
.endproc ; FindControlImpl

.proc FindControlExImpl
        PARAM_BLOCK params, $82
mousex          .word
mousey          .word
which_ctl       .byte
which_part      .byte
window_id       .byte
        END_PARAM_BLOCK

        jsr     SaveParamsAndStack ; restored by `FindControlImpl::ep`

        ;; Needed for FindControl
        COPY_STRUCT MGTK::Point, params::mousex, current_penloc

        ;; Needed for WindowByIdOrExit
        copy8   params::window_id, $82

        jsr     WindowByIdOrExit
        jmp     FindControlImpl::ep
.endproc ; FindControlExImpl

;;; ============================================================
;;; SetCtlMax

;;; 3 bytes of params, copied to $82

.proc SetCtlMaxImpl
        PARAM_BLOCK params, $82
which_ctl  .byte
ctlmax     .byte
        END_PARAM_BLOCK

        lda     params::which_ctl
        cmp     #MGTK::Ctl::vertical_scroll_bar
        bne     :+
        lda     #kWhichControlVert
        sta     params::which_ctl
        bne     got_ctl        ; always

:       eor     #MGTK::Ctl::horizontal_scroll_bar
        bne     :+
        .assert kWhichControlHoriz = 0, error, "bad constant"
        sta     params::which_ctl
        beq     got_ctl        ; always

:       EXIT_CALL MGTK::Error::control_not_found

got_ctl:
        jsr     TopWindow
        bne     :+

        EXIT_CALL MGTK::Error::no_active_window

:       ldy     #MGTK::Winfo::hthumbmax
        bit     params::which_ctl
        bpl     :+

        ldy     #MGTK::Winfo::vthumbmax
:       lda     params::ctlmax
        sta     (window),y
        sta     current_winfo,y
        rts
.endproc ; SetCtlMaxImpl

;;; ============================================================
;;; TrackThumb

;;; 5 bytes of params, copied to $82

.proc TrackThumbImpl
        PARAM_BLOCK params, $82
which_ctl   .byte
mouse_pos   .tag MGTK::Point
thumbpos    .byte
thumbmoved  .byte
        END_PARAM_BLOCK

        thumb_dim := $82


        lda     params::which_ctl
        cmp     #MGTK::Ctl::vertical_scroll_bar
        bne     :+

        lda     #kWhichControlVert
        sta     params::which_ctl
        bne     got_ctl                    ; always

:       eor     #MGTK::Ctl::horizontal_scroll_bar
        bne     :+

        ;;lda     #kWhichControlHoriz
        .assert kWhichControlHoriz = 0, error, "kWhichControlHoriz must be 0"
        sta     params::which_ctl
        beq     got_ctl                    ; always

:       EXIT_CALL MGTK::Error::control_not_found

got_ctl:lda     params::which_ctl
        sta     which_control

        ldx     #3
:       lda     params::mouse_pos,x
        sta     drag_initialpos,x
        sta     drag_curpos,x
        dex
        bpl     :-

        jsr     TopWindow
    IF ZERO
        EXIT_CALL MGTK::Error::no_active_window
    END_IF

        jsr     GetThumbRect

        ;; Stash initial position, to detect no-op
        ldx     #0
    IF bit which_control : NS
        ldx     #2
    END_IF
        lda     winrect,x
        sta     initial_pos_lo
        lda     winrect+1,x
        sta     initial_pos_hi

        jsr     SaveParamsAndStack ; restored by call below (in `drag_done`)
        jsr     SetDesktopPort

        jsr     SetFillModeXOR
        MGTK_CALL MGTK::SetPattern, light_speckles_pattern

drag_loop:
        jsr     FrameWinRect

no_change:
        jsr     GetAndReturnEvent
        cmp     #MGTK::EventKind::button_up
        beq     drag_done

        jsr     CheckIfChanged
        beq     no_change

        jsr     FrameWinRect

        jsr     TopWindow
        jsr     GetThumbRect

        ldx     #0
        lda     #kXThumbWidth

        bit     which_control
        bpl     :+

        ldx     #2
        lda     #kYThumbHeight

:       sta     thumb_dim

        lda     winrect,x
        clc
        adc     drag_delta,x
        tay
        lda     winrect+1,x
        adc     drag_delta+1,x
        cmp     ctl_bound1+1
        bcc     :+
        bne     in_bound1
        cpy     ctl_bound1
        bcs     in_bound1

:       lda     ctl_bound1+1
        ldy     ctl_bound1

in_bound1:
        cmp     ctl_bound2+1
        bcc     in_bound2
        bne     :+
        cpy     ctl_bound2
        bcc     in_bound2

:       lda     ctl_bound2+1
        ldy     ctl_bound2

in_bound2:
        sta     winrect+1,x
        tya
        sta     winrect,x
        clc
        adc     thumb_dim
        sta     winrect::x2,x
        lda     winrect+1,x
        adc     #0
        sta     winrect::x2+1,x
        bcc     drag_loop               ; always

drag_done:
        jsr     FrameWinRect
        jsr     RestoreParamsAndStack

        ;; Did position change?
        ldx     #0
    IF bit which_control : NS
        ldx     #2
    END_IF
        lda     winrect,x
        initial_pos_lo := *+1
        cmp     #SELF_MODIFIED_BYTE
    IF EQ
        lda     winrect+1,x
        initial_pos_hi := *+1
        cmp     #SELF_MODIFIED_BYTE
      IF EQ
        lda     thumb_pos       ; (out) thumbpos = original value
        ldx     #0              ; (out) thumbmoved = 0
        beq     store           ; always
      END_IF
    END_IF

        jsr     SetUpThumbDivision

        jsr     FixedDiv
        ldx     FixedDiv::quotient+2    ; 8.0 integral part

        jsr     GetThumbVals

        lda     FixedDiv::divisor
        ldy     #0
        cpx     #1
        bcs     :+

        ldx     fixed_div_quotient+1     ; 0.8 fractional part
        jsr     GetThumbCoord
:
        ldx     #1              ; (out) thumbmoved
store:
        ldy     #params::thumbpos - params
        jmp     store_xa_at_y
.endproc ; TrackThumbImpl


        ;; Calculates the thumb coordinates given the maximum position
        ;; and current fraction.
        ;;
        ;; Inputs:
        ;;    A,Y = maximum position of thumb in 16.0 format
        ;;    X   = fraction in fixed 0.8 format
        ;;
        ;; Outputs:
        ;;    A,Y = current position of thumb in 16.0 format
        ;;          (= maximum position * fraction)
        ;;
.proc GetThumbCoord
        increment := $82
        accum     := $84

        sta     increment       ; fixed 8.8 = max position/256
        sty     increment+1

        lda     #$80            ; fixed 8.8 = 1/2
        sta     accum
        ldy     #$00
        sty     accum+1

        txa                     ; fixed 8.0 = fraction*256
        beq     ret
loop:   add16   increment, accum, accum ; returning with A=high byte of accum
        bcc     :+
        iny
:       dex                     ; (accum low),A,Y is in fixed 16.8
        bne     loop            ; return A,Y
ret:    rts
.endproc ; GetThumbCoord


ctl_bound2:
        .word   0
ctl_bound1:
        .word   0


        ;; Set FixedDiv::divisor and FixedDiv::dividend up for the
        ;; proportion calculation for the control in which_control.
.proc SetUpThumbDivision
        sub16   ctl_bound2, ctl_bound1, FixedDiv::divisor
        ldx     #0
        bit     which_control
        bpl     :+

        ldx     #2
:       sub16   winrect,x, ctl_bound1, FixedDiv::dividend
        rts
.endproc ; SetUpThumbDivision


        ;; Set thumb_max and thumb_pos according to the control indicated
        ;; in which_control.
.proc GetThumbVals
        ldy     #MGTK::Winfo::hthumbmax

    IF bit which_control : NS
        ldy     #MGTK::Winfo::vthumbmax
    END_IF

        lda     (window),y
        sta     thumb_max
        iny
        lda     (window),y
        sta     thumb_pos

        lda     #0
        sta     thumb_pos+1
        sta     thumb_max+1
        rts
.endproc ; GetThumbVals


.proc CalcCtlBounds
        offset := $82

        ldx     #0
        lda     #kXThumbWidth

   IF bit which_control : NS
        ldx     #2
        lda     #kYThumbHeight
   END_IF

        sta     offset

        lda     winrect::x1,x
        ldy     winrect::x1+1,x
        sta     ctl_bound1
        sty     ctl_bound1+1

        lda     winrect::x2,x
        ldy     winrect::x2+1,x
        sec
        sbc     offset
        bcs     :+
        dey
:       sta     ctl_bound2
        sty     ctl_bound2+1
        rts
.endproc ; CalcCtlBounds


;;; ============================================================
;;; UpdateThumb

;;; 3 bytes of params, copied to $8C

.proc UpdateThumbImpl
        PARAM_BLOCK params, $8C
which_ctl   .byte
thumbpos    .byte
        END_PARAM_BLOCK


        lda     which_control
    IF A = #MGTK::Ctl::vertical_scroll_bar
        lda     #kWhichControlVert
        sta     which_control
        bne     check_win       ; always
    END_IF

        eor     #MGTK::Ctl::horizontal_scroll_bar
    IF ZERO
        ;;lda     #kWhichControlHoriz
        .assert kWhichControlHoriz = 0, error, "kWhichControlHoriz must be 0"
        sta     which_control
        beq     check_win       ; always
    END_IF

        EXIT_CALL MGTK::Error::control_not_found

check_win:
        jsr     TopWindow
    IF ZERO
        EXIT_CALL MGTK::Error::no_active_window
    END_IF

        ldy     #MGTK::Winfo::hthumbpos
    IF bit which_control : NS
        ldy     #MGTK::Winfo::vthumbpos
    END_IF

        lda     params::thumbpos
        RTS_IF A = (window),y   ; no-op if no change
        sta     (window),y

        jsr     SaveParamsAndStack ; restored by call below
        jsr     SetStandardPort
        ;; TODO: Clarify dependency on `SetStandardPort`'s return value
        jsr     DrawOrEraseScrollbar
        jmp     RestoreParamsAndStack
.endproc ; UpdateThumbImpl

;;; ============================================================
;;; KeyboardMouse

;;; 1 byte of params, copied to $82

.proc KeyboardMouse
        lda     #kKeyboardMouseStateForced
        sta     kbd_mouse_state
        jmp     FlushEventsImpl
.endproc ; KeyboardMouse

;;; ============================================================


kKeyboardMouseStateInactive = 0  ; Disabled
kKeyboardMouseStateMouseKeys = 4 ; MouseKeys mode
kKeyboardMouseStateForced = $80  ; KeyboardMouse call

kbd_mouse_state:
        .byte   kKeyboardMouseStateInactive


kbd_mouse_x:  .word     0
kbd_mouse_y:  .word     0

saved_mouse_pos:
saved_mouse_x:  .word   0
saved_mouse_y:  .byte   0

movement_cancel:  .byte   $00

;;; bit7 = current button state; bit6 = last button state
kbd_mouse_status:  .byte   $00

;;; bit7 = next button state to use (assuming no changes)
kbd_mouse_next_status: .byte $00

;;; ============================================================
;;; X = xlo, Y = xhi, A = y

.proc SetMousePos
        bit     mouse_hooked_flag
        bmi     no_firmware
        bit     no_mouse_flag
        bmi     no_firmware

        pha
        txa
        sec
        jsr     ScaleMouseCoord

        ldx     mouse_firmware_hi
        sta     MOUSE_X_LO->$C000,x
        tya
        sta     MOUSE_X_HI->$C000,x

        pla
        ldy     #$00
        clc
        jsr     ScaleMouseCoord

        ldx     mouse_firmware_hi
        sta     MOUSE_Y_LO->$C000,x
        tya
        sta     MOUSE_Y_HI->$C000,x

        ldy     #POSMOUSE
        jmp     CallMouse

no_firmware:
        jsr     SetMouseCoords
        bit     mouse_hooked_flag
        bpl     not_hooked
        ldy     #POSMOUSE
        jmp     CallMouse

not_hooked:
        rts
.endproc ; SetMousePos

.proc SetMouseCoords
        stx     mouse_x
        sty     mouse_x+1
        sta     mouse_y
        rts
.endproc ; SetMouseCoords

;;; ============================================================

.proc RestoreMousePos
        ldx     saved_mouse_x
        ldy     saved_mouse_x+1
        lda     saved_mouse_y
        jmp     SetMousePos
.endproc ; RestoreMousePos

.proc SetMousePosFromKbdMouse
        ldx     kbd_mouse_x
        ldy     kbd_mouse_x+1
        lda     kbd_mouse_y
        jmp     SetMousePos
.endproc ; SetMousePosFromKbdMouse


.proc ScaleMouseCoord
        bcc     scale_y
        ldx     mouse_scale_x
        bne     :+
ret:    rts

scale_y:
        ldx     mouse_scale_y
        beq     ret

:       pha
        tya
        lsr     a
        tay
        pla
        ror     a
        dex
        bne     :-
        rts
.endproc ; ScaleMouseCoord


.proc KbdMouseToMouse
        COPY_BYTES 3, kbd_mouse_x, mouse_x
        rts
.endproc ; KbdMouseToMouse

.proc PositionKbdMouse
        jsr     KbdMouseToMouse
        jmp     SetMousePosFromKbdMouse
.endproc ; PositionKbdMouse


.proc SaveMousePos
        jsr     ReadMousePos
        COPY_BYTES 3, mouse_x, saved_mouse_pos
        rts
.endproc ; SaveMousePos

.proc UnstashCursor
        jsr     stash_addr
        copy16  kbd_mouse_cursor_stash, params_addr
        jsr     SetCursorImpl
        jsr     restore_addr

        ;; Exit special state
        lda     #kKeyboardMouseStateInactive
        sta     kbd_mouse_state
        ;; Flag a button release to finish the implied drag
        lda     #$40
        sta     mouse_status
        jmp     RestoreMousePos
.endproc ; UnstashCursor

.proc KbdMouseInitTracking
        lda     #0
        sta     movement_cancel
        sta     force_tracking_change
        rts
.endproc ; KbdMouseInitTracking

        ;; Look at buttons (apple keys), compute modifiers in A
        ;; (bit 0 = button 0 / open apple, bit 1 = button 1 / solid apple)
.proc ComputeModifiers
        lda     BUTN1
        asl     a
        lda     BUTN0
        and     #$80
        rol     a
        rol     a
        rts
.endproc ; ComputeModifiers


;;; Will consume keypress, so must not be called if processing keys
;;; normally in `CheckEventsImpl`
;;; Assert: `kbd_mouse_state` is not `kKeyboardMouseStateInactive`
.proc GetKey
        clc
        lda     KBD
    IF NS
        stx     KBDSTRB
        and     #CHAR_MASK
        sec
    END_IF
        rts
.endproc ; GetKey


;;; Assert: `kbd_mouse_state` is not `kKeyboardMouseStateInactive`
.proc HandleKeyboardMouse
        cmp     #kKeyboardMouseStateMouseKeys
        beq     KbdMouseMousekeys

        jsr     KbdMouseSyncCursor
        jmp     KbdMouseDoWindow
.endproc ; HandleKeyboardMouse


.proc StashCursor
        jsr     stash_addr
        copy16  active_cursor, kbd_mouse_cursor_stash
        copy16  #pointer_cursor, params_addr
        jsr     SetCursorImpl
        jmp     restore_addr
.endproc ; StashCursor

kbd_mouse_cursor_stash:
        .addr   0

stash_addr:
        copy16  params_addr, stashed_addr
        rts

restore_addr:
        copy16  stashed_addr, params_addr
        rts

stashed_addr:  .addr     0




.proc KbdMouseMousekeys
        jsr     GetKey
    IF CC
        jsr     use_next_status
        jmp     PositionKbdMouse
    END_IF

    IF A = #CHAR_ESCAPE
        jsr     PlayTone2
        jsr     PlayTone1
        copy8   #kKeyboardMouseStateInactive, kbd_mouse_state
        rts
    END_IF

    IF A = #' '
        lda     #%10            ; down, then stay up
        bne     new_status      ; always
    END_IF

    IF A IN #',', #'<'
        lda     #%11            ; down, stay down
        bne     new_status      ; always
    END_IF

    IF A IN #'.', #'>'
        lda     #%00            ; up, stay up
        beq     new_status      ; always
    END_IF

        pha
        jsr     use_next_status
        pla
        jmp     MousekeysInput

new_status:
        ror                     ; C = sticky next status
        ror     kbd_mouse_next_status
        ror                     ; C = new current status
        jsr     update_status
        jmp     PositionKbdMouse

use_next_status:
        lda     kbd_mouse_next_status
        rol
        FALL_THROUGH_TO update_status

update_status:
        ;; C goes into bit7 as new button status
        ;; bit6 becomes "what was last button status?"
        ror     kbd_mouse_status
        copy8   kbd_mouse_status, mouse_status
        rts
.endproc ; KbdMouseMousekeys


;;; Input: `input::modifiers` and `input::key` have been set
.proc CheckActivateMouseKeys
        ;; Activate? (OA+SA+Space, and mouse button not down)
    IF bit mouse_status : NC \
      AND u8 input::modifiers = #(MGTK::event_modifier_open_apple | MGTK::event_modifier_solid_apple) \
      AND u8 input::key = #' '

        ;; Give immediate feedback
        jsr     PlayTone1
        jsr     PlayTone2

        ;; Wait for OA and SA to be released
      DO
        jsr     ComputeModifiers
      WHILE NOT ZERO
        sta     input::modifiers

        lda     #kKeyboardMouseStateMouseKeys
        sta     kbd_mouse_state
        lda     #0
        sta     kbd_mouse_status ; reset mouse button status
        sta     kbd_mouse_next_status
        COPY_BYTES 3, cursor_pos, kbd_mouse_x

        RETURN  C=0
    END_IF

        RETURN  C=1

.endproc ; CheckActivateMouseKeys

.proc PlayTone1
        lda     #$00            ; pitch = 256
        ldx     #$40            ; duration = 16384
        bne     PlayTone        ; always
.endproc ; PlayTone1

.proc PlayTone2
        lda     #$E0            ; pitch = 224
        ldx     #$49            ; duration = 16352
        FALL_THROUGH_TO PlayTone
.endproc ; PlayTone2

;;; A = pitch, A*X = duration
.proc PlayTone
beeploop:
        bit     SPKR
        tay
    DO
        dey
    WHILE NOT ZERO
        dex
        bne     beeploop

        rts
.endproc ; PlayTone

.proc KbdMouseSyncCursor
    IF bit mouse_status : NS
        lda     #kKeyboardMouseStateInactive
        sta     kbd_mouse_state
        jmp     SetMousePosFromKbdMouse
    END_IF

        lda     mouse_status
        ldx     #$C0
        stx     mouse_status
        and     #$20
    IF NOT_ZERO
        COPY_BYTES 3, mouse_x, kbd_mouse_x
        rts
    END_IF

        jmp     KbdMouseToMouse
.endproc ; KbdMouseSyncCursor


kMinKbdDragPosLeft = 35
kMinKbdDragPosRight = 8


.proc KbdWinDragOrGrow
        php
        sei
        jsr     SaveMousePos
        lda     #$80
        sta     mouse_status

        jsr     GetWinFrameRect
        bit     drag_resize_flag
        bpl     do_drag

        lda     current_winfo::options
        and     #MGTK::Option::grow_box
        beq     no_grow

        ldx     #0
:       sec
        lda     winrect::x2,x
        sbc     #4
        sta     kbd_mouse_x,x
        sta     drag_initialpos,x
        sta     drag_curpos,x

        lda     winrect::x2+1,x
        sbc     #0
        sta     kbd_mouse_x+1,x
        sta     drag_initialpos+1,x
        sta     drag_curpos+1,x

        inx
        inx
        cpx     #4
        bcc     :-

        sec
        lda     #<(kScreenWidth-1)
        sbc     drag_initialpos::xcoord
        lda     #>(kScreenWidth-1)
        sbc     drag_initialpos::xcoord+1
        bmi     no_grow

        sec
        lda     #<(kScreenHeight-1)
        sbc     drag_initialpos::ycoord
        lda     #>(kScreenHeight-1)
        sbc     drag_initialpos::ycoord+1
        bmi     no_grow
        jsr     PositionKbdMouse
        jsr     StashCursor
        plp
        rts

no_grow:
        lda     #kKeyboardMouseStateInactive
        sta     kbd_mouse_state
        lda     #MGTK::Error::window_not_resizable
        plp
        jmp     exit_with_a

do_drag:
        ldx     #0
        lda     current_winfo::options
        ;;and     #MGTK::Option::dialog_box
        ;;beq     no_dialog
        .assert MGTK::Option::dialog_box = 1, error, "dialog_box must be 1"
        lsr
        bcc     no_dialog

        ;;ldx     #kKeyboardMouseStateInactive
        .assert kKeyboardMouseStateInactive = 0, error, "kKeyboardMouseStateInactive must be 0"
        stx     kbd_mouse_state
        EXIT_CALL MGTK::Error::window_not_draggable

no_dialog:
dragloop:
        clc
        lda     winrect::x1,x
        cpx     #2
        beq     is_y
        adc     #kMinKbdDragPosLeft - 5

is_y:   adc     #5
        sta     kbd_mouse_x,x
        sta     drag_initialpos,x
        sta     drag_curpos,x

        lda     winrect::x1+1,x
        adc     #0
        sta     kbd_mouse_x+1,x
        sta     drag_initialpos+1,x
        sta     drag_curpos+1,x
        inx
        inx
        cpx     #4
        bcc     dragloop

        bit     kbd_mouse_x+1
        bpl     xpositive

        ldx     #1
        lda     #0
:       sta     kbd_mouse_x,x
        sta     drag_initialpos,x
        sta     drag_curpos,x
        dex
        bpl     :-

xpositive:
        jsr     PositionKbdMouse
        jsr     StashCursor
        plp
        rts
.endproc ; KbdWinDragOrGrow


.proc KbdMouseAddToY
        php
        clc
        adc     kbd_mouse_y
        sta     kbd_mouse_y
        plp

    IF NEG
        ;; Negative offset - if wrapped, clamp to 0
      IF A >= #<kScreenHeight
        lda     #0
        sta     kbd_mouse_y
      END_IF

pos:    jmp     PositionKbdMouse
    END_IF

        ;; Positive offset - if beyond screen, clamp to max
        cmp     #<kScreenHeight
        bcc     pos
        lda     #<(kScreenHeight-1)
        sta     kbd_mouse_y
        bne     pos             ; always
.endproc ; KbdMouseAddToY

.proc KbdMouseAddToX
        clc
        adc     kbd_mouse_x
        sta     kbd_mouse_x
        txa
        adc     kbd_mouse_x+1
        sta     kbd_mouse_x+1

    IF NEG
        lda     #0
        sta     kbd_mouse_x
        sta     kbd_mouse_x+1
        rts
    END_IF

        ;; Positive offset - if beyond screen, clamp to max
        sec
        lda     kbd_mouse_x
        sbc     #<(kScreenWidth-1)
        lda     kbd_mouse_x+1
        sbc     #>(kScreenWidth-1)

    IF POS
        lda     #>(kScreenWidth-1)
        sta     kbd_mouse_x+1
        lda     #<(kScreenWidth-1)
        sta     kbd_mouse_x
    END_IF
        rts
.endproc ; KbdMouseAddToX

.proc KbdMouseDoWindow
        jsr     GetKey
        RTS_IF CC

    IF A = #CHAR_ESCAPE
        copy8   #$80, movement_cancel
        jmp     UnstashCursor
    END_IF

    IF A = #CHAR_RETURN
        jmp     UnstashCursor
    END_IF

        ldx     #$C0
        stx     mouse_status
        FALL_THROUGH_TO MousekeysInput
.endproc ; KbdMouseDoWindow

kMouseKeysDeltaX = 8
kMouseKeysDeltaY = 4

;;; Used by both `kKeyboardMouseStateMouseKeys` and `kKeyboardMouseStateForced`
.proc MousekeysInput
    IF A = #CHAR_UP
        lda     #AS_BYTE{-kMouseKeysDeltaY}
        jmp     KbdMouseAddToY
    END_IF

    IF A = #CHAR_DOWN
        lda     #kMouseKeysDeltaY
        jmp     KbdMouseAddToY
    END_IF

    IF A = #CHAR_RIGHT
        jsr     KbdMouseDragCheckXmax ; If dragging window, maybe slip it
        bcc     :+              ; mouse didn't move, but window did

        ldax    #kMouseKeysDeltaX
        jsr     KbdMouseAddToX
:
        jmp     PositionKbdMouse
    END_IF

    IF A = #CHAR_LEFT
        jsr     KbdMouseDragCheckXmin ; If dragging window, maybe slip it
        bcc     :+              ; mouse didn't move, but window did

        ldax    #AS_WORD{-kMouseKeysDeltaX}
        jsr     KbdMouseAddToX
:
        jmp     PositionKbdMouse
    END_IF

        rts
.endproc ; MousekeysInput

;;; Referenced if a shortcut key is used while the menu is showing.
menu_key_modifiers:
        .byte   0

        ;; Set to true to force the return value of CheckIfChanged to true
        ;; during a tracking operation.
force_tracking_change:
        .byte   0


;;; When dragging a window (so `kbd_mouse_state` is set to
;;; `kKeyboardMouseStateForced` and `drag_resize_flag` unset, this
;;; enables the window to be moved (horizontally) further offscreen
;;; using the keyboard than would be possible if movement stopped when
;;; the cursor hit the edge of the screen. Rather than just stopping,
;;; `drag_initialpos::xcoord` is adjusted and `force_tracking_change`
;;; is set.

.proc KbdMouseDragCheckXmin
        lda     kbd_mouse_state
        cmp     #kKeyboardMouseStateMouseKeys
        beq     ret_ok
        ;; so `kKeyboardMouseStateForced`, i.e. moving or growing a window
        bit     drag_resize_flag ; N=0 = move, N=1 = grow
        bmi     ret_ok
        ;; so dragging

        ;; If we're not at the screen edge, then we're good for now.
        lda     kbd_mouse_x
        bne     ret_ok
        lda     kbd_mouse_x+1
        beq     is_min

ret_ok:
        RETURN  C=1             ; do normal validation

is_min:
        ;; Is the right window edge at least `kMinKbdDragPosRight` from the left screen edge?
        jsr     GetWinFrameRect
        lda     winrect::x2+1
        bne     slip
        lda     #kMinKbdDragPosRight+1
        cmp     winrect::x2
        bcc     slip
        RETURN  C=0             ; no further validation needed

slip:
        ;; Slip the drag tracking position by +8px
        add16_8 drag_initialpos::xcoord, #kMouseKeysDeltaX
        inc     force_tracking_change
        RETURN  C=0             ; no further validation needed
.endproc ; KbdMouseDragCheckXmin

.proc KbdMouseDragCheckXmax
        lda     kbd_mouse_state
        cmp     #kKeyboardMouseStateMouseKeys
        beq     ret_ok
        ;; so `kKeyboardMouseStateForced`, i.e. moving or growing a window
        bit     drag_resize_flag ; N=0 = move, N=1 = grow
        bmi     ret_ok
        ;; so dragging

        ;; If we're not at the screen edge, then we're good for now.
        lda     kbd_mouse_x
        sbc     #<(kScreenWidth-1)
        lda     kbd_mouse_x+1
        sbc     #>(kScreenWidth-1)
        beq     is_max

ret_ok:
        RETURN  C=1             ; do normal validation

is_max:
        ;; Is the left window edge at least `kMinKbdDragPosLeft` from the right screen edge?
        jsr     GetWinFrameRect
        sec
        lda     #<(kScreenWidth-1)
        sbc     winrect::x1
        tax
        lda     #>(kScreenWidth-1)
        sbc     winrect::x1+1
        bne     slip
        cpx     #kMinKbdDragPosLeft + kMouseKeysDeltaX + 1
        bcs     slip
        RETURN  C=0             ; no further validation needed

slip:
        ;; Slip the drag tracking position by -8px
        sub16_8 drag_initialpos::xcoord, #kMouseKeysDeltaX
        inc     force_tracking_change
        RETURN  C=0             ; no further validation needed
.endproc ; KbdMouseDragCheckXmax

grew_flag:                      ; bit7
        .byte   0

.proc FinishGrow
        bit     kbd_mouse_state
        bpl     ret

        bit     grew_flag
        bpl     ret

        jsr     GetWinFrameRect
        php
        sei
        ldx     #0
:       sub16   winrect::x2,x, #4, kbd_mouse_x,x
        inx
        inx
        cpx     #4
        bcc     :-

        jsr     PositionKbdMouse
        plp
ret:    rts
.endproc ; FinishGrow

;;; ============================================================
;;; ScaleMouse

;;; Sets up mouse clamping

;;; 2 bytes of params, copied to $82
;;; byte 1 controls x clamp, 2 controls y clamp
;;; clamp is to fractions of screen (0 = full, 1 = 1/2, 2 = 1/4, 3 = 1/8) (why???)

.proc ScaleMouseImpl
        PARAM_BLOCK params, $82
x_exponent      .byte
y_exponent      .byte
        END_PARAM_BLOCK

        lda     params::x_exponent
        sta     mouse_scale_x
        lda     params::y_exponent
        sta     mouse_scale_y

set_clamps:
        bit     no_mouse_flag   ; called after INITMOUSE
        bmi     end

        ldy     mouse_scale_x
        lda     clamp_x_table_low,y
        ldx     clamp_x_table_high,y
        ldy     #CLAMP_X
        jsr     set_clamp

        ldy     mouse_scale_y
        lda     clamp_y_table_low,y
        ldx     clamp_y_table_high,y
        ldy     #CLAMP_Y
        FALL_THROUGH_TO set_clamp

set_clamp:
        sta     mouse_y
        stx     mouse_y+1
    IF bit mouse_hooked_flag : NC
        sta     CLAMP_MAX_LO
        stx     CLAMP_MAX_HI
    END_IF

        lda     #0
        sta     mouse_x
        sta     mouse_x+1
    IF bit mouse_hooked_flag : NC
        sta     CLAMP_MIN_LO
        sta     CLAMP_MIN_HI
    END_IF

        tya                     ; CLAMP_X or CLAMP_Y
        ldy     #CLAMPMOUSE
        jmp     CallMouse

end:    rts

clamp_x_table_low:  .byte   <(kScreenWidth-1), <(kScreenWidth/2-1), <(kScreenWidth/4-1), <(kScreenWidth/8-1)
clamp_x_table_high: .byte   >(kScreenWidth-1), >(kScreenWidth/2-1), >(kScreenWidth/4-1), >(kScreenWidth/8-1)
clamp_y_table_low:  .byte   <(kScreenHeight-1), <(kScreenHeight/2-1), <(kScreenHeight/4-1), <(kScreenHeight/8-1)
clamp_y_table_high: .byte   >(kScreenHeight-1), >(kScreenHeight/2-1), >(kScreenHeight/4-1), >(kScreenHeight/8-1)

.endproc ; ScaleMouseImpl

;;; ============================================================
;;; Locate Mouse Slot


        ;; If X's high bit is set, only slot in low bits is tested.
        ;; Otherwise all slots are scanned.

.proc FindMouse
        txa
        and     #$7F
        beq     scan
        jsr     CheckMouseInA
        sta     no_mouse_flag
        beq     found
        RETURN  X=#0

        ;; Scan for mouse starting at slot 7
scan:   ldx     #7
loop:   txa
        jsr     CheckMouseInA
        sta     no_mouse_flag
        beq     found
        dex
        bpl     loop
        inx                     ; no mouse found
        rts

found:
        ldy     #INITMOUSE
        jsr     CallMouseWithROMBankedIn ; ensure `VERSION` is accurate

        jsr     ScaleMouseImpl::set_clamps
        ldy     #HOMEMOUSE
        jsr     CallMouse
        lda     mouse_firmware_hi
        and     #$0F
        tax                     ; return with mouse slot in X
        rts

        ;; Check for mouse in slot A
.proc CheckMouseInA
        ptr := $88

        ora     #>$C000
        sta     ptr+1
        lda     #<$0000
        sta     ptr

        ldy     #$0C            ; $Cn0C = $20
        lda     (ptr),y
        cmp     #$20
        bne     nope

        ldy     #$FB            ; $CnFB = $D6
        lda     (ptr),y
        cmp     #$D6
        bne     nope

        lda     ptr+1           ; yay, found it!
        sta     mouse_firmware_hi
        asl     a
        asl     a
        asl     a
        asl     a
        sta     mouse_operand
        RETURN  A=#$00

nope:   RETURN  A=#$80
.endproc ; CheckMouseInA
.endproc ; FindMouse

no_mouse_flag:               ; high bit set if no mouse present
        .byte   0
mouse_firmware_hi:           ; e.g. if mouse is in slot 4, this is $C4
        .byte   0
mouse_operand:               ; e.g. if mouse is in slot 4, this is $40
        .byte   0



;;; ============================================================
;;; GetDeskPat

.proc GetDeskPatImpl
        ldax    #desktop_pattern
        jmp     store_xa_at_params
.endproc ; GetDeskPatImpl

;;; ============================================================
;;; SetDeskPat

.proc SetDeskPatImpl
        ldy     #.sizeof(MGTK::Pattern)-1
:       lda     (params_addr),y
        sta     desktop_pattern,y
        dey
        bpl     :-
        rts
.endproc ; SetDeskPatImpl

;;; ============================================================
;;; GetWinFrameRect

;;; 5 bytes of params, copied to $82

.proc GetWinFrameRectImpl
        PARAM_BLOCK params, $82
window_id  .byte
rect       .tag MGTK::Rect
        END_PARAM_BLOCK

        jsr     WindowByIdOrExit
        jsr     GetWinFrameRect

        ;; Copy Rect from winrect to params_addr + 1
        kOffset = params::rect - params
        ldy     #kOffset + .sizeof(MGTK::Rect)
:       lda     winrect - kOffset,y
        sta     (params_addr),y
        dey
        bne     :-              ; leave window_id alone
        rts
.endproc ; GetWinFrameRectImpl

;;; ============================================================
;;; RedrawDeskTop

.proc RedrawDeskTopImpl
        COPY_STRUCT desktop_mapinfo, set_port_params

        jsr     SaveParamsAndStack ; restored by `EraseWindow`

        lda     #0              ; window to erase (none)
        jmp     EraseWindow
.endproc ; RedrawDeskTopImpl

;;; ============================================================
;;; FlashMenuBar

.proc FlashMenuBarImpl
        jsr     SaveParamsAndStack ; restored by call below
        jsr     SetStandardPort
        jsr     SetFillModeXOR
        MGTK_CALL MGTK::PaintRect, menu_bar_rect
        jmp     RestoreParamsAndStack
.endproc ; FlashMenuBarImpl

;;; ============================================================

.proc InflateRectImpl
        PARAM_BLOCK params, $82
rect       .addr
xdelta     .word
ydelta     .word
        END_PARAM_BLOCK

        ldy     #0

        ;; Subtract from x1 and y1; Y is 0...3
        ldx     #2
:       sec
        lda     (params::rect),y
        sbc     params::xdelta,y
        sta     (params::rect),y
        iny
        lda     (params::rect),y
        sbc     params::xdelta,y
        sta     (params::rect),y
        iny
        dex
        bne     :-

        ;; Add to x1 and y1; Y is 4...7
        ldx     #2
:       clc
        lda     (params::rect),y
        adc     params::xdelta - 4,y
        sta     (params::rect),y
        iny
        lda     (params::rect),y
        adc     params::xdelta - 4,y
        sta     (params::rect),y
        iny
        dex
        bne     :-

        rts
.endproc ; InflateRectImpl

;;; ============================================================

.proc UnionRectsImpl
        PARAM_BLOCK, $82
rect1_ptr  .addr
rect2_ptr  .addr
        END_PARAM_BLOCK

        ldy     #0
        jsr     do_pair
        ldy     #2
        FALL_THROUGH_TO do_pair

        ;; Process a pair (e.g. x1 and x2, or y1 and y2)
do_pair:
        ;; left or top
        jsr     compare
        bpl     :+
        jsr     assign
:       iny
        iny
        iny

        ;; right or bottom
        jsr     compare
        bmi     :+
        jsr     assign
:
        rts

compare:
        lda     (rect1_ptr),y
        cmp     (rect2_ptr),y
        iny
        lda     (rect1_ptr),y
        sbc     (rect2_ptr),y
        bvc     :+              ; signed compare
        eor     #$80
:       rts

assign:
        dey
        lda     (rect1_ptr),y
        sta     (rect2_ptr),y
        iny
        lda     (rect1_ptr),y
        sta     (rect2_ptr),y
        rts

.endproc ; UnionRectsImpl

;;; ============================================================

.proc MulDivImpl
        PARAM_BLOCK params, $82
number          .word           ; (in)
numerator       .word           ; (in)
denominator     .word           ; (in)
result          .word           ; (out)
remainder       .word           ; (out)
        END_PARAM_BLOCK

AUXL    := params::number       ; $54 in original routines
AUXH    := params::number+1
ACL     := params::numerator    ; $50 in original routines
ACH     := params::numerator+1
AUX2L   := params::denominator  ; not in original routines
AUX2H   := params::denominator+1
XTNDL   := $90                  ; $52 in original routines
XTNDH   := $91
TMPL    := $92                  ; not in original routines
TMPH    := $93

        ;; Prepare, per "Apple II Monitors Peeled" pp.71

        lda     #0
        sta     XTNDL
        sta     XTNDH

        ;; From MUL routine in Apple II Monitor, by Woz
        ;; "Apple II Reference Manual" pp.162

        ldy     #16             ; Index for 16 bits
MUL2:   lda     ACL             ; ACX * AUX + XTND
        lsr                     ;   to AC, XTND
        bcc     MUL4            ; If no carry,
        clc                     ;   no partial product.
        ldx     #AS_BYTE{-2}
MUL3:   lda     XTNDL+2,x       ; Add multiplicand (AUX)
        adc     AUXL+2,x        ;  to partial product
        sta     XTNDL+2,x       ;     (XTND).
        inx
        bne     MUL3

;;; Original has this which is one byte shorter but requires AC and
;;; XTND to be adjacent:
;;;
;;; MUL4:   ldx     #3
;;; MUL5:   ror     ACL,x
;;;         dex
;;;         bpl     MUL5

MUL4:   ror     XTNDH
        ror     XTNDL
        ror     ACH
        ror     ACL

        dey
        bne     MUL2

        ;; Numerator: ACX,XTNDX
        ;; Denominator: AUX2X
        ;; Remainder: AUXX,TMPH

        lda     #0              ; clear remainder
        sta     AUXL
        sta     AUXH
        sta     TMPL
        sta     TMPH

        ldy     #32             ; bits remaining

DIV2:   asl     ACL             ; shift high bits of numerator...
        rol     ACH
        rol     XTNDL
        rol     XTNDH

        rol     AUXL            ; into remainder
        rol     AUXH
        rol     TMPL
        rol     TMPH

        sec                     ; is remainder > denominator?

        lda     AUXL            ; temp = remainder - denominator
        sbc     AUX2L
        pha
        lda     AUXH
        sbc     AUX2H
        pha
        lda     TMPL
        sbc     #0
        tax
        lda     TMPH
        sbc     #0

        bcs     DIV3

        pla                     ; no, drop temp value
        pla
        jmp     next

DIV3:   inc     ACL             ; yes

        sta     TMPH            ; remainder = temp
        stx     TMPL
        pla
        sta     AUXH
        pla
        sta     AUXL

next:   dey
        bne     DIV2
        FALL_THROUGH_TO finish

        ;; --------------------------------------------------
        ;; Update `result`/`remainder` in passed param block

finish:
        lda     ACL             ; result
        ldy     #(params::result - params)
        sta     (params_addr),y
        iny
        lda     ACL+1
        sta     (params_addr),y
        iny
        lda     AUXL            ; remainder
        sta     (params_addr),y
        iny
        lda     AUXL+1
        sta     (params_addr),y

        rts
.endproc ; MulDivImpl

;;; ============================================================
;;; ShieldCursor

;;; 8 bytes of params, copied to $92

;;; Scrambles: $80/$81

.proc ShieldCursorImpl
        dec     cursor_shield_count

        bit     cursor_count
        RTS_IF NS

        jsr     ClipRect
        RTS_IF CC

        ;; Convert to rect offset by current port
        jsr     OffsetRect

        ;; Values used to restore cursor (note: not clamped!)
        cursor_col := cursor_restore_data+0
        cursor_y1  := cursor_restore_data+1
        cursor_y2  := cursor_restore_data+2

        ;; --------------------------------------------------
        ;; Y tests

        ;; top row of rect > bottom byte of cursor?
        lda     cursor_y2
        cmp     top
        bcc     outside

        ;; bottom row of rect < top row of cursor?
        lda     cursor_y1
    IF A >= #192
        ;; Underflow via hotspot, so clamp
        lda     #0
    END_IF
        cmp     bottom
        bcs     outside

        ;; --------------------------------------------------
        ;; X tests

        cursor_b1 := $80
        cursor_b2 := $81

        ;; Determine cursor columns
        lda     cursor_col
        sta     cursor_b1
        pha
        clc
        adc     #2              ; cursor save/restore is 3 bytes wide
        sta     cursor_b2
        pla
    IF NEG
        inc     cursor_b1       ; min of 0
    END_IF

        ;; left byte of rect > right byte of cursor?
        ldx     left
        lda     left+1
        jsr     DivMod7
        cmp     cursor_b2
        beq     inside
        bcs     outside

        ;; right byte of rect < left byte of cursor?
        ldx     right
        lda     right+1
        jsr     DivMod7
        cmp     cursor_b1
        bcc     outside

inside:
        SET_BIT7_FLAG cursor_shielded_flag
        jsr     HideCursorImpl

outside:

        ;; Restore `left`/`top`/`right`/`bottom`
        ldx     #2              ; loop over dimensions
    DO
        sub16   left,x, x_offset,x, left,x
        sub16   right,x, x_offset,x, right,x
    WHILE dex : dex : POS

ret:    rts
.endproc ; ShieldCursorImpl

.proc UnshieldCursorImpl
        ret := ShieldCursorImpl::ret

        ;; No-op unless we're unwound all the way
        inc     cursor_shield_count
        bne     ret

        ;; read and clear the flag
        asl     cursor_shielded_flag
        bcc     ret
        jmp     ShowCursorImpl
.endproc ; UnshieldCursorImpl

;;; bit7 set if the cursor was hidden by a `ShieldCursor` call.
cursor_shielded_flag:
        .byte   0

;;; Count of `ShieldCursor` calls, undone by `UnshieldCursor`; if
;;; non-zero then cursor should not be auto-hidden around draws.
;;; NOTE: negative, so can be tested with `BIT`
cursor_shield_count:
        .byte   0

;;; ============================================================

.proc WaitVBLImpl
        php
        sei

        proc_addr := *+1
        jsr     iie_proc

        plp
        rts

;;; --------------------------------------------------
;;; IIe

iie_proc:
:       bit RDVBLBAR            ; wait for end of VBL (if in it)
        bpl     :-
:       bit RDVBLBAR            ; wait for start of next VBL
        bmi     :-

ret:    rts

;;; --------------------------------------------------
;;;IIgs

iigs_proc:
:       bit RDVBLBAR            ; wait for end of VBL (if in it)
        bmi     :-
:       bit RDVBLBAR            ; wait for start of next VBL
        bpl     :-
        rts

;;; --------------------------------------------------
;;; IIc

iic_proc:
        ;; See Apple IIc Tech Note #9: Detecting VBL
        ;; https://web.archive.org/web/2007/http://web.pdx.edu/~heiss/technotes/aiic/tn.aiic.9.html

        ;; "Note that IOUDis must have been turned off by writing to
        ;; $C07F then ENVBL accessed at $C05B in order to poll for
        ;; $C019 on the IIc."

        lda     IOUDISON        ; = RDIOUDIS
        pha                     ; save IOUDIS state
        sta     IOUDISOFF

        lda     RDVBLMSK
        pha                     ; save VBL interrupt state
        sta     ENVBL

        ;; "After reading $C019 once the high bit has been set to flag
        ;; VBL, the high bit remains set. A program polling VBL at
        ;; $C019 would have to access either PTrig at $C070 or
        ;; RdIOUDis at $C07E to reset the high-bit for $C019."

        ;; TODO: Determine if this is necessary; it's possible that the
        ;; `IOUDISON` access above makes this redundant.
        bit     IOUDISON        ; = RDIOUDIS

:       bit     RDVBLBAR        ; poll
        bpl     :-

        pla                     ; restore VBL interrupt state
    IF NC
        sta     DISVBL
    END_IF

        pla                     ; restore IOUDIS state
    IF NS
        sta     IOUDISON
    END_IF
        rts

.endproc ; WaitVBLImpl
vbl_proc_addr := WaitVBLImpl::proc_addr
vbl_iie_proc := WaitVBLImpl::iie_proc
vbl_iigs_proc := WaitVBLImpl::iigs_proc
vbl_iic_proc := WaitVBLImpl::iic_proc
vbl_none_proc := WaitVBLImpl::ret

;;; ============================================================

.endscope ; mgtk

        ;; Room for future expansion
        PAD_TO $8800
