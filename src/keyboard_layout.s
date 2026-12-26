; Layouts of the USB keyboard : HID usage -> ASCII. Command loadkeys

.include "telestrat.inc"
.include "hid.inc"

.export keyboard_translate
.export loadkeys_main

.import usbcore_check_bank

KEY_FIRST               = $04
KEY_LAST                = $38           ; Last key of the tables of the layouts
KEY_PAD_FIRST           = $4C           ; Delete, then arrows, num lock and keypad
KEY_PAD_LAST            = $63
KEY_NON_US              = $64           ; Key between left shift and the first letter

; Control codes of the Oric
CHAR_LEFT               = $08
CHAR_TAB                = $09           ; Right too
CHAR_RIGHT              = $09
CHAR_DOWN               = $0A
CHAR_UP                 = $0B
CHAR_RETURN             = $0D
CHAR_ESC                = $1B
CHAR_DEL                = $7F

NB_LAYOUTS              = 2
LAYOUT_SIZE             = KEY_LAST - KEY_FIRST + 2  ; + KEY_NON_US

; First table of each layout, in tables_low and tables_high
LAYOUT_US               = 0
LAYOUT_FR               = 3

; Bits of KBDSHT
FLAG_SHIFT              = $01
FLAG_CTRL               = $80

.code

; A = key (HID usage), X = modifiers of the report
; Returns C = 0, A = ASCII and Y = KBDSHT, or C = 1 if there is no character. Modifies X, RES
.proc keyboard_translate
    stx     modifiers
    ldy     #$00
    sty     flags

    cmp     #KEY_FIRST
    bcc     @none
    cmp     #(KEY_LAST + 1)
    bcc     @layout
    cmp     #KEY_NON_US
    bne     @check_pad
    lda     #(KEY_LAST + 1)
    bne     @layout
@check_pad:
    cmp     #KEY_PAD_FIRST
    bcc     @none
    cmp     #(KEY_PAD_LAST + 1)
    bcs     @none
    tax
    lda     pad - KEY_PAD_FIRST,x
    jmp     @found

@none:
    sec
    rts

@layout:
    ; Table = layout + (0 : normal, 1 : SHIFT, 2 : ALTGR)
    sec
    sbc     #KEY_FIRST
    tay
    lda     modifiers
    and     #HID_MOD_RALT
    beq     @no_altgr
    lda     #$02
    bne     @table
@no_altgr:
    lda     modifiers
    and     #(HID_MOD_LSHIFT | HID_MOD_RSHIFT)
    beq     @table
    lda     #$01
@table:
    clc
    adc     layout
    tax
    lda     tables_low,x
    sta     RES
    lda     tables_high,x
    sta     RES + 1
    lda     (RES),y

    cmp     #'a'
    bcc     @found
    cmp     #'z' + 1
    bcs     @found
    bit     FLGKBD                      ; Caps lock
    bpl     @found
    and     #%11011111

@found:
    tax
    beq     @none
    lda     modifiers
    and     #(HID_MOD_LSHIFT | HID_MOD_RSHIFT)
    beq     @no_shift
    lda     #FLAG_SHIFT
    sta     flags
@no_shift:
    lda     modifiers
    and     #(HID_MOD_LCTRL | HID_MOD_RCTRL)
    beq     @no_ctrl
    lda     #FLAG_CTRL
    ora     flags
    sta     flags
    cpx     #CHAR_DEL
    beq     @no_ctrl
    cpx     #$40
    bcc     @no_ctrl
    txa
    and     #$1F
    tax
@no_ctrl:
    ldy     flags
    txa
    clc
    rts
.endproc

; loadkeys us|fr : layout of the USB keyboard
; Input : AY = command line
.proc loadkeys_main
    sta     RES
    sty     RES + 1
    jsr     usbcore_check_bank          ; Does not modify RES
    bcs     @error

    ldy     #$00
@skip_name:
    lda     (RES),y
    beq     @usage
    iny
    cmp     #' '
    bne     @skip_name
@skip_spaces:
    lda     (RES),y
    iny
    cmp     #' '
    beq     @skip_spaces
    sta     letter

    ldx     #(NB_LAYOUTS - 1)
@search:
    lda     letter
    cmp     names_1,x
    bne     @next
    lda     (RES),y
    cmp     names_2,x
    bne     @next
    iny
    lda     (RES),y
    beq     @found
    cmp     #' '
    beq     @found
    bne     @usage
@next:
    dex
    bpl     @search

@usage:
    lda     #<str_usage
    ldy     #>str_usage
    .byt    $00, XWSTR0
@error:
    lda     #$01
    rts

@found:
    lda     layouts,x
    sta     layout
    lda     #$00
    rts
.endproc

.rodata

str_usage:
    .byte "usage: loadkeys us|fr", $0D, $0A, 0

names_1:
    .byte "uf"
names_2:
    .byte "sr"
layouts:
    .byte LAYOUT_US, LAYOUT_FR

tables_low:
    .byte <us, <us_shift, <us, <fr, <fr_shift, <fr_altgr
tables_high:
    .byte >us, >us_shift, >us, >fr, >fr_shift, >fr_altgr

; Return, Esc, Backspace, Tab, Space
.define EDIT_KEYS CHAR_RETURN, CHAR_ESC, CHAR_DEL, CHAR_TAB, ' '

; 0 : the character does not exist on the Oric
us:
    .byte "abcdefghijklmnopqrstuvwxyz"
    .byte "1234567890", EDIT_KEYS
    .byte "-=[]", $5C, $5C, ";'`,./"
    .byte $5C
    .assert * - us = LAYOUT_SIZE, error
us_shift:
    .byte "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    .byte "!@#$%^&*()", EDIT_KEYS
    .byte "_+{}||:", $22, "~<>?"
    .byte "|"
    .assert * - us_shift = LAYOUT_SIZE, error

fr:
    .byte "qbcdefghijkl,noparstuvzxyw"
    .byte "&", 0, $22, "'(-", 0, "_", 0, 0, EDIT_KEYS
    .byte ")=^$**m", 0, 0, ";:!"
    .byte "<"
    .assert * - fr = LAYOUT_SIZE, error
fr_shift:
    .byte "QBCDEFGHIJKL?NOPARSTUVZXYW"
    .byte "1234567890", EDIT_KEYS
    .byte 0, "+", 0, 0, 0, 0, "M%", 0, "./", 0
    .byte ">"
    .assert * - fr_shift = LAYOUT_SIZE, error
fr_altgr:
    .res  26, 0
    .byte 0, "~#{[|`", $5C, "^@", EDIT_KEYS
    .byte "]}", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 0
    .assert * - fr_altgr = LAYOUT_SIZE, error

; $4C to $63 : Delete, End, Page down, right, left, down, up, num lock, keypad
pad:
    .byte CHAR_DEL, 0, 0, CHAR_RIGHT, CHAR_LEFT, CHAR_DOWN, CHAR_UP, 0
    .byte "/*-+", CHAR_RETURN, "1234567890."
    .assert * - pad = KEY_PAD_LAST - KEY_PAD_FIRST + 1, error

.data

layout:                                 ; First table of the layout
    .byte LAYOUT_FR                     ; Default

.bss

modifiers:
    .res 1
flags:
    .res 1
letter:
    .res 1
