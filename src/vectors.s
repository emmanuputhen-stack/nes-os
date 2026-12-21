.include "zp_const.inc"
.import kernal_boot

.segment "VECTORS"
.word nmi
.word reset
.word irq


.segment "CODE"
irq:
    rti
    
    
    
.segment "CODE"
.proc reset
  sei                   
  lda #0
  sta PPU_CONTROL       
  sta PPU_MASK          
  sta APU_DM_CONTROL    
  lda #$40
  sta JOYPAD2           

  cld ;Disable decimal mode
  ldx #$FF
  txs
  bit PPU_STATUS
wait_vblank:
    bit PPU_STATUS
    bpl wait_vblank
    
  lda #0
  ldx #0
clear_ram:
    sta $0000,x
    sta $0100,x
    sta $0200,x
    sta $0300,x
    sta $0400,x
    sta $0500,x
    sta $0600,x
    sta $0700,x
    inx
    bne clear_ram
    
lda #255
    ldx #0
clear_oam:
    sta oam,x
    inx
    inx
    inx
    inx
    bne clear_oam
    
wait_vblank2:
    lda PPU_STATUS
    bpl wait_vblank2

    lda #%10001000
    sta PPU_CONTROL
 
    lda #%10001000 
    sta PPU_CONTROL_SHADOW
    sta PPU_CONTROL 
    lda PPU_STATUS
    lda #$3F                  
    sta PPU_VRAM_ADDRESS2
    stx PPU_VRAM_ADDRESS2
    ldx #0                    
    loop:
       lda palette, x
       sta PPU_VRAM_IO
       inx
       cpx #32
       bcc loop

 
    jmp kernal_boot
.endproc



.segment "CODE"
.proc nmi
                        ;Save all reg
   pha
   txa
   pha
   tya
   pha
                        ;OAM update
   ldx #0
   stx PPU_SPRRAM_ADDRESS
   lda #>oam
   sta SPRITE_DMA
   
   inc frame_cnt
   
   lda nmi_ready        
   bne :+
       jmp ppu_update_end  ;if not ready
       :
   cmp #2
   bne cont_render       ;if ready
  
   lda #%00000000        ;if render need to off
   sta PPU_MASK
   ldx #0
   stx nmi_ready
   jmp ppu_update_end
    
    
cont_render:
   lda #NMI_BUDGET
   sta REM_BUDGET 
 
   ldy #0
 header_loop:
   
   tya                  ;inc QUEUE_READ PTR to the head of next packet
   clc
   adc QUEUE_READ+0
   sta QUEUE_READ+0
   lda QUEUE_READ+1
   adc #0
   sta QUEUE_READ+1
   
   ldy #0
   lda QUEUE_READ+1
   cmp #>QUEUE_WRAP_ADR
   bcc no_wrap
   bne do_wrap
   
   lda QUEUE_READ+0
   cmp #<QUEUE_WRAP_ADR
   bcc no_wrap 
   
 do_wrap:
   lda #<QUEUE_START_ADR
   sta QUEUE_READ+0
   lda #>QUEUE_START_ADR
   sta QUEUE_READ+1
   
 no_wrap:   
   lda PPU_STATUS
   lda (QUEUE_READ),y
   bpl :+               ;Check if queue is ended
       sec              ;Flag to represent queue empty 
       jmp cpy_done     ;if ended
       :
   
budget_check:  
   ldy #2
   lda (QUEUE_READ),y   
   sta temp            ;temp store meta byte
   and #%01111111      ;get index
   tax
   
   and #%00011111      ;get length
   sta LEN 
  
   lda REM_BUDGET
   sec
   sbc COST_LUT,x
   bcc cpy_done
   sta REM_BUDGET

set_addr:
   ldy #0
   lda (QUEUE_READ),y
   sta PPU_VRAM_ADDRESS2
   
   iny
   lda (QUEUE_READ),y
   sta PPU_VRAM_ADDRESS2
   
set_orientation:
   lda temp
   and #%10000000       ;get orientation flag
   beq set_horizontal

 set_vertical:
   lda PPU_CONTROL_SHADOW
   ora #%00000100
   jmp apply

 set_horizontal:
   lda PPU_CONTROL_SHADOW
   and #%11111011

 apply:
   sta PPU_CONTROL_SHADOW
   sta PPU_CONTROL   

mode_select:   
   ldy #3
   ldx LEN
 
   lda temp
   and #%01100000
   beq literal_n       
   asl
   bmi fill_960
   jmp fill_n
   
 literal_n:
    copy_loop:
       lda (QUEUE_READ),Y
       sta PPU_VRAM_IO
       iny
       dex
       bpl copy_loop
    jmp header_loop
   
 fill_n:
    lda (QUEUE_READ),Y
    fill_loop:
       sta PPU_VRAM_IO
       dex
       bpl fill_loop
    iny
    jmp header_loop
    
 fill_960:
     ldx #60
     lda (QUEUE_READ),Y
     iny
     loop_60:
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       sta PPU_VRAM_IO
       dex
       bne loop_60
     jmp header_loop
  
cpy_done:   
    bcc ppu_restore        ;If queue not empty
    
  queue_empty:
    ldx #0
    stx nmi_ready
    
 ppu_restore:
 
    lda PPU_CONTROL_SHADOW  
    and #%11111011
    sta PPU_CONTROL_SHADOW  
    sta PPU_CONTROL

    lda PPU_STATUS
    lda #$20                ; High byte of Nametable $2000
    sta PPU_VRAM_ADDRESS2   ; Reset $2006 latch
    lda #$00                ; Low byte
    sta PPU_VRAM_ADDRESS2   ; Reset $2006 address to top-left of screen

    sta PPU_VRAM_ADDRESS1   ; Scroll X = 0 ($2005)
    sta PPU_VRAM_ADDRESS1
    
    lda #%00011110
    sta PPU_MASK
    
  
ppu_update_end:
    pla
    tay
    pla
    tax
    pla
    rti
.endproc