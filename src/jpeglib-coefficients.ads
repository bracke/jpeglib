with Interfaces;

--  @summary
--  Quantised DCT coefficient blocks and lossless block transforms.
--  @description
--  A DCT_Block holds one 8x8 block of quantised coefficients in natural
--  (row-major) order: coefficient V * 8 + U has horizontal frequency U and
--  vertical frequency V. The transforms flip, rotate or transpose blocks
--  and whole component block grids without decoding to pixels (as
--  jpegtran does), by reordering and negating coefficients. In a
--  DCT_Block_Array the components' block grids follow one another in
--  component order, each in row-major block order.
package Jpeglib.Coefficients is
   pragma Pure;

   --  One quantised DCT coefficient (for a lossless frame, one sample value).
   type Quantized_Coefficient is new Interfaces.Integer_32;
   --  An 8x8 coefficient block in natural order: index V * 8 + U for horizontal frequency U, vertical V.
   type DCT_Block is array (Coefficient_Index) of Quantized_Coefficient;
   --  The blocks of one or more components.
   type DCT_Block_Array is array (Positive range <>) of DCT_Block;

   --  The number of coefficients in a block.
   Natural_Order_Length : constant := 64;

   --  A lossless geometric transform of the picture.
   --  @enum Identity No change.
   --  @enum Flip_Horizontal Mirror left to right.
   --  @enum Flip_Vertical Mirror top to bottom.
   --  @enum Rotate_180 Rotate by 180 degrees.
   --  @enum Transpose Mirror across the main diagonal (rows become columns).
   --  @enum Rotate_90 Rotate 90 degrees clockwise.
   --  @enum Rotate_270 Rotate 270 degrees clockwise (90 counter-clockwise).
   --  @enum Transverse Mirror across the anti-diagonal.
   type Block_Transform is
     (Identity,
      Flip_Horizontal,
      Flip_Vertical,
      Rotate_180,
      Transpose,
      Rotate_90,
      Rotate_270,
      Transverse);

   --  A count or position of blocks within a component.
   subtype Component_Block_Count is Block_Count;

   --  The block grid of one component.
   --  @field Width_In_Blocks Blocks per row.
   --  @field Height_In_Blocks Block rows.
   type Component_Block_Layout is record
      Width_In_Blocks : Component_Block_Count := 0;
      Height_In_Blocks : Component_Block_Count := 0;
   end record;

   --  One block grid per component, in component order.
   type Component_Block_Layout_Array is
     array (Component_Index range <>) of Component_Block_Layout;

   --  A rectangle of blocks within a component's grid.
   --  @field Left Column of the first block, 0 first.
   --  @field Top Row of the first block, 0 first.
   --  @field Width_In_Blocks Blocks per row; at least 1.
   --  @field Height_In_Blocks Block rows; at least 1.
   type Component_Block_Window is record
      Left : Component_Block_Count := 0;
      Top : Component_Block_Count := 0;
      Width_In_Blocks : Component_Block_Count := 0;
      Height_In_Blocks : Component_Block_Count := 0;
   end record;

   --  One window per component, in component order.
   type Component_Block_Window_Array is
     array (Component_Index range <>) of Component_Block_Window;

   --  The outcome of a window check or image transform.
   --  @enum Transform_Ok Success.
   --  @enum Layout_Range_Mismatch The layout, window or output layout arrays have different index ranges.
   --  @enum Invalid_Layout A component layout has zero width or height.
   --  @enum Invalid_Window A window is empty or does not lie within its component's grid.
   --  @enum Output_Too_Small The input array holds fewer blocks than its layouts, or the output array
   --  fewer than the transformed windows.
   type Transform_Status is
     (Transform_Ok,
      Layout_Range_Mismatch,
      Invalid_Layout,
      Invalid_Window,
      Output_Too_Small);

   --  Transform one block's coefficients by reordering and negating them.
   --  @param Block The block.
   --  @param Operation The transform.
   --  @return The transformed block.
   function Transform
     (Block : DCT_Block;
      Operation : Block_Transform) return DCT_Block;

   --  Transform one block's coefficients in place.
   --  @param Block The block; replaced by Transform (Block, Operation).
   --  @param Operation The transform.
   procedure Apply_Transform
     (Block : in out DCT_Block;
      Operation : Block_Transform);

   --  The number of blocks in a component grid.
   --  @param Layout The grid.
   --  @return Width_In_Blocks * Height_In_Blocks.
   function Block_Count_For
     (Layout : Component_Block_Layout) return Component_Block_Count;

   --  The number of blocks in all component grids.
   --  @param Layouts The grids.
   --  @return The sum of their block counts.
   function Total_Block_Count
     (Layouts : Component_Block_Layout_Array) return Component_Block_Count;

   --  Windows that cover each component grid whole.
   --  @param Layouts The grids.
   --  @return One window per grid at (0, 0) with the grid's size, with Layouts' index range.
   function Full_Windows
     (Layouts : Component_Block_Layout_Array) return Component_Block_Window_Array;

   --  The grid a transformed window occupies.
   --  @param Window The window.
   --  @param Operation The transform.
   --  @return The window's size, with width and height swapped for the transposing transforms.
   function Transformed_Layout
     (Window : Component_Block_Window;
      Operation : Block_Transform) return Component_Block_Layout;

   --  The grids the transformed windows occupy.
   --  @param Windows The windows.
   --  @param Operation The transform.
   --  @return Transformed_Layout of each window, with Windows' index range.
   function Transformed_Layouts
     (Windows : Component_Block_Window_Array;
      Operation : Block_Transform) return Component_Block_Layout_Array;

   --  Check that each window is non-empty and lies within its component's grid.
   --  @param Layouts The component grids.
   --  @param Windows One window per grid, with the same index range.
   --  @return Transform_Ok, Layout_Range_Mismatch, Invalid_Layout or Invalid_Window.
   function Validate_Windows
     (Layouts : Component_Block_Layout_Array;
      Windows : Component_Block_Window_Array) return Transform_Status;

   --  Crop each component to its window and transform it, writing the transformed blocks.
   --  @param Input_Blocks The source blocks, laid out by Input_Layouts.
   --  @param Input_Layouts The source component grids.
   --  @param Windows The window to keep in each component.
   --  @param Operation The transform.
   --  @param Output_Blocks Receives the transformed blocks, laid out by Output_Layouts.
   --  @param Output_Layouts The transformed grids; all zero on failure. Must have Input_Layouts' range.
   --  @param Blocks_Written The number of blocks written; 0 on failure.
   --  @param Status Transform_Ok, or why nothing was written.
   procedure Transform_Image
     (Input_Blocks : DCT_Block_Array;
      Input_Layouts : Component_Block_Layout_Array;
      Windows : Component_Block_Window_Array;
      Operation : Block_Transform;
      Output_Blocks : in out DCT_Block_Array;
      Output_Layouts : out Component_Block_Layout_Array;
      Blocks_Written : out Component_Block_Count;
      Status : out Transform_Status);
end Jpeglib.Coefficients;
