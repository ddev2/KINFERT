{$I Defines.pas}
unit Utilities;

interface
uses
	{$IFDEF UNIX}
	cthreads,
	{$ENDIF}
	{the window units in the KinFert program only; kinfertcli, the program without windows, is built
	 without LAZARUS_GUI and without the LCL. The zip units are not window units: both programs zip}
{$IFDEF LAZARUS_GUI}
	Forms, Dialogs,
{$ENDIF}
	Declarations, StringOfLib, Math, SysUtils, Classes, zipper, FileUtil, LazFileUtils;

function checkDebugLongint(a, min, max: longint): boolean;
	procedure DumpExceptionCallStack(E: Exception);

const
	kAsyncFalse = false;
	
type
	fileModes = (f_none, f_rewrite, f_append, f_reset);
	SetChars = Set of Char;
	
	TFileType = class
		fileNameWithPath: string;
		fileHandle: TextFile;
		fileOpenToWrite: boolean;
		writtenTo: boolean; // whether we have written something in that file
		aSync: boolean;
		indThread: longint;
		nameObject: string;
		FAFinished: boolean;
		lastIOResult: longint;
		IOMode: fileModes;
		closeDone: boolean;	{myCloseFile has run; a second call does nothing}
		
		constructor Create (fileName: string; out res: longint; name: string; mode: fileModes = f_rewrite; ind: longint = kNotDefined); overload;
		destructor Destroy; override;
		procedure myFlush;
		procedure myCloseFile;
		procedure finished;
		function messageEnd: string;
		function hasError: boolean;
	end;

	TStoreFiles = class
		nFiles: longint;
		files: array of TFileType;
		
		constructor Create();
		destructor Destroy(); override;
		function new (fileName: string; mode: fileModes = f_rewrite): longint;
		function get (ind: longint): TFileType;
	end;
	
var
	gMainOutFile: TFileType; {When we use only one output file}
	gOutFilePPR: TFileType;
	gOutFileFec: TFileType;
	gOutFileAgeMat: TFileType;
	gOutFileKin: TFileType;
	gOutFileIndivFec: TFileType;
	gOutFileIndivKin: TFileType;
	gOutFileIndivKin_link: TFileType;
	gOutFileIndivKeys: TFileType;
	gDebugFile: TFileType;
	gDebugError: boolean = false;
	{gConfigFileInError is set when
	 the configuration file read last, or its cohort file, held an error, and cleared when a file
	 is read without one or the defaults are restored; doIt refuses to run while it is set.
	 gRunStopped is set when a run is refused, fails or raises, so that the end of the run says
	 so instead of 'finished'.}
	gConfigFileInError: boolean = false;
	gRunStopped: boolean = false;
	{Where writeAndWait sends its message so that it reaches verification.txt as well as
	 the memo. Verification.pas uses Utilities, so Utilities cannot use Verification; the
	 dependency is turned round with this hook, which Verification sets in its own
	 initialization. While it is nil, writeAndWait behaves exactly as it used to.}
type
	TProblemReporter = procedure (const message: string);
	{What myHalt raises. It used to call halt, which ended the program from wherever it stood:
	 inside a worker thread, with files open and half written, without the end of run report.
	 An exception goes through the handlers that are already there (doIt for a serial run, the
	 worker and its coordinator for a threaded one), so the run ends as STOPPED, the files are
	 closed and the cause is in the log.}
	EKinFertStop = class (Exception);
var
	gProblemReporter: TProblemReporter = nil;
	gDebugFertFile: TFileType;
	{set when a file asked for could not be written in full (a zip that failed). run_all
	 reads it at the end of the run and reports the run as stopped instead of finished}
	gOutputFailed: boolean = false;
	//gFiles: TStoreFiles;

	procedure initFiles;
	
	function AreArraysEqual_Sex(const A, B: arrayOfSex): Boolean;

	function zipIt (filenameWithPath: string): boolean;
	function zipFiles (zipNameWithPath: string; const srcFiles, archiveNames: array of string): boolean;
{$IFNDEF LAZARUS_GUI}
	{one line of the main steps on the terminal, with kinfertcli -q}
	procedure consoleStep (const s: string);
	procedure consoleSaveRunLog (const fileName: string);
	procedure consoleClearRunLog;
var
	gConsoleQuiet: boolean = false;	{kinfertcli -q: only the main steps on the terminal (consoleStep), the log is still kept}
	gConsoleSilent: boolean = false;	{kinfertcli -s: nothing on the terminal, the log is still kept}
{$ENDIF}

	procedure stopTime (var tStart: TDateTime; message:string);
	function dateAndTime: string;
	
	function yearTrunc (year: double; nDec: longint = 5): double;
	
	function stringConcatenate_sep (const a, b, sep: string): string;
	function checkChangedDefaultValues: boolean;
	function myCheckChangedDefaultValues (listOfParams: GenericName): boolean;
	
	function lengthSet (aSet: SetChars): longint;
	function elementInArray (const a: array of longint; elt: longint): boolean;
	function elementInSet (aSet: SetChars; index: longint): Char;
	function kinSetToString (kinSet: KinSetType): string;
	function fieldSetToString (fieldSet: FieldSetType): string;
	function findPartner (pRelative: pRelativeType; firstUnion: boolean; out rank: longint): pRelativeType;

	function substituteChar(c1, c2: char; s: string): string;
	function stripChar (c: char; s: string): string;

	function checkCode ( aCommand: string; code: word ): boolean;
	function checkDir ( sDir: string ): boolean;
	function checkDirResult (): boolean;
	function fileExist ( s: string; writeState: boolean ): boolean;

	function openFileRead ( s: ansistring; name: string; out f: TFileType ): boolean;
	function openFileWriteConfig ( s: ansistring; name: string; out f: TFileType): boolean;	
	function initDebugFile: boolean;

	function openFileOut(sFichOut: string; name: string; out outFile: TFileType; aSync: boolean = true; mode: fileModes = f_rewrite): boolean;
	function openFileOutWithPath(sFichOut: string; name: string; out outFile: TFileType; aSync: boolean = true; mode: fileModes = f_rewrite): boolean;
	function initSpecificFileOut(sFichOut: string): boolean;
	function initAggrKinshipFile (s: string; checkFileExists: boolean): boolean;

	procedure AsyncCloseFiles;
	procedure closeAllFiles;
	procedure waitForQueuedClose;

	procedure writeDebugOld (const Args: Array of const);
	procedure writeAndWait (s: string);
	procedure writeAndWaitConst (const Args: Array of const);
	{the limit on repeated error messages in the log: see messageShown}
	procedure messageLimitReset;
	procedure messageLimitReport;
	procedure myHalt (const Args: Array of const);
	procedure fileScreenWrite (outFile: TFileType; const Args: Array of const; writeToFile: boolean = true);
	procedure fileScreenWriteLn (outFile: TFileType; const Args: Array of const;
		colType: inColumnType = col_none; writeToFile: boolean = true; writeToScreen: boolean = true);
	procedure EndTableWithHeader;
	procedure aWriteAll (s: string);
	procedure aWriteLnAll (s: string);
	procedure multWrite (const outs: Array of const; const Args: Array of const);
	procedure multWriteLn (const outs: Array of const; const Args: Array of const);
	procedure aWrite (outFile: TFileType; const Args: Array of const; forceFile: boolean = false);
	procedure aWriteLn (outFile: TFileType; const Args: Array of const; forceFile: boolean = false);
	procedure bWrite (outFile: TFileType; const Args: Array of const; minFloatDigitsInFile: longint = 5);
	procedure bWriteLn (outFile: TFileType; const Args: Array of const; minFloatDigitsInFile: longint = 5);
	procedure cWrite (outFile: TFileType; s: string = '');
	procedure cWriteLn (outFile: TFileType; s: string = '');
	procedure memoWrite (const Args: Array of const);
	procedure memoWriteLn (const Args: Array of const);
	procedure FlushIO;

	function str_float (float: double; minFloatDigitsInFile: longint = 0): string;
	{an age: whole years when OUTPUT_INDIVIDUAL_AGE_FLOAT is off, str_float otherwise}
	function str_age (age: double; minFloatDigitsInFile: longint = 0): string;
	procedure writeArrayOfDouble (outFile: TFileType; sep: string; const ad: Array of double);
	procedure writeLnArrayOfDouble (outFile: TFileType; sep: string; const ad: Array of double);
	procedure writeArrayOfDoubleOffset (outFile: TFileType; sep: string; const ad: Array of double; offset: longint);
	procedure writeLnArrayOfDoubleOffset (outFile: TFileType; sep: string; const ad: Array of double; offset: longint);

	{dumpArray writes one array to <results>/<name>.txt as two tab separated rows, the
	 indices then the values, so the file opens directly in a spreadsheet. Intended for
	 inspection while debugging. See the implementation for the notes on firstIndex.}
	procedure dumpArray (name: string; const a: Array of double;  firstIndex: longint = 0); overload;
	procedure dumpArray (name: string; const a: Array of longint; firstIndex: longint = 0); overload;
	procedure dumpArray (name: string; const a: Array of boolean; firstIndex: longint = 0); overload;
	procedure dumpArray (name: string; const a: Array of char;    firstIndex: longint = 0); overload;
	procedure dumpArray (name: string; const a: Array of string;  firstIndex: longint = 0); overload;

	procedure writeLnArrayOfLongint (outFile: TFileType; sep: string; const al: Array of longint);
	procedure writeArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	procedure writeLnArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	procedure write_Name_ArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	procedure writeLn_Name_ArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	procedure write_Value_ArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	procedure writeLn_Value_ArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	procedure writeArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);
	procedure writeLnArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);
	procedure write_Name_ArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);
	procedure writeLn_Name_ArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);
	procedure write_Value_ArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);
	procedure writeLn_Value_ArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);

	function openFileKeys: boolean;
	procedure writeKeys;
	procedure closeFileKeys;

	procedure screenFileWrite (s: string; forceWrite: boolean = false);
	procedure screenFileWriteLn (s: string; forceWrite: boolean = false);

	procedure noMemory (s: string);
	function SetLengthDoubleZero (n: longint): arraydoubletype;
	function SetLengthDouble (n: longint; value: double): arraydoubletype;

	function isInteger (num: double): boolean;
	function min_real (a, b: double): double;
	function max_real (a, b: double): double;
	//function min (a, b: longint): longint;
	//function max (a, b: longint): longint;
	function dPos (r: longint; pos: longint): longint;
	function interpole (a1, a2: double; i, n: longint): double;
	
	function toAgeQuinq (age: longint): ageQuinq;
	function ageQuinqToStr (ageQ: ageQuinq): string;
{$IFDEF UnionStatesType}
	function UnionStateToStr (s: UnionStatesType): string;
{$ENDIF}
	function runDrawsFromSeveralThreads: boolean;
	function PartnershipStatusToStr (s: PartnershipStatusesType): string;
	
	function writeResults (res: outputKind_boolean): boolean;
	{The memory the program occupies, as the system counts it: what it uses now and the most it has
	 held since it started, in megabytes. False on a system without a way to ask.}
	function processMemoryMB (out currentMB, peakMB: double): boolean;
	{One line in the log: the memory at the stage named.}
	procedure memoryReport (const stage: string);
	procedure processorReport;
	
	var
		// when g_silentMode is true, we compute only, without any outputs,
		// neither on the screen or in files
		g_silentMode: boolean = false;
		
implementation

uses DemographicRegime, Nuptiality
{$IFDEF LAZARUS_GUI}
, LazMain
{$ENDIF}
;

	{the limit on repeated error messages, used by writeAndWait before its place below}
	function messageShown (const s: string): boolean; forward;
	procedure memoWriteLnNoLimit (const s: string); forward;

{THE MEMORY OF THE PROCESS, one way per system. Linux: the file /proc/self/status, lines VmRSS
 (resident now) and VmHWM (the highest resident). macOS: task_info, which gives the resident size
 now and its maximum. Windows: GetProcessMemoryInfo, the working set now and its peak. The
 declarations are written here rather than taken from the Windows unit, whose names would hide
 some of SysUtils in this unit (DeleteFile among them).}
{$IFDEF DARWIN}
type
	TKFMachTaskBasicInfo = record
		virtual_size, resident_size, resident_size_max: QWord;
		user_time_sec, user_time_usec, system_time_sec, system_time_usec: longint;
		policy, suspend_count: longint;
	end;
const
	kMACH_TASK_BASIC_INFO = 20;
var
	mach_task_self_: longword; cvar; external;
function task_info (target_task: longword; flavor: longint; task_info_out: pointer;
		var task_info_outCnt: longword): longint; cdecl; external 'c' name 'task_info';
{$ENDIF}
{$IFDEF WINDOWS}
type
	TKFProcessMemoryCounters = record
		cb, PageFaultCount: longword;
		PeakWorkingSetSize, WorkingSetSize,
		QuotaPeakPagedPoolUsage, QuotaPagedPoolUsage,
		QuotaPeakNonPagedPoolUsage, QuotaNonPagedPoolUsage,
		PagefileUsage, PeakPagefileUsage: PtrUInt;
	end;
function KF_GetCurrentProcess: THandle; stdcall; external 'kernel32.dll' name 'GetCurrentProcess';
function KF_GetProcessMemoryInfo (process: THandle; var counters: TKFProcessMemoryCounters;
		cb: longword): LongBool; stdcall; external 'psapi.dll' name 'GetProcessMemoryInfo';
{$ENDIF}

var
	g_CriticalSection: TRTLCriticalSection;
	gCriticalSectionReady: boolean = false;	{g_CriticalSection is initialised and not yet done}
	gCloseFilesPending: longint = 0;		{1 from AsyncCloseFiles until the queued closeAllFiles has run}
	{kinfertcli: one writer at a time for the terminal, the log file and the output files}
	gConsoleCriticalSection: TRTLCriticalSection;
	gConsoleRunLog: TStringList = nil;	{the log of the run under way, saved as <name>_LOG.TXT}
	gConsoleLine: string = '';			{the line memoWrite has begun}
  
	function AreArraysEqual_Sex(const A, B: arrayOfSex): Boolean;
	var
	  i: Integer;
	begin
	  if Length(A) <> Length(B) then
		Exit(False);
	  for i := 0 to High(A) do
		if A[i] <> B[i] then
		  Exit(False);
	  Result := True;
	end;

	constructor TFileType.Create (fileName: string; out res: longint; name: string; mode: fileModes = f_rewrite; ind: longint = kNotDefined);
	begin
		inherited Create();
		fileNameWithPath := fileName;
		fileOpenToWrite := false;
		writtenTo := false;
		aSync := false;
		FAFinished := false;
		nameObject := name;
		indThread := ind;
		lastIOResult := 0;
		IOMode := mode;
		closeDone := false;
		
		res := 0;
		IOResult;
		{the name buffer of a TextFile has room for 255 characters: a longer path was cut there without
		 an error, so two output files whose names differ only after that point were the same file
		 and one overwrote the other while the run said it had finished. The run is stopped instead,
		 with the path in the message. A shorter output folder or OUTPUT_SHORTFILENAME avoids it.}
		if (mode <> f_none) and (Length (fileNameWithPath) > High (TextRec (fileHandle).Name)) then
			raise EInOutError.Create ('the path of an output file is longer than the ' +
				IntToStr (High (TextRec (fileHandle).Name)) + ' characters this program can open (' +
				IntToStr (Length (fileNameWithPath)) + '): ' + fileNameWithPath);

{$I-}
		if (mode <> f_none) then
			assign (fileHandle, fileNameWithPath);
		if (mode = f_reset) then
			reset (fileHandle)
		else if (mode = f_rewrite) then
			rewrite (fileHandle)
		else if (mode = f_append) then
			append (fileHandle);
{$I+}
		lastIOResult := IOResult;
		fileOpenToWrite := ((lastIOResult = 0) and ((mode = f_rewrite) or (mode = f_append)));
		res := lastIOResult;
	end;
	
	destructor TFileType.Destroy;
	begin
		myCloseFile;
		inherited;
	end;

	procedure TFileType.myFlush;
	begin
{$I-}
		IOResult;
		flush (fileHandle);
        lastIOResult := IOResult;
{$I+}
	end;

	procedure TFileType.myCloseFile;
	begin
		{a file closed twice (by the end of a cohort and by the cleanup of a stopped run)
		 left I/O error 103 and wrote the end-of-file message a second time. The second call now
		 does nothing.}
		if closeDone then exit;
		closeDone := true;
		finished;
{$I-}
		IOResult;
		if (IOMode = f_append) or (IOMode = f_rewrite) then
			flush (fileHandle);
		closeFile (fileHandle);
        lastIOResult := IOResult;
{$I+}
	end;
	
	procedure TFileType.finished;
	begin
		if aSync and writtenTo and not FAFinished then begin
			cWrite (self, self.messageEnd);
			repeat
				ThreadSwitch;
			until FAFinished;
		end;
	end;

	function TFileType.hasError: boolean;
	begin
		result := lastIOResult <> 0;
	end;
	
	function TFileType.messageEnd: string;
	begin
		result := nameObject + ' finished';
	end;

	constructor TStoreFiles.Create();
	begin
		inherited;
		nFiles := 0;
		setLength (files, 5);
	end;
	
	destructor TStoreFiles.Destroy();
	var
		ind: longint;
	begin
		for ind := 0 to nFiles-1 do
			files[ind].Destroy;
		setLength (files, 0);
		inherited;
	end;

	function TStoreFiles.new (fileName: string; mode: fileModes = f_rewrite): longint;
	var
		ind, res: longint;
	begin
		if (fileName <> '') then
			for ind := 0 to nFiles-1 do
				if files [ind].fileNameWithPath = fileName then
					exit (ind);
		if nFiles >= length(files) then
			setLength (files, length(files) + 5);
		Inc (nFiles);
		files [nFiles-1] := TFileType.Create(fileName, res, 'STOREFILE_' + IntToStr(nFiles), mode);
		if res = 0 then
			result := nFiles - 1
		else begin
			result := kNotDefined;
			files [nFiles-1].Destroy;
			Dec (nFiles)
		end;
	end;

	function TStoreFiles.get (ind: longint): TFileType;
	begin
		result := files [ind-1];
	end;

	procedure initFiles;
	begin
		//gFiles := TStoreFiles.Create();
	end;

	function zipFiles (zipNameWithPath: string; const srcFiles, archiveNames: array of string): boolean;
	{One zip of several files, each under its name in the archive (which may contain a
	 folder, as rates/fert). Written under a unique temporary name and given its final name once
	 complete, an older zip of that name being kept if the new one cannot take its place, as zipIt
	 does. The files themselves are not deleted. FALSE, with gOutputFailed set, on any failure.}
	var
		zip: TZipper;
		stagingGUID: TGUID;
		stagingName, backupName: string;
		error: string = '';
		ind: longint;
		installed: boolean;
	begin
		result := false;
		CreateGUID (stagingGUID);
		stagingName := zipNameWithPath + '.' + Copy (GUIDToString (stagingGUID), 2, 36) + '.tmp';
		zip := TZipper.Create;
		try
			try
				zip.FileName := stagingName;
				zip.UseLanguageEncoding := true;
				for ind := 0 to high (srcFiles) do
					zip.Entries.AddFileEntry (srcFiles[ind], archiveNames[ind]);
				zip.ZipAllFiles;
			except
				on E: Exception do
					error := E.Message;
			end;
		finally
			zip.Free;
		end;
		if error = '' then begin
			installed := RenameFile (stagingName, zipNameWithPath);
			if not installed and FileExists (zipNameWithPath) then begin
				backupName := zipNameWithPath + '.' + Copy (GUIDToString (stagingGUID), 2, 36) + '.old';
				if RenameFile (zipNameWithPath, backupName) then begin
					installed := RenameFile (stagingName, zipNameWithPath);
					if installed then
						DeleteFile (backupName)
					else
						RenameFile (backupName, zipNameWithPath);
				end;
			end;
			if installed then
				result := true
			else
				error := 'the zip could not be given its name (error ' + IntToStr (GetLastOSError) + ')';
		end;
		if not result then begin
			if FileExists (stagingName) and not DeleteFile (stagingName) then
				memoWriteLn (['===> WARNING: the temporary zip ', stagingName, ' could not be deleted']);
			memoWriteLn (['===> ERROR: ', zipNameWithPath, ' could not be written: ', error]);
			gOutputFailed := true;
		end;
	end;

	function zipIt (filenameWithPath: string): boolean;
	const
  		MB = 1024*1024;
	var
		zip: TZipper;
		error: string = '';
		fileNameForZip, filenameToZipWithPath, fileNameToZipWithoutPath: RawByteString;
		stagingGUID: TGUID;
		stagingName, backupName: string;
		
		procedure removeStaging;
		{the zip under its temporary name is removed; if it cannot be, its name is given}
		begin
			if FileExists (stagingName) and not DeleteFile (stagingName) then
				memoWriteLn (['===> WARNING: the temporary zip ', stagingName, ' could not be deleted (error ',
						GetLastOSError, ')']);
		end;
		
		function installZip: boolean;
		{gives the complete zip its final name. Where renaming onto an existing file is refused
		 (Windows), the older zip is moved aside first and put back if the new one cannot take
		 its place, so that it is never lost}
		begin
			result := RenameFile (stagingName, fileNameForZip);
			if result or not FileExists (fileNameForZip) then exit;
			backupName := fileNameForZip + '.' + Copy (GUIDToString (stagingGUID), 2, 36) + '.old';
			if not RenameFile (fileNameForZip, backupName) then exit;
			result := RenameFile (stagingName, fileNameForZip);
			if result then begin
				if not DeleteFile (backupName) then
					memoWriteLn (['===> WARNING: the previous zip, moved to ', backupName, ', could not be deleted']);
			end else
				RenameFile (backupName, fileNameForZip);
		end;
	begin
		result := false;
		zip := TZipper.Create;
		zip.BufferSize := 1 * MB;
		zip.InMemSize := 16 * MB;
{$IFDEF LAZARUS_GUI}
		zip.OnProgress := @KinFertForm.ZipProgressHandler;
{$ENDIF}
 		zip.UseLanguageEncoding := true;
		filenameToZipWithPath := filenameWithPath;
		try
			try
				fileNameForZip := ExtractFileNameWithoutExt (filenameWithPath) + '.zip';
				fileNameForZip := filenameWithPath + '.zip';
				CreateGUID (stagingGUID);
				stagingName := fileNameForZip + '.' + Copy (GUIDToString (stagingGUID), 2, 36) + '.tmp';
				zip.FileName := stagingName;
				fileNameToZipWithoutPath := ExtractFileName(filenameWithPath);
				zip.Entries.AddFileEntry(filenameToZipWithPath, fileNameToZipWithoutPath);
				zip.ZipAllFiles;
			except
				on E: EZipError do
				begin
					zip.Free; error := 'Error 1 ' + E.Message;
				end;
				on E: Exception do  {all other Exceptions: }
				begin
					zip.Free; error := 'Error 2 ' + E.Message;
				end;
			end;
		finally
            if (error = '') then begin
    			zip.Free;
				if installZip then begin
					result := true;
					DeleteFile(filenameWithPath);
				end else begin
					result := false;
					memoWriteLn (['===> ERROR: the zip of ', filenameWithPath, ' could not be given its name (error ',
							GetLastOSError, '); the file is kept unzipped and any older zip is kept']);
					removeStaging;
				end;
            end else begin
       			result := false;
				removeStaging;
                memoWriteLn (['===> ERROR: ', filenameWithPath, ' could not be zipped, and is kept unzipped (', error, ')']);
            end;
			if not result then gOutputFailed := true;
        end;
	end;

	procedure stopTime (var tStart: TDateTime; message:string);
	var
		tEnd, tDiff: TDateTime;  // Begin and end of measurement, and difference
		iHours, iMinutes, iSeconds, iMilliseconds: Word;  // Time components
	begin
		tEnd := Now();
		tDiff:= tEnd - tStart;  // Subtract higher from lower value
		DecodeTime( tDiff, iHours, iMinutes, iSeconds, iMilliseconds );  // Does not account for day changes when executing around midnight
		memoWriteLn( [message, iHours, ' h, ', iMinutes, ' min, ', iSeconds, ' sec, ', iMilliseconds, ' msec '] );
		tStart := Now();
	end;
	
	function dateAndTime: string;
	var
		YY,MM,DD : Word;
	begin
		DecodeDate (Date,YY,MM,DD);
		result := 'The date (DD/MM/YY) and time are: ' + format ('%d/%d/%d ',[dd,mm,yy]) + TimeToStr(Time);
	end;

	procedure DumpExceptionCallStack(E: Exception);
	var
		I: Integer;
		Frames: PPointer;
		Report: string;
	begin
		Report := 'Program exception! ' + LineEnding +
		'Stacktrace:' + LineEnding + LineEnding;
		if E <> nil then begin
			Report := Report + 'Exception class: ' + E.ClassName + LineEnding +
			'Message: ' + E.Message + LineEnding;
		end;
		Report := Report + BackTraceStrFunc(ExceptAddr);
		Frames := ExceptFrames;
		for I := 0 to ExceptFrameCount - 1 do
			Report := Report + LineEnding + BackTraceStrFunc(Frames[I]);
{$IFDEF LAZARUS_GUI}
		ShowMessage(Report);
{$ENDIF}
		Halt; // End of program execution
	end;

function checkDebugLongint(a, min, max: longint): boolean;
begin
	result := (a >= min) and (a <= max);
end;

	function yearTrunc (year: double; nDec: longint = 5): double;
	begin
		result := trunc (year * power (10, nDec)) / power (10, nDec);
	end;
	
	function stringConcatenate_sep (const a, b, sep: string): string;
	// concatenate a and b, checking whether a ends with sep:
	// add it only between a and b if a does not terminate with sep
	var
		lgSep, lga: longint;
	begin
		lgSep := length (sep);
		lga := length (a);
		if (lgSep < lga) and (copy (a, lga - lgSep + 1, lga) = sep) then
			result := a + b
		else
			result := a + sep + b;
	end;
	
	function myCheckChangedDefaultValues (listOfParams: GenericName): boolean;
	{Traverse the linked list checking whether at least one parameter value has changed
	and is different from the default value}
	begin
		while listOfParams <> nil do begin
			if listOfParams.changed then begin
				{At least one parameter value has changed so we exit the function
				returning true}
				result := true;
				exit;
			end;
			listOfParams := listOfParams.next;
		end;
		result := false;
	end;

	function checkChangedDefaultValues: boolean;
	begin
		result := DemRegimeCollection_CheckChangedDefaultValues() or myCheckChangedDefaultValues(g_GENPARAM.listOfParams);
	end;

function lengthSet (aSet: SetChars): longint;
var
	aChar: Char;
	i: longint = 0;
begin
	for aChar in aSet do
		inc(i);
	result := i;
end;

function elementInArray (const a: array of longint; elt: longint): boolean;
var
	i: longint;
begin
	result := false;
	for i := low(a) to high (a) do
		if a[i] = elt then begin
			result := true;
			exit;
		end;
end;

function elementInSet (aSet: SetChars; index: longint): Char;
var
	aChar: Char;
	i: longint = -1;
begin
	for aChar in aSet do begin
		inc (i);
		if i = index then begin
			result := aChar;
			exit;
		end;
	end;
end;

	function kinSetToString (kinSet: KinSetType): string;
	var
		s: string;
		rel: KinTypes;
	begin
		s := '';
		for rel := kFirstKinInEnum to kLastKinInEnum do
			if rel in kinSet then
				if length (s) = 0 then
					s := str_kinship[rel]
				else
					s := s + ',' + str_kinship[rel];
		result := s;
	end;
	
	function fieldSetToString (fieldSet: FieldSetType): string;
	var
		s: string;
		fd: FieldNamesTypes;
	begin
		s := '';
		for fd := low(FieldSetType) to high(FieldSetType) do
			if fd in fieldSet then
				if length (s) = 0 then
					s := str_FieldNames[fd]
				else
					s := s + ',' + str_FieldNames[fd];
		result := s;
	end;
	
	function findPartner (pRelative: pRelativeType; firstUnion: boolean; out rank: longint): pRelativeType;
	var
		i: longint = 1;
	begin
		{a person with no union has no partner}
		if (pRelative = nil) or (pRelative^.nUnions <= 0) then begin
			findPartner := nil;
			rank := 0;
			exit;
		end;
		if firstUnion then begin
			findPartner := getPartner (pRelative, 1);
			rank := 1;
		end else begin
		// last partner
			findPartner := nil;
			while (i < min (kMaxNbUnion, pRelative^.nUnions)) and (getPartner (pRelative, i + 1) <> nil) do
				i := i + 1;
			if (i >= 1) then
				findPartner := getPartner (pRelative, i);
			rank := i;
		end;
		
	end;

	function initDebugFile: boolean;
	begin
		initDebugFile := true;
		if gRunFromIDE then
		begin
			initDebugFile := false;
			if openFileOut('debugFile.txt', 'gDEBUGFILE', gDebugFile, kAsyncFalse) then
			begin
				initDebugFile := true;
				if not openFileOut('debugFertilityFile.txt', 'gDEBUGFERTFILE', gDebugFertFile, kAsyncFalse) then begin
					writeAndWaitConst(['===> ERROR: Error opening debugFertilityFile']);
					exit;
				end;
			end
			else begin
				writeAndWaitConst(['===> ERROR: Error opening debug file. Stopping...']);
				exit;
			end;
		end;
	end;

	function substituteChar(c1, c2: char; s: string): string;
	var
		i: integer;
	begin
		while Pos (c1, s) > 0 do begin
			i := Pos (c1, s);
			s[i] := c2;
		end;
		substituteChar := s;
	end;

	function stripChar (c: char; s: string): string;
	var
		i, ls: integer;
	begin
		while Pos (c, s) > 0 do begin
			i := Pos (c, s);
			ls := length (s);
			if ( i = ls ) then begin
				s := copy (s, 1, i-1);
			end
			else begin
				s := copy (s, 1, i-1) + copy (s, i+1, ls-i);
			end;
		end;
		stripChar := s;
	end;
	
	function checkCode ( aCommand: string; code: word ): boolean;
	begin
		if code <> 0 then begin
			writeAndWaitConst(['===> ERROR: Error ', aCommand, ' ', code]);
			checkCode := FALSE;
		end else
			checkCode := TRUE;
	end;
	
	function checkDir ( sDir: string ): boolean;
	begin
		checkDir := true;
		If Not DirectoryExists(sDir) then
			If Not CreateDir (sDir) Then
				checkDir := false;
	end;
	
	function checkDirResult (): boolean;
	begin
		if g_GENPARAM.WRITE_FOLDER.value and (gMainPathToResult = gPathToResult) then begin
			gPathToResult := gPathToResult + g_FileName.value + '_results' + pathDelim ;
		end;
		checkDirResult := checkDir (gPathToResult);
	end;

	function fileExist ( s: string; writeState: boolean ): boolean;
	var
		f: TextFile; {this function is normally called only by the main thread.
						If this is not the case, it should be made thread protected, or used
						in an async call}
						
	begin
		if ( s = '' ) then begin
			fileExist := false;
			exit;
		end;
{$I-}
		if ( writeState ) then begin
			if checkDirResult () then begin
				IOResult;
				assignFile (f, gPathToResult + s);
			end else begin
				fileExist := false;
				exit;
			end;
		end else begin
			IOResult;
			assignFile (f, gPathToConfig + s);
		end;
		
		reset(f);
{$I+}

		if ( IOResult = 0 ) then begin
			fileExist := true;
			close(f);
		end else fileExist := false;
	end;

	procedure writeKeysHeader;
	var
		mess: string;
	begin
		if not RP.wkey then
			exit;
		mess := 'nKey' + tab;
		if RP.wKeyAgeUnion then begin
			mess := mess + 'indAgeUnion' + tab;
			mess := mess + 'valAgeUnion' + tab;
		end;
		if RP.wKeyCelibacy then begin
			mess := mess + 'indCelibacy' + tab;
			mess := mess + 'valCelibacy' + tab;
		end;
		if RP.wKeyStdCel then begin
			mess := mess + 'indStdCel' + tab;
			mess := mess + 'valStdCel' + tab;
		end;
		if RP.wKeyFertAmeno then begin
			mess := mess + 'indFertAmeno' + tab;
			mess := mess + 'valFertAmeno' + tab;
		end;
		if RP.wKeyFertControl then begin
			mess := mess + 'indFertControl' + tab;
			mess := mess + 'valFertControl' + tab;
		end;
		if RP.wKeyFertSeparation then begin
			mess := mess + 'indFertSeparation' + tab;
			mess := mess + 'valFertSeparation' + tab;
		end;
		if RP.wKeyFertContrUseAfterUnion then begin
			mess := mess + 'indFertContrUseAfterUnion' + tab;
			mess := mess + 'valFertContrUseAfterUnion' + tab;
		end;
		// strip last tab
		Mess := Copy(Mess, 1, length(Mess)-1);
		aWriteLn(gOutFileIndivKeys, [Mess], true);
	end;
	
	procedure writeKeys;
	var
		mess: string;
	begin
		if not RP.wkey then exit;
		RP.key := RP.key + 1;
		mess := IntToStr(RP.key) + tab;
		if RP.wKeyAgeUnion then begin
			mess := mess + IntToStr(RP.indAgeUnion) + tab;
			mess := mess + FloatToStr(RP.valAgeUnion) + tab;
		end;
		if RP.wKeyCelibacy then begin
			mess := mess + IntToStr(RP.indCelibacy) + tab;
			mess := mess + FloatToStr(RP.valCelibacy) + tab;
		end;
		if RP.wKeyStdCel then begin
			mess := mess + IntToStr(RP.indStdCel) + tab;
			mess := mess + FloatToStr(RP.valStdCel) + tab;
		end;
		if RP.wKeyFertAmeno then begin
			mess := mess + IntToStr(RP.indFertAmeno) + tab;
			mess := mess + FloatToStr(RP.valFertAmeno) + tab;
		end;
		if RP.wKeyFertControl then begin
			mess := mess + IntToStr(RP.indFertControl) + tab;
			mess := mess + FloatToStr(RP.valFertControl) + tab;
		end;
		if RP.wKeyFertSeparation then begin
			mess := mess + IntToStr(RP.indFertSeparation) + tab;
			mess := mess + FloatToStr(RP.valFertSeparation) + tab;
		end;
		if RP.wKeyFertContrUseAfterUnion then begin
			mess := mess + IntToStr(RP.indFertContrUseAfterUnion) + tab;
			mess := mess + FloatToStr(RP.valFertContrUseAfterUnion) + tab;
		end;
		// strip last tab
		Mess := Copy(Mess, 1, length(Mess)-1);
		aWriteLn(gOutFileIndivKeys, [Mess], true);
	end;
	
	function openFileKeys: boolean;
	var
		needsKeys: boolean = FALSE;
		stepsKeys: boolean = FALSE;
		fileName: string;
	begin
		openFileKeys := FALSE;
		
		needsKeys := g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO.value or g_GENPARAM.OUTPUT_INDIVIDUAL_KINSHIP_INFO.value;
		RP.wKeyAgeUnion := ( g_GENPARAM.RUNTIME[nStepsUnion_mean].value > 1 );
		RP.wKeyCelibacy := ( g_GENPARAM.RUNTIME[nStepsUnion_prop].value > 1 );
		RP.wKeyStdCel := ( g_GENPARAM.RUNTIME[nStepsUnion_Dev].value > 1 );
		RP.wKeyFertAmeno := ( g_GENPARAM.RUNTIME[nStepsAmeno].value > 1 );
		RP.wKeyFertControl := ( g_GENPARAM.RUNTIME[nStepsContrFert].value > 1 );
		RP.wKeyFertSeparation := ( g_GENPARAM.RUNTIME[nStepsSeparation].value > 1 );
		RP.wKeyFertContrUseAfterUnion := ( g_GENPARAM.RUNTIME[nStepsContrUseAfterUnion].value > 1 );

		stepsKeys := 	RP.wKeyAgeUnion or RP.wKeyCelibacy or RP.wKeyStdCel or RP.wKeyFertAmeno or
						RP.wKeyFertControl or RP.wKeyFertSeparation or RP.wKeyFertContrUseAfterUnion;

		if DemRegimeCollection_VariousCohorts and stepsKeys then begin
			memoWriteLn (['Loops on AgeUnion or freqCel or stdDevUnion or Ameno or ContrFert or Separation or ContrUseAfterUnion...']);
			memoWriteLn (['... are allowed ONLY when there is one set of fertility and union formation parameters (only one cohort demographic regime)']);
			
			g_GENPARAM.RUNTIME[nStepsUnion_mean].value := 1;
			g_GENPARAM.RUNTIME[nStepsUnion_prop].value:= 1;
			g_GENPARAM.RUNTIME[nStepsUnion_Dev].value:= 1;
			g_GENPARAM.RUNTIME[nStepsAmeno].value:= 1;
			g_GENPARAM.RUNTIME[nStepsContrFert].value:= 1;
			g_GENPARAM.RUNTIME[nStepsSeparation].value:= 1;
			g_GENPARAM.RUNTIME[nStepsContrUseAfterUnion].value:= 1;
			stepsKeys := False;
		end;
			
		RP.wkey := needsKeys and stepsKeys;
		
		if RP.wkey then begin
			fileName := stringConcatenate_sep (g_FileName.value, 'KEYS', '_') + '.txt';
			if not openFileOut (fileName, 'gOUTFILEINDIVKEYS', gOutFileIndivKeys, kAsyncFalse) then begin
				RP.wkey := false;
				exit;
			end;
			RP.key := 0;
			writeKeysHeader;
		end;
		openFileKeys := TRUE;
	end;
	
	procedure closeFileKeys;
	begin
		if RP.wkey then gOutFileIndivKeys.Destroy;
	end;
	
	function openFileRead ( s: ansistring; name: string; out f: TFileType ): boolean;
	var
		res: longint;
	begin
		if ( s = '' ) then begin
			openFileRead := false;
			exit;
		end;
		f := TFileType.Create (gPathToConfig + s, res, name, f_reset);
		f.aSync := false;
		
		if ( res = 0 ) then
			openFileRead := true
		else
			openFileRead := false;
	end;
	
	function openFileWriteConfig ( s: ansistring; name: string; out f: TFileType): boolean;
	var
		res: longint;
	begin
		openFileWriteConfig := false;
		if ( s = '' ) then begin
			exit;
		end;
		f := TFileType.Create (gPathToConfig + s, res, name);
		f.aSync := false;
		
		if ( res = 0 ) then
			openFileWriteConfig := true;
	end;
	
	function initAggrKinshipFile (s: string; checkFileExists: boolean): boolean;
	var
		res: longint;
	begin
		initAggrKinshipFile := false;
					
		res := 0;

		s := stringConcatenate_sep (s, 'SIM', '_');
		s := concat(s, '.TXT');
		
		if openFileOut(s, 'gOUTFILEKIN', gOutFileKin, kAsyncFalse) then begin
 			initAggrKinshipFile := true;
		end;
	end;

	function openFileOut(sFichOut: string; name: string; out outFile: TFileType; aSync: boolean = true; mode: fileModes = f_rewrite): boolean;
	// openAndClose will be true for multithreading, when read / write ops will be made async and each ops will open and close the file
	begin
		result := false;
		if not checkDirResult () then begin
			memoWriteLn(['Result directory for: ' + sFichOut + 'does not exist']);
			exit;
		end;

		result := openFileOutWithPath (gPathToResult + sFichOut, name, outFile, aSync, mode);
		if result and (name = 'gDEBUGFILE') and (not gCriticalSectionReady) then begin
			InitCriticalSection(g_CriticalSection);
			gCriticalSectionReady := true;
		end;
	end;
	
	function openFileOutWithPath(sFichOut: string; name: string; out outFile: TFileType; aSync: boolean = true; mode: fileModes = f_rewrite): boolean;
	var
		res: longint;
	begin
		result := false;
		outFile := TFileType.Create (sFichOut, res, name, mode);
		if ( res = 0 ) then
		begin
{$IFDEF LAZARUS_GUI}
			outFile.aSync := aSync;
{$ELSE}
			{kinfertcli has no main window to write through: every file stays open, and the threads
			 write to it directly, one at a time (cWrite, cWriteLn)}
			outFile.aSync := false;
{$ENDIF}
			result := true;
			if aSync and g_GENPARAM.MULTITHREADING.value then
				// we close the file but don't dispose of the file object
				// because we are in multithreading, so all read / write ops
				// will be made in async calls, and each op will open and close the file
				closeFile (outFile.fileHandle);
			exit;
		end;
		outFile.Destroy;
		outFile := nil;
		
		writeAndWaitConst(['===> ERROR: Error, problem writing to: ' + sFichOut]);
	end;
	
	function initSpecificFileOut(sFichOut: string): boolean;
	const
		sEnd = '.txt';
	begin
		result := false;

		if g_GENPARAM.outputs_opt[cmd_outputtomainfile].value then begin
			if ( not openFileOut(sFichOut + '_FERT' + sEnd, 'gMAINOUTFILE', gMainOutFile, kAsyncFalse) ) then
				exit;
		end else begin
			if ( not openFileOut(sFichOut + '_PPR' + sEnd, 'gOUTFILEPPR', gOutFilePPR, kAsyncFalse) ) then
				exit;
			if ( not openFileOut(sFichOut + '_Fec' + sEnd, 'gOUTFILEFEC', gOutFileFec, kAsyncFalse) ) then
				exit;
			if ( not openFileOut(sFichOut + '_AgeMat' + sEnd, 'gOUTFILEAGEMAT', gOutFileAgeMat, kAsyncFalse) ) then
				exit;
		end;			
						
		result := true;
	end;

	procedure closeAllFiles;
		procedure destroyIt (var aFileHandler: TFileType);
		begin
			if aFileHandler <> nil then
				aFileHandler.Destroy;
			aFileHandler := nil;
		end;
	begin
{$I-}
{$IFDEF LAZARUS_GUI}
		if (not Application.Terminated) then
{$ENDIF}
		begin
			destroyIt (gOutFileKin);
			destroyIt (gOutFileIndivFec);
			destroyIt (gOutFileIndivKin);
			destroyIt (gOutFileIndivKin_link);
			destroyIt (gMainOutFile);
			destroyIt (gOutFilePPR);
			destroyIt (gOutFileFec);
			destroyIt (gOutFileAgeMat);
			if gRunFromIDE then begin
				destroyIt (gDebugFile);
				destroyIt (gDebugFertFile);
				if gCriticalSectionReady then begin
					gCriticalSectionReady := false;
					DoneCriticalSection(g_CriticalSection);
				end;
			end;
			//gFiles.Destroy;
			//gFiles := nil;
		end;
		InterLockedExchange (gCloseFilesPending, 0);	{the run thread may go on with the next file of a list}
{$I+}
	end;

	procedure AsyncCloseFiles;
	begin
{$IFDEF LAZARUS_GUI}
		InterLockedExchange (gCloseFilesPending, 1);
		Application.QueueAsyncCall(@KinFertForm.myCloseFiles, {%H-}PtrInt(nil));
{$ELSE}
		closeAllFiles;	{no event loop to queue it on}
{$ENDIF}
	end;

	procedure waitForQueuedClose;
	{(30 November 2026). AsyncCloseFiles hands closeAllFiles to the main thread, behind the
	 writes already queued, and returns at once. In a list of settings files the run thread went
	 on with the next file, which opened its debug files and initialised g_CriticalSection again,
	 before the main thread had run the close of the previous file. The late close then closed the
	 debug files of the new run and destroyed the critical section; the close at the end of that
	 run destroyed it a second time, which stopped the program on macOS with an exception in
	 DoneCriticalSection (seen at the end of the fifth run of COLLECTION_KDS_TFR5to1). The run
	 thread now waits, before each file, until the close queued by the previous one has run.}
	const
		kMaxWait = 6000;	{times 10 ms: one minute}
	var
		i: longint;
	begin
		i := 0;
		while (InterLockedCompareExchange (gCloseFilesPending, 0, 0) <> 0) and (i < kMaxWait) do begin
			Sleep (10);
			Inc (i);
		end;
		if i >= kMaxWait then
			memoWriteLn (['===> The files of the previous run were still open after one minute; the run goes on']);
	end;

	procedure writeDebugOld (const Args: Array of const);
	var
		f: TFileType;
		res: longint;
		fileName: string;
	begin
		fileName := gPathToResult + 'debugFile.txt';
		if checkDirResult () then begin
			if FileExists(fileName) then
				f := TFileType.Create (fileName, res, 'DEBUG_FILE', f_append)
			else
				f := TFileType.Create (fileName, res, 'DEBUG_FILE', f_rewrite);
			f.aSync := false;
			if res <> 0 then
				bWriteLn (f, Args);

			f.Destroy;
		end;
	end;

	procedure writeAndWaitConst (const Args: Array of const);
	begin
		writeAndWait(cStringOf(Args));
	end;
	
	procedure writeAndWait (s: string);
	{The name is historical. It waited for a keypress when the program could be started from
	 a terminal, which it no longer can, so nothing here waits for anything. What it does now
	 is write the message to the memo, copy it to the debug file when running from the IDE,
	 light the error indicator, and hand the message to Verification so that it is counted and
	 printed in verification.txt at the end of the run instead of scrolling away in the memo.

	 The readLn branch is gone. It was compiled only without LAZARUS_GUI, and a build without
	 the GUI would block on a terminal that is not there.}
	begin
		if messageShown (s) then begin
			memoWriteLnNoLimit (s);
			if gRunFromIDE then
				if gDebugFile <> nil then begin
					EnterCriticalSection (g_CriticalSection);
					bWriteLn (gDebugFile, [s]);
					LeaveCriticalSection (g_CriticalSection);
				end;
		end;
		gDebugError := TRUE;
		if (gProblemReporter <> nil) then
			gProblemReporter (s);
	end;

	procedure fileScreenWrite (outFile: TFileType; const Args: Array of const; writeToFile: boolean = true);
	var
		s: string;
	begin
		if (g_silentMode) then exit;
		
		s := cStringOf(Args);
		memoWrite ([s]);
		if (writeToFile) then
			cWrite (outFile, s);
	end;
	
	procedure fileScreenWriteLn (
					outFile: TFileType;
					const Args: Array of const;
					colType: inColumnType = col_none;
					writeToFile: boolean = true;
					writeToScreen: boolean = true);
	var
		s: string;
	begin
		if (g_silentMode) then exit;
		
		if (colType = col_header) then
			SetLength (g_lnColumns, 100);
		
		if writeToScreen then begin
			// format for screen writing
			s := cStringOf(Args, colType);
			memoWriteLn ([s]);
		end;
		if (writeToFile) then begin
			// file writing does not need formatting
			s := cStringOf(Args);
		{$I-}
			cWriteLn (outFile, s);
		{$I+}
		end;
	end;
	
	procedure EndTableWithHeader;
	begin
		SetLength (g_lnColumns, 0)
	end;
	
	procedure cWrite (outFile: TFileType; s: string = '');
	begin
		if (outFile = nil) or (not outFile.fileOpenToWrite) then exit;
		if s <> '' then outFile.writtenTo := true;
{$IFDEF LAZARUS_GUI}
		if g_GENPARAM.MULTITHREADING.value and outFile.aSync then begin
			KinFertForm.myWrite (outFile, s)
		end else
		{$I-}
			write (outFile.fileHandle, s);
		{$I+}
{$ELSE}
		EnterCriticalSection (gConsoleCriticalSection);
		{$I-}
		write (outFile.fileHandle, s);
		{$I+}
		LeaveCriticalSection (gConsoleCriticalSection);
{$ENDIF}

	end;
	
	procedure cWriteLn (outFile: TFileType; s: string = '');
	begin
		if (outFile = nil) or (not outFile.fileOpenToWrite) then exit;
		if s <> '' then outFile.writtenTo := true;
{$IFDEF LAZARUS_GUI}
		if g_GENPARAM.MULTITHREADING.value and outFile.aSync then begin
			KinFertForm.myWriteLn (outFile, s)
		end else
		{$I-}
			writeLn (outFile.fileHandle, s);
		{$I+}
{$ELSE}
		EnterCriticalSection (gConsoleCriticalSection);
		{$I-}
		writeLn (outFile.fileHandle, s);
		{$I+}
		LeaveCriticalSection (gConsoleCriticalSection);
{$ENDIF}

	end;
	
	procedure bWrite (outFile: TFileType; const Args: Array of const; minFloatDigitsInFile: longint = 5);
	// minFloatDigitsInFile is the minimum value of digits for the fractional part in a file
	// the value can be incremented using the FLOATING_POINT_PRECISION parameter in OUTPUT pane
	var
		s: string;
	begin
		s := cStringOf(Args, col_none, minFloatDigitsInFile);
		cWrite (outFile, s);
	end;
	
	procedure bWriteLn (outFile: TFileType; const Args: Array of const; minFloatDigitsInFile: longint = 5);
	// minFloatDigitsInFile is the minimum value of digits for the fractional part in a file
	// the value can be incremented using the FLOATING_POINT_PRECISION parameter in OUTPUT pane
	var
		s: string;
	begin
		s := cStringOf(Args, col_none, minFloatDigitsInFile);
		cWriteLn (outFile, s);
	end;
	
	procedure aWriteAll (s: string);
	begin
		if (g_silentMode) then exit;
		
		if g_GENPARAM.FERTILITY.value then begin
			if g_GENPARAM.outputs_opt[cmd_outputtomainfile].value then begin
				cWrite (gMainOutFile, s);
			end else begin
				cWrite (gOutFilePPR, s);
				cWrite (gOutFileFec, s);
				cWrite (gOutFileAgeMat, s);
			end;
		end;
		if g_GENPARAM.KINSHIP.value and g_GENPARAM.OUTPUT_AGGREGATE_KINSHIP.value then
			cWrite (gOutFileKin, s);
	end;
	
	procedure aWriteLnAll (s: string);
	begin
		if (g_silentMode) then exit;

		if g_GENPARAM.FERTILITY.value then begin
			if g_GENPARAM.outputs_opt[cmd_outputtomainfile].value then begin
				cWriteLn (gMainOutFile, s);
			end else begin
				cWriteLn (gOutFilePPR, s);
				cWriteLn (gOutFileFec, s);
				cWriteLn (gOutFileAgeMat, s);
			end;
		end;
		if g_GENPARAM.KINSHIP.value and g_GENPARAM.OUTPUT_AGGREGATE_KINSHIP.value then
			cWriteLn (gOutFileKin, s);
	end;
	
	procedure multWrite (const outs: Array of const; const Args: Array of const);
	var
		i: longint;
		nf: longint = 1;
	begin
		if (g_silentMode) then exit;

		if g_GENPARAM.outputs_opt[cmd_outputtomainfile].value then
		begin
			aWrite(gMainOutFile, Args); 
		end else begin
			for i:=0 to High(outs) do 
			begin
				case outs[i].vType of 
					vtPointer :
						begin
							//nf := gFiles.new ('');
							if (nf >= 0) then begin
								//gFiles.get (nf).fileHandle := TextFile(outs[i].vPointer^);
								//aWrite(gFiles.get (nf), Args);
								aWrite(TFileType(outs[i].vPointer^), Args);
							end;
						end;
					else
						;
				end;
			end;
		end;
	end;

	procedure multWriteLn (const outs: Array of const; const Args: Array of const);
	var
		i: longint;
		nf: longint = 1;
	begin
		if (g_silentMode) then exit;

		if g_GENPARAM.outputs_opt[cmd_outputtomainfile].value then
		begin
			aWriteLn(gMainOutFile, Args); 
		end else begin
			for i:=0 to High(outs) do 
			begin
				case outs[i].vType of 
					vtPointer :
						begin
							//nf := gFiles.new ('');
							if (nf >= 0) then begin
								//gFiles.get (nf).fileHandle := TextFile(outs[i].vPointer^);
								//aWriteLn(gFiles.get (nf), Args);
								aWriteLn(TFileType(outs[i].vPointer^), Args);
							end;
						end;
					else
						;
				end;
			end;
		end;
	end;
	
	procedure aWrite (outFile: TFileType; const Args: Array of const; forceFile: boolean = false);
	var
		s: string;
	begin
		if ( (g_silentMode) or (g_GENPARAM.OUTPUT_AGGREGATE_FERTILITY.value = false) ) and not forceFile then exit;

		s := cStringOf(Args);
		if g_GENPARAM.outputs_opt[cmd_outputtomainfile].value and not forceFile then
		begin
			cWrite (gMainOutFile, s);
		end else
		begin
			cWrite (outFile, s);
		end;
	end;
	
	procedure aWriteLn (outFile: TFileType; const  Args: Array of const; forceFile: boolean = false);
	var
		s: string;
	begin
		if ( (g_silentMode) or (g_GENPARAM.OUTPUT_AGGREGATE_FERTILITY.value = false) ) and not forceFile then exit;

		s := cStringOf(Args);
		if g_GENPARAM.outputs_opt[cmd_outputtomainfile].value and not forceFile then
		begin
			cWriteLn (gMainOutFile, s);
		end else
		begin
			cWriteLn (outFile, s);
		end;
	end;
	

	procedure myHalt (const Args: Array of const);
	var
			s: string;
	begin
		s := cStringOf(Args);
		if s = '' then
			s := 'an error from which the run cannot continue';
{$IFNDEF LAZARUS_GUI}
		writeAndWait (s);
{$ENDIF}
		raise EKinFertStop.Create (s);
	end;

	{The log. In KinFert it goes to the memo of the main window. In kinfertcli it goes to the
	 terminal and, when kinfertcli was given -log, to that file too; the worker threads of a
	 multithreaded run write it one line at a time.}
{$IFNDEF LAZARUS_GUI}
	{THE MAIN STEPS ON THE TERMINAL. With kinfertcli -q the log is not written to the terminal, but a
	 few of its lines are, shortened and with the time: the file started, the start-up of the regimes
	 and each cohort whose ratios have been adjusted, the fertility part, the pool of women, the
	 simulation of the trees (with its progress at most once a minute), the zipping, the verification
	 and the end. The lines are recognised by their beginning, so a message reworded elsewhere is
	 simply no longer shown here.}
	var
		gLastProgressStep: TDateTime = 0;

	function textAfter (const line, marker: string): string;
	var
		p: longint;
	begin
		p := Pos (marker, line);
		if (p = 0) then result := '' else result := Trim (Copy (line, p + length (marker), length (line)));
	end;

	procedure writeStep (const s: string);
	begin
		writeLn (FormatDateTime ('hh:nn:ss', Now), '  ', s);
		flush (output);
	end;

	procedure stepOfLine (const line: string);
	var
		t: string;
	begin
		if (Pos ('Running: ', line) = 1) then
			writeStep ('Run of ' + textAfter (line, 'Running: '))
		else if (Pos ('===> ERROR', line) = 1) then
			writeStep (line)
		else if (Pos ('Demographic regimes init...', line) = 1) then
			writeStep ('Demographic regimes: start-up, with the searches for the targets...')
		else if (Pos ('Demographic regimes init ended', line) = 1) then
			writeStep ('Demographic regimes: ready')
		else if (Pos ('Demographic regimes: ', line) = 1) then
			writeStep (line)
		else if (Pos ('PPR adjustment, cohort ', line) = 1) then begin
			t := textAfter (line, 'PPR adjustment, cohort ');
			if (Pos (':', t) > 0) then t := Copy (t, 1, Pos (':', t) - 1);
			writeStep ('   PPR target, cohort ' + t + ': done')
		end else if (Pos ('General fertility', line) = 1) then
			writeStep ('Fertility of the cohort simulated...')
		else if (Pos ('Number of women simulated in that step: ', line) = 1) then
			writeStep ('   fertility done, ' + textAfter (line, 'step: ') + ' women')
		else if (Pos ('Init cohort of women possible mothers', line) > 0) then
			writeStep ('Pool of women: building...')
		else if (Pos ('Memory, the pool of women and its indices built: ', line) = 1) then
			writeStep ('Pool of women: built, ' + textAfter (line, 'built: '))
		else if (Pos (' threads used, each with: ', line) > 0) then
			writeStep ('Kinship: simulating the trees, ' + line)
		else if (Pos ('trees per second)', line) > 0) then begin
			if (Now - gLastProgressStep > 1 / (24 * 60)) then begin
				gLastProgressStep := Now;
				writeStep ('   ' + line);
			end;
		end else if (Pos ('simulateKinship in total lasted: ', line) > 0) then
			writeStep ('Kinship: done in ' + textAfter (line, 'lasted: '))
		else if (Pos ('zipping genealogies file...', line) = 1) then
			writeStep ('Zipping the genealogy file...')
		else if (Pos (' checks ran, ', line) > 0) then
			writeStep ('Verification: ' + line)
		else if (Pos ('Total main computation lasted: ', line) > 0) then
			writeStep ('Run done in ' + textAfter (line, 'lasted: '))
		else if (Pos ('Finished: ', line) = 1) then
			writeStep ('Finished')
		else if (Pos ('Stopped: ', line) = 1) then
			writeStep ('STOPPED');
	end;

	procedure consoleStep (const s: string);
	begin
		if gConsoleSilent or not gConsoleQuiet then exit;
		EnterCriticalSection (gConsoleCriticalSection);
		writeStep (s);
		LeaveCriticalSection (gConsoleCriticalSection);
	end;

	procedure consoleWrite (const s: string; newLine: boolean);
	begin
		EnterCriticalSection (gConsoleCriticalSection);
		if not gConsoleQuiet and not gConsoleSilent then
			if newLine then writeLn (s) else write (s);
		gConsoleLine := gConsoleLine + s;
		if newLine then begin
			if gConsoleQuiet and not gConsoleSilent then
				stepOfLine (Trim (gConsoleLine));
			if (gConsoleRunLog = nil) then gConsoleRunLog := TStringList.Create;
			gConsoleRunLog.Add (gConsoleLine);
			gConsoleLine := '';
		end;
		LeaveCriticalSection (gConsoleCriticalSection);
	end;
{$ENDIF}

	{THE LIMIT ON REPEATED ERROR MESSAGES. A message reached once per woman, per month or per
	 child can write millions of lines: a run with a cohort file did, in November 2026, and the
	 log window spent hours on them. Each error or warning (a line that starts with ===>, and
	 every message given to writeAndWait) is written at most kMessageRepeatsShown times. Two
	 messages count as the same when they differ only in their numbers. At the limit one line
	 says that the further ones are counted, and messageLimitReport, at the end of the run,
	 gives the number of each, with the first one in full. The checks of Verification have
	 their own limit: their first failure only, the rest counted in verification.txt.}
	const
		kMessageRepeatsShown = 20;
		kMessageKeys = 500;	{beyond that many different messages, they are all written}
		kMessageKeyLength = 160;
	var
		gMessageLimitLock: TRTLCriticalSection;
		gMessageKey: array [0 .. kMessageKeys - 1] of string;
		gMessageFirst: array [0 .. kMessageKeys - 1] of string;
		gMessageCount: array [0 .. kMessageKeys - 1] of int64;
		gMessageKeysUsed: longint = 0;

	procedure memoWriteLnNoLimit (const s: string);
	begin
{$IFDEF LAZARUS_GUI}
		KinFertForm.doMemoWriteLn(s);
{$ELSE}
		consoleWrite (s, true);
{$ENDIF}
	end;

	function messageKey (const s: string): string;
	{the message with every run of digits replaced by one #}
	var
		i: longint;
		inDigits: boolean;
	begin
		result := '';
		inDigits := false;
		for i := 1 to length (s) do begin
			if s[i] in ['0'..'9'] then begin
				if not inDigits then result := result + '#';
				inDigits := true;
			end else begin
				result := result + s[i];
				inDigits := false;
			end;
			if length (result) >= kMessageKeyLength then break;
		end;
	end;

	function messageShown (const s: string): boolean;
	var
		key: string;
		ind: longint;
		atLimit: boolean;
	begin
		result := true;
		atLimit := false;
		key := messageKey (s);
		EnterCriticalSection (gMessageLimitLock);
		ind := 0;
		while (ind < gMessageKeysUsed) and (gMessageKey [ind] <> key) do
			Inc (ind);
		if (ind = gMessageKeysUsed) then begin
			if (gMessageKeysUsed < kMessageKeys) then begin
				gMessageKey [ind] := key;
				gMessageFirst [ind] := s;
				gMessageCount [ind] := 0;
				Inc (gMessageKeysUsed);
			end else
				ind := -1;
		end;
		if (ind >= 0) then begin
			Inc (gMessageCount [ind]);
			result := (gMessageCount [ind] <= kMessageRepeatsShown);
			atLimit := (gMessageCount [ind] = kMessageRepeatsShown + 1);
		end;
		LeaveCriticalSection (gMessageLimitLock);
		if atLimit then
			memoWriteLnNoLimit ('===> The message above has now come ' + IntToStr (kMessageRepeatsShown + 1) +
				' times. The further ones are not written, only counted; their number is given at the end of the run.');
	end;

	procedure messageLimitReset;
	begin
		EnterCriticalSection (gMessageLimitLock);
		gMessageKeysUsed := 0;
		LeaveCriticalSection (gMessageLimitLock);
	end;

	procedure messageLimitReport;
	var
		ind, nRepeated: longint;
		lines: array of string = nil;
	begin
		EnterCriticalSection (gMessageLimitLock);
		nRepeated := 0;
		for ind := 0 to gMessageKeysUsed - 1 do
			if (gMessageCount [ind] > kMessageRepeatsShown) then begin
				setLength (lines, nRepeated + 1);
				lines [nRepeated] := '   ' + IntToStr (gMessageCount [ind]) + ' times, ' +
					IntToStr (kMessageRepeatsShown) + ' written. The first: ' + gMessageFirst [ind];
				Inc (nRepeated);
			end;
		gMessageKeysUsed := 0;
		LeaveCriticalSection (gMessageLimitLock);
		if (nRepeated = 0) then exit;
		memoWriteLnNoLimit ('Messages repeated in this run beyond the ' + IntToStr (kMessageRepeatsShown) +
			' written of each (messages that differ only in their numbers count as one):');
		for ind := 0 to nRepeated - 1 do
			memoWriteLnNoLimit (lines [ind]);
		setLength (lines, 0);
	end;

	procedure memoWrite (const Args: Array of const);
	begin
{$IFDEF LAZARUS_GUI}
		KinFertForm.doMemoWrite(cStringOf(Args));
{$ELSE}
		consoleWrite (cStringOf(Args), false);
{$ENDIF}
	end;

	procedure memoWriteLn (const Args: Array of const);
	var
		s: string;
	begin
		s := cStringOf(Args);
		{an error or a warning goes through the limit on repeated messages; the rest of the log does not}
		if (copy (s, 1, 4) = '===>') and not messageShown (s) then exit;
		memoWriteLnNoLimit (s);
	end;

	procedure FlushIO;
	begin
{$IFDEF LAZARUS_GUI}
		KinFertForm.AsyncFlushString;
{$ELSE}
		flush (output);
{$ENDIF}
	end;

{$IFNDEF LAZARUS_GUI}
	{the counterpart of the Save log of the main window, which saves the memo: what the run wrote}
	procedure consoleSaveRunLog (const fileName: string);
	begin
		EnterCriticalSection (gConsoleCriticalSection);
		if (gConsoleLine <> '') then begin
			if (gConsoleRunLog = nil) then gConsoleRunLog := TStringList.Create;
			gConsoleRunLog.Add (gConsoleLine);
			gConsoleLine := '';
		end;
		if (gConsoleRunLog <> nil) then
			try
				gConsoleRunLog.SaveToFile (fileName);
			except
				on E: Exception do
					writeLn ('===> WARNING: the log could not be saved to ', fileName, ': ', E.Message);
			end;
		LeaveCriticalSection (gConsoleCriticalSection);
	end;

	procedure consoleClearRunLog;
	begin
		EnterCriticalSection (gConsoleCriticalSection);
		if (gConsoleRunLog <> nil) then gConsoleRunLog.Clear;
		gConsoleLine := '';
		LeaveCriticalSection (gConsoleCriticalSection);
	end;
{$ENDIF}

	function str_float (float: double; minFloatDigitsInFile: longint = 0): string;
	{Reads the output-format parameters through the accessors in Declarations.pas rather than
	 directly, because they are nil until initGeneralCmd has run. This routine is reached from
	 contextToString in Verification.pas whenever a check is given a number as context, and
	 checks now fire during initialisation, so a direct dereference here would be an access
	 violation rather than a message.}
	begin
		{always with decimals: the switch of whole-number ages applies to ages only (str_age).
		 Applied here it truncated the shares of the heirs (0.5 written 0) and the numbers of the
		 log and of verification.txt.}
			result := FloatToStrF(	float, ffFixed,
									outputFloatingPrecision,
									max (minFloatDigitsInFile, outputFloatingDigits),
									gFormatSettings)
	end;
	
//   OUTPUT_INDIVIDUAL_AGE_FLOAT applies only to the ages at union and at
//   the end of each union of the kinship file (str_age). The other ages of the kinship file and all
//   the ages of the fertility file are always written with decimals. Decide whether OFF should
//   apply to every age column of both files; if so, write those columns with str_age.
	function str_age (age: double; minFloatDigitsInFile: longint = 0): string;
	{Used for the ages at union and at the end of each union of the kinship file. The other ages
	 of the individual files are written with decimals whatever the switch.}
	begin
		if outputAgesAsFloat then
			result := str_float (age, minFloatDigitsInFile)
		else
			result := IntToStr (trunc (age));
	end;

	procedure writeArrayOfDouble (outFile: TFileType; sep: string; const ad: Array of double);
	var
		ind, len: longint;
	begin
		len := length (ad) - 1;
		if len = 0 then sep := '';
		for ind := 0 to len do
			bWrite(outFile, [ad[ind], sep])
	end;

	procedure writeLnArrayOfDouble (outFile: TFileType; sep: string; const ad: Array of double);
	begin
		writeArrayOfDouble (outFile, sep, ad);
		cWriteLn(outFile)
	end;
	
	procedure writeArrayOfDoubleOffset (outFile: TFileType; sep: string; const ad: Array of double; offset: longint);
	var
		ind, len: longint;
	begin
		len := length (ad) - 1 - offset;
		if len = 0 then sep := '';
		for ind := 0 to len do
			bWrite(outFile, [ad[ind + offset], sep])
	end;

	procedure writeLnArrayOfDoubleOffset (outFile: TFileType; sep: string; const ad: Array of double; offset: longint);
	begin
		writeArrayOfDoubleOffset (outFile, sep, ad, offset);
		cWriteLn(outFile)
	end;
		
	{ --------------------------------------------------------------------------------
	  dumpArray

	  A debugging convenience. Writes one array to <results>/<name>.txt as two tab
	  separated rows: the indices on the first, the values on the second. The file
	  opens directly in a spreadsheet and is rewritten on every call.

	  firstIndex labels the first column. An open array parameter always starts at 0
	  inside the procedure, whatever the caller's declaration, so for a static array
	  over a subrange pass its low bound:
	      dumpArray ('gFecundability', gFecundability, kMinAgeFert);
	      dumpArray ('gDistrib_fecundability', gDistrib_fecundability);

	  Doubles are written at full precision with a decimal POINT, because Init.pas
	  sets gFormatSettings.DecimalSeparator to '.'. A spreadsheet configured for a
	  decimal comma has to be told so on import.

	  Main thread only, like writeState: it opens its own file with aSync false.
	  Tabs inside string values are replaced by spaces so the columns stay aligned.
	  -------------------------------------------------------------------------------- }
	procedure dumpArray_strings (name: string; const s: Array of string; firstIndex: longint = 0);
	var
		ind, res, val: longint;
		f: TFileType;
	begin
		if length (s) = 0 then begin
			memoWriteLn (['dumpArray: ', name, ' has no elements, nothing written']);
			exit;
		end;
		if not checkDirResult () then exit;
		f := TFileType.Create (gPathToResult + name + '.txt', res, 'DUMPARRAY');
		if (res = 0) then begin
			f.aSync := false;
			bWrite (f, ['index', tab, name]);
			cWriteLn (f);
			for ind := 0 to length (s) - 1 do begin
				val := firstIndex + ind;
				bWrite (f, [val, tab, s[ind]]);
				cWriteLn (f);
			end;
		end;
		f.Destroy;
	end;

	procedure dumpArray (name: string; const a: Array of double; firstIndex: longint = 0);
	var
		s: Array of string;
		ind: longint;
	begin
		setLength (s, length (a));
		for ind := 0 to length (a) - 1 do
			s[ind] := floatToStrF (a[ind], ffGeneral, 15, 0, gFormatSettings);
		dumpArray_strings (name, s, firstIndex);
	end;

	procedure dumpArray (name: string; const a: Array of longint; firstIndex: longint = 0);
	var
		s: Array of string;
		ind: longint;
	begin
		setLength (s, length (a));
		for ind := 0 to length (a) - 1 do
			s[ind] := intToStr (a[ind]);
		dumpArray_strings (name, s, firstIndex);
	end;

	procedure dumpArray (name: string; const a: Array of boolean; firstIndex: longint = 0);
	var
		s: Array of string;
		ind: longint;
	begin
		setLength (s, length (a));
		for ind := 0 to length (a) - 1 do
			if a[ind] then s[ind] := 'TRUE' else s[ind] := 'FALSE';
		dumpArray_strings (name, s, firstIndex);
	end;

	procedure dumpArray (name: string; const a: Array of char; firstIndex: longint = 0);
	var
		s: Array of string;
		ind: longint;
	begin
		setLength (s, length (a));
		for ind := 0 to length (a) - 1 do
			s[ind] := a[ind];
		dumpArray_strings (name, s, firstIndex);
	end;

	procedure dumpArray (name: string; const a: Array of string; firstIndex: longint = 0);
	var
		s: Array of string;
		ind: longint;
	begin
		setLength (s, length (a));
		for ind := 0 to length (a) - 1 do
			s[ind] := substituteChar (tab, ' ', a[ind]);
		dumpArray_strings (name, s, firstIndex);
	end;

	procedure writeArrayOfLongint (outFile: TFileType; sep: string; const al: Array of longint);
	var
		ind, len: longint;
	begin
		len := length (al) - 1;
		if len = 0 then sep := '';
		for ind := 0 to len do begin
			bWrite(outFile, [al[ind], sep]);
		end;
	end;

	procedure writeLnArrayOfLongint (outFile: TFileType; sep: string; const al: Array of longint);
	begin
		writeArrayOfLongint (outFile, sep, al);
		cWriteLn(outFile);
	end;

	procedure writeArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	var
		ind, len: longint;
	begin
		len := length (ad) - 1;
		if len = 0 then sep := '';
		for ind := 0 to len do
			with ad[ind] do begin
				if not removeOptional or not optional then begin
					bWrite(outFile, [name, sep]);
					bWrite(outFile, [value, sep]);
				end;
			end;
	end;

	procedure writeLnArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	begin
		writeArrayOfDoubleName (outFile, sep, ad, removeOptional);
		cWriteln(outFile);
	end;
	
	procedure write_Name_ArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	var
		ind, len: longint;
	begin
		len := length (ad) - 1;
		if len = 0 then sep := '';
		for ind := 0 to len do
			with ad[ind] do begin
				if not removeOptional or not optional then
					bWrite(outFile, [name, sep]);
			end;
	end;

	procedure writeLn_Name_ArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	begin
		write_Name_ArrayOfDoubleName (outFile, sep, ad, removeOptional);
		cWriteln(outFile);
	end;
	
	procedure write_Value_ArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	var
		ind, len: longint;
	begin
		len := length (ad) - 1;
		if len = 0 then sep := '';
		for ind := 0 to len do
			with ad[ind] do begin
				if not removeOptional or not optional then
					bWrite(outFile, [value, sep]);
			end;
	end;

	procedure writeLn_Value_ArrayOfDoubleName (outFile: TFileType; sep: string; const ad: Array of doubleName; removeOptional: boolean = false);
	begin
		write_Value_ArrayOfDoubleName (outFile, sep, ad, removeOptional);
		cWriteln(outFile);
	end;
	

	procedure writeArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);
	var
		ind, len: longint;
	begin
		len := length (al) - 1;
		if len = 0 then sep := '';
		for ind := 0 to len do
			with al[ind] do begin
				if not removeOptional or not optional then begin
					bWrite(outFile, [name, sep]);
					bWrite(outFile, [value, sep]);
				end;
			end;
	end;

	procedure writeLnArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);
	begin
		writeArrayOfLongintName (outFile, sep, al, removeOptional);
		cWriteln(outFile);
	end;
	

	procedure write_Name_ArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);
	var
		ind, len: longint;
	begin
		len := length (al) - 1;
		if len = 0 then sep := '';
		for ind := 0 to len do
			with al[ind] do begin
				if not removeOptional or not optional then
					bWrite(outFile, [name, sep]);
			end;
	end;

	procedure writeLn_Name_ArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);
	begin
		write_Name_ArrayOfLongintName (outFile, sep, al, removeOptional);
		cWriteln(outFile);
	end;
	
	procedure write_Value_ArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);
	var
		ind, len: longint;
	begin
		len := length (al) - 1;
		if len = 0 then sep := '';
		for ind := 0 to len do
			with al[ind] do begin
				if not removeOptional or not optional then
					bWrite(outFile, [value, sep]);
			end;
	end;

	procedure writeLn_Value_ArrayOfLongintName (outFile: TFileType; sep: string; const al: Array of longintName; removeOptional: boolean = false);
	begin
		write_Value_ArrayOfLongintName (outFile, sep, al, removeOptional);
		cWriteln(outFile);
	end;
	
	function isInteger (num: double): boolean;
	begin
		isInteger := num = trunc (num);
	end;
	
	procedure screenFileWrite (s: string; forceWrite: boolean = false);
	begin
		if (g_silentMode and not forceWrite) then exit;
		memoWrite([s]);
	end;

	procedure screenFileWriteLn (s: string; forceWrite: boolean = false);
	begin
		if (g_silentMode and not forceWrite) then exit;
		memoWriteLn([s]);
	end;

	procedure noMemory (s: string);
	begin
		writeAndWait(concat('Not enough memory creating the space for: ', s));
	end;

	function SetLengthDoubleZero (n: longint): arraydoubletype;
	var
		i: longint;
		a: arraydoubletype;
	begin
		SetLength (a{%H-}, n);
		for i := 0 to (n-1) do
			a[i] := 0.0;
		SetLengthDoubleZero := a;
	end;

	function SetLengthDouble (n: longint; value: double): arraydoubletype;
	var
		i: longint;
		a: arraydoubletype;
	begin
		SetLength (a{%H-}, n);
		for i := 0 to (n-1) do
			a[i] := value;
		SetLengthDouble := a;
	end;

	function min_real (a, b: double): double;
	begin
		if a < b then
			min_real := a
		else
			min_real := b;
	end;

	function max_real (a, b: double): double;
	begin
		if a > b then
			max_real := a
		else
			max_real := b;
	end;

	function min (a, b: longint): longint;
	begin
		if a < b then
			min := a
		else
			min := b;
	end;

	function max (a, b: longint): longint;
	begin
		if a > b then
			max := a
		else
			max := b;
	end;

	// Isolate digit at position pos of number r
	// Example: dPos (81231, 3) returns 2
	// last digit is at position 1, so dPos (81231, 1) returns 1
	// pos should be > 0
	function dPos (r: longint; pos: longint): longint;
	var
		maskHigh: longint;
	begin
		maskHigh := trunc ( trunc (r / power(10, pos)) * power(10, pos) );
		dPos := trunc ( (r - maskHigh) / power(10, pos-1) );
	end;
	
	function interpole (a1, a2: double; i, n: longint): double;
	begin
		interpole := a1 + ( a2 - a1 ) * i / n;
	end;
		
	function toAgeQuinq (age: longint): ageQuinq;
	begin
		case age of
			10, 11, 12, 13, 14: toAgeQuinq := f1014;
			15, 16, 17, 18, 19: toAgeQuinq := f1519;
			20, 21, 22, 23, 24: toAgeQuinq := f2024;
			25, 26, 27, 28, 29: toAgeQuinq := f2529;
			30, 31, 32, 33, 34: toAgeQuinq := f3034;
			35, 36, 37, 38, 39: toAgeQuinq := f3539;
			40, 41, 42, 43, 44: toAgeQuinq := f4044;
			45, 46, 47, 48, 49: toAgeQuinq := f4549;
			50, 51, 52, 53, 54: toAgeQuinq := f5054;
			55, 56, 57, 58, 59: toAgeQuinq := f5559;
		end;
	end;
	
	function ageQuinqToStr (ageQ: ageQuinq): string;
	begin
		case ageQ of
			f1014: ageQuinqToStr := '10-14 years';
			f1519: ageQuinqToStr := '15-19 years';
			f2024: ageQuinqToStr := '20-24 years';
			f2529: ageQuinqToStr := '25-29 years';
			f3034: ageQuinqToStr := '30-34 years';
			f3539: ageQuinqToStr := '35-39 years';
			f4044: ageQuinqToStr := '40-44 years';
			f4549: ageQuinqToStr := '45-49 years';
			f5054: ageQuinqToStr := '50-54 years';
			f5559: ageQuinqToStr := '55-59 years';
			ftotal: ageQuinqToStr := 'All ages';
		end;
	end;
	
{$IFDEF UnionStatesType}
	function UnionStateToStr (s: UnionStatesType): string;
	begin
		case s of
			ongoing_union: UnionStateToStr := 'union';
			ended_separation: UnionStateToStr := 'separation';
			ended_widowhood: UnionStateToStr := 'death husband';
		end;
	end;
{$ENDIF}

	function runDrawsFromSeveralThreads: boolean;
	{TRUE when at least one phase that draws random numbers runs on several threads.
	 Only such a run cannot repeat the same random sequence: the order in which the
	 threads draw is not determined. A run whose threaded phases are all switched off
	 is single threaded for the random numbers and CAN be reproduced.}
	begin
		result := g_GENPARAM.MULTITHREADING.value and
				  ( g_GENPARAM.MULTITHREADING_SIMKIN.value or
					g_GENPARAM.MULTITHREADING_INITMOTHERHOOD.value ) and
				  (gMaxThreads > 1);
	end;

	function PartnershipStatusToStr (s: PartnershipStatusesType): string;
	begin
		case s of
			neverInUnion: PartnershipStatusToStr := 'never in union';
			firstUnion: PartnershipStatusToStr := 'first union';
			secondUnions: PartnershipStatusToStr := 'second or more union';
			widow: PartnershipStatusToStr := 'widow';
			separated: PartnershipStatusToStr := 'separated';
			everInUnion: PartnershipStatusToStr := 'ever in union';
			any: PartnershipStatusToStr := 'any';
			dead: PartnershipStatusToStr := 'dead';
		end;
	end;
	
	function writeResults (res: outputKind_boolean): boolean;
	begin
		writeResults := g_GENPARAM.outputs_opt [res].value;
	end;

	function processMemoryMB (out currentMB, peakMB: double): boolean;
{$IFDEF LINUX}
	var
		f: text;
		line: string;

		{the number of kilobytes on a line such as "VmRSS:	  123456 kB"}
		function kiloBytes (const s: string): int64;
		var
			t: string;
			code: word;
		begin
			t := Trim (Copy (s, Pos (':', s) + 1, length (s)));
			if Pos (' ', t) > 0 then t := Copy (t, 1, Pos (' ', t) - 1);
			Val (t, result, code);
			if code <> 0 then result := 0;
		end;
{$ENDIF}
{$IFDEF DARWIN}
	var
		info: TKFMachTaskBasicInfo;
		count: longword;
{$ENDIF}
{$IFDEF WINDOWS}
	var
		counters: TKFProcessMemoryCounters;
{$ENDIF}
	begin
		result := false;
		currentMB := 0;
		peakMB := 0;
{$IFDEF LINUX}
		assign (f, '/proc/self/status');
		{$I-} reset (f); {$I+}
		if IOResult <> 0 then exit;
		while not eof (f) do begin
			readln (f, line);
			if Pos ('VmRSS:', line) = 1 then begin
				currentMB := kiloBytes (line) / 1024;
				result := true;
			end else if Pos ('VmHWM:', line) = 1 then
				peakMB := kiloBytes (line) / 1024;
		end;
		close (f);
{$ENDIF}
{$IFDEF DARWIN}
		count := SizeOf (info) div 4;
		if task_info (mach_task_self_, kMACH_TASK_BASIC_INFO, @info, count) = 0 then begin
			currentMB := info.resident_size / 1048576;
			peakMB := info.resident_size_max / 1048576;
			result := true;
		end;
{$ENDIF}
{$IFDEF WINDOWS}
		FillChar (counters, SizeOf (counters), 0);
		counters.cb := SizeOf (counters);
		if KF_GetProcessMemoryInfo (KF_GetCurrentProcess, counters, SizeOf (counters)) then begin
			currentMB := counters.WorkingSetSize / 1048576;
			peakMB := counters.PeakWorkingSetSize / 1048576;
			result := true;
		end;
{$ENDIF}
	end;

	procedure memoryReport (const stage: string);
	var
		currentMB, peakMB: double;
	begin
		if processMemoryMB (currentMB, peakMB) then
			memoWriteLn (['Memory, ', stage, ': ', round (currentMB), ' MB in use, at most ',
					round (peakMB), ' MB so far'])
		else
			memoWriteLn (['Memory, ', stage, ': this system does not say']);
	end;

	procedure processorReport;
	{The processors, as NumCPULib counts them at the start of the program (initGeneral): the
	 physical cores, and the logical processors, which are twice as many on a processor with
	 hyperthreading (Intel's name; simultaneous multithreading in general, as on AMD processors).
	 Two threads on the two logical processors of one core share that core, and for this program
	 they are slower than one thread per core, so multithreading uses one thread per physical core
	 unless FORCE_NUM_THREADS and MAX_THREADS say otherwise.}
	begin
		if (gNumLogicalThreadsForMultiThreading > gNumCoresForMultiThreading) and (gNumCoresForMultiThreading > 0) then
			memoWriteLn (['Processors: ', gNumCoresForMultiThreading, ' physical cores, ', gNumLogicalThreadsForMultiThreading,
					' logical processors (hyperthreading). Multithreading uses one thread per physical core: ',
					gMaxThreads, ' threads'])
		else
			memoWriteLn (['Processors: ', gNumCoresForMultiThreading, ' physical cores, ', gNumLogicalThreadsForMultiThreading,
					' logical processors. Multithreading uses ', gMaxThreads, ' threads']);
	end;
initialization
{$PUSH}{$HINTS OFF}	{InitCriticalSection takes the variable as var: it is initialised there}
	InitCriticalSection (gConsoleCriticalSection);
	InitCriticalSection (gMessageLimitLock);
{$POP}
finalization
	DoneCriticalSection (gMessageLimitLock);
	DoneCriticalSection (gConsoleCriticalSection);
end.
