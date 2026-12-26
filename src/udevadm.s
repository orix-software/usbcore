.include "telestrat.inc"
.include "src/usbcore.inc"

.export udevadm_main

.import usbcore_check_bank, usbcore_enumerate, usb_print_detected
.import keyboard_detect, keyboard_print_detected

; udevadm trigger [-v] : detect the USB devices again and update the table, as under Linux.
;
; The interrupt of the CH376 is not connected on the board : the bank can't know that a device has
; been plugged or removed. The table only changes when this command (or usbcore) is launched.
;
; Nothing is displayed, except with -v. See the result with lsusb.
; Input : AY = command line
.proc udevadm_main
    cmdline := VARLNG + 4               ; 2 bytes
    verbose := VARLNG + 6               ; 1 byte

    sta     cmdline
    sty     cmdline + 1
    lda     #$00
    sta     verbose

    ldy     #$00
@skip_name:
    lda     (cmdline),y
    beq     @usage
    iny
    cmp     #' '
    bne     @skip_name

    jsr     skip_spaces
    ldx     #$00
@compare:
    lda     str_trigger,x
    beq     @end_of_trigger
    cmp     (cmdline),y
    bne     @usage
    iny
    inx
    bne     @compare

@end_of_trigger:
    lda     (cmdline),y
    beq     @trigger
    cmp     #' '
    bne     @usage
    jsr     skip_spaces
    lda     (cmdline),y
    beq     @trigger
    cmp     #'-'
    bne     @usage
    iny
    lda     (cmdline),y
    cmp     #'v'
    bne     @usage
    inc     verbose
    iny
    jsr     skip_spaces
    lda     (cmdline),y
    bne     @usage

@trigger:
    jsr     usbcore_check_bank
    bcs     @error
    jsr     usbcore_enumerate
    jsr     keyboard_detect
    lda     verbose
    beq     @ok
    jsr     usb_print_detected
    jsr     keyboard_print_detected
@ok:
    lda     #$00
    rts

@usage:
    lda     #<str_usage
    ldy     #>str_usage
    .byt 00, XWSTR0
@error:
    lda     #$01
    rts

skip_spaces:
    lda     (cmdline),y
    cmp     #' '
    bne     @end
    iny
    bne     skip_spaces
@end:
    rts
.endproc

.rodata

str_trigger:
    .asciiz "trigger"
str_usage:
    .byte "usage: udevadm trigger [-v]", $0D, $0A, 0
