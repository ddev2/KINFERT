{$UNDEF VerboseProfiler}
// {$define Debug} removed 29 Aug 2026: it was defined in every build, so the ~70
// {$IFDEF DEBUG} blocks were always compiled. They are now unconditional; the runtime
// switch g_GENPARAM.DEBUG gates the diagnostics that should be optional.
{$UNDEF DebugMemory}
//{$define NewStablePop_Motherhood}
{$UNDEF UnionStatesType}
{$rangeChecks on}
{$define kinfertVersionDate:='16 November 2026'}
{$define kinfertVersion:='0.9'}
{$IFDEF DARWIN}
  {$DEFINE IS_MACOS}
{$ENDIF}
{$IFDEF CPUAARCH64}
	{$define ARM}
{$ELSE}
	{$AsmMode intel}
{$ENDIF}
{ breakOnFailure is no longer a macro: it is a procedure of Verification.pas. The macro
  expanded to code that the compiler placed on the line of its definition here, so the debugger
  showed Defines.pas line 29 instead of the failing line, a breakpoint could not be set on a call,
  and continuing after the int 3 under the Lazarus debugger on Windows could end in an access
  violation.}
