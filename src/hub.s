; USB hub connected to the port of the CH376
;
; The hub is moved to the address HUB_ADDRESS. The device of the port N gets the address HUB_ADDRESS + N.
; The hubs connected to another hub are not managed.
;
; A low speed device (1.5 Mbps) behind a hub needs a special packet before each request (PRE). The
; documentation of the CH376 does not say how to send it : these devices are only counted.
;
; These routines are called by the services too : they do not use the page 0 of the commands (VARLNG).

.include "telestrat.inc"
.include "ch376.inc"
.include "usb.inc"
.include "src/usbcore.inc"

.export hub_open, hub_scan, hub_open_port
.export hub_power_port, hub_reset_port, hub_read_port_status, hub_port_request
.export hub_select, hub_select_new_device, usb_select_device
.export usb_read_config, usb_request_buffer, usb_wait_ms
.export hub_port, hub_nb_ports, hub_low_speed_count

; usblib
.import usb_control, usb_set_config, usb_ep0_size

.import usbcore_add_device
.import usb_config_buffer

CONNECTION_WAIT         = 25            ; 20 ms unit

.macro REQUEST request
    lda     #<request
    ldx     #>request
    jsr     usb_request_buffer
.endmacro

.code

; Configure the hub, just after usb_device_open. The ports are not powered yet
; Returns A = USB_OK and Z = 1, or USB_ERR_*
.proc hub_open
    lda     usb_ep0_size
    sta     hub_ep0_size

    ; Before the configuration : a configured device may refuse a new address
    lda     #HUB_ADDRESS
    jsr     set_address
    bne     @out
    jsr     hub_select

    jsr     usb_read_config
    bne     @out
    lda     usb_config_buffer + USB_CONFIG_VALUE
    jsr     usb_set_config
    bne     @out

    REQUEST request_hub
    bne     @out
    lda     usb_config_buffer + 2
    cmp     #(HUB_MAX_PORTS + 1)
    bcc     @nb_ports_ok
    lda     #HUB_MAX_PORTS
@nb_ports_ok:
    sta     hub_nb_ports
    lda     usb_config_buffer + 5       ; Time before the power is good, 2 ms unit
    sta     power_time
    lda     #USB_OK
@out:
    rts
.endproc

; Add the devices connected to the hub in the table. Called after usb_device_open
.proc hub_scan
    jsr     hub_open
    bne     @end
    lda     hub_nb_ports
    beq     @end

    sta     hub_port
@power:
    jsr     hub_power_port
    dec     hub_port
    bne     @power
    jsr     wait_power
    ; The devices need time to start
    ldx     #250
    jsr     usb_wait_ms
    ldx     #250
    jsr     usb_wait_ms

    inc     hub_port                    ; Port 1
@next_port:
    jsr     hub_select
    jsr     hub_read_port_status
    bne     @skip
    lda     hub_port_status
    and     #PORT_STATUS_CONNECTED
    beq     @skip
    lda     hub_port_status + 1
    and     #PORT_STATUS_LOW_SPEED
    beq     @full_speed
    inc     hub_low_speed_count
    bne     @skip
@full_speed:
    jsr     open_connected_port
    bne     @skip
    lda     #HUB_ADDRESS
    clc
    adc     hub_port
    jsr     usbcore_add_device
@skip:
    inc     hub_port
    lda     hub_nb_ports
    cmp     hub_port
    bcs     @next_port
@end:
    rts
.endproc

; Open the device of the port hub_port, just after usb_device_open : the other ports are not used
; Returns A = USB_OK and Z = 1, or USB_ERR_*
.proc hub_open_port
    jsr     hub_open
    bne     @out
    jsr     hub_power_port
    bne     @out
    jsr     wait_power

    lda     #CONNECTION_WAIT
    sta     counter
@wait_connection:
    ldx     #20
    jsr     usb_wait_ms
    jsr     hub_read_port_status
    bne     @out
    lda     hub_port_status
    and     #PORT_STATUS_CONNECTED
    bne     @connected
    dec     counter
    bne     @wait_connection
    lda     #USB_ERR_NO_DEVICE
@out:
    rts

@connected:
    lda     hub_port_status + 1
    and     #PORT_STATUS_LOW_SPEED
    bne     @low_speed
    ldx     #100                        ; The connection must be stable
    jsr     usb_wait_ms
    jmp     open_connected_port
@low_speed:
    lda     #USB_ERR_NO_RESPONSE
    rts
.endproc

; Reset the device of the port hub_port, and give it its address
; Returns A = USB_OK and Z = 1, or USB_ERR_* : the port is then disabled, the address 0 must be free
.proc open_connected_port
    jsr     hub_reset_port
    bne     @out
    jsr     hub_select_new_device
    REQUEST request_device_8            ; To know the size of its packets
    bne     @error
    lda     #HUB_ADDRESS
    clc
    adc     hub_port
    jsr     set_address
    bne     @error
    lda     #HUB_ADDRESS
    clc
    adc     hub_port
    ldx     usb_config_buffer + USB_DESCR_PACKET_SIZE
    jsr     usb_select_device
    lda     #USB_OK
@out:
    rts

@error:
    pha
    jsr     hub_select
    lda     #$23
    ldx     #$01                        ; CLEAR_FEATURE
    ldy     #PORT_ENABLE
    jsr     hub_port_request
    pla
    rts
.endproc

.proc wait_power
    ldx     power_time
    beq     @out
    jsr     usb_wait_ms
    ldx     power_time
    jmp     usb_wait_ms
@out:
    rts
.endproc

.proc hub_power_port
    lda     #$23
    ldx     #$03                        ; SET_FEATURE
    ldy     #PORT_POWER
    bne     hub_port_request
.endproc

; Reset the device connected to the port : it answers at address 0
; Returns A = USB_OK and Z = 1 if the port is enabled, or USB_ERR_*
.proc hub_reset_port
    lda     #$23
    ldx     #$03                        ; SET_FEATURE
    ldy     #PORT_RESET
    jsr     hub_port_request
    bne     @end

    lda     #25
    sta     counter
@wait:
    ldx     #20
    jsr     usb_wait_ms
    jsr     hub_read_port_status
    bne     @end
    lda     hub_port_status + 2
    and     #PORT_CHANGE_RESET
    bne     @done
    dec     counter
    bne     @wait
@timeout:
    lda     #USB_ERR_TIMEOUT
    rts

@done:
    lda     hub_port_status
    and     #PORT_STATUS_ENABLED
    beq     @timeout
    lda     #$23
    ldx     #$01                        ; CLEAR_FEATURE
    ldy     #C_PORT_RESET
    jsr     hub_port_request
    bne     @end
    ldx     #20                         ; The device needs time after a reset
    jsr     usb_wait_ms
    lda     #USB_OK
@end:
    rts
.endproc

; Returns A = USB_OK and Z = 1, or USB_ERR_*. The answer is in hub_port_status
.proc hub_read_port_status
    lda     #$04
    sta     request_port + usb_setup::wLength
    lda     #$A3
    ldx     #$00                        ; GET_STATUS
    ldy     #$00
    beq     send_port_request
.endproc

; Request without data for the port hub_port
; A = bmRequestType, X = bRequest, Y = wValue. Returns A = USB_OK and Z = 1, or USB_ERR_*
.proc hub_port_request
    pha
    lda     #$00
    sta     request_port + usb_setup::wLength
    pla
.endproc
; Fall through

.proc send_port_request
    sta     request_port + usb_setup::bmRequestType
    stx     request_port + usb_setup::bRequest
    sty     request_port + usb_setup::wValue
    lda     hub_port
    sta     request_port + usb_setup::wIndex
    lda     #$00                        ; The RAM bank may contain anything
    sta     request_port + usb_setup::wValue + 1
    sta     request_port + usb_setup::wIndex + 1
    sta     request_port + usb_setup::wLength + 1
    lda     #<request_port
    ldx     #>request_port
.endproc
; Fall through

; Control transfer, the answer is written in usb_config_buffer. AX = request
; Returns A = USB_OK and Z = 1, or USB_ERR_*. Y = number of bytes
.proc usb_request_buffer
    pha
    lda     #<usb_config_buffer
    sta     RESB
    lda     #>usb_config_buffer
    sta     RESB + 1
    pla
    jsr     usb_control
    cmp     #USB_OK
    rts
.endproc

; Read the configuration descriptor in usb_config_buffer. Returns the same values as usb_request_buffer
.proc usb_read_config
    REQUEST request_config
    rts
.endproc

; A = new address of the device which answers now. Returns A = USB_OK and Z = 1, or USB_ERR_*
; usb_config_buffer is not modified
.proc set_address
    sta     request_address + usb_setup::wValue
    REQUEST request_address
    bne     @out
    ldx     #10
    jsr     usb_wait_ms
    lda     #USB_OK
@out:
    rts
.endproc

; The next requests are for the hub
.proc hub_select
    lda     #HUB_ADDRESS
    ldx     hub_ep0_size
    bne     usb_select_device
.endproc

; The next requests are for the device which has just been reset
.proc hub_select_new_device
    lda     #$00
    ldx     #$08                        ; The smallest packet size
.endproc
; Fall through

; The next requests are for the device A, X = size of its packets (endpoint 0)
.proc usb_select_device
    stx     usb_ep0_size
    ldx     #CH376_SET_USB_ADDR
    stx     CH376_COMMAND
    sta     CH376_DATA
    rts
.endproc

; X : number of ms (1 MHz), 0 = 256
.proc usb_wait_ms
    ldy     #200
@loop:
    dey
    bne     @loop
    dex
    bne     usb_wait_ms
    rts
.endproc

.rodata

request_device_8: ; GET_DESCRIPTOR device, first 8 bytes
    .byte $80, $06, $00, USB_DESCR_DEVICE, $00, $00, $08, $00
request_config: ; GET_DESCRIPTOR configuration : the device sends less bytes if it is shorter
    .byte $80, $06, $00, USB_DESCR_CONFIG, $00, $00, USB_CONFIG_BUFFER_SIZE, $00
request_hub: ; GET_DESCRIPTOR hub
    .byte $A0, $06, $00, $29, $00, $00, $08, $00

.data

request_address: ; SET_ADDRESS
    .byte $00, $05, HUB_ADDRESS, $00, $00, $00, $00, $00

.bss

request_port:
    .res .sizeof(usb_setup)
hub_ep0_size:
    .res 1
hub_nb_ports:
    .res 1
hub_port:
    .res 1
hub_low_speed_count:                    ; Devices which can't be used, found by hub_scan
    .res 1
power_time:
    .res 1
counter:
    .res 1
