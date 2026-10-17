.segment "CODE"


                                    lcl_buff_lo =  lcl+2
                                    lcl_buff_hi =  lcl+3

  advance_sector:
    lda buff_lo              ; save buff
    sta lcl_buff_lo
    lda buff_hi
    sta lcl_buff_hi
    
    dec sector_remain
    beq @next_cluster 
     
    inc arg_3    ;Getting next sector adr
    bne @has_sector
    inc arg_2
    bne @has_sector
    inc arg_1
    bne @has_sector
    inc arg_0
    jmp @has_sector
     
   @next_cluster:
    jsr get_next_cluster
    bcc :+
        rts
         :
    bmi @exit    
    jsr ClusterToLBA
     
    lda sec_per_clus
    sta sector_remain
 @has_sector:  
    lda #0
    clc
   @exit:  ;A contain $FF
    tax

    lda lcl_buff_lo             ;restore user setted buff
    sta buff_lo
    lda lcl_buff_hi
    sta buff_hi
    txa
    rts  




     
 locate_cursor:
  lda node_pos+0 
  sta node_curr_ofs+0     
  lda node_pos+1
  and #$01
  sta node_curr_ofs+1     
  
  lda #0
  sta at_end
  lda node_curr_ofs+0
  ora node_curr_ofs+1
  bne @sect                  ; mid-sector
  lda node_pos+1
  ora node_pos+2
  ora node_pos+3
  beq @sect                  ; pos = 0: start of file
  inc at_end                 ; aligned, pos > 0: cursor is at the end of the previous sector

@sect:
  lda node_pos+1
  lsr
  sec
  sbc at_end                 ; previous sector when aligned
  and sec_per_clus_mask      ; also wraps $FF to the last sector of the cluster
  sta node_curr_sect

  lda sec_per_clus
  sec
  sbc node_curr_sect  
  sta sector_remain

  lda node_curr_clust+0
  sta cluster_lo
  lda node_curr_clust+1
  sta cluster_hi
  
  jsr ClusterToLBA
  lda arg_3
  clc
  adc node_curr_sect
  sta arg_3
  bcc :+
       inc arg_2
  bne :+
       inc arg_1
  bne :+
       inc arg_0
      :
 rts

 calc_chunk:
  lda #<$0200
  sec
  sbc node_curr_ofs+0
  sta chunk_len+0
  
  lda #>$0200
  sbc node_curr_ofs+1
  sta chunk_len+1
  
  lda size+1
  cmp chunk_len+1
  bcc @use_size
  bne @use_chunk

  lda size+0
  cmp chunk_len+0
  bcc @use_size
  bne @use_chunk

@use_size: 
  lda size+1
  sta chunk_len+1
  lda size+0
  sta chunk_len+0

@use_chunk:  
  rts



update_curr_parm:
  lda node_pos+0               ;Update node_pos
  clc
  adc sys_rw_count+0
  sta node_pos+0
  lda node_pos+1
  adc sys_rw_count+1
  sta node_pos+1
  lda node_pos+2
  adc #0
  sta node_pos+2
  lda node_pos+3
  adc #0
  sta node_pos+3

  lda cluster_lo               ;Update node_curr_clust
  sta node_curr_clust+0
  lda cluster_hi
  sta node_curr_clust+1
  rts



pos_to_cursor_idx:
    lda size+0
    ora size+1
    ora size+2
    ora size+3
    bne @calc
    sta clus_count+0
    sta clus_count+1
    rts
    
@calc:
    sec
    lda size+0       ;calc pos-1
    sbc #1                  
    lda size+1
    sbc #0
    sta clus_count+0
    lda size+2
    sbc #0
    sta clus_count+1
    lda size+3
    sbc #0
    sta scr
    lsr scr
    ror clus_count+1
    ror clus_count+0

    ldx sec_per_clus_shift   
    beq @done

@shift_loop:
    lsr scr
    ror clus_count+1
    ror clus_count+0
    dex
    bne @shift_loop

@done:
    rts
    