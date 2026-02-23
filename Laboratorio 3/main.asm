; Created: 15/02/2026
; Modified: 16/02/2026
; Author: Angel21

.include "m328PBdef.inc"

;------------------------------------------REGISTROS---------------------------------------------------------------------

.def temp = r16
.def counter = r17          ; Contador binario de 4 bits (0-15) - Botones
.def counter_unidades = r18 ; Contador hexadecimal (0-9) - Timer0 UNIDADES
.def counter_decenas = r22  ; Contador de decenas (0-5)
.def timer_count = r19      ; Contador de interrupciones del timer (para 1 seg)
.def last_pinc = r20        ; Estado anterior de PINC para detectar flancos
.def display_flag = r21     ; Flag para multiplexado (0=unidades, 1=decenas)

;--------------------------------------- TABLA DE VECTORES DE INTERRUPCIÓN-----------------------------------------------

.org 0x0000
    rjmp RESET              ; Vector de RESET

.org 0x0008                 ; Vector PCINT1 (para PC0 y PC1 - botones)
    rjmp ISR_PCINT1

.org 0x001A                 ; Vector Timer1 Compare A (para multiplexado)
    rjmp ISR_TIMER1_COMPA

.org 0x0020                 ; Vector Timer0 Overflow
    rjmp ISR_TIMER0_OVF

; ------------------------------TABLA DE 7 SEGMENTOS (Cátodo Común) - 0-9------------------------------------------------

.org 0x0100
table7seg: 
    .DB 0x3F, 0x0A, 0x5D, 0x5B, 0x6A, 0x73, 0x77, 0x1A, 0x7F, 0x7A

;----------------------------- PROGRAMA PRINCIPAL-----------------------------------------

.org 0x0120
RESET:
    ; Deshabilitar comunicación serial
    ldi temp, 0x00
    sts UCSR0B, temp
    
    ; Inicializar stack pointer
    ldi temp, HIGH(RAMEND)
    out SPH, temp
    ldi temp, LOW(RAMEND)
    out SPL, temp

    ; Inicializar contadores en 0
    clr counter
    clr counter_unidades
    clr counter_decenas
    clr timer_count
    clr display_flag
    
    ; Inicializar last_pinc con estado actual (botones no presionados = 1)
    ldi last_pinc, 0xFF

    ; ========================================================================
    ; CONFIGURACIÓN DE PUERTOS
    ; ========================================================================
    
    ; PORTB: PB1-PB4 como salidas (D9-D12 para LEDs binarios)
    ldi temp, 0b00011110
    out DDRB, temp
    clr temp
    out PORTB, temp        
    
    ; PORTC: PC0 y PC1 como entradas (A0 y A1 para botones)
    ;        PC2 y PC3 como salidas (A2 y A3 para transistores)
    ldi temp, 0b00001100    
    out DDRC, temp
    
    ; Habilitar pull-ups internos en PC0 (A0) y PC1 (A1)
    ; Iniciar con transistor de UNIDADES activado (PC2=1, PC3=0)
    ldi temp, 0b00000111   
    out PORTC, temp
    
    ; PORTD: PD0-PD6 como salidas (TX1-D6 para displays de 7 segmentos)
    ldi temp, 0b01111111    ; PD0-PD6 como salidas
    out DDRD, temp
    clr temp
    out PORTD, temp         ; Display apagado inicialmente

    ; ========================================================================
    ; CONFIGURACIÓN DE TIMER0 (Contador de segundos)
    ; ========================================================================
    ; Prescaler 1024: 16MHz/1024 = 15625 Hz
    ; Overflow cada 16.384ms
    ; 61 interrupciones ? 1 segundo
    
    ldi temp, (1<<CS02) | (1<<CS00)  ; Prescaler 1024
    out TCCR0B, temp
    
    ; Habilitar interrupción por overflow del Timer0
    ldi temp, (1<<TOIE0)
    sts TIMSK0, temp

    ; ========================================================================
    ; CONFIGURACIÓN DE TIMER1 (Multiplexado de displays)
    ; ========================================================================
    ; Modo CTC (Clear Timer on Compare Match)
    ; Frecuencia de multiplexado: ~100 Hz (cada 10ms cambia de display)
    ; OCR1A = 16MHz / (8 * 100Hz) - 1 = 19999
    
    ldi temp, 0x00
    sts TCCR1A, temp
    
    ldi temp, (1<<WGM12) | (1<<CS11)  ; Modo CTC, prescaler 8
    sts TCCR1B, temp
    
    ; Configurar valor de comparación para ~10ms (100Hz)
    ldi temp, HIGH(19999)
    sts OCR1AH, temp
    ldi temp, LOW(19999)
    sts OCR1AL, temp
    
    ; Habilitar interrupción Compare Match A
    ldi temp, (1<<OCIE1A)
    sts TIMSK1, temp

    ; ========================================================================
    ; CONFIGURACIÓN DE INTERRUPCIONES PCINT
    ; ========================================================================
    
    ; Habilitar grupo PCINT1 (PCINT8-15) en PCICR
    ldi temp, (1<<PCIE1)
    sts PCICR, temp
    
    ; Habilitar específicamente PC0 (PCINT8) y PC1 (PCINT9) en PCMSK1
    ldi temp, (1<<PCINT8) | (1<<PCINT9)
    sts PCMSK1, temp
    
    ; Habilitar interrupciones globales
    sei

; ============================================================================
; LOOP PRINCIPAL
; ============================================================================
MAIN_LOOP:
    nop
    rjmp MAIN_LOOP

; ============================================================================
; RUTINA DE SERVICIO DE INTERRUPCIÓN - TIMER1 COMPARE A (Multiplexado)
; Se ejecuta cada ~10ms para alternar entre displays
; ============================================================================
ISR_TIMER1_COMPA:
    push temp
    in temp, SREG
    push temp
    push ZH
    push ZL
    push r23
    
    ; Verificar cuál display mostrar
    tst display_flag
    brne SHOW_DECENAS
    
SHOW_UNIDADES:
    ; Mostrar UNIDADES
    ; Apagar transistor de decenas (PC3=0), encender unidades (PC2=1)
    in temp, PORTC
    andi temp, 0b11110011    ; Limpiar PC2 y PC3
    ori temp, 0b00000100     ; PC2=1, PC3=0
    out PORTC, temp
    
    ; Cargar valor de unidades desde tabla
    ldi ZH, HIGH(table7seg<<1)
    ldi ZL, LOW(table7seg<<1)
    add ZL, counter_unidades
    ldi temp, 0
    adc ZH, temp
    lpm r23, Z
    out PORTD, r23
    
    ; Cambiar flag para próxima vez
    ldi display_flag, 1
    rjmp END_MUX_ISR
    
SHOW_DECENAS:
    ; Mostrar DECENAS
    ; Apagar transistor de unidades (PC2=0), encender decenas (PC3=1)
    in temp, PORTC
    andi temp, 0b11110011    ; Limpiar PC2 y PC3
    ori temp, 0b00001000     ; PC2=0, PC3=1
    out PORTC, temp
    
    ; Cargar valor de decenas desde tabla
    ldi ZH, HIGH(table7seg<<1)
    ldi ZL, LOW(table7seg<<1)
    add ZL, counter_decenas
    ldi temp, 0
    adc ZH, temp
    lpm r23, Z
    out PORTD, r23
    
    ; Cambiar flag para próxima vez
    clr display_flag
    
END_MUX_ISR:
    pop r23
    pop ZL
    pop ZH
    pop temp
    out SREG, temp
    pop temp
    reti

; ============================================================================
; RUTINA DE SERVICIO DE INTERRUPCIÓN - TIMER0 OVERFLOW
; Se ejecuta cada ~16.384ms, cuenta hasta 61 para hacer 1 segundo
; ============================================================================
ISR_TIMER0_OVF:
    push temp
    in temp, SREG
    push temp
    
    ; Incrementar contador de interrupciones
    inc timer_count
    
    ; Verificar si han pasado 61 interrupciones (?1 segundo)
    ldi temp, 61
    cp timer_count, temp
    brlo END_TIMER_ISR      ; Si timer_count < 61, salir
    
    ; Ha pasado 1 segundo, resetear contador de interrupciones
    clr timer_count
    
    ; Incrementar contador de unidades (0-9)
    inc counter_unidades
    ldi temp, 10
    cp counter_unidades, temp
    brlo END_TIMER_ISR      ; Si counter_unidades < 10, salir
    
    ; Llegó a 10 unidades, resetear e incrementar decenas
    clr counter_unidades
    inc counter_decenas
    
    ; Verificar si llegamos a 60 segundos (decenas = 6)
    ldi temp, 6
    cp counter_decenas, temp
    brlo END_TIMER_ISR      ; Si counter_decenas < 6, salir
    
    ; Llegamos a 60 segundos, resetear todo
    clr counter_unidades
    clr counter_decenas
    
END_TIMER_ISR:
    pop temp
    out SREG, temp
    pop temp
    reti

; ============================================================================
; RUTINA DE SERVICIO DE INTERRUPCIÓN - PCINT1 (Botones)
; ============================================================================
ISR_PCINT1:
    push temp
    in temp, SREG
    push temp
    push r24
    
    ; Leer estado actual de los pines
    in r24, PINC
    
    ; Verificar PC1 (Botón INCREMENTAR en A1)
    ; Solo actuar en flanco negativo: last_pinc.1 = 1 AND actual.1 = 0
    mov temp, last_pinc
    andi temp, 0b00000010
    breq CHECK_DECREMENT
    
    sbrc r24, 1
    rjmp CHECK_DECREMENT
    
    ; Flanco negativo detectado en PC1 - INCREMENTAR
    inc counter
    andi counter, 0x0F
    
    ; Actualizar LEDs directamente
    mov temp, counter
    lsl temp
    andi temp, 0b00011110
    out PORTB, temp
    
    rjmp UPDATE_LAST_STATE

CHECK_DECREMENT:
    ; Verificar PC0 (Botón DECREMENTAR en A0)
    mov temp, last_pinc
    andi temp, 0b00000001
    breq UPDATE_LAST_STATE
    
    sbrc r24, 0
    rjmp UPDATE_LAST_STATE
    
    ; Flanco negativo detectado en PC0 - DECREMENTAR
    dec counter
    andi counter, 0x0F
    
    ; Actualizar LEDs directamente
    mov temp, counter
    lsl temp
    andi temp, 0b00011110
    out PORTB, temp

UPDATE_LAST_STATE:
    mov last_pinc, r24

    pop r24
    pop temp
    out SREG, temp
    pop temp
    reti