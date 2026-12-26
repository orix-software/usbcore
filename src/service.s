; Services of usbcore for the other banks : "usb", "serial" and "keyboard" (see service.inc, usb_service.inc)
;
; It runs in the process of the caller : the page 0 of the commands (VARLNG) belongs to the caller.

.include "telestrat.inc"
.include "src/usbcore.inc"
.include "src/service.inc"
.include "src/usb_service.inc"

.export service_entry
.export service_call

.import bank_test_byte, usb_device_count, usb_devices
.import usbcore_enumerate
.import serial_open, serial_close, serial_read, serial_write
.import keyboard_init, keyboard_read

.code

; A = function, X/Y = usb_service_call
.proc service_entry
    stx     RES
    sty     RES + 1
    pha

    ; The variables are in the bank : it must be in RAM
    lda     bank_test_byte
    eor     #$FF
    sta     bank_test_byte
    cmp     bank_test_byte
    beq     @copy_parameters
    pla
    lda     #SERVICE_ERR_ROM
    rts

@copy_parameters:
    ldy     #.sizeof(usb_service_call) - 1
@copy:
    lda     (RES),y
    sta     service_call,y
    dey
    bpl     @copy

    pla
    ldx     #functions_end - functions - 1
@search:
    cmp     functions,x
    beq     @found
    dex
    bpl     @search
    lda     #SERVICE_ERR_FUNCTION
    rts

@found:
    lda     addresses_high,x
    pha
    lda     addresses_low,x
    pha
    rts
.endproc

.proc usb_get_count
    lda     usb_device_count
    rts
.endproc

.proc usb_get_device
    ldx     service_call + usb_service_call::index
    cpx     usb_device_count
    bcc     @index_ok
    lda     #USB_ERR_INDEX
    rts

@index_ok:
    lda     service_call + usb_service_call::buffer
    sta     RES
    lda     service_call + usb_service_call::buffer + 1
    sta     RES + 1

    lda     #<usb_devices
    sta     RESB
    lda     #>usb_devices
    sta     RESB + 1
@next:
    dex
    bmi     @copy_device
    clc
    lda     RESB
    adc     #.sizeof(usb_device_struct)
    sta     RESB
    bcc     @next
    inc     RESB + 1
    bcs     @next

@copy_device:
    ldy     #.sizeof(usb_device_struct) - 1
@copy:
    lda     (RESB),y
    sta     (RES),y
    dey
    bpl     @copy
    lda     #SERVICE_OK
    rts
.endproc

; Returns A = number of devices
.proc usb_enumerate
    ; usbcore_enumerate uses the page 0 of the commands
    lda     usb_device_ptr
    pha
    lda     usb_device_ptr + 1
    pha
    lda     usb_tmp
    pha
    jsr     usbcore_enumerate
    pla
    sta     usb_tmp
    pla
    sta     usb_device_ptr + 1
    pla
    sta     usb_device_ptr
    lda     usb_device_count
    rts
.endproc
.export usb_enumerate

.rodata

functions:
    .byte   USB_GET_COUNT, USB_GET_DEVICE, USB_ENUMERATE
    .byte   SERIAL_OPEN, SERIAL_CLOSE, SERIAL_READ, SERIAL_WRITE
    .byte   KEYBOARD_INIT, KEYBOARD_READ
functions_end:

; Addresses - 1 : called with rts
addresses_low:
    .byte   <(usb_get_count - 1), <(usb_get_device - 1), <(usb_enumerate - 1)
    .byte   <(serial_open - 1), <(serial_close - 1), <(serial_read - 1), <(serial_write - 1)
    .byte   <(keyboard_init - 1), <(keyboard_read - 1)
addresses_high:
    .byte   >(usb_get_count - 1), >(usb_get_device - 1), >(usb_enumerate - 1)
    .byte   >(serial_open - 1), >(serial_close - 1), >(serial_read - 1), >(serial_write - 1)
    .byte   >(keyboard_init - 1), >(keyboard_read - 1)

.bss

service_call:
    .tag    usb_service_call
