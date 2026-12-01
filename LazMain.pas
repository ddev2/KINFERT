{$I Defines.pas}
unit LazMain;

{$mode objfpc}{$H+}

interface

uses
	{$IFDEF UNIX}
	cthreads,
	{$ENDIF}
	{$IFDEF WINDOWS}
	Windows,
	{$ENDIF}
	Interfaces, // this includes the LCL widgetset
	Forms, Math,
	Classes, SysUtils, Controls, Graphics, Dialogs, LCLType, StdCtrls, Menus,
	ExtCtrls, Utilities, LResources, ComCtrls, LazConfig, LazGraph, LazUtiles;

const
	kEndThreadMessage = 'KinFert main thread ended';
	
type
	pAsyncData = ^AsyncData;
    AsyncData = record
		Text: string;
		outFile: TFileType;
		perCent: double;
	end;

	TKinFertMainThread = class(TThread)
	private
		fStatusText : string;
		FAFinished: boolean;
		
		procedure ShowStatus;

	public
		Constructor Create(CreateSuspended : boolean);
		procedure Execute; override;
		property AFinished: boolean read FAFinished write FAFinished;
	end;
		
	{ TKinFertForm }
	TKinFertForm = class(TForm)
		CED: TImage;
		ZipLab: TLabel;
		ProgressBar: TProgressBar;
		SaveOutputDialog: TSaveDialog;
		SaveOutput: TButton;
		errorShape: TShape;
		errorStatusLab: TLabel;
		MainMenu1: TMainMenu;
		FileMenu: TMenuItem;
		FileMenuSep: TMenuItem;
		FileOpenMenu: TMenuItem;
		FileQuitMenu: TMenuItem;
		UtilesBtn: TButton;
		VersionString: TLabel;
		Reset_nRuns: TButton;
		GraphsBtn: TButton;
		QuitBtn: TButton;
		Log: TMemo;
		status: TLabel;
		createConfigFile: TButton;
		runSimul: TButton;
		OutputDirButton: TButton;
		ChooseConfigButton: TButton;
		ConfigFileName: TLabel;
		OutputDirName: TLabel;
		OpenConfigDialog: TOpenDialog;
		OutputDirectoryDialog: TSelectDirectoryDialog;
		// edit or read config
		procedure createConfigFileClick(Sender: TObject);
		procedure ChooseConfigButtonClick(Sender: TObject);
		procedure OutputDirButtonClick(Sender: TObject);
		procedure FileQuitMenuClick(Sender: TObject);
		procedure GraphsBtnClick(Sender: TObject);
		procedure FileOpenMenuClick(Sender: TObject);
		procedure QuitBtnClick(Sender: TObject);
		procedure FormCloseQuery(Sender: TObject; var CanClose: boolean);
		procedure Reset_nRunsClick(Sender: TObject);
		procedure runSimulClick(Sender: TObject);
		procedure endSimulation(Sender: TObject);
		procedure ZipProgressHandler(Sender: TObject; const percent: Double);
		procedure FormCreate(Sender: TObject);
		procedure SaveOutputClick(Sender: TObject);
		procedure UtilesBtnClick(Sender: TObject);
		procedure FormResize(Sender: TObject);
		procedure MainThreadMessage(Sender: TObject; s: string);

	private
		myBufferStr: TStringList;
		myLine: string;
		myUpdateCount: integer;
		mainThread: TKinFertMainThread;
		memoWriting: boolean;
		{the first line of myBufferStr that belongs to the file of a list now running (KF-256)}
		logFirstLine: longint;

	public
		constructor Create(AOwner: TComponent); override;
		destructor Destroy; override;
		{Both now take the base name of a state file, 'ConfigDir' or 'OutputDir', rather than
		 a complete file name: where the file goes, and what it is called, depend on the
		 system. THE TWO STATE FILES, in the implementation, says why and gives the paths.
		 setOutputPath between them is unchanged.}
		procedure ReadStdPath (baseName: string; var path: string);
		procedure setOutputPath(path:string);
		procedure WriteStdPath (baseName, path: string);
        procedure saveLog (fileNameWithPath: string);
		{saveLog from the worker thread: see queueSaveLog}
		procedure queueSaveLog;
		procedure AsyncSaveLog(Data: PtrInt);
		{from the worker thread, at the start of each file of a list: the log saved for that file starts there}
		procedure markLogStart;
		procedure AsyncMarkLogStart(Data: PtrInt);
		procedure saveLogFrom (fileNameWithPath: string; firstLine: longint);
		procedure ClearLog;
        procedure myCloseFiles(Data: PtrInt);
		procedure writeExec(pData: pAsyncData);
		procedure writeLnExec(pData: pAsyncData);
		procedure AsyncProgressBar(Data: PtrInt);
		procedure resetProgressBar;
		{resetProgressBar from the worker thread, at the start of each file of a list}
		procedure queueResetProgressBar;
		procedure AsyncResetProgressBar(Data: PtrInt);
		procedure FormShowResetProgress(Sender: TObject);
		procedure AsyncWrite(Data: PtrInt);
		procedure AsyncWriteLn(Data: PtrInt);
		procedure myWrite(outFile: TFileType; s: string);
		procedure myWriteLn(outFile: TFileType; s: string);
		procedure doMemoWrite (s: string);
		procedure AsyncMemoWrite(Data: PtrInt);
		procedure doMemoWriteLn (s: string);
		procedure MemoWriteLnExec(s: string);
		procedure MemoWriteExec(s: string);
		procedure AsyncMemoWriteLn(Data: PtrInt);
		procedure AsyncFlushString;
		procedure FlushString(Data: PtrInt);
		procedure statusCaption(s: string);
		procedure statusCaptionExec(s: string);
		procedure AsyncStatusCaption(Data: PtrInt);
		
	public
		simulationRan: boolean;
	end;

	var
		KinFertForm: TKinFertForm;

implementation
{$R *.lfm}
uses
	Declarations, ReadCmdFileUnit, {$IFDEF VerboseProfiler}Profiler,{$ENDIF} Init, Verification, KeepAwake;
	{Verification is used here only for verificationFailures, to say how many checks failed.
	 It sits in the implementation clause, where a reference back to Utilities, which itself
	 refers to this unit, costs nothing.}

var
	deltaLogWidth, deltaLogHeight: longint;

{THE TWO STATE FILES

 KinFert remembers two folders from one session to the next: the folder configuration
 files were last read from, and the folder results were last written to. Each is kept in a
 text file of one line, which the program writes itself. They are state and not input: the
 user never has to create or edit them, and a fresh installation has neither.

 Until 1 October 2026 both files sat next to the executable, under the names
 'KinFert ConfigDir.cfg' and 'KinFert OutputDir.cfg'. That location is wrong on both
 platforms. On macOS it falls inside KinFert.app/Contents/MacOS/, and an application
 bundle is meant to be read only and signed: replacing the bundle with a new build loses
 the two paths, and an application installed where the user cannot write cannot save them
 at all. On Windows it leaves two files of no interest to anyone in the folder of the
 program itself. Worse, when that folder is shared between two machines, which is how this
 project is kept in step between a Mac and a Windows PC, each system overwrites the other's
 paths, and a path written by one of them means nothing on the other.

 Both files now live in the folder the system sets aside for an application's own per-user
 state, and each carries the name of the system that wrote it, so that the two cannot be
 taken for one another even if the folder itself is ever shared:

     macOS     ~/Library/Application Support/KinFert/ConfigDir-macOS.cfg
     Windows   %APPDATA%\KinFert\ConfigDir-Windows.cfg
     other     $XDG_CONFIG_HOME, or ~/.config when it is unset, then
               KinFert/ConfigDir-Linux.cfg

 and the same three with OutputDir in place of ConfigDir. ReadStdPath falls back to
 the old file next to the executable when the new one is absent, and writes the new one as
 soon as it has read the old, so the move is made by itself on the first run and nothing
 has to be copied by hand. The old file is left where it is.}

const
	{The base names of the two state files, which is what ReadStdPath and WriteStdPath take}
	kStateConfigDir = 'ConfigDir';
	kStateOutputDir = 'OutputDir';

	{The name of the system that wrote the file, which becomes part of the file name.
	 IS_MACOS is set from DARWIN in Defines.pas. The third branch covers any Unix other
	 than macOS.}
	{$IFDEF IS_MACOS}
	kStatePlatform = 'macOS';
	{$ELSE}
	{$IFDEF WINDOWS}
	kStatePlatform = 'Windows';
	{$ELSE}
	kStatePlatform = 'Linux';
	{$ENDIF}
	{$ENDIF}

	function kinFertStateDir: string;
	{The folder this system sets aside for an application's own per-user state, with
	 KinFert's own folder inside it. The result ends with a path separator. The folder is
	 not created here: WriteStdPath creates it on the first write.}
	var
		base: string;
	begin
		{$IFDEF IS_MACOS}
		base := GetEnvironmentVariable ('HOME');
		if (base = '') then base := GetUserDir;
		result := IncludeTrailingPathDelimiter (base) + 'Library' + PathDelim +
					'Application Support' + PathDelim + 'KinFert' + PathDelim;
		{$ELSE}
		{$IFDEF WINDOWS}
		base := GetEnvironmentVariable ('APPDATA');
		if (base = '') then
			{APPDATA is always set on Windows, so this is a last resort}
			result := IncludeTrailingPathDelimiter (GetAppConfigDir (false))
		else
			result := IncludeTrailingPathDelimiter (base) + 'KinFert' + PathDelim;
		{$ELSE}
		base := GetEnvironmentVariable ('XDG_CONFIG_HOME');
		if (base = '') then begin
			base := GetEnvironmentVariable ('HOME');
			if (base = '') then base := GetUserDir;
			base := IncludeTrailingPathDelimiter (base) + '.config';
		end;
		result := IncludeTrailingPathDelimiter (base) + 'KinFert' + PathDelim;
		{$ENDIF}
		{$ENDIF}
	end;

	function stateFilePath (baseName: string): string;
	{Where the state file of this base name belongs on this system}
	begin
		result := kinFertStateDir + baseName + '-' + kStatePlatform + '.cfg';
	end;

	function legacyStateFilePath (baseName: string): string;
	{Where the same file was kept before 1 October 2026, next to the executable. It is read
	 once, so that a user who already had the two folders set does not have to set them
	 again, and it is never written.}
	begin
		result := ExtractFilePath (Application.ExeName) + 'KinFert ' + baseName + '.cfg';
	end;

 	function MessageBoxTwoChoices (option1, option2: PChar): boolean;
	var 
		Reply, BoxStyle: Integer;
	begin
		BoxStyle := MB_ICONQUESTION + MB_YESNO;
		Reply := Application.MessageBox(option1, option2, BoxStyle);
		result := (Reply = IDYES);
	end;	


{ TKinFertForm }

constructor TKinFertForm.Create(AOwner: TComponent);
begin
	inherited;
	myBufferStr := TStringList.Create;
	myLine := '';
	myUpdateCount := 0;
	gMainPathToResult := '';
	gPathToResult := '';
	Init_runs ();
	defaultConfigFile;
	if application.hasOption('GUI') then
	begin
		gRunFromIDE := True;
	end;
	Self.Constraints.MinWidth := self.Width;
	Self.Constraints.MinHeight := self.Height;

	deltaLogWidth := self.Width - Log.Width;
	deltaLogHeight := self.Height - Log.Height;
end;

destructor TKinFertForm.Destroy;
begin
	end_runs;
	if Assigned(myBufferStr) then FreeAndNil(myBufferStr);
	inherited;
end;

procedure TKinFertForm.ReadStdPath (baseName: string; var path: string);
var
	f: TFileType; // used in the main thread only
	res: longint;
	aLine: string;
	fromLegacy: boolean;
begin
	aLine := '';
	fromLegacy := false;
	f := TFileType.Create (stateFilePath (baseName), res, 'READSTDPATH', f_reset);
	if (res <> 0) then begin
		{nothing kept in the folder this version uses: look where these files were kept
		 before, next to the executable}
		f.Destroy;
		f := TFileType.Create (legacyStateFilePath (baseName), res, 'READSTDPATH', f_reset);
		fromLegacy := (res = 0);
	end;
	if (res = 0) then
		if not eof (f.fileHandle) then
			readLn (f.fileHandle, aLine);
	f.Destroy;
	{No file, or an empty one, leaves path as the caller had it, which is what the
	 constructor and defaultConfigFile put there. The old routine read straight into path
	 and so could not make that distinction.}
	if (aLine <> '') then begin
		path := aLine;
		if fromLegacy then
			{the old file is read once and its path written to the new place at once, so that
			 the move is made on the first run after this version and made only once}
			self.WriteStdPath (baseName, path);
	end;
end;

procedure TKinFertForm.saveLog (fileNameWithPath: string);
begin
    if (fileNameWithPath = '') then begin
    	if not checkDir (gPathToResult) then begin
    		memoWriteLn(['ERROR ==> Bad directory: ', gPathToResult]);
    		exit;
    	end;
        fileNameWithPath := gPathToResult + g_FileName.value + '_LOG.TXT';
    end;
	Log.Lines.SaveToFile(fileNameWithPath);
end;

procedure TKinFertForm.queueSaveLog;
{Called by the worker thread when SAVE_LOG is on. The log is the memo, which the main thread
 fills from queued calls, and saveLog read it from the worker while those calls were adding
 lines to it. The name of the file is taken now, from the settings of the run that has just
 ended, and the save is queued behind the lines already queued, so the main thread writes a
 log that ends with them.}
var
	pData: pAsyncData;
begin
	if not checkDir (gPathToResult) then begin
		memoWriteLn(['ERROR ==> Bad directory: ', gPathToResult]);
		exit;
	end;
	AsyncFlushString;
	new (pData);
	pData^.text := runLogFile;	{kept by doIt before end_runs released the parameters}
	Application.QueueAsyncCall(@AsyncSaveLog, {%H-}PtrInt(pData));
end;

procedure TKinFertForm.AsyncSaveLog(Data: PtrInt);
begin
	try
		try
			saveLogFrom ({%H-}PAsyncData(Data)^.text, logFirstLine);
		except
			on E: Exception do
				MemoWriteLnExec ('ERROR ==> the log could not be saved: ' + E.Message);
		end;
	finally
		Dispose({%H-}PAsyncData(Data));
	end;
end;

procedure TKinFertForm.SaveOutputClick(Sender: TObject);
begin
	SaveOutputDialog.Title := 'Write log output to a data file';
	SaveOutputDialog.Filter := 'Data file|*.txt';
	SaveOutputDialog.DefaultExt := 'txt';
	if checkDirResult () then
		SaveOutputDialog.InitialDir:= gPathToResult;
	SaveOutputDialog.FileName := g_FileName.value + '_LOG.TXT';
	SaveOutputDialog.Options := SaveOutputDialog.Options + [ofOverwritePrompt];
	if SaveOutputDialog.Execute then
	begin
		Log.Lines.SaveToFile(SaveOutputDialog.Filename);
	end;
end;

procedure TKinFertForm.FormCreate(Sender: TObject);
var
	inIDE: string;
begin
	setLength (gConfigFileCollection, 0);
	simulationRan := False;
	memoWriting := false;
	self.ReadStdPath (kStateConfigDir, gPathToConfig);
	self.ReadStdPath (kStateOutputDir, gMainPathToResult);
	g_GENPARAM.OUTPUT_DIRECTORY.value := gMainPathToResult;
	OutputDirName.Caption := gMainPathToResult;
	gPathToResult := gMainPathToResult;
	ConfigFileName.caption := gCfgFilename;
	ActiveControl := runSimul;
	self.ClearLog();
	with CED do begin
		Parent := self;
		Picture.LoadFromLazarusResource('CED');
		Stretch := true;
		Left := 584;
		Top := 52;
		Width := trunc (485 / 1.5);
		Height := trunc (187 / 1.5);
	end;
	inIDE := '';
	if gRunFromIDE then inIDE := ' IDE';
// ==> Claude level 5  KF-062 CHECK-HIGH
//   KF-062: Build on both platforms after the freeze and tag v0.2-frozen
//   After the level 0 and 1 items are applied: build in Lazarus on macOS and Windows, run once, tag
//   v0.2-frozen. Every later stage compares against that tag. On each machine the first run should
//   find its two folders already set (the P13 move of ConfigDir/OutputDir to the per-user state
//   folder, which was compiled only against stubs). LazGraph.pas was changed on 1 October by reading
//   alone: expect a possible compile error there.
// <== Claude end
// ==> Claude level 5  KF-102 CHECK-HIGH
//   KF-102: A documented release build
//   Applied 8 November 2026 (second batch), awaiting your review and a build. README, new section "A
//   release build": tag, keep the project options, the macOS bundle whose Contents/MacOS/KinFert is
//   a symbolic link to the executable (it must be replaced by the file before zipping; ditto keeps
//   the permissions and the signature), Windows, release notes naming the commit and the versions, a
//   check of the downloaded binaries. The manual, 2.4, points to it. The Lazarus version of the
//   Windows build is still to be named.
//   Which flags, which target, how the two binaries are produced from a tagged commit (KinFert,
//   KinFert.exe and KinFert.app stay gitignored and go into a Release). The macOS binary is unsigned
//   and not notarised: say how to allow it (right click, Open, or xattr -d com.apple.quarantine).
//   Say which Lazarus and FPC produced the Windows binary.
// <== Claude end
//	VersionString.caption := 'Version: on ' + {$I %DATE%} + ' at ' + {$I %TIME%} + inIDE;
	{the version number of Defines.pas and the date of the build, without the time}
	VersionString.caption := 'Version ' + kinfertVersion + ' on ' + {$I %DATE%} + inIDE;
	errorShape.brush.color := clWhite;
	errorShape.Hint := 'No error';
	errorShape.ShowHint := true;
{	with RedFlag do begin
		Parent := self;
		//Picture.LoadFromLazarusResource('green');
		Stretch := true;
		Left := 472;
		Top := 96;
		Width := 34;
		Height := 34;
		hint := 'No error';
	end;
}
	gDebugError := false;

	{the zip progress bar is emptied when the window is shown, once its widget exists}
	OnShow := @FormShowResetProgress;
	{the memory of the program before any run, to compare with the lines each run writes}
	memoryReport ('at the start of the program');
	processorReport;
end;

procedure TKinFertForm.FormResize(Sender: TObject);
begin
	// code to handle the resize event
	Log.Width := self.Width - deltaLogWidth;
	Log.Height := self.Height - deltaLogHeight;
end;

procedure TKinFertForm.UtilesBtnClick(Sender: TObject);
begin
	if gSimulationRunning then begin
		exit;
	end;
	UtilesForm.ShowModal;
end;

procedure TKinFertForm.ChooseConfigButtonClick(Sender: TObject);
// read config file
var
	s: ansistring;
	filename: string;
	numSimul: longint = 0;
begin
	if gSimulationRunning then begin
		exit;
	end;
	self.ClearLog();
	s := 'KinFert config file|*.txt';
	OpenConfigDialog.Filter := s;
	OpenConfigDialog.Options := OpenConfigDialog.Options+[ofFileMustExist];
	if gPathToConfig <> '' then
		OpenConfigDialog.InitialDir := gPathToConfig;
	if not OpenConfigDialog.Execute then exit;
	try
    	setLength (gConfigFileCollection, 0);
    	defaultConfigFile;
    	defaultConfig ();
		initCmd ();
		gCfgFilename := OpenConfigDialog.filename;
		gPathToConfig := ExtractFilePath(gCfgFilename);
		self.setOutputPath(gPathToConfig);
		filename := ExtractFileName(gCfgFilename);
		ConfigFileName.caption := gCfgFilename;
		if readCmdFile (filename, numSimul, true) then begin
			if length (gConfigFileCollection) > 0 then
				self.statusCaption ('Config file collection read...')
			else
				self.statusCaption ('Config file read...');
			{An OUTPUT_DIRECTORY given in the file is used. The results directory had just been set to
			 the folder of the file, so the test on an empty directory never held: the parameter said
			 one directory and the results went to another.}
			if (g_GENPARAM.OUTPUT_DIRECTORY.value <> '') and (g_GENPARAM.OUTPUT_DIRECTORY.value <> gMainPathToResult) then begin
				if DirectoryExists (g_GENPARAM.OUTPUT_DIRECTORY.value) then
					self.setOutputPath (IncludeTrailingPathDelimiter (g_GENPARAM.OUTPUT_DIRECTORY.value))
				else begin
					memoWriteLn (['===> WARNING: OUTPUT_DIRECTORY = ', g_GENPARAM.OUTPUT_DIRECTORY.value,
							' does not exist; the results go to ', gMainPathToResult]);
					g_GENPARAM.OUTPUT_DIRECTORY.value := gMainPathToResult;
				end;
			end;
			WriteStdPath (kStateConfigDir, gPathToConfig);
		end else
			self.statusCaption ('Error while reading config file');
		self.FlushString({%H-}PtrInt(nil));
	except
		on E: Exception do begin
			MessageDlg('Error','Error: ' + E.Message,mtError,[mbOk],0);
		end;
	end
end;

procedure TKinFertForm.createConfigFileClick(Sender: TObject);
// edit config
var
	oldCaptionStatus: string;
begin
	if gSimulationRunning then begin
		exit;
	end;
	if length (gConfigFileCollection) > 0 then begin
		if not MessageBoxTwoChoices ('Continue and forget multiple file selection?', 'Config a new simulation?') then
			exit;
		setLength (gConfigFileCollection, 0);
		self.ClearLog();
	end;
	oldCaptionStatus := ConfigFileName.caption;
	ConfigForm.ShowModal;
	if (gLazDumpFileName <> '') then begin
		self.statusCaption (gLazDumpFileName + ' written!');
		gCfgFilename := gLazDumpFileName;
	end else if ConfigForm.ChangesMadeToDefaultValues then begin
		gCfgFilename := 'Edited values';
	end else begin
		gCfgFilename := 'Default values';
		self.statusCaption ('No config file written');
	end;

	if (not gConfigValuesEdited) and (ConfigForm.ChangesMadeToDefaultValues) then
		ConfigFileName.caption := oldCaptionStatus
	else
		ConfigFileName.caption := gCfgFilename;
end;

procedure TKinFertForm.FileQuitMenuClick(Sender: TObject);
begin
	if gSimulationRunning then begin
		exit;
	end;
	Self.Show;
	Close;
	Application.Terminate;
	Halt;
end;

procedure TKinFertForm.GraphsBtnClick(Sender: TObject);
begin
	if gSimulationRunning then begin
		exit;
	end;
	GraphsForm.ShowModal;
end;

procedure TKinFertForm.FileOpenMenuClick(Sender: TObject);
begin
	if gSimulationRunning then begin
		exit;
	end;
	ChooseConfigButtonClick(Sender);
end;

procedure TKinFertForm.FormCloseQuery(Sender: TObject; var CanClose: boolean);
begin
	CanClose := not gSimulationRunning;
end;

procedure TKinFertForm.QuitBtnClick(Sender: TObject);
begin
	if gSimulationRunning then begin
		exit;
	end;
	Self.Show;
	Close;
	Application.Terminate;
	//Halt;
end;

procedure TKinFertForm.Reset_nRunsClick(Sender: TObject);
{Forgets the results kept from earlier runs. g_nRuns and g_nRuns_aggrKinship count the simulations
 made since the program started, and the output charts draw one curve per simulation, so without
 this the curves accumulate from run to run. clearResults sets both counts back to zero and
 releases the stored tables, so the next run is again the first.}
begin
	if gSimulationRunning then begin
		exit;
	end;
	simulationRan := false;
	clearResults (g_nRuns);
	GraphsForm.ClearAll;
	{defaultConfigFile;
	defaultConfig;}
end;

procedure TKinFertForm.runSimulClick(Sender: TObject);
begin
	if gSimulationRunning then begin
		exit;
	end;
	resetProgressBar;
	if (gMainPathToResult = '') then begin
		ShowMessage('Output directory should have been selected first!');
		exit;
	end;
	gSimulationRunning := true;
	{full speed with the window in the background, and no idle sleep, until endSimulation}
	keepAwakeBegin;
	
	mainThread := TKinFertMainThread.Create(True); // This way it doesn't start automatically

	gPathToResult := gMainPathToResult;

	LookMemory;
	errorShape.brush.color := clGreen;
	errorShape.Hint := 'No error';
	errorShape.ShowHint := true;
	gDebugError := false;

	gPathToConfig := ExtractFilePath(gCfgFilename);
	
	self.statusCaption ('started');
	self.ClearLog();

{$IFDEF VerboseProfiler}
timeProfile_initProc();
timeProfile_init(2000);
timeProfile_silent();
timeProfile_start();
{$ENDIF}

	mainThread.Start;

end;

procedure TKinFertForm.endSimulation(Sender: TObject);
var
	errorMessage: string;
begin
	self.FlushString({%H-}PtrInt(nil));
	self.statusCaption ('finished, simulation: ' + IntToStr (g_nRuns));
	simulationRan := True;
	if gRunStopped then begin
		errorShape.brush.color := clRed;
		self.statusCaption ('stopped: see the messages in the log');
	end else
	if gDebugError then begin
		errorShape.brush.color := clRed;
		{A failed check sets gDebugError, so say what failed and where to read it. The wording
		 follows the table at the end of the memo exactly, which the old line did not: it
		 printed verificationFailures, which at that time counted the messages from
		 writeAndWait as well as the failures of checks, while the table counted them apart. A
		 single fault caught twice, once by the check that saw each case and once by the
		 routine that summarised it, was announced as three failures.

		 Checks are counted here by check and not by occurrence, since one invariant that
		 failed twice is one problem and not two; the number of occurrences is given in
		 brackets.}
		if (verificationFailedChecks > 0) or (verificationReports > 0) then begin
			errorMessage := '';
			if (verificationFailedChecks > 0) then begin
				errorMessage := IntToStr (verificationFailedChecks) + ' check';
				if (verificationFailedChecks > 1) then errorMessage := errorMessage + 's';
				errorMessage := errorMessage + ' failed';
				if (verificationFailures > verificationFailedChecks) then
					errorMessage := errorMessage + ' (' + IntToStr (verificationFailures) + ' cases)';
			end;
			if (verificationReports > 0) then begin
				if (errorMessage <> '') then errorMessage := errorMessage + ' and ';
				errorMessage := errorMessage + IntToStr (verificationReports) + ' problem';
				if (verificationReports > 1) then errorMessage := errorMessage + 's';
				errorMessage := errorMessage + ' reported';
			end;
			errorMessage := errorMessage +
				'. See the table at the end of the memo, and verification.txt in the results folder';
		end else
			errorMessage := 'Error in the code. Look at the debug file...';
		errorShape.Hint := errorMessage;
		errorShape.ShowHint := true;
		self.statusCaption (errorMessage);
	end;

	keepAwakeEnd;
	gSimulationRunning := false;
end;

procedure TKinFertForm.resetProgressBar;
{An empty zip progress bar. Setting the position to 0 when it is already 0 changes nothing: the
 LCL passes a value to the widget only when it differs. On the Mac the bar was drawn full, in blue,
 before any zipping, while Windows drew it empty. The style and the position are therefore changed
 and set back, so that the widget receives a plain bar (not the animated kind) at 0 of 0 to 100.}
begin
	ProgressBar.Min := 0;
	ProgressBar.Max := 100;
	{The style is no longer switched to the animated kind and back: on Windows the bar then stayed
	 full, in green, and on the Mac in blue (23 November 2026). Changing the position is enough: the
	 LCL then sends the whole state of the bar to the widget, and on the Mac that includes the plain
	 style (TCocoaWSProgressBar.ApplyChanges calls SetStyle).}
	if (ProgressBar.Style <> pbstNormal) then
		ProgressBar.Style := pbstNormal;
	ProgressBar.Position := 1;
	ProgressBar.Position := 0;
end;

{The bar is emptied at the start of each file of a list the same way as at the start of a run.
 It was set to 0 through ZipProgressHandler, which changes the position only, and the bar of
 the second file was then seen still full from the zip of the first one.}
procedure TKinFertForm.queueResetProgressBar;
begin
	Application.QueueAsyncCall(@AsyncResetProgressBar, 0);
end;

procedure TKinFertForm.AsyncResetProgressBar(Data: PtrInt);
begin
	if not Application.Terminated then
		resetProgressBar;
end;

procedure TKinFertForm.FormShowResetProgress(Sender: TObject);
begin
	resetProgressBar;
end;

procedure TKinFertForm.AsyncProgressBar(Data: PtrInt);
var
	myData: AsyncData;
begin
	try
		if (not Application.Terminated) then
		begin
			myData := {%H-}pAsyncData(Data)^;
			ProgressBar.Position := round(myData.perCent);
			//ProgressEdit.text := inttostr (round(percent));
			//ProgressEdit.Update;
			Application.ProcessMessages
		end;
	finally
		Dispose({%H-}PAsyncData(Data));
	end;
end;

procedure TKinFertForm.ZipProgressHandler(Sender: TObject; const percent: Double);
var
	pData: pAsyncData;
begin
	new (pData);
	pData^.perCent := percent;
	Application.QueueAsyncCall(@AsyncProgressBar, {%H-}PtrInt(pData));
end;

procedure TKinFertForm.setOutputPath(path:string);
begin
	gMainPathToResult := path;
	g_GENPARAM.OUTPUT_DIRECTORY.value := gMainPathToResult;
	OutputDirName.Caption := gMainPathToResult;
	self.WriteStdPath (kStateOutputDir, gMainPathToResult);
end;

procedure TKinFertForm.OutputDirButtonClick(Sender: TObject);
var
	path: string;
begin
	if gSimulationRunning then begin
		exit;
	end;
	if OutputDirectoryDialog.Execute then
	begin
		path := OutputDirectoryDialog.FileName + PathDelim;
		self.setOutputPath(path);
		self.statusCaption ('Output directory selected..');
	end;
end;

procedure TkinFertForm.WriteStdPath (baseName, path: string);
var
	f: TFileType; // used in the main thread only
	aDir: string;
	res: longint;
begin
	aDir := kinFertStateDir;
	{The folder belongs to KinFert and does not exist until the first write, so it is made
	 here, with every level of it. There is deliberately no message when that fails:
	 WriteStdPath can be reached from ReadStdPath during FormCreate, and at that moment
	 myBufferStr has not been created yet, so the log of the main window cannot be written
	 to. A failure leaves the two folders unremembered from one session to the next, which
	 is plain enough to the user, and this is a folder the user always owns.}
	if not DirectoryExists (aDir) then
		if not ForceDirectories (ExcludeTrailingPathDelimiter (aDir)) then
			exit;
	f := TFileType.Create (stateFilePath (baseName), res, 'WRITESTDPATH');
	if res = 0 then begin
		cWriteLn (f, path);
	end;
	f.Destroy;
end;

procedure TKinFertForm.AsyncFlushString;
begin
	Application.QueueAsyncCall(@FlushString, {%H-}PtrInt(nil));
end;

procedure TKinFertForm.FlushString(Data: PtrInt);
var
	ind: longint;
begin
	if (not Application.Terminated) then begin
		myUpdateCount := 0;
		if myBufferStr.Count = Log.Lines.Count then exit;
		Log.lines.beginUpdate;
		Log.WordWrap := False;
		for ind := Log.Lines.Count + 1 to myBufferStr.Count do
			Log.Lines.Add (myBufferStr.Strings[ind-1]);
		Log.sellength := 0;
		{$IFDEF WINDOWS}
		SendMessage(Log.Handle, EM_SCROLLCARET, 0, 0);
		{$ENDIF}
		Log.SetFocus;
		//Log.WordWrap := True;
		Log.SelStart := Length(Log.Text);
		Log.CaretPos := Point(0, Log.Lines.Count-1);
		Log.lines.endUpdate;
		Log.SelStart := Length(Log.Text);
		Log.CaretPos := Point(0, Log.Lines.Count-1);
	end;
end;

{The log of each file of a list (KF-256). Every file of a list was saved with the whole memo,
 which is not cleared between them, so the log of the third file held those of the first two
 as well. The worker now marks where each file starts, and the save of that file writes the
 lines from the mark on. Both are queued calls, run on the main thread in the order the worker
 made them, after the lines written before them and before those written after them, so the
 mark and the end of the part fall exactly between two files. The memo itself is kept whole.}
procedure TKinFertForm.markLogStart;
begin
	Application.QueueAsyncCall(@AsyncMarkLogStart, 0);
end;

procedure TKinFertForm.AsyncMarkLogStart(Data: PtrInt);
begin
	logFirstLine := myBufferStr.Count;
end;

procedure TKinFertForm.saveLogFrom (fileNameWithPath: string; firstLine: longint);
var
	part: TStringList;
	ind: longint;
begin
	if (firstLine <= 0) then begin
		saveLog (fileNameWithPath);
		exit;
	end;
	part := TStringList.Create;
	try
		for ind := firstLine to myBufferStr.Count - 1 do
			part.Add (myBufferStr.Strings [ind]);
		part.SaveToFile (fileNameWithPath);
	finally
		part.Free;
	end;
end;

procedure TKinFertForm.ClearLog;
begin
	//Log.text := '';
	Log.Clear;
	myBufferStr.Clear;
	logFirstLine := 0;
	myLine := '';
	myUpdateCount := 0;
end;

procedure TKinFertForm.writeExec(pData: pAsyncData);
begin
	IOResult;
	assignFile (pData^.outFile.fileHandle, pData^.outFile.filenameWithPath);
	if pData^.outFile.writtenTo then
		append(pData^.outFile.fileHandle)
	else
		rewrite(pData^.outFile.fileHandle);
	if pData^.text = pData^.outFile.messageEnd then
		pData^.outFile.FAFinished := true
	else begin
		write (pData^.outFile.fileHandle, pData^.text);
		pData^.outFile.writtenTo := true;
	end;
	closeFile (pData^.outFile.fileHandle);
end;

procedure TKinFertForm.AsyncWrite(Data: PtrInt);
var
	pData: pAsyncData;
begin
	try
		if (not Application.Terminated) then
		begin
			pData := {%H-}pAsyncData(Data);
			self.writeExec (pData);
		end;
	finally
		Dispose({%H-}PAsyncData(Data));
	end;
end;

procedure TKinFertForm.myWrite(outFile: TFileType; s: string);
var
	pData: pAsyncData;
begin
	new (pData);
	pData^.text := s;
	pData^.outFile := outFile;
	Application.QueueAsyncCall(@AsyncWrite, {%H-}PtrInt(pData));
end;

procedure TKinFertForm.writeLnExec(pData: pAsyncData);
begin
	IOResult;
	assignFile (pData^.outFile.fileHandle, pData^.outFile.filenameWithPath);
	if pData^.outFile.writtenTo then
		append(pData^.outFile.fileHandle)
	else
		rewrite(pData^.outFile.fileHandle);
	writeLn (pData^.outFile.fileHandle, pData^.text);
	pData^.outFile.writtenTo := true;
	closeFile (pData^.outFile.fileHandle);
end;

procedure TKinFertForm.AsyncWriteLn(Data: PtrInt);
var
	pData: pAsyncData;
begin
	try
		if (not Application.Terminated) then
		begin
			pData := {%H-}pAsyncData(Data);
			self.writeLnExec (pData);
		end;
	finally
		Dispose({%H-}PAsyncData(Data));
	end;
end;

procedure TKinFertForm.myCloseFiles(Data: PtrInt);
begin
	closeAllFiles();
end;

procedure TKinFertForm.myWriteLn(outFile: TFileType; s: string);
var
	pData: pAsyncData;
begin
	new (pData);
	pData^.text := s;
	pData^.outFile := outFile;
	Application.QueueAsyncCall(@AsyncWriteLn, {%H-}PtrInt(pData));
end;

procedure TKinFertForm.doMemoWrite(s: string);
var
	pData: pAsyncData;
begin
	new (pData);
	pData^.text := s;
	Application.QueueAsyncCall(@AsyncMemoWrite, {%H-}PtrInt(pData));
end;

procedure TKinFertForm.MemoWriteExec(s: string);
begin
	myLine := myLine + s;
	myUpdateCount := myUpdateCount + length(s);

	self.statusCaptionExec ( gWorkingMessage + '... ' );
end;

procedure TKinFertForm.AsyncMemoWrite(Data: PtrInt);
var
	myData: AsyncData;
begin
	try
		if (not Application.Terminated) then
		begin
			myData := {%H-}pAsyncData(Data)^;
			self.MemoWriteExec (myData.text);
		end;
	finally
		Dispose({%H-}PAsyncData(Data));
	end;
end;

procedure TKinFertForm.MemoWriteLnExec(s: string);
var
	strDots: string = '......';
    countDots: longint = 1;
	isCompletion: boolean;
begin
	{tested before the pending part of a line is put in front of it: with a memoWrite pending, the
	 two were joined, the message of the end of the run was not recognised and the window waited}
	isCompletion := (s = kEndThreadMessage);
	s := myLine + s;
	myLine := '';
	myBufferStr.Add (s);
	myUpdateCount := myUpdateCount + length(s);
	if isCompletion then begin
		self.FlushString({%H-}PtrInt(nil));
        memoWriting := false;
	end;

	if (myUpdateCount > 0) or simulationRan then begin
        countDots := max(1, trunc(myUpdateCount / 10));
        countDots := min(6, countDots);
		self.FlushString({%H-}PtrInt(nil));
		self.statusCaptionExec ( gWorkingMessage + ' ' + copy (strDots, 1, countDots) );
	end else begin
        if myUpdateCount < 50 then
        	self.statusCaptionExec ( gWorkingMessage + ' ...' )
		else
			self.statusCaptionExec ( gWorkingMessage + ' ......' );
	end;
end;

procedure TKinFertForm.AsyncMemoWriteLn(Data: PtrInt);
var
	myData: AsyncData;
begin
	try
		if (not Application.Terminated) then
		begin
			myData := {%H-}pAsyncData(Data)^;
			self.MemoWriteLnExec (myData.text);
		end;
	finally
		Dispose({%H-}PAsyncData(Data));
	end;
end;

procedure TKinFertForm.doMemoWriteLn(s: string);
var
	pData: pAsyncData;
begin
	new (pData);
	pData^.text := s;
	Application.QueueAsyncCall(@AsyncMemoWriteLn, {%H-}PtrInt(pData));
end;

procedure TKinFertForm.statusCaptionExec(s: string);
begin
	status.caption := s;
end;

procedure TKinFertForm.statusCaption(s: string);
	var
	pData: pAsyncData;
begin
	new (pData);
	pData^.text := s;
	Application.QueueAsyncCall(@AsyncStatusCaption, {%H-}PtrInt(pData));
end;

procedure TKinFertForm.AsyncStatusCaption(Data: PtrInt);
var
	myData: AsyncData;
begin
	try
		if (not Application.Terminated) then
		begin
			myData := {%H-}pAsyncData(Data)^;
			self.statusCaptionExec (myData.text);
		end;
	finally
		Dispose({%H-}PAsyncData(Data));
	end;
end;

procedure TKinFertForm.MainThreadMessage(sender: TObject; s: string);
begin
	memoWriteLn ([s]);
	if s = kEndThreadMessage then
		self.endSimulation(sender)
end;

{=============== KinFertMainThread class ================}
Constructor TKinFertMainThread.Create(CreateSuspended : boolean);
begin
	inherited Create(CreateSuspended);
	FreeOnTerminate := True;
	OnTerminate := @KinFertForm.endSimulation;
end;

procedure TKinFertMainThread.ShowStatus;
// this method is executed by the mainthread and can therefore access all GUI elements.
begin
	KinFertForm.MainThreadMessage(self, fStatusText);
end;

// ==> Claude level 4  KF-154 OPEN-LOW
//   KF-154: On Linux (GTK2), a run in a worker thread that touches the forms stops the program
//   Seen with the headless runner when it ran doIt in a thread, as TKinFertMainThread does: GTK
//   stopped the program with "gtk_container_propagate_expose: assertion failed". Something reached
//   from doIt changes a control directly instead of through the queued calls. macOS has tolerated it
//   so far; Windows and Linux may not. Not investigated further: find the direct calls (a status
//   caption, ZipProgressHandler, a dialog value set from readCmdFile) before any Linux release.
// <== Claude end
procedure TKinFertMainThread.Execute;
var
	filename: string;
	indFile: longint;
	nFiles: longint = 1;
	whyStartUp: string;
	isList: boolean;
begin
	FAFinished:=false;
	KinFertForm.memoWriting := true;
	fStatusText := 'KinFert main thread starting...';
	//Synchronize(@Showstatus);
	memoWriteLn ([fStatusText]);
	gRunStopped := false;
	try

	if length (gConfigFileCollection) > 0 then begin
		nFiles := length (gConfigFileCollection);
	end;
	isList := length (gConfigFileCollection) > 0;
	for indFile := 1 to nFiles do begin
		waitForQueuedClose;	{the files of the previous run are closed by the main thread first}
		Inc (g_nRuns);
		if length (gConfigFileCollection) > 0 then begin
			filename := gConfigFileCollection [indFile-1];
			KinFertForm.markLogStart;
			KinFertForm.queueResetProgressBar;
			if not doIt ( filename, initAndReadFile ) then begin gRunStopped := true; break; end;
			if runSaveLog then
				KinFertForm.queueSaveLog;
		end else begin
			filename := ExtractFileName(gCfgFilename);
			if (g_nRuns > 1) then begin
				//if adjustedValuesSaved() and
				// MessageBoxTwoChoices ('Run new simulation and forget adjusted values?', 'Reset environment') then begin
				{the adjusted values of the previous run are put back to those read only when the regimes
				 must be started up again; otherwise the run keeps them (initParams, the fingerprints)}
					if not regimeStartUpCanBeSkipped (whyStartUp) then
						initAdjustedValues();
					if not doIt ( filename, noInitAndNoReadFile ) then begin gRunStopped := true; break; end;
					if runSaveLog then
						KinFertForm.queueSaveLog;
				//end else
				//	doIt ( filename, noInitAndNoReadFile );
			end else
				if not doIt ( filename, noInitAndNoReadFile ) then begin gRunStopped := true; break; end;
				if runSaveLog then
					KinFertForm.queueSaveLog;
		end;
	end;

	{Each file of a list is run with initAndReadFile, which ends with end_runs: the regimes, the
	 parameter objects and the tables of the fertility model are released. Init_runs, which makes
	 them again, was called only when the whole list had run. After a file that stopped (one that
	 does not exist, for instance), the program was left without them: reading a settings file,
	 even the same list again, stopped with an error in initFertilityModel, its tables being empty.
	 The program is now set up again in both cases; the list is kept when a file stopped, so that it
	 can be run again once corrected.}
	if (length (gConfigFileCollection) > 0) then begin
		if not gRunStopped then
			SetLength (gConfigFileCollection, 0);
		Init_runs;
	end;
	except
		on E: Exception do begin
			gRunStopped := true;
			memoWriteLn (['===> ERROR: the run stopped on an exception: ', E.Message]);
			try
				AsyncCloseFiles;
			except
			end;
		end;
	end;

	
{$IFDEF VerboseProfiler}
	timeProfile_talkative(); timeProfile_end();
	timeProfile_print_proc ();
{$ENDIF}
	fStatusText := kEndThreadMessage;
	//Synchronize(@Showstatus);
	memoWriteLn ([fStatusText]);
	while (KinFertForm.memoWriting) do
	// wait for memo log update to complete
		ThreadSwitch;
	{after a list, each file has saved its own log already; saving again here wrote the lines that
	 follow the last file, or a file that stopped, under the name of the last file read}
	if runSaveLog and not isList then
		KinFertForm.queueSaveLog;
	FAFinished:= true;
end;
initialization
{$I kinfertres.lrs}

end.

