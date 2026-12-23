package body Jpeglib.Internal.Colors is
   use type Images.Pixel_Format;

   Scale : constant Integer := 65_536;

   function Clamp (Value : Integer) return Byte is
   begin
      if Value < 0 then
         return 0;
      elsif Value > Integer (Byte'Last) then
         return Byte'Last;
      else
         return Byte (Value);
      end if;
   end Clamp;

   function Rounded_Scaled (Value : Integer) return Integer is
   begin
      if Value >= 0 then
         return (Value + Scale / 2) / Scale;
      else
         return (Value - Scale / 2) / Scale;
      end if;
   end Rounded_Scaled;

   function Subtractive_Channel (Ink : Byte; Black : Byte) return Byte;

   function Active_Acceleration return Acceleration_Profile is
   begin
      return Compiler_Vectorized_SIMD;
   end Active_Acceleration;

   function Active_Acceleration_Backend return String is
   begin
      return "compiler-vectorized";
   end Active_Acceleration_Backend;

   function Active_Acceleration_Detail return String is
   begin
      return "portable Ada row and block loops annotated with pragma Loop_Optimize (Vector)";
   end Active_Acceleration_Detail;

   function RGB_Bytes_To_YCbCr (R_Byte, G_Byte, B_Byte : Byte) return YCbCr_Sample is
      R : constant Integer := Integer (R_Byte);
      G : constant Integer := Integer (G_Byte);
      B : constant Integer := Integer (B_Byte);
      Y : constant Integer := Rounded_Scaled (19_595 * R + 38_470 * G + 7_471 * B);
      Cb : constant Integer := 128 + Rounded_Scaled (-11_059 * R - 21_709 * G + 32_768 * B);
      Cr : constant Integer := 128 + Rounded_Scaled (32_768 * R - 27_439 * G - 5_329 * B);
   begin
      return (Y => Clamp (Y), Cb => Clamp (Cb), Cr => Clamp (Cr));
   end RGB_Bytes_To_YCbCr;

   function Read_RGB
     (Input : Images.Image_View;
      Column : Natural;
      Row : Natural) return RGB_Sample
   is
      Descriptor : constant Images.Image_Descriptor := Input.Descriptor;
      Base : constant Positive :=
        Input.Storage'First
        + Natural (Row_Stride (Row) * Descriptor.Stride)
        + Natural (Byte_Count (Column) * Images.Bytes_Per_Pixel (Descriptor.Format));
   begin
      case Descriptor.Format is
         when Images.Gray_8 =>
            return (R => Input.Storage (Base), G => Input.Storage (Base), B => Input.Storage (Base));
         when Images.Gray_Alpha_16 =>
            return (R => Input.Storage (Base), G => Input.Storage (Base), B => Input.Storage (Base));
         when Images.RGB_24 =>
            return (R => Input.Storage (Base), G => Input.Storage (Base + 1), B => Input.Storage (Base + 2));
         when Images.BGR_24 =>
            return (R => Input.Storage (Base + 2), G => Input.Storage (Base + 1), B => Input.Storage (Base));
         when Images.RGBA_32 =>
            return (R => Input.Storage (Base), G => Input.Storage (Base + 1), B => Input.Storage (Base + 2));
         when Images.BGRA_32 =>
            return (R => Input.Storage (Base + 2), G => Input.Storage (Base + 1), B => Input.Storage (Base));
         when Images.CMYK_32 =>
            return
              (R => Subtractive_Channel (Input.Storage (Base), Input.Storage (Base + 3)),
               G => Subtractive_Channel (Input.Storage (Base + 1), Input.Storage (Base + 3)),
               B => Subtractive_Channel (Input.Storage (Base + 2), Input.Storage (Base + 3)));
         when Images.YCCK_32 =>
            declare
               Y_Int : constant Integer := Integer (Input.Storage (Base));
               Cb_Delta : constant Integer := Integer (Input.Storage (Base + 1)) - 128;
               Cr_Delta : constant Integer := Integer (Input.Storage (Base + 2)) - 128;
               K : constant Byte := Input.Storage (Base + 3);
               R : constant Byte := Clamp (Y_Int + Rounded_Scaled (91_881 * Cr_Delta));
               G : constant Byte := Clamp (Y_Int - Rounded_Scaled (22_554 * Cb_Delta + 46_802 * Cr_Delta));
               B : constant Byte := Clamp (Y_Int + Rounded_Scaled (116_130 * Cb_Delta));
            begin
               return
                 (R => Subtractive_Channel (Byte'Last - R, K),
                  G => Subtractive_Channel (Byte'Last - G, K),
                  B => Subtractive_Channel (Byte'Last - B, K));
            end;
      end case;
   end Read_RGB;

   function Convert_RGB_To_YCbCr (Sample : RGB_Sample) return YCbCr_Sample is
   begin
      return RGB_Bytes_To_YCbCr (Sample.R, Sample.G, Sample.B);
   end Convert_RGB_To_YCbCr;

   procedure Convert_Gray_Alpha_Row_To_Planes
     (Input : Images.Image_View;
      Row : Natural;
      Gray_Plane : in out Streams.Byte_Array;
      Alpha_Plane : in out Streams.Byte_Array;
      Output_Offset : Natural;
      Pixels : Natural;
      Written : out Natural)
   is
      Descriptor : constant Images.Image_Descriptor := Input.Descriptor;
      Input_Row_Base : constant Positive :=
        Input.Storage'First + Natural (Row_Stride (Row) * Descriptor.Stride);
      Gray_Output_Base : constant Positive := Gray_Plane'First + Output_Offset;
      Alpha_Output_Base : constant Positive := Alpha_Plane'First + Output_Offset;
      Input_Index : Positive;
   begin
      Written := 0;
      if Pixels = 0
        or else Descriptor.Format /= Images.Gray_Alpha_16
        or else Row >= Natural (Descriptor.Height)
        or else Output_Offset + Pixels > Natural (Gray_Plane'Length)
        or else Output_Offset + Pixels > Natural (Alpha_Plane'Length)
      then
         return;
      end if;

      for Column in 0 .. Pixels - 1 loop
         pragma Loop_Optimize (Vector);
         Input_Index := Input_Row_Base + Column * 2;
         Gray_Plane (Gray_Output_Base + Column) := Input.Storage (Input_Index);
         Alpha_Plane (Alpha_Output_Base + Column) := Input.Storage (Input_Index + 1);
      end loop;

      Written := Pixels;
   exception
      when Constraint_Error =>
         Written := 0;
   end Convert_Gray_Alpha_Row_To_Planes;

   procedure Store_YCbCr
     (Y_Plane : in out Streams.Byte_Array;
      Cb_Plane : in out Streams.Byte_Array;
      Cr_Plane : in out Streams.Byte_Array;
      Y_Index : Positive;
      Cb_Index : Positive;
      Cr_Index : Positive;
      R : Byte;
      G : Byte;
      B : Byte)
   is
      YCbCr : constant YCbCr_Sample := RGB_Bytes_To_YCbCr (R, G, B);
   begin
      Y_Plane (Y_Index) := YCbCr.Y;
      Cb_Plane (Cb_Index) := YCbCr.Cb;
      Cr_Plane (Cr_Index) := YCbCr.Cr;
   end Store_YCbCr;

   procedure Convert_RGB_Row_To_YCbCr_Planes
     (Input : Images.Image_View;
      Row : Natural;
      Y_Plane : in out Streams.Byte_Array;
      Cb_Plane : in out Streams.Byte_Array;
      Cr_Plane : in out Streams.Byte_Array;
      Output_Offset : Natural;
      Pixels : Natural;
      Written : out Natural)
   is
      Descriptor : constant Images.Image_Descriptor := Input.Descriptor;
      Input_Row_Base : constant Positive :=
        Input.Storage'First + Natural (Row_Stride (Row) * Descriptor.Stride);
      Y_Output_Base : constant Positive := Y_Plane'First + Output_Offset;
      Cb_Output_Base : constant Positive := Cb_Plane'First + Output_Offset;
      Cr_Output_Base : constant Positive := Cr_Plane'First + Output_Offset;
      Input_Index : Positive;
      Y_Index : Positive;
      Cb_Index : Positive;
      Cr_Index : Positive;
      RGB : RGB_Sample;
   begin
      Written := 0;
      if Pixels = 0
        or else Row >= Natural (Descriptor.Height)
        or else Output_Offset + Pixels > Natural (Y_Plane'Length)
        or else Output_Offset + Pixels > Natural (Cb_Plane'Length)
        or else Output_Offset + Pixels > Natural (Cr_Plane'Length)
      then
         return;
      end if;

      case Descriptor.Format is
         when Images.RGB_24 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Input_Index := Input_Row_Base + Column * 3;
               Y_Index := Y_Output_Base + Column;
               Cb_Index := Cb_Output_Base + Column;
               Cr_Index := Cr_Output_Base + Column;
               Store_YCbCr
                 (Y_Plane,
                  Cb_Plane,
                  Cr_Plane,
                  Y_Index,
                  Cb_Index,
                  Cr_Index,
                  Input.Storage (Input_Index),
                  Input.Storage (Input_Index + 1),
                  Input.Storage (Input_Index + 2));
            end loop;
         when Images.BGR_24 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Input_Index := Input_Row_Base + Column * 3;
               Y_Index := Y_Output_Base + Column;
               Cb_Index := Cb_Output_Base + Column;
               Cr_Index := Cr_Output_Base + Column;
               Store_YCbCr
                 (Y_Plane,
                  Cb_Plane,
                  Cr_Plane,
                  Y_Index,
                  Cb_Index,
                  Cr_Index,
                  Input.Storage (Input_Index + 2),
                  Input.Storage (Input_Index + 1),
                  Input.Storage (Input_Index));
            end loop;
         when Images.RGBA_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Input_Index := Input_Row_Base + Column * 4;
               Y_Index := Y_Output_Base + Column;
               Cb_Index := Cb_Output_Base + Column;
               Cr_Index := Cr_Output_Base + Column;
               Store_YCbCr
                 (Y_Plane,
                  Cb_Plane,
                  Cr_Plane,
                  Y_Index,
                  Cb_Index,
                  Cr_Index,
                  Input.Storage (Input_Index),
                  Input.Storage (Input_Index + 1),
                  Input.Storage (Input_Index + 2));
            end loop;
         when Images.BGRA_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Input_Index := Input_Row_Base + Column * 4;
               Y_Index := Y_Output_Base + Column;
               Cb_Index := Cb_Output_Base + Column;
               Cr_Index := Cr_Output_Base + Column;
               Store_YCbCr
                 (Y_Plane,
                  Cb_Plane,
                  Cr_Plane,
                  Y_Index,
                  Cb_Index,
                  Cr_Index,
                  Input.Storage (Input_Index + 2),
                  Input.Storage (Input_Index + 1),
                  Input.Storage (Input_Index));
            end loop;
         when others =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               RGB := Read_RGB (Input, Column, Row);
               Y_Index := Y_Output_Base + Column;
               Cb_Index := Cb_Output_Base + Column;
               Cr_Index := Cr_Output_Base + Column;
               Store_YCbCr (Y_Plane, Cb_Plane, Cr_Plane, Y_Index, Cb_Index, Cr_Index, RGB.R, RGB.G, RGB.B);
            end loop;
      end case;

      Written := Pixels;
   exception
      when Constraint_Error =>
         Written := 0;
   end Convert_RGB_Row_To_YCbCr_Planes;

   function Read_CMYK
     (Input : Images.Image_View;
      Column : Natural;
      Row : Natural) return CMYK_Sample
   is
      Descriptor : constant Images.Image_Descriptor := Input.Descriptor;
      Base : constant Positive :=
        Input.Storage'First
        + Natural (Row_Stride (Row) * Descriptor.Stride)
        + Natural (Byte_Count (Column) * Images.Bytes_Per_Pixel (Descriptor.Format));
      RGB : RGB_Sample;
   begin
      case Descriptor.Format is
         when Images.CMYK_32 | Images.YCCK_32 =>
            return
              (C => Input.Storage (Base),
               M => Input.Storage (Base + 1),
               Y => Input.Storage (Base + 2),
               K => Input.Storage (Base + 3));
         when others =>
            RGB := Read_RGB (Input, Column, Row);
            return
              (C => Byte'Last - RGB.R,
               M => Byte'Last - RGB.G,
               Y => Byte'Last - RGB.B,
               K => 0);
      end case;
   end Read_CMYK;

   function Read_YCCK
     (Input : Images.Image_View;
      Column : Natural;
      Row : Natural) return CMYK_Sample is
   begin
      return Read_CMYK (Input, Column, Row);
   end Read_YCCK;

   procedure Convert_CMYK_Row_To_CMYK_Planes
     (Input : Images.Image_View;
      Row : Natural;
      C_Plane : in out Streams.Byte_Array;
      M_Plane : in out Streams.Byte_Array;
      Y_Plane : in out Streams.Byte_Array;
      K_Plane : in out Streams.Byte_Array;
      Output_Offset : Natural;
      Pixels : Natural;
      YCCK : Boolean := False;
      Written : out Natural)
   is
      Descriptor : constant Images.Image_Descriptor := Input.Descriptor;
      Input_Row_Base : constant Positive :=
        Input.Storage'First + Natural (Row_Stride (Row) * Descriptor.Stride);
      C_Output_Base : constant Positive := C_Plane'First + Output_Offset;
      M_Output_Base : constant Positive := M_Plane'First + Output_Offset;
      Y_Output_Base : constant Positive := Y_Plane'First + Output_Offset;
      K_Output_Base : constant Positive := K_Plane'First + Output_Offset;
      Input_Index : Positive;
      Output_Index : Positive;
      Sample : CMYK_Sample;
   begin
      Written := 0;
      if Pixels = 0
        or else Row >= Natural (Descriptor.Height)
        or else Output_Offset + Pixels > Natural (C_Plane'Length)
        or else Output_Offset + Pixels > Natural (M_Plane'Length)
        or else Output_Offset + Pixels > Natural (Y_Plane'Length)
        or else Output_Offset + Pixels > Natural (K_Plane'Length)
      then
         return;
      end if;

      case Descriptor.Format is
         when Images.CMYK_32 | Images.YCCK_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Input_Index := Input_Row_Base + Column * 4;
               Output_Index := C_Output_Base + Column;
               C_Plane (Output_Index) := Input.Storage (Input_Index);
               M_Plane (M_Output_Base + Column) := Input.Storage (Input_Index + 1);
               Y_Plane (Y_Output_Base + Column) := Input.Storage (Input_Index + 2);
               K_Plane (K_Output_Base + Column) := Input.Storage (Input_Index + 3);
            end loop;
         when Images.RGB_24 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Input_Index := Input_Row_Base + Column * 3;
               Output_Index := C_Output_Base + Column;
               C_Plane (Output_Index) := Byte'Last - Input.Storage (Input_Index);
               M_Plane (M_Output_Base + Column) := Byte'Last - Input.Storage (Input_Index + 1);
               Y_Plane (Y_Output_Base + Column) := Byte'Last - Input.Storage (Input_Index + 2);
               K_Plane (K_Output_Base + Column) := 0;
            end loop;
         when Images.BGR_24 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Input_Index := Input_Row_Base + Column * 3;
               Output_Index := C_Output_Base + Column;
               C_Plane (Output_Index) := Byte'Last - Input.Storage (Input_Index + 2);
               M_Plane (M_Output_Base + Column) := Byte'Last - Input.Storage (Input_Index + 1);
               Y_Plane (Y_Output_Base + Column) := Byte'Last - Input.Storage (Input_Index);
               K_Plane (K_Output_Base + Column) := 0;
            end loop;
         when Images.RGBA_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Input_Index := Input_Row_Base + Column * 4;
               Output_Index := C_Output_Base + Column;
               C_Plane (Output_Index) := Byte'Last - Input.Storage (Input_Index);
               M_Plane (M_Output_Base + Column) := Byte'Last - Input.Storage (Input_Index + 1);
               Y_Plane (Y_Output_Base + Column) := Byte'Last - Input.Storage (Input_Index + 2);
               K_Plane (K_Output_Base + Column) := 0;
            end loop;
         when Images.BGRA_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Input_Index := Input_Row_Base + Column * 4;
               Output_Index := C_Output_Base + Column;
               C_Plane (Output_Index) := Byte'Last - Input.Storage (Input_Index + 2);
               M_Plane (M_Output_Base + Column) := Byte'Last - Input.Storage (Input_Index + 1);
               Y_Plane (Y_Output_Base + Column) := Byte'Last - Input.Storage (Input_Index);
               K_Plane (K_Output_Base + Column) := 0;
            end loop;
         when others =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               if YCCK then
                  Sample := Read_YCCK (Input, Column, Row);
               else
                  Sample := Read_CMYK (Input, Column, Row);
               end if;
               Output_Index := C_Output_Base + Column;
               C_Plane (Output_Index) := Sample.C;
               M_Plane (M_Output_Base + Column) := Sample.M;
               Y_Plane (Y_Output_Base + Column) := Sample.Y;
               K_Plane (K_Output_Base + Column) := Sample.K;
            end loop;
      end case;

      Written := Pixels;
   exception
      when Constraint_Error =>
         Written := 0;
   end Convert_CMYK_Row_To_CMYK_Planes;

   --  The luminance (Y of T.871) of an RGB sample; exactly Gray when R = G = B = Gray, since the weights
   --  sum to 65536.
   function Luminance (R, G, B : Byte) return Byte is
     (if R = G and then G = B then R else RGB_Bytes_To_YCbCr (R, G, B).Y);

   procedure Write_RGB_Channels
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      R : Byte;
      G : Byte;
      B : Byte;
      Alpha : Byte)
   is
      Descriptor : constant Images.Image_Descriptor := Output.Descriptor;
      Base : constant Positive :=
        Output.Storage'First
        + Natural (Row_Stride (Row) * Descriptor.Stride)
        + Natural (Byte_Count (Column) * Images.Bytes_Per_Pixel (Descriptor.Format));
   begin
      case Descriptor.Format is
         when Images.Gray_8 =>
            Output.Storage (Base) := Luminance (R, G, B);
         when Images.Gray_Alpha_16 =>
            Output.Storage (Base) := Luminance (R, G, B);
            Output.Storage (Base + 1) := Alpha;
         when Images.RGB_24 =>
            Output.Storage (Base) := R;
            Output.Storage (Base + 1) := G;
            Output.Storage (Base + 2) := B;
         when Images.BGR_24 =>
            Output.Storage (Base) := B;
            Output.Storage (Base + 1) := G;
            Output.Storage (Base + 2) := R;
         when Images.RGBA_32 =>
            Output.Storage (Base) := R;
            Output.Storage (Base + 1) := G;
            Output.Storage (Base + 2) := B;
            Output.Storage (Base + 3) := Alpha;
         when Images.BGRA_32 =>
            Output.Storage (Base) := B;
            Output.Storage (Base + 1) := G;
            Output.Storage (Base + 2) := R;
            Output.Storage (Base + 3) := Alpha;
         when Images.CMYK_32 =>
            Output.Storage (Base) := Byte'Last - R;
            Output.Storage (Base + 1) := Byte'Last - G;
            Output.Storage (Base + 2) := Byte'Last - B;
            Output.Storage (Base + 3) := 0;
         when Images.YCCK_32 =>
            declare
               YCbCr : constant YCbCr_Sample := Convert_RGB_To_YCbCr ((R => R, G => G, B => B));
            begin
               Output.Storage (Base) := YCbCr.Y;
               Output.Storage (Base + 1) := YCbCr.Cb;
               Output.Storage (Base + 2) := YCbCr.Cr;
               Output.Storage (Base + 3) := 0;
            end;
      end case;
   end Write_RGB_Channels;

   procedure Write_Gray
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      Gray : Byte;
      Alpha : Byte := Byte'Last) is
   begin
      Write_RGB_Channels (Output, Column, Row, Gray, Gray, Gray, Alpha);
   end Write_Gray;

   procedure Write_Gray_Alpha
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      Gray : Byte;
      Alpha : Byte) is
   begin
      Write_RGB_Channels (Output, Column, Row, Gray, Gray, Gray, Alpha);
   end Write_Gray_Alpha;

   procedure Write_Gray_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      Gray_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Alpha : Byte := Byte'Last;
      Written : out Natural)
   is
      Descriptor : constant Images.Image_Descriptor := Output.Descriptor;
      Output_Row_Base : constant Positive :=
        Output.Storage'First + Natural (Row_Stride (Row) * Descriptor.Stride);
      Gray_Input_Base : constant Positive := Gray_Plane'First + Input_Offset;
      Output_Index : Positive;
      Gray_Index : Positive;
      Gray : Byte;
   begin
      Written := 0;
      if Pixels = 0
        or else Row >= Natural (Descriptor.Height)
        or else Pixels > Natural (Descriptor.Width)
        or else Input_Offset + Pixels > Natural (Gray_Plane'Length)
      then
         return;
      end if;

      case Descriptor.Format is
         when Images.Gray_8 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Output.Storage (Output_Row_Base + Column) := Gray_Plane (Gray_Input_Base + Column);
            end loop;
         when Images.Gray_Alpha_16 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Output_Index := Output_Row_Base + Column * 2;
               Output.Storage (Output_Index) := Gray_Plane (Gray_Input_Base + Column);
               Output.Storage (Output_Index + 1) := Alpha;
            end loop;
         when Images.RGB_24 | Images.BGR_24 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Gray := Gray_Plane (Gray_Input_Base + Column);
               Output_Index := Output_Row_Base + Column * 3;
               Output.Storage (Output_Index) := Gray;
               Output.Storage (Output_Index + 1) := Gray;
               Output.Storage (Output_Index + 2) := Gray;
            end loop;
         when Images.RGBA_32 | Images.BGRA_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Gray := Gray_Plane (Gray_Input_Base + Column);
               Output_Index := Output_Row_Base + Column * 4;
               Output.Storage (Output_Index) := Gray;
               Output.Storage (Output_Index + 1) := Gray;
               Output.Storage (Output_Index + 2) := Gray;
               Output.Storage (Output_Index + 3) := Alpha;
            end loop;
         when others =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Gray_Index := Gray_Input_Base + Column;
               Write_Gray (Output, Column, Row, Gray_Plane (Gray_Index), Alpha);
            end loop;
      end case;

      Written := Pixels;
   exception
      when Constraint_Error =>
         Written := 0;
   end Write_Gray_Row;

   procedure Write_Gray_Alpha_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      Gray_Plane : Streams.Byte_Array;
      Alpha_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Written : out Natural)
   is
      Descriptor : constant Images.Image_Descriptor := Output.Descriptor;
      Output_Row_Base : constant Positive :=
        Output.Storage'First + Natural (Row_Stride (Row) * Descriptor.Stride);
      Gray_Input_Base : constant Positive := Gray_Plane'First + Input_Offset;
      Alpha_Input_Base : constant Positive := Alpha_Plane'First + Input_Offset;
      Output_Index : Positive;
      Gray_Index : Positive;
      Alpha_Index : Positive;
      Gray : Byte;
      Alpha : Byte;
   begin
      Written := 0;
      if Pixels = 0
        or else Row >= Natural (Descriptor.Height)
        or else Pixels > Natural (Descriptor.Width)
        or else Input_Offset + Pixels > Natural (Gray_Plane'Length)
        or else Input_Offset + Pixels > Natural (Alpha_Plane'Length)
      then
         return;
      end if;

      case Descriptor.Format is
         when Images.Gray_8 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Output.Storage (Output_Row_Base + Column) := Gray_Plane (Gray_Input_Base + Column);
            end loop;
         when Images.Gray_Alpha_16 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Output_Index := Output_Row_Base + Column * 2;
               Output.Storage (Output_Index) := Gray_Plane (Gray_Input_Base + Column);
               Output.Storage (Output_Index + 1) := Alpha_Plane (Alpha_Input_Base + Column);
            end loop;
         when Images.RGB_24 | Images.BGR_24 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Gray := Gray_Plane (Gray_Input_Base + Column);
               Output_Index := Output_Row_Base + Column * 3;
               Output.Storage (Output_Index) := Gray;
               Output.Storage (Output_Index + 1) := Gray;
               Output.Storage (Output_Index + 2) := Gray;
            end loop;
         when Images.RGBA_32 | Images.BGRA_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Gray := Gray_Plane (Gray_Input_Base + Column);
               Alpha := Alpha_Plane (Alpha_Input_Base + Column);
               Output_Index := Output_Row_Base + Column * 4;
               Output.Storage (Output_Index) := Gray;
               Output.Storage (Output_Index + 1) := Gray;
               Output.Storage (Output_Index + 2) := Gray;
               Output.Storage (Output_Index + 3) := Alpha;
            end loop;
         when others =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Gray_Index := Gray_Input_Base + Column;
               Alpha_Index := Alpha_Input_Base + Column;
               Write_Gray_Alpha (Output, Column, Row, Gray_Plane (Gray_Index), Alpha_Plane (Alpha_Index));
            end loop;
      end case;

      Written := Pixels;
   exception
      when Constraint_Error =>
         Written := 0;
   end Write_Gray_Alpha_Row;

   procedure Write_YCbCr
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      Y : Byte;
      Cb : Byte;
      Cr : Byte;
      Alpha : Byte := Byte'Last)
   is
      Y_Int : constant Integer := Integer (Y);
      Cb_Delta : constant Integer := Integer (Cb) - 128;
      Cr_Delta : constant Integer := Integer (Cr) - 128;
      R : constant Byte := Clamp (Y_Int + Rounded_Scaled (91_881 * Cr_Delta));
      G : constant Byte := Clamp (Y_Int - Rounded_Scaled (22_554 * Cb_Delta + 46_802 * Cr_Delta));
      B : constant Byte := Clamp (Y_Int + Rounded_Scaled (116_130 * Cb_Delta));
   begin
      --  Grey output is the luma itself, not luma recomputed from the clamped RGB.
      if Output.Descriptor.Format in Images.Gray_8 | Images.Gray_Alpha_16 then
         Write_Gray (Output, Column, Row, Y, Alpha);
      else
         Write_RGB_Channels (Output, Column, Row, R, G, B, Alpha);
      end if;
   end Write_YCbCr;

   procedure YCbCr_Bytes_To_RGB
     (Y : Byte;
      Cb : Byte;
      Cr : Byte;
      R : out Byte;
      G : out Byte;
      B : out Byte)
   is
      Y_Int : constant Integer := Integer (Y);
      Cb_Delta : constant Integer := Integer (Cb) - 128;
      Cr_Delta : constant Integer := Integer (Cr) - 128;
   begin
      R := Clamp (Y_Int + Rounded_Scaled (91_881 * Cr_Delta));
      G := Clamp (Y_Int - Rounded_Scaled (22_554 * Cb_Delta + 46_802 * Cr_Delta));
      B := Clamp (Y_Int + Rounded_Scaled (116_130 * Cb_Delta));
   end YCbCr_Bytes_To_RGB;

   procedure Write_YCbCr_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      Y_Plane : Streams.Byte_Array;
      Cb_Plane : Streams.Byte_Array;
      Cr_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Alpha : Byte := Byte'Last;
      Written : out Natural)
   is
      Descriptor : constant Images.Image_Descriptor := Output.Descriptor;
      Output_Row_Base : constant Positive :=
        Output.Storage'First + Natural (Row_Stride (Row) * Descriptor.Stride);
      Y_Input_Base : constant Positive := Y_Plane'First + Input_Offset;
      Cb_Input_Base : constant Positive := Cb_Plane'First + Input_Offset;
      Cr_Input_Base : constant Positive := Cr_Plane'First + Input_Offset;
      Output_Index : Positive;
      Y_Index : Positive;
      Cb_Index : Positive;
      Cr_Index : Positive;
      R : Byte;
      G : Byte;
      B : Byte;
   begin
      Written := 0;
      if Pixels = 0
        or else Row >= Natural (Descriptor.Height)
        or else Pixels > Natural (Descriptor.Width)
        or else Input_Offset + Pixels > Natural (Y_Plane'Length)
        or else Input_Offset + Pixels > Natural (Cb_Plane'Length)
        or else Input_Offset + Pixels > Natural (Cr_Plane'Length)
      then
         return;
      end if;

      case Descriptor.Format is
         when Images.RGB_24 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Y_Index := Y_Input_Base + Column;
               Cb_Index := Cb_Input_Base + Column;
               Cr_Index := Cr_Input_Base + Column;
               Output_Index := Output_Row_Base + Column * 3;
               YCbCr_Bytes_To_RGB (Y_Plane (Y_Index), Cb_Plane (Cb_Index), Cr_Plane (Cr_Index), R, G, B);
               Output.Storage (Output_Index) := R;
               Output.Storage (Output_Index + 1) := G;
               Output.Storage (Output_Index + 2) := B;
            end loop;
         when Images.BGR_24 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Y_Index := Y_Input_Base + Column;
               Cb_Index := Cb_Input_Base + Column;
               Cr_Index := Cr_Input_Base + Column;
               Output_Index := Output_Row_Base + Column * 3;
               YCbCr_Bytes_To_RGB (Y_Plane (Y_Index), Cb_Plane (Cb_Index), Cr_Plane (Cr_Index), R, G, B);
               Output.Storage (Output_Index) := B;
               Output.Storage (Output_Index + 1) := G;
               Output.Storage (Output_Index + 2) := R;
            end loop;
         when Images.RGBA_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Y_Index := Y_Input_Base + Column;
               Cb_Index := Cb_Input_Base + Column;
               Cr_Index := Cr_Input_Base + Column;
               Output_Index := Output_Row_Base + Column * 4;
               YCbCr_Bytes_To_RGB (Y_Plane (Y_Index), Cb_Plane (Cb_Index), Cr_Plane (Cr_Index), R, G, B);
               Output.Storage (Output_Index) := R;
               Output.Storage (Output_Index + 1) := G;
               Output.Storage (Output_Index + 2) := B;
               Output.Storage (Output_Index + 3) := Alpha;
            end loop;
         when Images.BGRA_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Y_Index := Y_Input_Base + Column;
               Cb_Index := Cb_Input_Base + Column;
               Cr_Index := Cr_Input_Base + Column;
               Output_Index := Output_Row_Base + Column * 4;
               YCbCr_Bytes_To_RGB (Y_Plane (Y_Index), Cb_Plane (Cb_Index), Cr_Plane (Cr_Index), R, G, B);
               Output.Storage (Output_Index) := B;
               Output.Storage (Output_Index + 1) := G;
               Output.Storage (Output_Index + 2) := R;
               Output.Storage (Output_Index + 3) := Alpha;
            end loop;
         when others =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Y_Index := Y_Input_Base + Column;
               Cb_Index := Cb_Input_Base + Column;
               Cr_Index := Cr_Input_Base + Column;
               Write_YCbCr
                 (Output,
                  Column,
                  Row,
                  Y_Plane (Y_Index),
                  Cb_Plane (Cb_Index),
                  Cr_Plane (Cr_Index),
                  Alpha);
            end loop;
      end case;

      Written := Pixels;
   exception
      when Constraint_Error =>
         Written := 0;
   end Write_YCbCr_Row;

   procedure Write_RGB
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      R : Byte;
      G : Byte;
      B : Byte;
      Alpha : Byte := Byte'Last) is
   begin
      Write_RGB_Channels (Output, Column, Row, R, G, B, Alpha);
   end Write_RGB;

   procedure Write_RGB_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      R_Plane : Streams.Byte_Array;
      G_Plane : Streams.Byte_Array;
      B_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Alpha : Byte := Byte'Last;
      Written : out Natural)
   is
      Descriptor : constant Images.Image_Descriptor := Output.Descriptor;
      Output_Row_Base : constant Positive :=
        Output.Storage'First + Natural (Row_Stride (Row) * Descriptor.Stride);
      R_Input_Base : constant Positive := R_Plane'First + Input_Offset;
      G_Input_Base : constant Positive := G_Plane'First + Input_Offset;
      B_Input_Base : constant Positive := B_Plane'First + Input_Offset;
      Output_Index : Positive;
      R_Index : Positive;
      G_Index : Positive;
      B_Index : Positive;
      YCbCr : YCbCr_Sample;
   begin
      Written := 0;
      if Pixels = 0
        or else Row >= Natural (Descriptor.Height)
        or else Pixels > Natural (Descriptor.Width)
        or else Input_Offset + Pixels > Natural (R_Plane'Length)
        or else Input_Offset + Pixels > Natural (G_Plane'Length)
        or else Input_Offset + Pixels > Natural (B_Plane'Length)
      then
         return;
      end if;

      case Descriptor.Format is
         when Images.RGB_24 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               R_Index := R_Input_Base + Column;
               G_Index := G_Input_Base + Column;
               B_Index := B_Input_Base + Column;
               Output_Index := Output_Row_Base + Column * 3;
               Output.Storage (Output_Index) := R_Plane (R_Index);
               Output.Storage (Output_Index + 1) := G_Plane (G_Index);
               Output.Storage (Output_Index + 2) := B_Plane (B_Index);
            end loop;
         when Images.BGR_24 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               R_Index := R_Input_Base + Column;
               G_Index := G_Input_Base + Column;
               B_Index := B_Input_Base + Column;
               Output_Index := Output_Row_Base + Column * 3;
               Output.Storage (Output_Index) := B_Plane (B_Index);
               Output.Storage (Output_Index + 1) := G_Plane (G_Index);
               Output.Storage (Output_Index + 2) := R_Plane (R_Index);
            end loop;
         when Images.RGBA_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               R_Index := R_Input_Base + Column;
               G_Index := G_Input_Base + Column;
               B_Index := B_Input_Base + Column;
               Output_Index := Output_Row_Base + Column * 4;
               Output.Storage (Output_Index) := R_Plane (R_Index);
               Output.Storage (Output_Index + 1) := G_Plane (G_Index);
               Output.Storage (Output_Index + 2) := B_Plane (B_Index);
               Output.Storage (Output_Index + 3) := Alpha;
            end loop;
         when Images.BGRA_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               R_Index := R_Input_Base + Column;
               G_Index := G_Input_Base + Column;
               B_Index := B_Input_Base + Column;
               Output_Index := Output_Row_Base + Column * 4;
               Output.Storage (Output_Index) := B_Plane (B_Index);
               Output.Storage (Output_Index + 1) := G_Plane (G_Index);
               Output.Storage (Output_Index + 2) := R_Plane (R_Index);
               Output.Storage (Output_Index + 3) := Alpha;
            end loop;
         when Images.CMYK_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               R_Index := R_Input_Base + Column;
               G_Index := G_Input_Base + Column;
               B_Index := B_Input_Base + Column;
               Output_Index := Output_Row_Base + Column * 4;
               Output.Storage (Output_Index) := Byte'Last - R_Plane (R_Index);
               Output.Storage (Output_Index + 1) := Byte'Last - G_Plane (G_Index);
               Output.Storage (Output_Index + 2) := Byte'Last - B_Plane (B_Index);
               Output.Storage (Output_Index + 3) := 0;
            end loop;
         when Images.YCCK_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               R_Index := R_Input_Base + Column;
               G_Index := G_Input_Base + Column;
               B_Index := B_Input_Base + Column;
               Output_Index := Output_Row_Base + Column * 4;
               YCbCr :=
                 Convert_RGB_To_YCbCr
                   ((R => R_Plane (R_Index), G => G_Plane (G_Index), B => B_Plane (B_Index)));
               Output.Storage (Output_Index) := YCbCr.Y;
               Output.Storage (Output_Index + 1) := YCbCr.Cb;
               Output.Storage (Output_Index + 2) := YCbCr.Cr;
               Output.Storage (Output_Index + 3) := 0;
            end loop;
         when others =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               R_Index := R_Input_Base + Column;
               G_Index := G_Input_Base + Column;
               B_Index := B_Input_Base + Column;
               Write_RGB_Channels
                 (Output,
                  Column,
                  Row,
                  R_Plane (R_Index),
                  G_Plane (G_Index),
                  B_Plane (B_Index),
                  Alpha);
            end loop;
      end case;

      Written := Pixels;
   exception
      when Constraint_Error =>
         Written := 0;
   end Write_RGB_Row;

   function Subtractive_Channel (Ink : Byte; Black : Byte) return Byte is
      Sum : constant Natural := Natural (Ink) + Natural (Black);
   begin
      if Sum >= Natural (Byte'Last) then
         return 0;
      else
         return Byte (Natural (Byte'Last) - Sum);
      end if;
   end Subtractive_Channel;

   procedure Write_CMYK
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      C : Byte;
      M : Byte;
      Y : Byte;
      K : Byte;
      Alpha : Byte := Byte'Last)
   is
      R : constant Byte := Subtractive_Channel (C, K);
      G : constant Byte := Subtractive_Channel (M, K);
      B : constant Byte := Subtractive_Channel (Y, K);
      Descriptor : constant Images.Image_Descriptor := Output.Descriptor;
      Base : constant Positive :=
        Output.Storage'First
        + Natural (Row_Stride (Row) * Descriptor.Stride)
        + Natural (Byte_Count (Column) * Images.Bytes_Per_Pixel (Descriptor.Format));
   begin
      case Descriptor.Format is
         when Images.CMYK_32 =>
            Output.Storage (Base) := C;
            Output.Storage (Base + 1) := M;
            Output.Storage (Base + 2) := Y;
            Output.Storage (Base + 3) := K;
         when Images.YCCK_32 =>
            declare
               YCbCr : constant YCbCr_Sample := Convert_RGB_To_YCbCr ((R => R, G => G, B => B));
            begin
               Output.Storage (Base) := YCbCr.Y;
               Output.Storage (Base + 1) := YCbCr.Cb;
               Output.Storage (Base + 2) := YCbCr.Cr;
               Output.Storage (Base + 3) := K;
            end;
         when others =>
            Write_RGB_Channels (Output, Column, Row, R, G, B, Alpha);
      end case;
   end Write_CMYK;

   procedure Write_CMYK_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      C_Plane : Streams.Byte_Array;
      M_Plane : Streams.Byte_Array;
      Y_Plane : Streams.Byte_Array;
      K_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Alpha : Byte := Byte'Last;
      Written : out Natural)
   is
      Descriptor : constant Images.Image_Descriptor := Output.Descriptor;
      Output_Row_Base : constant Positive :=
        Output.Storage'First + Natural (Row_Stride (Row) * Descriptor.Stride);
      C_Input_Base : constant Positive := C_Plane'First + Input_Offset;
      M_Input_Base : constant Positive := M_Plane'First + Input_Offset;
      Y_Input_Base : constant Positive := Y_Plane'First + Input_Offset;
      K_Input_Base : constant Positive := K_Plane'First + Input_Offset;
      Output_Index : Positive;
      C_Index : Positive;
      M_Index : Positive;
      Y_Index : Positive;
      K_Index : Positive;
      C : Byte;
      M : Byte;
      Y : Byte;
      K : Byte;
   begin
      Written := 0;
      if Pixels = 0
        or else Row >= Natural (Descriptor.Height)
        or else Pixels > Natural (Descriptor.Width)
        or else Input_Offset + Pixels > Natural (C_Plane'Length)
        or else Input_Offset + Pixels > Natural (M_Plane'Length)
        or else Input_Offset + Pixels > Natural (Y_Plane'Length)
        or else Input_Offset + Pixels > Natural (K_Plane'Length)
      then
         return;
      end if;

      case Descriptor.Format is
         when Images.CMYK_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Output_Index := Output_Row_Base + Column * 4;
               Output.Storage (Output_Index) := C_Plane (C_Input_Base + Column);
               Output.Storage (Output_Index + 1) := M_Plane (M_Input_Base + Column);
               Output.Storage (Output_Index + 2) := Y_Plane (Y_Input_Base + Column);
               Output.Storage (Output_Index + 3) := K_Plane (K_Input_Base + Column);
            end loop;
         when others =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               C_Index := C_Input_Base + Column;
               M_Index := M_Input_Base + Column;
               Y_Index := Y_Input_Base + Column;
               K_Index := K_Input_Base + Column;
               C := C_Plane (C_Index);
               M := M_Plane (M_Index);
               Y := Y_Plane (Y_Index);
               K := K_Plane (K_Index);
               Write_CMYK (Output, Column, Row, C, M, Y, K, Alpha);
            end loop;
      end case;

      Written := Pixels;
   exception
      when Constraint_Error =>
         Written := 0;
   end Write_CMYK_Row;

   procedure Write_YCCK
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      Y : Byte;
      Cb : Byte;
      Cr : Byte;
      K : Byte;
      Alpha : Byte := Byte'Last)
   is
      Y_Int : constant Integer := Integer (Y);
      Cb_Delta : constant Integer := Integer (Cb) - 128;
      Cr_Delta : constant Integer := Integer (Cr) - 128;
      R : constant Byte := Clamp (Y_Int + Rounded_Scaled (91_881 * Cr_Delta));
      G : constant Byte := Clamp (Y_Int - Rounded_Scaled (22_554 * Cb_Delta + 46_802 * Cr_Delta));
      B : constant Byte := Clamp (Y_Int + Rounded_Scaled (116_130 * Cb_Delta));
      Descriptor : constant Images.Image_Descriptor := Output.Descriptor;
      Base : constant Positive :=
        Output.Storage'First
        + Natural (Row_Stride (Row) * Descriptor.Stride)
        + Natural (Byte_Count (Column) * Images.Bytes_Per_Pixel (Descriptor.Format));
   begin
      if Descriptor.Format = Images.YCCK_32 then
         Output.Storage (Base) := Y;
         Output.Storage (Base + 1) := Cb;
         Output.Storage (Base + 2) := Cr;
         Output.Storage (Base + 3) := K;
      else
         Write_CMYK
           (Output,
            Column,
            Row,
            Byte'Last - R,
            Byte'Last - G,
            Byte'Last - B,
            K,
            Alpha);
      end if;
   end Write_YCCK;

   procedure Write_YCCK_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      Y_Plane : Streams.Byte_Array;
      Cb_Plane : Streams.Byte_Array;
      Cr_Plane : Streams.Byte_Array;
      K_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Alpha : Byte := Byte'Last;
      Written : out Natural)
   is
      Descriptor : constant Images.Image_Descriptor := Output.Descriptor;
      Output_Row_Base : constant Positive :=
        Output.Storage'First + Natural (Row_Stride (Row) * Descriptor.Stride);
      Y_Input_Base : constant Positive := Y_Plane'First + Input_Offset;
      Cb_Input_Base : constant Positive := Cb_Plane'First + Input_Offset;
      Cr_Input_Base : constant Positive := Cr_Plane'First + Input_Offset;
      K_Input_Base : constant Positive := K_Plane'First + Input_Offset;
      Output_Index : Positive;
      Y_Index : Positive;
      Cb_Index : Positive;
      Cr_Index : Positive;
      K_Index : Positive;
      Y : Byte;
      Cb : Byte;
      Cr : Byte;
      K : Byte;
   begin
      Written := 0;
      if Pixels = 0
        or else Row >= Natural (Descriptor.Height)
        or else Pixels > Natural (Descriptor.Width)
        or else Input_Offset + Pixels > Natural (Y_Plane'Length)
        or else Input_Offset + Pixels > Natural (Cb_Plane'Length)
        or else Input_Offset + Pixels > Natural (Cr_Plane'Length)
        or else Input_Offset + Pixels > Natural (K_Plane'Length)
      then
         return;
      end if;

      case Descriptor.Format is
         when Images.YCCK_32 =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Output_Index := Output_Row_Base + Column * 4;
               Output.Storage (Output_Index) := Y_Plane (Y_Input_Base + Column);
               Output.Storage (Output_Index + 1) := Cb_Plane (Cb_Input_Base + Column);
               Output.Storage (Output_Index + 2) := Cr_Plane (Cr_Input_Base + Column);
               Output.Storage (Output_Index + 3) := K_Plane (K_Input_Base + Column);
            end loop;
         when others =>
            for Column in 0 .. Pixels - 1 loop
               pragma Loop_Optimize (Vector);
               Y_Index := Y_Input_Base + Column;
               Cb_Index := Cb_Input_Base + Column;
               Cr_Index := Cr_Input_Base + Column;
               K_Index := K_Input_Base + Column;
               Y := Y_Plane (Y_Index);
               Cb := Cb_Plane (Cb_Index);
               Cr := Cr_Plane (Cr_Index);
               K := K_Plane (K_Index);
               Write_YCCK (Output, Column, Row, Y, Cb, Cr, K, Alpha);
            end loop;
      end case;

      Written := Pixels;
   exception
      when Constraint_Error =>
         Written := 0;
   end Write_YCCK_Row;
end Jpeglib.Internal.Colors;
