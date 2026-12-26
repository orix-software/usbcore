; Service "keyboard" : USB keyboard (HID boot protocol)
;
; When a keyboard is detected (usbcore at boot, or udevadm trigger), keyboard_detect registers the service
; in the kernel : XRD0 and XRDW0 read this keyboard too (docs/keyboard_service.md in the kernel).
; The kernel calls keyboard_read 40 times per second at most, and keyboard_init after each access to a file :
; the CH376 can't manage the files and the keyboard at the same time.
;
; The keyboard can be connected to a hub (hub.s), if it is a full speed device.

.include "telestrat.inc"
.include "hid.inc"
.include "usb.inc"
.include "src/usbcore.inc"
.include "src/service.inc"
.include "src/usb_service.inc"

.export keyboard_init, keyboard_read
.export keyboard_detect, keyboard_print_detected
.export keyboard_ready

.import serial_close
.import usb_device_count, usb_devices, usb_config_buffer
.import usb_next_device
.import hub_open_port, hub_port, usb_select_device, usb_read_config
.import keyboard_translate

; usblib
.import usb_device_open, usb_control, usb_set_config, usb_bulk_in

USB_CLASS_HID           = $03
HID_SUBCLASS_BOOT       = $01
HID_PROTOCOL_KEYBOARD   = $01

; Offsets in the interface and endpoint descriptors
INTERFACE_NUMBER        = 2
INTERFACE_ALTERNATE     = 3
INTERFACE_SUBCLASS      = 6
INTERFACE_PROTOCOL      = 7
ENDPOINT_ADDRESS        = 2
ENDPOINT_ATTRIBUTES     = 3
ENDPOINT_LENGTH         = 7

KEY_FIRST               = $04           ; $00 to $03 : no key, or errors
KEY_ERROR_ROLLOVER      = $01           ; Too many keys pressed : the report has no meaning
KEY_CAPS_LOCK           = $39

NB_KEYS                 = 6             ; In a report
QUEUE_SIZE              = NB_KEYS

; In 1/10 s (TIMEUD)
REPEAT_DELAY            = 5
REPEAT_PERIOD           = 1

.code

; Reset the bus and configure the keyboard found by keyboard_detect. Returns A = 0, or an error
.proc keyboard_init
    jsr     serial_close                ; The reset of the bus stops the cable
    lda     #$00
    sta     keyboard_ready

    jsr     usb_device_open
    bne     @out
    lda     keyboard_port
    beq     keyboard_configure          ; Connected directly
    sta     hub_port
    jsr     hub_open_port
    beq     keyboard_configure
@out:
    rts
.endproc

; Configure the keyboard which is selected (it has already an address)
; Returns A = HID_OK, or an error : the device is not a keyboard, or it does not answer
.proc keyboard_configure
    jsr     usb_read_config
    bne     @out
    jsr     find_interface
    bcc     @found
    lda     #HID_ERR_NOT_KEYBOARD
@out:
    rts

@found:
    lda     usb_config_buffer + USB_CONFIG_VALUE
    jsr     usb_set_config
    bne     @out

    lda     keyboard_interface
    sta     request_protocol + usb_setup::wIndex
    sta     request_idle + usb_setup::wIndex
    lda     #<request_protocol
    ldx     #>request_protocol
    jsr     usb_control
    bne     @out
    ; Optional for a device : result not checked
    lda     #<request_idle
    ldx     #>request_idle
    jsr     usb_control

    ; The keyboard sends a report only when a key changes : forget the previous keys
    lda     #$00
    ldx     #(HID_KBD_REPORT_SIZE - 1)
@clear:
    sta     previous,x
    dex
    bpl     @clear
    sta     queue_count
    sta     repeat_usage
    inc     keyboard_ready
    rts
.endproc

; Look for a boot keyboard and its interrupt IN endpoint in usb_config_buffer (Y bytes)
; Returns C = 0 if it is found
.proc find_interface
    sty     config_length
    lda     #$00
    sta     is_keyboard
    tax
@next_descriptor:
    txa
    clc
    adc     #ENDPOINT_LENGTH            ; The shortest of the descriptors used
    bcs     @not_found
    cmp     config_length
    beq     @read
    bcs     @not_found
@read:
    lda     usb_config_buffer + USB_DESCR_TYPE,x
    cmp     #USB_DESCR_INTERFACE
    beq     @interface
    cmp     #USB_DESCR_ENDPOINT
    beq     @endpoint

@skip:
    lda     usb_config_buffer,x
    beq     @not_found                  ; Invalid length : it would loop forever
    txa
    clc
    adc     usb_config_buffer,x
    tax
    bcc     @next_descriptor
@not_found:
    sec
    rts

@interface:
    lda     #$00
    sta     is_keyboard
    lda     usb_config_buffer + INTERFACE_ALTERNATE,x
    bne     @skip
    lda     usb_config_buffer + USB_INTERFACE_CLASS,x
    cmp     #USB_CLASS_HID
    bne     @skip
    lda     usb_config_buffer + INTERFACE_SUBCLASS,x
    cmp     #HID_SUBCLASS_BOOT
    bne     @skip
    lda     usb_config_buffer + INTERFACE_PROTOCOL,x
    cmp     #HID_PROTOCOL_KEYBOARD
    bne     @skip
    lda     usb_config_buffer + INTERFACE_NUMBER,x
    sta     keyboard_interface
    inc     is_keyboard
    bne     @skip

@endpoint:
    lda     is_keyboard
    beq     @skip
    lda     usb_config_buffer + ENDPOINT_ADDRESS,x
    bpl     @skip                       ; OUT
    lda     usb_config_buffer + ENDPOINT_ATTRIBUTES,x
    and     #$03
    cmp     #$03                        ; Interrupt
    bne     @skip
    lda     usb_config_buffer + ENDPOINT_ADDRESS,x
    and     #$0F
    sta     keyboard_endpoint
    clc
    rts
.endproc

; Read the next key, without waiting
; Returns A = KEYBOARD_KEY, X = ASCII, Y = KBDSHT, or A = KEYBOARD_NONE, or A = an error : keyboard_init must be called
.proc keyboard_read
    lda     keyboard_ready
    bne     @ready
    lda     #KEYBOARD_ERR_NOT_READY
    rts

@ready:
    lda     queue_count
    bne     @next_key

    lda     #<report
    sta     RES
    lda     #>report
    sta     RES + 1
    lda     keyboard_endpoint
    ldx     #HID_KBD_REPORT_SIZE
    jsr     usb_bulk_in
    beq     @no_error
    ; Unplugged, or something else has used the USB port
    lda     #$00
    sta     keyboard_ready
    lda     #KEYBOARD_ERR_NOT_READY
    rts
@no_error:
    cpy     #$00
    beq     @repeat                     ; No new report
    lda     #$00
@clear_end:                             ; Short report
    cpy     #HID_KBD_REPORT_SIZE
    bcs     @report
    sta     report,y
    iny
    bne     @clear_end

@report:
    jsr     manage_report
    lda     queue_count
    beq     @repeat

@next_key:
    ; The first key of the queue, then move the others
    ldx     queue_ascii
    ldy     queue_flags
    txa
    pha
    ldx     #$00
@move:
    lda     queue_ascii + 1,x
    sta     queue_ascii,x
    lda     queue_flags + 1,x
    sta     queue_flags,x
    inx
    cpx     #(QUEUE_SIZE - 1)
    bne     @move
    dec     queue_count
    pla
    tax
    lda     #KEYBOARD_KEY
    rts

@repeat:
    lda     repeat_usage
    beq     @none
    sec
    lda     repeat_time
    sbc     TIMEUD                      ; It is decremented
    cmp     repeat_wait
    bcc     @none
    lda     #REPEAT_PERIOD
    sta     repeat_wait
    lda     TIMEUD
    sta     repeat_time
    lda     repeat_usage
    ldx     previous + hid_keyboard_report::modifiers
    jsr     keyboard_translate
    bcs     @none
    tax
    lda     #KEYBOARD_KEY
    rts

@none:
    lda     #KEYBOARD_NONE
    rts
.endproc

; Compare the report with the previous one : put the new keys in the queue
.proc manage_report
    lda     report + hid_keyboard_report::keys
    cmp     #KEY_ERROR_ROLLOVER
    beq     @out

    ; The last key pressed is repeated, until it is released
    lda     repeat_usage
    ldx     #(NB_KEYS - 1)
@search_repeat:
    cmp     report + hid_keyboard_report::keys,x
    beq     @still_pressed
    dex
    bpl     @search_repeat
    lda     #$00
    sta     repeat_usage
@still_pressed:

    ldx     #$00
@next_key:
    lda     report + hid_keyboard_report::keys,x
    cmp     #KEY_FIRST
    bcc     @skip
    ldy     #(NB_KEYS - 1)
@search:
    cmp     previous + hid_keyboard_report::keys,y
    beq     @skip                       ; It was already pressed
    dey
    bpl     @search

    stx     key_position
    jsr     new_key
    ldx     key_position
@skip:
    inx
    cpx     #NB_KEYS
    bne     @next_key

    ldx     #(HID_KBD_REPORT_SIZE - 1)
@copy:
    lda     report,x
    sta     previous,x
    dex
    bpl     @copy
@out:
    rts
.endproc

; A = key (HID usage)
.proc new_key
    cmp     #KEY_CAPS_LOCK
    bne     @translate
@toggle_caps:
    lda     FLGKBD                      ; Same state as CTRL+T on the keyboard of the Oric
    eor     #$80
    sta     FLGKBD
    rts

@translate:
    sta     key_usage
    ldx     report + hid_keyboard_report::modifiers
    jsr     keyboard_translate
    bcs     @out                        ; No character for this key

    ldx     queue_count
    cpx     #QUEUE_SIZE
    beq     @out
    sta     queue_ascii,x
    pha
    tya
    sta     queue_flags,x
    inc     queue_count

    lda     key_usage
    sta     repeat_usage
    lda     TIMEUD
    sta     repeat_time
    lda     #REPEAT_DELAY
    sta     repeat_wait
    pla
    cmp     #$14                        ; CTRL+T
    beq     @toggle_caps
@out:
    rts
.endproc

; After a detection : if one of the devices is a keyboard, the kernel uses it. If not, it does not use it any more
; Returns A = value of keyboard_state
.proc keyboard_detect
    lda     #KEYBOARD_STATE_NONE
    sta     keyboard_state

    ; The first keyboard of the table. All the devices already have their address
    lda     #<usb_devices
    sta     usb_device_ptr
    lda     #>usb_devices
    sta     usb_device_ptr + 1
    lda     usb_device_count
    sta     usb_remaining
    beq     @no_keyboard
@next_device:
    ldy     #usb_device_struct::class
    lda     (usb_device_ptr),y
    cmp     #USB_CLASS_HID
    bne     @skip                       ; The mouse has the same class
    ldy     #(usb_device_struct::descriptor + USB_DESCR_PACKET_SIZE)
    lda     (usb_device_ptr),y
    tax
    ldy     #usb_device_struct::address
    lda     (usb_device_ptr),y
    jsr     usb_select_device
    jsr     keyboard_configure
    cmp     #HID_OK
    beq     @found
@skip:
    jsr     usb_next_device
    dec     usb_remaining
    bne     @next_device
    beq     @no_keyboard

@found:
    ldx     #$00                        ; Port of the hub, 0 : no hub
    ldy     #usb_device_struct::address
    lda     (usb_device_ptr),y
    sec
    sbc     #HUB_ADDRESS
    bcc     @direct
    tax
@direct:
    stx     keyboard_port

    inc     keyboard_state              ; KEYBOARD_STATE_REFUSED

    ; The name must be in the main RAM for the kernel : put it in the stack
    ldx     #(str_keyboard_end - str_keyboard - 1)
@push:
    lda     str_keyboard,x
    pha
    dex
    bpl     @push
    tsx
    inx
    ldy     #$01
    lda     #KERNEL_SERVICE_FIND
    .byt    $00, KERNEL_XBANK
    tay
    ldx     #(str_keyboard_end - str_keyboard)
@pull:
    pla
    dex
    bne     @pull

    tya
    beq     @no_keyboard                ; Kernel without services
    cmp     #(KERNEL_SERVICE_LAST_HANDLE + 1)
    bcs     @no_keyboard
    tax
    lda     #KERNEL_KEYBOARD_REGISTER
    .byt    $00, KERNEL_XBANK
    cmp     #KERNEL_KEYBOARD_OK
    bne     @out
    inc     keyboard_state              ; KEYBOARD_STATE_ENABLED
@out:
    lda     keyboard_state
    rts

@no_keyboard:
    ldx     #$00                        ; Only the keyboard of the Oric
    lda     #KERNEL_KEYBOARD_REGISTER
    .byt    $00, KERNEL_XBANK
    lda     keyboard_state
    rts
.endproc

; Display the result of keyboard_detect, nothing if there is no keyboard
.proc keyboard_print_detected
    lda     keyboard_state
    beq     @out
    cmp     #KEYBOARD_STATE_ENABLED
    beq     @enabled
    lda     #<str_refused
    ldy     #>str_refused
    .byt    $00, XWSTR0
    rts
@enabled:
    lda     #<str_enabled
    ldy     #>str_enabled
    .byt    $00, XWSTR0
@out:
    rts
.endproc

KEYBOARD_STATE_NONE     = 0             ; No USB keyboard
KEYBOARD_STATE_REFUSED  = 1             ; The kernel can't use it
KEYBOARD_STATE_ENABLED  = 2

.rodata

str_keyboard:
    .asciiz "keyboard"
str_keyboard_end:
str_enabled:
    .byte "The keyboard is now the USB keyboard", $0D, $0A, 0
str_refused:
    .byte "USB keyboard: kernel too old", $0D, $0A, 0

.data

request_protocol: ; SET_PROTOCOL 0 : boot
    .byte $21, $0B, $00, $00, $00, $00, $00, $00
request_idle: ; SET_IDLE 0 : no repeat
    .byte $21, $0A, $00, $00, $00, $00, $00, $00

keyboard_ready:                         ; 0 : keyboard_init must be called
    .byte   0

.bss

keyboard_state:
    .res    1
keyboard_port:                          ; Port of the hub, 0 : connected directly
    .res    1
keyboard_endpoint:
    .res    1
keyboard_interface:
    .res    1
config_length:
    .res    1
is_keyboard:
    .res    1
report:
    .res    HID_KBD_REPORT_SIZE
previous:
    .res    HID_KBD_REPORT_SIZE
queue_count:
    .res    1
queue_ascii:
    .res    QUEUE_SIZE
queue_flags:
    .res    QUEUE_SIZE
key_position:
    .res    1
key_usage:
    .res    1
repeat_usage:                           ; Key repeated, 0 : none
    .res    1
repeat_time:
    .res    1
repeat_wait:
    .res    1
