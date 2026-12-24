with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Exceptions;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with Ada.Unchecked_Deallocation;
with Interfaces;
with AUnit.Assertions;
with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.JBIG2;
with Jpeglib.JPEG2000;
with Jpeglib.Results;
with Jpeglib.Streams;
with Jpeglib_Testing.Fixtures;
with Jpeglib_Testing.JBIG2_Cases;
with Jpeglib_Testing.JBIG2_Encoder;
with Project_Tools.Files;
with System;

package body Jpeglib_Testing.Test_Stack_Budget is
   use AUnit.Assertions;
   use Ada.Strings.Unbounded;

   package F renames Jpeglib_Testing.Fixtures;
   package J renames Jpeglib.JPEG2000;
   package JD renames Jpeglib.Decoding;
   package JE renames Jpeglib.Encoding;
   package Img renames Jpeglib.Images;
   use type Jpeglib.Errors.Error_Code;
   use type Img.Pixel_Format;
   use type JE.Encoding_Mode;
   use type JE.Progressive_Script;
   use type Jpeglib.Component_Index;
   use type Jpeglib.Row_Stride;
   use type Jpeglib.Byte_Count;
   use type Jpeglib.Sample_Precision;

   --  The stack every case must decode in.
   Budget_KiB : constant := 64;

   type Bytes_Access is access all Jpeglib.Streams.Byte_Array;
   procedure Free is new Ada.Unchecked_Deallocation (Jpeglib.Streams.Byte_Array, Bytes_Access);
   type Samples_Access is access J.Sample_Array;
   procedure Free is new Ada.Unchecked_Deallocation (J.Sample_Array, Samples_Access);
   type Info_Access is access J.Header_Info;
   procedure Free is new Ada.Unchecked_Deallocation (J.Header_Info, Info_Access);
   type Wide_Samples_Access is access J.Wide_Sample_Array;
   procedure Free is new Ada.Unchecked_Deallocation (J.Wide_Sample_Array, Wide_Samples_Access);

   --  The case a worker task runs, set before the task starts; every input is on the heap.
   Current : Positive := 1;
   Current_Data : Bytes_Access;
   --  The JBIG2 globals of the current case.
   Current_Globals : Bytes_Access;
   --  The JPEG 2000 resolution levels to discard.
   Current_Reduce : Natural := 0;
   --  The pixels, descriptor and options of the current encode.
   Current_Pixels : Bytes_Access;
   Current_Descriptor : Img.Image_Descriptor;
   Current_Encode : JE.Options;
   --  The components of the current raw encode, and their precision.
   Current_Raw_Count : Jpeglib.Component_Index := 1;
   Current_Raw : array (Jpeglib.Component_Index range 1 .. 4) of Bytes_Access;
   Current_Precision : Jpeglib.Sample_Precision := 8;
   --  The bytes a sample of the current raw decode takes.
   Current_Sample_Bytes : Positive := 1;
   --  The component sizes of the current raw decode.
   Current_Widths, Current_Heights : array (Jpeglib.Component_Index range 1 .. 4) of Natural := [others => 0];

   --  The side of the encoded test images.
   Side : constant := 16;

   type Work is access procedure (Passed : out Boolean; Message : out Unbounded_String);

   procedure Image_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Item : F.Image_Fixture renames F.Image_Fixtures (Current);
      Check : constant F.Decode_Check := F.Decode_Image_File (F.Path_For (F.Project_Root, Item.Id), Item);
   begin
      Passed := Check.Passed;
      Message := Check.Message;
   end Image_Case;

   procedure Coefficient_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Item : F.Fixture renames F.Coefficient_Fixtures (Current);
      Check : constant F.Decode_Check := F.Decode_File (F.Path_For (F.Project_Root, Item.Id), Item);
   begin
      Passed := Check.Passed;
      Message := Check.Message;
   end Coefficient_Case;

   --  The header lives on the heap: it is the caller's record, not the decoder's working storage.
   procedure JPEG2000_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Info : Info_Access := new J.Header_Info;
      Samples : Samples_Access;
      Result : Jpeglib.Results.Result;
   begin
      J.Read_Header (Current_Data.all, (others => <>), Info.all, Result);
      if Jpeglib.Results.Succeeded (Result) then
         Samples := new J.Sample_Array (1 .. J.Sample_Index (J.Required_Length (Info.all)));
         J.Decode (Current_Data.all, (others => <>), Samples.all, Info.all, Result);
         Free (Samples);
      end if;
      Passed := Jpeglib.Results.Succeeded (Result);
      Message := To_Unbounded_String (Result.First_Error.Code'Image);
      Free (Info);
   end JPEG2000_Case;

   --  Raw component sizes to try for a frame of Width x Height: full size, then the later components at half
   --  size in both directions (4:2:0) or across only (4:2:2).
   type Layout is (Full_Size, Half_Both, Half_Across);

   function Half (Value : Natural) return Natural is ((Value + 1) / 2);

   --  Decodes Current_Data with Decode_Raw_Components into views of Current_Widths x Current_Heights.
   procedure Decode_Raw
     (Count : Jpeglib.Component_Index; Precision_Bytes : Positive; Result : out Jpeglib.Results.Result)
   is
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Views : JD.Raw_Component_View_Array (1 .. Count);
   begin
      for Index in Views'Range loop
         Views (Index) :=
           (Width => Current_Widths (Index), Height => Current_Heights (Index),
            Stride => Jpeglib.Row_Stride (Current_Widths (Index) * Precision_Bytes),
            Accessible_Bytes => Jpeglib.Byte_Count (Current_Widths (Index) * Current_Heights (Index) * Precision_Bytes),
            Storage => new Jpeglib.Streams.Byte_Array (1 .. Current_Widths (Index) * Current_Heights (Index)
                                                          * Precision_Bytes));
      end loop;
      Jpeglib.Streams.Open (Source, Jpeglib.Streams.Const_Byte_Array_Access (Current_Data));
      JD.Initialize (Decoder, Source'Access);
      Result := JD.Decode_Raw_Components (Decoder, Views);
      for View of Views loop
         declare
            Storage : Bytes_Access := Bytes_Access (View.Storage);
         begin
            Free (Storage);
         end;
      end loop;
   end Decode_Raw;

   procedure Raw_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Result : Jpeglib.Results.Result;
   begin
      Decode_Raw (Current_Raw_Count, Current_Sample_Bytes, Result);
      Passed := Jpeglib.Results.Succeeded (Result);
      Message := To_Unbounded_String (Result.First_Error.Code'Image);
   end Raw_Case;

   --  Reads Current_Data's header and sets Current_Raw_Count, Current_Sample_Bytes,
   --  Current_Widths and Current_Heights to the layout Decode_Raw_Components accepts.
   procedure Find_Raw_Layout is
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Result : Jpeglib.Results.Result;
      Info : JD.Image_Info;
   begin
      Jpeglib.Streams.Open (Source, Jpeglib.Streams.Const_Byte_Array_Access (Current_Data));
      JD.Initialize (Decoder, Source'Access);
      Result := JD.Read_Header (Decoder);
      Assert (Jpeglib.Results.Succeeded (Result), "header: " & Result.First_Error.Code'Image);
      Info := JD.Header (Decoder);
      Current_Raw_Count := Jpeglib.Component_Index (Info.Components);
      Current_Sample_Bytes := (if Info.Precision <= 8 then 1 else 2);
      for Kind in Layout loop
         for Index in 1 .. Current_Raw_Count loop
            Current_Widths (Index) := Natural (Info.Width);
            Current_Heights (Index) := Natural (Info.Height);
            if Index > 1 then
               case Kind is
                  when Full_Size =>
                     null;
                  when Half_Both =>
                     Current_Widths (Index) := Half (Natural (Info.Width));
                     Current_Heights (Index) := Half (Natural (Info.Height));
                  when Half_Across =>
                     Current_Widths (Index) := Half (Natural (Info.Width));
               end case;
            end if;
         end loop;
         Decode_Raw (Current_Raw_Count, Current_Sample_Bytes, Result);
         exit when Result.First_Error.Code /= Jpeglib.Errors.Output_Limit_Exceeded;
      end loop;
      Assert (Jpeglib.Results.Succeeded (Result), "no raw layout decodes: " & Result.First_Error.Code'Image);
   end Find_Raw_Layout;

   --  Reads the header with Read_Reduced_Header at Current_Reduce and decodes with Decode_Wide.
   procedure JPEG2000_Wide_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Info : Info_Access := new J.Header_Info;
      Samples : Wide_Samples_Access;
      Result : Jpeglib.Results.Result;
      Opts : constant J.Options := (Reduce => Current_Reduce, others => <>);
   begin
      J.Read_Reduced_Header (Current_Data.all, Opts, Info.all, Result);
      if Jpeglib.Results.Succeeded (Result) then
         Samples := new J.Wide_Sample_Array (1 .. J.Sample_Index (J.Required_Length (Info.all)));
         J.Decode_Wide (Current_Data.all, Opts, Samples.all, Info.all, Result);
         Free (Samples);
      end if;
      Passed := Jpeglib.Results.Succeeded (Result);
      Message := To_Unbounded_String (Result.First_Error.Code'Image);
      Free (Info);
   end JPEG2000_Wide_Case;

   --  Working_Bytes_Needed, then Copy_ICC_Profile into a 1 MiB buffer on the heap. A file without a
   --  restricted or any ICC profile fails the copy, which passes: the stack it used is still measured.
   procedure JPEG2000_Needs_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Bytes : Jpeglib.Byte_Count;
      Length : Jpeglib.Byte_Count;
      Profile : Bytes_Access := new Jpeglib.Streams.Byte_Array (1 .. 1_048_576);
      Result : Jpeglib.Results.Result;
   begin
      J.Working_Bytes_Needed (Current_Data.all, (others => <>), Bytes, Result);
      Passed := Jpeglib.Results.Succeeded (Result) and then Bytes > 0;
      Message := To_Unbounded_String (Result.First_Error.Code'Image & Bytes'Image & " bytes");
      J.Copy_ICC_Profile (Current_Data.all, (others => <>), Profile.all, Length, Result);
      Free (Profile);
   end JPEG2000_Needs_Case;

   --  A sink that reads every tile's first sample.
   Tiles_Seen : Natural := 0;
   procedure Take_Tile (View : J.Tile_View; Continue : out Boolean) is
      use type Interfaces.Integer_32;
   begin
      if J.Sample (View, 1, J.First_X (View, 1), J.First_Y (View, 1)) /= Interfaces.Integer_32'First then
         Tiles_Seen := Tiles_Seen + 1;
      end if;
      Continue := True;
   end Take_Tile;

   procedure JPEG2000_Tiles_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Info : Info_Access := new J.Header_Info;
      Result : Jpeglib.Results.Result;
   begin
      Tiles_Seen := 0;
      J.Decode_Tiles (Current_Data.all, (others => <>), Info.all, Take_Tile'Access, Result);
      Passed := Jpeglib.Results.Succeeded (Result) and then Tiles_Seen > 0;
      Message := To_Unbounded_String (Result.First_Error.Code'Image & Tiles_Seen'Image & " tiles");
      Free (Info);
   end JPEG2000_Tiles_Case;

   procedure JBIG2_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Info : Jpeglib.JBIG2.Page_Info;
      Result : Jpeglib.Results.Result;
      Height : Natural;
      Output : Bytes_Access;
   begin
      Jpeglib.JBIG2.Read_Page_Info (Current_Data.all, Current_Globals.all, (others => <>), Info, Result);
      if Jpeglib.Results.Succeeded (Result) then
         Output := new Jpeglib.Streams.Byte_Array (1 .. Natural (Jpeglib.JBIG2.Required_Length (Info)));
         Jpeglib.JBIG2.Decode
           (Current_Data.all, Current_Globals.all, (others => <>), Info, Output.all, Height, Result);
         Free (Output);
      end if;
      Passed := Jpeglib.Results.Succeeded (Result);
      Message := To_Unbounded_String (Result.First_Error.Code'Image);
   end JBIG2_Case;

   --  Encodes Current_Pixels with Current_Encode. A mode and script combination the encoder does not
   --  implement fails with Unsupported_Feature before it writes anything, which passes too: the stack it
   --  used is still measured.
   procedure Encode_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Output : Bytes_Access := new Jpeglib.Streams.Byte_Array (1 .. 262_144);
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Coder : JE.Encoder;
      Result : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Target, Jpeglib.Streams.Byte_Array_Access (Output));
      JE.Initialize (Coder, Target'Access, Current_Encode);
      Result :=
        JE.Encode_Image
          (Coder,
           (Descriptor => Current_Descriptor, Storage => Jpeglib.Streams.Const_Byte_Array_Access (Current_Pixels)));
      Free (Output);
      Passed :=
        Jpeglib.Results.Succeeded (Result) or else Result.First_Error.Code = Jpeglib.Errors.Unsupported_Feature;
      Message := To_Unbounded_String (Result.First_Error.Code'Image);
   end Encode_Case;

   --  Encodes Current_Raw (1 .. Current_Raw_Count) with Encode_Raw_Lossless at Current_Precision.
   procedure Raw_Encode_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Output : Bytes_Access := new Jpeglib.Streams.Byte_Array (1 .. 262_144);
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Coder : JE.Encoder;
      Result : Jpeglib.Results.Result;
      Views : JE.Raw_Component_View_Array (1 .. Current_Raw_Count);
   begin
      for Index in Views'Range loop
         Views (Index) :=
           (Width => Side, Height => Side, Stride => 2 * Side, Accessible_Bytes => 2 * Side * Side,
            Storage => Jpeglib.Streams.Byte_Array_Access (Current_Raw (Index)));
      end loop;
      Jpeglib.Streams.Open (Target, Jpeglib.Streams.Byte_Array_Access (Output));
      JE.Initialize (Coder, Target'Access, Current_Encode);
      Result := JE.Encode_Raw_Lossless (Coder, Views, Current_Precision);
      Free (Output);
      Passed := Jpeglib.Results.Succeeded (Result);
      Message := To_Unbounded_String (Result.First_Error.Code'Image);
   end Raw_Encode_Case;

   --  Each case runs in a task with a stack far larger than the budget. Before the case runs, Paint fills a
   --  Painted_KiB area below the task's starting stack pointer with a pattern and gives back its address;
   --  afterwards Untouched counts, through that address, the words the case left alone, from the deep end.
   --  Untouched has a small frame on purpose: a large one would be probed when entered (stack-clash protection
   --  writes a word in every page of it on some targets, such as macOS on Apple silicon), which would overwrite
   --  the pattern it is about to read. The case never runs out of stack: an overflow that hits inside the
   --  allocator or the run time can leave a lock held and hang the test.
   Worker_KiB : constant := 1_024;
   Painted_KiB : constant := 512;
   Pattern : constant Interfaces.Unsigned_32 := 16#5EED_C0DE#;
   type Words is array (1 .. Painted_KiB * 256) of Interfaces.Unsigned_32;
   use type Interfaces.Unsigned_32;

   procedure Paint (Where : out System.Address) with No_Inline;
   procedure Paint (Where : out System.Address) is
      Area : Words with Volatile;
   begin
      for Word of Area loop
         Word := Pattern;
      end loop;
      Where := Area'Address;
   end Paint;

   --  The pattern words at Where, counted from the lowest address (the stack grows towards it) up to the first
   --  word the case wrote. Where lies below the caller's frame, in stack the case has given back.
   function Untouched (Where : System.Address) return Natural with No_Inline;
   function Untouched (Where : System.Address) return Natural is
      Area : constant Words with Import, Volatile, Address => Where;
      Count : Natural := 0;
   begin
      for Word of Area loop
         exit when Word /= Pattern;
         Count := Count + 1;
      end loop;
      return Count;
   end Untouched;

   --  Runs Action in a worker task; Used_KiB is the stack it used, rounded up. False when the case failed.
   function Measure (Action : not null Work; Message : out Unbounded_String; Used_KiB : out Natural)
     return Boolean
   is
      Passed : Boolean := False;
      Raised : Boolean := False;
      Left : Natural := 0;
   begin
      Message := Null_Unbounded_String;
      declare
         task Worker with Storage_Size => Worker_KiB * 1_024;
         task body Worker is
            Where : System.Address;
         begin
            Paint (Where);
            begin
               Action (Passed, Message);
            exception
               when Error : others =>
                  Raised := True;
                  Message := To_Unbounded_String (Ada.Exceptions.Exception_Information (Error));
            end;
            Left := Untouched (Where);
         end Worker;
      begin
         null;
      end;
      Used_KiB := ((Words'Length - Left) * 4 + 1_023) / 1_024;
      return Passed and then not Raised;
   end Measure;

   --  Asserts the case succeeds within Budget_KiB of stack; with JPEGLIB_STACK_PROBE set, also prints its use.
   procedure Check (Label : String; Action : not null Work) is
      Message : Unbounded_String;
      Used_KiB : Natural;
      Passed : constant Boolean := Measure (Action, Message, Used_KiB);
      Use_Text : constant String :=
        (if Used_KiB >= Painted_KiB then "at least" & Painted_KiB'Image else "about" & Used_KiB'Image) & " KiB";
   begin
      if Ada.Environment_Variables.Exists ("JPEGLIB_STACK_PROBE") then
         Ada.Text_IO.Put_Line ("stack case: " & Label & " " & Use_Text
                               & (if Passed then "" else ", failed: " & To_String (Message)));
      end if;
      Assert (Passed, Label & " failed: " & To_String (Message));
      Assert (Used_KiB <= Budget_KiB,
              Label & " needs " & Use_Text & " of stack, more than the" & Budget_KiB'Image & " KiB budget");
   end Check;

   procedure JPEG_Images (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Index in F.Image_Fixtures'Range loop
         Current := Index;
         Check (F.Name_Of (F.Image_Fixtures (Index).Id), Image_Case'Access);
      end loop;
   end JPEG_Images;

   procedure JPEG_Coefficients (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Index in F.Coefficient_Fixtures'Range loop
         Current := Index;
         Check (F.Name_Of (F.Coefficient_Fixtures (Index).Id), Coefficient_Case'Access);
      end loop;
   end JPEG_Coefficients;

   --  Reads the file at Path into Current_Data.
   procedure Load (Path : String) is
      Text : constant String := Project_Tools.Files.Read_Raw_File (Path);
   begin
      Current_Data := new Jpeglib.Streams.Byte_Array (1 .. Text'Length);
      for K in Current_Data'Range loop
         Current_Data (K) := Jpeglib.Byte (Character'Pos (Text (Text'First + K - 1)));
      end loop;
   end Load;

   procedure JPEG_Raw_Components (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Index in F.Image_Fixtures'Range loop
         Load (F.Path_For (F.Project_Root, F.Image_Fixtures (Index).Id));
         Find_Raw_Layout;
         Check ("raw " & F.Name_Of (F.Image_Fixtures (Index).Id), Raw_Case'Access);
         Free (Current_Data);
      end loop;
   end JPEG_Raw_Components;

   procedure JBIG2_Pages (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      package Cases renames Jpeglib_Testing.JBIG2_Cases;
      package Enc renames Jpeglib_Testing.JBIG2_Encoder;
   begin
      for Item of Cases.All_Cases loop
         Current_Data := new Jpeglib.Streams.Byte_Array'(Enc.To_Array (Item.Data));
         Current_Globals := new Jpeglib.Streams.Byte_Array'(Enc.To_Array (Item.Globals));
         Check ("jbig2 " & To_String (Item.Name), JBIG2_Case'Access);
         Free (Current_Data);
         Free (Current_Globals);
      end loop;
   end JBIG2_Pages;

   --  Every encoding mode for grey, grey + alpha, RGB and CMYK input, without and (for DCT modes) with
   --  Huffman optimisation, and the progressive scripts of the sequential DCT modes.
   procedure JPEG_Encoders (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Formats : constant array (1 .. 4) of Img.Pixel_Format :=
        [Img.Gray_8, Img.Gray_Alpha_16, Img.RGB_24, Img.CMYK_32];
   begin
      for Format of Formats loop
         declare
            Pixel : constant Positive := Positive (Img.Bytes_Per_Pixel (Format));
         begin
            Current_Pixels := new Jpeglib.Streams.Byte_Array (1 .. Side * Side * Pixel);
            for K in Current_Pixels'Range loop
               Current_Pixels (K) := Jpeglib.Byte ((K * 37 + K / 7 * 11) mod 256);
            end loop;
            Current_Descriptor :=
              (Width => Side, Height => Side, Format => Format, Stride => Jpeglib.Row_Stride (Side * Pixel),
               Accessible_Bytes => Jpeglib.Byte_Count (Current_Pixels'Length));
            for Mode in JE.Encoding_Mode loop
               for Script in JE.Progressive_Script loop
                  for Optimize in Boolean loop
                     if (Script = JE.No_Progressive or else Mode in JE.Sequential_DCT | JE.Arithmetic_Sequential_DCT)
                       and then (not Optimize or else Mode in JE.Sequential_DCT .. JE.Hierarchical_Sequential_DCT)
                     then
                        Current_Encode := (Mode => Mode, Progressive => Script, Optimize_Huffman => Optimize,
                                           others => <>);
                        Check ("encode " & Format'Image & " " & Mode'Image & " " & Script'Image
                               & (if Optimize then " optimized" else ""),
                               Encode_Case'Access);
                     end if;
                  end loop;
               end loop;
            end loop;
            Free (Current_Pixels);
         end;
      end loop;
   end JPEG_Encoders;

   --  Encode_Raw_Lossless of one to four 12-bit components, Huffman and arithmetic.
   procedure JPEG_Raw_Encoder (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Index in Current_Raw'Range loop
         Current_Raw (Index) := new Jpeglib.Streams.Byte_Array (1 .. 2 * Side * Side);
         for K in 0 .. Side * Side - 1 loop
            declare
               Value : constant Natural := (K * 263 + Natural (Index) * 97) mod 4_096;
            begin
               Current_Raw (Index) (2 * K + 1) := Jpeglib.Byte (Value / 256);
               Current_Raw (Index) (2 * K + 2) := Jpeglib.Byte (Value mod 256);
            end;
         end loop;
      end loop;
      Current_Precision := 12;
      for Mode in JE.Encoding_Mode range JE.Lossless_Huffman .. JE.Arithmetic_Lossless loop
         for Count in Current_Raw'Range loop
            Current_Raw_Count := Count;
            Current_Encode := (Mode => Mode, others => <>);
            Check ("raw encode " & Mode'Image & Count'Image, Raw_Encode_Case'Access);
         end loop;
      end loop;
      for Item of Current_Raw loop
         Free (Item);
      end loop;
   end JPEG_Raw_Encoder;

   procedure JPEG2000_Files (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Directory : constant String := Project_Tools.Files.Join (F.Project_Root, "tests/fixtures/jpeg2000");
      Search : Ada.Directories.Search_Type;
      Entry_Item : Ada.Directories.Directory_Entry_Type;
   begin
      Ada.Directories.Start_Search
        (Search, Directory, "*.j*", [Ada.Directories.Ordinary_File => True, others => False]);
      while Ada.Directories.More_Entries (Search) loop
         Ada.Directories.Get_Next_Entry (Search, Entry_Item);
         declare
            Simple : constant String := Ada.Directories.Simple_Name (Entry_Item);
            Extension : constant String := Ada.Directories.Extension (Simple);
         begin
            if Extension = "jp2" or else Extension = "j2k" then
               declare
                  Text : constant String := Project_Tools.Files.Read_Raw_File (Ada.Directories.Full_Name (Entry_Item));
               begin
                  Current_Data := new Jpeglib.Streams.Byte_Array (1 .. Text'Length);
                  for K in Current_Data'Range loop
                     Current_Data (K) := Jpeglib.Byte (Character'Pos (Text (Text'First + K - 1)));
                  end loop;
               end;
               Check (Simple, JPEG2000_Case'Access);
               Check ("tiles " & Simple, JPEG2000_Tiles_Case'Access);
               Check ("working bytes " & Simple, JPEG2000_Needs_Case'Access);
               declare
                  Info : Info_Access := new J.Header_Info;
                  Result : Jpeglib.Results.Result;
               begin
                  --  Read_Reduced_Header refuses more levels than every tile-component has.
                  J.Read_Header (Current_Data.all, (others => <>), Info.all, Result);
                  Assert (Jpeglib.Results.Succeeded (Result), Simple & ": " & Result.First_Error.Code'Image);
                  for Reduce in 0 .. Natural'Min (2, Info.Levels) loop
                     Current_Reduce := Reduce;
                     Check ("wide reduce" & Reduce'Image & " " & Simple, JPEG2000_Wide_Case'Access);
                  end loop;
                  Free (Info);
               end;
               Free (Current_Data);
            end if;
         end;
      end loop;
      Ada.Directories.End_Search (Search);
   end JPEG2000_Files;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("stack budget");
   end Name;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, JPEG_Images'Access, "stack_budget.jpeg_images");
      Register_Routine (T, JPEG_Coefficients'Access, "stack_budget.jpeg_coefficients");
      Register_Routine (T, JPEG_Raw_Components'Access, "stack_budget.jpeg_raw_components");
      Register_Routine (T, JPEG_Encoders'Access, "stack_budget.jpeg_encoders");
      Register_Routine (T, JPEG_Raw_Encoder'Access, "stack_budget.jpeg_raw_encoder");
      Register_Routine (T, JBIG2_Pages'Access, "stack_budget.jbig2_pages");
      Register_Routine (T, JPEG2000_Files'Access, "stack_budget.jpeg2000_files");
   end Register_Tests;
end Jpeglib_Testing.Test_Stack_Budget;
