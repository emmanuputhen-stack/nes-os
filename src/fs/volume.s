.segment "CODE"

read_mbr:
    lda #0
    sta arg_0
    sta arg_1
    sta arg_2
    sta arg_3

    lda #<sd_buff
    sta buff_lo
    lda #>sd_buff
    sta buff_hi

    jsr sd_read_block
    bcc :+
        rts
        :

    lda sd_buff+510
    cmp #$55
    bne @format_error
    lda sd_buff+511
    cmp #$AA
    bne @format_error

    ; 1. Look for a FAT16 partition entry first
    lda #<(sd_buff + 446)
    sta buff_lo
    lda #>(sd_buff + 446)
    sta buff_hi

    ldx #0
@entry_loop:
    ldy #4
    lda (buff_lo),y
    beq @next_entry
    cmp #$04
    beq @found
    cmp #$06
    beq @found
    cmp #$0E
    beq @found

@next_entry:
    lda buff_lo
    clc
    adc #16
    sta buff_lo
    bcc :+
        inc buff_hi
    :
    inx
    cpx #4
    bne @entry_loop

    ; 2. No FAT16 entry: treat LBA 0 as a bare FAT boot sector
    lda sd_buff+0
    cmp #$EB
    beq @check_bpb
    cmp #$E9
    bne @format_error
@check_bpb:
    lda sd_buff+11              ; bytes per sector = $0200
    bne @format_error
    lda sd_buff+12
    cmp #$02
    bne @format_error

    lda #0
    sta part_ofs+0
    sta part_ofs+1
    sta part_ofs+2
    sta part_ofs+3
    jmp @ok

@found:
    ldy #8
    lda (buff_lo),y
    sta part_ofs+0
    iny
    lda (buff_lo),y
    sta part_ofs+1
    iny
    lda (buff_lo),y
    sta part_ofs+2
    iny
    lda (buff_lo),y
    sta part_ofs+3

@ok:
    clc
    rts

@format_error:
    lda #ERR_FORMAT
    sec
    rts

            tot_sect = lcl+0
read_bootsector:
    ;   passing boot sector no as argument
    lda part_ofs+0
    sta arg_3      
    lda part_ofs+1
    sta arg_2
    lda part_ofs+2
    sta arg_1   
    lda part_ofs+3
    sta arg_0
   
    ; Passing a temp buffer ptr
    lda #<sd_buff
    sta buff_lo
    lda #>sd_buff
    sta buff_hi
    
    ;   Call sd_read_block to write boot sect to temp buffer
    jsr sd_read_block 
    bcc :+
        rts
        :
    lda sd_buff+13
    sta sec_per_clus

    lda sd_buff+14
    sta res_sectors+0
    lda sd_buff+15
    sta res_sectors+1
     
    lda sd_buff+16
    sta num_fats  
    
    lda sd_buff+17
    sta max_root_ent
    lda sd_buff+18
    sta max_root_ent+1
    
    
    lda sd_buff+19
    ora sd_buff+20
    beq @is_32

    lda sd_buff+19
    sta tot_sect+0
    lda sd_buff+20
    sta tot_sect+1
    lda #0
    sta tot_sect+2
    sta tot_sect+3
    jmp @skip
  @is_32:  
    lda sd_buff+32
    sta tot_sect+0
    lda sd_buff+33
    sta tot_sect+1
    lda sd_buff+34
    sta tot_sect+2
    lda sd_buff+35
    sta tot_sect+3

 @skip:
    lda sd_buff+22
    sta sec_per_fat+0
    lda sd_buff+23
    sta sec_per_fat+1
    
    ;   fat_start = part_ofs+res_sectors
    clc
    lda res_sectors
    adc part_ofs
    sta fat_start
    lda res_sectors+1
    adc part_ofs+1
    sta fat_start+1 
    lda part_ofs+2
    adc #0
    sta fat_start+2
    lda part_ofs+3
    adc #0
    sta fat_start+3

    ;   root_start = fat_start + (sec_per_fat * 2)
    lda sec_per_fat
    asl
    sta scr+0
    lda sec_per_fat+1
    rol
    sta scr+1
    lda #0
    adc #0
    sta scr+2
     
    lda fat_start
    clc
    adc scr+0
    sta root_start
    lda fat_start+1
    adc scr+1
    sta root_start+1
    lda fat_start+2
    adc scr+2
    sta root_start+2
    lda fat_start+3
    adc #0
    sta root_start+3

    ;  root directory sectors = max_root_ent +15 / 16
    lda max_root_ent+0
    clc
    adc #15
    sta scr+0
    lda max_root_ent+1
    adc #0
    sta scr+1
    
    ldy #4
  @div_16:
    lsr scr+1   
    ror scr+0
    dey
    bne @div_16
    
    ;  data_start = root_start + root directory sectors
    clc
    lda root_start
    adc scr+0
    sta data_start
    lda root_start+1
    adc scr+1
    sta data_start+1
    lda root_start+2
    adc #0
    sta data_start+2
    lda root_start+3
    adc #0
    sta data_start+3
    
    jsr init_sec_per_clust

    jmp calc_max_clust
    

init_sec_per_clust:
 @set_sec_shift:
  lda sec_per_clus      ; <-- FIX: Load sec_per_clus into A first
  sec
  sbc #1
  sta sec_per_clus_mask

  ; --- Calculate sec_per_clus_shift (log2 of sec_per_clus) ---
  lda #0
  sta sec_per_clus_shift
  lda sec_per_clus
@calc_shift:
  cmp #1
  beq @shift_done
  lsr
  inc sec_per_clus_shift
  jmp @calc_shift
@shift_done:   
  rts

calc_max_clust:
  ; overhead (relative to partition start) = data_start - part_ofs
    sec
    lda data_start+0
    sbc part_ofs+0
    sta scr+0
    lda data_start+1
    sbc part_ofs+1
    sta scr+1
    lda data_start+2
    sbc part_ofs+2
    sta scr+2
    lda data_start+3
    sbc part_ofs+3
    sta scr+3

    ; data sectors = total - overhead
    sec
    lda tot_sect+0
    sbc scr+0
    sta scr+4
    lda tot_sect+1
    sbc scr+1
    sta scr+5
    lda tot_sect+2
    sbc scr+2
    sta scr+6
    lda tot_sect+3
    sbc scr+3
    sta scr+7
    bcc @bad_geom              ; borrow out: overhead larger than volume

    ; clusters = data sectors >> sec_per_clus_shift
    ldx sec_per_clus_shift
    beq @shifted
@shift:
    lsr scr+7
    ror scr+6
    ror scr+5
    ror scr+4
    dex
    bne @shift
@shifted:
    ; must fit in 16 bits
    lda scr+6
    ora scr+7
    bne @bad_geom

    ; FAT16 range: 4085 ($0FF5) <= clusters <= 65524 ($FFF4)
    lda scr+5
    cmp #$0F
    bcc @bad_geom
    bne @lo_ok
    lda scr+4
    cmp #$F5
    bcc @bad_geom
@lo_ok:
    lda scr+5
    cmp #$FF
    bne @hi_ok
    lda scr+4
    cmp #$F5
    bcs @bad_geom
@hi_ok:
    ; max_clust = clusters + 1
    clc
    lda scr+4
    adc #1
    sta max_clust+0
    lda scr+5
    adc #0
    sta max_clust+1
    clc
    rts

@bad_geom:
    lda #ERR_FORMAT
    sec
    rts

ClusterToLBA:
    lda cluster_lo
    ora cluster_hi
    bne @data_cluster

 @root_dir:
    ; Cluster 0 maps directly to root_start LBA
    lda root_start+0
    sta arg_3
    lda root_start+1
    sta arg_2
    lda root_start+2
    sta arg_1
    lda root_start+3
    sta arg_0
    rts

 @data_cluster:
    sec                  ;cluster - 2
    lda cluster_lo
    sbc #2
    sta scr+0
    lda cluster_hi
    sbc #0
    sta scr+1
    lda #0
    sta scr+2
    sta scr+3
  
    lda sec_per_clus
    lsr
  @shift_loop:
    beq @add_data_start
    asl scr+0
    rol scr+1
    rol scr+2
    rol scr+3
   
    lsr
    jmp @shift_loop
    
  @add_data_start:
    lda scr+0
    clc
    adc data_start+0
    sta arg_3

    lda scr+1
    adc data_start+1
    sta arg_2

    lda scr+2
    adc data_start+2
    sta arg_1

    lda scr+3
    adc data_start+3
    sta arg_0

    rts