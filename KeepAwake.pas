{$I Defines.pas}
unit KeepAwake;
{Keeps a run going at full speed when its window is in the background (KF-252).

 macOS slows an application whose windows are out of sight (App Nap), and Windows 11 slows the
 processes of windows in the background (power throttling, the "efficiency mode" of the Task
 Manager). KinFert's window handles the log and the progress of a run, and a run left to itself
 for hours went much more slowly than one watched.

 keepAwakeBegin, at the start of a run, and keepAwakeEnd, at its end, both called on the main
 thread:
 - macOS: an activity of NSProcessInfo, begun with the options of work the user has asked for
   (NSActivityUserInitiated). It prevents App Nap and the idle sleep of the system for the length
   of the run; closing the lid or the Sleep command still put the Mac to sleep. kinfertcli, run
   from the Terminal, is not slowed by App Nap, but the activity keeps the Mac awake for it too.
   The Objective-C runtime is called through objc_msgSend, found in libobjc when the program
   runs, rather than through the Cocoa units of Free Pascal: a category declared on NSProcessInfo
   stopped the compiler with an internal error (200609171), and this way the unit needs neither
   those units nor the Objective-C mode, and is the same in both programs.
 - Windows: the process asks not to be slowed (SetProcessInformation, ProcessPowerThrottling,
   Windows 10 version 1709 and later), and the system not to go to sleep while it runs
   (SetThreadExecutionState). The functions are looked for in kernel32.dll when the program runs,
   so that a Windows without them simply goes without.
 - Other systems: nothing.
 Nothing here changes a result; a failure is ignored.}

interface

procedure keepAwakeBegin;
procedure keepAwakeEnd;

implementation

uses
	dynlibs, SysUtils;

{$IF DEFINED(DARWIN) OR DEFINED(KF_TEST_DARWIN_CODE)}
type
	TObjcObject = pointer;
	TObjcSelector = pointer;
	TObjcGetClass = function (name: PAnsiChar): TObjcObject; cdecl;
	TObjcRegisterSelector = function (name: PAnsiChar): TObjcSelector; cdecl;
	{objc_msgSend called through the exact type of each method, as the arm64 calling convention requires}
	TMsgObject = function (receiver: TObjcObject; selector: TObjcSelector): TObjcObject; cdecl;
	TMsgObjectText = function (receiver: TObjcObject; selector: TObjcSelector; text: PAnsiChar): TObjcObject; cdecl;
	TMsgBeginActivity = function (receiver: TObjcObject; selector: TObjcSelector; options: QWord;
			reason: TObjcObject): TObjcObject; cdecl;
	TMsgEndActivity = procedure (receiver: TObjcObject; selector: TObjcSelector; activity: TObjcObject); cdecl;

const
	kNSActivityUserInitiated = QWord ($00FFFFFF);	{includes NSActivityIdleSystemSleepDisabled}

var
	gObjcLib: TLibHandle = NilHandle;
	gGetClass: TObjcGetClass = nil;
	gSelector: TObjcRegisterSelector = nil;
	gMsgSend: pointer = nil;
	gProcessInfo: TObjcObject = nil;
	gActivity: TObjcObject = nil;
	gReason: TObjcObject = nil;

function loadObjc: boolean;
begin
	if (gObjcLib = NilHandle) then begin
		{Foundation, where NSProcessInfo lives, is already loaded in the window version; kinfertcli needs it loaded}
		LoadLibrary ('/System/Library/Frameworks/Foundation.framework/Foundation');
		gObjcLib := LoadLibrary ('/usr/lib/libobjc.A.dylib');
		if (gObjcLib <> NilHandle) then begin
			gGetClass := TObjcGetClass (GetProcedureAddress (gObjcLib, 'objc_getClass'));
			gSelector := TObjcRegisterSelector (GetProcedureAddress (gObjcLib, 'sel_registerName'));
			gMsgSend := GetProcedureAddress (gObjcLib, 'objc_msgSend');
		end;
	end;
	result := Assigned (gGetClass) and Assigned (gSelector) and (gMsgSend <> nil);
end;

procedure keepAwakeBegin;
var
	classProcessInfo, classString: TObjcObject;
begin
	if (gActivity <> nil) then exit;
	try
		if not loadObjc then exit;
		classProcessInfo := gGetClass ('NSProcessInfo');
		classString := gGetClass ('NSString');
		if (classProcessInfo = nil) or (classString = nil) then exit;
		gProcessInfo := TMsgObject (gMsgSend) (classProcessInfo, gSelector ('processInfo'));
		if (gProcessInfo = nil) then exit;
		{alloc and init rather than stringWithUTF8String, so that nothing waits for an autorelease
		 pool, which kinfertcli does not have}
		gReason := TMsgObjectText (gMsgSend) (TMsgObject (gMsgSend) (classString, gSelector ('alloc')),
				gSelector ('initWithUTF8String:'), 'KinFert simulation');
		gActivity := TMsgBeginActivity (gMsgSend) (gProcessInfo, gSelector ('beginActivityWithOptions:reason:'),
				kNSActivityUserInitiated, gReason);
		if (gActivity <> nil) then
			TMsgObject (gMsgSend) (gActivity, gSelector ('retain'));	{kept until keepAwakeEnd}
	except
		gActivity := nil;
	end;
end;

procedure keepAwakeEnd;
begin
	try
		if (gActivity <> nil) then begin
			TMsgEndActivity (gMsgSend) (gProcessInfo, gSelector ('endActivity:'), gActivity);
			TMsgObject (gMsgSend) (gActivity, gSelector ('release'));
		end;
		if (gReason <> nil) then
			TMsgObject (gMsgSend) (gReason, gSelector ('release'));
	except
	end;
	gActivity := nil;
	gReason := nil;
end;
{$ELSEIF DEFINED(WINDOWS) OR DEFINED(KF_TEST_WINDOWS_CODE)}
type
	TProcessPowerThrottlingState = record
		Version, ControlMask, StateMask: longword;
	end;
	TGetCurrentProcess = function: THandle; stdcall;
	TSetProcessInformation = function (hProcess: THandle; infoClass: longint; info: pointer;
			infoSize: longword): longbool; stdcall;
	TSetThreadExecutionState = function (flags: longword): longword; stdcall;

const
	kProcessPowerThrottling = 4;	{PROCESS_INFORMATION_CLASS}
	kPowerThrottlingCurrentVersion = 1;
	kPowerThrottlingExecutionSpeed = 1;
	kES_CONTINUOUS = $80000000;
	kES_SYSTEM_REQUIRED = $00000001;

var
	gKernel32: TLibHandle = NilHandle;
	gGetCurrentProcess: TGetCurrentProcess = nil;
	gSetProcessInformation: TSetProcessInformation = nil;
	gSetThreadExecutionState: TSetThreadExecutionState = nil;
	gAwake: boolean = false;

procedure loadKernel32;
begin
	if (gKernel32 <> NilHandle) then exit;
	gKernel32 := LoadLibrary ('kernel32.dll');
	if (gKernel32 = NilHandle) then exit;
	gGetCurrentProcess := TGetCurrentProcess (GetProcedureAddress (gKernel32, 'GetCurrentProcess'));
	gSetProcessInformation := TSetProcessInformation (GetProcedureAddress (gKernel32, 'SetProcessInformation'));
	gSetThreadExecutionState := TSetThreadExecutionState (GetProcedureAddress (gKernel32, 'SetThreadExecutionState'));
end;

{throttled false: the process asks not to be slowed; true: the system decides again, as by default}
procedure setPowerThrottling (throttled: boolean);
var
	state: TProcessPowerThrottlingState;
begin
	if not Assigned (gSetProcessInformation) or not Assigned (gGetCurrentProcess) then exit;
	state.Version := kPowerThrottlingCurrentVersion;
	if throttled then begin
		state.ControlMask := 0;	{no control: the system's own policy}
		state.StateMask := 0;
	end else begin
		state.ControlMask := kPowerThrottlingExecutionSpeed;
		state.StateMask := 0;	{execution speed not throttled}
	end;
	gSetProcessInformation (gGetCurrentProcess (), kProcessPowerThrottling, @state, SizeOf (state));
end;

procedure keepAwakeBegin;
begin
	if gAwake then exit;
	try
		loadKernel32;
		setPowerThrottling (false);
		if Assigned (gSetThreadExecutionState) then
			gSetThreadExecutionState (kES_CONTINUOUS or kES_SYSTEM_REQUIRED);
		gAwake := true;
	except
	end;
end;

procedure keepAwakeEnd;
begin
	if not gAwake then exit;
	try
		setPowerThrottling (true);
		if Assigned (gSetThreadExecutionState) then
			gSetThreadExecutionState (kES_CONTINUOUS);
	except
	end;
	gAwake := false;
end;
{$ELSE}
procedure keepAwakeBegin;
begin
end;

procedure keepAwakeEnd;
begin
end;
{$ENDIF}

end.
