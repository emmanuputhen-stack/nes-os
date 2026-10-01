; ==============================================================================
;
;   ███████╗███████╗     █████╗ ██████╗ ██╗
;   ██╔════╝██╔════╝    ██╔══██╗██╔══██╗██║
;   █████╗  ███████╗    ███████║██████╔╝██║
;   ██╔══╝  ╚════██║    ██╔══██║██╔═══╝ ██║
;   ██║     ███████║    ██║  ██ ║██║     ██║
;   ╚═╝     ╚══════╝    ╚═╝  ╚═╝╚══╝     ╚═╝
;
;   Layer:       High-Level API (system call interface)
;   Description: Contain all mainstream file system manuplation routines
; ==============================================================================

;===========================================================================
; Function:   fs_mount
; Layer:      High-Level API (system call)
; Input:      Nothing
; Output:     CLC (Success) or SEC + Error Code in A (Fail)
;             Populate BIOS Parameters in respected zeropages
;             Set FS_MOUNT flag in fs_flags
;===========================================================================

fs_mount:
  jsr read_mbr
  bcc :+
      rts
      :
  jsr read_bootsector
  bcc :+ 
      rts
      :
  lda #FS_MOUNT
  sta fs_flags    
  clc
  rts      

;===========================================================================
; Function:   fs_unmount
; Layer:      High-Level API (system call)
; Purpose:    Safely unmounts the filesystem volume, closing open handles
;             and clearing global filesystem state flags.
; Input:      fs_flags = Global system state flags
; Output:     Carry Clear = Success
;             Carry Set   = Error (A = ERR_NOT_MOUNTED or fs_close error)
; Modifies:   A, fs_flags
;===========================================================================

 fs_unmount:
    lda fs_flags
    and #FS_MOUNT
    bne :+
        lda #ERR_NOT_MOUNTED
        sec
        rts
        :
   lda fs_flags
   and #FS_OPEN
   beq @unmount
   
   jsr fs_close
   bcc :+
       rts
       :
       
 @unmount:
   lda #0
   sta fs_flags   ;clear whole flag which include FS_MOUNT
   clc
   rts  
   
;===========================================================================
; Function:   fs_seek
; Layer:      High-Level API (system call)
; Purpose:    Adjusts the file position pointer (SEEK_SET, SEEK_CUR, SEEK_END)
;             and synchronizes current cluster and sector offsets with 0-FAT
;             read optimization for in-cluster jumps.
; Input:      A = Seek Mode (SEEK_SET, SEEK_CUR, SEEK_END)
;             seek_offset_lo/hi = 16-bit offset delta
;             seek_target_lo/hi = Current file position pointer
;             active_bytes      = File size (16-bit)
;             active_clus_lo/hi = File start cluster anchor
;             curr_clus_lo/hi   = Current active cluster
; Output:     Carry Clear = Success (seek_target, curr_clus, & offsets updated)
;             Carry Set   = Error (A = ERR_NOT_MOUNTED, ERR_INV_OPERATION,
;                           or FAT read error)
; Modifies:   A, X, Y, seek_target_lo/hi, size+0/1, temp,
;             cluster_lo/hi, curr_clus_lo/hi
;===========================================================================

fs_seek:
  tax
  lda fs_flags
  and #FS_MOUNT
  bne :+
      lda #ERR_NOT_MOUNTED
      sec
      rts
      :    
  txa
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
  lda seek_target_lo
  clc
  adc seek_offset_lo
  tay
  lda seek_target_hi
  adc seek_offset_hi
  tax
  jmp @seek_offset
  
 @seek_end_handler:
  lda seek_target_hi
  cmp active_bytes+1
  bne @reset_ptr
  lda seek_target_lo
  cmp active_bytes+0
  bne @reset_ptr
  clc    ;seek_target is same as eof
  rts
 @reset_ptr:
  ldy active_bytes+0
  ldx active_bytes+1
  jmp @seek_offset
 
 @seek_set_handler:
  ldy seek_offset_lo
  ldx seek_offset_hi
  jmp @seek_offset
  
  
 @seek_offset:
  lda seek_target_hi
  sta size+1
  lda seek_target_lo
  sta size+0
  
  sty seek_target_lo
  stx seek_target_hi
  
  jsr size_to_cluster
  sta temp
  
  lda seek_target_lo
  sta size+0
  lda seek_target_hi
  sta size+1
  
  jsr size_to_cluster
  cmp temp
  bcc @start_from_orgin
  beq @get_offset
@start_from_curr:
  lda curr_clus_lo
  sta cluster_lo
  lda curr_clus_hi
  sta cluster_hi
  
  lda clus_count
  sec
  sbc temp
  tax
  jmp @loop
  
@start_from_orgin: 
  lda active_clus_lo
  sta cluster_lo
  lda active_clus_hi
  sta cluster_hi  
 
  ldx clus_count
  dex
  beq @done
  @loop:
    jsr get_next_cluster
    bcc :+
        rts
        :
    dex
    bne @loop
    
 @done:    
  lda cluster_lo
  sta curr_clus_lo
  lda cluster_hi
  sta curr_clus_hi
 @get_offset: 
  jsr calc_append_offsets   ;get curr_sector,file_offset_hi/lo
  rts


   
;===========================================================================
; Function:   fs_mkdir
; Layer:      High-Level API (system call)
; Input:      path_lo/hi -> null-terminated ASCII path string
; Output:     CLC (Success) or SEC + Error Code in A (Fail)
;===========================================================================

fs_mkdir:
   lda fs_flags
   and #FS_MOUNT
   bne :+
       lda #ERR_NOT_MOUNTED
       sec
       rts
       :    
       
   jsr resolve_path
   bcc @file_already_exist       ;If file already exist,then exit
   
   cmp #ERR_INV_PATH 
   beq :+           ;If file does not exist then continue,otherwise rts
       rts
       :
       
   lda cluster_lo
   sta dir_clus_lo
   lda cluster_hi
   sta dir_clus_hi
           
   jsr create_folder
   bcc :+
       rts
       :
   
  @done:
   clc
   rts
   
  @file_already_exist:
   sec
   lda #ERR_FILE_EXIST
   rts
   


;===========================================================================
; Function:   fs_create
; Layer:      High-Level API (system call)
; Purpose:    Allocates an empty 32-byte file record with 0 size & cluster.
; Input:      Path String Pointer -> path_lo, path_hi
; Output:     Carry Clear = Success (A = $00)
;             Carry Set   = Error (A = ERR_FILE_EXIST, ERR_INV_PATH, or SD Err)
; Modifies:   A, X, Y, dir_clus_lo/hi, target_name
;===========================================================================
   
 fs_create:
   lda fs_flags
   and #FS_MOUNT
   bne :+
       lda #ERR_NOT_MOUNTED
       sec
       rts
       :    
       
   jsr resolve_path
   bcc @file_already_exist       ;If file already exist,then exit
   
   cmp #ERR_INV_PATH 
   beq :+           ;If file does not exist then continue,otherwise rts
       rts
       :
   
   lda cluster_lo
   sta dir_clus_lo
   lda cluster_hi
   sta dir_clus_hi
           
   lda #0
   sta size+0
   sta size+1
   sta start_clus_lo
   sta start_clus_hi
   
   lda #$20    ;fetch file attribute 
   sta attribute_byte
   
   jsr create_directory_entry
   bcc :+
       rts
       :
  @done:
   clc
   rts
   
  @file_already_exist:
   sec
   lda #ERR_FILE_EXIST
   rts

;===========================================================================
; Function:   fs_remove
; Layer:      High-Level API (system call)
; Input:      target path -> path_lo/hi 
; Output:     Success(CLC) / Fail(SEC) flag -> Accumulator (A)
;===========================================================================

fs_remove:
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
   
   ; 1. Invalidate the directory entry FIRST (Data safety)
   jsr delete_dir_entry
   bcc  :+
          rts
         :

   ; 2. Then free the cluster chain in the FAT
   lda item_cluster_lo
   ora item_cluster_hi
   beq @skip_fat_free      ; If cluster == 0, skip freeing chain
   
   lda item_cluster_lo
   sta start_clus_lo
   lda item_cluster_hi
   sta start_clus_hi
   
   jsr free_cluster_chain
   bcc  :+
          rts
         :
  
@skip_fat_free: 
   lda #0
   clc
   rts

;===========================================================================
; Function:   fs_open
; Layer:      High-Level API (system call)
; Purpose:    Resolves file path, validates it is a file, and caches metadata.
; Input:      Path String Pointer -> path_lo, path_hi
; Output:     Carry Clear = Success (A = $00)
;               -> Populates item_cluster_lo/hi, size+0..3, 
;                  entry_lba+0..3, entry_ptr_lo/hi
;             Carry Set   = Error (A = ERR_INV_PATH, ERR_IS_A_DIRECTORY, etc.)
; Modifies:   A, X, Y, item_attr, active_clus_lo/hi, size+0..3
;===========================================================================
      
 fs_open:
   sta TEMP_FLAG ;preserve A or mode flag
   
   sec        ;incase any error,rts with sec
   lda fs_flags
   and #FS_MOUNT
   bne :+
        lda #ERR_NOT_MOUNTED
        rts
        :
        
   lda fs_flags
   and #FS_DIRTY
   beq :+
        lda #ERR_IS_OPEN
        rts
        :
   
   lda TEMP_FLAG
   and #O_RDWR
   beq @invalid   ;Either of read/write has to be set
   
   lda TEMP_FLAG
   and #O_TRUNC|O_APPEND
   beq :+
       lda TEMP_FLAG
       and #O_WRONLY   ;since RDWR is both O_WRONLY AND O_RDONLY flag set,comparing O_WRONLY is enough
       beq @invalid
       :
   
   jsr resolve_path
   bcc :+
       rts
       :
       
   beq @file_found  ;Return 0 with CLC if found otherwise $FF with CLC
  @file_not_found:
   lda TEMP_FLAG
   and #O_CREAT
   bne :+
       lda #ERR_FILE_NOT_EXIST
       sec
       rts
       :
   jsr create_directory_entry
   bcc :+
       rts
       : 
 @file_found:      
   lda cluster_lo
   sta active_clus_lo
   lda cluster_hi
   sta active_clus_hi
   
   lda TEMP_FLAG
   and #O_RDWR|O_APPEND
   sta open_mode
 
   lda item_attr
   cmp #$10         ;If it is directory?
   beq @is_dir
   
   lda fs_flags
   and #FS_IS_DIR ^ $FF 
   ora #FS_OPEN
   sta fs_flags 
   
   lda TEMP_FLAG
   and #O_APPEND
   beq @check_for_trunc
     
 @handle_append:      
   lda active_bytes+0
   sta seek_offset_lo
   lda active_bytes+1
   sta seek_offset_hi
   jsr fs_seek
   bcc :+
       rts
       :
 @check_for_trunc:
   lda TEMP_FLAG
   and #O_TRUNC
   beq @done
 @handle_trunc:
   lda #0
   sta size+0
   sta size+1
   jsr fs_trunc
   bcc :+
       rts
       :
 @done:
   clc
   rts
   
 @invalid:
   lda #ERR_INV_OPERATION
   sec
   rts  
   
 @is_dir:
   lda fs_flags
   ora #FS_IS_DIR | FS_OPEN
   sta fs_flags 
   
   lda #0
   sta dir_index
   
   clc
   rts   
   
;===========================================================================
; Function:   fs_close
; Layer:      High-Level API (system call)
; Purpose:    Commits final file size and head cluster back to directory entry.
; Input:      Directory Entry LBA -> entry_lba+0..3
;             Entry Buffer Offset -> entry_ptr_lo, entry_ptr_hi
;             File Head Cluster   -> active_clus_lo, active_clus_hi
;             32-bit File Size    -> size+0, size+1, size+2, size+3
; Output:     Carry Clear = Success (A = $00)
;             Carry Set   = Error (A = SD Hardware Error Code)
; Modifies:   A, X, Y, arg_0..3, buff_lo/hi
;===========================================================================  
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
   lda active_clus_lo
   sta (entry_ptr_lo),y
   iny
   lda active_clus_hi
   sta (entry_ptr_lo),y  
  
   ldy #28
   lda active_bytes+0
   sta (entry_ptr_lo),y
   iny
   lda active_bytes+1
   sta (entry_ptr_lo),y
   iny    
   lda #0
   sta (entry_ptr_lo),y  
   iny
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
   
;===========================================================================
; Function:   fs_read
; Layer:      High-Level System Call (fs_api.s)
; Purpose:    Bulk streams exact file byte count directly into RAM buffer.
; Inputs:     active_clus_lo/hi = File start cluster (from directory entry)
;             size+0, size+1     = 16-bit byte count to read
;             buff_lo, buff_hi   = Target RAM buffer address
; Outputs:    Carry Clear = Read successful
;             Carry Set   = Error (A = Error code or SD failure)
; Modifies:   A, X, Y, cluster_lo/hi, sector_remain, temp_lo/hi, seek_target_lo/hi
;===========================================================================
 fs_read:
     sec            ;incase any error,exit with sec
     lda fs_flags
     and #FS_MOUNT
     bne :+
        lda #ERR_NOT_MOUNTED
        rts
        :    
        
     lda fs_flags
     and #FS_IS_DIR
     beq :+
        lda #ERR_INV_OPERATION
        rts
        :
     lda open_mode
     and #O_RD
     beq :+
        lda #ERR_ACCESS_DENIED
        rts
        :
        
     lda user_ptr_lo
     sta temp_lo
     lda user_ptr_hi
     sta temp_hi
     
     lda active_bytes+0
     sec
     sbc seek_target_lo
     sta remaining_bytes+0
     lda active_bytes+1
     sbc seek_target_hi
     sta remaining_bytes+1
     
     lda bytes_to_read+0
     cmp remaining_bytes+0
     lda bytes_to_read+1
     sbc remaining_bytes+1       ; Carry set if bytes_to_read >= active_bytes
     
     bcs @read_until_eof
     
   @read_requested:
     ldx bytes_to_read+0
     ldy bytes_to_read+1
     jmp @save_size
     
   @read_until_eof:
     ldx remaining_bytes+0
     ldy remaining_bytes+1     
     
   @save_size:
     stx size+0
     stx actual_bytes_read+0
     sty size+1
     sty actual_bytes_read+1

   @check_ofs:
     lda seek_target_hi
     ora seek_target_lo
     bne @read_at_ofset
  @read_at_start:
     lda active_cluster_lo
     sta cluster_lo
     lda active_cluster_hi
     sta cluster_hi
     
     jsr ClusterToLBA
     lda sec_per_clus
     sta sector_remain

     lda temp_lo
     sta buff_lo
     lda temp_hi
     sta buff_hi
     
     jmp @sector_loop
     
  @read_at_ofset:
     lda curr_clus_lo
     sta cluster_lo
     lda curr_clus_hi
     sta cluster_hi
     
     jsr ClusterToLBA
     lda arg_3
     clc
     adc curr_sector
     sta arg_3
     bcc :+
         inc arg_2
     bne :+
         inc arg_1
     bne :+
         inc arg_0
         :

     lda #<sd_buff
     sta buff_lo
     lda #>sd_buff
     sta buff_hi
     
     jsr sd_read_block
     bcs @sd_failed

     lda file_offset_lo
     sta buff_lo
     
     lda file_offset_hi
     beq @copy_256_bytes
     inc buff_hi
     jmp @copy_x_bytes
      
  @copy_256_bytes: 
    lda size+1
    bne @first_loop
    ldx size+0
    sec
    jmp @second_loop
  @first_loop:
    ldy #0
   : 
    lda (buff_lo),y
    sta (temp_lo),y
    iny
    bne :-
    
    inc buff_hi
    inc temp_hi
    dec size+1

  @copy_x_bytes:
    lda #$00   ;get remaining byte to read inorder to end this sector
    sec
    sbc file_offset_lo   ;255-file_offset_lo=remaining bytes
    tax 
   
    clc          ;act as flag to represent bytes are left so dont rts now
    lda size+1
    bne @second_loop   ;check >256

    lda size+0         ; Check if remaining requested count is 0
    beq @load_done  
    
    lda file_offset_lo
    beq @cap_size        ; If offset_lo == 0, page has 256 bytes (always > size+0)
      
    cpx size+0     ;If left byte in sector >= required bytes,then set flag to represent end operation mode
    bcc @second_loop
    
 @cap_size:   
    ldx size+0
    sec          ;Set flag to represent end operation mode
  @second_loop:  
    ldy #0
    :  
    lda (buff_lo),y
    sta (temp_lo),y
    iny
    dex
    bne :-
    bcc @done_tail
    jmp @load_done
        
 @done_tail:
    tya
    bne :+
        dec size+1
        inc temp_hi
        jmp @set_ptr
        :
        
    sty temp     ;Y contain exact no.of bytes copied
    lda size+0    ;size=size-bytes copied 
    sec
    sbc temp
    sta size+0
    bcs :+
        dec size+1
        :
    tya
    clc
    adc temp_lo
    sta temp_lo
    bcc :+
        inc temp_hi
    :
  @set_ptr:
    lda temp_lo
    sta buff_lo
    lda temp_hi
    sta buff_hi
    
    jmp @next_sector
    
   @sector_loop:  
     lda size+1 ;if <= 512b
     cmp #2
     bcs @full_sector
     
   @partial_sector:
     lda size+1
     ora size+0
     beq @load_done

     lda buff_lo
     sta temp_lo
     lda buff_hi
     sta temp_hi
     
     lda #<sd_buff
     sta buff_lo
     lda #>sd_buff
     sta buff_hi
     
     jsr sd_read_block
     bcs @sd_failed
     
     ldy #0
     lda size+1
     beq @tail_page

     
   @full_page:
     lda (buff_lo),y
     sta (temp_lo),y
     iny
     bne @full_page
     
     inc temp_hi
     inc buff_hi
     
  @tail_page:
     lda size+0
     beq @load_done
     
     ldx size+0
   @read_x:
     lda (buff_lo),y
     sta (temp_lo),y
     iny
     dex
     bne @read_x
     
  @load_done:
     tya
     clc
     adc buff_lo
     sta file_offset_lo
     
     lda buff_hi
     sec
     sbc #>sd_buff
     sta file_offset_hi
   @read_done_finish:
     clc
     lda seek_target_lo
     adc actual_bytes_read+0
     sta seek_target_lo
     lda seek_target_hi
     adc actual_bytes_read+1
     sta seek_target_hi
   
     lda cluster_lo
     sta curr_clus_lo
     lda cluster_hi
     sta curr_clus_hi
    
     lda sec_per_clus
     sec
     sbc sector_remain
     sta curr_sector 
     
     clc
     rts   
     
   @full_sector:
     jsr sd_read_block
     bcs @sd_failed
     
     inc buff_hi
     inc buff_hi
     
     lda size+1  ;sub 512 from size
     sec
     sbc #2
     sta size+1
     
     ora size+0
     bne @next_sector
     
     sta file_offset_lo  ; A = 0
     sta file_offset_hi  ; A = 0
     jmp @read_done_finish
   
   @next_sector:   
     jsr advance_sector
     bcs @sd_failed
     beq @sector_loop
     
     ; If not beq,then file is correpted
     lda #ERR_PREMATURE_EOF
  @sd_failed: 
     sec
     rts  
          
      

;===========================================================================
; Function:   fs_write
; Layer:      High-Level System Call (fs_api.s)
; Purpose:    Writes or appends data payload to a FAT16 file on disk.
; Inputs:     A                  = Mode (MODE_APPEND or MODE_WRITE)
;             active_clus_lo/hi   = File start cluster (from directory entry)
;             size+0, size+1     = Current file size in bytes
;             payload_size+0..1  = 16-bit byte count to write
;             src_lo, src_hi     = Source RAM buffer address
; Outputs:    Carry Clear = Write successful (size & start_clus updated)
;             Carry Set   = Error (A = Error code or SD failure)
; Modifies:   A, X, Y, cluster_lo/hi, sector_remain, temp_lo/hi, arg_0..3
;===========================================================================

 
  fs_write:
    sec            ;incase any error,exit with sec
    lda fs_flags
    and #FS_MOUNT
    bne :+
        lda #ERR_NOT_MOUNTED
        rts
        :    
        
    lda fs_flags
    and #FS_IS_DIR
    beq :+
        lda #ERR_INV_OPERATION
        rts
        :
    lda open_mode
    and #O_WR
    beq :+
        lda #ERR_ACCESS_DENIED
        rts
        :
    lda open_mode
    and #O_APPEND
    beq @init_write
 
  @append_handler:
    lda #SEEK_END
    jsr fs_seek
    bcc :+
        rts
        :
        
  @init_write:    
    lda user_ptr_lo
    sta temp_lo
    lda user_ptr_hi
    sta temp_hi
     
    lda bytes_to_write+0
    sta size+0
    lda bytes_to_write+1
    sta size+1
    
    lda curr_clus_lo
    sta cluster_lo
    lda curr_clus_hi
    sta cluster_hi

    jsr ClusterToLBA
    lda arg_3
    clc
    adc curr_sector
    sta arg_3
    bcc :+
         inc arg_2
    bne :+
         inc arg_1
    bne :+
         inc arg_0
         :

    lda #<sd_buff
    sta buff_lo
    lda #>sd_buff
    sta buff_hi
     
    jsr sd_read_block
    bcs @sd_failed
   
    lda file_offset_lo
    sta buff_lo
     
    lda file_offset_hi
    beq @write_256_bytes
    inc buff_hi
    jmp @write_x_bytes      

  @write_256_bytes:
    lda size+1
    bne @first_loop  ;If size_need_to_write> 256
    ldx size+0
    sec
    jmp @second_loop
  @first_loop:
    ldy #0
   : 
    lda (temp_lo),y
    sta (buff_lo),y
    iny
    bne :-
    
    inc buff_hi
    inc temp_hi
    dec size+1

  @write_x_bytes:
    lda #$00   ;get remaining byte to write inorder to end this sector
    sec
    sbc file_offset_lo   ;255-file_offset_lo=remaining bytes
    tax 
   
    clc          ;act as flag to represent bytes are left so dont rts now
    lda size+1
    bne @second_loop   ;check >256

    lda size+0         ; Check if remaining requested count is 0
    beq @write_done  
    
    lda file_offset_lo
    beq @cap_size        ; If offset_lo == 0, page has 256 bytes (always > size+0)
      
    cpx size+0     ;If left byte in sector >= required bytes,then set flag to represent end operation mode
    bcc @second_loop
    
 @cap_size:   
    ldx size+0
    sec          ;Set flag to represent end operation mode
  @second_loop:  
    ldy #0
    :  
    lda (temp_lo),y
    sta (buff_lo),y
    iny
    dex
    bne :-
    bcc @done_tail
    lda #0
    sta size+0
    jmp @write_block
        
 @done_tail:
    tya
    bne :+          ;if y=0 then 255 bytes writed
        dec size+1
        inc temp_hi
        jmp @write_block
        :
        
    sty temp     ;Y contain exact no.of bytes copied
    lda size+0    ;size=size-bytes copied 
    sec
    sbc temp
    sta size+0
    bcs :+
        dec size+1
        :

    tya
    clc
    adc temp_lo
    sta temp_lo
    bcc :+
        inc temp_hi
        :
  @write_block:    
    lda #<sd_buff
    sta buff_lo
    lda #>sd_buff
    sta buff_hi
     
    jsr sd_write_block
    bcs @sd_failed
    
    lda temp_lo
    sta buff_lo
    lda temp_hi
    sta buff_hi
     
    jmp @next_sector
    
    
  @sector_loop:
     lda size+1 ;if <= 512b
     cmp #2
     bcs @full_sector
     
   @partial_sector:
     lda size+1
     ora size+0
     beq @write_done

     lda buff_lo
     sta temp_lo
     lda buff_hi
     sta temp_hi
     
     lda #<sd_buff
     sta buff_lo
     lda #>sd_buff
     sta buff_hi
     
     ldy #0
     lda size+1
     beq @tail_page

 @write_full_page:
     lda (temp_lo),y
     sta (buff_lo),y
     iny
     bne @write_full_page
     
     inc temp_hi
     inc buff_hi
     
  @tail_page:
     ldx size+0
     beq @write_done
  @partial_page:
     lda (temp_lo),y
     sta (buff_lo),y
     iny
     dex
     bne @partial_page  
     
     lda #>sd_buff
     sta buff_hi
     
     jsr sd_write_block
     bcs @sd_failed
     
  @write_done:
     lda buff_lo
     sta file_offset_lo
     lda buff_hi
     sec
     sbc #>sd_buff
     sta file_offset_hi  ;either 0 or 1,1 if 1st page crossed
  @write_done_finish:
     lda cluster_lo
     sta curr_clus_lo
     lda cluster_hi
     sta curr_clus_hi
    
     lda sec_per_clus
     sec
     sbc sector_remain
     sta curr_sector 
     
     lda seek_target_lo     ;update seek_target
     clc
     adc bytes_to_write+0
     sta seek_target_lo
     lda seek_target_hi
     adc bytes_to_write+1
     sta seek_target_hi
     
     lda seek_target_lo
     cmp active_bytes+1
     bne @done
     
     lda seek_target_hi
     cmp active_bytes+0
     
  @done:
     bcc @no_change
     beq @no_change
     
     lda seek_target_hi      ;If new size > orginal size,then update
     sta active_bytes+1
     lda seek_target_lo
     sta active_bytes+0
     
     lda #FS_DIRTY   
     sta fs_flags
   @no_change:  
     clc
     rts   
     
   @full_sector:
     jsr sd_write_block
     bcs @sd_failed
     
     inc buff_hi
     inc buff_hi
     
     lda size+1  ;sub 512 from size
     sec
     sbc #2
     sta size+1
     
     ora size+0
     bne @next_sector
     
     sta file_offset_lo  ; A = 0
     sta file_offset_hi  ; A = 0
     jmp @write_done_finish 
   
   @next_sector:   
     jsr advance_sector
     bcs @sd_failed
     beq @sector_loop
     
     jsr size_to_cluster
     jsr allocate_cluster_chain
     bcs @sd_failed
     jsr link_two_chain
     bcs @sd_failed
     jmp @sector_loop      
   
   @sd_failed:
     sec
     rts          
     
     
    
;===========================================================================
; Function:   fs_readdir
; Layer:      High-Level System Call (fs_api.s)
; Purpose:    Streams the next 512-byte directory sector, extracts up to 16
;             valid entries (288 bytes max) into RAM, and steps cluster chains.
; Inputs:     list_lo, list_hi   = Pointer to application's 288-byte RAM buffer
;             active_clus_lo/hi = Active directory cluster pointer
;             dir_index          = Current sector offset ($00..$7F, $FF = EOF)
;             fs_flags           = Active handle bitmask (DIR_OPEN, DIR_ROOT)
;             sec_per_clus       = FAT sectors-per-cluster count
; Outputs:    Carry Clear = Read successful (A = Valid entry count, 0-16)
;             Carry Set   = Error (A = ERR_INV_OPERATION, ERR_DIR_END, SD failure)
; Modifies:   A, X, Y, dir_index, item_cluster_lo/hi, cluster_lo/hi, arg_0..3
;===========================================================================    
 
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
   
   lda active_clus_lo
   sta cluster_lo
   lda active_clus_hi
   sta cluster_hi
   
   jsr ClusterToLBA
   
   lda dir_index
   bpl :+
       lda #ERR_DIR_END
       sec
       rts
       :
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
   cmp #$FF
   beq @end_of_dir 
   
   lda fs_flags
   and #DIR_ROOT
   beq @not_root 
   
   ldx dir_index
   inx
   cpx #32
   bne @update_index
   
 @end_of_dir:    
   lda #$ff
   sta dir_index
   lda ENTRY_REC       
   clc
   rts
       
 @not_root:  
   ldx dir_index
   inx
   cpx sec_per_clus
   beq @next_cluster
 
 @update_index:
   lda ENTRY_REC       
   stx dir_index
   clc
   rts
       
 @next_cluster:
   jsr get_next_cluster
   bcc :+
       rts
       :
   bmi @end_of_dir
   
   lda cluster_lo
   sta item_cluster_lo 
   lda cluster_hi
   sta item_cluster_hi
   
   lda #0
   sta dir_index
   
   lda ENTRY_REC       
   clc
   rts
   
;===========================================================================
; Function:   fs_writedir
; Layer:      High-Level System Call (fs_api.s)
; Purpose:    Checks the currently open directory for duplicate names and
;             stamps a new 32-byte directory record into the first available
;             slot ($E5 or $00).
; Inputs:     active_clus_lo/hi = Active open directory cluster handle
;             filename_buff     = 11-byte formatted FAT name (8.3 space-padded)
; Outputs:    Carry Clear       = Entry written successfully
;             Carry Set         = Error (A = ERR_NAME_EXIST, SD failure)
; Modifies:   A, X, Y, cluster_lo/hi, buff_lo/hi
;===========================================================================
 fs_writedir:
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
       
   lda active_clus_lo
   sta cluster_lo
   lda active_clus_hi
   sta cluster_hi
   
   jsr search_directory 
   bcc :+
       rts
       :
   bpl @name_already_exist
   
   jmp create_directory_entry
   
 @name_already_exist:
   lda #ERR_NAME_EXIST
   sec
   rts

;===========================================================================
; Function:   fs_stat
; Layer:      High-Level API (system call)
; Purpose:    Queries existence and populates zero-page metadata for a
;             file or directory at a given path using resolve_path.
; Input:      path_lo/hi = Pointer to target path string
; Output:     Carry Clear = Success (Target exists, attributes/size/cluster loaded)
;             Carry Set   = Error (A = ERR_NOT_MOUNTED, ERR_FILE_NOT_FOUND,
;                           or path resolution/SD error)
; Modifies:   A, X, Y, target_name, item_attr, cluster_lo/hi,
;             active_bytes, buff_lo/hi
;===========================================================================
   

 fs_stat:
   lda fs_flags
   and #FS_MOUNT
   bne :+
       lda #ERR_NOT_MOUNTED
       rts
        :    
        
   jsr resolve_path
   bcc :+
       rts
       :
   bmi @file_not_found
   clc
   rts
  @file_not_found:
   sec
   lda #ERR_FILE_NOT_FOUND
   rts



;===========================================================================
; Function:   fs_trunc
; Layer:      High-Level API (system call)
; Purpose:    Truncates/shrinks an open file to a specified smaller byte
;             size, releasing remaining FAT clusters to free space.
; Input:      new_size_lo/hi = New target file size
;             active_bytes   = Current file size
;             active_clus_lo/hi = Start cluster anchor
;             open_mode      = File mode (requires write permission)
; Output:     Carry Clear = Success
;             Carry Set   = Error (A = ERR_NOT_MOUNTED, ERR_INV_OPERATION,
;                           ERR_ACCESS_DENIED, or SD/FAT error)
; Modifies:   A, X, Y, size+0/1, cluster_lo/hi, active_bytes, fs_flags,
;             buff_lo/hi, arg_2/3
;===========================================================================

   

 fs_trunc:
    sec            ;incase any error,exit with sec
    lda fs_flags
    and #FS_MOUNT
    bne :+
        lda #ERR_NOT_MOUNTED
        rts
        :    
        
    lda fs_flags
    and #FS_IS_DIR
    beq :+
        lda #ERR_INV_OPERATION
        rts
        :
    lda open_mode
    and #O_WR
    beq :+
        lda #ERR_ACCESS_DENIED
        rts
        :    
 
    lda new_size_lo
    ora new_size_hi
    beq @clear_file
   
    lda active_bytes+1   
    cmp new_size_hi      
    bcc @invalid         ;If shrinked size > orginal size 
    bne @shrink          ;If <
        
    lda active_bytes+0   ;if hi_bytes equals
    cmp new_size_lo
    bcc @invalid         ;If shrinked size  > orginal size
    bne :+               ;if shrinked size = orginal size,then rts
        clc
        rts
        :
        
  @shrink:
    lda new_size_lo
    sta size+0
    lda new_size_hi
    sta size+1
    
    lda active_clus_lo
    sta cluster_lo
    lda active_clus_hi
    sta cluster_hi
       
    jsr size_to_clusters
    tax
  @loop:
    jsr get_next_cluster
    bcc :+
        rts
        :
    dex
    bne @loop
    
    cmp #$ff
    beq @done    ;If this cluster is the end of chain
    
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
    
    jsr sd_write_block
    bcc :+
       rts
       :   
   
   jsr free_cluster_chain
   bcc :+
       rts
       :
 @done:   
   lda new_size_lo
   sta active_bytes+0
   lda new_size_hi
   sta active_bytes+1
   
   lda fs_flags
   ora #FS_DIRTY
   sta fs_flags
  
   clc
   rts      
     
  @invalid:
   lda #ERR_INV_OPERATION
   sec
   rts
 ;===========================================================================
; Function:   fs_rename
; Layer:      High-Level API (system call)
; Purpose:    Renames an existing file or directory, or moves it to a
;             new target directory path.
; Input:      path_lo/hi     = Pointer to source path string
;             new_name_lo/hi = Pointer to destination path/name string
; Output:     Carry Clear = Success
;             Carry Set   = Error (A = ERR_NOT_MOUNTED, ERR_ALREADY_EXIST,
;                           ERR_NOT_EXIST, or SD/path error)
; Modifies:   A, X, Y, path_lo/hi, cwd_cluster_lo/hi, temp_lo/hi,
;             old_name_lo/hi, temp_buff, buff_lo/hi
;===========================================================================
  
 fs_rename:
   lda fs_flags
   and #FS_MOUNT
   bne :+
       sec
       lda #ERR_NOT_MOUNTED
       rts
        :       
   
   ldy #0
  @loop:  
   lda (path_lo),y
   beq @end
   cmp #"/"
   bne :+
       sty temp
       :
   jmp @loop
 @end:
   ldy temp
   lda #0
   sta (path_lo),y
   
   lda path_lo
   sta temp_lo
   
   iny
   tya
   clc
   adc path_lo
   sta old_name_lo
   lda path_hi
   sta temp_hi
   adc #0
   sta old_name_hi
   
   lda cwd_cluster_lo
   pha
   lda cwd_cluster_hi
   pha
   
   lda cluster_lo
   sta cwd_cluster_lo
   lda cluster_hi
   sta cwd_cluster_hi
   
   lda new_name_lo
   sta path_lo
   lda new_name_hi
   sta path_hi
   
   jsr resolve_path
   bcs @done
   bmi :+
        sec
        lda #ERR_ALREADY_EXIST
        jmp @done
        :
   
   ldy #11
  @copy_loop:  
   lda target_name-1,y
   sta temp_buff-1,y
   dey
   bne @copy_loop
   
   lda old_name_hi
   sta path_hi
   lda old_name_lo
   sta path_lo
   
   jsr resolve_path
   bcs @done
   bpl :+
        sec
        lda #ERR_NOT_EXIST
        jmp @done
        :
   
   ldy #0
 @rename_loop:
   lda temp_buff,y
   sta (buff_lo),y
   iny
   cpy #11
   bne @rename_loop
   
   lda #>sd_buff
   sta buff_hi
   lda #<sd_buff
   sta buff_lo
   
   jsr sd_write_block
   bcs @done
   clc       
 @done:
   tax
   ldy temp
   lda #"/"
   sta (temp_lo),y
   
   pla 
   sta cwd_cluster_hi
   pla
   sta cwd_cluster_lo
   txa
   rts     
   
;===========================================================================
; Function:   fs_rmdir
; Layer:      High-Level API (system call)
; Purpose:    Removes a target directory if empty, deleting its 32-byte
;             entry and freeing its allocated cluster chain.
; Input:      path_lo/hi = Pointer to target directory path string
; Output:     Carry Clear = Success
;             Carry Set   = Error (A = ERR_NOT_MOUNTED, ERR_NOT_DIR,
;                           ERR_NOT_EMPTY, ERR_IS_ROOT, or SD error)
; Modifies:   A, X, Y, cluster_lo/hi, temp_lo/hi, sector_remain, buff_lo/hi
;===========================================================================
   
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
   
   lda cluster_lo
   ora cluster_hi
   beq @root_dir
   
   lda item_attr
   and #ATTR_DIRECTORY    ;If it is directory?
   beq @not_dir
  
   lda cluster_lo    ;Storing starting cluster id
   sta temp_lo    
   lda cluster_hi
   sta temp_hi
   
   jsr ClusterToLBA 
   
   jsr sd_read_block
   bcc :+
       rts
       :
  
   lda sec_per_clus
   sta sector_remain
   
   lda #64
   sta buff_lo  ;sd ram will always sit at $XX00,So direct load is enough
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
   
  @is_empty 
   lda temp_lo      ;Restore start cluster id
   sta cluster_lo
   lda temp_hi
   sta cluster_hi
   
   jsr delete_dir_entry
   bcc  :+
         rts
         :
         
   jmp free_cluster_chain
   
 @not_dir:
   lda #ERR_NOT_DIR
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
   
;===========================================================================
; Function:   fs_statvfs
; Layer:      High-Level API (system call)
; Purpose:    Scans the FAT table to calculate available volume free space,
;             storing total available size in free_bytes (32-bit).
; Input:      fat_start (32-bit LBA), sec_per_fat, sec_per_clus
; Output:     Carry Clear = Success (free_bytes+0..3 = total free bytes)
;             Carry Set   = Error (A = ERR_NOT_MOUNTED or SD read error)
; Modifies:   A, X, Y, arg_0..3, sector_remain, buff_lo/hi, temp,
;             free_bytes+0..3
;===========================================================================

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
   
   lda sec_per_fat+0  
   sta sector_remain
   
   lda #>sd_buff
   sta buff_hi
   lda #<sd_buff
   sta buff_lo
   
   ldx #0
   stx temp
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
   inc temp            ;increment free_cluster_hi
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
   stx free_bytes+0  ;store free cluster lo
   lda temp
   sta free_bytes+1
   lda #0
   sta free_bytes+2
   sta free_bytes+3
   
   ldx #8
   lda sec_per_clus
  @get_pos:
   inx
   lsr 
   bne @get_pos
 
  @shift_x_times:
   asl free_bytes+0
   rol free_bytes+1
   rol free_bytes+2
   rol free_bytes+3
   dex
   bne @shift_x_times
   
   clc
   rts
         