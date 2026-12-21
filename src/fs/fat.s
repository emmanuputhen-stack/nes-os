.segment "CODE"


                                                      lcl_page_idx = lcl+0
                                                        lcl_reg_y = lcl+2

allocate_cluster_chain:
   lda #<sd_buff
   sta buff_lo
   lda #>sd_buff
   sta buff_hi

   lda fat_start+0
   sta arg_3
   lda fat_start+1
   sta arg_2
   lda fat_start+2
   sta arg_1
   lda fat_start+3
   sta arg_0
   
   lda #0
   sta lcl_page_idx+0
   sta lcl_page_idx+1
   
   lda #$ff
   sta cluster_lo
   sta cluster_hi
 
   lda clus_count
   sta clus_remain
   
 @sector_loop:
   jsr sd_read_block
   bcc :+
       rts
       :
   ldy #0
 @page_1: 
   lda sd_buff,y
   ora sd_buff+1,y
   beq @found
   iny
   iny
   bne @page_1
 @next_page:  
   inc lcl_page_idx+0
   bne :+
   inc lcl_page_idx+1
:

 @page_2:   
   lda sd_buff+256,y
   ora sd_buff+257,y
   beq @found
   iny
   iny
   bne @page_2
   
   
 @next_sector:
   inc lcl_page_idx+0
   bne :+
        inc lcl_page_idx+1
       :
       
   inc arg_3  
   bne @sector_loop
   inc arg_2
   bne @sector_loop
   inc arg_1
   bne @sector_loop
   inc arg_0
   jmp @sector_loop
   
@found: 
   tya
   lsr
   tax

   lda lcl_page_idx+0
   lsr
   sta scr+1

   txa
   bcc :+
   ora #$80
:
   sta scr+0

   lda lcl_page_idx+1
   lsr
   lda scr+1
   bcc :+
   ora #$80
:
   sta scr+1
   cmp max_clust+1
   bcc @valid_cluster
   bne @full
   lda scr+0
   cmp max_clust+0
   bcc @valid_cluster
   beq @valid_cluster
 @full:
   lda clus_remain
   cmp clus_count
   beq @exit
   
   jsr free_cluster_chain
   bcc :+
       rts
       :
  @exit:  
   lda #ERR_DISK_FULL
   sec
   rts  

 @valid_cluster:
   lda lcl_page_idx+0
   and #1
   beq :+
       inc buff_hi
       :
       
   lda cluster_lo
   sta (buff_lo),y
   lda cluster_hi
   iny
   sta (buff_lo),y
   iny
   sty lcl_reg_y  ;Save Y reg
   
   lda lcl_page_idx+0
   and #1
   beq :+
       dec buff_hi ;Restoring BUFF_HI
       :

   lda scr+0
   sta cluster_lo
   lda scr+1
   sta cluster_hi
       
 @write_FAT1:
   jsr sd_write_block
   bcc :+
       rts
       :
       
 @write_FAT2:    
   lda arg_3
   clc
   adc sec_per_fat+0
   sta arg_3
   lda arg_2
   adc sec_per_fat+1
   sta arg_2
   lda arg_1
   adc #0
   sta arg_1
   lda arg_0
   adc #0
   sta arg_0
   
   jsr sd_write_block
   bcc :+
       rts
       :
   
   sec
   lda arg_3
   sbc sec_per_fat+0
   sta arg_3
   lda arg_2
   sbc sec_per_fat+1
   sta arg_2
   lda arg_1
   sbc #0
   sta arg_1
   lda arg_0
   sbc #0
   sta arg_0
   
   dec clus_remain
   beq @done
   
   ldy lcl_reg_y  ;Restoring Y reg
   bne :+
       lda lcl_page_idx+0
       and #1
       beq @jmp_next_page
       jmp @next_sector
       @jmp_next_page:
        jmp @next_page
   :
   lda lcl_page_idx+0
   and #1
   bne  :+
        jmp  @page_1
        :
   jmp @page_2
   
  @done: 
   clc
   rts




     
link_two_chain:
    lda fat_start+0
    clc
    adc tail_clust_hi
    sta arg_3
    lda fat_start+1
    adc #0
    sta arg_2
    lda fat_start+2
    adc #0
    sta arg_1
    lda fat_start+3
    adc #0
    sta arg_0
    
    lda #<sd_buff
    sta buff_lo
    lda #>sd_buff
    sta buff_hi
    
    jsr sd_read_block
    bcc :+
        rts
        :
           ;Byte ofset = cluster_lo*2
    
    lda tail_clust_lo
    asl
    tay
    
    lda #>sd_buff
    adc #0
    sta buff_hi
    
    tya
    clc
    adc #<sd_buff
    sta buff_lo
    bcc :+
        inc buff_hi
    :

           ;Read next cluster
    
    ldy #0
    lda cluster_lo
    sta (buff_lo),y
   
    iny
    lda cluster_hi
    sta (buff_lo),y
    
    lda #<sd_buff
    sta buff_lo
    lda #>sd_buff
    sta buff_hi
  @write_FAT1:   
    jsr sd_write_block
    bcc :+
        rts
        :
        
  @write_FAT2:    
    lda arg_3
    clc
    adc sec_per_fat+0
    sta arg_3
    
    lda arg_2
    adc sec_per_fat+1
    sta arg_2
    bcc :+
    inc arg_1
    bne :+
    inc arg_0
    :
    
    jsr sd_write_block
    bcc :+
       rts
       :
    clc
    rts   
      




                                                 lcl_sect_cross_flg = lcl +0
   extend_allocate_chain:      
    lda fat_start+0
    clc
    adc tail_clust_hi
    sta arg_3
    lda fat_start+1
    adc #0
    sta arg_2
    lda fat_start+2
    adc #0
    sta arg_1
    lda fat_start+3
    adc #0
    sta arg_0
    
    lda #<sd_buff
    sta buff_lo
    lda #>sd_buff
    sta buff_hi
    
    jsr sd_read_block
    bcc :+
        rts
        :
        
    lda #0
    sta lcl_sect_cross_flg  
    
         ;Byte ofset = cluster_lo*2
    lda tail_clust_lo
    tax  
    asl
    tay
    lda tail_clust_hi
    sta cluster_hi
    bcc :+
        inc buff_hi
        clc
        jmp @scan
        :
  @start_scan:   
    sec       ;act as flag to know if first page crossed or not
  @scan:  
    lda (buff_lo),y
    iny
    ora (buff_lo),y
    beq @found
    
    inx       ;inc cluster lo
    bne :+
        inc cluster_hi ;inc cluster hi
        :
    
    iny
    bne @scan
    bcc @next_sector  ;check carry flag
    
    inc buff_hi
    clc
    jmp @scan
        
  @next_sector:       
    inc arg_3  ;MAX Sector size for fat will be 256
    bne :+
        inc arg_2
    bne :+
        inc arg_1
    bne :+
        inc arg_0     
        :
        
    dec buff_hi
    jsr sd_read_block
    bcc :+
        rts
        :
        
    lda #$ff
    sta lcl_sect_cross_flg
    jmp @start_scan
    
  @found:
    lda cluster_hi
    cmp max_clust+1
    bcc @ok
    bne @full
    cpx max_clust+0
    bcc @ok
    beq @ok
 @full:
    lda #1
    sta clus_count
    jsr allocate_cluster_chain
    bcc :+
        rts
        :
   jmp link_two_chain
    
 @ok:
    stx cluster_lo  ;save new cluster low byte
                      ;cluster hi already saved
    lda #$FF
    sta (buff_lo),y
    dey
    sta (buff_lo),y   ;mark new cluster as end of chain
    
    lda lcl_sect_cross_flg
    beq @same_sector 
    
  @diff_sector:
    lda #>sd_buff
    sta buff_hi     ;Restore hi byte
    
    jsr sd_write_block
    bcc :+
        rts
        :
    jsr write_fat2
    bcc :+
        rts
        :
    jmp link_two_chain
    
  @same_sector:
    lda tail_clust_lo
    asl
    tay
    
    lda #>sd_buff
    adc #0                   ; page carry from the asl
    sta buff_hi

    tya
    clc
    adc #<sd_buff
    sta buff_lo
    bcc :+
        inc buff_hi
    :

    ldy #0
    lda cluster_lo
    sta (buff_lo),y    ;save new cluster if into prev to link
   
    iny
    lda cluster_hi
    sta (buff_lo),y   ;save high byte
    
    lda #<sd_buff
    sta buff_lo
    lda #>sd_buff
    sta buff_hi
    
 @write_FAT1:   
    jsr sd_write_block
    bcc :+
        rts
        :
         
  @write_FAT2:    
    jmp write_fat2
               
  write_fat2:       
    lda arg_3
    clc
    adc sec_per_fat+0
    sta arg_3
    lda arg_2
    adc sec_per_fat+1
    sta arg_2
    lda arg_1
    adc #0
    sta arg_1
    lda arg_0
    adc #0
    sta arg_0
    
    jsr sd_write_block
    bcc :+
        rts
        :
    rts



 
free_cluster_chain:
   lda cluster_lo
   ora cluster_hi
   beq @success
    
 
  @get_next_cluster:
   jsr get_next_cluster
   bcc :+
       rts
       :
   php
   
  @write_empty:
   ldy #0
   lda #0
   sta (buff_lo),y
   iny
   sta (buff_lo),y   
   
   lda #<sd_buff
   sta buff_lo
   lda #>sd_buff
   sta buff_hi
  @write_fat1:
   jsr sd_write_block
   bcc :+
       plp
       rts
       :
  @write_fat2:
   jsr write_fat2
   bcc :+
       plp
       rts
       :     
   plp
   bpl @get_next_cluster
   
  @success:
   lda #0
   clc
   rts           

   
get_next_cluster:   
           ;LBA = fat1_lba + cluster_hi
    lda fat_start+0
    clc
    adc cluster_hi
    sta arg_3
    lda fat_start+1
    adc #0
    sta arg_2
    lda fat_start+2
    adc #0
    sta arg_1
    lda fat_start+3
    adc #0
    sta arg_0
    
    lda #<sd_buff
    sta buff_lo
    lda #>sd_buff
    sta buff_hi
    
    jsr sd_read_block
    bcc :+
        rts
        :
           ;Byte ofset = cluster_lo*2

    lda cluster_lo
    asl
    tay       
 
    lda #>sd_buff
    adc #0                   ; page carry from the asl
    sta buff_hi
    tya
    clc
    adc #<sd_buff
    sta buff_lo
    bcc :+
        inc buff_hi
    :
    
           ;Read next cluster
    
    ldy #0
    lda (buff_lo),y
    sta scr+0
   
    iny
    lda (buff_lo),y
    sta scr+1
    
           ;Check for EOF ($FFF8 - $FFFF)
    lda scr+1
   cmp #$FF
   bne @valid_cluster
   
   lda scr+0
   cmp #$F8
   bcs @end_of_file

 @valid_cluster:
    lda scr+0
    sta cluster_lo
    lda scr+1   
    sta cluster_hi
    lda #$0
    clc    ; Clear Carry = Valid Next Cluster Found!
    rts
    
 @end_of_file:
    clc
    lda #$FF       ;end of file flag
    rts


size_to_sect_32:
    clc
    lda size+0
    adc #$FF            ; Add low byte of 511 ($01FF) to trigger carry if size+0 > 0
    
    lda size+1
    adc #$01            ; Add high byte of 511
    sta sect+0          ; Temp byte 1
    
    lda size+2
    adc #$00            ; Propagate carry
    sta sect+1          ; Temp byte 2
    
    lda size+3
    adc #$00            ; Propagate carry (Leaves C=1 if size >= 4GB boundary)
    sta sect+2          ; Temp byte 3
    
    ; Complete the >> 9 operation (>> 8 implicit + >> 1 explicit)
    ror sect+2          ; Rotate incoming 25th-bit carry into top bit
    ror sect+1          ; Rotate carry down into byte 1
    ror sect+0          ; Rotate carry down into byte 0
    rts 


size_to_clusters:
    jsr size_to_sect_32
    
    lda sect+0
    clc
    adc sec_per_clus_mask   ; e.g., +7 if 8 sectors/cluster
    sta clus_count+0
    
    lda sect+1
    adc #$00
    sta clus_count+1
    
    lda sect+2
    adc #$00
    sta scr       ; Top 8 bits of 24-bit sector count

    ldx sec_per_clus_shift
    beq @done               ; If 1 sector/cluster, shift = 0

@shift_loop:
    lsr scr          ; Shift top byte down, bit 0 -> Carry
    ror clus_count+1        ; Rotate Carry into high byte
    ror clus_count+0        ; Rotate Carry into low byte
    dex
    bne @shift_loop

@done:
    rts

           