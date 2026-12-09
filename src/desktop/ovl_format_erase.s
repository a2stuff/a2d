;;; ============================================================
;;; Overlay for Format/Erase
;;;
;;; Compiled as part of desktop.s
;;; ============================================================

        BEGINSEG OverlayFormatErase

.scope FormatEraseOverlay

;;; Memory Map
;;; ...
;;; $1E00 - $1FFF - unused/preserved
;;; $1C00 - $1DFF - `read_buffer` (for checking target format)
;;; $1A00 - $1BFF - `block_buffer` (for writing)
;;; $0800 - $19FF - overlay code (not all used though)
;;; ...

        MLIEntry := main::MLIRelayImpl
        MGTKEntry := MGTKRelayImpl
        LETKEntry := LETKRelayImpl
        BTKEntry := BTKRelayImpl
        OPTKEntry := OPTKRelayImpl

        block_buffer := $1A00
        read_buffer := $1C00

        ovl_string_buf := path_buf0

        kDefaultFloppyBlocks = 280

;;; ============================================================

        ;; This must be page-aligned.
        .include "../lib/formatdiskii.s"

;;; ============================================================

;;; A = operation (Format/Erase); X = unit num (or 0)
Exec:
        IF A = #FormatEraseAction::format \
          JUMP FormatDisk
        jmp     EraseDisk

;;; ============================================================

has_input_field_flag:   ; bit7 set when prompting for name
        .byte   0
has_device_picker_flag: ; bit7 set when prompt is showing device picker
        .byte   0

;;; ============================================================
;;; Show the device prompt, name prompt, and confirmation.
;;; Input: C=operation flag, 1=erase, 0=format
;;;        X=unit num, or 0 to prompt for device
;;; Output: C=0, A=unit_num on success, C=1 if canceled.

.proc PromptForDeviceAndName
        ror     erase_flag      ; C into bit7
        stx     unit_num

        ;; --------------------------------------------------
        ;; Open dialog, draw title

        CLEAR_BIT7_FLAG has_input_field_flag
        CLEAR_BIT7_FLAG has_device_picker_flag
        CALL    main::OpenPromptDialog, A=#kPromptButtonsOKCancel
        jsr     main::SetPortForPromptDialog

        MGTK_CALL MGTK::MoveTo, prompt_dialog_title_pos
    IF bit erase_flag : NS
        MGTK_CALL MGTK::DrawStringCentered, aux::label_erase_disk
    ELSE
        MGTK_CALL MGTK::DrawStringCentered, aux::label_format_disk
    END_IF

        ;; --------------------------------------------------
        ;; Prompt for device

    IF u8 unit_num = #0
        MGTK_CALL MGTK::MoveTo, vol_picker_select_pos
      IF bit erase_flag : NS
        MGTK_CALL MGTK::DrawStringForward, aux::str_select_erase
      ELSE
        MGTK_CALL MGTK::DrawStringForward, aux::str_select_format
      END_IF

        jsr     main::SetPenModeNotCopy
        MGTK_CALL MGTK::FrameRect, vol_picker_rect

        copy8   #$FF, vol_picker_record::selected_index
        copy16  #DevicePickerHandleClick, DialogClickHandlerHook
        copy16  #DevicePickerHandleKey, DialogKeyHandlerHook
        SET_BIT7_FLAG has_device_picker_flag

        OPTK_CALL OPTK::Draw, vol_picker_params
        jsr     UpdateOKButton

      DO
        jsr     DialogEventLoop
      WHILE NS                  ; not done
        jne     cancel          ; cancel

        jsr     GetSelectedUnitNum
        sta     unit_num

        jsr     SetPortAndClear
    END_IF

        ;; --------------------------------------------------
        ;; Prompt for name
.scope

        CLEAR_BIT7_FLAG has_device_picker_flag
        copy16  #NamePromptHandleClick, DialogClickHandlerHook
        copy16  #NamePromptHandleKey, DialogKeyHandlerHook
        SET_BIT7_FLAG has_input_field_flag

        ;; Find `DEVLST` index of selected/specified device
        ldx     #AS_BYTE{-1}
    DO
        inx
        lda     DEVLST,x
        and     #UNIT_NUM_MASK
    WHILE A <> unit_num
        ;; Assert: unit is in `DEVLST`

        txa
        CALL    PrepDeviceNameForIndex, C=0 ; plain

        CALL    main::DrawDialogLabel, Y=#2, AX=#aux::str_location
        MGTK_CALL MGTK::DrawStringForward, text_buffer2

        CALL    main::DrawDialogLabel, Y=#4, AX=#aux::str_new_volume
        jsr     main::SetPenModeNotCopy
        MGTK_CALL MGTK::FrameRect, name_input_rect

        LETK_CALL LETK::Init, prompt_le_params
        LETK_CALL LETK::Activate, prompt_le_params
        jsr     UpdateOKButton

loop2:
        jsr     DialogEventLoop
        bmi     loop2           ; not done
        bne     cancel          ; cancel

        jsr     main::SetCursorPointer ; after volume name prompt (might be I-beam)

        ;; Check for conflicting name
        CALL    CheckConflictingVolumeName, XY=#text_input_buf, A=unit_num
    IF CS
        CALL    ShowAlert, A=#ERR_DUPLICATE_FILENAME
        jmp     loop2
    END_IF
.endscope

        ;; --------------------------------------------------
        ;; Confirm operation
.scope
        COPY_STRING text_input_buf, main::filename_buf

        jsr     SetPortAndClear
        MGTK_CALL MGTK::PaintRect, aux::clear_dialog_buttons_rect

        CALL    GetVolName, A=unit_num ; populates `ovl_string_buf`

        push16  #ovl_string_buf
        FORMAT_MESSAGE 1, aux::str_confirm_erase_format
        CALL    ShowAlertParams, Y=#AlertButtonOptions::OKCancel, AX=#text_input_buf
        IF A <> #kAlertResultOK GOTO cancel
.endscope

        ;; Confirmed!
        unit_num := *+1
        lda     #SELF_MODIFIED_BYTE
        RETURN  C=0

cancel:
        RETURN  C=1

;;; High bit set if erase, otherwise format.
erase_flag:
        .byte   0
.endproc ; PromptForDeviceAndName

;;; ============================================================

.proc DialogEventLoop
    IF bit has_input_field_flag : NS
        LETK_CALL LETK::Idle, prompt_le_params
    END_IF

        jsr     main::SystemTask
        jsr     main::GetNextEvent

        IF A = #MGTK::EventKind::button_down \
          GOTO _ClickHandler
        IF A = #MGTK::EventKind::key_down \
          JUMP _KeyHandler

        ;; Does the dialog have an input field?
    IF bit has_input_field_flag : NS AND A = #kEventKindMouseMoved
        ;; Check if mouse is over input field, change cursor appropriately.
        jsr     main::PromptDialogMapCoords
        MGTK_CALL MGTK::InRect, name_input_rect
        ASSERT_EQUALS MGTK::inrect_outside, 0
      IF NOT ZERO
        jsr     main::SetCursorIBeam  ; over prompt line edit
      ELSE
        jsr     main::SetCursorPointer ; not over prompt line edit
      END_IF
    END_IF

        jmp     DialogEventLoop

;;; Click handler for prompt dialog

.proc _ClickHandler
        MGTK_CALL MGTK::FindWindow, findwindow_params
        IF u8 findwindow_params::window_id <> #winfo_prompt_dialog::kWindowId OR \
           u8 findwindow_params::which_area <> #MGTK::Area::content \
          RETURN A=#$FF

        jsr     main::PromptDialogMapCoords

        MGTK_CALL MGTK::InRect, ok_button::rect
    IF NOT_ZERO
        BTK_CALL BTK::Track, ok_button ; N=0/Z=1 if clicked
        IF NC THEN \
          lda #main::PromptResult::ok
        rts
    END_IF

        MGTK_CALL MGTK::InRect, cancel_button::rect
    IF NOT_ZERO
        BTK_CALL BTK::Track, cancel_button ; N=0/Z=1 if clicked
        IF NC THEN \
          lda #main::PromptResult::cancel
        rts
    END_IF

        lda     #$FF            ; in case handler is just RTS
        jmp     (DialogClickHandlerHook)

.endproc ; _ClickHandler

;;; Key handler for prompt dialog

.proc _KeyHandler
    IF u8 event_params::modifiers = #0
        ;; No modifiers
        lda     event_params::key

        IF A = #CHAR_RETURN \
          GOTO _HandleKeyOK

        IF A = #CHAR_ESCAPE \
          GOTO _HandleKeyCancel
    END_IF

        jsr     KeyHookRelay
        RETURN  A=#$FF

        ;; --------------------------------------------------

KeyHookRelay:
        jmp     (DialogKeyHandlerHook)

.proc _HandleKeyOK
        BTK_CALL BTK::Flash, ok_button
        IF NS \
          RETURN A=#$FF          ; ignore

        RETURN  A=#main::PromptResult::ok
.endproc ; _HandleKeyOK

.proc _HandleKeyCancel
        BTK_CALL BTK::Flash, cancel_button
        RETURN  A=#main::PromptResult::cancel
.endproc ; _HandleKeyCancel

.endproc ; _KeyHandler

.endproc ; DialogEventLoop

;;; NOTE: These are referenced by indirect JMP and *must not*
;;; cross page boundaries.
PAD_IF_NEEDED_TO_AVOID_PAGE_BOUNDARY
DialogClickHandlerHook:
        .addr   SELF_MODIFIED

PAD_IF_NEEDED_TO_AVOID_PAGE_BOUNDARY
DialogKeyHandlerHook:
        .addr   SELF_MODIFIED

;;; ============================================================

;;; Callback on click if not on OK/Cancel button.
;;; Output: N clear if choice committed (i.e. double-click), set otherwise.
.proc NamePromptHandleClick
        ;; Was click inside text box?
        MGTK_CALL MGTK::InRect, name_input_rect
    IF NOT_ZERO
        COPY_STRUCT screentowindow_params::window, prompt_le_params::coords
        LETK_CALL LETK::Click, prompt_le_params
    END_IF

        ;; N is result flag
        RETURN  A=#$FF
.endproc ; NamePromptHandleClick

;;; ============================================================

;;; Callback on keypress if not OK/Cancel button.
;;; Return value is ignored.
.proc NamePromptHandleKey
        lda     event_params::key
        sta     prompt_le_params::key
        ldx     event_params::modifiers
        stx     prompt_le_params::modifiers

    IF NOT ZERO
        ;; Modifiers
        LETK_CALL LETK::Key, prompt_le_params
    ELSE
        ;; No modifiers
        jsr     main::IsControlChar ; pass through control characters
        bcc     allow
        CALL    main::IsFilenameChar, Y=prompt_line_edit_rec+LETK::LineEditRecord::caret_pos
      IF CC
allow:  LETK_CALL LETK::Key, prompt_le_params
      END_IF
    END_IF

        ;; return value is ignored
        TAIL_CALL UpdateOKButton
.endproc ; NamePromptHandleKey

;;; ============================================================

.proc UpdateOKButton
    IF bit has_device_picker_flag : NS
        ;; OK enabled if there is a valid selection
        lda     vol_picker_record::selected_index ; high bit set if not valid
        ASSERT_EQUALS BTK::kButtonStateDisabled, $80
        and     #$80
        jmp     set_state
    END_IF

    IF bit     has_input_field_flag : NS
        ;; OK enabled if field is not empty
        lda     #BTK::kButtonStateNormal
        ldx     text_input_buf
      IF ZERO
        lda     #BTK::kButtonStateDisabled
      END_IF

set_state:
      IF A <> ok_button::state
        sta     ok_button::state
        BTK_CALL BTK::Hilite, ok_button
      END_IF
    END_IF

        rts
.endproc ; UpdateOKButton

;;; ============================================================
;;; Format Disk

.proc FormatDisk
        CALL    PromptForDeviceAndName, C=0 ; C=0 = format
        bcs     finish
        sta     unit_num

        ;; --------------------------------------------------
        ;; Proceed with format
retry:
        jsr     SetPortAndClear
        CALL    main::DrawDialogLabel, Y=#1, AX=#aux::str_formatting
        CALL    main::DrawDialogLabel, Y=#7, AX=#aux::str_tip_prodos
        jsr     main::SetCursorWatch ; before format

        unit_num := *+1
        lda     #SELF_MODIFIED_BYTE
        jsr     CheckSupportsFormat
        and     #$FF
        bne     l9
        CALL    FormatUnit, A=unit_num
        bcs     l12
l9:
        TAIL_CALL ::FormatEraseOverlay::EraseDisk::EP2, A=unit_num ; (re)sets cursor

l12:    pha
        jsr     main::SetCursorPointer ; after format
        pla
    IF A = #ERR_WRITE_PROTECTED

        jsr     ShowAlert       ; `ERR_WRITE_PROTECTED`
        ASSERT_NOT_EQUALS ::kAlertResultCancel, 0
        bne     finish          ; `kAlertResultCancel` = 1
        beq     retry           ; `kAlertResultTryAgain` = 0
    END_IF

        CALL    ShowAlertParams, Y=#AlertButtonOptions::TryAgainCancel, AX=#aux::str_formatting_error
        IF A <> #kAlertResultCancel GOTO retry

finish:
        pha
        jsr     main::ClosePromptDialog
        ldx     unit_num
        pla
        rts
.endproc ; FormatDisk

;;; ============================================================
;;; Erase Disk

.proc EraseDisk
        CALL    PromptForDeviceAndName, C=1 ; C=1 = erase
        bcs     finish

;;; Entry point used after `FormatDisk`
EP2:
        sta     unit_num

        ;; --------------------------------------------------
        ;; Proceed with erase
retry:
        jsr     SetPortAndClear
        CALL    main::DrawDialogLabel, Y=#1, AX=#aux::str_erasing
        CALL    main::DrawDialogLabel, Y=#7, AX=#aux::str_tip_prodos
        jsr     main::SetCursorWatch ; before writing header

        unit_num := *+1
        lda     #SELF_MODIFIED_BYTE
        CALL    WriteHeaderBlocks, XY=#main::filename_buf
        pha
        jsr     main::SetCursorPointer ; after writing header
        pla
    IF ZERO
        lda     #$00
        beq     finish          ; always
    END_IF

    IF A = #ERR_WRITE_PROTECTED

        jsr     ShowAlert       ; `ERR_WRITE_PROTECTED`
        ASSERT_NOT_EQUALS ::kAlertResultCancel, 0
        bne     finish          ; `kAlertResultCancel` = 1
        beq     retry           ; `kAlertResultTryAgain` = 0
    END_IF

        CALL    ShowAlertParams, Y=#AlertButtonOptions::TryAgainCancel, AX=#aux::str_erasing_error
        IF A <> #kAlertResultCancel GOTO retry

finish:
        pha
        jsr     main::ClosePromptDialog
        ldx     unit_num
        pla
        rts
.endproc ; EraseDisk

;;; ============================================================

.proc SetPortAndClear
        jsr     main::SetPortForPromptDialog
        MGTK_CALL MGTK::PaintRect, aux::clear_dialog_labels_rect
        rts
.endproc ; SetPortAndClear

;;; ============================================================

;;; Callback on click if not on OK/Cancel button.
;;; Output: N clear if choice committed (never), set otherwise (always).
.proc DevicePickerHandleClick
        COPY_STRUCT screentowindow_params::window, vol_picker_params::coords
        OPTK_CALL OPTK::Click, vol_picker_params
    IF NC
        jsr     DetectDoubleClick
      IF NC
        BTK_CALL BTK::Flash, ok_button
      END_IF
    END_IF

        ;; N is result flag
        rts
.endproc ; DevicePickerHandleClick

;;; ============================================================

;;; Callback on keypress if not OK/Cancel button.
;;; Return value is ignored.
.proc DevicePickerHandleKey
    IF A IN #CHAR_UP, #CHAR_DOWN, #CHAR_LEFT, #CHAR_RIGHT
        sta     vol_picker_params::key
        OPTK_CALL OPTK::Key, vol_picker_params
    END_IF

        ;; return value is ignored
        rts
.endproc ; DevicePickerHandleKey

;;; ============================================================

;;; Input: A = index
;;; Output: N=0 if valid entry
.proc IsEntryCallback
        cmp     DEVCNT          ; num volumes - 1
        beq     yes             ; TODO: `BGT` ?
        bcs     no
yes:    RETURN  A=#$00
no:     RETURN  A=#$80
.endproc ; IsEntryCallback

.proc DrawEntryCallback
        ;; Reverse order, so boot volume is first
        sta     index
        lda     DEVCNT
        sec
        index := *+1
        sbc     #SELF_MODIFIED_BYTE

        CALL    PrepDeviceNameForIndex, C=1 ; ellipsify
        MGTK_CALL MGTK::DrawString, text_buffer2
        rts
.endproc ; DrawEntryCallback

.proc SelChangeCallback
        jmp     UpdateOKButton
.endproc ; SelChangeCallback

;;; ============================================================

;;; Input: A = index in `DEVLST`, C=1 to ellipsify long names
.proc PrepDeviceNameForIndex
        buf := text_buffer2
        ptr := $06

        php                     ; save C

        ;; Look up device name in table
        asl     a
        tay
        copy16  device_name_table,y, ptr
        CALL    main::CopyPtr1ToBuf, AX=#buf

        plp                     ; C=1 to ellipsify
    IF CS

        ;; Check the length; shrink until it fits
PARAM_BLOCK string_width_params, $06
str     .addr
width   .word
END_PARAM_BLOCK

        copy16  #buf, string_width_params::str
      DO
        MGTK_CALL MGTK::StringWidth, string_width_params
        BREAK_IF u16 string_width_params::width < #kVolPickerItemWidth
        ;; Shrink by one character, replace last 3 with "..."
        dec     buf
        ldy     buf
        lda     #'.'
        ldx     #3
       DO
        sta     buf,y
        dey
        dex
       WHILE NOT ZERO
      WHILE NOT POS               ; always
    END_IF
        rts
.endproc ; PrepDeviceNameForIndex

;;; ============================================================
;;; Gets the selected unit number from `DEVLST`
;;; Output: A = unit number (with low nibble intact)
;;; Assert: `vol_picker_record::selected_index` is valid (i.e. not $FF)

.proc GetSelectedUnitNum
        ;; Reverse order, so boot volume is first
        lda     DEVCNT
        sec
        sbc     vol_picker_record::selected_index
        tax
        lda     DEVLST,x
        and     #UNIT_NUM_MASK
        rts
.endproc ; GetSelectedUnitNum

;;; ============================================================
;;; Inputs: A = unit number (no need to mask off low nibble), X,Y = name
;;; Outputs: C=1 if there's a duplicate, C=0 otherwise

.proc CheckConflictingVolumeName
        ptr := $06
        stxy    ptr
        sta     unit_num

        ;; Copy name, prepending '/'
        ldy     #0
        lda     (ptr),y
        tay
    DO
        copy8   (ptr),y, path+1,y
    WHILE dey : POS
        clc
        adc     #1
        sta     path
        copy8   #'/', path+1

        MLI_CALL GET_FILE_INFO, get_file_info_params
    IF CC
        ;; A volume with that name exists... but is it the one
        ;; we're about to format/erase?
        lda     DEVNUM
        unit_num := *+1
        cmp     #SELF_MODIFIED_BYTE
      IF NE
        ;; Not the same device, so a match. Return C=1
        RETURN  C=1
      END_IF
    END_IF

        ;; No match we care about, so return C=0.
        RETURN  C=0
.endproc ; CheckConflictingVolumeName

;;; ============================================================

        ;; Used to get current volume name (if a ProDOS volume)
        DEFINE_ON_LINE_PARAMS on_line_params,, on_line_buffer

        DEFINE_READWRITE_BLOCK_PARAMS read_block_params, read_buffer, 0
        DEFINE_READWRITE_BLOCK_PARAMS write_block_params, prodos_loader_blocks, 0

        ;; Used to check for existing volume with same name
        DEFINE_GET_FILE_INFO_PARAMS get_file_info_params, path

on_line_buffer:
path:
        .res    17,0            ; length + '/' + 15-char name

;;; ============================================================
;;; Format disk
;;; Input: A = unit number

.proc FormatUnit
        sta     unit_number

        sta     ALTZPOFF        ; Main ZP/LCBANKs
        jsr     format
        sta     ALTZPON         ; Aux ZP/LCBANKs
        rts

format:
        jsr     main::IsDiskII  ; returns Z=1 if yes
    IF ZS
        ;; Format as Disk II
        TAIL_CALL FormatDiskII, A=unit_number
    END_IF

        ;; Format using driver
        CALL    main::DeviceDriverAddress, A=unit_number
        stax    $06

        copy8   #DRIVER_COMMAND_FORMAT, DRIVER_COMMAND
        unit_number := *+1
        lda     #SELF_MODIFIED_BYTE
        sta     DRIVER_UNIT_NUMBER

        jmp     ($06)
.endproc ; FormatUnit

;;; ============================================================
;;; Check if the device supports formatting
;;; Input: A = unit number (with low nibble intact)
;;; Output: A=0/Z=1/N=0 if yes, A=$FF/Z=0/N=1 if no
;;; Returns yes for Disk II because we have the code for that.

.proc CheckSupportsFormat
        sta     unit_num

        jsr     main::IsDiskII  ; returns Z=1 if yes
    IF ZC
        ;; Check if the driver is firmware ($CnXX).
        CALL    main::DeviceDriverAddress, A=unit_num ; Z=1 if firmware
        bne     no              ; not firmware, assume can't format

        ;; Check the firmware status byte
        stx     addr+1          ; X=$Cn; self-modify address below
        addr := *+1
        lda     $C0FE           ; $CnFE, high byte is self-modified above
        and     #%00001000      ; Bit 3 = Supports format
      IF ZERO

no:     RETURN  A=#$FF          ; no, does not support format
      END_IF
    END_IF

        RETURN  A=#$00          ; yes, supports format

unit_num:
        .byte   0
.endproc ; CheckSupportsFormat

;;; ============================================================
;;; Write the loader, volume directory, and volume bitmap
;;; Inputs: A = unit number, X,Y = volume name

.proc WriteHeaderBlocks
        ptr := $06
        sta     unit_num
        sta     write_block_params::unit_num
        stxy    ptr

        ;; Copy name into volume directory key block data
        CALL    main::CopyPtr1ToBuf, AX=#vol_name_buf

        CALL    ReadSetting, X=#DeskTopSettings::options
        and     #DeskTopSettings::kOptionsSetCaseBits
    IF ZERO
        ldax    #0
    ELSE
        CALL    main::CalculateCaseBits, AX=ptr
    END_IF
        stax    case_bits

        CALL    main::UpcaseString, AX=#vol_name_buf

        ;; --------------------------------------------------
        ;; Get the block count for the device

        ;; Check if it's a Disk II
        CALL    main::IsDiskII, A=unit_num ; returns Z=1 if yes
    IF ZC
        ;; Not Disk II - use the driver.
        CALL    main::DeviceDriverAddress, A=unit_num
        stax    @driver

        sta     ALTZPOFF        ; Main ZP/LCBANKs

        copy8   #DRIVER_COMMAND_STATUS, DRIVER_COMMAND
        copy8   unit_num, DRIVER_UNIT_NUMBER
        copy16  #0, DRIVER_BLOCK_NUMBER

        @driver := *+1
        jsr     SELF_MODIFIED

        sta     ALTZPON         ; Aux ZP/LCBANKs

        bcc     got_blocks      ; success
        jmp     fail            ; failure
    END_IF

        ldxy    #kDefaultFloppyBlocks
got_blocks:
        stxy    total_blocks

        ;; --------------------------------------------------
        ;; Loader blocks

        ;; Write first block of loader
        copy16  #prodos_loader_blocks, write_block_params::data_buffer
        copy16  #0, write_block_params::block_num
        MLI_CALL WRITE_BLOCK, write_block_params
        jcs     fail2

        ;; Write second block of loader
        inc     write_block_params::block_num     ; next block needs...
        inc     write_block_params::data_buffer+1 ; next $200 of data
        inc     write_block_params::data_buffer+1
        jsr     WriteBlockAndZero

        ;; --------------------------------------------------
        ;; Volume directory key block

        copy16  #block_buffer, write_block_params::data_buffer
        copy8   #3, block_buffer+2 ; block 2, points at 3

        ldy     vol_name_buf    ; volume name
        tya
        ora     #ST_VOLUME_DIRECTORY << 4
        sta     block_buffer + VolumeDirectoryHeader::storage_type_name_length
    DO
        copy8   vol_name_buf,y, block_buffer + VolumeDirectoryHeader::file_name - 1,y
    WHILE dey : NOT_ZERO

        ldy     #kNumKeyBlockHeaderBytes-1 ; other header bytes
    DO
        copy8   key_block_header_bytes,y, block_buffer+kKeyBlockHeaderOffset,y
    WHILE dey : POS

        MLI_CALL GET_TIME       ; Apply timestamp
        ldy     #3
    DO
        copy8   DATELO,y, block_buffer + VolumeDirectoryHeader::creation_date,y
    WHILE dey : POS

        copy16  case_bits, block_buffer + VolumeDirectoryHeader::case_bits

        jsr     WriteBlockAndZero

        ;; Subsequent volume directory blocks (4 total)
        copy8   #2, block_buffer ; block 3, points at 2 and 4
        copy8   #4, block_buffer+2
        jsr     WriteBlockAndZero

        copy8   #3, block_buffer ; block 4, points at 3 and 5
        copy8   #5, block_buffer+2
        jsr     WriteBlockAndZero

        copy8   #4, block_buffer ; block 4, points back at 4
        jsr     WriteBlockAndZero

        ;; --------------------------------------------------
        ;; Bitmap blocks

        ;; Do a bunch of preliminary math to make building the volume bitmap easier

        lda     total_blocks    ; A lot of the math is affected by off-by-one problems that
        bne     :+              ; vanish if you decrease the blocks by one (go from "how many"
        dec     total_blocks+1  ; to "last block number")
:       dec     total_blocks

        lda     total_blocks    ; Take the remainder of the last block number modulo 8
        and     #$07
        tax                     ; Convert that remainder to a bitmask of "n+1" set high-endian bits
        lda     bitmask,x       ; using a lookup table and store it for later
        sta     last_byte       ; This value will go at the end of the bitmap

        lsr16   total_blocks    ; Divide the last block number by 8 in-place
        lsr16   total_blocks    ; This will become the in-block offset to the last
        lsr16   total_blocks    ; byte shortly

        lda     total_blocks+1  ; Divide the last block number again by 512 (high byte/2) in-register to get
        lsr     a               ; the base number of bitmap blocks needed minus 1
        clc                     ; Finally, add 6 to account for the 6 blocks used by the boot blocks (2)
        adc     #6              ; and volume directory (4) to get the block number of the last VBM block
        sta     lastblock       ; This final result should ONLY fall in the range of 6-21

        lda     total_blocks+1  ; Mask off the last block's "partial" byte count - this is now the offset to the
        and     #$01            ; last byte in the last VBM block. All other blocks get filled with 512 $FF's
        sta     total_blocks+1

        ;; Main loop to build the volume bitmap
    DO

        jsr     _BuildBlock     ; Build a bitmap for the current block

        lda     write_block_params::block_num+1 ; Are we at a block >255?
        bne     fail            ; Then something's gone horribly wrong and we need to stop
        ucmp8   write_block_params::block_num, #6 ; Are we anywhere other than block 6?
        bne     gowrite         ; Then go ahead and write the bitmap block as-is

        ;; Block 6 - Set up the volume bitmap to protect the blocks at the beginning of the volume
        copy8   #$01, block_buffer ; Mark blocks 0-6 in use
        ucmp8   lastblock, #7   ; What's the last block we need to protect?
        bcc     gowrite         ; If it's less than 7, default to always protecting 0-6

        copy8   #$00, block_buffer ; Otherwise (>=7) mark blocks 0-7 as "in use"
        lda     lastblock       ; and check again
      IF A < #15                ; Is it 15 or more? Skip ahead.
        and     #$07            ; Otherwise (7-14) take the low three bits
        tax
        lda     freemask,x      ; convert them to the correct VBM value using a lookup table
        sta     block_buffer+1  ; put it in the bitmap
        bcc     gowrite         ; and write the block
      END_IF

        copy8   #$00, block_buffer+1 ; (>=15) Mark blocks 8-15 as "in use"
        lda     lastblock       ; Then finally
        and     #$07            ; take the low three bits
        tax
        lda     freemask,x      ; convert them to the correct VBM value using a lookup table
        sta     block_buffer+2  ; put it in the bitmap, and fall through to the write

        ;; Call the write/increment/zero routine, and loop back if we're not done
gowrite:
        jsr     WriteBlockAndZero
    WHILE u8 lastblock >= write_block_params::block_num

        ;; Success
        lda     #$00
        sta     $08
        RETURN  C=0

fail:   RETURN  C=1

unit_num:
        .byte   0

;;; Values with "n+1" (1-8) high-endian bits set
bitmask:
        .byte   $80,$C0,$E0,$F0,$F8,$FC,$FE,$FF

;;; Special mask values for setting up block 6 /NOTE OFF-BY-ONE/
freemask:
        .byte   $7F,$3F,$1F,$0F,$07,$03,$01,$FF

;;; Contents of the last byte of the VBM
last_byte:
        .byte   $00

;;; Block number of the last VBM block
lastblock:
        .byte   6

;;; ============================================================
;;; Build a single block of the VBM. These blocks are all filled with
;;; 512 $FF values, except for the last block in the entire VBM, which
;;; gets cleared to $00's following the final byte position.

.proc _BuildBlock
        ldy     #$00
        lda     #$FF
    DO
        sta     block_buffer,y  ; Fill this entire block
        sta     block_buffer+$100,y ; with $FF bytes
    WHILE iny : NOT_ZERO

        ucmp8   write_block_params::block_num, lastblock ; Is this the last block?
        bne     builddone       ; No, then just use the full block of $FF's

        ldy     total_blocks    ; Get the offset to the last byte that needs to be updated
        lda     total_blocks+1
        bne     secondhalf      ; Is it in the first $100 or the second $100?

        lda     last_byte       ; Updating the first half
        sta     block_buffer,y  ; Put the last byte in the right location
        lda     #$00
        iny
        beq     zerosecond      ; Was that the end of the first half?

zerofirst:
        sta     block_buffer,y  ; Clear the remainder of the first half
        iny
        bne     zerofirst
        beq     zerosecond      ; Then go clear ALL of the second half

secondhalf:
        lda     last_byte       ; Updating the second half
        sta     block_buffer+$100,y ; Put the last byte in the right location
        lda     #$00
        iny
        beq     builddone       ; Was that the end of the second half?

zerosecond:
        sta     block_buffer+$100,y ; Clear the remainder of the second half
        iny
        bne     zerosecond

builddone:
        rts                     ; And we're done
.endproc ; _BuildBlock

.endproc ; WriteHeaderBlocks

;;; ============================================================

pop_and_fail:
        pla
        pla
fail2:
        RETURN  C=1

;;; ============================================================

.proc WriteBlockAndZero
        MLI_CALL WRITE_BLOCK, write_block_params
        bcs     pop_and_fail
        jsr     zero_buffers
        inc     write_block_params::block_num
        rts

zero_buffers:
        ldy     #0
        tya
    DO
        sta     block_buffer,y
        sta     block_buffer+$100,y
    WHILE dey : NOT_ZERO
        rts
.endproc ; WriteBlockAndZero

;;; ============================================================

;;; Part of volume directory block at offset $22
;;; $22 = access $C3
;;; $23 = entry_length $27
;;; $24 = entries_per_block $0D
;;; $25 = file_count 0
;;; $27 = bit_map_pointer 6
;;; $29 = total_blocks
kNumKeyBlockHeaderBytes = .sizeof(VolumeDirectoryHeader) - VolumeDirectoryHeader::access
kKeyBlockHeaderOffset = VolumeDirectoryHeader::access
key_block_header_bytes:
        .byte   $C3,$27,$0D
        .word   0
        .word   6
total_blocks:
        .word   kDefaultFloppyBlocks
        ASSERT_TABLE_SIZE key_block_header_bytes, kNumKeyBlockHeaderBytes

vol_name_buf:
        .res    16,0

case_bits:
        .word   0

;;; ============================================================
;;; ProDOS Loader
;;; ============================================================

prodos_loader_blocks:
        .incbin "../inc/pdload.dat"
        .assert * - prodos_loader_blocks = $400, error, "Bad data"

;;; ============================================================

;;; Note that code from around this point is overwritten when
;;; `block_buffer` is used, so only place routines not used after
;;; writing starts are placed here. The overlay will be reloaded
;;; for subsequent format/erase operations.

;;; ============================================================
;;; Get a volume name for a non-ProDOS disk given a unit number.
;;; Input: A = unit number
;;; Output: `ovl_string_buf` is populated.

.proc GetNonProDOSVolName
        kPascalSig1  = $E0
        kPascalSig2a = $70
        kPascalSig2b = $60
        kDOS33Sig1   = $A5
        kDOS33Sig2   = $27

        ;; Read block 0
        sta     read_block_params::unit_num
        copy16  #0, read_block_params::block_num
        MLI_CALL READ_BLOCK, read_block_params
    IF CC
      IF u8 read_buffer + 1 <> #kPascalSig1 ; DOS 3.3?
        jmp     maybe_dos       ; Maybe...
      END_IF

        IF lda read_buffer + 2 : A = #kPascalSig2a OR A = #kPascalSig2b GOTO pascal
        FALL_THROUGH_TO unknown
    END_IF

        ;; Unknown, just use slot and drive
unknown:
        CALL    _GetSlotNum, A=read_block_params::unit_num
        phax

        CALL    _GetDriveNum, A=read_block_params::unit_num
        phax

        FORMAT_MESSAGE 2, the_disk_in_slot_format
        COPY_STRING text_input_buf, ovl_string_buf
        rts

        ;; Pascal
pascal: CALL    pascal_disk, AX=#ovl_string_buf
        jmp     EnquoteStringBuf

        ;; Maybe DOS 3.3, not sure yet...
maybe_dos:
        IF A <> #kDOS33Sig1 OR u8 read_buffer + 2 <> #kDOS33Sig2 GOTO unknown

        ;; DOS 3.3, use slot and drive
        CALL    _GetSlotNum, A=read_block_params::unit_num
        phax

        CALL    _GetDriveNum, A=read_block_params::unit_num
        phax

        FORMAT_MESSAGE 2, the_dos_33_disk_format
        COPY_STRING text_input_buf, ovl_string_buf
        rts

;;; Returns slot number in A,X
.proc _GetSlotNum
        ldx     #0              ; hi
        and     #$70
        lsr     a
        lsr     a
        lsr     a
        lsr     a               ; lo
        rts
.endproc ; _GetSlotNum

;;; Returns the drive number in A,X
.proc _GetDriveNum
        ldx     #0              ; hi
        asl     a               ; drive bit into C
        txa
        adc     #1              ; lo
        rts
.endproc ; _GetDriveNum

;;; Handle Pascal disk - name suffixed with ':'
pascal_disk:
        copy16  #kVolumeDirKeyBlock, read_block_params::block_num
        MLI_CALL READ_BLOCK, read_block_params
    IF CS
        ;; Pascal disk, empty name - use " :" (weird, but okay?)
        copy8   #2, ovl_string_buf
        copy8   #' ', ovl_string_buf+1
        copy8   #':', ovl_string_buf+2
        rts
    END_IF

        ;; Pascal disk, use name
        lda     read_buffer + 6
        tax
    DO
        copy8   read_buffer + 6,x, ovl_string_buf,x
    WHILE dex : POS
        inc     ovl_string_buf
        ldx     ovl_string_buf
        copy8   #':', ovl_string_buf,x
        rts
.endproc ; GetNonProDOSVolName

;;; ============================================================
;;; Get a volume name, for ProDOS or non-ProDOS disk.
;;; Input: A = unit number
;;; Output: `ovl_string_buf` is populated

.proc GetVolName
        sta     on_line_params::unit_num
        MLI_CALL ON_LINE, on_line_params
        bcs     non_pro
        lda     on_line_buffer
        and     #NAME_LENGTH_MASK
        beq     non_pro

        CALL    AdjustOnLineEntryCase, AX=#on_line_buffer

        ldx     on_line_buffer
    DO
        copy8   on_line_buffer,x, ovl_string_buf,x
    WHILE dex : POS

        jmp     EnquoteStringBuf

non_pro:
        TAIL_CALL GetNonProDOSVolName, A=on_line_params::unit_num
.endproc ; GetVolName

;;; ============================================================

.proc EnquoteStringBuf
        ldx     ovl_string_buf
    DO
        copy8   ovl_string_buf,x, ovl_string_buf+1,x
        dex
    WHILE NOT_ZERO

        ldx     ovl_string_buf
        inx
        inx
        lda     #'"'            ; " (balance quotes for some text editors)
        sta     ovl_string_buf,x
        sta     ovl_string_buf+1
        stx     ovl_string_buf
        rts
.endproc ; EnquoteStringBuf

;;; ============================================================

        .assert * < block_buffer, error, "too big"

.endscope ; FormatEraseOverlay

        ENDSEG OverlayFormatErase
