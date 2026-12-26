.include "telestrat.inc"
.include "usb.inc"
.include "src/usbcore.inc"

.export usbcore_enumerate, usbcore_add_device, usb_print_detected, usb_next_device, read_interface_class

; usblib
.import usb_device_open
.import usb_control

.import usb_print_class
.import usb_device_count, usb_devices, usb_config_buffer
.import serial_close
.import keyboard_ready
.import hub_scan, hub_low_speed_count, usb_read_config



; .define CH376_USB_SPEED_FULL_12MBPS 0x00
; .define CH376_USB_SPEED_FULL_1_5MBPS 0x01
; .define CH376_USB_SPEED_LOW_1_5MBPS 0x02

; .define USB_CLASS_USE_CLASS_INFO        0x00  // Utilise les informations d'interface
; .define USB_CLASS_AUDIO                 0x01
; .define USB_CLASS_COMM                  0x02  // Communication (CDC)
; .define USB_CLASS_HID                   0x03  // Human Interface Device
; .define USB_CLASS_PHYSICAL              0x05
; .define USB_CLASS_IMAGE                 0x06  // Image (scanners, caméras)
; .define USB_CLASS_PRINTER               0x07
; .define USB_CLASS_MASS_STORAGE          0x08  // Stockage de masse (clés USB, disques)
; .define USB_CLASS_HUB                   0x09
; .define USB_CLASS_CDC_DATA              0x0A  // CDC-Data
; .define USB_CLASS_SMART_CARD            0x0B
; .define USB_CLASS_CONTENT_SECURITY      0x0D
; .define USB_CLASS_VIDEO                 0x0E
; .define USB_CLASS_PERSONAL_HEALTHCARE    0x0F
; .define USB_CLASS_AUDIO_VIDEO           0x10
; .define USB_CLASS_BILLBOARD             0x11
; .define USB_CLASS_USB_TYPE_C_BRIDGE     0x12
; .define USB_CLASS_DIAGNOSTIC_DEVICE     0xDC
; .define USB_CLASS_WIRELESS_CONTROLLER   0xE0
; .define USB_CLASS_MISC                  0xEF
; .define USB_CLASS_APP_SPECIFIC          0xFE
; .define USB_CLASS_VENDOR_SPECIFIC       0xFF


; Detect the USB device connected to the CH376 and store it in the table of the devices (RAM bank).
; If it is a hub, the devices connected to its ports are added (hub.s). Nothing is displayed.
; Modifies A, X, Y, RES, RESB
.proc usbcore_enumerate
    ; Forget the devices of the previous enumeration
    lda     #$00
    sta     usb_device_count

    ; The reset of the bus stops the cable and the keyboard
    sta     keyboard_ready
    sta     hub_low_speed_count
    jsr     serial_close

    ; Reset the USB bus, then give the address USB_DEVICE_ADDRESS to the device
    jsr     usb_device_open
    bne     @end ; No device, or it does not answer
    lda     #USB_DEVICE_ADDRESS
    jsr     usbcore_add_device

    lda     usb_device_count
    beq     @end
    lda     usb_devices + usb_device_struct::class
    cmp     #HUB_CLASS
    bne     @end
    lda     #HUB_ADDRESS
    sta     usb_devices + usb_device_struct::address
    jmp     hub_scan
@end:
    rts
.endproc

; Read the descriptors of the device which is selected and store it in the table.
; Nothing is added if there is no valid device descriptor, or if the table is full.
; Input : A = address of the device
.proc usbcore_add_device
    sta     new_address
    lda     usb_device_count
    cmp     #USBCORE_MAX_DEVICES
    bcs     @full

    ; usb_device_ptr = first free entry
    tax
    lda     #<usb_devices
    sta     usb_device_ptr
    lda     #>usb_devices
    sta     usb_device_ptr + 1
@next_entry:
    dex
    bmi     @entry_found
    jsr     usb_next_device
    jmp     @next_entry
@full:
    rts
@entry_found:

    ; The device descriptor is written directly in the entry
    clc
    lda     usb_device_ptr
    adc     #usb_device_struct::descriptor
    sta     RESB
    lda     usb_device_ptr + 1
    adc     #$00
    sta     RESB + 1
    lda     #<request_device
    ldx     #>request_device
    jsr     usb_control
    bne     @end
    cpy     #USB_DEVICE_DESCRIPTOR_LENGTH
    bne     @end

    ldy     #usb_device_struct::descriptor + USB_DESCR_TYPE
    lda     (usb_device_ptr),y
    cmp     #USB_DESCR_DEVICE
    bne     @end

    ldy     #usb_device_struct::descriptor + USB_DESCR_CLASS
    lda     (usb_device_ptr),y
    bne     @store_class
    jsr     read_interface_class ; Class 0 : it is given by the interfaces
@store_class:
    ldy     #usb_device_struct::class
    sta     (usb_device_ptr),y

    ldy     #usb_device_struct::address
    lda     new_address
    sta     (usb_device_ptr),y

    ; The entry is complete : count it
    inc     usb_device_count
@end:
    rts
.endproc

; Read the configuration descriptor and look for the first interface
; Returns A = class of this interface, 0 if it is not found. Modifies X, Y, RES, RESB
.proc read_interface_class
    jsr     usb_read_config
    bne     @not_found
    sty     usb_tmp ; Number of bytes received

    ; The first byte of each descriptor is its length
    ldx     #$00
@next_descriptor:
    txa
    clc
    adc     #USB_INTERFACE_CLASS
    bcs     @not_found
    cmp     usb_tmp
    bcs     @not_found ; No room left for an interface descriptor
    lda     usb_config_buffer + USB_DESCR_TYPE,x
    cmp     #USB_DESCR_INTERFACE
    beq     @found
    lda     usb_config_buffer,x
    beq     @not_found ; Invalid length : it would loop forever
    txa
    clc
    adc     usb_config_buffer,x
    tax
    bcc     @next_descriptor
@not_found:
    lda     #$00
    rts
@found:
    lda     usb_config_buffer + USB_INTERFACE_CLASS,x
    rts
.endproc

; Display one line for each device of the table
.proc usb_print_detected
    lda     usb_device_count
    beq     @out
    sta     usb_remaining
    lda     #<usb_devices
    sta     usb_device_ptr
    lda     #>usb_devices
    sta     usb_device_ptr + 1

@next_device:
    lda     #<str_usb
    ldy     #>str_usb
    .byt 00, XWSTR0
    jsr     usb_print_class
    lda     #<str_detected
    ldy     #>str_detected
    .byt 00, XWSTR0
    jsr     usb_next_device
    dec     usb_remaining
    bne     @next_device
@end:
    lda     hub_low_speed_count
    beq     @out
    lda     #<str_low_speed
    ldy     #>str_low_speed
    .byt 00, XWSTR0
@out:
    rts
.endproc

; usb_device_ptr = next entry of the table. Modifies A
.proc usb_next_device
    clc
    lda     usb_device_ptr
    adc     #.sizeof(usb_device_struct)
    sta     usb_device_ptr
    bcc     @end
    inc     usb_device_ptr + 1
@end:
    rts
.endproc

.rodata
request_device: ; GET_DESCRIPTOR device
    .byte $80, $06, $00, USB_DESCR_DEVICE, $00, $00, USB_DEVICE_DESCRIPTOR_LENGTH, $00

str_usb:
    .asciiz "USB "
str_detected:
    .byte " detected", $0D, $0A, 0
str_low_speed:
    .byte "USB hub: low speed device not supported", $0D, $0A, 0

.bss
new_address:
    .res 1







; buf_256:
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0
;     .byte 0,0,0,0,0,0,0,0


; #include <stdio.h>
; #include <conio.h>
; #include <peekpoke.h>

; #include "../../ch376-lib/master/src/include/ch376.h" 
; extern unsigned char ch376_get_descr();
; extern unsigned char ch376_reset_all();
; //void usb_hub() ;


; #define CH376_COMMAND 0x341
; #define CH376_DATA 0x340

; unsigned char descr_buf[18];
; extern unsigned char ch376_wait_response();

; void pressakey() {
;     printf("Press a key\n");
;     cgetc();
; }


; //extern void debug ();

; // http://en.pudn.com/download/tag/id/15884/p/7.html
; /*
; 0 	bLength 	1 	Number 	

; Size of the Descriptor in Bytes (18 bytes)
; 1 	bDescriptorType 	1 	Constant 	

; Device Descriptor (0x01)
; 2 	bcdUSB 	2 	BCD 	

; USB Specification Number which device complies too.
; 4 	bDeviceClass 	1 	Class 	

; Class Code (Assigned by USB Org)

; If equal to Zero, each interface specifies it’s own class code

; If equal to 0xFF, the class code is vendor specified.

; Otherwise field is valid Class Code.
; 5 	bDeviceSubClass 	1 	SubClass 	

; Subclass Code (Assigned by USB Org)
; 6 	bDeviceProtocol 	1 	Protocol 	

; Protocol Code (Assigned by USB Org)
; 7 	bMaxPacketSize 	1 	Number 	

; Maximum Packet Size for Zero Endpoint. Valid Sizes are 8, 16, 32, 64
; 8 	idVendor 	2 	ID 	

; Vendor ID (Assigned by USB Org)
; 10 	idProduct 	2 	ID 	

; Product ID (Assigned by Manufacturer)
; 12 	bcdDevice 	2 	BCD 	

; Device Release Number
; 14 	iManufacturer 	1 	Index 	

; Index of Manufacturer String Descriptor
; 15 	iProduct 	1 	Index 	

; Index of Product String Descriptor
; 16 	iSerialNumber 	1 	Index 	

; Index of Serial Number String Descriptor
; 17 	bNumConfigurations 	1 	Integer 	

; Number of Possible Configurations

;     The bcdUSB field reports the highest version of USB the device supports. The value is in binary coded decimal with a format of 0xJJMN where JJ is the major version number, M is the minor version number and N is the sub minor version number. e.g. USB 2.0 is reported as 0x0200, USB 1.1 as 0x0110 and USB 1.0 as 0x0100.

;     The bDeviceClass, bDeviceSubClass and bDeviceProtocol are used by the operating system to find a class driver for your device. Typically only the bDeviceClass is set at the device level. Most class specifications choose to identify itself at the interface level and as a result set the bDeviceClass as 0x00. This allows for the one device to support multiple classes.

;     The bMaxPacketSize field reports the maximum packet size for endpoint zero. All devices must support endpoint zero.

;     The idVendor and idProduct are used by the operating system to find a driver for your device. The Vendor ID is assigned by the USB-IF.

;     The bcdDevice has the same format than the bcdUSB and is used to provide a device version number. This value is assigned by the developer.

;     Three string descriptors exist to provide details of the manufacturer, product and serial number. There is no requirement to have string descriptors. If no string descriptor is present, a index of zero should be used.

;     bNumConfigurations defines the number of configurations the device supports at its current speed.

; */




; unsigned char devcount=0;

; unsigned char display_descr() {

;     unsigned char val,length,type,i;
;     unsigned char class;

;     POKE(CH376_COMMAND, CH376_SET_USB_ADDR);
;     POKE(CH376_DATA,0);
;     devcount++;
;     printf("Set usb address, devcount : %d\n",devcount);
    
;     POKE(CH376_COMMAND,CH376_CMD_SET_ADDR); // 0x45
;     POKE(CH376_DATA,devcount);
;     val=PEEK(CH376_DATA);
;     val=ch376_wait_response();
;     if (val==0x0d || val==0x14) {
;         // Set current address we talk with
;         POKE(CH376_COMMAND,CH376_SET_USB_ADDR); // 13
;         POKE(CH376_DATA,devcount);
;         ch376_get_descr(1);
;         // Get descr
;         POKE(CH376_COMMAND,CH376_CMD_RD_USB_DATA0);
;         length=PEEK(CH376_DATA);
;         for ( i = 0; i < length; i ++ ) descr_buf[i]=PEEK(CH376_DATA) ;

;         if (length!=18) {
;             printf("Invalid descv length : %d\n",length);
;             return 0xff;
;         }
        
        
        

;         printf("bLength: %d\n",descr_buf[0]);

;         printf("bDescriptorType: %d",descr_buf[1]);
;         if (descr_buf[1]==0x21)
;             printf("(HID Device)\n");
;         else
;         {
;             printf("\n");
;         }
    
;         printf("bcdUSB: 0x%02X%02X\n",descr_buf[3],descr_buf[2]);
;         class=descr_buf[4];
;         printf("bDeviceClass: %d\n",descr_buf[4]);
;         printf("bDeviceSubClass: %d\n",descr_buf[5]);
;         printf("bDeviceProtocol: %d\n",descr_buf[6]);        
;         printf("bMaxPacketSize: 0x%02X\n",descr_buf[7]);
;         printf("idVendor: 0x%02X%02X\n",descr_buf[9],descr_buf[8]);
;         printf("idProduct: 0x%02X%02X\n",descr_buf[11],descr_buf[10]);        
;         //400 OUT cmd,&49:OUT dat,1 'Select config 1
;         //410 GOSUB 140
;         POKE(CH376_COMMAND,0x49);
;         POKE(CH376_DATA,1);
;         val=ch376_wait_response();
;         return class;
        


        
;     }
;     else
;     {
;         printf("Error wait_response : %d\n",val);
;     }

; }

; unsigned char	mCH375Init( )
; {
; 	unsigned char	c, i;

;     POKE(CH376_COMMAND,CH376_CMD_SET_USB_MODE);
;     POKE(CH376_DATA,6);

; 	for ( i = 0xff; i != 0; i -- ) {  
; 		c=PEEK(CH376_COMMAND);
; 		if ( c == CH376_RET_SUCCESS ) break; 
; 	}
; 	if ( i != 0 ) return( CH376_INT_SUCCESS );  
; 	else return( 0xff );  
; }

; void usb_hub() {
;     unsigned char portcount=4;
;     unsigned char val,token=0;
;     static unsigned char i=0;
;     unsigned char length=0;
;     unsigned char hubstatus=0;
;     unsigned char port=0;
;     for (i=1;i<=portcount;i++) {

;     /*
; 720 'HUB HANDLING CODE --------------------------------------------------------
; 730 PRINT"DEVICE ";DEVCOUNT;" IS A HUB, ENUMERATING IT"
; 740 ' TODO read the configuration descriptor to get port count
; 750 portcount = 4:token=0
; 760 FOR i=1 TO portcount
; 770 'power on each port
; 780 OUT cmd,&2C:OUT dat,&8 ' Send data to the CH376 for the request, requests are always 8 bytes
; 790 OUT dat,&23 ' bmRequesType = SET PORT FEATURE
; 800 OUT DAT,3 ' bRequest = SET FEATURE
; 810 OUT dat,8:OUT dat,0 ' wValue = PORT_POWER
; 820 OUT dat,i:OUT dat, 0 ' wIndex = port index (1 to 4 for a 4 port hub)
; 830 OUT dat,0:OUT dat,0 ' wLength = 0 (no data)
; 840 OUT cmd,&4E:OUT dat,token:OUT dat,&D ' Do a control transfer
; 850 token = token XOR &80 ' prepare for next transaction
; 860 GOSUB 140 ' Wait for operation to complete
; 870 NEXT i
; */

;         printf("Power on port %d\n",i);
;         // Send data to the CH376 for the request, requests are always 8 bytes
;         POKE(CH376_COMMAND,CH376_WR_USB_DATA);
;         POKE(CH376_DATA,8);
;         POKE(CH376_DATA,0x23); // bmRequesType = SET PORT FEATURE
;         POKE(CH376_DATA,3); // ' bRequest = SET FEATURE
;         POKE(CH376_DATA,8); // 'wValue = PORT_POWER
;         POKE(CH376_DATA,0); // 'wValue = PORT_POWER
;         //  wIndex = port index (1 to 4 for a 4 port hub)
;         POKE(CH376_DATA,i);
;         POKE(CH376_DATA,0);
;         // wLength = 0 (no data)
;         POKE(CH376_DATA,0);
;         POKE(CH376_DATA,0);
;         //  Do a control transfer
;         POKE(CH376_COMMAND,0x4E);
;         POKE(CH376_DATA,token);
;         POKE(CH376_DATA,0x0d);
;         //token = token XOR &80 ' prepare for next transaction
;         token = token ^ 0x80; // prepare for next transaction
;         val=ch376_wait_response();
;         if (val!=0x14 && val!=0x1D)
;             printf("Error val %d\n",val);
;         }



; /*

; 880 ' Ok, now all port are powered up and we should start getting notifications for new connected devices
; 890 OUT cmd,&4E:OUT dat,token:OUT dat,&19 ' Read transaction on endpoint 1 (interrupt endpoint)
; 900 GOSUB 140
; */
;         POKE(CH376_COMMAND,0x4E);
;         POKE(CH376_DATA,token);
;         POKE(CH376_DATA,0x19);
;         val=ch376_wait_response();
;         if (val!=0x14 && val!=0x1D) {
;             printf("Error val %d\n",val);
;         }


; /*
; 910 OUT cmd,&27 ' Read the result
; 920 ln=INP(dat):'PRINT"Received ";ln;" bytes"
; 930 ' The reply is a bitfield where bit 0 is the global status and bits 1 to N are the status for each port. Each set bit is a port with a device connected
; 940 hubstatus=INP(dat):port = 0
; 950 PRINT "Initial value: ";HEX$(hubstatus, 2)
; 960 hubstatus = hubstatus AND &FE
; 970 hubstatus=UNT(hubstatus/2):port = port + 1
; 980 PRINT "Scanning port ";port;" hubstatus ";HEX$(hubstatus,2)
; 990 IF hubstatus AND 1 THEN PRINT "Device found on port ";port:GOSUB 1030
; 1000 hubstatus = hubstatus AND &FE
; 1010 IF hubstatus <> 0 THEN GOTO 970
; 1020 END
; */

;         POKE(CH376_COMMAND,CH376_CMD_RD_USB_DATA0); 

;         length=PEEK(CH376_DATA);
;         printf("Received %d bytes\n",length);
;         // ' The reply is a bitfield where bit 0 is the global status and bits 1 to N are the status for each port. Each set bit is a port with a device connected
;         hubstatus=PEEK(CH376_DATA);
;         port=0;
;         printf("Hubstatus Initial value %d\n", hubstatus);
;         hubstatus=hubstatus&0xfe;
;         printf("Hubstatus with 0xfe %d\n", hubstatus);

; /*

; > Rien sur le hub | 00000010 (2)
; > 
; > port 1 | 00010010 (18)
; > 
; > Port 2 | 00001010 (10)
; > 
; > Port 3 | 00000110 (6)
; > 
; > A partir du port4| tout le temps 2 (Pb d'init d'allumage des ports, apparemment non
; > 
; > port 1&2 | 00011010 (26)
; > port 1&3 | 00010110 (22)
; > port 2&3 | 00001110 (14)
; > 
; */

;         while (port!=4) {
;             hubstatus=hubstatus/2;
;             printf("Hubstatus with /2 %d\n", hubstatus);
;             port++;
;             port=3;
;             printf("Scanning port %d hubstatus %d\n",port,hubstatus);
;             //if (hubstatus&1) {
;             if (port==3) {
;                 printf("Device found on port %d\n",port);
;                 POKE(CH376_COMMAND,CH376_WR_USB_DATA);
;                 POKE(CH376_DATA,0x08);
;                 POKE(CH376_DATA,0x23);
;                 POKE(CH376_DATA,0x3);
;                 POKE(CH376_DATA,0x4);
;                 POKE(CH376_DATA,0x0);
;                 POKE(CH376_DATA,port);
;                 POKE(CH376_DATA,0);

;                 POKE(CH376_DATA,0);
;                 POKE(CH376_DATA,0);

;                 POKE(CH376_COMMAND,0x4E);
;                 POKE(CH376_DATA,token);
;                 POKE(CH376_DATA,0x0d);
;                 token = token ^ 0x80; // prepare for next transaction
;                 val=ch376_wait_response();
;                 if (val==0x14 || val==0x1D) {
;                     pressakey();
;                     for (i=0;i<255;i++); // Wait
;                     display_descr();
;                 }
;                 else {/*
; 1040 OUT cmd,&2C:OUT dat,&8 ' Prepare a control transfer
; 1050 OUT dat,&23 ' bmRequestType = Set Port Feature
; 1060 OUT dat,&3 ' Set feature
; 1070 OUT dat,&4:OUT dat,&0 ' Port reset
; 1080 OUT dat,port:OUT dat,0 ' Port index
; 1090 OUT dat,0: OUT dat, 0 ' No data
; 1091 OUT cmd,&4E:OUT dat,token:OUT dat,&D
; 1100 token=token XOR &80:GOSUB 140
; 1110 FRAME:FRAME:FRAME:FRAME:FRAME ' Wait a bit for port reset
; */
;                 printf("Reset error val 0x4E (ISSUE_TKN_X)%d\n",val);
;                 }
;             }

;             hubstatus=hubstatus&0xfe;
;             if (hubstatus==0) break;
;             if (port==portcount) break;
        
;     /*
; 1030 ' Reset the port then enumerate the device --------------------------------
; 1040 OUT cmd,&2C:OUT dat,&8 ' Prepare a control transfer
; 1050 OUT dat,&23 ' bmRequestType = Set Port Feature
; 1060 OUT dat,&3 ' Set feature
; 1070 OUT dat,&4:OUT dat,&0 ' Port reset
; 1080 OUT dat,port:OUT dat,0 ' Port index
; 1090 OUT dat,0: OUT dat, 0 ' No data
; 1091 OUT cmd,&4E:OUT dat,token:OUT dat,&D
; 1100 token=token XOR &80:GOSUB 140
; 1110 FRAME:FRAME:FRAME:FRAME:FRAME ' Wait a bit for port reset
; 1111 ' TODO do a "get port status" and check at least the lowspeed/highseed bits, if either is set, we need to do a "set device speed" to go to usb1 speeds?
; 1112 'Get Port status: request type A3, GET FEATURE, value 0, index=port, wLength=4
; 1120 GOSUB 190 ' Now we can enumerate the device
; 1130 RETURN
; */
;     }



; /*
; 880 ' Ok, now all port are powered up and we should start getting notifications for new connected devices
; 890 OUT cmd,&4E:OUT dat,token:OUT dat,&19 ' Read transaction on endpoint 1 (interrupt endpoint)
; 900 GOSUB 140
; 910 OUT cmd,&27 ' Read the result
; 920 ln=INP(dat):'PRINT"Received ";ln;" bytes"
; 930 ' The reply is a bitfield where bit 0 is the global status and bits 1 to N are the status for each port. Each set bit is a port with a device connected
; 940 hubstatus=INP(dat):port = 0
; 950 PRINT "Initial value: ";HEX$(hubstatus, 2)
; 960 hubstatus = hubstatus AND &FE
; 970 hubstatus=UNT(hubstatus/2):port = port + 1
; 980 PRINT "Scanning port ";port;" hubstatus ";HEX$(hubstatus,2)
; 990 IF hubstatus AND 1 THEN PRINT "Device found on port ";port:GOSUB 1030
; 1000 hubstatus = hubstatus AND &FE
; 1010 IF hubstatus <> 0 THEN GOTO 970
; 1020 END
; 1030 ' Reset the port then enumerate the device --------------------------------
; 1040 OUT cmd,&2C:OUT dat,&8 ' Prepare a control transfer
; 1050 OUT dat,&23 ' bmRequestType = Set Port Feature
; 1060 OUT dat,&3 ' Set feature
; 1070 OUT dat,&4:OUT dat,&0 ' Port reset
; 1080 OUT dat,port:OUT dat,0 ' Port index
; 1090 OUT dat,0: OUT dat, 0 ' No data
; 1091 OUT cmd,&4E:OUT dat,token:OUT dat,&D
; 1100 token=token XOR &80:GOSUB 140
; 1110 FRAME:FRAME:FRAME:FRAME:FRAME ' Wait a bit for port reset
; 1111 ' TODO do a "get port status" and check at least the lowspeed/highseed bits, if either is set, we need to do a "set device speed" to go to usb1 speeds?
; 1112 'Get Port status: request type A3, GET FEATURE, value 0, index=port, wLength=4
; 1120 GOSUB 190 ' Now we can enumerate the device
; 1130 RETURN
; */


; }

; void ch376_set_address_storage() {
;     unsigned char val;
;     POKE(CH376_COMMAND,0x45);
;     POKE(CH376_DATA,2);
;     val=ch376_wait_response();
; }


; void list_usb_address() {
;     unsigned char class,val;

;     POKE(CH376_COMMAND,CH376_CMD_SET_USB_MODE);
;     POKE(CH376_DATA,7);
;     mCH375Init( );
;     class = display_descr();
;     if (class==9) {
;         printf("Usb hub\n");
;         POKE(CH376_COMMAND,0x49); // SET_CONFIG
;         POKE(CH376_DATA,1);
;         val=ch376_wait_response();
;         if (val==0x14 || val==0x1D)
;             printf("Set config hub : OK\n");
;         else
;             printf("Set config hub : ERROR\n");
;         //49H 	SET_CONFIG
;         usb_hub();
; }




;     //230 OUT cmd,&45:OUT dat,DEVCOUNT:v=INP(dat) ' USB address
; //240 GOSUB 140
; //250 OUT cmd,&13:OUT dat,DEVCOUNT
; }



; void all()  {
;     printf("Connect\n");
;     POKE(CH376_COMMAND,CH376_CMD_SET_USB_MODE);
;     POKE(CH376_DATA,CH376_ARG_SET_USB_HOST_RESET_USB_BUS);
; }

; void menu(){
;     clrscr();
;     printf("1-descr\n");
;     printf("2-Reset ch376\n");
;     printf("3-Set address storage\n");
;     printf("4-Reset dev count\n");
; }



; main(int argc, unsigned char *argv[]) { 

;     unsigned char length,i;
;     unsigned char verbose=0;
;     unsigned char init=0;
;     unsigned char key=0;
;     unsigned char display_menu=1;
;     if (argc==2) {
;         if (argv[1]=="-v") verbose=1;
;         if (argv[1]=="-i") init=1;
       
;     }

    
;     while (1) {
;         if (display_menu==1) menu();
;         display_menu=0;
;         key=cgetc();
;         if (key==27) {
;             break;
;         }
;         if (key=='1') {
;             devcount=0;
;             list_usb_address();
;             pressakey();
;             display_menu=1;
;             // Reset devcount

;         }
;         if (key=='2') {
;             ch376_reset_all();
;             printf("Reset ... Press a key\n");
;             pressakey();
;             display_menu=1;
;             devcount=0;
;         }
;         if (key=='3') {
;             ch376_set_address_storage();
;             pressakey();
;             display_menu=1;
;             devcount=0;
;         } 
;         if (key=='4') {
;             devcount=0;
;             pressakey();
;             display_menu=1;
;             devcount=0;
;         }
;     }

;     //}
; /*
;     printf("Usb 2:\n");
;    // debug();
;     POKE(CH376_COMMAND,CH376_CMD_SET_USB_MODE);
;     POKE(CH376_DATA,7);
;     mCH375Init( );

;     ch376_get_descr( 1 );
;     POKE(CH376_COMMAND,CH376_CMD_RD_USB_DATA0);
;     length=PEEK(CH376_DATA);
;     //printf("Length : %d\n",len//gth);
;     //for ( i = 0; i < length; i ++ ) printf( "%02X,", (unsigned int)PEEK(CH376_DATA) );
;     for ( i = 0; i < length; i ++ ) descr_buf[i]=PEEK(CH376_DATA) ;
;     for ( i = 0; i < length; i ++ ) printf( "%02X,",descr_buf[i] );
; 	printf( "\n" );

;     printf("bLength: %d\n",descr_buf[0]);

;     printf("bDescriptorType: %d",descr_buf[1]);
;     if (descr_buf[1]==0x21)
;         printf("(HID Device)\n");
;     else
;     {
;             printf("\n");
;     }
    
;     printf("bcdUSB: 0x%02X%02X\n",descr_buf[3],descr_buf[2]);

;     printf("bDeviceClass: %d\n",descr_buf[4]);





;     printf("idVendor: 0x%02X%02X\n",descr_buf[9],descr_buf[8]);
;     printf("bMaxPacketSize: 0x%02X\n",descr_buf[7]);
    
;     printf("idProduct: 0x%02X%02X\n",descr_buf[11],descr_buf[10]);
;     */
; }
