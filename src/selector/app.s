;;; ============================================================
;;; Selector Application
;;;
;;; Compiled as part of selector.s
;;; ============================================================

        BEGINSEG SegmentApp

        .include "../lib/determine_icon_type.inc"

;;; ============================================================
;;; MGTK library

        ASSERT_ADDRESS ::MGTKEntry
        .include "../mgtk/mgtk.s"

;;; ============================================================
;;; Font

        FONT := *
        .incbin .concat("../../out/System.", kBuildLang, ".font")

;;; ============================================================

.scope app

;;; ============================================================

;;; TODO: Move these somewhere more sensible
penXOR:         .byte   MGTK::penXOR
notpencopy:     .byte   MGTK::notpencopy

        .include "../lib/event_params.s"

;;; See docs/Selector_List_Format.md for file format
selector_list   := $B700
.assert selector_list + kSelectorListBufSize <= $BF00, error, "Overlaps ProDOS Global Page"

IO_BUFFER := $1C00

kShortcutRunDeskTop = res_char_button_desktop_shortcut
kShortcutRunProgram = res_char_menu_item_run_a_program_shortcut

;;; ============================================================
;;; Resources

;;; for MenuSelect, HiliteMenu, MenuKey
.params menu_params
menu_id:
        .byte   $00
menu_item:
        .byte   $00

;;; for MenuKey only
which_key:
        .byte   $00
key_mods:
        .byte   $00
.endparams

        ;; Menu bar
        DEFINE_MENU_BAR menu, 3
        DEFINE_MENU_BAR_ITEM 1, str_apple, apple_menu
        DEFINE_MENU_BAR_ITEM 2, str_file, file_menu
        DEFINE_MENU_BAR_ITEM 3, str_startup, startup_menu

        ;; Apple menu
        DEFINE_MENU apple_menu, 5
        DEFINE_MENU_ITEM str_a2desktop
        DEFINE_MENU_SEPARATOR
        DEFINE_MENU_ITEM str_copyright1
        DEFINE_MENU_ITEM str_copyright2
        DEFINE_MENU_ITEM str_copyright3

        ;; File menu
        DEFINE_MENU file_menu, 1
        DEFINE_MENU_ITEM str_run_a_program, res_char_menu_item_run_a_program_shortcut

        ;; Startup menu
        DEFINE_MENU startup_menu, 1

kMenuItemShortcutOffset = 2

mi_x1:  DEFINE_MENU_ITEM str_slot_x1, '0'
mi_x2:  DEFINE_MENU_ITEM str_slot_x2, '0'
mi_x3:  DEFINE_MENU_ITEM str_slot_x3, '0'
mi_x4:  DEFINE_MENU_ITEM str_slot_x4, '0'
mi_x5:  DEFINE_MENU_ITEM str_slot_x5, '0'
mi_x6:  DEFINE_MENU_ITEM str_slot_x6, '0'
mi_x7:  DEFINE_MENU_ITEM str_slot_x7, '0'

str_apple:
        PASCAL_STRING kGlyphSolidApple

str_file:
        PASCAL_STRING res_string_menu_bar_item_file
str_startup:
        PASCAL_STRING res_string_menu_bar_item_startup

str_a2desktop:
        PASCAL_STRING .sprintf(res_string_version_format_long, kDeskTopProductName, ::kDeskTopVersionMajor, ::kDeskTopVersionMinor, kDeskTopVersionSuffix)

str_copyright1:
        PASCAL_STRING res_string_copyright_line1 ; menu item
str_copyright2:
        PASCAL_STRING res_string_copyright_line2 ; menu item
str_copyright3:
        PASCAL_STRING res_string_copyright_line3 ; menu item

str_run_a_program:
        PASCAL_STRING res_string_menu_item_run_a_program


str_slot_x1:
        PASCAL_STRING res_string_menu_item_slot_pattern
str_slot_x2:
        PASCAL_STRING res_string_menu_item_slot_pattern
str_slot_x3:
        PASCAL_STRING res_string_menu_item_slot_pattern
str_slot_x4:
        PASCAL_STRING res_string_menu_item_slot_pattern
str_slot_x5:
        PASCAL_STRING res_string_menu_item_slot_pattern
str_slot_x6:
        PASCAL_STRING res_string_menu_item_slot_pattern
str_slot_x7:
        PASCAL_STRING res_string_menu_item_slot_pattern
        kStrSlotXOffset = res_const_menu_item_slot_pattern_offset1


;;; Slot numbers
slot_table:     .byte   0       ; number of entries

slot_x1:        .byte   0
slot_x2:        .byte   0
slot_x3:        .byte   0
slot_x4:        .byte   0
slot_x5:        .byte   0
slot_x6:        .byte   0
slot_x7:        .byte   0


;;; ============================================================
;;; More Resources

solid_pattern:
        .res    8, $FF

.params getwinport_params
window_id:      .byte   0
a_grafport:     .addr   grafport
.endparams

grafport:       .tag    MGTK::GrafPort

setzp_params:   .byte   MGTK::zp_overwrite ; performance over convenience

.params startdesktop_params
machine:        .byte   $06
subid:          .byte   $EA
op_sys:         .byte   0
slot_num:       .byte   0
use_interrupts: .byte   0
sysfontptr:     .addr   FONT
savearea:       .addr   $800
savesize:       .word   $800
.endparams

desktop_started_flag:
        .byte   0

.params scalemouse_params
x_exponent:     .byte   1       ; MGTK default is x 2:1 and y 1:1
y_exponent:     .byte   0       ; ... doubled on IIc / IIc+
.endparams

.params winfo
        kDialogId = 1
        kWidth = 460
        kHeight = 130
window_id:      .byte   kDialogId
options:        .byte   MGTK::Option::dialog_box
title:          .addr   0
hscroll:        .byte   0
vscroll:        .byte   0
hthumbmax:      .byte   0
hthumbpos:      .byte   0
vthumbmax:      .byte   0
vthumbpos:      .byte   0
status:         .byte   0
reserved:       .byte   0
mincontwidth:   .word   150
mincontheight:  .word   50
maxcontwidth:   .word   500
maxcontheight:  .word   140
port:
        DEFINE_POINT viewloc, (::kScreenWidth - kWidth)/2, (::kScreenHeight - kHeight)/2
mapbits:        .word   MGTK::screen_mapbits
mapwidth:       .byte   MGTK::screen_mapwidth
reserved2:      .byte   $00
        DEFINE_RECT maprect, 0, 0, kWidth, kHeight
pattern:        .res    8, $FF
colormasks:     .byte   MGTK::colormask_and, MGTK::colormask_or
        DEFINE_POINT penloc, 0, 0
penwidth:       .byte   1
penheight:      .byte   1
penmode:        .byte   MGTK::pencopy
textback:       .byte   MGTK::textbg_white
textfont:       .word   FONT
nextwinfo:      .addr   0
        REF_WINFO_MEMBERS
.endparams

        DEFINE_RECT_FRAME rect_frame, winfo::kWidth, winfo::kHeight

        kButtonMarginX = 42
        kButtonLeft = kModalDialogInsetX + kButtonMarginX
        kButtonRight = (winfo::kWidth + 1) - kButtonLeft
        kButtonTop = (winfo::kHeight + 1) - kModalDialogInsetY - kButtonHeight
        DEFINE_BUTTON ok_button,      winfo::kDialogId, res_string_button_ok, kGlyphReturn, kButtonRight - kButtonWidth, kButtonTop
        DEFINE_BUTTON desktop_button, winfo::kDialogId, res_string_button_desktop, res_char_button_desktop_shortcut, kButtonLeft, kButtonTop

pensize_normal: .byte   1, 1
pensize_frame:  .byte   kBorderDX, kBorderDY

        DEFINE_LABEL title, res_string_selector_name, winfo::kWidth / 2, 17, kLabelCentered

        ;; Options control metrics
        kEntryPickerCols = 3
        kEntryPickerRows = 8
        kEntryPickerLeft = (winfo::kWidth - kEntryPickerItemWidth * kEntryPickerCols + 1) / 2
        kEntryPickerTop  = 23
        kEntryPickerItemWidth = 127
        kEntryPickerItemHeight = kListItemHeight
        kEntryPickerTextHOffset = 4
        kEntryPickerTextVOffset = kEntryPickerItemHeight-1

        ;; Frame
        DEFINE_RECT entry_picker_rect, kBorderDX*2 - 1, kEntryPickerTop - 2, winfo::kWidth - kBorderDX*2 + 1, kEntryPickerTop + kEntryPickerRows * kEntryPickerItemHeight + 1

        DEFINE_OPEN_PARAMS open_selector_list_params, str_selector_list, IO_BUFFER
        DEFINE_READWRITE_PARAMS read_selector_list_params, selector_list, kSelectorListBufSize

        .assert * >= MODULE_BOOTSTRAP + kModuleBootstrapSize, error, "overlapping addresses"

        DEFINE_OPEN_PARAMS open_desktop_params, str_desktop, IO_BUFFER
        DEFINE_READWRITE_PARAMS read_desktop_params, MODULE_BOOTSTRAP, kModuleBootstrapSize

str_selector_list:
        PASCAL_STRING kPathnameSelectorList

str_desktop:
        PASCAL_STRING kPathnameDeskTop

        ;; Closes everything
        DEFINE_CLOSE_PARAMS close_desktop_params

        ;; Used for loading overloys
        DEFINE_OPEN_PARAMS open_selector_params, str_selector, $800

str_selector:
        PASCAL_STRING kPathnameSelector

        DEFINE_SET_MARK_PARAMS set_mark_overlay1_params, kOverlayFileDialogOffset
        DEFINE_SET_MARK_PARAMS set_mark_overlay2_params, kOverlayCopyDialogOffset
        DEFINE_READWRITE_PARAMS read_overlay1_params, OVERLAY_ADDR, kOverlayFileDialogLength
        DEFINE_READWRITE_PARAMS read_overlay2_params, OVERLAY_ADDR, kOverlayCopyDialogLength
        DEFINE_CLOSE_PARAMS close_overlay_params

desktop_available_flag:
        .byte   0

        DEFINE_GET_FILE_INFO_PARAMS file_info_params, SELF_MODIFIED

num_primary_run_list_entries:
        .byte   0
num_secondary_run_list_entries:
        .byte   0

invoked_during_boot_flag: ; bit7 set during keyboard checks during boot
        .byte   0

;;; ============================================================
;;; Clock Resources

        .include "../lib/menuclock_res.s"

;;; ============================================================
;;; Supported File Types

.enum IconType
        generic
        binary
        speech
        appleworks_awp
        appleworks_asp
        appleworks_adb
        link
        chip8
        basic
        intbasic
        system
        application
.endenum

str_sys_suffix:                 ; SYS files with .SYSTEM suffix are given "application" icon
        PASCAL_STRING ".SYSTEM"

str_ch8_suffix:                 ; CHIP-8
        PASCAL_STRING ".CH8"

;;; ============================================================
;;; App Initialization

entry:
.scope AppInit
        copy8   #BTK::kButtonStateDisabled, ok_button::state
        jsr     LoadSelectorList
        SET_BIT7_FLAG invoked_during_boot_flag

        ;; Any shortcuts?
        lda     num_secondary_run_list_entries
        ora     num_primary_run_list_entries
    IF ZERO
quick_run_desktop:
        CALL    GetFileInfo, AX=#str_desktop
        bcs     done_keys
        jmp     RunDesktop
    END_IF

        ;; --------------------------------------------------
        ;; Check for key down

        copy8   #0, quick_boot_slot

        lda     KBD
        bpl     done_keys
        sta     KBDSTRB
        and     #CHAR_MASK
        jsr     ToUpperCase
        bit     BUTN0           ; Open Apple?
        bmi     :+
        bit     BUTN1           ; Solid Apple?
        bpl     check_key
:
    IF A BETWEEN #'1', #'7'     ; Apple + 1...7 = boot slot
        and     #%00001111      ; ASCII to number
        sta     quick_boot_slot
        jmp     done_keys
    END_IF

check_key:
        IF A = #kShortcutRunDeskTop GOTO quick_run_desktop ; If key is down, try launching DeskTop

        sec
        sbc     #'1'            ; 1-8 run that selector entry
        bmi     done_keys
        IF A >= num_primary_run_list_entries GOTO done_keys
        sta     invoke_index
        jsr     GetSelectorListEntryAddr

        entry_ptr := $06

        ;; TODO: See if we can skip this and just `InvokeEntry`
        stax    entry_ptr
        ldy     #kSelectorEntryFlagsOffset
        lda     (entry_ptr),y
    IF A <> #kSelectorEntryCopyNever
        jsr     GetCopiedToRAMCardFlag
        beq     done_keys       ; no RAMCard, skip
        CALL    GetEntryCopiedToRAMCardFlag, X=invoke_index
        bpl     done_keys       ; wasn't copied!
    END_IF

        invoke_index := *+1
        lda     #SELF_MODIFIED_BYTE
        jsr     InvokeEntry

        ;; --------------------------------------------------

done_keys:
        sta     KBDSTRB
        CLEAR_BIT7_FLAG invoked_during_boot_flag

        ;; --------------------------------------------------

        jsr     SaveAndAdjustDeviceList
        jsr     DisconnectRAM

        ;; --------------------------------------------------
        ;; Find slots with devices using ProDOS Device ID Bytes
.scope
        slot_ptr := $06         ; pointed at $Cn00

        copy8   #0, slot_ptr
        ldx     #7              ; slot

    DO
        txa
        ora     #$C0            ; hi byte of $Cn00
        sta     slot_ptr+1

        ldy     #$01            ; $Cn01 == $20 ?
        lda     (slot_ptr),y
        CONTINUE_IF A <> #$20

        ldy     #$03            ; $Cn03 == $00 ?
        lda     (slot_ptr),y
        CONTINUE_IF A <> #$00

        ldy     #$05            ; $Cn05 == $03 ?
        lda     (slot_ptr),y
        CONTINUE_IF A <> #$03

        ;; Match! Add to slot_table
        inc     slot_table
        ldy     slot_table
        txa
        sta     slot_table,y

    WHILE dex : NOT_ZERO
.endscope

        ;; --------------------------------------------------
        ;; Set up Startup menu

    IF u8 quick_boot_slot <> #0
        ldy     slot_table
      DO
        IF A = slot_table,y JUMP StartupSlot
      WHILE dey : NOT_ZERO
    END_IF

        copy8   slot_table, startup_menu

    .repeat 7, slot
        lda     .ident(.sprintf("slot_x%d", slot+1))
        ora     #$30            ; number to ASCII digit
        sta     .ident(.sprintf("str_slot_x%d", slot+1)) + kStrSlotXOffset
        sta     .ident(.sprintf("mi_x%d", slot+1)) + kMenuItemShortcutOffset
        sta     .ident(.sprintf("mi_x%d", slot+1)) + kMenuItemShortcutOffset + 1
    .endrepeat

        ;; Copy pattern from settings
        tmp_pattern := $00
        ldx     #DeskTopSettings::pattern + .sizeof(MGTK::Pattern)-1
    DO
        jsr     ReadSetting
        sta     tmp_pattern - DeskTopSettings::pattern,x
    WHILE dex : X <> #AS_BYTE{DeskTopSettings::pattern-1}

        MGTK_CALL MGTK::SetDeskPat, tmp_pattern

        copy8   VERSION, startdesktop_params::machine
        copy8   ZIDBYTE, startdesktop_params::subid

        jsr     ClearDHRToBlack

        MGTK_CALL MGTK::SetZP1, setzp_params
        MGTK_CALL MGTK::StartDeskTop, startdesktop_params
        SET_BIT7_FLAG desktop_started_flag
        jsr     SetRGBMode
        MGTK_CALL MGTK::SetMenu, menu
        jsr     ShowClock
        MGTK_CALL MGTK::FlushEvents

    IF u8 startdesktop_params::slot_num = #0
        CALL    ReadSetting, X=#DeskTopSettings::options
        ora     #DeskTopSettings::kOptionsShowShortcuts
        jsr     WriteSetting
    END_IF

        ;; --------------------------------------------------
        ;; Cursor tracking

        ;; Doubled if option selected
        CALL    ReadSetting, X=#DeskTopSettings::mouse_tracking
    IF NOT_ZERO
        inc     scalemouse_params::x_exponent
        inc     scalemouse_params::y_exponent
    END_IF
        ;; Also doubled if a IIc
    IF u8 ZIDBYTE = #0          ; ZIDBYTE=0 for IIc / IIc+
        inc     scalemouse_params::x_exponent
        inc     scalemouse_params::y_exponent
    END_IF
        MGTK_CALL MGTK::ScaleMouse, scalemouse_params
        ;; --------------------------------------------------

        ;; Is DeskTop available?
        CALL    GetFileInfo, AX=#str_desktop
        ror     desktop_available_flag ; bit7 = C (1=not available)

        ;; --------------------------------------------------
        ;; Open the window

        MGTK_CALL MGTK::OpenWindow, winfo
        jsr     GetPortAndDrawWindow
        copy8   #BTK::kButtonStateDisabled, ok_button::state

        OPTK_CALL OPTK::Draw, op_params

        jmp     EventLoop

quick_boot_slot:
        .byte   0
.endscope ; AppInit

;;; ============================================================
;;; Event Loop

.proc EventLoop
        jsr     SystemTask
        MGTK_CALL MGTK::GetEvent, event_params
        lda     event_params::kind
    IF A = #MGTK::EventKind::button_down
        jsr     HandleButtonDown
        jmp     EventLoop
    END_IF

    IF A = #MGTK::EventKind::key_down
        ;; --------------------------------------------------
        ;; Key Down
      IF bit desktop_available_flag : NC
        lda     event_params::key
        jsr     ToUpperCase
       IF A = #kShortcutRunDeskTop

        BTK_CALL BTK::Flash, desktop_button
retry:  CALL    GetFileInfo, AX=#str_desktop
        IF CS
        CALL    ShowAlert, A=#AlertID::insert_system_disk
        ASSERT_NOT_EQUALS ::kAlertResultCancel, 0
        bne     EventLoop       ; `kAlertResultCancel` = 1
        beq     retry           ; `kAlertResultTryAgain` = 0
        END_IF
        jmp     RunDesktop
       END_IF
      END_IF

        jsr     HandleKey
        jmp     EventLoop
    END_IF

        ;; --------------------------------------------------

    IF A = #MGTK::EventKind::update
        jsr     ClearUpdates
    END_IF

        jmp     EventLoop
.endproc ; EventLoop

;;; ============================================================
;;; Handle update events

CheckAndClearUpdates:
    DO
        MGTK_CALL MGTK::PeekEvent, event_params
        BREAK_IF u8 event_params::kind <> #MGTK::EventKind::update

        MGTK_CALL MGTK::GetEvent, event_params
        FALL_THROUGH_TO ClearUpdates

ClearUpdates:
        REDO_IF u8 event_params::window_id <> #winfo::kDialogId

        MGTK_CALL MGTK::BeginUpdate, beginupdate_params
        REDO_IF NOT_ZERO        ; obscured

        CALL    DrawWindow, C=1 ; is update
        OPTK_CALL OPTK::Update, op_params
        MGTK_CALL MGTK::EndUpdate
    WHILE ZERO                  ; always
        rts

;;; ============================================================
;;; Menu dispatch tables

menu_dispatch_table:
        ;; Apple menu
menu1:  .addr   noop
        .addr   noop
        .addr   noop
        .addr   noop
        .addr   noop
        .addr   noop
        .addr   noop

        ;; File menu
menu2:  .addr   CmdRunAProgram

        ;; Startup menu
menu3:  .addr   CmdStartup
        .addr   CmdStartup
        .addr   CmdStartup
        .addr   CmdStartup
        .addr   CmdStartup
        .addr   CmdStartup
        .addr   CmdStartup

menu_offset_table:
        .byte   menu1 - menu_dispatch_table
        .byte   menu2 - menu_dispatch_table
        .byte   menu3 - menu_dispatch_table

;;; ============================================================

        SelChangeCallback := UpdateOKButton
        DEFINE_OPTION_PICKER op_record, winfo::kDialogId, kEntryPickerLeft, kEntryPickerTop, kEntryPickerRows, kEntryPickerCols, kEntryPickerItemWidth, kEntryPickerItemHeight, kEntryPickerTextHOffset, kEntryPickerTextVOffset, IsEntryCallback, DrawEntryCallback, SelChangeCallback

        DEFINE_OPTION_PICKER_PARAMS op_params, op_record

;;; ============================================================

.proc HandleKey
    IF u8 event_params::modifiers = #0
        IF u8 event_params::key = #CHAR_ESCAPE GOTO menukey

other:  jmp     HandleNonmenuKey
    END_IF

        lda     event_params::key
        jsr     ToUpperCase
        IF A = #CHAR_ESCAPE GOTO menukey
        IF A = #kShortcutRunProgram GOTO menukey
        IF A >= #'9'+1 OR A < #'1' GOTO other

menukey:
        sta     menu_params::which_key
        copy8   event_params::modifiers, menu_params::key_mods
        MGTK_CALL MGTK::MenuKey, menu_params::menu_id
        FALL_THROUGH_TO HandleMenu
.endproc ; HandleKey

;;; ==================================================

.proc HandleMenu
        ldx     menu_params::menu_id
        IF ZERO \
          JUMP EventLoop

        ;; Compute offset into command table - menu offset + item offset
        lda     menu_params::menu_item ; menu item index is 1-based
        asl     a
        clc
        adc     menu_offset_table-1,x ; menu id is also 1-based
        tax
        copy16  menu_dispatch_table-2,x, addr ; 1-based (*2) to 0-based
        jsr     dispatch
        MGTK_CALL MGTK::HiliteMenu, menu_params
        rts

dispatch:
        addr := *+1
        jmp     SELF_MODIFIED
.endproc ; HandleMenu

;;; ============================================================

.proc CmdRunAProgram
        jsr     ClearSelectedIndex

        jsr     SetCursorWatch  ; before loading overlay
    DO
        ;; Load file dialog overlay
        MLI_CALL OPEN, open_selector_params
      IF CS
        CALL    ShowAlert, A=#AlertID::insert_system_disk
        ASSERT_EQUALS ::kAlertResultTryAgain, 0
        REDO_IF ZERO             ; `kAlertResultTryAgain` = 0
        jmp     SetCursorPointer  ; after loading overlay (failure)
      END_IF
    DONE

        lda     open_selector_params::ref_num
        sta     set_mark_overlay1_params::ref_num
        sta     read_overlay1_params::ref_num
        MLI_CALL SET_MARK, set_mark_overlay1_params
        MLI_CALL READ, read_overlay1_params
        MLI_CALL CLOSE, close_overlay_params

        jsr     SetCursorPointer  ; after loading overlay (success)

        ;; Invoke file dialog
        jsr     file_dialog_init
        ;; Returns Z=1 on success, Y,X = path to launch
    IF ZS
      DO
        tya                     ; now A,X = path
        jsr     SaveFileDialogState
        jsr     LaunchPath
        jsr     RestoreFileDialogState
        jsr     file_dialog_loop ; ditto
      WHILE ZS
    END_IF

        rts

.endproc ; CmdRunAProgram

;;; ============================================================

.proc HandleButtonDown
        MGTK_CALL MGTK::FindWindow, findwindow_params
        lda     findwindow_params::which_area
        ASSERT_EQUALS MGTK::Area::desktop, 0
        RTS_IF ZERO

    IF A = #MGTK::Area::menubar
        MGTK_CALL MGTK::MenuSelect, menu_params
        jmp     HandleMenu
    END_IF

        RTS_IF A <> #MGTK::Area::content
        RTS_IF u8 findwindow_params::window_id <> #winfo::kDialogId

        copy8   #winfo::kDialogId, screentowindow_params::window_id
        MGTK_CALL MGTK::ScreenToWindow, screentowindow_params
        MGTK_CALL MGTK::MoveTo, screentowindow_params::window

        ;; OK button?

        MGTK_CALL MGTK::InRect, ok_button::rect
    IF ZC
        BTK_CALL BTK::Track, ok_button
      IF NC                     ; N=0/Z=1 if clicked
          jsr     TryInvokeSelectedIndex
      END_IF
done:   rts
    END_IF

        ;; DeskTop button?
    IF bit desktop_available_flag : NC
        MGTK_CALL MGTK::InRect, desktop_button::rect
      IF NOT_ZERO
        BTK_CALL BTK::Track, desktop_button
        IF NS GOTO done         ; N=0/Z=1 if clicked

       DO
        CALL    GetFileInfo, AX=#str_desktop
        IF CS
        CALL    ShowAlert, A=#AlertID::insert_system_disk
        ASSERT_NOT_EQUALS kAlertResultCancel, 0
        bne     done            ; `kAlertResultCancel` = 1
        REDO_IF ZERO            ; `kAlertResultTryAgain` = 0
        END_IF
        TAIL_CALL RunDesktop
       DONE

      END_IF
    END_IF

        ;; Entry selection?
        COPY_STRUCT screentowindow_params::window, op_params::coords
        OPTK_CALL OPTK::Click, op_params
    IF NC
        jsr     DetectDoubleClick
      IF NC
        BTK_CALL BTK::Flash, ok_button
        TAIL_CALL TryInvokeSelectedIndex
      END_IF
    END_IF

        rts
.endproc ; HandleButtonDown

;;; ============================================================

.proc UpdateOKButton
        lda     #BTK::kButtonStateNormal
    IF bit op_record::selected_index : NS
        lda     #BTK::kButtonStateDisabled
    END_IF

    IF A <> ok_button::state
        sta     ok_button::state
        BTK_CALL BTK::Hilite, ok_button
    END_IF

        rts
.endproc ; UpdateOKButton

;;; ============================================================

noop:   rts

;;; ============================================================

.proc RunDesktop
        jsr     RestoreSystem

        MLI_CALL OPEN, open_desktop_params
        lda     open_desktop_params::ref_num
        sta     read_desktop_params::ref_num
        MLI_CALL READ, read_desktop_params
        MLI_CALL CLOSE, close_desktop_params
        jmp     MODULE_BOOTSTRAP
.endproc ; RunDesktop

;;; ============================================================
;;; Assert: ROM banked in, ALTZP/LC is OFF

.proc RestoreSystem
    IF bit desktop_started_flag : NS
        MGTK_CALL MGTK::StopDeskTop
    END_IF
        jsr     RestoreTextMode
        jsr     ReconnectRAM
        jmp     RestoreDeviceList
.endproc ; RestoreSystem

;;; ============================================================
;;; Disable 80-col firmware, clear and show the text screen.
;;; Assert: ROM is banked in, ALTZP/LC is off

.proc RestoreTextMode
        sta     SET80STORE      ; 80-col firmware expects this
        lda     #0              ; INIT is not used as that briefly
        sta     WNDLFT          ; displays the dirty text page
        sta     WNDTOP
        copy8   #80, WNDWDTH
        copy8   #24, WNDBTM
        jsr     HOME            ; Clear 80-col screen
        sta     TXTSET          ; ... and show it

        CALL    COUT, A=#$95    ; Ctrl-U - disable 80-col firmware
        jsr     INIT            ; reset text window again
        jsr     SETVID          ; after INIT so WNDTOP is set properly
        jsr     SETKBD

        ;; Switch back to color DHR mode
        jsr     SetColorMode
        sta     CLR80VID        ; back off, after `SetColorMode` call
        sta     DHIRESOFF

        rts
.endproc ; RestoreTextMode

;;; ============================================================

.proc HandleNonmenuKey
        lda     event_params::key

        IF A < #$1C GOTO control_char ; Control character?

        ;; --------------------------------------------------

        ;; 1-8 to select entry

        RTS_IF A NOT_BETWEEN #'1', #'8'

        sec
        sbc     #'1'
        RTS_IF A >= num_primary_run_list_entries

        sta     op_params::new_selection
        OPTK_CALL OPTK::SetSelection, op_params
        TAIL_CALL UpdateOKButton

        ;; --------------------------------------------------
        ;; Control characters - return and arrows

        ;; Return ?

control_char:
    IF A = #CHAR_RETURN
        BTK_CALL BTK::Flash, ok_button
        TAIL_CALL TryInvokeSelectedIndex
    END_IF

        ;; --------------------------------------------------
        ;; Arrow keys?

        lda     num_primary_run_list_entries
        ora     num_secondary_run_list_entries
    IF NOT_ZERO
        lda     event_params::key
      IF A IN #CHAR_UP, #CHAR_DOWN, #CHAR_LEFT, #CHAR_RIGHT
        sta     op_params::key
        OPTK_CALL OPTK::Key, op_params
        rts
      END_IF
    END_IF

        rts

.endproc ; HandleNonmenuKey

;;; ============================================================

.proc TryInvokeSelectedIndex
        lda     op_record::selected_index
        RTS_IF NS
        jmp     InvokeEntry
.endproc ; TryInvokeSelectedIndex

;;; ============================================================

.proc LoadSelectorList
        ;; Initialize the counts, in case load fails.
        lda     #0
        sta     selector_list + kSelectorListNumPrimaryRunListOffset
        sta     selector_list + kSelectorListNumSecondaryRunListOffset

        MLI_CALL OPEN, open_selector_list_params
    IF CC
        lda     open_selector_list_params::ref_num
        sta     read_selector_list_params::ref_num
        MLI_CALL READ, read_selector_list_params
        MLI_CALL CLOSE, close_desktop_params
    END_IF

        copy8   selector_list + kSelectorListNumPrimaryRunListOffset, num_primary_run_list_entries
        copy8   selector_list + kSelectorListNumSecondaryRunListOffset, num_secondary_run_list_entries
        rts
.endproc ; LoadSelectorList

;;; ============================================================

.proc LoadOverlayCopyDialog
    DO
        MLI_CALL OPEN, open_selector_params
      IF CC
        lda     open_selector_params::ref_num
        sta     set_mark_overlay2_params::ref_num
        sta     read_overlay2_params::ref_num
        MLI_CALL SET_MARK, set_mark_overlay2_params
        MLI_CALL READ, read_overlay2_params
        MLI_CALL CLOSE, close_overlay_params
        rts
      END_IF

        CALL    ShowAlert, A=#AlertID::insert_system_disk ; `kAlertResultCancel` = 1
        ASSERT_EQUALS ::kAlertResultTryAgain, 0
        REDO_IF ZERO            ; `kAlertResultTryAgain` = 0
    DONE

        rts
.endproc ; LoadOverlayCopyDialog

;;; ============================================================

.proc SetCursorWatch
        MGTK_CALL MGTK::SetCursor, MGTK::SystemCursor::watch
        rts
.endproc ; SetCursorWatch

.proc SetCursorPointer
        MGTK_CALL MGTK::SetCursor, MGTK::SystemCursor::pointer
        rts
.endproc ; SetCursorPointer

;;; ============================================================

.proc SaveAndAdjustDeviceList
        ;; Save original DEVCNT+DEVLST
        .assert DEVLST = DEVCNT+1, error, "DEVCNT must precede DEVLST"
        ldx     DEVCNT
        inx                     ; include DEVCNT itself
    DO
        copy8   DEVCNT,x, backup_devlst,x
    WHILE dex : POS

        ;; Find the startup volume's unit number
        copy8   DEVNUM, target
        jsr     GetCopiedToRAMCardFlag
    IF NS
        CALL    CopyDeskTopOriginalPrefix, AX=#INVOKER_PREFIX
        CALL    GetFileInfo, AX=#INVOKER_PREFIX
      IF CC
        copy8   DEVNUM, target
      END_IF
    END_IF

        ;; Find the device's index in the list
        ldx     #0
    DO
        lda     DEVLST,x
        and     #UNIT_NUM_MASK  ; to compare against DEVNUM
        target := *+1
        cmp     #SELF_MODIFIED_BYTE
        beq     found
    WHILE inx : X < DEVCNT
        bcs     done            ; last one or not found

        ;; Save it
found:  ldy     DEVLST,x

        ;; Move everything up
    DO
        copy8   DEVLST+1,x, DEVLST,x
    WHILE inx : X <> DEVCNT

        ;; Place it at the end
        tya
        sta     DEVLST,x

done:   rts
.endproc ; SaveAndAdjustDeviceList

.proc RestoreDeviceList
        ;; Verify that a backup was done. Note that DEVCNT can be
        ;; zero (since it is num devices - 1) so the high bit is used.
        ldx     backup_devlst   ; the original DEVCNT
        bmi     ret             ; backup was never done

        inx                     ; include DEVCNT itself
    DO
        copy8   backup_devlst,x, DEVCNT,x
    WHILE dex : POS

ret:    rts
.endproc ; RestoreDeviceList

backup_devlst:
        .byte   $FF             ; backup for DEVCNT (w/ high bit set)
        .res    14, 0           ; backup for DEVLST (7 slots * 2 drives)

;;; ============================================================

.proc GetPortAndDrawWindow
        CALL    GetWindowPort, A=#winfo::kDialogId
        FALL_THROUGH_TO DrawWindow, C=0 ; not an update
.endproc ; GetPortAndDrawWindow

;;; Inputs: C set if processing update event, clear otherwise
.proc DrawWindow
        ;; C = is update
        php

        MGTK_CALL MGTK::SetPenMode, notpencopy
        MGTK_CALL MGTK::SetPenSize, pensize_frame
        MGTK_CALL MGTK::FrameRect, rect_frame
        MGTK_CALL MGTK::SetPenSize, pensize_normal

        MGTK_CALL MGTK::MoveTo, title_label_pos
        MGTK_CALL MGTK::DrawStringCentered, title_label_str

        MGTK_CALL MGTK::FrameRect, entry_picker_rect

        plp
    IF CS
        ;; Processing update event
        BTK_CALL BTK::Update, ok_button
      IF bit desktop_available_flag : NC
        BTK_CALL BTK::Update, desktop_button
      END_IF
    ELSE
        ;; Non-update
        BTK_CALL BTK::Draw, ok_button
      IF bit desktop_available_flag : NC
        BTK_CALL BTK::Draw, desktop_button
      END_IF
    END_IF

        rts
.endproc ; DrawWindow

;;; ============================================================
;;; Set the active GrafPort to the selected window's port
;;; Input: A = window id

.proc GetWindowPort
        sta     getwinport_params::window_id
        MGTK_CALL MGTK::GetWinPort, getwinport_params
        MGTK_CALL MGTK::SetPort, grafport
        rts
.endproc ; GetWindowPort

;;; ============================================================
;;; Input: A = Entry number
;;; Output: A,X = Entry address

.proc GetSelectorListEntryAddr
        addr := selector_list + kSelectorListEntriesOffset

        ldx     #0
        stx     hi
        asl     a
        rol     hi
        asl     a
        rol     hi
        asl     a
        rol     hi
        asl     a
        rol     hi
        clc
        adc     #<addr
        tay
        lda     hi
        adc     #>addr
        tax
        tya
        rts

hi:     .byte   0
.endproc ; GetSelectorListEntryAddr

;;; ============================================================

.proc GetSelectorListPathAddr
        addr := selector_list + kSelectorListPathsOffset

        ldx     #0
        stx     hi
        lsr     a
        ror     hi
        lsr     a
        ror     hi
        pha
        lda     hi
        adc     #<addr
        tay
        pla
        adc     #>addr
        tax
        tya
        rts

hi:     .byte   0
.endproc ; GetSelectorListPathAddr

;;; ============================================================
;;; Input: A = entry number
;;; Output: N=0 if valid entry

.proc IsEntryCallback
    IF A < #kSelectorListNumPrimaryRunListEntries
        sec
        sbc     num_primary_run_list_entries ; N=1 if valid
        eor     #$80            ; now N=0 if valid
        rts
    END_IF

        sec
        sbc     #kSelectorListNumPrimaryRunListEntries
        sec
        sbc     num_secondary_run_list_entries ; N=1 if valid
        eor     #$80            ; now N=0 if valid
        rts
.endproc ; IsEntryCallback

;;; ============================================================
;;; Input: A = entry number

.proc DrawEntryCallback
        ;; Prefix - number or just spaces
        pha
    IF A < #kSelectorListNumPrimaryRunListEntries
        ;; Assert: C=0
        adc     #'1'
    ELSE
        lda     #' '
    END_IF
        sta     str_prefix+1
        MGTK_CALL MGTK::DrawString, str_prefix

        ;; Entry name
        pla
        jsr     GetSelectorListEntryAddr
        stax    @addr
        MGTK_CALL MGTK::DrawString, SELF_MODIFIED, @addr
        rts

str_prefix:     PASCAL_STRING "   "

.endproc ; DrawEntryCallback

;;; ============================================================

.proc CmdStartup
        ldy     menu_params::menu_item
        FALL_THROUGH_TO StartupSlot, A=slot_table,y
.endproc ; CmdStartup

;;; Input: A = slot
.proc StartupSlot
        ora     #>$C000         ; compute $Cn00
        sta     @addr+1
        lda     #<$C000
        sta     @addr

        jsr     RestoreSystem

        @addr := * + 1
        jmp     SELF_MODIFIED
.endproc ; StartupSlot

;;; ============================================================

;;; Input: A = index
;;; Does not rely on the UI's selected index as this may predate
;;; the UI display.
.proc InvokeEntryImpl
        ptr := $06

invoke_index:
        .byte   SELF_MODIFIED_BYTE

start:
        sta     invoke_index

        ;; --------------------------------------------------
        ;; Set cursor for duration of operation

    IF bit invoked_during_boot_flag : NC ; skip if there's no UI yet
        jsr     SetCursorWatch  ; before invoking entry
        jsr     rest
        jmp     SetCursorPointer ; after invoking entry
    END_IF
        FALL_THROUGH_TO rest    ; "else"
rest:
        ;; --------------------------------------------------

        jsr     ClearSelectedIndex

        ;; --------------------------------------------------
        ;; Figure out entry path, given entry options and overrides
    IF bit invoked_during_boot_flag : NC
        bit     BUTN0           ; if Open-Apple is down, skip RAMCard copy
        bmi     use_entry_path

        ;; Is there a RAMCard at all?
        jsr     GetCopiedToRAMCardFlag
        beq     use_entry_path  ; no RAMCard, skip
    END_IF

        ;; Look at the entry's flags
        CALL    GetSelectorListEntryAddr, A=invoke_index
        stax    ptr
        ldy     #kSelectorEntryFlagsOffset
        lda     (ptr),y
        ASSERT_EQUALS ::kSelectorEntryCopyOnBoot, 0
        beq     on_boot
        cmp     #kSelectorEntryCopyNever
        beq     use_entry_path  ; not copied

        ;; --------------------------------------------------
        ;; `kSelectorEntryCopyOnUse`
        bit     invoked_during_boot_flag
        bmi     use_ramcard_path ; skip if no UI

        CALL    GetEntryCopiedToRAMCardFlag, X=invoke_index
        bmi     use_ramcard_path ; already copied

        ;; Need to copy to RAMCard
        CALL    GetSelectorListPathAddr, A=invoke_index
        jsr     CopyPathToInvokerPrefix

        jsr     LoadOverlayCopyDialog ; Trashes in-memory selector list
        jsr     ::file_copier::Exec
        pha
        jsr     CheckAndClearUpdates
        pla
    IF NOT_ZERO
        jmp     ClearSelectedIndex ; canceled!
    END_IF

        CALL    SetEntryCopiedToRAMCardFlag, X=invoke_index, A=#$FF
        jmp     use_ramcard_path

        ;; --------------------------------------------------
        ;; `kSelectorEntryCopyOnBoot`
on_boot:
    IF bit invoked_during_boot_flag : NC ; skip if no UI
        CALL    GetEntryCopiedToRAMCardFlag, X=invoke_index
        bpl     use_entry_path  ; wasn't copied!
        FALL_THROUGH_TO use_ramcard_path
    END_IF

        ;; --------------------------------------------------
        ;; Copied to RAMCard - use copied path
use_ramcard_path:
        CALL    ComposeRAMCardEntryPath, A=invoke_index
        jmp     LaunchPath

        ;; --------------------------------------------------
        ;; Not copied to RAMCard - just use entry's path
use_entry_path:
        CALL    GetSelectorListPathAddr, A=invoke_index

        FALL_THROUGH_TO LaunchPath
.endproc ; InvokeEntryImpl
InvokeEntry := InvokeEntryImpl::start

;;; ============================================================
;;; Launch specified path (A,X = path)
.proc LaunchPath
        jsr     CopyPathToInvokerPrefix

        ;; --------------------------------------------------
        ;; Set cursor for duration of operation

    IF bit invoked_during_boot_flag : NC ; skip if there's no UI yet
        jsr     SetCursorWatch  ; before launching path
        jsr     rest
        jmp     SetCursorPointer ; after launching path
    END_IF
        FALL_THROUGH_TO rest    ; "else"
rest:
        ;; --------------------------------------------------

retry:
        CALL    GetFileInfo, AX=#INVOKER_PREFIX
    IF CS

        ;; Not present; maybe show a retry prompt
        tax
      IF bit invoked_during_boot_flag : NC
        txa
        pha
        jsr     ShowAlert
        tax
        pla
        IF A <> #ERR_VOL_NOT_FOUND GOTO fail
        txa
        ASSERT_NOT_EQUALS ::kAlertResultCancel, 0
        bne     fail            ; `kAlertResultCancel` = 1
        beq     retry           ; always
      END_IF

fail:
        jmp     ClearSelectedIndex
    END_IF

        ;; --------------------------------------------------
        ;; Check file type

        ;; Ensure it's a type we can run directly (BIN, SYS, S16)
        ;; or we have an interpreter for it (BAS, INT, AWP, ASP, ADB)
        ;; or a fallback interpreter (BASIS.SYSTEM)

        lda     #0
        sta     INVOKER_INTERPRETER
        sta     INVOKER_BITSY_COMPAT

        jsr    _DetermineIconType

    IF A = #IconType::link
        jsr     ReadLinkFile
        jcs     err
        bcc     retry           ; success - get target file's info
    END_IF

    IF A = #IconType::basic
        CALL    CheckInterpreter, AX=#str_extras_basic
        jcc     check_path
        jsr     CheckBasicSystem ; try relative to launch path
        jeq     check_path

        CALL    ShowAlert, A=#AlertID::basic_system_not_found
        jmp     ClearSelectedIndex
    END_IF

    IF A = #IconType::intbasic
        CALL    CheckInterpreter, AX=#str_extras_intbasic
        bcc     check_path
        jsr     ShowAlert
        jmp     ClearSelectedIndex
    END_IF

    IF A = #IconType::speech
        CALL    CheckInterpreter, AX=#str_extras_tts
        bcc     check_path
        jsr     ShowAlert
        jmp     ClearSelectedIndex
    END_IF

    IF A = #IconType::chip8
        CALL    CheckInterpreter, AX=#str_extras_chip8
        bcc     check_path
        jsr     ShowAlert
        jmp     ClearSelectedIndex
    END_IF

    IF A IN #IconType::appleworks_awp, #IconType::appleworks_asp, #IconType::appleworks_adb
        CALL    CheckInterpreter, AX=#str_extras_awlaunch
        bcc     check_path
        jsr     ShowAlert
        jmp     ClearSelectedIndex
    END_IF

        IF A = #IconType::binary OR A = #IconType::system OR A = #IconType::application GOTO check_path

        jsr     CheckBasisSystem ; Is fallback BASIS.SYSTEM present?
    IF EQ
        SET_BIT7_FLAG INVOKER_BITSY_COMPAT
        bmi     check_path      ; always
    END_IF

        ;; Don't know how to invoke
err:
    IF bit invoked_during_boot_flag : NC
        CALL    ShowAlert, A=#AlertID::selector_unable_to_run
    END_IF
        jmp     ClearSelectedIndex

        ;; --------------------------------------------------
        ;; Check Path

check_path:
        ldy     INVOKER_PREFIX
    DO
        IF u8 INVOKER_PREFIX,y = #'/' GOTO found_slash
    WHILE dey : NOT_ZERO

        CALL    ShowAlert, A=#AlertID::insert_source_disk
        ASSERT_NOT_EQUALS ::kAlertResultCancel, 0
        jne     ClearSelectedIndex ; `kAlertResultCancel` = 1
        jmp     retry

found_slash:
        ;; Split full path at `INVOKER_PREFIX` into prefix and
        ;; filename.
        dey
        tya
        pha
        iny
        ldx     #0
    DO
        iny
        inx
        copy8   INVOKER_PREFIX,y, INVOKER_FILENAME,x
    WHILE Y <> INVOKER_PREFIX

        stx     INVOKER_FILENAME
        pla
        sta     INVOKER_PREFIX
        CALL    UpcaseString, AX=#INVOKER_PREFIX
        CALL    UpcaseString, AX=#INVOKER_FILENAME
        CALL    UpcaseString, AX=#INVOKER_INTERPRETER

        ;; --------------------------------------------------
        ;; Invoke

        jsr     RestoreSystem

        ;; Reset stack
        ldx     #$FF
        txs

        jmp     INVOKER

.proc _DetermineIconType
        ptr_table    := $06
        ptr_filename := $08
        ptr_suffix   := $0A
        ict_record   := $0C

        file_type   := file_info_params::file_type
        aux_type    := file_info_params::aux_type
        blocks_used := file_info_params::blocks_used

        copy16  #icontype_table, ptr_table
        copy16  file_info_params::pathname, ptr_filename

        FALL_THROUGH_TO DetermineIconTypeImpl
        .include "../lib/determine_icon_type.s"

icontype_table:
        .include "../lib/icon_type_records.s"
.endproc ; _DetermineIconType


.endproc ; LaunchPath

;;; ============================================================

.proc ClearSelectedIndex
    IF bit invoked_during_boot_flag : NC
        copy8   #$FF, op_params::new_selection
        OPTK_CALL OPTK::SetSelection, op_params
        jsr     UpdateOKButton
    END_IF
        rts
.endproc ; ClearSelectedIndex

;;; ============================================================

;;; Copy path to INVOKER_PREFIX
;;; Input: A,X = path
;;; Scrambles: $06
.proc CopyPathToInvokerPrefix
        ptr := $06

        stax    ptr
        ldy     #$00
        lda     (ptr),y
        tay
    DO
        copy8   (ptr),y, INVOKER_PREFIX,y
    WHILE dey : POS

        rts
.endproc ; CopyPathToInvokerPrefix

;;; ============================================================

;;; Inputs: `INVOKER_PREFIX` has path to LNK file
;;; Output: C=0, `INVOKER_PREFIX` has target on success
;;;         C=1 on error

.proc ReadLinkFile
        read_buf := $800

        MLI_CALL OPEN, open_params
        bcs     err
        lda     open_params::ref_num
        sta     read_params::ref_num
        sta     close_params::ref_num
        MLI_CALL READ, read_params
        php
        MLI_CALL CLOSE, close_params
        plp
        bcs     err

        IF u8 read_params::trans_count < #kLinkFilePathLengthOffset GOTO err

        ldx     #kCheckHeaderLength-1
    DO
        IF u8 read_buf,x <> check_header,x GOTO err
    WHILE dex : POS

        CALL    CopyPathToInvokerPrefix, AX=#read_buf + kLinkFilePathLengthOffset
        RETURN  C=0

err:    RETURN  C=1

check_header:
        .byte   kLinkFileSig1Value, kLinkFileSig2Value, kLinkFileCurrentVersion
        kCheckHeaderLength = * - check_header

        DEFINE_OPEN_PARAMS open_params, INVOKER_PREFIX, IO_BUFFER
        DEFINE_READWRITE_PARAMS read_params, read_buf, kLinkFileMaxSize
        DEFINE_CLOSE_PARAMS close_params

.endproc ; ReadLinkFile

;;; ============================================================

kBSOffset       = 5             ; Offset of 'x' in BASIx.SYSTEM
str_basix_system:
        PASCAL_STRING "BASIx.SYSTEM"

;;; --------------------------------------------------
;;; Check `INVOKER_PREFIX`'s ancestors to see if the desired interpreter
;;; (BASIC.SYSTEM or BASIS.SYSTEM) is present.
;;; Input: `INVOKER_PREFIX` set to target path
;;; Output: zero if found, non-zero if not found

.proc CheckBasixSystemImpl
        launch_path := INVOKER_PREFIX
        interp_path := INVOKER_INTERPRETER

        ENTRY_POINTS_FOR_A basic, 'C', basis, 'S'
        ;; "BASI?" -> "BASIC", "BASI?" -> "BASIS"
        sta     str_basix_system + kBSOffset

        ;; Start off with `interp_path` = `launch_path`
        ldx     launch_path
        stx     path_length
    DO
        copy8   launch_path,x, interp_path,x
    WHILE dex : POS

        ;; Pop off a path segment.
    DO
        path_length := *+1
        ldx     #SELF_MODIFIED_BYTE
      DO
        IF u8 interp_path,x = #'/' GOTO found_slash
      WHILE dex : NOT_ZERO

no_bs:  copy8   #0, interp_path ; null out the path
        RETURN  A=#$FF          ; non-zero is failure

found_slash:
        cpx     #1
        beq     no_bs
        stx     interp_path
        dex
        stx     path_length

        ;; Append BASI?.SYSTEM to path and check for file.
        ldx     interp_path
        ldy     #0
      DO
        inx
        iny
        copy8   str_basix_system,y, interp_path,x
      WHILE Y <> str_basix_system
        stx     interp_path
        CALL    GetFileInfo, AX=#interp_path
    WHILE CS

        rts                     ; zero is success
.endproc ; CheckBasixSystemImpl
CheckBasisSystem        := CheckBasixSystemImpl::basis
CheckBasicSystem        := CheckBasixSystemImpl::basic

;;; ============================================================

;;; Input: A,X = relative path to interpreter
;;; Output: `INVOKER_INTERPRETER` is abs path, flags have `GET_FILE_INFO` result
.proc CheckInterpreter
        ptr := $06

        stax    $06
        MLI_CALL GET_PREFIX, get_prefix_params
        ldy     #0
        copy8   (ptr),y, len
        ldx     INVOKER_INTERPRETER
    DO
        iny
        inx
        copy8   (ptr),y, INVOKER_INTERPRETER,x
        len := *+1
        cpy     #SELF_MODIFIED_BYTE
    WHILE NE
        stx     INVOKER_INTERPRETER

        TAIL_CALL GetFileInfo, AX=#INVOKER_INTERPRETER

        DEFINE_GET_PREFIX_PARAMS get_prefix_params, INVOKER_INTERPRETER
.endproc ; CheckInterpreter

;;; ============================================================

;;; Call GET_FILE_INFO on path at A,X; results are in `file_info_params`
;;; Output: MLI result (carry/zero flag, etc)
.proc GetFileInfo
        stax    file_info_params::pathname
        MLI_CALL GET_FILE_INFO, file_info_params
        rts
.endproc ; GetFileInfo

;;; ============================================================
;;; Uppercase a string
;;; Input: A,X = Address

.proc UpcaseString
        ptr := $06

        stax    ptr
        ldy     #$00
        lda     (ptr),y
    IF NOT_ZERO
        tay
      DO
        lda     (ptr),y
        jsr     ToUpperCase
        sta     (ptr),y
      WHILE dey : NOT_ZERO
    END_IF
        rts
.endproc ; UpcaseString

;;; ============================================================

str_extras_basic:
        PASCAL_STRING .concat(kFilenameExtrasDir, "/BASIC.system")
str_extras_intbasic:
        PASCAL_STRING .concat(kFilenameExtrasDir, "/IntBASIC.system")
str_extras_awlaunch:
        PASCAL_STRING .concat(kFilenameExtrasDir, "/AWLaunch.system")
str_extras_chip8:
        PASCAL_STRING .concat(kFilenameExtrasDir, "/CHIP8.system")
str_extras_tts:
        PASCAL_STRING .concat(kFilenameExtrasDir, "/TTS.system")

;;; ============================================================

        .include "../lib/uppercase.s"
        .include "../lib/ramcard.s"

;;; ============================================================

.proc ComposeRAMCardEntryPath
        buf := $800

        sta     tmp
        CALL    CopyRAMCardPrefix, AX=#buf

        CALL    GetSelectorListPathAddr, A=tmp

        path_addr := $06

        stax    path_addr
        ldy     #0
        copy8   (path_addr),y, len
        tay
    DO
        BREAK_IF u8 (path_addr),y = #'/'
    WHILE dey : NOT_ZERO

        dey
    DO
        BREAK_IF u8 (path_addr),y = #'/'
    WHILE dey : NOT_ZERO

        dey
        ldx     buf
    DO
        inx
        iny
        copy8   (path_addr),y, buf,x
    WHILE Y <> len

        stx     buf
        RETURN  AX=#buf


tmp:    .byte   0
len:    .byte   0
.endproc ; ComposeRAMCardEntryPath

;;; ============================================================
;;; Show Alert Message
;;; Input: A = AlertID

.proc ShowAlert
        tax
        sta     ALTZPON
        bit     LCBANK1
        bit     LCBANK1
        txa
        jsr     AlertById
        tax
        sta     ALTZPOFF
        bit     ROMIN2
        txa
        rts
.endproc ; ShowAlert

;;; Alert code calls here to yield; swaps memory banks back in
;;; to do things like read the ProDOS clock.
.proc SystemTaskFromLC
        sta     ALTZPOFF
        bit     ROMIN2
        jsr     SystemTask
        sta     ALTZPON
        bit     LCBANK1
        bit     LCBANK1
        rts
.endproc ; SystemTaskFromLC

;;; ============================================================
;;; Called by main and nested event loops to do periodic tasks.
;;; Returns 0 if the periodic tasks were run.

.proc SystemTask

TestInterceptSystemTask:

        kMaxCounter = $E0       ; arbitrary

        inc     loop_counter
        inc     loop_counter
    IF u8 loop_counter >= #kMaxCounter
        copy8   #0, loop_counter

        jsr     ShowClock
        jsr     ResetIIgsRGB    ; in case it was reset by control panel
    END_IF

        RETURN  A=loop_counter

loop_counter:
        .byte   0
.endproc ; SystemTask

;;; ============================================================

        .include "../lib/menuclock.s"
        .include "../lib/datetime.s"
        .include "../lib/doubleclick.s"

        .include "../lib/speed.s"
        .include "../lib/bell.s"
        .include "../lib/clear_dhr.s"
        saved_ram_buffer := $1C00
        .include "../lib/disconnect_ram.s"
        .include "../lib/reconnect_ram.s"
        .include "../lib/readwrite_settings.s"
        .include "../lib/monocolor.s"

        ADJUSTCASE_BLOCK_BUFFER := $1C00
        .include "../lib/adjustfilecase.s"

        ;; TODO: Move these out of the `app` scope
        .include "../toolkits/btk.s"
        BTKEntry := btk::BTKEntry

        .include "../toolkits/lbtk.s"
        LBTKEntry := lbtk::LBTKEntry

        .include "../toolkits/optk.s"
        OPTKEntry := optk::OPTKEntry

;;; ============================================================

.endscope ; app

        ENDSEG SegmentApp
        ASSERT_ADDRESS OVERLAY_ADDR
