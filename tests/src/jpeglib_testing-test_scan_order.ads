with AUnit.Test_Cases;

--  Sequential frames whose scans code the components in another order or grouping than the frame header
--  (T.81 B.2.3, A.2): they decode to the coefficients and pixels of the same image coded in frame order.
--  Also the Ah = 0 rule of lossless scans (T.81 Table B.3).
package Jpeglib_Testing.Test_Scan_Order is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Scan_Order;
