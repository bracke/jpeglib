--  @summary
--  The library's semantic version.
package Jpeglib.Version is
   pragma Pure;

   --  The major version number.
   Major : constant Natural := 0;
   --  The minor version number.
   Minor : constant Natural := 1;
   --  The patch version number.
   Patch : constant Natural := 0;
   --  The pre-release identifier.
   Pre_Release : constant String := "dev";
   --  The full semantic version, Major.Minor.Patch[-Pre_Release].
   Semantic_Version : constant String := "0.1.0-dev";

   --  The library's version.
   --  @return Semantic_Version.
   function Current return String;
end Jpeglib.Version;
