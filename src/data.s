; Variables of usbcore, in the bank itself : it must be a RAM bank

.include "telestrat.inc"
.include "src/usbcore.inc"

.export bank_test_byte, usb_device_count, usb_devices, usb_config_buffer

.data

bank_test_byte:
    .byte 0

; Number of entries used in usb_devices
usb_device_count:
    .byte 0

usb_devices:
    .res .sizeof(usb_device_struct) * USBCORE_MAX_DEVICES

.bss

; Configuration descriptor, only used during the enumeration
usb_config_buffer:
    .res USB_CONFIG_BUFFER_SIZE

