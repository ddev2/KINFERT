{$I Defines.pas}
program KinFertRun;
{The regression runner (tools/regression.py builds and calls it). It runs one settings file
 through the code of the KinFert application, with its forms created and the main form shown,
 saves the log and quits:
   KinFertRun <settings folder> <settings file> <output folder> <log file>
 It is built from a copy of the sources made by sync.py (tools/runner/src), in which every log
 line is also written to stderr, so that the log survives a halt. Nothing in the project
 folder is changed. doIt runs in the main thread: on Linux (gtk2) a worker thread that touches
 the forms stops the program, and on Linux a display is needed (Xvfb is enough).}
uses
	{$IFDEF UNIX}
	cthreads,
	{$ENDIF}
	Interfaces, Classes, sysutils, Forms, tachartlazaruspkg, Declarations, LazMain, LazConfig,
	LazOutput, ComponentHelper, LazGraph, LazUtiles, LazLowlevel, DocForm,
	LazKinSelection, Lazkinoutputfields, LazDemoCareFields,	{the heirs and decedents set dialogs were removed on 18 November 2026 (KF-235)}
	ReadCmdFileUnit, Utilities;

type
	TExcHandler = class
		procedure OnExc(Sender: TObject; E: Exception);
	end;

procedure TExcHandler.OnExc(Sender: TObject; E: Exception);
var
	i: longint;
	frames: PPointer;
begin
	writeln (stderr, 'RUNNER exception: ', E.ClassName, ': ', E.Message);
	writeln (stderr, BackTraceStrFunc (ExceptAddr));
	frames := ExceptFrames;
	for i := 0 to ExceptFrameCount - 1 do
		writeln (stderr, BackTraceStrFunc (frames[i]));
	flush (stderr);
end;

var
	exc: TExcHandler;
	ok: boolean;
	sl: TStringList;
begin
	RequireDerivedFormResource := True;
	Application.Initialize;
	exc := TExcHandler.Create;
	Application.OnException := @exc.OnExc;
	Application.CreateForm(TKinFertForm, KinFertForm);
	Application.CreateForm(TConfigForm, ConfigForm);
	Application.CreateForm(TLowLevelForm, LowLevelForm);
	Application.CreateForm(TOutputForm, OutputForm);
	Application.CreateForm(TUtilesForm, UtilesForm);
	Application.CreateForm(TGraphsForm, GraphsForm);
	Application.CreateForm(TDocumentation, Documentation);
	Application.CreateForm(TKinSelectionForm, KinSelectionForm);
	Application.CreateForm(TKinOutputFields, KinOutputFields);
	Application.CreateForm(TDemoCareFields, DemoCareFields);
	KinFertForm.Show;	{the log memo takes the focus as it is written to}

	gPathToConfig := IncludeTrailingPathDelimiter (ParamStr (1));
	gMainPathToResult := IncludeTrailingPathDelimiter (ParamStr (3));
	gPathToResult := gMainPathToResult;
	g_GENPARAM.OUTPUT_DIRECTORY.value := gMainPathToResult;

	Inc (g_nRuns);	{as TKinFertMainThread.Execute does before each run}
	ok := false;
	try
		ok := doIt (ParamStr (2), initAndReadFile);
	except
		on E: Exception do
			exc.OnExc (nil, E);
	end;
	Application.ProcessMessages;
	KinFertForm.FlushString (0);
	sl := TStringList.Create;
	sl.Assign (KinFertForm.Log.Lines);
	sl.Add ('RUNNER: doIt returned ' + BoolToStr (ok, true));
	sl.SaveToFile (ParamStr (4));
	sl.Free;
	if ok then Halt (0) else Halt (1);
end.
