with AUnit.Test_Cases;

--  The stack a decode needs: every image and coefficient fixture, and every JPEG 2000 fixture, decodes in a
--  task with a small fixed stack. Large records (frame headers, table sets, scan state, codestream headers)
--  live on the heap or are passed by reference, so a caller's task needs no large stack. With the
--  environment variable JPEGLIB_STACK_PROBE set, each case runs once in a 4 MiB stack instead; built with the
--  binder switch -u, the run time then reports each case's peak stack use.
package Jpeglib_Testing.Test_Stack_Budget is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Stack_Budget;
