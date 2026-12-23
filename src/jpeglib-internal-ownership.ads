with Jpeglib.Results;

--  @summary
--  Byte accounting against a limit.
--  @description
--  A budget records the bytes charged to it, and each reservation is a lease
--  that gives its bytes back when released.
package Jpeglib.Internal.Ownership is
   pragma Preelaborate;
   pragma SPARK_Mode (On);

   --  Bytes charged against a limit; starts empty.
   type Byte_Budget is private;
   --  One reservation against a budget; starts inactive.
   type Byte_Lease is private;

   --  Bytes currently charged to a budget.
   --  @param Budget The budget.
   --  @return The sum of the sizes of its active leases.
   function Used (Budget : Byte_Budget) return Byte_Count;
   --  Whether a lease currently holds bytes charged to a budget.
   --  @param Lease The lease.
   --  @return True between a successful reservation and its release.
   function Is_Active (Lease : Byte_Lease) return Boolean;
   --  Bytes a lease holds.
   --  @param Lease The lease.
   --  @return The reserved amount while the lease is active, otherwise 0.
   function Size (Lease : Byte_Lease) return Byte_Count;

   --  Charges Amount bytes to Budget if the total stays within Limit; on failure nothing is charged.
   --  @param Budget The budget to charge.
   --  @param Limit The most bytes the budget may hold in total.
   --  @param Amount The bytes to reserve.
   --  @param Lease The new lease, active and holding Amount on success, inactive otherwise.
   --  @param Outcome Success, Integer_Overflow if the total would overflow, or Output_Limit_Exceeded
   --  if it would exceed Limit.
   procedure Reserve_State
     (Budget : in out Byte_Budget;
      Limit : Byte_Count;
      Amount : Byte_Count;
      Lease : out Byte_Lease;
      Outcome : out Results.Result)
      with Post =>
        (if Results.Succeeded (Outcome) then
           Used (Budget'Old) <= Byte_Count'Last - Amount
           and then Used (Budget) = Used (Budget'Old) + Amount
           and then Is_Active (Lease)
           and then Size (Lease) = Amount
         else
           Used (Budget) = Used (Budget'Old)
           and then not Is_Active (Lease)
           and then Size (Lease) = 0);

   --  Function form of Reserve_State.
   --  @param Budget The budget to charge.
   --  @param Limit The most bytes the budget may hold in total.
   --  @param Amount The bytes to reserve.
   --  @param Lease The new lease, active and holding Amount on success, inactive otherwise.
   --  @return Success, Integer_Overflow or Output_Limit_Exceeded, as for Reserve_State.
   function Reserve
     (Budget : in out Byte_Budget;
      Limit : Byte_Count;
      Amount : Byte_Count;
      Lease : out Byte_Lease) return Results.Result
      with SPARK_Mode => Off;

   --  Gives an active lease's bytes back to Budget and deactivates it; an inactive lease is left alone.
   --  @param Budget The budget the lease was charged to.
   --  @param Lease The lease to release; inactive and empty on success.
   --  @param Outcome Success, or Internal_Invariant_Failed (nothing changed) if the budget holds fewer
   --  bytes than the lease.
   procedure Release_State
     (Budget : in out Byte_Budget;
      Lease : in out Byte_Lease;
      Outcome : out Results.Result)
      with Post =>
        (if Results.Succeeded (Outcome) then
           not Is_Active (Lease)
           and then Size (Lease) = 0
           and then
             (if Is_Active (Lease'Old) then
                Used (Budget) = Used (Budget'Old) - Size (Lease'Old)
              else
                Used (Budget) = Used (Budget'Old))
         else
           Used (Budget) = Used (Budget'Old)
           and then Is_Active (Lease) = Is_Active (Lease'Old)
           and then Size (Lease) = Size (Lease'Old));

   --  Function form of Release_State.
   --  @param Budget The budget the lease was charged to.
   --  @param Lease The lease to release; inactive and empty on success.
   --  @return Success or Internal_Invariant_Failed, as for Release_State.
   function Release
     (Budget : in out Byte_Budget;
      Lease : in out Byte_Lease) return Results.Result
      with SPARK_Mode => Off;

private
   --  Bytes charged to a budget.
   --  @field Used_Bytes Sum of the sizes of the active leases charged to it.
   type Byte_Budget is record
      Used_Bytes : Byte_Count := 0;
   end record;

   --  One reservation against a budget.
   --  @field Active Whether the reservation is still held.
   --  @field Charged_Bytes The bytes reserved; meaningful only while Active.
   type Byte_Lease is record
      Active : Boolean := False;
      Charged_Bytes : Byte_Count := 0;
   end record;

   --  Bytes currently charged to a budget.
   --  @param Budget The budget.
   --  @return The sum of the sizes of its active leases.
   function Used (Budget : Byte_Budget) return Byte_Count is (Budget.Used_Bytes);
   --  Whether a lease currently holds bytes charged to a budget.
   --  @param Lease The lease.
   --  @return True between a successful reservation and its release.
   function Is_Active (Lease : Byte_Lease) return Boolean is (Lease.Active);
   --  Bytes a lease holds.
   --  @param Lease The lease.
   --  @return The reserved amount while the lease is active, otherwise 0.
   function Size (Lease : Byte_Lease) return Byte_Count is
     (if Lease.Active then Lease.Charged_Bytes else 0);
end Jpeglib.Internal.Ownership;
