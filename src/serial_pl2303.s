; Service "serial" : USB / RS232 cable with a Prolific PL2303 (067B:2303), HX, TA and TB chips
;
; Same init as test/pl2303.c of usblib (and drivers/usb/serial/pl2303.c of Linux).
;
; The CH376 is also used for the files : after a file access, the cable does not answer any more,
; SERIAL_OPEN must be called again.

.include "telestrat.inc"
.include "usb.inc"
.include "src/usbcore.inc"
.include "src/service.inc"
.include "src/usb_service.inc"

.export serial_open, serial_close, serial_read, serial_write
.export serial_opened

.import service_call, usb_enumerate
.import usb_devices

; usblib
.import usb_control, usb_set_config, usb_bulk_in, usb_bulk_out

PL2303_VENDOR           = $067B
PL2303_PRODUCT          = $2303

PL2303_EP_OUT           = $02
PL2303_EP_IN            = $83
PACKET_SIZE             = 64

.macro CONTROL request
    lda     #<request
    ldx     #>request
    jsr     usb_control
.endmacro

.code

.proc serial_open
    jsr     serial_close

    ; Resets the bus, gives an address to the device and reads its descriptor
    jsr     usb_enumerate
    bne     @device_found
    lda     #SERIAL_ERR_NO_DEVICE
    rts

@device_found:
    ldx     #$03
@check_id:
    lda     usb_devices + usb_device_struct::descriptor + USB_DESCR_VENDOR,x
    cmp     pl2303_id,x
    beq     @same
    lda     #SERIAL_ERR_NOT_SUPPORTED
    rts
@same:
    dex
    bpl     @check_id

    lda     #$01
    jsr     usb_set_config
    bne     @error

    lda     #<rx_buffer             ; Values read during the init : not used
    sta     RESB
    lda     #>rx_buffer
    sta     RESB + 1

    lda     #$00
    sta     init_pos
@init:
    ldx     init_pos
    lda     init_types,x
    sta     request_vendor + usb_setup::bmRequestType
    asl                             ; C = 1 : read 1 byte
    lda     #$00
    rol
    sta     request_vendor + usb_setup::wLength
    lda     init_value_low,x
    sta     request_vendor + usb_setup::wValue
    lda     init_value_high,x
    sta     request_vendor + usb_setup::wValue + 1
    lda     init_index,x
    sta     request_vendor + usb_setup::wIndex
    CONTROL request_vendor
    bne     @error
    inc     init_pos
    lda     init_pos
    cmp     #init_types_end - init_types
    bne     @init

    ldx     #$03
@speed:
    lda     service_call + usb_service_call::speed,x
    sta     line_coding,x
    dex
    bpl     @speed
    lda     #<line_coding
    sta     RESB
    lda     #>line_coding
    sta     RESB + 1
    CONTROL request_line
    bne     @error
    CONTROL request_dtr_rts
    bne     @error

    inc     serial_opened           ; It was 0
    lda     #SERVICE_OK
@error:
    rts
.endproc

.proc serial_close
    lda     #$00
    sta     serial_opened
    sta     rx_count
    rts
.endproc

; Read what the cable has received, without waiting. Returns Y = number of bytes
.proc serial_read
    ldy     #$00
    lda     serial_opened
    bne     @opened
    lda     #SERIAL_ERR_NOT_OPENED
    rts

@opened:
    lda     rx_count
    bne     @copy_buffer

    ; A packet must always be read with its full size : it goes first in rx_buffer
    lda     #<rx_buffer
    sta     RES
    lda     #>rx_buffer
    sta     RES + 1
    lda     #PL2303_EP_IN
    ldx     #PACKET_SIZE
    jsr     usb_bulk_in
    bne     @error
    sty     rx_count
    sta     rx_pos                  ; A = 0
    cpy     #$00
    beq     @out

@copy_buffer:
    lda     service_call + usb_service_call::buffer
    sta     RES
    lda     service_call + usb_service_call::buffer + 1
    sta     RES + 1
    ldx     rx_pos
    ldy     #$00
@copy:
    cpy     service_call + usb_service_call::length
    beq     @copied
    lda     rx_buffer,x
    sta     (RES),y
    inx
    iny
    dec     rx_count
    bne     @copy
@copied:
    stx     rx_pos
    lda     #SERVICE_OK
@out:
    rts

@error:
    ldy     #$00
    rts
.endproc

.proc serial_write
    lda     serial_opened
    bne     @next_packet
    lda     #SERIAL_ERR_NOT_OPENED
    rts

@next_packet:
    lda     service_call + usb_service_call::length
    beq     @out                    ; A = SERVICE_OK
    cmp     #PACKET_SIZE
    bcc     @size_ok
    lda     #PACKET_SIZE
@size_ok:
    sta     tx_size
    tax
    lda     service_call + usb_service_call::buffer
    sta     RES
    lda     service_call + usb_service_call::buffer + 1
    sta     RES + 1
    lda     #PL2303_EP_OUT
    jsr     usb_bulk_out
    bne     @out

    clc
    lda     service_call + usb_service_call::buffer
    adc     tx_size
    sta     service_call + usb_service_call::buffer
    bcc     @no_carry
    inc     service_call + usb_service_call::buffer + 1
@no_carry:
    sec
    lda     service_call + usb_service_call::length
    sbc     tx_size
    sta     service_call + usb_service_call::length
    jmp     @next_packet

@out:
    rts
.endproc

.rodata

pl2303_id:
    .word   PL2303_VENDOR, PL2303_PRODUCT

; Init : $C0 = read 1 byte, $40 = write
init_types:
    .byte   $C0, $40, $C0, $C0, $C0, $40, $C0, $C0, $40, $40, $40, $40, $40
init_types_end:
init_value_low:
    .byte   $84, $04, $84, $83, $84, $04, $84, $83, $00, $01, $02, $08, $09
init_value_high:
    .byte   $84, $04, $84, $83, $84, $04, $84, $83, $00, $00, $00, $00, $00
init_index:
    .byte   $00, $00, $00, $00, $00, $01, $00, $00, $01, $00, $44, $00, $00

request_line:                       ; SET_LINE_CODING
    .byte   $21, $20
    .word   0, 0, 7
request_dtr_rts:                    ; SET_CONTROL_LINE_STATE : DTR and RTS
    .byte   $21, $22
    .word   3, 0, 0

.data

request_vendor:
    .byte   $40, $01
    .word   0, 0, 0
line_coding:
    .dword  9600
    .byte   0, 0, 8                 ; 1 stop bit, no parity, 8 bits
serial_opened:
    .byte   0

.bss

init_pos:
    .res    1
tx_size:
    .res    1
rx_pos:
    .res    1
rx_count:
    .res    1
rx_buffer:
    .res    PACKET_SIZE
