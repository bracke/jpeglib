with Jpeglib.Internal.Heap_Values;
with Jpeglib.Internal.Segments;
with Jpeglib.Results;

package Jpeglib.Internal.Frames is
   --  Parsing of the JPEG frame header (SOF, ITU-T T.81 B.2.2) and the frame and
   --  component geometry derived from it.

   pragma Preelaborate;

   --  A component sampling factor (Hi or Vi of the frame header).
   type Sampling_Factor is range 1 .. 4;

   --  One component of the frame header and the geometry derived from it.
   --  @field Identifier The component identifier (Ci).
   --  @field Horizontal_Sampling The horizontal sampling factor (Hi).
   --  @field Vertical_Sampling The vertical sampling factor (Vi).
   --  @field Quantization_Table The quantization table selector (Tqi).
   --  @field Component_Width Columns of the component's samples, ceil (X * Hi / Hmax);
   --  derived once the frame's height is defined.
   --  @field Component_Height Rows of the component's samples, ceil (Y * Vi / Vmax);
   --  derived once the frame's height is defined.
   --  @field Block_Columns Columns of 8 x 8 blocks covering the component, ceil
   --  (Component_Width / 8), without MCU padding.
   --  @field Block_Rows Rows of 8 x 8 blocks covering the component, ceil
   --  (Component_Height / 8), without MCU padding.
   type Frame_Component is record
      Identifier : Component_Identifier := 0;
      Horizontal_Sampling : Sampling_Factor := 1;
      Vertical_Sampling : Sampling_Factor := 1;
      Quantization_Table : Quantization_Table_Index := 0;
      Component_Width : Image_Width := Image_Width'First;
      Component_Height : Image_Height := Image_Height'First;
      Block_Columns : Block_Column := 0;
      Block_Rows : Block_Row := 0;
   end record;

   --  The frame's components, 1 .. Components in use.
   type Component_Array is array (Component_Index) of Frame_Component;

   --  A parsed frame header (SOF) with its limits; see Status for whether it is valid.
   type Frame is private;

   --  Parses a frame header segment (SOF payload) and derives the frame's MCU
   --  and component geometry (the rows only once the height is defined).
   --  @param Segment The open SOF segment; its payload is read to the end.
   --  @param Mode The coding process the SOF marker names.
   --  @return The frame; Status fails with Frame_Invalid_Definition for an invalid
   --  precision, zero width or component count, a repeated component identifier,
   --  a bad sampling factor or table selector or excess payload, or with the
   --  segment's read failure.
   function Parse_SOF
     (Segment : in out Segments.Segment_Reader;
      Mode : Frame_Mode) return Frame;

   --  The frame's validity.
   --  @param Item The frame.
   --  @return Success, or the failure that made the frame invalid.
   function Status (Item : Frame) return Results.Result;
   --  The number of samples per line (X).
   --  @param Item The frame.
   --  @return The image width.
   function Width (Item : Frame) return Image_Width;
   --  The number of lines (Y).
   --  @param Item The frame.
   --  @return The image height; meaningful only when Height_Defined.
   function Height (Item : Frame) return Image_Height;
   --  Whether the frame's height is known.
   --  @param Item The frame.
   --  @return False while a SOF height of 0 awaits a DNL marker or the caller.
   function Height_Defined (Item : Frame) return Boolean;
   --  Defines the height of a frame whose SOF gave 0, derives the geometry that
   --  depends on it and checks the limits Limit set.
   --  @param Item The frame.
   --  @param Height The number of lines.
   --  @return Success (also when the height is already defined as Height);
   --  Frame_Invalid_Definition when another height is already defined;
   --  Pixel_Count_Exceeded over a limit; or the frame's own failure.
   function Define_Height (Item : in out Frame; Height : Image_Height) return Results.Result;
   --  Limit: the width, height, pixels and MCUs the frame may hold, checked now and again whenever a height
   --  given later -- by a DNL marker or a caller's output -- is defined, and the scans Count_Scan admits.
   --  @param Item Frame, parsed.
   --  @param Max_Pixels Most pixels.
   --  @param Max_MCUs Most MCUs.
   --  @param Max_Width Most samples per line.
   --  @param Max_Height Most lines.
   --  @param Max_Scans Most scans, counted by Count_Scan.
   --  @return Success, or Pixel_Count_Exceeded with the width, height, pixels or MCUs as its detail.
   function Limit
     (Item : in out Frame;
      Max_Pixels : Pixel_Count;
      Max_MCUs : MCU_Count;
      Max_Width : Image_Width := Image_Width'Last;
      Max_Height : Image_Height := Image_Height'Last;
      Max_Scans : Scan_Number := Scan_Number'Last) return Results.Result;
   --  Gives a frame parsed later in the same image (a hierarchical frame) the limits and the scan count of
   --  the frame before it, so Max_Scans counts every scan of the image.
   --  @param Item The new frame.
   --  @param From The frame before it.
   procedure Inherit_Limits (Item : in out Frame; From : Frame);
   --  Whether two frames have the same components, in the same order, with the same identifiers and
   --  sampling factors (the quantization table selectors may differ).
   --  @param Left A frame.
   --  @param Right Another frame.
   --  @return True when the component counts, identifiers and sampling factors agree.
   function Same_Components (Left : Frame; Right : Frame) return Boolean;
   --  The frame against the limits Limit set or Inherit_Limits gave it.
   --  @param Item The frame.
   --  @return The frame's own failure; Pixel_Count_Exceeded when its width, height, pixels or MCUs exceed
   --  a limit; Success otherwise (also while the height is not defined, after the width is checked).
   function Check_Limits (Item : Frame) return Results.Result;
   --  The frame with another size: the same process, precision, components, sampling factors, table
   --  selectors, limits and scan count, and the geometry derived from Width and Height.
   --  @param Item The frame.
   --  @param Width The number of samples per line.
   --  @param Height The number of lines.
   --  @return The resized frame; its Status is Item's failure, or Pixel_Count_Exceeded when the new size
   --  exceeds Item's limits.
   function Resized
     (Item : Frame;
      Width : Image_Width;
      Height : Image_Height) return Frame;
   --  Counts one more scan of the image against the Max_Scans limit Limit set.
   --  @param Item The frame the scan belongs to.
   --  @param Outcome Success, or Metadata_Limit_Exceeded with the scan count as its detail.
   procedure Count_Scan (Item : in out Frame; Outcome : out Results.Result);
   --  The sample precision (P).
   --  @param Item The frame.
   --  @return Bits per sample.
   function Precision (Item : Frame) return Sample_Precision;
   --  The coding process.
   --  @param Item The frame.
   --  @return The mode Parse_SOF was given.
   function Mode (Item : Frame) return Frame_Mode;
   --  The number of components (Nf).
   --  @param Item The frame.
   --  @return The component count.
   function Components (Item : Frame) return Component_Count;
   --  One component of the frame.
   --  @param Item The frame.
   --  @param Index The component's position in the frame header, 1 .. Components.
   --  @return The component and its derived geometry.
   function Component (Item : Frame; Index : Component_Index) return Frame_Component
     with Pre => Index <= Component_Index (Components (Item));
   --  The largest horizontal sampling factor (Hmax).
   --  @param Item The frame.
   --  @return Hmax.
   function Maximum_Horizontal_Sampling (Item : Frame) return Sampling_Factor;
   --  The largest vertical sampling factor (Vmax).
   --  @param Item The frame.
   --  @return Vmax.
   function Maximum_Vertical_Sampling (Item : Frame) return Sampling_Factor;
   --  Columns of interleaved MCUs.
   --  @param Item The frame.
   --  @return ceil (X / (8 * Hmax)).
   function MCU_Columns (Item : Frame) return MCU_Column;
   --  Rows of interleaved MCUs.
   --  @param Item The frame.
   --  @return ceil (Y / (8 * Vmax)); 0 while the height is not defined.
   function MCU_Rows (Item : Frame) return MCU_Row;
   --  Block columns of a component, padded to whole interleaved MCUs.
   --  @param Item The frame.
   --  @param Component The component's position, 1 .. Components.
   --  @return MCU_Columns * Hi.
   function Padded_Block_Columns
     (Item : Frame;
      Component : Component_Index) return Block_Column
     with Pre => Component <= Component_Index (Components (Item));
   --  Block rows of a component, padded to whole interleaved MCUs.
   --  @param Item The frame.
   --  @param Component The component's position, 1 .. Components.
   --  @return MCU_Rows * Vi.
   function Padded_Block_Rows
     (Item : Frame;
      Component : Component_Index) return Block_Row
     with Pre => Component <= Component_Index (Components (Item));
   --  The padded blocks of all components together.
   --  @param Item The frame.
   --  @return The sum of Padded_Block_Columns * Padded_Block_Rows.
   function Total_Blocks (Item : Frame) return Block_Count;

private
   --  A frame's components, on the heap: 255 of them are over five kilobytes.
   package Component_Values is new Heap_Values (Component_Array);

   --  The parsed frame header.
   --  @field Outcome Success, or the failure that made the frame invalid.
   --  @field Frame_Mode_Value The frame's coding process, from its SOF marker.
   --  @field Image_Precision The sample precision (P).
   --  @field Image_W The number of samples per line (X).
   --  @field Image_H The number of lines (Y); meaningful when Image_H_Defined.
   --  @field Image_H_Defined Whether the height is known: False while a SOF
   --  height of 0 awaits a DNL marker or a height the caller defines.
   --  @field Component_Total The number of components (Nf).
   --  @field Max_H The largest horizontal sampling factor (Hmax).
   --  @field Max_V The largest vertical sampling factor (Vmax).
   --  @field MCU_C Columns of interleaved MCUs, ceil (X / (8 * Hmax)).
   --  @field MCU_R Rows of interleaved MCUs, ceil (Y / (8 * Vmax)); 0 until the
   --  height is defined.
   --  @field Component_Items The components, 1 .. Component_Total in use.
   --  @field Max_Pixels The pixel limit Limit set; unlimited before.
   --  @field Max_MCUs The MCU limit Limit set; unlimited before.
   --  @field Max_Width_Limit The width limit Limit set; unlimited before.
   --  @field Max_Height_Limit The height limit Limit set; unlimited before.
   --  @field Max_Scans The scan limit Limit set; unlimited before.
   --  @field Scans_Seen The scans Count_Scan counted, including those of earlier frames of the image.
   type Frame is record
      Outcome : Results.Result := Results.Success;
      Frame_Mode_Value : Frame_Mode := Unsupported_Frame;
      Image_Precision : Sample_Precision := 8;
      Image_W : Image_Width := Image_Width'First;
      Image_H : Image_Height := Image_Height'First;
      Image_H_Defined : Boolean := True;
      Component_Total : Component_Count := 1;
      Max_H : Sampling_Factor := 1;
      Max_V : Sampling_Factor := 1;
      MCU_C : MCU_Column := 0;
      MCU_R : MCU_Row := 0;
      Component_Items : Component_Values.Value;
      Max_Pixels : Pixel_Count := Pixel_Count'Last;
      Max_MCUs : MCU_Count := MCU_Count'Last;
      Max_Width_Limit : Image_Width := Image_Width'Last;
      Max_Height_Limit : Image_Height := Image_Height'Last;
      Max_Scans : Scan_Number := Scan_Number'Last;
      Scans_Seen : Natural := 0;
   end record;
end Jpeglib.Internal.Frames;
