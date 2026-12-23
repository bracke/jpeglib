with Jpeglib.Internal.Markers;
with Jpeglib.Internal.Segments;
with Jpeglib.Results;

--  @summary
--  JPEG restart intervals (ITU-T T.81 B.2.4.4, DRI) and checking of the RST0 .. RST7 sequence.
package Jpeglib.Internal.Restarts is
   pragma Preelaborate;

   --  Restart bookkeeping for one scan.
   type Restart_State is private;

   --  A parsed DRI segment.
   --  @field Outcome Success, or why the segment could not be read.
   --  @field Interval MCUs per restart interval (0: restarts disabled); 0 on failure.
   type DRI_Result is record
      Outcome : Results.Result := Results.Success;
      Interval : Restart_Interval := 0;
   end record;

   --  Reads the two-byte restart interval of a DRI segment.
   --  @param Segment The DRI segment's payload; it must hold exactly two bytes.
   --  @return The interval, or a failure (Restart_Invalid_State if bytes remain, or the read error).
   function Read_DRI (Segment : in out Segments.Segment_Reader) return DRI_Result
     with SPARK_Mode => Off;
   --  Validates a DRI segment, discarding the interval.
   --  @param Segment The DRI segment's payload.
   --  @return The outcome of Read_DRI.
   function Parse_DRI (Segment : in out Segments.Segment_Reader) return Results.Result
     with SPARK_Mode => Off;
   --  Reads a DRI segment's interval, discarding the outcome.
   --  @param Segment The DRI segment's payload.
   --  @return The interval, or 0 if the segment is invalid.
   function Interval_From_DRI (Segment : in out Segments.Segment_Reader) return Restart_Interval
     with SPARK_Mode => Off;

   --  Starts a scan's restart bookkeeping, expecting RST0 next.
   --  @param State The state to initialise.
   --  @param Interval MCUs per restart interval; 0 disables restarts.
   procedure Configure (State : out Restart_State; Interval : Restart_Interval)
     with SPARK_Mode => On,
          Post =>
            Jpeglib.Internal.Restarts.Interval (State) = Interval
            and then MCUs_Until_Restart (State) = Interval
            and then Expected_Marker (State) = Markers.RST0;
   --  The configured restart interval.
   --  @param State The restart state.
   --  @return MCUs per restart interval; 0 if restarts are disabled.
   function Interval (State : Restart_State) return Restart_Interval
     with SPARK_Mode => On;
   --  MCUs that may still be decoded before the next restart marker.
   --  @param State The restart state.
   --  @return The remaining MCU count of the current interval.
   function MCUs_Until_Restart (State : Restart_State) return Restart_Interval
     with SPARK_Mode => On;
   --  The restart marker that must come next.
   --  @param State The restart state.
   --  @return One of RST0 .. RST7.
   function Expected_Marker (State : Restart_State) return Marker_Code
     with SPARK_Mode => On,
          Post => Expected_Marker'Result in Markers.RST0 .. Markers.RST7;

   --  Counts one MCU against the current interval; does nothing if restarts are disabled.
   --  @param State The restart state.
   --  @return Success, or Restart_Invalid_State if the interval is already used up.
   function Advance_MCU (State : in out Restart_State) return Results.Result
     with SPARK_Mode => Off;
   --  Accepts a restart marker, refilling the interval and expecting the next marker modulo 8.
   --  @param State The restart state.
   --  @param Marker The marker found in the stream.
   --  @param Source Input offset of the marker, for diagnostics.
   --  @return Success, or Restart_Invalid_State if restarts are disabled or Marker is not the expected one.
   function Accept_Restart
     (State : in out Restart_State;
      Marker : Marker_Code;
      Source : Source_Offset := 0) return Results.Result
     with SPARK_Mode => Off;

private
   --  Restart bookkeeping for one scan.
   --  @field Restart_Every MCUs per restart interval; 0 disables restarts.
   --  @field Remaining MCUs left in the current interval.
   --  @field Expected The restart marker that must come next.
   type Restart_State is record
      Restart_Every : Restart_Interval := 0;
      Remaining : Restart_Interval := 0;
      Expected : Marker_Code := Markers.RST0;
   end record
     with Type_Invariant => Restart_State.Expected in Markers.RST0 .. Markers.RST7;

   --  The configured restart interval.
   --  @param State The restart state.
   --  @return MCUs per restart interval; 0 if restarts are disabled.
   function Interval (State : Restart_State) return Restart_Interval is (State.Restart_Every)
     with SPARK_Mode => On;
   --  MCUs that may still be decoded before the next restart marker.
   --  @param State The restart state.
   --  @return The remaining MCU count of the current interval.
   function MCUs_Until_Restart (State : Restart_State) return Restart_Interval is (State.Remaining)
     with SPARK_Mode => On;
   --  The restart marker that must come next.
   --  @param State The restart state.
   --  @return One of RST0 .. RST7.
   function Expected_Marker (State : Restart_State) return Marker_Code is (State.Expected)
     with SPARK_Mode => On;
end Jpeglib.Internal.Restarts;
