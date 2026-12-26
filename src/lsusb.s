.include "telestrat.inc"
.include "src/usbcore.inc"

.export lsusb_main

.import usbcore_check_bank
.import usb_print_class, usb_print_hex, usb_next_device
.import usb_device_count, usb_devices

; lsusb : list the devices found by the last enumeration (usbcore at boot, or udevadm trigger). The CH376 is not used.
; Each line : Device 01: ID vendor:product class
.proc lsusb_main
    jsr     usbcore_check_bank
    bcc     @bank_ok
    lda     #$01
    rts

@bank_ok:
    lda     usb_device_count
    bne     @list

    lda     #<str_no_device
    ldy     #>str_no_device
    .byt 00, XWSTR0
    lda     #$00
    rts

@list:
    sta     usb_remaining
    lda     #<usb_devices
    sta     usb_device_ptr
    lda     #>usb_devices
    sta     usb_device_ptr + 1

@next_device:
    lda     #<str_device
    ldy     #>str_device
    .byt 00, XWSTR0
    ldy     #usb_device_struct::address
    jsr     print_byte

    lda     #<str_id
    ldy     #>str_id
    .byt 00, XWSTR0
    ; 16 bits values are little endian
    ldy     #usb_device_struct::descriptor + USB_DESCR_VENDOR + 1
    jsr     print_byte
    ldy     #usb_device_struct::descriptor + USB_DESCR_VENDOR
    jsr     print_byte
    lda     #':'
    .byt 00, XWR0
    ldy     #usb_device_struct::descriptor + USB_DESCR_PRODUCT + 1
    jsr     print_byte
    ldy     #usb_device_struct::descriptor + USB_DESCR_PRODUCT
    jsr     print_byte
    lda     #' '
    .byt 00, XWR0

    jsr     usb_print_class

    lda     #<str_crlf
    ldy     #>str_crlf
    .byt 00, XWSTR0

    jsr     usb_next_device
    dec     usb_remaining
    bne     @next_device

    lda     #$00
    rts

print_byte:
    lda     (usb_device_ptr),y
    jmp     usb_print_hex
.endproc

.rodata

str_no_device:
    .byte "No USB device detected"
str_crlf:
    .byte $0D, $0A, 0
str_device:
    .asciiz "Device "
str_id:
    .asciiz ": ID "
