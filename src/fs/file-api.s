.segment "CODE"


fs_open:
   sec
   lda fs_flags
   and #FS_MOUNT
   bne :+
       lda #ERR_NOT_MOUNTED
       rts
        :
   lda fs_flags
   and #FS_DIRTY
   beq :+
       lda #ERR_IS_DIRTY
       rts
       :
  
   lda fs_flags      ;Turn off OPEN flag to avoid callind fs routines with wrong arg incase of mid faliure
   and #(FS_OPEN|FS_IS_DIR) ^ $FF
   sta fs_flags
   
   lda sys_open_mode
   and #O_RDWR
   beq @invalid   ;Either of read/write has to be set
   
   lda sys_open_mode
   and #O_TRUNC|O_APPEND
   beq :+
       lda sys_open_mode
       and #O_WR  ;since RDWR is both O_WRONLY AND O_RDONLY flag set,comparing O_WRONLY is enough
       beq @invalid
       :
   
   jsr resolve_path
   bcc :+
       rts
       :
       
   beq @file_found  ;Return 0 with CLC if found otherwise $FF with CLC
  @file_not_found:
   lda sys_open_mode
   and #O_CREAT
   bne :+
       lda #ERR_FILE_NOT_FOUND
       sec
       rts
       :
   
   
   lda cluster_lo         ;From resolve_path
   sta parent_clust+0
   lda cluster_hi
   sta parent_clust+1
   
   lda #0
   sta cluster_lo
   sta cluster_hi
   sta size+0
   sta size+1
   sta size+2
   sta size+3

   lda #ATTR_NORMAL
   sta attribute_byte
   
   jsr create_directory_entry
   bcc :+
       rts
       : 
       
   lda #0
   sta cluster_lo
   sta cluster_hi
   sta size+0
   sta size+1
   sta size+2
   sta size+3
   sta attribute_byte
   
   jmp @set_parm
 @invalid:
   lda #ERR_INV_OPERATION
   sec
   rts           
 @file_found:      
   lda sys_open_mode
   and #O_EXCL
   beq :+
       lda #ERR_ALREADY_EXIST
       sec
       rts
       :
       
 @set_parm:   
   lda cluster_lo
   sta node_start_clust+0
   sta node_curr_clust+0
   lda cluster_hi
   sta node_start_clust+1
   sta node_curr_clust+1
   
   lda size+0
   sta node_size+0
   lda size+1
   sta node_size+1
   lda size+2
   sta node_size+2
   lda size+3
   sta node_size+3
   
   lda sys_open_mode
   and #O_RDWR|O_APPEND
   sta open_mode
 
   lda attribute_byte
   and #$10         ;If it is directory?
   bne @is_dir
   
   lda sys_open_mode
   and #O_DIR
   beq :+
       lda #ERR_IS_FILE
       sec
       rts
       :
   
   lda #0
   sta node_pos+0
   sta node_pos+1
   sta node_pos+2
   sta node_pos+3

   lda sys_open_mode    
   and #O_TRUNC|O_APPEND
   beq @done
   
 @check_mode: 
   cmp #O_APPEND
   beq @handle_append
   
 @handle_trunc:
   lda #0
   sta sys_new_size+0 
   sta sys_new_size+1
   sta sys_new_size+2 
   sta sys_new_size+3
   jsr fs_trunc_internal
   bcc :+
       rts
       :
       
 @check_for_append:
   lda sys_open_mode
   and #O_APPEND
   beq @done   
   
 @handle_append:      
   lda #0
   sta sys_seek_parm+0
   sta sys_seek_parm+1
   sta sys_seek_parm+2
   sta sys_seek_parm+3
   lda #SEEK_END

   jsr fs_seek_internal
   bcc :+
       rts
       :
 @done:
   lda fs_flags
   and #FS_IS_DIR ^ $FF 
   ora #FS_OPEN
   sta fs_flags 
   
   clc
   rts
   
 @is_dir:
   lda sys_open_mode
   and #O_DIR
   bne :+
       lda #ERR_IS_DIR
       sec
       rts
       :
   lda fs_flags
   ora #FS_IS_DIR | FS_OPEN
   sta fs_flags 
   
   lda #0
   sta node_curr_sect
   
   clc
   rts   




fs_read: 
  lda #O_RD
  jsr rw_check
  bcc :+
       rts
       :
      
  lda node_size+0
  sec
  sbc node_pos+0
  sta rem_bytes+0
  lda node_size+1
  sbc node_pos+1
  sta rem_bytes+1
  lda node_size+2
  sbc node_pos+2
  sta rem_bytes+2
  lda node_size+3
  sbc node_pos+3
  sta rem_bytes+3
  
  lda rem_bytes+0
  ora rem_bytes+1
  ora rem_bytes+2
  ora rem_bytes+3
  beq @read_zero_bytes
  
  lda sys_rw_count+0
  ora sys_rw_count+1
  bne :+
 @read_zero_bytes:
  sta sys_rw_count+0        ;A contain 0
  sta sys_rw_count+1
  clc 
  rts
  : 

  lda sys_rw_buff+0
  sta dest_lo
  sta buff_lo
  lda sys_rw_buff+1
  sta dest_hi
  sta buff_hi

 @get_min: 
  lda rem_bytes+3
  ora rem_bytes+2
  bne @req_min
  
  lda rem_bytes+1
  cmp sys_rw_count+1
  bcc @rem_min
  bne @req_min
  
  lda rem_bytes+0
  cmp sys_rw_count+0
  bcc @rem_min

 @req_min:
  ldx sys_rw_count+0
  ldy sys_rw_count+1
  jmp @store_size
 @rem_min:
  ldx rem_bytes+0
  ldy rem_bytes+1
 @store_size:
  stx size+0
  stx sys_rw_count+0
  sty size+1
  sty sys_rw_count+1

  jsr locate_cursor

  lda at_end
  bne @next_sector
  
  lda node_curr_ofs+0
  ora node_curr_ofs+1
  beq @sector_loop

 @read_at_offset: 
  lda #<sd_buff
  sta buff_lo
  lda #>sd_buff
  sta buff_hi
     
  jsr sd_read_block
  bcc :+
      rts
      :

  lda #<sd_buff
  clc
  adc node_curr_ofs+0
  sta src_lo
  lda #>sd_buff
  adc node_curr_ofs+1
  sta src_hi
  
@partial_head:
  jsr calc_chunk
  jsr copy_x_bytes
  
  lda size+0
  sec
  sbc chunk_len+0
  sta size+0
  lda size+1
  sbc chunk_len+1
  sta size+1
  
  ora size+0
  beq @load_done
  
  lda dest_lo
  sta buff_lo
  lda dest_hi
  sta buff_hi
  
  jsr advance_sector
  bcs @sd_failed
  bne @ended_prematurely     
  
@sector_loop:  
  lda size+1 ;if <= 512b
  cmp #2
  bcc @partial_tail
  
@full_body:
  jsr sd_read_block
  bcs @sd_failed
     
  inc buff_hi
  inc buff_hi
     
  lda size+1  ;sub 512 from size
  sec
  sbc #2
  sta size+1
     
  ora size+0
  beq @load_done
  
@next_sector:   
  jsr advance_sector
  bcs @sd_failed
  
  bmi @ended_prematurely    
  jmp @sector_loop
       
@partial_tail:
  lda size+1
  ora size+0
  beq @load_done 

  lda buff_lo
  sta dest_lo
  lda buff_hi
  sta dest_hi

  lda #<sd_buff
  sta buff_lo
  sta src_lo
  lda #>sd_buff
  sta buff_hi
  sta src_hi

  jsr sd_read_block
  bcs @sd_failed
  
  lda size+1
  sta chunk_len+1
  lda size+0
  sta chunk_len+0

  jsr copy_x_bytes
  
@load_done:
  jsr update_curr_parm
  clc
  rts

@ended_prematurely:
  lda #ERR_PREMATURE_EOF
  sec
@sd_failed:  
  rts




                         lcl_ptr_lo = lcl+4
                         lcl_ptr_hi = lcl+5

fs_write:
  lda #O_WR
  jsr rw_check
  bcc :+
      rts
      :
  
  lda sys_rw_count+0
  ora sys_rw_count+1
  bne :+
      clc
      rts
      :
      
  lda #0
  sta size+2
  sta size+3    
  
  lda node_start_clust+0
  ora node_start_clust+1
  bne @non_zero
  
  lda sys_rw_count+0
  sta size+0
  lda sys_rw_count+1
  sta size+1
  
  jsr size_to_clusters
  jsr allocate_cluster_chain
  bcc :+
      rts
      :
  
  lda cluster_lo           ; first cluster of the new chain
  sta node_start_clust+0
  sta node_curr_clust+0
  lda cluster_hi
  sta node_start_clust+1
  sta node_curr_clust+1
  jmp @init_write
  
 @non_zero: 
  lda open_mode
  and #O_APPEND
  beq @init_write

 @append_handler:
  lda #0
  sta sys_seek_parm+0  
  sta sys_seek_parm+1
  sta sys_seek_parm+2
  sta sys_seek_parm+3
   
  lda #SEEK_END
  jsr fs_seek
  bcc :+
      rts
      :
 @init_write:    
  lda sys_rw_buff+0
  sta buff_lo
  lda sys_rw_buff+1
  sta buff_hi 
     
  lda sys_rw_count+0
  sta size+0
  lda sys_rw_count+1
  sta size+1

  jsr locate_cursor

  lda at_end         ;Check if sector aligned,then adv sector
  bne @next_sector
  
  lda node_curr_ofs+0  ;If ofs is zero but not sector aligned
  ora node_curr_ofs+1
  beq @sector_loop
 
@partial_head:
  jsr calc_chunk
  
  jsr do_rwm
  bcc :+
       rts
       :

  lda size+0
  sec
  sbc chunk_len+0
  sta size+0
  lda size+1
  sbc chunk_len+1
  sta size+1
  
  ora size+0
  beq @write_done

  lda src_lo
  sta buff_lo
  lda src_hi
  sta buff_hi
  
  jsr advance_sector
  bcc :+
      rts
      :
  bmi @alloc_clus

@sector_loop:  
  lda size+1 ;if <= 512b
  cmp #2
  bcc @partial_tail

@full_body:
  jsr sd_write_block
  bcc :+
      rts
      :
     
  inc buff_hi
  inc buff_hi
     
  lda size+1  ;sub 512 from size
  sec
  sbc #2
  sta size+1
     
  ora size+0
  beq @write_done
   
@next_sector:   
  jsr advance_sector
  bcc :+
       rts
       :
  beq @sector_loop
  
@alloc_clus:  
  lda cluster_lo
  sta tail_clust_lo
  lda cluster_hi
  sta tail_clust_hi

  lda buff_lo
  sta lcl_ptr_lo
  lda buff_hi
  sta lcl_ptr_hi

  jsr size_to_clusters
  jsr allocate_cluster_chain
  bcs @sd_failed
  jsr link_two_chain
  bcs @sd_failed

  lda lcl_ptr_lo
  sta buff_lo
  lda lcl_ptr_hi
  sta buff_hi

  jsr ClusterToLBA
  jmp @sector_loop
       
@partial_tail:
  lda size+1
  ora size+0
  beq @write_done 

  lda #0
  sta node_curr_ofs+0
  sta node_curr_ofs+1
  
  lda size+1
  sta chunk_len+1
  lda size+0
  sta chunk_len+0

  jsr do_rwm
  bcs @sd_failed
  
@write_done:
  jsr update_curr_parm

  sec
  lda node_size+0
  sbc node_pos+0
  lda node_size+1
  sbc node_pos+1
  lda node_size+2
  sbc node_pos+2
  lda node_size+3
  sbc node_pos+3
  bcs @no_change           ; Carry=1 means node_size >= node_pos (No file growth!)

  lda node_pos+0           ;Update node_size to new file size (node_pos)
  sta node_size+0
  lda node_pos+1
  sta node_size+1
  lda node_pos+2
  sta node_size+2
  lda node_pos+3
  sta node_size+3

  lda fs_flags
  ora #FS_DIRTY          
  sta fs_flags

@no_change:
  clc
  rts

@sd_failed:
  rts

                                         lcl_old_clust_cnt = lcl+0

  fs_seek:
  tay
  lda #O_RDWR
  jsr rw_check
  bcc :+
      rts
      :
  tya
  
fs_seek_internal:
  cmp #SEEK_END
  beq @seek_end_handler
  cmp #SEEK_SET
  beq @seek_set_handler
  cmp #SEEK_CUR
  beq @seek_cur_handler
  sec
  lda #ERR_INV_OPERATION 
  rts
 
 @seek_cur_handler:
  lda node_pos+0
  clc
  adc sys_seek_parm+0
  sta new_pos+0
  lda node_pos+1
  adc sys_seek_parm+1
  sta new_pos+1
  lda node_pos+2
  adc sys_seek_parm+2
  sta new_pos+2
  lda node_pos+3
  adc sys_seek_parm+3
  sta new_pos+3
  jmp @seek_offset
  
 @seek_end_handler:
  lda node_size+0    
  clc
  adc sys_seek_parm+0
  sta new_pos+0
  lda node_size+1
  adc sys_seek_parm+1
  sta new_pos+1
  lda node_size+2
  adc sys_seek_parm+2
  sta new_pos+2
  lda node_size+3
  adc sys_seek_parm+3
  sta new_pos+3
  jmp @seek_offset
 
 @seek_set_handler:
  lda sys_seek_parm+0
  sta new_pos+0
  lda sys_seek_parm+1
  sta new_pos+1
  lda sys_seek_parm+2
  sta new_pos+2  
  lda sys_seek_parm+3
  sta new_pos+3

 @seek_offset:
  
  lda new_pos+3
  cmp node_size+3
  bcc @pos_valid       ; new_pos+3 < node_size+3 -> Valid
  bne @pos_invalid     ; new_pos+3 > node_size+3 -> Invalid

  lda new_pos+2
  cmp node_size+2
  bcc @pos_valid
  bne @pos_invalid

  lda new_pos+1
  cmp node_size+1
  bcc @pos_valid
  bne @pos_invalid

  lda new_pos+0
  cmp node_size+0
  bcc @pos_valid       ; new_pos+0 < node_size+0 -> Valid
  beq @pos_valid       ; new_pos+0 == node_size+0 -> Valid (Exact EOF)

@pos_invalid:
  lda #ERR_INV_OPERATION
  sec
  rts

@pos_valid:
  lda node_pos+3          ;Storing current node positon to find current cluster index
  sta size+3
  lda node_pos+2
  sta size+2
  lda node_pos+1
  sta size+1
  lda node_pos+0
  sta size+0
  
  jsr pos_to_cursor_idx   ;store current cluster index
  lda clus_count+0
  sta lcl_old_clust_cnt+0
  lda clus_count+1  
  sta lcl_old_clust_cnt+1

  lda new_pos+0          ;get argument ready to call pos_to_cluster_idx to get new cluster index   
  sta size+0
  lda new_pos+1
  sta size+1
  lda new_pos+2
  sta size+2
  lda new_pos+3
  sta size+3
  
  jsr pos_to_cursor_idx  ;check if new cluster index >,<,= current cluster index
  lda clus_count+1
  cmp lcl_old_clust_cnt+1
  bcc @start_from_orgin
  bne @start_from_curr

  lda clus_count+0       
  cmp lcl_old_clust_cnt+0
  bcc @start_from_orgin
  beq @get_offset        ;If =,then cluster is same,just find rest of pararmeters
  
@start_from_curr:        ;If >,then start to find new cluster from current cluster onward
  lda node_curr_clust+0
  sta cluster_lo
  lda node_curr_clust+1
  sta cluster_hi
  
  lda clus_count+0      ;Get how many clusters difference between them,so call get_next_cluster that much time
  sec  
  sbc lcl_old_clust_cnt+0
  tax
  lda clus_count+1
  sbc lcl_old_clust_cnt+1
  sta clus_count+1
  txa
  ora clus_count+1
  beq @done
  jmp @loop
  
@start_from_orgin:      ;If <,then start from very beginning
  lda node_start_clust+0
  sta cluster_lo
  lda node_start_clust+1
  sta cluster_hi  
 
  lda clus_count+0
  tax
  ora clus_count+1
  beq @done
    
@loop:
  jsr get_next_cluster
  bcc :+
        rts
        :
  txa
  bne :+
        dec clus_count+1
        :
  dex                 ;dec lo byte    
  txa
  ora clus_count+1
  bne @loop
    
 @done:    
  lda cluster_lo
  sta node_curr_clust+0
  lda cluster_hi
  sta node_curr_clust+1
  
 @get_offset:          
  lda new_pos+0
  sta node_pos+0
  lda new_pos+1
  sta node_pos+1
  lda new_pos+2
  sta node_pos+2
  lda new_pos+3
  sta node_pos+3
     
  clc
  rts


 fs_trunc:
    lda #O_WR
    jsr rw_check
    bcc :+
         rts
         :
 fs_trunc_internal:

    lda node_start_clust+0
    ora node_start_clust+1
    bne @has_chain
    
    lda sys_new_size+0
    ora sys_new_size+1
    ora sys_new_size+2
    ora sys_new_size+3
    bne @invalid
    jmp @done
  @invalid:
   lda #ERR_INV_OPERATION
   sec
   rts 
   
   @has_chain:
    lda node_start_clust+0
    sta cluster_lo
    lda node_start_clust+1
    sta cluster_hi
    
    lda sys_new_size+0
    ora sys_new_size+1
    ora sys_new_size+2
    ora sys_new_size+3
    bne :+
         jmp @clear_file
         :
    
    lda node_size+3   
    cmp sys_new_size+3     
    bcc @invalid         ;If shrinked size > orginal size 
    bne @shrink          ;If <

    lda node_size+2   
    cmp sys_new_size+2     
    bcc @invalid         ;If shrinked size > orginal size 
    bne @shrink          ;If <   

    lda node_size+1   
    cmp sys_new_size+1     
    bcc @invalid         ;If shrinked size > orginal size 
    bne @shrink          ;If <   
   
    lda node_size+0   ;if hi_bytes equals
    cmp sys_new_size+0
    bcc @invalid         ;If shrinked size  > orginal size
    bne :+               ;if shrinked size = orginal size,then rts
        clc
        rts
        :
        
  @shrink:
    lda sys_new_size+0
    sta size+0
    lda sys_new_size+1
    sta size+1
    lda sys_new_size+2
    sta size+2
    lda sys_new_size+3
    sta size+3
    
    jsr size_to_clusters
    lda clus_count+0
    tax
    ora clus_count+1
    beq @done
    
  @loop:
    jsr get_next_cluster
    bcc :+
        rts
        :
    bmi @done
         
    txa
    bne :+
        dec clus_count+1
        :
    dex                 ;dec lo byte
  
    txa
    ora clus_count+1
    bne @loop
    
    ldy #0            ;get_next_cluster set the buff_lo/hi pointing at exact entry position
    lda #$FF
    sta (buff_lo),y    ;Marking the last cluster as end of chain
    iny
    sta (buff_lo),y
    
    lda #<sd_buff   ;reset pointed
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
   
    jsr free_cluster_chain
    bcc :+
       rts
       :
    jmp @done

 @clear_file:
   jsr free_cluster_chain
   bcc :+
       rts
       :
  
   lda #0
   sta node_start_clust+0
   sta node_start_clust+1 

 @done:   
   lda sys_new_size+0
   sta node_size+0
   lda sys_new_size+1
   sta node_size+1
   lda sys_new_size+2
   sta node_size+2
   lda sys_new_size+3
   sta node_size+3
   
   lda #0
   sta node_pos+0
   sta node_pos+1
   sta node_pos+2
   sta node_pos+3
   
   lda node_start_clust+0
   sta node_curr_clust+0
   lda node_start_clust+1
   sta node_curr_clust+1
   lda fs_flags
   ora #FS_DIRTY
   sta fs_flags
  
   clc
   rts      
   




fs_close:
   sec        ;incase any error,rts with sec
   lda fs_flags
   and #FS_MOUNT
   bne :+
        lda #ERR_NOT_MOUNTED
        rts
        :
        
   lda fs_flags
   and #FS_OPEN
   bne :+
       lda #ERR_INV_OPERATION 
       rts
       :
       
   lda fs_flags    
   and #FS_DIRTY
   beq @done
   
  @update_dir: 
   lda entry_lba+0
   sta arg_3
   lda entry_lba+1
   sta arg_2
   lda entry_lba+2
   sta arg_1
   lda entry_lba+3
   sta arg_0
   
   lda #<sd_buff  ;init buff
   sta buff_lo
   lda #>sd_buff
   sta buff_hi
     
   jsr sd_read_block 
   bcc :+
       rts
       :
  
   ldy #26
   lda node_start_clust+0
   sta (entry_ptr_lo),y
   iny
   lda node_start_clust+1
   sta (entry_ptr_lo),y  
  
   ldy #28
   lda node_size+0
   sta (entry_ptr_lo),y
   iny
   lda node_size+1
   sta (entry_ptr_lo),y
   iny    
   lda node_size+2
   sta (entry_ptr_lo),y  
   iny
   lda node_size+3
   sta (entry_ptr_lo),y  
   
   jsr sd_write_block 
   bcc :+
       rts
       :
       
  @done:
   lda fs_flags
   and #(FS_DIRTY|FS_OPEN) ^ $FF
   sta fs_flags
   clc
   rts



  
do_rwm:
  lda buff_lo
  sta src_lo
  lda buff_hi
  sta src_hi

  lda #<sd_buff
  sta buff_lo
  lda #>sd_buff
  sta buff_hi

  jsr sd_read_block
  bcc :+
      rts
      :
 
  clc                    ; dest = sd_buff + ofs
  lda #<sd_buff
  adc node_curr_ofs+0
  sta dest_lo
  lda #>sd_buff
  adc node_curr_ofs+1
  sta dest_hi

  jsr copy_x_bytes

  jmp sd_write_block
  

                                         
                                                  
  

 rw_check:
    and open_mode
    beq @err_access

    lda fs_flags
    and #(FS_MOUNT | FS_OPEN | FS_IS_DIR)
    cmp #(FS_MOUNT | FS_OPEN)
    bne @err_flags

    clc
    rts

@err_access:
    lda #ERR_ACCESS_DENIED
    sec
    rts

@err_flags:
    sec
    lda fs_flags
    and #FS_MOUNT
    beq @not_mounted

    lda fs_flags
    and #FS_OPEN
    beq @not_open

    lda #ERR_INV_OPERATION
    rts

@not_mounted:
    lda #ERR_NOT_MOUNTED
    rts

@not_open:
    lda #ERR_NOT_OPEN
    rts



copy_x_bytes:
   ldy #0
   ldx chunk_len+1
   beq @byte
 @page:
   :
   lda (src_lo),y
   sta (dest_lo),y   
   iny
   bne :-
   
   inc src_hi
   inc dest_hi
   dex
   bne @page
 @byte:
   ldx chunk_len+0
   beq @done
   :
   lda (src_lo),y
   sta (dest_lo),y   
   iny
   dex
   bne :-  

   tya
   clc
   adc dest_lo
   sta dest_lo
   bcc :+
       inc dest_hi
       :  
   tya 
   clc
   adc src_lo
   sta src_lo
   bcc :+
        inc src_hi
        :
@done:
   rts     
    

  
