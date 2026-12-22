
 nmi_queue_drain:
    lda PPU_CONTROL_SHADOW
    pha 
    bmi @nmi_already_on
    
    jsr nmi_irq_enable
  @nmi_already_on:
    lda #1
    sta nmi_ready
  @loop:
    lda nmi_ready
    bne @loop
       
    pla
    bpl @turn_off_nmi
    rts
    
  @turn_off_nmi:
    jmp nmi_irq_disable

 ppu_render_on:
   @wait_vblank:
    bit PPU_STATUS          ; Read $2002 (Bit 7 = VBlank)
    bpl @wait_vblank

    lda PPU_CONTROL_SHADOW     ; nametable bits go in first
    sta PPU_CONTROL
    lda PPU_STATUS             ; reset the $2005 write latch
    lda SCROLL_X
    sta PPU_VRAM_ADDRESS1
    lda SCROLL_Y
    sta PPU_VRAM_ADDRESS1

    lda #%00011110      ; Turn ON background and sprites   
    sta PPU_MASK  
    sta PPU_MASK_SHADOW       
    rts

 ppu_render_off:
    lda PPU_CONTROL_SHADOW
    bpl @force_off
    
    jsr nmi_queue_drain

    lda #2
    sta nmi_ready
  @loop:
    lda nmi_ready
    bne @loop
    rts

  @force_off:
  @wait_vblank_off:
    bit PPU_STATUS          ; Read $2002
    bpl @wait_vblank_off    ; Sync to VBlank before turning off

    lda #00
    sta PPU_MASK_SHADOW
    sta PPU_MASK
    rts
 
 nmi_irq_disable:
    lda PPU_CONTROL_SHADOW
    and #%01111111          ; Clear Bit 7 ($80)
    sta PPU_CONTROL_SHADOW  ; Keep shadow in RAM updated
    sta PPU_CONTROL         ; Write to $2000
    rts
    
 nmi_irq_enable:
    lda PPU_CONTROL_SHADOW
    ora #%10000000          ; Set Bit 7 ($80)
    sta PPU_CONTROL_SHADOW
    sta PPU_CONTROL         ; Write to $2000
    rts      
    
    
 ppu_clear_nametable:
    tay ;Temp saving Nametable Hi byte
    lda PPU_STATUS
    tya
    sta PPU_VRAM_ADDRESS2
    lda #$00
    sta PPU_VRAM_ADDRESS2
    
    lda #$0  ;Space character
    ldx #4
    ldy #0
  @clear_loop:
    sta PPU_VRAM_IO
    iny
    bne @clear_loop

    dex
    bne @clear_loop
    rts
 
    
 ppu_load_nametable:
   sta TEMP_NT_SELECT

   jsr nmi_queue_drain
   
   lda PPU_MASK_SHADOW
   pha
   jsr ppu_render_off
   
 @continue:  
   lda TEMP_NT_SELECT

   ldx #$20 
   ldy #0

   cmp #0 ;If nametable 0 or 1
   beq :+
       ldx #$24
       :
       
   lda PPU_STATUS
   stx PPU_VRAM_ADDRESS2
   sty PPU_VRAM_ADDRESS2
   
   ldx #4    
   @loop32: ;(32*4)*8=1024
       lda (CHR_LO),y
       sta PPU_VRAM_IO
       iny
       lda (CHR_LO),y
       sta PPU_VRAM_IO
       iny
       lda (CHR_LO),y
       sta PPU_VRAM_IO
       iny
       lda (CHR_LO),y
       sta PPU_VRAM_IO
       iny
       lda (CHR_LO),y
       sta PPU_VRAM_IO
       iny
       lda (CHR_LO),y
       sta PPU_VRAM_IO
       iny
       lda (CHR_LO),y
       sta PPU_VRAM_IO
       iny
       lda (CHR_LO),y
       sta PPU_VRAM_IO
       iny
       bne @loop32
   inc CHR_HI
   dex
   bne @loop32
   
   pla
   sta PPU_MASK_SHADOW
   sta PPU_MASK
   
 @done:  
   rts
   
 nmi_queue_reserve:
 
   lda QUEUE_WRITE
   sec
   sbc QUEUE_READ
   sta temp+0
   
   lda QUEUE_WRITE+1
   sbc QUEUE_READ+1
   sta temp+1
   bcs @skip
   
   lda temp+0
   clc
   adc #<RING_LEN
   sta temp+0
   
   lda temp+1
   adc #>RING_LEN
   sta temp+1
 @skip:
   lda #<RING_LEN
   sec
   sbc temp+0
   tax
   
   lda #>RING_LEN
   sbc temp+1
   bne @has_space
   
   cpx packet_len
   beq @wait_nmi
   bcs @has_space

 @wait_nmi:   
   lda #1             
   sta nmi_ready
 
   lda frame_cnt
  @loop:
   cmp frame_cnt
   beq @loop
   
   jmp nmi_queue_reserve
   
 @has_space:
   clc
   rts
   
 nmi_queue_commit:
    ldy packet_len
    beq @done
    
    lda #$FF
    sta (QUEUE_WRITE),y    ;write end byte first
    dey
  @loop:
    lda STAGE_BUFF,y
    sta (QUEUE_WRITE),y
    dey
    bpl @loop
    
    ldy packet_len
    jmp nmi_queue_inc
  @done:
    clc
    rts
      
 nmi_queue_inc:         ;y contain length of prev packet
    tya
    clc
    adc QUEUE_WRITE+0
    sta QUEUE_WRITE+0
    
    lda QUEUE_WRITE+1
    adc #0
    sta QUEUE_WRITE+1
    
    lda QUEUE_WRITE+1
    cmp #>QUEUE_WRAP_ADR
    bcc @no_wrap
    bne @do_wrap
   
    lda QUEUE_WRITE+0
    cmp #<QUEUE_WRAP_ADR
    bcc @no_wrap 
   
  @do_wrap:
    ldy #0
    lda #$ff                ;storing the packet end flag
    sta (QUEUE_WRITE),y   

    lda #<QUEUE_START_ADR
    sta QUEUE_WRITE+0
    lda #>QUEUE_START_ADR
    sta QUEUE_WRITE+1
    
  @no_wrap:   
    clc
    rts
    


ppu_printblock:
    CHECK_USER_RECT 

    lda USER_W 
    clc
    adc #3
    sta packet_len
    
    lda USER_H
    sta ROW_COUNTER
    
    ldx USER_ROW
    lda NameTable_Hi,x
    clc
    adc NT_HI_OFFSET
    sta PPU_HI

    lda NameTable_Lo,x
    clc
    adc USER_COL
    sta PPU_LO
 
  @build_packet:
   @write_header:
    ldx #0
    ldy #0
    lda PPU_HI
    sta STAGE_BUFF,x
    inx

    lda PPU_LO
    sta STAGE_BUFF,x
    inx

    lda USER_W
    sec
    sbc #1
    sta STAGE_BUFF,x
    inx

  @init_counter:
    lda USER_W
    sta COL_COUNTER

  @store_index_loop:
    lda (SRC_LO),y
    iny
    cmp #EOL
    beq @eol_resolver
    cmp #EOF               ; End of file
    beq @eof_resolver
  
    sec
    sbc #$20
    sta STAGE_BUFF,x
    inx

    dec COL_COUNTER
    bne @store_index_loop
  
  @advance_src:   
    tya
    clc
    adc SRC_LO
    sta SRC_LO
    bcc :+
        inc SRC_HI
        :
  @push_queue:
    jsr nmi_queue_reserve
    jsr nmi_queue_commit
    
  @calc_header:
    dec ROW_COUNTER
    beq @done 
    
    lda PPU_LO
    clc
    adc #32
    sta PPU_LO

    lda PPU_HI
    adc #0
    sta PPU_HI
    jmp @build_packet

  @eol_resolver:
    lda SPACE_TILE
    sta STAGE_BUFF,x
    inx
    dec COL_COUNTER
    bne @eol_resolver
    jmp @advance_src 

  @eof_resolver:
    lda SPACE_TILE
    sta STAGE_BUFF,x
    inx
    dec COL_COUNTER
    bne @eof_resolver
    
    dey
    tya
    clc
    adc SRC_LO
    sta SRC_LO
    bcc :+
        inc SRC_HI
        :
    jmp @push_queue 
    
  @done:
    clc
    rts  
    
 
    
 ppu_set_window:

    CHECK_USER_RECT
    
    lda USER_ROW
    sta WIN_ROW
    sta CUR_ROW
    
    lda USER_COL
    sta WIN_COL
    sta CUR_COL
    
    lda USER_ROW
    clc
    adc USER_H
    sta WIN_ROW_EDGE
    
    lda USER_COL
    clc
    adc USER_W
    sta WIN_COL_EDGE
    
    clc
    rts 
    
 ppu_putchar:                ;Character to be printed is in A, cursor position is in CUR_ROW and CUR_COL, window edge is in WIN_ROW_EDGE and WIN_COL_EDGE
    sta PUT_CHAR

    lda CUR_ROW
    sta USER_ROW
    
    lda CUR_COL
    sta USER_COL
    
    lda PUT_CHAR
    cmp #EOF
    beq @okay
    cmp #EOL
    beq @eol_handler
    
    jsr ppu_putchar_at
    
    inc CUR_COL
    lda CUR_COL
    cmp WIN_COL_EDGE
    bcc @okay
  
 @row_wrap:  
    lda WIN_COL
    sta CUR_COL
    
    inc CUR_ROW
    lda CUR_ROW
    cmp WIN_ROW_EDGE
    bcc @okay
    
    lda WIN_ROW_EDGE
    sta CUR_ROW
    
    lda WIN_COL_EDGE          ;If we are at the end of the window, set cursor to the end of the window
    sta CUR_COL
    
    lda #ERR_WIN_FULL
    sec
    rts
  
  @eol_handler:
    ldx CUR_ROW
    lda NameTable_Hi,x
    clc
    adc NT_HI_OFFSET
    sta PPU_HI

    lda NameTable_Lo,x
    clc
    adc CUR_COL
    sta PPU_LO

    lda WIN_COL_EDGE
    sec
    sbc CUR_COL
    sta USER_W

    lda #SPACE_TILE
    sta USER_TILE

    jsr queue_fill_run
    jmp @row_wrap
    
  @okay:
    clc
    rts
  
 ppu_putchar_at:
    lda USER_ROW
    cmp #30
    bcs @inv
    
    lda USER_COL
    cmp #32
    bcs @inv

    ldx USER_ROW
    lda NameTable_Hi,x
    clc
    adc NT_HI_OFFSET
    sta PPU_HI

    lda NameTable_Lo,x
    clc
    adc USER_COL
    sta PPU_LO
    
    lda #4
    sta packet_len
    
    ldx #0
   @write_header:
    lda PPU_HI
    sta STAGE_BUFF,x
    inx

    lda PPU_LO
    sta STAGE_BUFF,x
    inx
    
    lda #0
    sta STAGE_BUFF,x
    inx
 
  @store_tile:
    lda PUT_CHAR
    cmp #EOL
    beq @inv
    cmp #EOF               ; End of file
    beq @inv
  
    sec
    sbc #$20
    sta STAGE_BUFF,x

 @push_queue:
    jsr nmi_queue_reserve
    jmp nmi_queue_commit 
  @inv:
    lda #ERR_INV_ARG
    sec
    rts
  
  

    
 
 queue_fill_rect:

    lda USER_H
    sta ROW_COUNTER
    
    ldx USER_ROW
    lda NameTable_Hi,x
    clc
    adc NT_HI_OFFSET
    sta PPU_HI

    lda NameTable_Lo,x
    clc
    adc USER_COL
    sta PPU_LO

  @build_packet:  
    jsr queue_fill_run

    dec ROW_COUNTER
    beq @done 
    
    lda PPU_LO
    clc
    adc #32
    sta PPU_LO

    lda PPU_HI
    adc #0
    sta PPU_HI
    jmp @build_packet
    
  @done:
    clc
    rts  
    
      
    
 queue_fill_run:
    lda #4
    sta packet_len
 
    ldx #0
  @build_packet:
   @write_header:
    lda PPU_HI
    sta STAGE_BUFF,x
    inx

    lda PPU_LO
    sta STAGE_BUFF,x
    inx

    lda USER_W
    sec
    sbc #1
    ora #%00100000        ;turn on fill_n mode
    sta STAGE_BUFF,x
    inx

  @store_tile:
    lda USER_TILE
    sta STAGE_BUFF,x

  @push_queue:
    jsr nmi_queue_reserve
    jmp nmi_queue_commit

 ppu_rect_fill:
    CHECK_USER_RECT

    jmp queue_fill_rect

 ppu_clear_rect:
    CHECK_USER_RECT

    lda #SPACE_TILE
    sta USER_TILE

    jmp queue_fill_rect
    
 ppu_set_nametable:   ;input :0,1
    sta NT_SELECT
    asl
    asl   
    sta NT_HI_OFFSET
    lda PPU_CONTROL_SHADOW
    and #%11111100
    ora NT_SELECT
    sta PPU_CONTROL_SHADOW
    sta PPU_CONTROL
    rts
       
ppu_fill_nametable:
   lda #0
   sta USER_ROW
   sta USER_COL

   lda #30
   sta USER_H
   lda #32
   sta USER_W

   jmp ppu_fill_rect

ppu_set_palette:
    ldx #0
    ldy #0
    
    lda #35
    sta packet_len
    
    lda #$3f                ;palette entry at $3f00
    sta STAGE_BUFF,x

    inx
    lda #$00
    sta STAGE_BUFF,x

    inx
    lda  #(%00000000 | %00011111) ;len 32 + literal mode
    sta STAGE_BUFF,x
    inx
   
   @copy:
    lda palette_buff,y
    iny
    sta STAGE_BUFF,x
    inx
    cpy #32
    bne @copy
 
    jsr nmi_queue_reserve
    jmp nmi_queue_commit

ppu_set_palette_entry:
    ldx #0
    
    lda #4
    sta packet_len
    
    lda $3f                ;palette entry at $3f00-$3f1f
    sta STAGE_BUFF,x

    inx
    lda PALETTE_INDEX
    sta STAGE_BUFF,x

    inx
    lda  #(%00000000 | %00000000) ;len 1 + literal mode
    sta STAGE_BUFF,x

    inx
    lda PALETTE_ENTRY
    sta STAGE_BUFF,x

    jsr nmi_queue_reserve
    jmp nmi_queue_commit
    

ppu_set_attribute:
    ldx #0
    
    lda #4
    sta packet_len
    
    lda #$23                ;attribute entry at $23c0-$23ff
    clc
    adc NT_HI_OFFSET
    sta STAGE_BUFF,x

    inx
    lda #$c0
    clc
    adc ATTR_INDEX
    sta STAGE_BUFF,x

    inx
    lda  #(%00000000 | %00000000) ;len 1 + literal mode
    sta STAGE_BUFF,x

    inx
    lda ATTR_ENTRY
    sta STAGE_BUFF,x

    jsr nmi_queue_reserve
    jmp nmi_queue_commit

nmi_wait_frame:
    lda frame_cnt
  @loop:
    cmp frame_cnt
    beq @loop
    rts

ppu_scroll_set:          ; in: A = X scroll, X = Y scroll
    sta SCROLL_X
    stx SCROLL_Y
    rts
     
.macro CHECK_USER_RECT
 .local fail, okay
    lda USER_H
    beq fail
    lda USER_W
    beq fail
    
    lda #30
    sec
    sbc USER_ROW
    bcc fail
    cmp USER_H
    bcc fail
    
    lda #32
    sec
    sbc USER_COL
    bcc fail
    cmp USER_W
    bcs okay
    
  fail:
    lda #ERR_INV_ARG
    sec
    rts   
  okay:
    
 .endmacro 
    
    


 load_font:
    lda #$00
    sta PPU_MASK    ;Taking Precaution by turning off render
     
    lda PPU_STATUS
    lda #$00
    sta PPU_VRAM_ADDRESS2
    sta PPU_VRAM_ADDRESS2
 
    ldx #96
    ldy #0
  @plane_1:  
    lda (SRC_LO),Y
    sta PPU_VRAM_IO
    iny
    cpy #8
    bne @plane_1

    lda #0
    ldy #8
  @plane_2:
    sta PPU_VRAM_IO
    dey
    bne @plane_2

    clc
    lda #8
    adc SRC_LO
    sta SRC_LO
    bcc :+
        inc SRC_HI
        :
  
    dex 
    bne @plane_1
    rts

load_palette:
    ldy #$00
    sty PPU_MASK    ;Taking Precaution by turning off render
    
    lda PPU_STATUS
    lda #$3F
    sta PPU_VRAM_ADDRESS2
    lda #$00
    sta PPU_VRAM_ADDRESS2
  @load_ppu_palette:
    lda (SRC_LO),Y
    sta PPU_VRAM_IO
    iny
    cpy #32
    bcc @load_ppu_palette
    rts
    
    
 init_sys_font:
    lda #<sys_font_path
    sta path_lo
    lda #>sys_font_path
    sta path_hi
    
    jsr path_resolve
    bmi @no_custom_font
    
    lda cluster_lo
    sta font_cluster_lo
    lda cluster_hi
    sta font_cluster_hi
    
  @custom_font_found:  
    jsr load_sd_font
    bmi @sd_failed
    
    lda sys_flags
    ora #custom_font
    sta sys_flags
    rts
  @sd_failed: ;early exit due to corrupted sd
    jsr load_rom_font
  @no_custom_font:  
    lda sys_flags
    and #~custom_font
    sta sys_flags
    rts
         
    
 restore_sys_font: 
    lda sys_flags
    and #dirty_font 
    beq @done     ;font clean?
    
    lda sys_flags  ;clearing font dirty flag
    and #~dirty_font
    sta sys_flags
    
    lda sys_flags
    and #custom_font
    beq @restore_rom_font
  
  @restore_sd_font:
    lda font_cluster_hi
    sta cluster_hi
    lda font_cluster_lo
    sta cluster_lo
    
    jsr load_sd_font
    beq @done
    
  @restore_rom_font:
    jsr load_rom_font
  @done:   
    rts
    
      


 load_sd_font:
    jsr ClusterToLBA 
    
    lda sec_per_clus
    sta sector_remain 
    
    lda #<sd_buff
    sta buff_lo
    lda #>sd_buff
    sta buff_hi
    
    lda #$00
    sta PPU_MASK    ;Taking Precaution by turning off render
     
    lda PPU_STATUS
    lda #$00
    sta PPU_VRAM_ADDRESS2
    sta PPU_VRAM_ADDRESS2
    
    lda #3
    sta LIMIT
  @sector_loop: 
    jsr sd_read_block
    bmi @load_failed
    
    ldy #0
   @page_1:
    lda sd_buff,y
    sta PPU_VRAM_IO
    iny
    bne @page_1
    
    ldy #0
   @page_2:
    lda sd_buff+256,y
    sta PPU_VRAM_IO
    iny
    bne @page_2
    
    dec LIMIT
    beq @load_done
    
    jsr advance_sector
    bcs @sector_loop
  @load_failed:  
    lda #$ff ;fail flag
    rts 
  @load_done:
    lda #00 ;success flag
    rts    
    
 load_rom_font:
    lda #<default_font
    sta SRC_LO
    lda #>default_font
    sta SRC_HI

    jsr load_font
    rts
    
      
 init_sys_palette:
    lda #<sys_palette_path
    sta path_lo
    lda #>sys_palette_path
    sta path_hi
    
    jsr path_resolve
    bmi @default_palette
    
  @custom_palette:
    jsr ClusterToLBA 
    
    lda #<sd_buff
    sta buff_lo
    lda #>sd_buff
    sta buff_hi
    
    jsr sd_read_block
    bmi @sd_failed
    
    ldy #0
  @copy_palette:
    lda sd_buff,y
    sta palette_buff,y
    iny
    cpy #32
    bne @copy_palette
    
    jmp load_sys_palette
    
  @sd_failed:
    ldy #0
   @copy_loop: 
    lda rom_palette,y
    sta palette_buff,y
    iny
    cpy #32
    bne @copy_loop
    
    jmp load_sys_palette  
    
  @default_palette:
    ldy #0
   @copy_loop: 
    lda rom_palette,y
    sta palette_buff,y
    iny
    cpy #32
    bne @copy_loop
    rts
 
 load_rom_palette:
    lda #<rom_palette
    sta SRC_LO
    lda #>rom_palette
    sta SRC_HI   
    jsr load_palette
    rts
    
 load_sys_palette: 
    lda #<palette_buff
    sta SRC_LO
    lda #>palette_buff
    sta SRC_HI
    
    jsr load_palette
    rts
    
        