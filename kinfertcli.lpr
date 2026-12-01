{$I Defines.pas}
// >>> Claude 2026-11-19 start  KF-153 FIXED-MEDIUM
program kinfertcli;
{KinFert without its windows (KF-153, which replaces Simulxcode.pas). The same units as the KinFert
 program, built without LAZARUS_GUI and without the LCL, so that it runs from a terminal on macOS,
 Linux and Windows, on a server and on the machines of an automatic build service such as GitHub.

   kinfertcli <settings file> [-o <output folder>] [-q]

 It does what the main window does when a settings file is read and run:
   - the results go to the folder named by -o (created if needed), otherwise to the OUTPUT_DIRECTORY
     of the settings file if that folder exists, otherwise to the folder of the settings file;
   - a settings file that lists others with COMMANDFILE runs each of them in turn;
   - with SAVE_LOG on (the default) the log of each run is saved as <name>_LOG.TXT beside its results.
 The log is written to the terminal as the run goes, unless -q is given. The exit code is 0 when
 every run went to its end, 1 when one did not, and 2 when the command line is wrong.}
uses
	{$IFDEF UNIX}
	cthreads,
	{$ENDIF}
// >>> Claude 2026-11-23 start  KF-252 FIXED-MEDIUM
//	SysUtils, Declarations, ReadCmdFileUnit, Utilities;
	SysUtils, Declarations, ReadCmdFileUnit, Utilities, KeepAwake;
// <<< Claude 2026-11-23 end

var
	settingsFile, outputFolder: string;
	ok: boolean;
	ind: longint;
	files: TStringArray;

procedure usage (exitCode: longint);
begin
	writeLn ('kinfertcli ', kinfertVersion, ' (', kinfertVersionDate, '), KinFert without its windows');
// >>> Claude 2026-11-23 start  KF-251 FIXED-LOW
//	writeLn ('usage: kinfertcli <settings file> [-o <output folder>] [-q]');
//	writeLn ('  -o <folder>  where the results go (default: OUTPUT_DIRECTORY of the file, or its folder)');
//	writeLn ('  -q           nothing on the terminal; the log is still saved with SAVE_LOG');
	writeLn ('usage: kinfertcli <settings file> [-o <output folder>] [-q | -s]');
	writeLn ('  -o <folder>  where the results go (default: OUTPUT_DIRECTORY of the file, or its folder)');
	writeLn ('  -q           only the main steps on the terminal, with the time; the log is still saved with SAVE_LOG');
	writeLn ('  -s           nothing on the terminal; the log is still saved with SAVE_LOG');
// <<< Claude 2026-11-23 end
	Halt (exitCode);
end;

{the OUTPUT_DIRECTORY line of a settings file, read as text before the run, as the main window
 reads it when the file is opened}
function outputDirectoryOf (const fileName: string): string;
var
	f: TextFile;
	line, key: string;
begin
	result := '';
	assignFile (f, fileName);
	{$I-} reset (f); {$I+}
	if (IOResult <> 0) then exit;
	while not eof (f) do begin
		readLn (f, line);
		line := Trim (line);
		if (Pos ('=', line) = 0) then continue;
		key := UpperCase (Trim (Copy (line, 1, Pos ('=', line) - 1)));
		if (key = 'OUTPUT_DIRECTORY') then
			result := Trim (Copy (line, Pos ('=', line) + 1, length (line)));
	end;
	closeFile (f);
end;

{the settings files named by the COMMANDFILE lines of a file, in their order: such a file is a list
 of runs, as the main window reads it, and is not run itself}
function commandFilesOf (const fileName: string): TStringArray;
var
	f: TextFile;
	line: string;
begin
	result := nil;
	assignFile (f, fileName);
	{$I-} reset (f); {$I+}
	if (IOResult <> 0) then exit;
	while not eof (f) do begin
		readLn (f, line);
		line := Trim (line);
		if (Pos ('=', line) > 0) and (UpperCase (Trim (Copy (line, 1, Pos ('=', line) - 1))) = 'COMMANDFILE') then begin
			setLength (result, length (result) + 1);
			result [high (result)] := Trim (Copy (line, Pos ('=', line) + 1, length (line)));
		end;
	end;
	closeFile (f);
end;

{one settings file, as the main thread of the window runs it}
function runOne (const fileName: string): boolean;
begin
	Inc (g_nRuns);
	consoleClearRunLog;
	try
		result := doIt (fileName, initAndReadFile);
	except
		on E: Exception do begin
			memoWriteLn (['===> ERROR: the run stopped on an exception: ', E.Message]);
			result := false;
		end;
	end;
// >>> Claude 2026-11-24 start  KF-260 FIXED-HIGH
//	if (g_GENPARAM.SAVE_LOG <> nil) and g_GENPARAM.SAVE_LOG.value then
//		consoleSaveRunLog (gPathToResult + g_FileName.value + '_LOG.TXT');
	{g_GENPARAM.SAVE_LOG has been released by end_runs: see rememberRunLog in ReadCmdFileUnit}
	if runSaveLog then
		consoleSaveRunLog (runLogFile);
// <<< Claude 2026-11-24 end
end;

begin
	settingsFile := '';
	outputFolder := '';
	ind := 1;
	while (ind <= ParamCount) do begin
		if (ParamStr (ind) = '-o') and (ind < ParamCount) then begin
			Inc (ind);
			outputFolder := ParamStr (ind);
		end else if (ParamStr (ind) = '-q') then
			gConsoleQuiet := true
// >>> Claude 2026-11-23 start  KF-251 FIXED-LOW
		else if (ParamStr (ind) = '-s') then
			gConsoleSilent := true
// <<< Claude 2026-11-23 end
		else if (ParamStr (ind) = '-h') or (ParamStr (ind) = '--help') then
			usage (0)
		else if (copy (ParamStr (ind), 1, 1) = '-') or (settingsFile <> '') then begin
			writeLn ('kinfertcli: unexpected argument ', ParamStr (ind));
			usage (2);
		end else
			settingsFile := ParamStr (ind);
		Inc (ind);
	end;
	if (settingsFile = '') then
		usage (2);
	if not FileExists (settingsFile) then begin
		writeLn ('kinfertcli: settings file not found: ', settingsFile);
		Halt (2);
	end;

	Init_runs ();
// >>> Claude 2026-11-22 start  KF-242 FIXED-MEDIUM
	memoryReport ('at the start of the program');
// <<< Claude 2026-11-22 end
// >>> Claude 2026-11-22 start  KF-247 FIXED-LOW
	processorReport;
// <<< Claude 2026-11-22 end
	gCfgFilename := ExpandFileName (settingsFile);
	gPathToConfig := ExtractFilePath (gCfgFilename);
	if (outputFolder = '') then begin
		outputFolder := outputDirectoryOf (gCfgFilename);
		if (outputFolder <> '') and not DirectoryExists (outputFolder) then begin
			writeLn ('===> WARNING: OUTPUT_DIRECTORY = ', outputFolder, ' does not exist; the results go to ', gPathToConfig);
			outputFolder := '';
		end;
		if (outputFolder = '') then
			outputFolder := gPathToConfig;
	end else if not ForceDirectories (outputFolder) then begin
		writeLn ('kinfertcli: the output folder cannot be created: ', outputFolder);
		Halt (2);
	end;
	gMainPathToResult := IncludeTrailingPathDelimiter (ExpandFileName (outputFolder));
	gPathToResult := gMainPathToResult;
	g_GENPARAM.OUTPUT_DIRECTORY.value := gMainPathToResult;

// >>> Claude 2026-11-23 start  KF-252 FIXED-MEDIUM
	{no idle sleep during the runs, on macOS and Windows; on Windows also full speed with the terminal in the background}
	keepAwakeBegin;
// <<< Claude 2026-11-23 end
	setLength (gConfigFileCollection, 0);
	files := commandFilesOf (gCfgFilename);
	if (length (files) = 0) then
		ok := runOne (ExtractFileName (gCfgFilename))
	else begin
		{a list of runs: each file it names, in turn, the first failure ending the list as in the window}
		ok := true;
		for ind := 0 to high (files) do begin
			setLength (gConfigFileCollection, 0);
// >>> Claude 2026-11-23 start  KF-251 FIXED-LOW
			consoleStep ('File ' + IntToStr (ind + 1) + ' of ' + IntToStr (length (files)) + ': ' + files [ind]);
// <<< Claude 2026-11-23 end
			if not runOne (files [ind]) then begin
				ok := false;
				break;
			end;
		end;
	end;
// >>> Claude 2026-11-23 start  KF-252 FIXED-MEDIUM
	keepAwakeEnd;
// <<< Claude 2026-11-23 end
	FlushIO;
	if ok then Halt (0) else Halt (1);
end.
// <<< Claude 2026-11-19 end
