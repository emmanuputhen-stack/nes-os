.segment "CODE"


search_directory:
     lda cluster_lo
     sta dir_start_lo
     lda cluster_hi
     sta dir_start_hi   
     ora cluster_lo
     beq @root_resolve
     
   @subfolder_resolve:
     jsr ClusterToLBA
     
     lda sec_per_clus
     sta sector_remain
     jmp @sector_loop
     
   @root_resolve:
     lda root_start+3
     sta arg_0
     lda root_start+2
     sta arg_1
     lda root_start+1
     sta arg_2
     lda root_start+0
     sta arg_3
    
     lda #32
     sta sector_remain
     
   @sector_loop:
     lda #<sd_buff  ;init buff
     sta buff_lo
     lda #>sd_buff
     sta buff_hi
     
     jsr sd_read_block 
     bcc :+
         rts
         :
     ldx #16  ;16 entry per 512 byte sector
   @entry_loop:
     ldy #0
     lda (buff_lo),y
     beq @not_found
     cmp #$E5
     beq @skip_entry ;Deleted file?
     
     ldy #11
     lda (buff_lo),y
     cmp #$0F             ; Skip VFAT Long File Name entries
     beq @skip_entry
     
     and #$08             ; Skip Volume Labels
     bne @skip_entry
     
     ldy #0
   @cmp_loop:
     lda (buff_lo),y
     cmp target_name,y
     bne @skip_entry
     iny
     cpy #11
     bne @cmp_loop
     
   @name_matched:
     ldy #11
     lda (buff_lo),y
     sta attribute_byte
  
     ldy #26
     lda (buff_lo),y
     sta cluster_lo
  
     iny
     lda (buff_lo),y
     sta cluster_hi
     
     ldy #28
     lda (buff_lo),y
     sta size+0
     iny
     lda (buff_lo),y
     sta size+1
     iny
     lda (buff_lo),y
     sta size+2
     iny
     lda (buff_lo),y
     sta size+3
     
     lda arg_3
     sta entry_lba+0
     lda arg_2
     sta entry_lba+1
     lda arg_1
     sta entry_lba+2
     lda arg_0
     sta entry_lba+3
     
     lda buff_lo
     sta entry_ptr_lo
     lda buff_hi
     sta entry_ptr_hi 
     
     lda #$00
     clc
     rts
   @not_found:
     lda dir_start_lo
     sta cluster_lo
     lda dir_start_hi
     sta cluster_hi
     
     clc
     lda #$FF
     rts
   
   @skip_entry:
     lda #32
     clc
     adc buff_lo
     sta buff_lo
     bcc :+
         inc buff_hi
         :
     dex ;entry remaning (total 16)
     beq :+
         jmp @entry_loop
         :
     dec sector_remain
     beq @next_cluster
     
     inc arg_3 ;geting next sector adr
     bne :+
     inc arg_2
     bne :+
     inc arg_1
     bne :+
     inc arg_0
     :
     jmp @sector_loop
   
   @next_cluster:
     lda cluster_hi
     ora cluster_lo
     beq @not_found
     
     jsr get_next_cluster
     bcc :+
         rts
         :
     bmi @not_found
     jsr ClusterToLBA
     lda sec_per_clus
     sta sector_remain
     jmp @sector_loop  
     
     


 
list_directory:  
     
     lda #<sd_buff
     sta buff_lo
     lda #>sd_buff
     sta buff_hi
   
     jsr sd_read_block 
     bcc :+
         rts
         :
     lda #0
     sta ENTRY_REC
     ldx #16
 @parse_loop:
     ldy #0
     lda (buff_lo),y
     beq @end_of_dir ;end sential of directory

     cmp #$E5
     beq @skip_entry ;Deleted file?

     cmp #$2E
     beq @skip_entry ; '.'?
     
     ldy #11
     lda (buff_lo),y
     cmp #$0F             ; Skip VFAT Long File Name entries
     beq @skip_entry
     
     and #$08             ; Skip Volume Labels
     bne @skip_entry

     ldy #0    
     
  @copy_12byte:
     lda (buff_lo),y
     sta (list_lo),y
     iny
     cpy #12
     bne @copy_12byte
    
     lda list_lo ;C already set
     sbc #14
     sta list_lo
     bcs :+
           dec list_hi
           :
     ldy #26    
  @copy_clus_size:
     lda (buff_lo),y
     sta (list_lo),y
     iny
     cpy #32
     bne @copy_clus_size
  @next:
     lda #32
     clc
     adc list_lo
     sta list_lo
     bcc :+
           inc list_hi
           :
     inc ENTRY_REC      
  @skip_entry:
     lda #32
     clc
     adc buff_lo
     sta buff_lo
     bcc :+
         inc buff_hi
         :
     
     dex
     bne @parse_loop
         
  @end_of_sec: 
     lda #$0
     clc
     rts
     
  @end_of_dir:
     lda #$ff     ;Flag to represent EOD
     clc
     rts   
        
  

  

     
                                              lcl_extend_flg = lcl+0

create_directory_entry:
   lda cluster_lo
   sta start_clus_lo
   lda cluster_hi
   sta start_clus_hi
   
   lda #<sd_buff
   sta buff_lo
   lda #>sd_buff
   sta buff_hi
   
   lda #0
   sta lcl_extend_flg     ;Clear flag
   
   lda dir_start_lo
   ora dir_start_hi
   bne @setup_subdir
   
 @setup_rootdir:
   lda root_start+0
   sta arg_3
   lda root_start+1
   sta arg_2
   lda root_start+2
   sta arg_1
   lda root_start+3
   sta arg_0
   
   lda #32
   sta sector_remain
   jmp @start_scan
   
 @setup_subdir:
 
   lda dir_start_lo
   sta cluster_lo
   lda dir_start_hi
   sta cluster_hi
   jsr ClusterToLBA 
   
   lda sec_per_clus
   sta sector_remain
 @start_scan:
  @scan_sector:
   jsr sd_read_block
   bcc :+
        rts 
        :
   ldy #0
   ldx #0
  @scan_entry:
   lda (buff_lo),y
   beq @jmp_found_slot
   cmp #$E5
   beq @jmp_found_slot
  
   tya
   clc
   adc #32
   tay
   bne @scan_entry
   
   lda #>sd_buff
   cmp buff_hi
   bne @next_sector
   
   inc buff_hi
   jmp @scan_entry
@jmp_found_slot: 
   jmp @found_slot    
 @next_sector:
   lda #>sd_buff
   sta buff_hi 
   
   lda dir_start_lo
   ora dir_start_hi
   beq @root_advance
   
   jsr advance_sector
   bcc :+
       rts
       :
   beq @start_scan
   
   lda cluster_lo
   sta tail_clust_lo
   lda cluster_hi
   sta tail_clust_hi
   
   jsr extend_allocate_chain
   bcc :+
       rts
       :
   
   jsr ClusterToLBA 
       
   lda #0
   ldy #0
  :
   sta sd_buff,y
   sta sd_buff+256,y
   iny
   bne :-
   
   lda #$ff
   sta  lcl_extend_flg    ;set flag
   
   lda #<sd_buff
   sta buff_lo
   lda #>sd_buff
   sta buff_hi
   ldy #0  
   
   jmp @found_slot
   
 @init_clus:
   ldx sec_per_clus
   dex
   beq @done     ;to prevent sec_per_clus=1
 
 @init:   
   inc arg_3
   bne :+
       inc arg_2
   bne :+
       inc arg_1
   bne :+
       inc arg_0
       :
                         
   lda #0
   ldy #0
  :
   sta sd_buff,y
   sta sd_buff+256,y
   iny
   bne :-
   
  @write:   
   jsr sd_write_block  ;x preserved across sd_write_block
   bcc :+
       rts
       :      
   dex          ; dec sec_per_clus counter  
   bne @init
 @done:  
   clc
   rts    
   
 @root_advance:
   dec sector_remain
   beq @dir_full
   
   inc arg_3
   bne :+
       inc arg_2
   bne :+
       inc arg_1
   bne :+
       inc arg_0
       :
   jmp @start_scan 
   
 @dir_full:
   sec
   lda #ERR_DIR_FULL
   rts  
       
  @found_slot:

  @stamp_metadata:
   ldx #0
  @stamp_file_name:
   lda target_name,x
   sta (buff_lo),y
   inx
   iny
   cpx #11
   bne @stamp_file_name
   
 @stamp_attribute:
   lda attribute_byte
   sta (buff_lo),y
   iny
 @stamp_reserved:  
   lda #0
   ldx #14
   :
   sta (buff_lo),y
   iny
   dex
   bne :-
 @stamp_cluster_id: 
   lda start_clus_lo
   sta (buff_lo),y
   lda start_clus_hi
   iny
   sta (buff_lo),y
   iny
 @stamp_size:
   lda size+0
   sta (buff_lo),y
   iny
   lda size+1
   sta (buff_lo),y
   iny
   lda size+2
   sta (buff_lo),y
   iny
   lda size+3
   sta (buff_lo),y
 
 @save_dir:
   lda #<sd_buff
   sta buff_lo
   lda #>sd_buff
   sta buff_hi    
   
   jsr sd_write_block
   bcc :+
       rts
       :
   lda lcl_extend_flg  ;Flag to represent if new clus created and has to init rest
   bpl  :+
   jmp @init_clus
   :
   rts            ;carry already cleared




   init_dir_clust:
   lda #<sd_buff
   sta buff_lo
   lda #>sd_buff
   sta buff_hi
   
 @clear_buff: ;Clear first 512 byte 
   lda #$0
   ldy #0
  :
   sta sd_buff+0,y
   sta sd_buff+256,y
   iny
   bne :-
   
 @create_dot_entry:
   lda #'.'
   sta sd_buff+0
   
   ldx #10
   lda #' '
  :
   sta sd_buff,x
   dex
   bne :-
   
   lda #$10 ;directory attribute
   sta sd_buff+$0B
   
   lda cluster_lo
   sta sd_buff+$1A
   lda cluster_hi
   sta sd_buff+$1B
   
 @create_dotdot_entry:
   lda #'.'
   sta sd_buff+$20
   sta sd_buff+$21
   
   ldx #9
   lda #' '
  :
   sta sd_buff+$21,x
   dex
   bne :-
   
   lda #$10 ;directory attribute
   sta sd_buff+$2B
   
   lda dir_start_lo
   sta sd_buff+$3A
   lda dir_start_hi
   sta sd_buff+$3B
   
 @init_cluster:   
   jsr ClusterToLBA 
   
   lda sec_per_clus
   sta sector_remain
   
   jmp @write
 @pad_with_zero:
   lda #$0
   ldy #0
  :
   sta sd_buff+0,y
   sta sd_buff+256,y
   iny
   bne :-
  @write:  
   jsr sd_write_block
   bcc :+
       rts
       :
   
   dec sector_remain
   beq @done
   
   inc arg_3
   bne :+ 
       inc arg_2
   bne :+
       inc arg_1
   bne :+
       inc arg_0
   :
   jmp @pad_with_zero

 @done:  
   clc
   rts
   
     
 
   
 delete_dir_entry:
   lda entry_lba+0
   sta arg_3
   lda entry_lba+1
   sta arg_2
   lda entry_lba+2
   sta arg_1
   lda entry_lba+3
   sta arg_0
   
   lda #<sd_buff
   sta buff_lo
   lda #>sd_buff
   sta buff_hi
   
   jsr sd_read_block
   bcc :+
       rts
       :
   
   lda entry_ptr_lo
   sta buff_lo
   lda entry_ptr_hi
   sta buff_hi
   
   ldy #0
   lda #$E5 ;delete flag byte
   sta (buff_lo),y
   
   lda #<sd_buff
   sta buff_lo
   lda #>sd_buff
   sta buff_hi
   
   jsr sd_write_block
   bcc :+
        rts
        :
   
   clc
   rts

   