with Interfaces;

--  @summary
--  Native Ada JPEG, JPEG 2000 and JBIG2 codecs: the types shared by all packages.
--  @description
--  The root package declares the bounded integer and enumeration types the
--  public packages use for sizes, offsets, indexes and JPEG (ITU-T T.81)
--  coding parameters.
package Jpeglib is
   pragma Pure;

   --  One octet of encoded or pixel data.
   type Byte is new Interfaces.Unsigned_8;
   --  A byte offset in the input, counted from the start of the source.
   type Source_Offset is range 0 .. 2 ** 63 - 1;
   --  A byte offset in the output, counted from the start of the destination.
   type Destination_Offset is range 0 .. 2 ** 63 - 1;
   --  A number of bytes.
   type Byte_Count is range 0 .. 2 ** 63 - 1;

   --  An image width in pixels.
   type Image_Width is range 1 .. 2 ** 31 - 1;
   --  An image height in pixels (lines).
   type Image_Height is range 1 .. 2 ** 31 - 1;
   --  A number of pixels or samples.
   type Pixel_Count is range 0 .. 2 ** 63 - 1;
   --  Bytes from the start of one row to the start of the next.
   type Row_Stride is range 0 .. 2 ** 63 - 1;

   --  The number of components in a frame (Nf).
   type Component_Count is range 1 .. 255;
   --  The position of a component in its frame, 1 first.
   type Component_Index is range 1 .. 255;
   --  A component identifier (Ci) as the frame header gives it.
   type Component_Identifier is new Byte;
   --  A table destination identifier (Tq, Th, Td, Ta).
   type Table_Index is range 0 .. 3;
   --  A quantisation table destination (Tq).
   subtype Quantization_Table_Index is Table_Index;
   --  A Huffman (or arithmetic conditioning) table destination (Th, Td, Ta).
   subtype Huffman_Table_Index is Table_Index;

   --  A scan number or count of scans.
   type Scan_Number is range 0 .. 4096;
   --  A number of MCUs.
   type MCU_Count is range 0 .. 2 ** 63 - 1;
   --  An MCU row index, 0 first, or a count of MCU rows.
   type MCU_Row is range 0 .. 2 ** 31 - 1;
   --  An MCU column index, 0 first, or a count of MCU columns.
   type MCU_Column is range 0 .. 2 ** 31 - 1;
   --  A number of 8x8 blocks.
   type Block_Count is range 0 .. 2 ** 63 - 1;
   --  A block row index, 0 first, or a count of block rows.
   type Block_Row is range 0 .. 2 ** 31 - 1;
   --  A block column index, 0 first, or a count of block columns.
   type Block_Column is range 0 .. 2 ** 31 - 1;
   --  A block's position in a sequence of blocks, 0 first.
   type Block_Index is range 0 .. 2 ** 63 - 1;
   --  The position of a coefficient within an 8x8 block.
   type Coefficient_Index is range 0 .. 63;
   --  A spectral selection bound (Ss, Se) in zig-zag order.
   type Spectral_Selection_Index is range 0 .. 63;
   --  A lossless predictor selection (Ss of a lossless scan).
   subtype Lossless_Predictor_Selection is Spectral_Selection_Index range 1 .. 7;
   --  A successive approximation bit position (Ah, Al).
   type Successive_Approximation_Value is range 0 .. 13;
   --  A lossless point transform (Al of a lossless scan).
   subtype Lossless_Point_Transform_Value is Successive_Approximation_Value range 0 .. 7;
   --  A restart interval in MCUs (DRI); 0 for none.
   type Restart_Interval is range 0 .. 65535;
   --  The byte that follows 16#FF# in a marker.
   type Marker_Code is new Interfaces.Unsigned_8;
   --  A JPEG sample precision in bits.
   type Sample_Precision is range 8 .. 12;

   --  How strictly a decoder treats deviations from T.81 (Decoding.Options.Strictness); the decoder
   --  currently applies the same rules in every mode.
   --  @enum Strict Refuse deviations.
   --  @enum Compatible Accept deviations common in real files.
   --  @enum Recover_When_Safe Recover from damage where that is safe.
   type Strictness_Mode is (Strict, Compatible, Recover_When_Safe);
   --  The entropy coding of a frame.
   --  @enum Huffman Huffman coding.
   --  @enum Arithmetic Arithmetic (QM) coding.
   type Entropy_Mode is (Huffman, Arithmetic);
   --  The coding process of a frame, from its SOFn marker.
   --  @enum Baseline_DCT Baseline sequential DCT (SOF0).
   --  @enum Extended_Sequential_DCT Extended sequential DCT (SOF1, SOF9).
   --  @enum Progressive_DCT Progressive DCT (SOF2, SOF10).
   --  @enum Lossless Lossless (SOF3, SOF11).
   --  @enum Differential_Sequential_DCT Differential sequential DCT in a hierarchical stream (SOF5, SOF13).
   --  @enum Differential_Progressive_DCT Differential progressive DCT in a hierarchical stream (SOF6, SOF14).
   --  @enum Differential_Lossless Differential lossless in a hierarchical stream (SOF7, SOF15).
   --  @enum Unsupported_Frame No frame read yet, or a frame type that is not decoded.
   type Frame_Mode is
     (Baseline_DCT,
      Extended_Sequential_DCT,
      Progressive_DCT,
      Lossless,
      Differential_Sequential_DCT,
      Differential_Progressive_DCT,
      Differential_Lossless,
      Unsupported_Frame);
   --  The colour model of the encoded components.
   --  @enum Unknown Not known or not inferred.
   --  @enum Grayscale One luminance component.
   --  @enum YCbCr Luminance and two colour-difference components.
   --  @enum RGB Red, green and blue components.
   --  @enum CMYK Cyan, magenta, yellow and black components.
   --  @enum YCCK YCbCr-coded cyan, magenta and yellow plus black.
   type Encoded_Color_Model is (Unknown, Grayscale, YCbCr, RGB, CMYK, YCCK);
   --  How much of an image a decode produced; no operation reports it yet.
   --  @enum Complete_Image The whole image.
   --  @enum Complete_Row_Prefix The rows up to some row, complete.
   --  @enum Progressive_Preview A progressive image before its last scan.
   --  @enum No_Usable_Output Nothing usable.
   type Image_Completeness is (Complete_Image, Complete_Row_Prefix, Progressive_Preview, No_Usable_Output);
end Jpeglib;
