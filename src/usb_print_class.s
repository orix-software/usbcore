.include "telestrat.inc"
.include "src/usbcore.inc"

.export usb_print_class, usb_print_hex

; Display the name of the class of the device, or "Class XX" if it is not known
; Input : usb_device_ptr. Modifies A, X, Y, usb_tmp
.proc usb_print_class
    ldy     #usb_device_struct::class
    lda     (usb_device_ptr),y

    ldx     #classes_end - classes - 1
@search:
    cmp     classes,x
    beq     @found
    dex
    bpl     @search

    pha
    lda     #<str_class
    ldy     #>str_class
    .byt 00, XWSTR0
    pla
    jmp     usb_print_hex

@found:
    lda     names_low,x
    ldy     names_high,x
    .byt 00, XWSTR0
    rts
.endproc

; Display A with 2 hexadecimal digits. Modifies A, X, Y, usb_tmp
.proc usb_print_hex
    sta     usb_tmp
    lsr
    lsr
    lsr
    lsr
    jsr     @digit
    lda     usb_tmp
    and     #$0F
@digit:
    tax
    lda     hex_digits,x
    .byt 00, XWR0
    rts
.endproc

.rodata

hex_digits:
    .byte "0123456789abcdef"

classes:
    .byte $03, $08, $09, $E0
classes_end:
names_low:
    .byte <str_hid, <str_storage, <str_hub, <str_wireless
names_high:
    .byte >str_hid, >str_storage, >str_hub, >str_wireless

str_hid:
    .asciiz "HID"
str_storage:
    .asciiz "Mass storage"
str_hub:
    .asciiz "Hub"
str_wireless:
    .asciiz "Wireless"
str_class:
    .asciiz "Class "
