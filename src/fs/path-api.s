.segment "CODE"

fs_mount:
  jsr read_mbr
  bcs @failed
  jsr read_bootsector
  bcs @failed

  lda #FS_MOUNT
  sta fs_flags
  clc
@failed:
  rts


fs_mkdir:
   lda fs_flags
   and #FS_MOUNT
   bne :+
       lda #ERR_NOT_MOUNTED
       sec
       rts
       :    
       
   jsr resolve_path
   bcc :+
       rts
       :
   beq @file_already_exist       ;If file already exist,then exit
       
   lda cluster_lo
   sta dir_start_lo
   lda cluster_hi
   sta dir_start_hi
   
   lda #1
   sta clus_count
   jsr allocate_cluster_chain
   bcc :+
       rts
       :
       
   jsr init_dir_clust
   bcs @mid_fail
   
   lda #0
   sta size+0
   sta size+1
   sta size+2
   sta size+3

   lda #ATTR_DIRECTORY
   sta attribute_byte

   jsr create_directory_entry
   bcs @mid_fail

   clc
   rts
   
  @file_already_exist:
   sec
   lda #ERR_ALREADY_EXIST
   rts
 @mid_fail:
   jmp free_cluster_chain




                          lcl_clus_lo = lcl+0
                            lcl_clus_hi = lcl+1
   
 fs_rmdir:
   lda fs_flags
   and #FS_MOUNT
   bne :+
        lda #ERR_NOT_MOUNTED
        sec
        rts
        :
 
   jsr resolve_path
   bcc  :+
          rts
         :
   bpl :+
       lda #ERR_FILE_NOT_FOUND 
       sec
       rts
       :

   lda cluster_lo
   ora cluster_hi
   beq @root_dir
   
   lda attribute_byte
   and #ATTR_DIRECTORY        
   beq @not_dir

   lda cluster_lo       ;Storing starting cluster id
   sta lcl_clus_lo   
   lda cluster_hi
   sta lcl_clus_hi
   
   jsr ClusterToLBA 
   
   lda #>sd_buff
   sta buff_hi
   lda #<sd_buff
   sta buff_lo
   
   jsr sd_read_block
   bcc :+
       rts
       :
  
   lda sec_per_clus
   sta sector_remain
   
   lda #$40
   sta buff_lo          ;sd ram will always sit at $XX00,So direct load is enough
 @check_if_empty:   
   ldy #0
   ldx #0
  @loop:  
   lda (buff_lo),y
   beq @is_empty
   cmp #$E5    ;Is it deleted 
   bne @not_empty

   clc
   lda #32
   adc buff_lo
   sta buff_lo
   bcc :+
       inc buff_hi
       inx
       :
   cpx #2    
   bne @loop    
   
   jsr advance_sector
   bcc :+
       rts
       :
   bmi @is_empty    ;If is this the last cluster,then all file deleted so empty
   
   lda #>sd_buff
   sta buff_hi
   lda #<sd_buff
   sta buff_lo
   
   jsr sd_read_block    ;buff_lo reseted by ClusterToLBA 
   bcc :+
       rts
       :
   jmp @check_if_empty
   
  @is_empty:
   lda lcl_clus_lo    ;Restore start cluster id
   sta cluster_lo
   lda lcl_clus_hi
   sta cluster_hi
   
   jsr delete_dir_entry
   bcc  :+
         rts
         :
         
   jmp free_cluster_chain
   
 @not_dir:
   lda #ERR_IS_FILE
   sec
   rts
 @not_empty:
   lda #ERR_NOT_EMPTY
   sec
   rts
 @root_dir:
   lda #ERR_IS_ROOT     
   sec
   rts            
   



 fs_readdir:
   sec
   lda fs_flags
   and #FS_MOUNT
   bne :+
       lda #ERR_NOT_MOUNTED
       rts
       :    
        
   lda fs_flags
   and #FS_IS_DIR
   bne :+
       lda #ERR_INV_OPERATION
       rts
       :
  
   lda fs_flags
   and #FS_IS_EOD
   beq :+
       lda #ERR_DIR_END
       sec
       rts
       :
           
   lda sys_rw_buff+0
   sta list_lo
   lda sys_rw_buff+1
   sta list_hi
   
   lda node_curr_clust+0
   sta cluster_lo
   lda node_curr_clust+1
   sta cluster_hi
   
   jsr ClusterToLBA
   
   lda node_curr_sect   
   clc
   adc arg_3
   sta arg_3
   bcc :+
       inc arg_2
   bne :+
       inc arg_1
   bne :+
       inc arg_0
       :        
   
   jsr list_directory 
   bcc :+
       rts
       :
   bmi @end_of_dir 
   
   lda node_start_clust+0
   ora node_start_clust+1
   bne @not_root 
   
   ldx node_curr_sect
   inx
   cpx #32
   bne @update_index
   
 @end_of_dir:    
   lda fs_flags
   ora #FS_IS_EOD
   sta fs_flags

   lda ENTRY_REC       
   clc
   rts
       
 @not_root:  
   ldx node_curr_sect
   inx
   cpx sec_per_clus
   beq @next_cluster
 
 @update_index:
   lda ENTRY_REC       
   stx node_curr_sect
   clc
   rts
       
 @next_cluster:
   jsr get_next_cluster
   bcc :+
       rts
       :
   bmi @end_of_dir
   
   lda cluster_lo
   sta node_curr_clust+0
   lda cluster_hi
   sta node_curr_clust+1
   
   lda #0
   sta node_curr_sect
   
   lda ENTRY_REC       
   clc
   rts



fs_create:
   lda fs_flags
   and #FS_MOUNT
   bne :+
       lda #ERR_NOT_MOUNTED
       sec
       rts
       :    
       
   jsr resolve_path
   bcc :+
       rts
       :
   beq @file_already_exist       ;If file already exist,then exit

   lda cluster_lo
   sta dir_start_lo
   lda cluster_hi
   sta dir_start_hi

   lda #0
   sta cluster_lo
   sta cluster_hi
   sta size+0
   sta size+1
   sta size+2
   sta size+3

   lda #ATTR_NORMAL
   sta attribute_byte

   jmp create_directory_entry

  @file_already_exist:
   sec
   lda #ERR_ALREADY_EXIST
   rts


 fs_remove:
   lda fs_flags
   and #FS_MOUNT
   bne :+
       lda #ERR_NOT_MOUNTED
       sec
       rts
       :   

   lda fs_flags
   and #FS_OPEN
   beq :+
       lda #ERR_IS_OPEN
       sec
       rts
       :       
   jsr resolve_path
   bcc  :+
          rts
         :
   bmi @doesnt_exist
   
   lda attribute_byte
   cmp #ATTR_DIRECTORY
   bne :+
       lda #ERR_IS_DIR
       sec
       rts
       :
       
                      ; 1. Invalidate the directory entry FIRST (Data safety)
   jsr delete_dir_entry
   bcc  :+
          rts
         :

                      ; 2. Then free the cluster chain in the FAT
   lda cluster_lo
   ora cluster_hi
   beq @skip_fat_free      ; If cluster == 0, skip freeing chain
   
   jmp free_cluster_chain
  
@skip_fat_free: 
   clc
   rts

@doesnt_exist:
   lda #ERR_FILE_NOT_FOUND
   sec
   rts
   
      
  
 fs_stat:
   lda fs_flags
   and #FS_MOUNT
   bne :+
       lda #ERR_NOT_MOUNTED
       sec
       rts
        :    
        
   jsr resolve_path
   bcc :+
       rts
       :
       
   bmi @file_not_found
   
   ldy #0
 @name_loop:
   lda target_name,y
   sta (sys_rw_buff),y
   iny
   cpy #11
   bne @name_loop
   
   lda attribute_byte
   sta (sys_rw_buff),y
   iny
   
   lda cluster_lo
   sta (sys_rw_buff),y
   iny
   lda cluster_hi
   sta (sys_rw_buff),y
   iny

   lda size+0
   sta (sys_rw_buff),y
   iny
   lda size+1
   sta (sys_rw_buff),y
   iny
   lda size+2
   sta (sys_rw_buff),y
   iny
   lda size+3
   sta (sys_rw_buff),y
   
   clc
   rts
  @file_not_found:
   sec
   lda #ERR_FILE_NOT_FOUND
   rts


fs_rename:
   
   lcl_ptr     = lcl+4
   lcl_lo      = lcl+6
   lcl_hi      = lcl+7
   lcl_attr    = lcl+8
   lcl_size    = lcl+9
   lcl_lba     = lcl+13

   lda fs_flags
   and #FS_MOUNT
   bne :+
        sec
        lda #ERR_NOT_MOUNTED
        rts
        :       
   lda fs_flags
   and #FS_OPEN 
   beq :+
        sec
        lda #ERR_IS_OPEN
        rts
        :
   
   lda sys_old_path+0        ;Check if old file exist
   sta path_lo
   lda sys_old_path+1
   sta path_hi
   
   jsr resolve_path
   bcc :+
        rts
        :
   bpl :+
        sec
        lda #ERR_FILE_NOT_FOUND
        rts
        :
   
   lda attribute_byte
   cmp #ATTR_DIRECTORY
   bne @not_root
   lda cluster_lo
   ora cluster_hi
   bne @not_root
   sec
   lda #ERR_IS_ROOT
   rts
        
 @not_root:   
   lda cluster_lo     
   sta lcl_lo
   lda cluster_hi      ;temp store all info
   sta lcl_hi
   
   lda size+0
   sta lcl_size
   lda size+1
   sta lcl_size+1
   lda size+2
   sta lcl_size+2
   lda size+3
   sta lcl_size+3
   
   lda attribute_byte
   sta lcl_attr

   lda entry_lba+0
   sta lcl_lba+0
   lda entry_lba+1
   sta lcl_lba+1
   lda entry_lba+2
   sta lcl_lba+2
   lda entry_lba+3
   sta lcl_lba+3
   
   lda entry_ptr_lo
   sta lcl_ptr+0
   lda entry_ptr_hi
   sta lcl_ptr+1
   
   lda cwd_cluster_lo        ;change cwd cluster for some time to trick resolve_path
   pha
   lda cwd_cluster_hi
   pha
   
   lda dir_start_lo
   sta cwd_cluster_lo
   lda dir_start_hi
   sta cwd_cluster_hi
         
   lda sys_new_path+0
   sta path_lo
   lda sys_new_path+1
   sta path_hi
   
   jsr resolve_path        ;get target_name,new parent cluster filled
   bcc  :+
        jmp @rest_and_ext
        :
   bmi :+
        sec
        lda #ERR_ALREADY_EXIST
        jmp @rest_and_ext
        :
        
   ldy lcl_hi              ;check if dir get copied to itself
   cpy dir_start_hi
   bne :+
        lda lcl_lo
        cmp dir_start_lo
        bne :+
            sec
            lda #ERR_INV_OPERATION
            jmp @rest_and_ext
        :
   
   sty cluster_hi         ;restores old path's entry value
   lda lcl_lo
   sta cluster_lo
   
   lda lcl_size
   sta size+0
   lda lcl_size+1
   sta size+1
   lda lcl_size+2
   sta size+2
   lda lcl_size+3
   sta size+3
   
   lda lcl_attr
   sta attribute_byte

   lda lcl_lba+0
   sta entry_lba+0
   lda lcl_lba+1
   sta entry_lba+1
   lda lcl_lba+2
   sta entry_lba+2
   lda lcl_lba+3
   sta entry_lba+3
   
   lda lcl_ptr+0
   sta entry_ptr_lo
   lda lcl_ptr+1
   sta entry_ptr_hi
   
   jsr create_directory_entry
   bcs @rest_and_ext
        
   jsr delete_dir_entry            ;delete old engry
   bcs @rest_and_ext
   
   lda attribute_byte                ;If dir,update '..' cluster id
   cmp #ATTR_DIRECTORY
   bne @rest_and_ext
   
   lda lcl_hi
   sta cluster_hi         ;restores old path's entry value
   lda lcl_lo
   sta cluster_lo
   
   jsr ClusterToLBA
   
   lda #>sd_buff
   sta buff_hi
   lda #<sd_buff
   sta buff_lo
   
   jsr sd_read_block
   bcs @rest_and_ext
   
   ldy #$3A
   lda dir_start_lo
   sta (buff_lo),y
   iny
   lda dir_start_hi
   sta (buff_lo),y
   
   jsr sd_write_block
@rest_and_ext:
   tax
   pla 
   sta cwd_cluster_hi
   pla
   sta cwd_cluster_lo
   txa
   rts
    


     
                                     lcl_free_clus_hi = lcl+0
                                     lcl_fat_tail   = lcl+2
fs_statvfs:
   lda fs_flags
   and #FS_MOUNT
   bne :+
        lda #ERR_NOT_MOUNTED
        sec
        rts
        :
  
   lda fat_start+0
   sta arg_3
   lda fat_start+1
   sta arg_2
   lda fat_start+2
   sta arg_1
   lda fat_start+3
   sta arg_0 
   
   ; fat_tail = sec_per_fat*256 - (max_clust+1), 16-bit
    clc
    lda max_clust+0
    adc #1
    sta scr+0
    lda max_clust+1
    adc #0
    sta scr+1             

    sec                    
    lda #0
    sbc scr+0
    sta lcl_fat_tail+0
    lda sec_per_fat+0
    sbc scr+1
    sta lcl_fat_tail+1
    
   lda sec_per_fat+0  
   sta sector_remain
   
   lda #>sd_buff
   sta buff_hi
   lda #<sd_buff
   sta buff_lo
   
   ldx #0
   stx lcl_free_clus_hi
   jmp @read_sd
   
 @fat_loop:
   dec sector_remain
   beq @loop_done
 @read_sd:  
   jsr sd_read_block
   bcc :+
        rts
       :
   ldy #0    
 @sector_loop:
   lda (buff_lo),y
   iny
   ora (buff_lo),y
   bne @skip
  @not_occupied:   
   inx                 ;increment free_cluster_lo
   bne @skip
   inc lcl_free_clus_hi           ;increment free_cluster_hi
  @skip:  
   iny
   bne @sector_loop
   
   bcs @next_sector    ;check if clc set by sd_read_block has been modified,if yes then we are in 2nd page
   
   inc buff_hi
   sec               ;set flag to know its 2nd page
   jmp @sector_loop
   
  @next_sector:
   inc arg_3
   bne :+
       inc arg_2
   bne :+
       inc arg_1
   bne :+
       inc arg_0
       :    
   
   lda #>sd_buff       ;reload sd ptr hi byte
   sta buff_hi
   
   jmp @fat_loop
   
 @loop_done:   
   sec
   txa
   sbc lcl_fat_tail+0
   sta free_bytes+0
   lda lcl_free_clus_hi
   sbc lcl_fat_tail+1
   sta free_bytes+1
   lda #0
   sta free_bytes+2
   sta free_bytes+3
  
   ldx #9
   lda sec_per_clus
  @get_pos:
   lsr 
   beq @shift_x_times
   inx
   jmp @get_pos
 
  @shift_x_times:
   asl free_bytes+0
   rol free_bytes+1
   rol free_bytes+2
   rol free_bytes+3
   dex
   bne @shift_x_times
   
   clc
   rts
  
  
