.segment "CODE"



                                                         lcl_path_ofset = lcl+0
   
resolve_path:
     lda #$10                 ; "/" or "" resolves to a directory
     sta attribute_byte
     
     ldy #0   
     lda (path_lo),y
     cmp #'/'
     bne @use_cwd

   @use_root:
     sty cluster_hi
     sty cluster_lo  ;filling with 0
     jmp @start_segment
   @use_cwd:
     lda cwd_cluster_lo
     sta cluster_lo
     lda cwd_cluster_hi
     sta cluster_hi 
  @start_segment:
   @skip_slashes:
     lda (path_lo),y
     bne :+
         jmp @file_found
         :
     iny
     cmp #'/'
     beq @skip_slashes 
     dey
  @pre_padding:
     lda #' '
     ldx #10
   @pad_loop:
     sta target_name,x  
     dex
     bpl @pad_loop
     inx
   @parse_name:  ;x already at 0
     lda (path_lo),y
     beq @path_ended
     iny
     cmp #'.'
     beq @check_dot
     cmp #'/'
     beq @segment_ended
 
     cmp #'a'
     bcc :+
     cmp #'z'+1     ; Convert 'a'-'z' to 'A'-'Z'
     bcs :+
     and #$DF   
     :         
   
     sta target_name,x
     inx
     cpx #8
     bne @parse_name

     lda (path_lo),y
     beq @path_ended
     iny
     cmp #'.'
     beq @parse_extension
     cmp #'/'
     beq @segment_ended
     
     jmp @too_long   ;file name too long

   @check_dot:
     cpx #1
     bcc @store_dot
     bne @parse_extension

     lda target_name-1,x
     cmp #'.'
     bne @parse_extension
    @store_dot: 
     sta target_name,x
     inx
     jmp @parse_name
     
   @parse_extension:
     ldx #8     
   @ext_loop:
     lda (path_lo),y
     
     beq @path_ended
     iny
     cmp #'/'
     beq @segment_ended

     cpx #11
     beq @too_long
     
     cmp #'a'
     bcc :+
     cmp #'z'+1
     bcs :+
     and #$DF
     :
     sta target_name,x
     inx
     jmp @ext_loop
    
   @path_ended:
     ldy #0
   @segment_ended:
     sty lcl_path_ofset
   @search_entry:
     jsr search_directory
     bcc :+
         rts
         :
     bmi @invalid_path ;Not found
     
     ldy lcl_path_ofset
     beq @file_found

     lda attribute_byte
     and #$10
     beq @invalid_path
     jmp @start_segment       ; Y still = path_ofset


  @file_found:
     clc
     lda #0 ;success flag
     rts

  @invalid_path:
     lda lcl_path_ofset
     beq :+
         sec
         lda #ERR_PATH_NOT_FOUND
         rts
         :
     clc     
     lda #$FF   
     rts
 @too_long:
     lda #ERR_NAME_TOO_LONG
     sec
     rts




     