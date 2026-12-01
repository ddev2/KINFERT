{$I Defines.pas}
// ==> Claude level 5  Work left that has no place in the code (16 November 2026)
//   The tests, the release and the documentation. Each line names the item; its full text is
//   in docs-private/KinFert-Checklist.md.
//   KF-063 CHECK-HIGH (level 5): Five reference configurations
//   KF-064 CHECK-HIGH (level 5): The baseline binary
//   KF-065 CHECK-HIGH (level 5): Build the comparison tool
//   KF-066 CHECK-HIGH (level 5): The result log
//   KF-067 CHECK-HIGH (level 5): Commit the regression test
//   KF-068 CHECK-HIGH (level 5): A clean battery
//   KF-070 CHECK-LOW (level 5): Scale
//   KF-103 DOC-MEDIUM (level 5): What to say about results produced with earlier versions
//   KF-104 DOC-MEDIUM (level 5): Replace the holding statement
//   KF-105 DOC-MEDIUM (level 5): Manual chapters 13 and 14 and the screenshots
//   KF-106 DOC-MEDIUM (level 5): Answer the open questions of Manual Appendix F
//   KF-107 DOC-MEDIUM (level 5): Bring the manual up to the work of this year
//   KF-108 DOC-MEDIUM (level 5): Release notes
//   KF-109 DOC-MEDIUM (level 5): The manual must describe the corrected fecundability and infant-death models
//   KF-131 DOC-LOW (level 7): Document the DemoCare format and its link file
//   KF-132 DOC-LOW (level 7): Fold the reasoning of the fixed items into developer notes
//   KF-218 DOC-MEDIUM (level 7): Manual and README corrections from the audit
//   KF-151 DECISION-LOW (level 8): Model extensions suggested by the literature review
// <== Claude end
program KinFert;

uses
	{$IFDEF UNIX}
	cthreads,
	{$ENDIF}
	Interfaces, // this includes the LCL widgetset
	Dialogs, sysutils, Forms, tachartlazaruspkg, Declarations, LazMain, LazConfig,
        LazOutput, ComponentHelper, LazGraph, LazUtiles, LazLowlevel, DocForm,
// >>> Claude 2026-11-18 start  KF-235 FIXED-HIGH
//        LazKinSelection, Lazkinoutputfields, LazDemoCareFields, LazKinHeirSet, LazKinDecedentSet;
        LazKinSelection, Lazkinoutputfields, LazDemoCareFields;
// <<< Claude 2026-11-18 end

{$R *.res}
var
	temp: longint = 0;

begin
{$if declared(useHeapTrace)}
	globalSkipIfNoLeaks := true;
	if FileExists('heapTrace.log') then
		DeleteFile('heapTrace.log');
	setHeapTraceOutput('heapTrace.log');
	HaltOnError := False;
	GlobalSkipIfNoLeaks := True;
{$endIf}
	RequireDerivedFormResource:=True;
  Application.Title:='KinFert';
  Application.Scaled:=True;
	Application.Initialize;
	Application.CreateForm(TKinFertForm, KinFertForm);
	KinFertForm.Left := 0;
	KinFertForm.Top := 0;

	Application.CreateForm(TConfigForm, ConfigForm);
	ConfigForm.Left := 0;
	ConfigForm.Top := 0;
	Application.CreateForm(TLowLevelForm, LowLevelForm);
	LowLevelForm.Left := 0;
	LowLevelForm.Top := 0;
	LowLevelForm.Width := 495;
	LowLevelForm.Height := 580;
	Application.CreateForm(TOutputForm, OutputForm);
	OutputForm.Left := 0;
	OutputForm.Top := 0;
	Application.CreateForm(TUtilesForm, UtilesForm);
	UtilesForm.Left := 0;
	UtilesForm.Top := 0;
	Application.CreateForm(TGraphsForm, GraphsForm);
	GraphsForm.Left := 0;
	GraphsForm.Top := 0;
	Application.CreateForm(TDocumentation, Documentation);
	Documentation.Left := 0;
	Documentation.Top := 0;
	Documentation.Width := 872;
	Documentation.Height := 268;
        Application.CreateForm(TKinSelectionForm, KinSelectionForm);
  Application.CreateForm(TKinOutputFields, KinOutputFields);
  Application.CreateForm(TDemoCareFields, DemoCareFields);
// >>> Claude 2026-11-18 start  KF-235 FIXED-HIGH
//  Application.CreateForm(THeirsSet, HeirsSet);
//  Application.CreateForm(TDecedentsSet, DecedentsSet);
// <<< Claude 2026-11-18 end
	Application.Run;
end.

