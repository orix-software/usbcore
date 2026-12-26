; Table of the USB devices, kept in the RAM bank of usbcore (see data.s)

.define USB_DEVICE_DESCRIPTOR_LENGTH        18
.define USB_CONFIG_BUFFER_SIZE              255 ; maximum of usb_control (usblib)

.define USBCORE_MAX_DEVICES                 16

.struct usb_device_struct
    address         .byte       ; USB address given to the device
    class           .byte       ; Class of the device, or of its first interface if the device has no class
    descriptor      .res USB_DEVICE_DESCRIPTOR_LENGTH
.endstruct

; Hub (hub.s). The device of the port N has the address HUB_ADDRESS + N
.define HUB_ADDRESS                         5
.define HUB_CLASS                           $09
.define HUB_MAX_PORTS                       15  ; USBCORE_MAX_DEVICES - 1

; Features of a port
PORT_ENABLE             = 1
PORT_RESET              = 4
PORT_POWER              = 8
C_PORT_RESET            = 20

; Answer of GET_STATUS for a port : 2 bytes of status, 2 bytes of changes
.define hub_port_status                     usb_config_buffer
PORT_STATUS_CONNECTED   = %00000001     ; byte 0
PORT_STATUS_ENABLED     = %00000010     ; byte 0
PORT_STATUS_LOW_SPEED   = %00000010     ; byte 1
PORT_CHANGE_RESET       = %00010000     ; byte 2

; Offsets in the device descriptor
.define USB_DESCR_TYPE                      1
.define USB_DESCR_CLASS                     4
.define USB_DESCR_PACKET_SIZE               7   ; Endpoint 0
.define USB_DESCR_VENDOR                    8   ; 2 bytes
.define USB_DESCR_PRODUCT                   10  ; 2 bytes

; Offset in the configuration descriptor
.define USB_CONFIG_VALUE                    5

; Offset in the interface descriptor
.define USB_INTERFACE_CLASS                 5

; Page 0 : the kernel saves 16 bytes from VARLNG for each process
usb_device_ptr := VARLNG                        ; 2 bytes : entry in usb_devices
usb_tmp        := VARLNG + 2                    ; 1 byte
usb_remaining  := VARLNG + 3                    ; 1 byte : devices left to display
