;;; ============================================================
;;; Icon ToolKit - Public Definitions
;;; ============================================================

;;; Icon ToolKit Calls

.scope IconTK

InitToolKit     = $00   ; { .byte headersize, .addr a_polybuf, .word bufsize,
                        ;   .addr a_typemap, .addr a_typemap_sm, .addr a_heap }
AllocIcon       = $01   ; { .byte icon, .addr IconEntry }
HighlightIcon   = $02   ; { .byte icon }
DrawIconRaw     = $03   ; { .byte icon }
FreeIcon        = $04   ; { .byte icon }
FreeAll         = $05   ; { .byte window_id }
FindIcon        = $06   ; { .word mousex, .word mousey, .byte result, .byte window_id }
DragHighlighted = $07   ; { .byte icon/target, .word mousex, .word mousey }
                        ; Input: specific icon being dragged, mouse coords
                        ; Output: A = kDragResultXYZ; if drop/move, then target byte is:
                        ;  * hi bit clear: low bits are target icon
                        ;  * hi bit set:   low bits are target window
UnhighlightIcon = $08   ; { .byte icon }
DrawAll         = $09   ; { .byte window_id }
IconInRect      = $0A   ; { .byte icon, rect bounds }
EraseIcon       = $0B   ; { .byte icon }
GetIconBounds   = $0C   ; { .byte icon, rect bounds out }
DrawIcon        = $0D   ; { .byte icon }
GetIconEntry    = $0E   ; { .byte icon, .addr IconEntry }
GetRenameRect   = $0F   ; { .byte icon, rect bounds out }
GetBitmapRect   = $10   ; { .byte icon, rect bounds out }
OffsetAll       = $11   ; { .byte window_id, .word delta_x, .word delta_y }
GetAllBounds    = $12   ; { .byte window_id, rect bounds out }
HighlightAll    = $13   ; { .byte window_id }
UnhighlightAll  = $14   ; no parameters
DimIcon         = $15   ; { .byte icon }
UndimIcon       = $16   ; { .byte icon }

;;; `icon` is the icon number, i.e. first field in icon entry

;;; Result of `DragHighlighted`:
kDragResultDrop         = 0
kDragResultNotADrag     = 1
kDragResultMove         = 2
kDragResultMoveModified = 3
kDragResultCanceled     = 4

.endscope ; IconTK

;;; ============================================================

;;; Call a IconTK entry point:
;;;     ITK_CALL n                      - params is $0000
;;;     ITK_CALL n, params_addr
;;;     ITK_CALL m, params_addr, label  - params_addr is labeled for modifying
;;; Scopes define their own ITKEntry identifiers (e.g. ITKEntry := IconTK::MLI)
;;; This allows for helpers that e.g. bank switch before calling.
.macro ITK_CALL    op, addr, label
        jsr     ITKEntry
        .byte   op

    .if .paramcount > 2
label   := *
    .endif

    .if .paramcount > 1
        .addr   addr
    .else
        .addr   0
    .endif
.endmacro


;;; ============================================================

;;; Icon (file/volume) entries - length 25 bytes, maximum of 127
;;;      .byte flags     bit 0-2 = (unused)
;;;                      bit 3 = directory type (volume or folder)
;;;                      bit 4 = small icon
;;;                      bit 5 = not valid drop source flag (i.e. trash)
;;;                      bit 6 = drop target flag (trash, volume, folder, app)
;;;                      bit 7 = fixed location
;;;      .byte state/window_id
;;;                      bit 0-3 = window_id
;;;                      bit 4-5 = (unused)
;;;                      bit 6   = highlighted
;;;                      bit 7   = dimmed
;;;      .word iconx     (pixels)
;;;      .word icony     (pixels)
;;;      .byte type      mapped to IconResource (see InitToolKit)
;;;      .byte len       (name length)
;;;      .res  15  name  (name)
;;;      .byte record_num (index of icon in window)

kMaxIconNameLength = 15

.struct IconEntry
        flags           .byte   ; 0
        win_state       .byte   ; 1
        iconx           .word   ; 2
        icony           .word   ; 4
        type            .byte   ; 6
        name            .res 1 + 15 ; 7 (length + `kMaxIconNameLength` chars)
        record_num      .byte   ; 23
.endstruct                      ; 24

.macro DEFINE_ICON_ENTRY flags, win_state, iconx, icony, type, name, record_num
        .byte   flags
        .byte   win_state
        .word   iconx
        .word   icony
        .byte   type
        PASCAL_STRING name, 15
        .byte   value_or_default record_num, 0
.endmacro

;;; Icon numbers 1...127 are supported
;;; (Tables keyed by icon number must hold `kMaxIconCount` + 1 entries)
kMaxIconCount   = 127

;;; Masks for IconEntry::win_state
kIconEntryStateDimmed      = %10000000 ; bit7
kIconEntryStateHighlighted = %01000000 ; bit6
kIconEntryWinIdMask        = %00001111

;;; Masks for IconEntry::flags
kIconEntryFlagsFixed            = %10000000 ; e.g. list view
kIconEntryFlagsDropTarget       = %01000000 ; e.g. directory, trash, app
kIconEntryFlagsNotDropSource    = %00100000 ; e.g. trash
kIconEntryFlagsSmall            = %00010000 ; e.g. small icon view, list view
kIconEntryFlagsDirectory        = %00001000 ; e.g. volume, folder, system folder

;;; Metrics
kIconRenameLineEditWidth = kMaxFilenameLength * kSystemFontWidth + kTextBoxTextHOffset * 2 - 1

;;; For regular icons
kMaxIconBitmapHeight    = 17    ; actual height varies
kMaxIconBitmapWidth     = 28
kIconLabelHeight        = kSystemFontHeight
kIconLabelGapV          = 2
kMaxIconTotalHeight     = kMaxIconBitmapHeight + kIconLabelGapV + kIconLabelHeight
kMaxIconTotalWidth      = 115   ; width of " MMMMMMMMMMMMMMM "

.struct IconResource
        ;; First part is MGTK::MapInfo without leading viewloc
        mapbits         .addr   ; address of bitmap bits
        mapwidth        .byte   ; stride of bitmap bits
        reserved        .byte   ; 0
        maprect         .res 8  ; x1,y1 must be 0,0

        ;; Next part is address of mask bits; must be same
        ;; dimensions as rect of icon.
        maskbits        .addr
.endstruct

.macro  DEFINE_ICON_RESOURCE name, mapbits, dx, dy, maskbits
.params name
        ;; First part is MGTK::MapInfo without leading viewloc
        .addr   mapbits
        .byte   1 + ((dx)-1) / 7     ; mapwidth
        .byte   0                    ; reserved
        .word   0, 0, (dx)-1, (dy)-1 ; maprect
        ;; Next part is link to mask
        .addr   maskbits
.endparams
.endmacro
