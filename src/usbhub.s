.include "telestrat.inc"
.include "ch376.inc"
.include "usb.inc"
.include "src/usbcore.inc"

.export usbhub_main

; usblib
.import usb_device_open, usb_ep0_size
; ch376lib
.import ch376_wait_response

.import keyboard_ready
.import usbcore_check_bank, read_interface_class, usb_print_hex
.import hub_open, hub_power_port, hub_reset_port, hub_read_port_status, hub_port_request
.import hub_select, hub_select_new_device, usb_request_buffer, usb_wait_ms
.import hub_port, hub_nb_ports
.import usb_config_buffer

; usbhub : test command. Can the CH376 read the FAT of a USB key connected behind a hub ?
;
; The file commands of the CH376 expect a key connected directly on the port : a device which answers at
; address 0. So the hub is moved to the address HUB_ADDRESS, then the port of the key is reset : the key
; answers at address 0, and DISK_MOUNT is sent WITHOUT a reset of the USB bus.
;
; The table of the devices is not modified. Each step displays its result, errors are USB_ERR_* (usb.inc)

STORAGE_CLASS           = $08
MOUNT_ATTEMPTS          = 3
MAX_FILES               = 8

.macro PRINT str
    lda     #<str
    ldy     #>str
    .byt 00, XWSTR0
.endmacro

.macro REQUEST request
    lda     #<request
    ldx     #>request
    jsr     usb_request_buffer
.endmacro

.code

.proc usbhub_main
    jsr     usbcore_check_bank
    bcs     @exit_error

    lda     #$00                    ; The USB keyboard must be configured again after this test
    sta     keyboard_ready
    jsr     open_hub
    bne     @exit_error

    lda     #$01
    sta     hub_port
@next_port:
    jsr     test_port
    inc     hub_port
    lda     hub_nb_ports
    cmp     hub_port
    bcs     @next_port

    lda     #$00
    rts
@exit_error:
    lda     #$01
    rts
.endproc

; Find the hub, move it to HUB_ADDRESS, configure it and power its ports
; Returns Z = 1 if the hub is ready. If not, the error is already displayed
.proc open_hub
    PRINT   str_hub
    jsr     usb_device_open
    beq     @opened
@to_error:
    jmp     print_error

@opened:
    REQUEST request_device
    bne     @to_error
    lda     usb_config_buffer + USB_DESCR_CLASS
    cmp     #HUB_CLASS
    beq     @is_hub
    pha
    PRINT   str_not_hub
    pla
    jmp     print_result_error

@is_hub:
    jsr     hub_open
    bne     @error

    PRINT   str_ports
    lda     hub_nb_ports
    jsr     usb_print_hex
    jsr     print_crlf
    lda     hub_nb_ports
    beq     @no_port

    sta     hub_port
@power:
    jsr     hub_power_port
    dec     hub_port
    bne     @power

    ; Time before the power is good, and the keys need time to start
    ldx     #0
    jsr     usb_wait_ms
    ldx     #250
    jsr     usb_wait_ms
    ldx     #250
    jsr     usb_wait_ms
    lda     #$00
    rts

@no_port:
    lda     #$01
    rts

@error:
    jmp     print_error
.endproc

; Test the port hub_port. If there is a key, mount it and list its files
.proc test_port
    PRINT   str_port
    lda     hub_port
    jsr     usb_print_hex
    PRINT   str_separator

    jsr     hub_select
    jsr     hub_read_port_status
    beq     @status_ok
    jmp     print_error
@status_ok:
    lda     hub_port_status
    and     #PORT_STATUS_CONNECTED
    bne     @connected
    PRINT   str_empty
    rts
@connected:
    lda     hub_port_status + 1
    and     #PORT_STATUS_LOW_SPEED
    beq     @full_speed
    PRINT   str_low_speed
    rts

@full_speed:
    jsr     hub_reset_port
    beq     @reset_ok
    jmp     print_error
@reset_ok:
    jsr     hub_select_new_device
    REQUEST request_device_8        ; To know the size of its packets
    bne     @device_error
    lda     usb_config_buffer + 7
    sta     usb_ep0_size
    jsr     read_interface_class
    pha
    PRINT   str_class
    pla
    pha
    jsr     usb_print_hex
    jsr     print_crlf
    pla
    cmp     #STORAGE_CLASS
    beq     mount_key

    ; Address 0 must be free for the next port
@disable:
    jsr     hub_select
    lda     #$23
    ldx     #$01                    ; CLEAR_FEATURE
    ldy     #PORT_ENABLE
    jmp     hub_port_request

@device_error:
    jsr     print_error
    jmp     @disable
.endproc

.proc mount_key
    lda     #MOUNT_ATTEMPTS
    sta     attempts
@next_attempt:
    PRINT   str_mount

    ; The key must be at address 0, even after a previous attempt
    jsr     hub_select
    jsr     hub_reset_port
    beq     @reset_ok
    jmp     print_error             ; The hub does not answer any more
@reset_ok:
    jsr     hub_select_new_device

    lda     #CH376_DISK_MOUNT
    sta     CH376_COMMAND
    jsr     wait_status
    pha
    jsr     usb_print_hex
    pla
    cmp     #CH376_USB_INT_SUCCESS
    beq     @mounted
    PRINT   str_failed
    dec     attempts
    bne     @next_attempt
    jmp     check_hub

@mounted:
    PRINT   str_ok
    jsr     list_files
    ; Fall through : does the hub still answer ?
.endproc

.proc check_hub
    PRINT   str_hub_after
    jsr     hub_select
    jsr     hub_read_port_status
    bne     @error
    PRINT   str_ok
    rts
@error:
    jmp     print_error
.endproc

; Display the first files of the root directory
.proc list_files
    PRINT   str_files
    ; As the kernel : open the root directory, then look for all the files
    lda     #'/'
    jsr     @send_name
    lda     #CH376_FILE_OPEN
    sta     CH376_COMMAND
    jsr     wait_status
    cmp     #CH376_ERR_OPEN_DIR
    bne     @end
    lda     #'*'
    jsr     @send_name

    lda     #MAX_FILES
    sta     attempts
    lda     #CH376_FILE_OPEN
@next_file:
    sta     CH376_COMMAND
    jsr     wait_status
    cmp     #CH376_USB_INT_DISK_READ
    bne     @end

    ; Directory entry of the FAT : 32 bytes, the name is in the first 11 bytes
    lda     #CH376_RD_USB_DATA0
    sta     CH376_COMMAND
    ldy     #$00
    ldx     CH376_DATA
    beq     @end
@receive:
    lda     CH376_DATA
    sta     usb_config_buffer,y
    iny
    dex
    bne     @receive
    stx     usb_config_buffer + 11
    PRINT   str_indent
    PRINT   usb_config_buffer
    jsr     print_crlf

    lda     #CH376_FILE_ENUM_GO
    dec     attempts
    bne     @next_file
    rts

@end:
    pha
    PRINT   str_status
    pla
    jsr     usb_print_hex
    jmp     print_crlf

; A = file name, one character
@send_name:
    ldx     #CH376_SET_FILE_NAME
    stx     CH376_COMMAND
    sta     CH376_DATA
    lda     #$00
    sta     CH376_DATA
    rts
.endproc

; Wait for the end of a file command, 5 seconds max
; Returns A = status of the CH376, $01 if there is no answer
.proc wait_status
    lda     #$05
    sta     seconds
@wait:
    jsr     ch376_wait_response     ; About 1 second
    cmp     #$01
    bne     @end
    dec     seconds
    bne     @wait
@end:
    rts
.endproc

; Display "error XX" and returns Z = 0. A = error
.proc print_error
    pha
    PRINT   str_error
    pla
.endproc
; Fall through

.proc print_result_error
    jsr     usb_print_hex
    jsr     print_crlf
    lda     #$01
    rts
.endproc

.proc print_crlf
    PRINT   str_crlf
    rts
.endproc

.rodata

request_device: ; GET_DESCRIPTOR device
    .byte $80, $06, $00, USB_DESCR_DEVICE, $00, $00, USB_DEVICE_DESCRIPTOR_LENGTH, $00
request_device_8: ; GET_DESCRIPTOR device, first 8 bytes
    .byte $80, $06, $00, USB_DESCR_DEVICE, $00, $00, $08, $00

str_hub:
    .asciiz "Hub: "
str_not_hub:
    .asciiz "not a hub, class "
str_ports:
    .asciiz "ports "
str_port:
    .asciiz "Port "
str_separator:
    .asciiz ": "
str_empty:
    .byte "empty", $0D, $0A, 0
str_low_speed:
    .byte "low speed, skipped", $0D, $0A, 0
str_class:
    .asciiz "class "
str_mount:
    .asciiz "  Mount: "
str_failed:
    .byte " failed", $0D, $0A, 0
str_ok:
    .byte " OK", $0D, $0A, 0
str_files:
    .byte "  Files:", $0D, $0A, 0
str_indent:
    .asciiz "    "
str_status:
    .asciiz "  End of list: "
str_hub_after:
    .asciiz "  Hub after mount:"
str_error:
    .asciiz " error "
str_crlf:
    .byte $0D, $0A, 0

.bss

attempts:
    .res 1
seconds:
    .res 1
