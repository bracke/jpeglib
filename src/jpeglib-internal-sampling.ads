with Jpeglib.Internal.Frames;

--  @summary
--  Where the blocks of an MCU lie in a component, and which component sample
--  an image sample maps to.
package Jpeglib.Internal.Sampling is
   pragma Preelaborate;

   --  A column of samples in a component, 0 first.
   type Sample_Column is range 0 .. 2 ** 31 - 1;
   --  A row of samples in a component, 0 first.
   type Sample_Row is range 0 .. 2 ** 31 - 1;
   --  A block's horizontal or vertical position within its component's part of an MCU.
   type Block_Offset is range 0 .. 3;
   --  How many of a block's 8 columns or rows lie inside the component.
   type Visible_Sample_Count is range 0 .. 8;

   --  The position of one 8x8 block in its component.
   --  @field Column The component column of the block's first sample.
   --  @field Row The component row of the block's first sample.
   --  @field Visible_Width The block's columns inside the component's width (0 .. 8).
   --  @field Visible_Height The block's rows inside the component's height (0 .. 8).
   type Block_Placement is record
      Column : Sample_Column := 0;
      Row : Sample_Row := 0;
      Visible_Width : Visible_Sample_Count := 0;
      Visible_Height : Visible_Sample_Count := 0;
   end record;

   --  The placement of one block of an interleaved MCU.
   --  @param Frame The frame.
   --  @param Component The frame component.
   --  @param MCU_C The MCU column.
   --  @param MCU_R The MCU row.
   --  @param Horizontal_Block The block's column within the component's H blocks of the MCU.
   --  @param Vertical_Block The block's row within the component's V blocks of the MCU.
   --  @return The block's first sample and how much of it lies inside the component.
   function Placement
     (Frame : Frames.Frame;
      Component : Component_Index;
      MCU_C : MCU_Column;
      MCU_R : MCU_Row;
      Horizontal_Block : Block_Offset;
      Vertical_Block : Block_Offset) return Block_Placement;

   --  The component column that covers an image column (sample replication).
   --  @param Frame The frame.
   --  @param Component The frame component.
   --  @param Column The image column, at the full (maximum) horizontal sampling.
   --  @return Column * H / Hmax, clamped to the component's last column.
   function Component_Column_For_Image
     (Frame : Frames.Frame;
      Component : Component_Index;
      Column : Sample_Column) return Sample_Column;

   --  The component row that covers an image row (sample replication).
   --  @param Frame The frame.
   --  @param Component The frame component.
   --  @param Row The image row, at the full (maximum) vertical sampling.
   --  @return Row * V / Vmax, clamped to the component's last row.
   function Component_Row_For_Image
     (Frame : Frames.Frame;
      Component : Component_Index;
      Row : Sample_Row) return Sample_Row;
end Jpeglib.Internal.Sampling;
