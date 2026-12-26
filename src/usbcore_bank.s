.include "telestrat.inc"

.export usbcore_check_bank

.import bank_test_byte

; Check that the bank of usbcore can be written (RAM bank), and display an error if not.
; The table of the devices is not modified.
; Returns C=0 if the bank is writable, C=1 if not. Modifies A, X, Y
.proc usbcore_check_bank
    ; Both values : one of them could already be in the byte
    lda     #$55
    sta     bank_test_byte
    cmp     bank_test_byte
    bne     @not_writable

    lda     #$AA
    sta     bank_test_byte
    cmp     bank_test_byte
    bne     @not_writable

    clc
    rts

@not_writable:
    lda     #<str_not_writable
    ldy     #>str_not_writable
    .byt 00, XWSTR0
    sec
    rts
.endproc

.rodata

str_not_writable:
    .byte "usbcore: must be in a RAM bank", $0D, $0A, 0
