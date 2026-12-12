package body Jpeglib.Internal.Upsampling is

   function Geometry
     (Frame : Frames.Frame;
      Component : Component_Index;
      Requested : Method) return Component_Geometry
   is
      Item : constant Frames.Frame_Component := Frames.Component (Frame, Component);
      Result : Component_Geometry :=
        (Plane_Width => Positive'Max (1, Natural (Item.Component_Width)),
         Plane_Height => Positive'Max (1, Natural (Item.Component_Height)),
         Horizontal_Sampling => Positive (Item.Horizontal_Sampling),
         Vertical_Sampling => Positive (Item.Vertical_Sampling),
         Maximum_Horizontal => Positive (Frames.Maximum_Horizontal_Sampling (Frame)),
         Maximum_Vertical => Positive (Frames.Maximum_Vertical_Sampling (Frame)),
         Filter => Replicate_Samples);
      Same_Width : constant Boolean := Result.Maximum_Horizontal = Result.Horizontal_Sampling;
      Same_Height : constant Boolean := Result.Maximum_Vertical = Result.Vertical_Sampling;
      Half_Width : constant Boolean := Result.Maximum_Horizontal = 2 * Result.Horizontal_Sampling;
      Half_Height : constant Boolean := Result.Maximum_Vertical = 2 * Result.Vertical_Sampling;
   begin
      if Same_Width and then Same_Height then
         Result.Filter := Copy;
      elsif Requested = Fancy then
         --  libjpeg filters a half-width component only when it is wider
         --  than two samples, and replicates a narrower one.
         if Half_Width and then Same_Height and then Result.Plane_Width > 2 then
            Result.Filter := Fancy_H2V1;
         elsif Half_Width and then Half_Height and then Result.Plane_Width > 2 then
            Result.Filter := Fancy_H2V2;
         elsif Same_Width and then Half_Height then
            Result.Filter := Fancy_H1V2;
         end if;
      end if;

      return Result;
   end Geometry;

   procedure Upsample_Row
     (Item : Component_Geometry;
      Plane : Streams.Byte_Array;
      Image_Row : Natural;
      Output : out Streams.Byte_Array)
   is
      Width : constant Positive := Item.Plane_Width;
      Last_Column : constant Natural := Width - 1;
      Last_Row : constant Natural := Item.Plane_Height - 1;
      Output_Length : constant Natural := Output'Length;

      --  The plane row nearest the picture row, and for the vertical
      --  filters the next nearest: the row above for an even picture row,
      --  below for an odd one, the edge row repeated past the plane's edge.
      Near_Row : Natural;
      Far_Row : Natural;

      function Sample (Row : Natural; Column : Natural) return Integer is
        (Integer (Plane (Plane'First + Row * Width + Column)))
      with Inline;

      function Column_Sum (Column : Natural) return Integer is
        (3 * Sample (Near_Row, Column) + Sample (Far_Row, Column))
      with Inline;

      procedure Put (Position : Natural; Value : Integer) with Inline is
      begin
         if Position < Output_Length then
            Output (Output'First + Position) := Byte (Value);
         end if;
      end Put;
   begin
      case Item.Filter is
         when Copy =>
            Near_Row := Natural'Min (Image_Row, Last_Row);
            for Column in 0 .. Output_Length - 1 loop
               Output (Output'First + Column) :=
                 Plane (Plane'First + Near_Row * Width + Natural'Min (Column, Last_Column));
            end loop;

         when Replicate_Samples =>
            Near_Row :=
              Natural'Min (Image_Row * Item.Vertical_Sampling / Item.Maximum_Vertical, Last_Row);
            for Column in 0 .. Output_Length - 1 loop
               Output (Output'First + Column) :=
                 Plane
                   (Plane'First + Near_Row * Width
                    + Natural'Min (Column * Item.Horizontal_Sampling / Item.Maximum_Horizontal, Last_Column));
            end loop;

         when Fancy_H2V1 =>
            --  jdsample.c h2v1_fancy_upsample.
            Near_Row := Natural'Min (Image_Row, Last_Row);
            for Column in 0 .. Natural'Min (Last_Column, (Output_Length - 1) / 2) loop
               declare
                  Here : constant Integer := 3 * Sample (Near_Row, Column);
               begin
                  Put (2 * Column, (Here + Sample (Near_Row, Natural'Max (Column, 1) - 1) + 1) / 4);
                  Put (2 * Column + 1, (Here + Sample (Near_Row, Natural'Min (Column + 1, Last_Column)) + 2) / 4);
               end;
            end loop;

         when Fancy_H2V2 =>
            --  jdsample.c h2v2_fancy_upsample: columns first, then rows.
            Near_Row := Natural'Min (Image_Row / 2, Last_Row);
            Far_Row :=
              (if Image_Row mod 2 = 0 then Natural'Max (Near_Row, 1) - 1 else Natural'Min (Near_Row + 1, Last_Row));
            for Column in 0 .. Natural'Min (Last_Column, (Output_Length - 1) / 2) loop
               declare
                  Here : constant Integer := 3 * Column_Sum (Column);
               begin
                  Put (2 * Column, (Here + Column_Sum (Natural'Max (Column, 1) - 1) + 8) / 16);
                  Put (2 * Column + 1, (Here + Column_Sum (Natural'Min (Column + 1, Last_Column)) + 7) / 16);
               end;
            end loop;

         when Fancy_H1V2 =>
            --  jdsample.c h1v2_fancy_upsample.
            Near_Row := Natural'Min (Image_Row / 2, Last_Row);
            Far_Row :=
              (if Image_Row mod 2 = 0 then Natural'Max (Near_Row, 1) - 1 else Natural'Min (Near_Row + 1, Last_Row));
            declare
               Bias : constant Integer := (if Image_Row mod 2 = 0 then 1 else 2);
            begin
               for Column in 0 .. Output_Length - 1 loop
                  Output (Output'First + Column) :=
                    Byte ((Column_Sum (Natural'Min (Column, Last_Column)) + Bias) / 4);
               end loop;
            end;
      end case;
   end Upsample_Row;
end Jpeglib.Internal.Upsampling;
