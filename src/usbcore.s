; usbcore : USB core for Orix
;
; This bank must be loaded in a RAM bank : the table of the devices is stored in the bank itself.
; usbcore (at boot) and udevadm trigger fill the table, lsusb displays it.
;
; The kernel starts the first command of this ROM at boot, before the shell, because the Orix header
; contains "AS" in $FFF1-$FFF2 (see docs/autostart.md in the kernel). The command must return (rts) :
; if it does not, the shell never starts.
; The kernel also sets this RAM bank busy : it is never given to another program.

.include "telestrat.inc"
.include "macros/rom_cmd.mac"
.include "src/service.inc"

.import usbcore_enumerate, usbcore_check_bank, usb_print_detected
.import lsusb_main, udevadm_main, usbhub_main
.import keyboard_detect, keyboard_print_detected, loadkeys_main
.import service_entry

.code

.assert * = KERNEL_SERVICE_ENTRY, lderror, "The header of the services must be in $C000"
; Header of the services (docs/services.md in the kernel)
    jmp     service_entry
    .byte   KERNEL_SERVICE_MAGIC_1, KERNEL_SERVICE_MAGIC_2, KERNEL_SERVICE_VERSION
    .asciiz "usb"
    .asciiz "serial"
    .asciiz "keyboard"
    .byte   0                       ; End of the names

; NMI and RESET vectors
rom_start:
    rts

.proc usbcore_main
    jsr     usbcore_check_bank
    bcc     @bank_ok
    lda     #$01
    rts

@bank_ok:
    lda     #<str_loaded
    ldy     #>str_loaded
    .byt 00, XWSTR0

    jsr     usbcore_enumerate
    jsr     keyboard_detect         ; The kernel reads the USB keyboard too
    jsr     usb_print_detected
    jsr     keyboard_print_detected
    lda     #$00
    rts
.endproc

.rodata

; The version comes from the VERSION file, at the root of the project
str_loaded:
    .byte "Usbcore loaded "
    .incbin "VERSION"
    .byte $0D, $0A, 0

rom_signature:
    .byte "Usbcore "
    .incbin "VERSION"
    .byte 0

; usbcore must stay the first command : it is the one started at boot
add_command "usbcore", usbcore_main
add_command "lsusb", lsusb_main
add_command "udevadm", udevadm_main
add_command "usbhub", usbhub_main
add_command "loadkeys", loadkeys_main

; Orix header, written here because set_orix_vectors needs the signature as a string, not a label
.import __INSTRJMP_LOAD__, __INSTRTBL_LOAD__

.segment "ORIXVECT"
    .byte $01                       ; $FFF0 : rom with commands
    .byte "AS"                      ; $FFF1 : autostart at boot
    .addr __INSTRJMP_LOAD__         ; $FFF3 : addresses of the commands
    .addr __INSTRTBL_LOAD__         ; $FFF5 : names of the commands
    .byte SDK_ROM::command_nb       ; $FFF7
    .addr rom_signature             ; $FFF8

set_cpu_vectors rom_start, rom_start, IRQVECTOR
