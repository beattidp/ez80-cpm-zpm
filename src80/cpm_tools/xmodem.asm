; XMODEM.ASM - XMODEM Checksum (128-byte) for eZ80F91 CP/M 2.2
; Strict Intel 8080 mnemonics for DRI ASM.COM.
; Usage: XMODEM R [d:]FILE.EXT  or  XMODEM S [d:]FILE.EXT

BDOS    EQU     0005H
TFCB    EQU     005CH
FCB2    EQU     006CH
CR      EQU     0DH
LF      EQU     0AH
CTRLC   EQU     03H
SOH     EQU     01H
EOT     EQU     04H
ACK     EQU     06H
NAK     EQU     15H
CAN     EQU     18H

        ORG     0100H

START:
        LXI     SP,STACK
        LDA     TFCB+1
        CPI     'R'
        JZ      CHKFN
        CPI     'S'
        JNZ     USAGE
CHKFN:
        STA     MODE
        LDA     FCB2+1
        CPI     ' '
        JZ      USAGE

        ; Copy FCB2 (16 bytes) to TFCB and zero EX..CR
        LXI     H,FCB2
        LXI     D,TFCB
        MVI     B,16
CPFCB:
        MOV     A,M
        STAX    D
        INX     H
        INX     D
        DCR     B
        JNZ     CPFCB

        LXI     H,TFCB+16
        MVI     B,20
        XRA     A
ZRFCB:
        MOV     M,A
        INX     H
        DCR     B
        JNZ     ZRFCB

        LDA     MODE
        CPI     'R'
        JZ      DORECV
        JMP     DOSEND

USAGE:
        LXI     D,MSGUSE
        MVI     C,9
        CALL    BDOS
        JMP     0000H

; ------------------------------------------------------------------
; RECEIVE MODE
; ------------------------------------------------------------------
DORECV:
        LXI     D,TFCB
        MVI     C,19            ; DELETE FILE
        CALL    BDOS
        LXI     D,TFCB
        MVI     C,22            ; MAKE FILE
        CALL    BDOS
        CPI     0FFH
        JNZ     RECVRDY
        LXI     D,MSGCRT
        MVI     C,9
        CALL    BDOS
        JMP     0000H

RECVRDY:
        LXI     D,MSGREC
        MVI     C,9
        CALL    BDOS

        MVI     A,1
        STA     BLKNO
        XRA     A
        STA     ERRORS
        MVI     B,20            ; Up to 20 startup NAKs

RECVHS:
        MVI     A,NAK
        CALL    PUTCH
        MVI     C,3             ; ~3s wait
RECVHSW:
        CALL    GETCH
        JNC     RECVGOT1
        DCR     C
        JNZ     RECVHSW
        DCR     B
        JNZ     RECVHS
        JMP     ABORTTMO

RECVLOOP:
        MVI     C,10            ; ~10s wait for next packet
RECVW1:
        CALL    GETCH
        JNC     RECVGOT1
        DCR     C
        JNZ     RECVW1
        JMP     RECVERR

RECVGOT1:
        CPI     SOH
        JZ      RECVPKT
        CPI     EOT
        JZ      RECVEOT
        CPI     CAN
        JZ      ABORTCAN
        CPI     CTRLC
        JZ      ABORTCAN
        JMP     RECVERR

RECVPKT:
        CALL    GETCH           ; blk
        JC      RECVERR
        STA     RXBLK
        CALL    GETCH           ; ~blk
        JC      RECVERR
        MOV     B,A
        LDA     RXBLK
        XRA     B
        CPI     0FFH
        JNZ     RECVERR

        LXI     H,PKTBUF
        MVI     B,128
        MVI     C,0             ; checksum
RECVDATA:
        CALL    GETCH
        JC      RECVERR
        MOV     M,A
        ADD     C
        MOV     C,A
        INX     H
        DCR     B
        JNZ     RECVDATA

        CALL    GETCH           ; rx checksum
        JC      RECVERR
        CMP     C
        JNZ     RECVERR

        ; Check block number
        LDA     BLKNO
        MOV     B,A
        LDA     RXBLK
        CMP     B
        JZ      RECVWRITE
        DCR     B
        CMP     B
        JZ      RECVDUP
        JMP     RECVERR

RECVWRITE:
        LXI     D,PKTBUF
        MVI     C,26            ; SET DMA
        CALL    BDOS
        LXI     D,TFCB
        MVI     C,21            ; WRITE SEQ
        CALL    BDOS
        ORA     A
        JZ      RECVNEXT
        MVI     A,CAN
        CALL    PUTCH
        LXI     D,MSGFUL
        MVI     C,9
        CALL    BDOS
        JMP     0000H

RECVNEXT:
        LDA     BLKNO
        INR     A
        STA     BLKNO
        XRA     A
        STA     ERRORS
RECVDUP:
        MVI     A,ACK
        CALL    PUTCH
        JMP     RECVLOOP

RECVERR:
        CALL    PURGE
        LDA     ERRORS
        INR     A
        STA     ERRORS
        CPI     10
        JNC     ABORTERR
        MVI     A,NAK
        CALL    PUTCH
        JMP     RECVLOOP

RECVEOT:
        MVI     A,ACK
        CALL    PUTCH
        LXI     D,TFCB
        MVI     C,16            ; CLOSE FILE
        CALL    BDOS
        LXI     D,MSGOK
        MVI     C,9
        CALL    BDOS
        JMP     0000H

; ------------------------------------------------------------------
; SEND MODE
; ------------------------------------------------------------------
DOSEND:
        LXI     D,TFCB
        MVI     C,15            ; OPEN FILE
        CALL    BDOS
        CPI     0FFH
        JNZ     SENDRDY
        LXI     D,MSGFNF
        MVI     C,9
        CALL    BDOS
        JMP     0000H

SENDRDY:
        LXI     D,MSGSND
        MVI     C,9
        CALL    BDOS

        MVI     B,60            ; Wait up to 60s for initial NAK
SENDHS:
        CALL    GETCH
        JC      SENDHSN
        CPI     NAK
        JZ      SENDGO
        CPI     CAN
        JZ      ABORTCAN
        CPI     CTRLC
        JZ      ABORTCAN
SENDHSN:
        DCR     B
        JNZ     SENDHS
        JMP     ABORTTMO

SENDGO:
        MVI     A,1
        STA     BLKNO

SENDLOOP:
        LXI     D,PKTBUF
        MVI     C,26            ; SET DMA
        CALL    BDOS
        LXI     D,TFCB
        MVI     C,20            ; READ SEQ
        CALL    BDOS
        ORA     A
        JNZ     SENDEOT

        MVI     A,10
        STA     ERRORS

SENDTRY:
        MVI     A,SOH
        CALL    PUTCH
        LDA     BLKNO
        CALL    PUTCH
        CMA
        CALL    PUTCH

        LXI     H,PKTBUF
        MVI     B,128
        MVI     C,0
SENDDATA:
        MOV     A,M
        CALL    PUTCH
        ADD     C
        MOV     C,A
        INX     H
        DCR     B
        JNZ     SENDDATA

        MOV     A,C
        CALL    PUTCH

        MVI     C,10            ; ~10s wait for ACK/NAK
SENDWACK:
        CALL    GETCH
        JNC     SENDRACK
        DCR     C
        JNZ     SENDWACK
        JMP     SENDRETRY

SENDRACK:
        CPI     ACK
        JZ      SENDNEXT
        CPI     CAN
        JZ      ABORTCAN
        CPI     CTRLC
        JZ      ABORTCAN
        CPI     NAK
        JZ      SENDRETRY

SENDRETRY:
        LDA     ERRORS
        DCR     A
        STA     ERRORS
        JNZ     SENDTRY
        JMP     ABORTERR

SENDNEXT:
        LDA     BLKNO
        INR     A
        STA     BLKNO
        JMP     SENDLOOP

SENDEOT:
        MVI     B,10
SENDEOTL:
        MVI     A,EOT
        CALL    PUTCH
        MVI     C,3
SENDEOTW:
        CALL    GETCH
        JNC     SENDEOTR
        DCR     C
        JNZ     SENDEOTW
        JMP     SENDEOTN
SENDEOTR:
        CPI     ACK
        JZ      SENDDONE
        CPI     CAN
        JZ      ABORTCAN
SENDEOTN:
        DCR     B
        JNZ     SENDEOTL
        JMP     ABORTERR

SENDDONE:
        LXI     D,MSGOK
        MVI     C,9
        CALL    BDOS
        JMP     0000H

; ------------------------------------------------------------------
; ABORT HANDLERS
; ------------------------------------------------------------------
ABORTCAN:
        LXI     D,MSGCAN
        MVI     C,9
        CALL    BDOS
        JMP     0000H

ABORTTMO:
        MVI     A,CAN
        CALL    PUTCH
        LXI     D,MSGTMO
        MVI     C,9
        CALL    BDOS
        JMP     0000H

ABORTERR:
        MVI     A,CAN
        CALL    PUTCH
        LXI     D,MSGERR
        MVI     C,9
        CALL    BDOS
        JMP     0000H

; ------------------------------------------------------------------
; DIRECT 8-BIT UART0 I/O (eZ80 IN0/OUT0 opcodes)
; ------------------------------------------------------------------
; PUTCH: Transmit byte in A. Preserves BC, DE, HL.
PUTCH:
        PUSH    PSW
PUTCHW:
        DB      0EDH, 38H, 0C5H ; IN0 A,(UART0_LSR)
        ANI     20H             ; THRE
        JZ      PUTCHW
        POP     PSW
        DB      0EDH, 39H, 0C0H ; OUT0 (UART0_THR),A
        RET

; GETCH: Timed RX (~1s at 50MHz). Returns C=0,A=byte or C=1 timeout.
; Preserves BC, DE, HL.
GETCH:
        PUSH    B
        PUSH    D
        MVI     D,10
GETCHO:
        LXI     B,0FFFFH
GETCHI:
        DB      0EDH, 38H, 0C5H ; IN0 A,(UART0_LSR)
        ANI     01H             ; DR
        JNZ     GETCHOK
        DCX     B
        MOV     A,B
        ORA     C
        JNZ     GETCHI
        DCR     D
        JNZ     GETCHO
        POP     D
        POP     B
        STC
        RET
GETCHOK:
        DB      0EDH, 38H, 0C0H ; IN0 A,(UART0_RBR)
        POP     D
        POP     B
        ORA     A               ; Clear Carry
        RET

; PURGE: Drain RX until ~0.2s quiet. Preserves BC, DE, HL.
PURGE:
        PUSH    B
PURGEL:
        LXI     B,0FFFFH
PURGEW:
        DB      0EDH, 38H, 0C5H ; IN0 A,(UART0_LSR)
        ANI     01H
        JNZ     PURGEGOT
        DCX     B
        MOV     A,B
        ORA     C
        JNZ     PURGEW
        POP     B
        RET
PURGEGOT:
        DB      0EDH, 38H, 0C0H ; IN0 A,(UART0_RBR)
        JMP     PURGEL

; ------------------------------------------------------------------
; MESSAGES & BUFFERS
; ------------------------------------------------------------------
MSGUSE: DB      'USAGE: XMODEM R|S [D:]FILE.EXT',CR,LF,'$'
MSGCRT: DB      'CANNOT CREATE FILE',CR,LF,'$'
MSGFNF: DB      'FILE NOT FOUND',CR,LF,'$'
MSGFUL: DB      CR,LF,'DISK FULL',CR,LF,'$'
MSGREC: DB      'XMODEM RECEIVE...',CR,LF,'$'
MSGSND: DB      'XMODEM SEND...',CR,LF,'$'
MSGOK:  DB      CR,LF,'OK',CR,LF,'$'
MSGCAN: DB      CR,LF,'CANCELLED',CR,LF,'$'
MSGTMO: DB      CR,LF,'TIMEOUT',CR,LF,'$'
MSGERR: DB      CR,LF,'TOO MANY ERRORS',CR,LF,'$'

MODE:   DS      1
BLKNO:  DS      1
RXBLK:  DS      1
ERRORS: DS      1
PKTBUF: DS      128
        DS      64
STACK:
        END     START
