{$I Defines.pas}
unit ReadCmdFileUnit;

interface
uses
	{$IFDEF UNIX}
	cthreads,
	{$ENDIF}
	Math,
	Declarations, DemographicRegime, SpecialRuns, Fertility, Utilities,
	{$IFDEF VerboseProfiler}Profiler,{$ENDIF}
	Variants, RandomNumbers, Init, StringOfLib, SysUtils;
	
	function readCmdFile (filename: string; var numberOfSimulations: longint; readFile: boolean): boolean;
	function processLine (inFile: TFileType; var aLineReadString: string): longint;
	procedure initCmd (p: pStructDemographicRegimeSettings = nil);
    procedure initAdjustedValues;
    procedure saveAdjustedValues;
    function adjustedValuesSaved(): boolean;
	{THE FINGERPRINTS of the values in memory: see the implementation}
	procedure cohortFileWasRead (const fileNameWithPath: string);
	function cohortValuesChanged: boolean;
	function regimeStartUpCanBeSkipped (out why: string): boolean;
	procedure regimeStartUpBegin;
	procedure regimeStartUpDone;
	procedure saveCohortFileBesideSettings (const folder: string);
	procedure init_runs;
	procedure defaultConfig ();
	procedure end_runs;
	procedure dumpConfigInfo (path, dumpFileName: string; forceSave: boolean = false; writeDemRegFile: boolean = false; writeDumpFile: boolean = true);
	function doIt ( filename: string; mode: DoItModes ): boolean;
	function runSaveLog: boolean;
	function runLogFile: string;
	procedure commaToPeriod(var s: string);

implementation
{$IFDEF LAZARUS_GUI}
	uses kinship, LazMain, Mortality, Nuptiality, Classes, Inheritance;
{$ELSE}
	uses kinship, Mortality, Nuptiality, Classes, Inheritance;
// >>> Claude 2026-12-03 start  KF-270 a stray '/' before {$ENDIF} stopped the build of kinfertcli
// /{$ENDIF}
{$ENDIF}
// <<< Claude 2026-12-03 end
	
	type
		initType = record
			//name: string;
			min, max: longint;
			vartype: integer;
			d: array of double;
			l: array of longint;
			g: GenericName;
			g_created: boolean;
			//changed: boolean;
			//comment: string;
		end;
		
		initType2D = record
			//name: string;
			min1, max1: longint;
			min2, max2: longint;
			vartype: integer;
			d: array of array of double;
			l: array of array of longint;
			g: GenericName;
			g_created: boolean;
			//changed: boolean;
			//comment: string;
		end;

	const
		kMaxValueMain = 5;
		kMaxValueExtended = 8;
		kMaxValueInternals = 5;
		kMaxValueExtended2D = 1;
		
		defaultDumpFileName = 'KINFERT_DUMP.TXT';

		kNoCommand = 0;
		kComment = 1;
		kCommand = 2;
		kArrayValue = 3;
		kExternalCommandFile = 4;
		kDocumentation = 5;
		kEndDoc = '---';
		kEndDocShort = '---';
		
	var
		dumpFileName: string = defaultDumpFileName;
		gIgnoredCohortsMessage: string = '';
		gInitValues: boolean = false;
		{true while DumpAllCmdFile writes its file: with DUMPALL everything is written, whatever
		 WRITE_ONLY_CHANGES says (see onlyChanges)}
		gDumpingAll: boolean = false;
		gInitValueMain : array [0..kMaxValueMain-1] of initType;
		gInitValueExtended : array [0..kMaxValueExtended-1] of initType;
		gInitValueInternals : array [0..kMaxValueInternals-1] of initType;
		gInitValueExtended2D : array [0..kMaxValueExtended2D-1] of initType2D;
		gLineReadString_NotProcessed: string;
		{the biological tables read from the settings file being read, kept until the
		 whole file is read, and the regime that initCmd bound the tables to}
		gTablesRead: array of record
			name: string;
			firstIndex: longint;
			values: array of double;
		end;
		gTablesRegime: pStructDemographicRegimeSettings = nil;
		{did the settings file give PARTNER_DECEDENT? If not, it follows FIND_DECEDENTS (readCmdFile)}
		gPartnerDecedentInFile: boolean = false;
	
	procedure upCase (var s: string);
	var
		i, ls: integer;
	begin
		ls := length (s);
		for i := 1 to ls do
			if (s [i] >= 'a') and (s [i] <= 'z') then
				s [i] := char (integer (s[i]) - 32);
	end;

	procedure commaToPeriod(var s: string);
	var
		i: integer;
	begin
		while Pos (',', s) > 0 do begin
			i := Pos (',', s);
			s[i] := '.';
		end;
	end;
	
	procedure tabToBlank(var s: string);
	var
		i: integer;
	begin
		while Pos (tab, s) > 0 do begin
			i := Pos (tab, s);
			s[i] := ' ';
		end;
	end;
	
	procedure stripBlank(var s: string);
	var
		i, ls: integer;
		t: string;
	begin
		while Pos (' ', s) > 0 do begin
			i := Pos (' ', s);
			ls := length (s);
			if ( i = ls ) then
				t := copy (s, 1, i-1) 
			else
				t := copy (s, 1, i-1) + copy (s, i+1, ls-i);
			s := t;
		end;
	end;
	
	procedure stripBlankBeginEnd(var s: string);
	var
		i, ls: integer;
	begin
		{Begin}
		ls := length (s);
		for i := 1 to ls do
			if (s [i] <> ' ') then
				break;
		ls := ls - i + 1;
		s := RightStr (s, ls);
		{End}
		ls := length (s);
		for i := ls downto 1 do
			if (s [i] <> ' ') then
				break;
		ls := i;
		s := LeftStr (s, ls);
	end;
	
	function commentLine (aLine: string; includeBlankLine: boolean = true): boolean;
	var
		res: boolean;
	begin
		if (aLine = '') then res := includeBlankLine
				else
			res := (	(aLine[1] = '!') or
					(aLine[1] = '/') or
					(aLine[1] = '*') or
					(aLine[1] = '#') or
					(aLine = ' ' )
				);

		commentLine := res;
	end;
	
	procedure forgetCmd();
	var
		i: integer;
	begin
		if not gInitValues then exit;
		gInitValues := false;

		for i := 0 to kMaxValueMain-1 do
			if gInitValueMain[i].g_created then
				GenericName (gInitValueMain[i].g).Destroy;
		for i := 0 to kMaxValueExtended-1 do
			if gInitValueExtended[i].g_created then
				GenericName (gInitValueExtended[i].g).Destroy;
		for i := 0 to kMaxValueInternals-1 do
			if gInitValueInternals[i].g_created then
				GenericName (gInitValueInternals[i].g).Destroy;
		for i := 0 to kMaxValueExtended2D-1 do
			if gInitValueExtended2D[i].g_created then
				GenericName (gInitValueExtended2D[i].g).Destroy;

	end;
	
	procedure initCmd (p: pStructDemographicRegimeSettings = nil);
	// prepare the DemographicRegime settings to be read (in the case there is only ONE)
	// if the DemographicRegime can vary, the values will not be read in the
	// main config file, but in a cohort files, so this will not be used
		procedure initValueMain_value (ind: longint; iv: initType);
		begin
			gInitValueMain[ind] := iv;
		end;
		procedure initValueExtended_value (ind: longint; iv: initType);
		begin
			gInitValueExtended[ind] := iv;
		end;
		procedure initValueInternals_value (ind: longint; iv: initType);
		begin
			gInitValueInternals[ind] := iv;
		end;
		procedure initValueExtended2D_value (ind: longint; iv2D: initType2D);
		begin
			gInitValueExtended2D[ind] := iv2D;
		end;
		
		var
			iv: initType;
			iv2D: initType2D;
			
	begin
		if p = nil then
			p := DemRegimeCollection_first;
		gTablesRegime := p;
		if gInitValues then forgetCmd;
		gInitValues := true;
		
		with iv do begin
			min:= 0; max:= kMaxNbChildren; vartype:= vardouble; d := p^.aPrioriPPR.value; l:= NIL;
			g := p^.aPrioriPPR;
			g_created := false;
		end;
		initValueMain_value (0, iv);
		with iv do begin
			min:= 0; max:= kMaxIndBirthIntervals; vartype:= vardouble; d := p^.effStopping.value; l:= NIL;
			g := p^.effStopping;
			g_created := false;
		end;
		initValueMain_value (1, iv);
		with iv do begin
			min:= 0; max:= kMaxIndBirthIntervals; vartype:= vardouble; d := p^.effSpacing.value; l:= NIL;
			g := p^.effSpacing;
			g_created := false;
		end;
		initValueMain_value (2, iv);
		with iv do begin
			min:= 0; max:= kMaxIndBirthIntervals; vartype:= vardouble; d := p^.meanTimeSpacing.value; l:= NIL;
			g := p^.meanTimeSpacing;
			g_created := false;
		end;
		initValueMain_value (3, iv);
		with iv do begin
			min:= 0; max:= kMaxNbChildren; vartype:= vardouble; d := p^.aPrioriPPR_adjusted.value; l:= NIL;
			g := p^.aPrioriPPR_adjusted;
			g_created := false;
		end;
		initValueMain_value (4, iv);

		with iv do begin
			min:= kMinAgeLife; max:= kMaxAgeLife; vartype:= vardouble; d := p^.mortalityInfo.survival_men; l:= NIL; {survival_men}
			g := GenericName.Create ('SURVIVAL_MEN', 'Proportion surviving by age for men', nil);
			g_created := true;
		end;
		initValueExtended_value (0, iv);
		with iv do begin
			min:= kMinAgeLife; max:= kMaxAgeLife; vartype:= vardouble; d := p^.mortalityInfo.survival_women; l:= NIL; {survival_women}
			g := GenericName.Create ('SURVIVAL_WOMEN', 'Proportion surviving by age for women', nil);
			g_created := true;
		end;
		initValueExtended_value (1, iv);
		with iv do begin
			min:= kMinAgeFert; max:= kMaxAgeFert; vartype:= vardouble; d := gDefinitive_sterility; l:= NIL; {gDefinitive_sterility}
			g := GenericName.Create ('DEFINITIVE_STERILITY', 'Definitive sterility by age for women', nil);
			g_created := true;
		end;
		initValueExtended_value (2, iv);
		with iv do begin
			min:= kMinAgeFert; max:= kMaxAgeFert; vartype:= vardouble; d := gFecundability; l:= NIL; {fecundability}
			g := GenericName.Create ('FECUNDABILITY', 'Mean fecundability by age for women', nil);
			g_created := true;
		end;
		initValueExtended_value (3, iv);
		with iv do begin
			min:= kMinAgeFert; max:= kMaxAgeFert; vartype:= vardouble; d := gIntrauterine_mortality_risk; l:= NIL; {gIntrauterine_mortality_risk}
			g := GenericName.Create ('INTRAUTERINE_MORTALITY_RISK', 'Intrauterine mortality risk by age of women. Fecundability after the last age depend on the age at sterility (like Leridon 2004)', nil);
			g_created := true;
		end;
		initValueExtended_value (4, iv);
		with iv do begin
			min:= kMinAgeFert; max:= kMaxAgeFert; vartype:= vardouble; d := gStillbirth_mortality_risk; l:= NIL; {gStillbirth_mortality_risk}
			g := GenericName.Create ('LATE_FOETAL_DEATH', 'Mortality risk near or during the delivery, by age of women', nil);
			g_created := true;
		end;
		initValueExtended_value (5, iv);
		with iv do begin
			min:= 1; max:= 8; vartype:= vardouble; d := gDistrib_intrauterine_mortality_risk; l:= NIL; {gDistrib_intrauterine_mortality_risk}
			g := GenericName.Create ('DISTRIB_INTRAUTERINE_MORTALITY', 'Cumulative proportion of intrauterine death, by month during the pregnancy', nil);
			g_created := true;
		end;
		initValueExtended_value (6, iv);

		with iv do begin
			min:= 0; max:= kMaxDurationUnionInMonths; vartype:= vardouble; d := p^.separationInfo.monthly_risk_separation; l:= NIL; {p^.monthly_risk_separation}
			g := GenericName.Create ('SEPARATION_RISK', 'Monthly risk of separation since the start of the union for childless couples', nil);
			g_created := true;
		end;
		initValueExtended_value (7, iv);

		with iv do begin
			min:= kMinAgeSingle;
			max:= kMaxAgeSingle_men;
			vartype:= vardouble;
			d := p^.pCurrUnionInfo^.prop_cel_men; l:= NIL;
			g := GenericName.Create ('PROP_SINGLE_MEN', 'Surviving proportion in singlehood state for men by age', nil);
			g_created := true;
		end;
		initValueInternals_value (0, iv);
		with iv do begin
			min:= kMinAgeSingle;
			max:= kMaxAgeSingle_women;
			vartype:= vardouble;
			d := p^.pCurrUnionInfo^.prop_cel_women; l:= NIL;
			g := GenericName.Create ('PROP_SINGLE_WOMEN', 'Surviving proportion in singlehood state for women by age', nil);
			g_created := true;
		end;
		initValueInternals_value (1, iv);
		with iv do begin
			min:= 0; max:= kMaxDistribFecundability; vartype:= vardouble; d := gDistrib_fecundability; l:= NIL; {gDistrib_fecundability}
			g := GenericName.Create ('DISTRIB_FECUNDABILITY', 'Heterogeneity of fecundability between women. We map a scale of 0 to 1 to the following cumulative distribution', nil);
			g_created := true;
		end;
		initValueInternals_value (2, iv);
		with iv do begin
			min:= 0; max:= kMaxMonthTemporarySterility; vartype:= vardouble; d := p^.temporary_sterility; l:= NIL; {p^.temporary_sterility}
			{the table is read as a survival curve, not as a cumulative distribution}
			g := GenericName.Create ('DISTRIB_AMENORRHEA', 'Proportion of women still in amenorrhea, by lunar month after the delivery: 1 at the delivery, falling to 0', nil);
			g_created := true;
		end;
		initValueInternals_value (3, iv);
		with iv do begin
			min:= 0; max:= kMaxDurationContraceptionUnionInMonths; vartype:= vardouble; d := p^.AccDurationContrAfterUnion; l:= NIL; {p^.AccDurationContrAfterUnion}
			g := GenericName.Create ('DURATION_CONTR_AFTER_UNION', 'Cumulative distribution of women who don''t practice contraception after the start of the union, in lunar months', nil);
			g_created := true;
		end;
		initValueInternals_value (4, iv);

		with iv2D do begin {IS THIS THE ONLY 2D INTERNAL TABLE? FOR THE MOMENT THEY ARE NOT READ AND SO NOR WRITTEN}
			min1:= 0; max1:= 1; min2:= kMinAgeUnion; max2:= kMaxAgeUnion; vartype:= vardouble; d := p^.pCurrUnionInfo^.prop_repartnering; l:= NIL; {p^.prop_repartnering}
			g := GenericName.Create ('REPARTNERING_PROP', 'Proportion entering another union by age at end of previous union (men=0, women=1)', nil);
			g_created := true;
		end;
		initValueExtended2D_value (0, iv2D);
		{The ranges the table in Declarations states are given to the parameters here, at the
		 end of the routine every path calls before a configuration file is read, so that a run
		 started from a file is held to the same limits as the dialog. The call is cheap and may be
		 repeated: setRange only stores. The cohorts a cohort file creates later are covered where
		 their parameters are created, in DemographicRegimeSettings_initialState.}
		forgetParameterRangesFound;
		applyParameterRanges (g_GENPARAM.listOfParams);
		applyParameterRanges (p^.listOfParams);
		reportParameterRangesNotFound;
	end;

	procedure assignTab (inp: variant; iv: initType);
	var
		i: longint;

	begin
		iv.g.changed := false;
		if iv.vartype = varint64 then begin
			for i := iv.min to iv.max do begin
				iv.g.changed := iv.g.changed or (iv.l[i] <> inp[i]);
				iv.l[i] := inp[i];
			end;
		end else if iv.vartype = vardouble then begin
			for i := iv.min to iv.max do begin
				iv.g.changed := iv.g.changed or (iv.d[i] <> inp[i]);
				iv.d[i] := inp[i];
			end;
		end
	end;
	
	procedure assignTab2D (inp: variant; iv: initType2D);
	begin
{		if iv.vartype = varint64 then begin
			for i := iv.min to iv.max do begin
				iv.l[i] := inp[i];
			end;
		end else if iv.vartype = vardouble then begin
			for i := iv.min to iv.max do begin
				iv.d[i] := inp[i];
			end;
		end}
	end;
	
	function ReadArrayOld (inFile: TFileType; iv: initType ): boolean;
	var
		i, i2: integer;
		ind: integer;
		a: variant;
		d: double;
	begin
		ReadArrayOld := FALSE;
		a:= VarArrayCreate([iv.min, iv.max], iv.vartype);
		for i := iv.min to iv.max do begin
			readln (inFile.fileHandle, ind, d);
			if ( ind < iv.min ) or ( ind > iv.max ) then begin
				writeAndWaitConst(['===> ERROR: error bad index ', iv.g.name]);
				exit;
			end;
			if ( d >= 0 ) then begin
				a [ind] := d;
				if (ind > i) then begin
					for i2 := i to ind-1 do begin
						if ( i > iv.min ) then begin
							a [i2] := a [i-1];
						end else begin
							a [i2] := a [ind];
						end;
					end;
				end;
			end else begin
				if ( ind > iv.min ) then begin
					for i2 := ind to iv.max do begin
						a [i2] := a [ind-1];
					end;
					break;
				end else begin
					writeAndWaitConst(['===> ERROR: error:', iv.g.name]);
					exit;
				end;
			end;
		end;
		
		assignTab (a, iv);
		VarClear (a);
		ReadArrayOld := true;
	end;
	
	procedure interpolateMissingValue(min, max: longint; var a: variant);
	var
		ind, i1, i2, i3: longint;
	begin
		ind := min;
		while (ind < max) do begin
			if a[ind] >= 0 then
				Inc ( ind )
			else begin
				{missing values}
				i1 := ind - 1;
				i2 := ind;
				while (a[i2] < 0) and (i2 < max) do
					Inc ( i2 );
				if i1 < min then begin
					{at the start of the array}
					for i1 := min to i2-1 do
						a[i1] := a[i2];
				end else if (i2 = max) and (a[i2] < 0) and (i1 >= min) then begin
					{at the end of the array}
					for i2 := i1+1 to max do
						a[i2] := a[i1];
				end else begin
					{we interpolate when the missing values are in the middle}
					for i3 := i1+1 to i2-1 do
						a[i3] := a[i1] + (a[i2]-a[i1]) * (i3-i1) / (i2-i1);
				end;
				ind := i2+1;
			end;
		end;
	end;

	{a copy of a biological table just read, for resolveTablesRead}
	procedure rememberTableRead (const iv: initType; const a: variant);
	var
		i, n: longint;
	begin
		if (overridableTableIndex (iv.g.name) < 0) and (informationTableIndex (iv.g.name) < 0) then exit;
		n := length (gTablesRead);
		for i := 0 to high (gTablesRead) do
			if (gTablesRead [i].name = iv.g.name) then n := i;
		if (n = length (gTablesRead)) then setLength (gTablesRead, n + 1);
		gTablesRead [n].name := iv.g.name;
		gTablesRead [n].firstIndex := iv.min;
		setLength (gTablesRead [n].values, iv.max - iv.min + 1);
		for i := iv.min to iv.max do
			gTablesRead [n].values [i - iv.min] := a [i];
	end;

// ==> Claude level 3  KF-040 DECISION-MEDIUM
//   KF-040 (was Audit 15 Sept, sections 3 and 4): ReadArray: no validation, not transactional,
//   empty array indexed below its bound
//   ReadArray tests only the index bounds: no finiteness, probability bound, monotonicity or
//   endpoint check on any of the nineteen tables, and the negative-value terminator makes a
//   negative value unrepresentable. It is not transactional (a bad row leaves the array half
//   written), an empty array is indexed below its lower bound (a compiled test raises
//   EVariantBadIndexError), and readStr has no status argument, so a malformed row raises
//   EInOutError instead of returning a failure.
	function ReadArray (inFile: TFileType; iv: initType ): boolean;
// <== Claude end
	var
		i, highestInd: integer;
		ind: integer;
		a: variant;
		d: double;
		aLineReadString: string; {the last line read from the command file}
		rowRead: boolean;

{$GOTO ON}
label onExit;
	begin
	{two objectives: catch errors (e.g. a line does not contain numbers but text). For that use ReadLn, store in a string, check and use ReadStr
	allow for sparse and unordered information: indexed values that are not contiguous or incomplete like:
	1 10
	5 20
	3 8
	7 -1
	and interpolate the missing values (here at position 2 and 4), and repeat from position 5 until the end of the array}

		ReadArray := FALSE;
		highestInd := iv.min - 1;
		a:= VarArrayCreate([iv.min, iv.max], iv.vartype);
		for i := iv.min to iv.max do a[i] := -1;
		while true do begin
			readln(inFile.fileHandle, aLineReadString);
			tabToBlank (aLineReadString);
			commaToPeriod (aLineReadString);
			stripBlankBeginEnd (aLineReadString);
			
			{A row that is not an index and a number used to raise EInOutError out of the
			 reader; it is now refused like any other bad row.}
			rowRead := true;
			try
				readStr (aLineReadString, ind, d);
			except
				on E: Exception do
					rowRead := false;
			end;
			if not rowRead then begin	{a goto may not leave the except block}
				writeAndWaitConst(['===> ERROR: ', iv.g.name, ': the row "', aLineReadString, '" is not an index followed by a value']);
				goto onExit;
			end;
			if ( ind < iv.min ) or ( ind > iv.max ) then begin
				writeAndWaitConst(['===> ERROR: error bad index ', iv.g.name]);
				goto onExit;
			end;
			if IsNan (d) or IsInfinite (d) then begin
				writeAndWaitConst(['===> ERROR: ', iv.g.name, ': the row "', aLineReadString, '" does not give a finite number']);
				goto onExit;
			end;
			{the limits of the dialog for the five tables of the demographic regime; a negative value
			 ends the table, so the lower limit needs no test}
			if ((iv.g.name = 'APRIORI_PPR') or (iv.g.name = 'ADJUSTED_PPR')) and (d > kMaxPPR) then begin
				writeAndWaitConst(['===> ERROR: ', iv.g.name, ': the value ', d, ' at index ', ind, ' is above ', kMaxPPR]);
				goto onExit;
			end;
			if ((iv.g.name = 'EFF_STOPPING_CONTRACEP') or (iv.g.name = 'PROP_USING_SPACING')) and (d > kMaxContraceptionProp) then begin
				writeAndWaitConst(['===> ERROR: ', iv.g.name, ': the value ', d, ' at index ', ind, ' is above ', kMaxContraceptionProp]);
				goto onExit;
			end;
			if (iv.g.name = 'WAITING_TIME_SPACING') and (d > kMaxWaitingTimeYears) then begin
				writeAndWaitConst(['===> ERROR: ', iv.g.name, ': the value ', d, ' at index ', ind, ' is above ', kMaxWaitingTimeYears, ' years']);
				goto onExit;
			end;
			if ( d >= 0 ) then begin
				{we read values}
				a [ind] := d;
				if ind > highestInd then highestInd := ind;
				if (ind = iv.max) then break;
			end else begin
				{A terminator before any value used to index the array below its lower
				 bound in the loop that follows.}
				if (highestInd < iv.min) then begin
					writeAndWaitConst(['===> ERROR: ', iv.g.name, ': the array ends before any value was given']);
					goto onExit;
				end;
				{negative value, so this is the end}
				{we recopy the last value we read up to the end}
				for i := highestInd+1 to iv.max do begin
					a [i] := a [highestInd];
				end;
				break;
			end;
		end;
		
		interpolateMissingValue(iv.min, iv.max, a);
		assignTab (a, iv);
		iv.g.readInConfigFile := true;
		rememberTableRead (iv, a);
		VarClear (a);
		ReadArray := true;
		onExit:
	end;

	function ReadArray2D (inFile: TFileType; iv: initType2D ): boolean; {à implémenter}
	var
		i, i2: integer;
		ind: integer;
		a: variant;
		d: double;
	begin
		ReadArray2D := FALSE;
		a:= VarArrayCreate([iv.min1, iv.max1, iv.min2, iv.max2], iv.vartype);
{		for i := iv.min to iv.max do begin
			readln (inFile.fileHandle, ind, d);
			if ( ind < iv.min ) or ( ind > iv.max ) then begin
				writeAndWaitConst(['===> ERROR: error bad index ', iv.name]);
				exit;
			end;
			if ( d >= 0 ) then begin
				a [ind] := d;
				if (ind > i) then begin
					for i2 := i to ind-1 do begin
						if ( i > iv.min ) then begin
							a [i2] := a [i-1];
						end else begin
							a [i2] := a [ind];
						end;
					end;
				end;
			end else begin
				if ( ind > iv.min ) then begin
					for i2 := ind to iv.max do begin
						a [i2] := a [ind-1];
					end;
					break;
				end else begin
					writeAndWaitConst(['===> ERROR: error:', iv.name]);
					exit;
				end;
			end;
		end;
}
		assignTab2D (a, iv);
		VarClear (a);
		ReadArray2D := true;
	end;
	
	function ReadValue (inFile: TFileType; aValueName: string ): boolean;
	var
		i: integer;

	begin		

		ReadValue := true;
		for i:=low(gInitValueMain) to high(gInitValueMain) do begin
			if ( aValueName = gInitValueMain [i].g.name ) then begin
				ReadValue := ReadArray ( inFile, gInitValueMain [i] );
				exit;
			end;
		end;
		for i:=low(gInitValueExtended) to high(gInitValueExtended) do begin
			if ( aValueName = gInitValueExtended [i].g.name ) then begin
				ReadValue := ReadArray ( inFile, gInitValueExtended [i] );
				exit;
			end;
		end;
		for i:=low(gInitValueInternals) to high(gInitValueInternals) do begin
			if ( aValueName = gInitValueInternals [i].g.name ) then begin
				ReadValue := ReadArray ( inFile, gInitValueInternals [i] );
				exit;
			end;
		end;
		ReadValue := FALSE;
	end;
	
	{WRITE_ONLY_CHANGES asks for the values that differ from the defaults and nothing else, without
	 comments or blank lines. DUMPALL asks for everything, so it wins: the tables the program builds
	 are never marked as changed, and with both on (WRITE_ONLY_CHANGES is on by default) the
	 detailed file used to come out with none of its tables, only the parameters of the short file.}
	function onlyChanges: boolean;
	begin
		result := g_GENPARAM.WRITE_ONLY_CHANGES.value and not gDumpingAll;
	end;

	procedure writeValue (outFile: TFileType; iv: initType; force: boolean = false);
	var
		i, iE: longint;
		tmp: longint;
	begin
		if onlyChanges and not iv.g.changed and not force then exit;

		if ( iv.vartype = varint64 ) then begin
			for iE := iv.max downto iv.min + 1 do begin
				if ( iv.l [iE] <> iv.l [iE-1] ) then begin
					break;
				end;
			end;
			for i := iv.min to iE do begin
				bWriteLn (outFile, [i, tab, iv.l[i]]);
			end;
			if iE < iv.max then begin
                tmp := iE+1;
				bWriteLn (outFile, [tmp, tab, -1]);
			end;
		end else if ( iv.vartype = vardouble ) then begin
			for iE := iv.max downto iv.min + 1 do begin
				if ( iv.d [iE] <> iv.d [iE-1] ) then begin
					break;
				end;
			end;
			for i := iv.min to iE do begin
				bWriteLn (outFile, [i, tab, doubleToMinString (iv.d [i])]);
			end;
			if iE < iv.max then begin
                tmp := iE+1;
				bWriteLn (outFile, [tmp, tab, -1]);
			end;
		end;
		
	end;
	
	procedure writeValue2D (outFile: TFileType; iv: initType2D ); {A TESTER}
	var
		i, j: longint;
		
	begin
		if onlyChanges and not iv.g.changed then exit;

		cWrite (outFile, 'Ind ');
		for i := iv.min1 to iv.max1 do bWrite (outFile, [i, tab]);
		cWriteln (outFile);
		if ( iv.vartype = varint64 ) then begin
			for i := iv.min2 to iv.max2 do begin
				bWrite (outFile, [i, tab]);
				for j := iv.min1 to iv.max1 do bWrite (outFile, [iv.l[j, i], tab]);
				cWriteln (outFile);
			end;
		end else if ( iv.vartype = vardouble ) then begin
			for i := iv.min2 to iv.max2 do begin
				bWrite (outFile, [i, tab]);
				for j := iv.min1 to iv.max1 do bWrite (outFile, [doubleToMinString (iv.d[j, i]), tab]);
				cWriteln (outFile);
			end;
		end;
		
	end;
	
	function valueName (inFile: TFileType; aLine: string ): boolean;
	var
		aValueName: string;
	begin
		valueName := FALSE;
		if (aLine [1] = '[') then begin
			aValueName := RightStr (aLine, length (aLine) - 1);
			aValueName := LeftStr (aValueName, length (aValueName) - 1);
		end else begin
			exit
		end;
		valueName := ReadValue ( inFile, aValueName );
	end;

	procedure writeBlankLine (outFile: TFileType);
	begin
		if onlyChanges then exit;
		cWriteln (outFile);
	end;
	
	procedure writeComment (outFile: TFileType; comment: string);
	begin
		if onlyChanges then exit;
		if comment = '' then exit;
		comment := substituteChar (LF, ' ', comment);
		comment := substituteChar (CR, ' ', comment);
		if commentLine (comment) then
			cWriteLn (outFile, comment)
		else
			bWriteLn (outFile, ['! ' + comment]);
	end;
	
	procedure writeON_OFF (outFile: TFileType; p: BooleanName; dumpFileName: string = '');
	begin
		writeComment (outFile, p.comment);
		if onlyChanges and not p.changed then exit;

		if (p.value) then begin
			if (dumpFileName = '') or (dumpFileName = defaultDumpFileName) then
				cWriteln (outFile, p.name + '=ON')
			else
				bWriteln (outFile, [p.name + '=', dumpFileName]);
		end else
			cWriteln (outFile, p.name + '=OFF');
	end;
	
	procedure writeBooleanValue (outFile: TFileType; val: BooleanName; GenComment: string = '');
	begin
		if onlyChanges and not val.changed then exit;
		writeComment (outFile, GenComment);
		writeComment (outFile, val.comment);
		bWriteln(outFile, [val.name, '=', val.value]);
	end;

	procedure writeDoubleValue (outFile: TFileType; val: DoubleName; GenComment: string = '');
	begin
		if onlyChanges and not val.changed then exit;
		writeComment (outFile, GenComment);
		writeComment (outFile, val.comment);
		bWriteln(outFile, [val.name, '=', doubleToMinString(val.value)]);
	end;

	procedure writeLongintValue (outFile: TFileType; val: LongintName; GenComment: string = '');
	begin
		if onlyChanges and not val.changed then exit;
		writeComment (outFile, GenComment);
		writeComment (outFile, val.comment);
		bWriteln(outFile, [val.name, '=', val.value]);
	end;

	procedure writeStringValue (outFile: TFileType; val: StringName; GenComment: string = '');
	begin
		if onlyChanges and not val.changed then exit;
		if (GenComment <> '') then writeComment (outFile, GenComment);
		writeComment (outFile, val.comment);
		bWriteln(outFile, [val.name, '=', val.value]);
	end;

	function readKinSet (s: string; var errCode: word): KinSetType;
	var
		A: TStringArray;
		ind: longint;
		kt: KinTypes;
	begin
		A := s.Split (',');
		errCode := 0;
		result := [];
		for ind := 0 to high(A) do begin
			stripBlankBeginEnd (A[ind]);	{'M, F' is the same list as 'M,F'}
			for kt := kFirstKinInEnum to kLastKinInEnum do begin
				if A[ind] = str_kinship[kt] then begin
					result := result + [kt];
					errCode := 0;
					break;
				end else begin
					errCode := 1;
				end;
			end;
			if errCode <> 0 then begin
				memoWriteLn([A[ind], '===> ERROR: not a known kin type']);
				exit;
			end;
	   end;
	end;

	procedure writeKinSet (outFile: TFileType; val: KinListName);
	begin
		if onlyChanges and not val.changed then exit;
		writeComment (outFile, val.comment);
		bWriteln(outFile, [val.name, '=', kinSetToString (val.value)]);
	end;
	
	function readFieldSet (s: string; var errCode: word): FieldSetType;
	var
		A: TStringArray;
		ind: longint;
		fn: FieldNamesTypes;
	begin
		A := s.Split (',');
		errCode := 0;
		result := [];
		for ind := 0 to high(A) do begin
			stripBlankBeginEnd (A[ind]);	{'M, F' is the same list as 'M,F'}
			for fn := low(FieldSetType) to high(FieldSetType) do begin
				if A[ind] = str_FieldNames[fn] then begin
					result := result + [fn];
					errCode := 0;
					break;
				end else begin
					errCode := 1;
				end;
			end;
			if errCode <> 0 then begin
				memoWriteLn([A[ind], '===> ERROR: not a known field type']);
				exit;
			end;
	   end;
	end;

	procedure writeFieldSet (outFile: TFileType; val: FieldListName);
	begin
		if onlyChanges and not val.changed then exit;
		writeComment (outFile, val.comment);
		bWriteln(outFile, [val.name, '=', fieldSetToString (val.value)]);
	end;
	
	procedure writeDoc (outFile: TFileType; s: string);
	var
		A: TStringArray;
		ind: longint;
	begin
		cWriteLn (outFile, 'DOCUMENTATION');
		A := s.Split(LineEnding);
		for ind := 0 to high(A) do begin
			bWriteLn (outFile, [A[ind]]);
		end;
		bWriteLn (outFile, [kEndDoc]);
	end;
	
	var
		{true while a fingerprint is being taken: the adjusted values are left out of the text}
		gWritingFingerprint: boolean = false;
		{where the cohort file was read, and the fingerprint of its values then; the fingerprint of
		 everything the start-up of the regimes depends on, taken at the end of the last start-up}
		gCohortSource: string = '';
		gCohortPrintRead: string = '';
		gCohortPrintBeforeStartUp: string = '';
		gStartUpPrint: string = '';
		{set by initAdjustedValues, which puts back the adjusted values read: the regimes must then be
		 started up again, whatever the fingerprints say}
		gAdjustedValuesPutBack: boolean = false;
	{outFile is out and not var: the routine opens the file itself and never reads the
	 handle it was given. The three callers each declare a local and pass it unset.}
	{the adjusted values a target search found are written whenever WRITE_ADJUSTED_VALUES is
	 on, whatever WRITE_ONLY_CHANGES says: in the settings file for a run without a cohort file, and
	 in the cohort file of the run (dumpConfigInfo) when the run has one. The values are set by the
	 search and never marked as changed, so the short settings file used to leave them out, and the
	 cohort file was written only with DUMPALLCOHORTS. A file read back with them reproduces the run:
	 the searches do not run again unless FORCE_PPR_TARGET or FORCE_SEP_ITER is on.}
	function writeAdjustedPPR (p: pStructDemographicRegimeSettings): boolean;
	begin
		result := g_GENPARAM.WRITE_ADJUSTED_VALUES.value and g_GENPARAM.PPR_TARGET.value and (p <> nil) and p^.adjustedValues
				and not gWritingFingerprint;
	end;

	function writeAdjustedSeparation (p: pStructDemographicRegimeSettings): boolean;
	begin
		result := g_GENPARAM.WRITE_ADJUSTED_VALUES.value and g_GENPARAM.SEP_TARGET.value and (p <> nil) and
				(p^.dp[freqSeparationFirstIteration].value > 0) and not gWritingFingerprint;
	end;

	procedure DumpCmdFile ( path, filename: string; out outFile: TFileType; closeFile: boolean = true );
	var
		pd: paramDemReg_double;
		pl: runtimeParam_longint;
		fp: fixedParameterKind;
		res: outputKind_boolean;
		i, resFile: integer;
		
		noCohortFile: boolean = true; // information for one cohort only or for various cohorts in an external file
		forceArray: boolean;
		currCohort: longint;
		cohorts: arrayOflongint;
		pDemReg: pStructDemographicRegimeSettings;
		
		label onExit;
		
	begin
        gWritingConfigFile := false;
		if checkDir (path) then begin
			outFile := TFileType.Create (path + filename, resFile, 'DUMPCMDFILE');
			if resFile <> 0 then
            	exit
		end else begin
			goto onExit;
		end;
		
		gWritingConfigFile := true; // this is a state variable: we are writing the config file...

		noCohortFile := g_FileName_DemographicRegime.value = '';
		currCohort := DemRegimeCollection_firstCohort;
		DemRegimeCollection_yearsReadInConfig (cohorts);
		pDemReg := getCohort_p (currCohort);
		
		if g_GENPARAM.DOCUMENTATION.Changed then begin
			writeDoc (outFile, g_GENPARAM.DOCUMENTATION.value);
		end else begin
			writeComment (outFile, '! KINFERT dump file');
			writeComment (outFile, dateAndTime());
			writeBlankLine (outFile);
			writeComment (outFile, '! You can use that file to check the value of all the input parameters as well as internal tables of the model');
			writeComment (outFile, '! Also you can use it as a basis for creating a command file');
			writeComment (outFile, '! (In that last case you only need to enter the values that DIFFER from the default ones)');
			writeComment (outFile, '* (Refer to the documentation for the choice of parameters for the command file)');
			writeComment (outFile, '# A comment line should have as first character either: !,*,/,#');
			writeComment (outFile, '/ Lines with no character or only space characters are ignored');

			writeBlankLine (outFile);
			writeComment (outFile, '! Logical values can be either ON / TRUE or OFF / FALSE');
			writeComment (outFile, '! Character case does not matter. Everything can be in Uppercase or Lowercase and mixing cases is allowed');
			writeBlankLine (outFile);
		end;
		
		writeComment (outFile, '! Main commands');
		writeBlankLine (outFile);
		
		writeON_OFF (outFile, g_GENPARAM.DUMPALL, dumpFileName);
		writeON_OFF (outFile, g_GENPARAM.SAVE_LOG);
		writeON_OFF (outFile, g_GENPARAM.TALKATIVE);
		writeON_OFF (outFile, g_GENPARAM.ZIP_INDIVIDUAL);
		writeON_OFF (outFile, g_GENPARAM.MULTITHREADING);
		writeON_OFF (outFile, g_GENPARAM.MULTITHREADING_INIT);
		writeON_OFF (outFile, g_GENPARAM.MULTITHREADING_INITMOTHERHOOD);
		writeON_OFF (outFile, g_GENPARAM.MULTITHREADING_SIMKIN);
		writeON_OFF (outFile, g_GENPARAM.FORCE_NUM_THREADS);
		writeON_OFF (outFile, g_GENPARAM.DUMPALLCOHORTS);
		writeON_OFF (outFile, g_GENPARAM.DETAILED_COHORT_DATA);
		writeON_OFF (outFile, g_GENPARAM.WRITE_ADJUSTED_VALUES);
		writeON_OFF (outFile, g_GENPARAM.WRITE_ONLY_CHANGES);
		writeON_OFF (outFile, g_GENPARAM.WRITE_FOLDER);

		writeComment(outFile, '! Algorithm for ascribing an educational level for KINSHIP');
		writeComment(outFile, g_GENPARAM.eduKind.comment);
		if not (onlyChanges and not g_GENPARAM.eduKind.changed) then
			bWriteLn(outFile, [g_GENPARAM.eduKind.name, '=', ord(g_GENPARAM.eduKind.value)]);
		
		writeON_OFF (outFile, g_GENPARAM.FERTILITY);
		if noCohortFile then writeLongintValue (outFile, pDemReg^.lp[nWomenPar]);
		writeON_OFF (outFile, g_GENPARAM.KINSHIP);
		if noCohortFile then writeLongintValue (outFile, pDemReg^.lp[nEgoPar]);
		//writeON_OFF (outFile, g_GENPARAM.STABLE_POPULATION);
		writeON_OFF (outFile, g_GENPARAM.FIXED_FERTILITY);
		writeLongintValue (outFile, g_GENPARAM.FIXED_FERTILITY_VALUE);
		writeON_OFF (outFile, g_GENPARAM.PPR_TARGET);
		writeON_OFF (outFile, g_GENPARAM.FORCE_PPR_TARGET);
		writeLongintValue (outFile, g_GENPARAM.PPR_ADJUST_METHOD);
		writeON_OFF (outFile, g_GENPARAM.SEP_TARGET);
		writeON_OFF (outFile, g_GENPARAM.FORCE_SEP_ITER);
		writeON_OFF (outFile, g_GENPARAM.INIT_RANDOM_NUMBERS);
		writeComment (outFile, g_GENPARAM.motherAlgorithm.comment);
		if not (onlyChanges and not g_GENPARAM.motherAlgorithm.changed) then
			bWriteLn (outFile, [g_GENPARAM.motherAlgorithm.name, '=',
					str_motherAlgorithm [g_GENPARAM.motherAlgorithm.value]]);
		writeON_OFF (outFile, g_GENPARAM.CAMSIM_1993_ANY_AGE_UNION);
		writeON_OFF (outFile, g_GENPARAM.DEBUG);
		writeON_OFF (outFile, g_GENPARAM.NEW_INIT_MOTHERHOOD);
		writeLongintValue (outFile, g_GENPARAM.MODEGO);
		writeLongintValue (outFile, g_GENPARAM.OPTIMAL_TREES);
		
		writeComment (outFile, g_FileName.comment);
		bWriteln (outFile, [g_FileName.name, '=', g_FileName.value]);
		writeStringValue (outFile, g_GENPARAM.OUTPUT_DIRECTORY);
		writeStringValue (outFile, g_FileName_DemographicRegime);
		writeStringValue (outFile, g_FileName_DemographicRegime_save);
		writeBlankLine (outFile);
		writeComment (outFile, '! Main parameters for the demographic regime');
		writeComment (outFile, '! (These values are taken into account if not read from cohorts file, i.e. if DEM_REG_FILENAME is left empty)');
		writeBlankLine (outFile);
		
		if noCohortFile then begin
			for pd := low(paramDemReg_double) to high(paramDemReg_double) do begin
				if (pd = freqSeparationFirstIteration) and writeAdjustedSeparation (pDemReg) and onlyChanges then
					bWriteln (outFile, [pDemReg^.dp[pd].name, '=', doubleToMinString (pDemReg^.dp[pd].value)])
				else
					writeDoubleValue (outFile, pDemReg^.dp[pd]);
			end;
		
			for i:=low(gInitValueMain) to high(gInitValueMain) do begin
				forceArray := (gInitValueMain [i].g.name = 'ADJUSTED_PPR') and writeAdjustedPPR (pDemReg);
				if onlyChanges and (not gInitValueMain [i].g.changed) and not forceArray then continue;
				writeComment (outFile, gInitValueMain [i].g.comment);
				bWriteLn (outFile, ['[', gInitValueMain [i].g.name, ']']);
				writeValue (outFile, gInitValueMain [i], forceArray);
			end;
		end;
		
		writeBlankLine (outFile);
		writeComment (outFile, '! ==================== Runtime options ===============');
		writeBlankLine (outFile);
		for pl := low(runtimeParam_longint) to high(runtimeParam_longint) do begin
			writeLongintValue (outFile, g_GENPARAM.RUNTIME[pl]);
		end;
		
		writeBlankLine (outFile);
		writeComment (outFile, '! ==================== Low level options for the fertility model ===============');
		writeBlankLine (outFile);
		for fp := low(fixedParameterKind) to high(fixedParameterKind) do begin
			if onlyChanges and not g_GENPARAM.fixedParameters[fp].state.changed then continue;

			writeComment (outFile, g_GENPARAM.fixedParameters[fp].state.comment);
			if ( g_GENPARAM.fixedParameters[fp].state.value ) then begin
				if ( g_GENPARAM.fixedParameters[fp].param.value <> kNotUsed ) then begin
					bWriteLn (outFile, [g_GENPARAM.fixedParameters[fp].state.name, '=', doubleToMinString (g_GENPARAM.fixedParameters[fp].param.value)]);
				end else begin
					bWriteLn (outFile, [g_GENPARAM.fixedParameters[fp].state.name, '=', 'TRUE']);
				end;
			end else begin
				bWriteLn (outFile, [g_GENPARAM.fixedParameters[fp].state.name, '=', 'FALSE']);
			end;
		end;

		writeBlankLine (outFile);
		writeComment (outFile, '! ==================== Output Tables ===================');
		writeBlankLine (outFile);
		writeON_OFF (outFile, g_GENPARAM.OUTPUT_AGGREGATE_KINSHIP);
		writeON_OFF (outFile, g_GENPARAM.OUTPUT_INDIVIDUAL_KINSHIP_INFO);
		writeON_OFF (outFile, g_GENPARAM.SURVIVALPARENTS);
		writeON_OFF (outFile, g_GENPARAM.OUTPUT_AGGREGATE_FERTILITY);
		writeON_OFF (outFile, g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO);
		writeON_OFF (outFile, g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED);
		writeON_OFF (outFile, g_GENPARAM.OUTPUT_INDIVIDUAL_AGE_FLOAT);
		writeComment(outFile, g_GENPARAM.kinIndFmt.comment);
		if not (onlyChanges and not g_GENPARAM.kinIndFmt.changed) then
			bWriteLn(outFile, [g_GENPARAM.kinIndFmt.name, '=', ord(g_GENPARAM.kinIndFmt.value)]);
		writeComment(outFile, g_GENPARAM.countryInheritance.comment);
		if not (onlyChanges and not g_GENPARAM.countryInheritance.changed) then
			bWriteLn(outFile, [g_GENPARAM.countryInheritance.name, '=', ord(g_GENPARAM.countryInheritance.value)]);
		writeKinSet (outFile, g_GENPARAM.OUTPUT_KINTYPES);
		writeFieldSet (outFile, g_GENPARAM.OUTPUT_FIELDS);
		writeON_OFF (outFile, g_GENPARAM.DEMOCARE_LARGE_FIELDS);
		writeON_OFF (outFile, g_GENPARAM.DEMOKIN_INPUT);
		writeON_OFF (outFile, g_GENPARAM.SOCSIM_INPUT);
		writeON_OFF (outFile, g_GENPARAM.NON_BIO_KIN);
		writeON_OFF (outFile, g_GENPARAM.INHERITANCE);
		writeON_OFF (outFile, g_GENPARAM.FIND_HEIRS);
		writeON_OFF (outFile, g_GENPARAM.FIND_DECEDENTS);
		{written with FIND_DECEDENTS only, and then always: read back without it, the option would
		 follow FIND_DECEDENTS and turn on (readCmdFile)}
		if g_GENPARAM.FIND_DECEDENTS.value then begin
			writeComment (outFile, g_GENPARAM.PARTNER_DECEDENT.comment);
			if g_GENPARAM.PARTNER_DECEDENT.value then
				cWriteln (outFile, g_GENPARAM.PARTNER_DECEDENT.name + '=ON')
			else
				cWriteln (outFile, g_GENPARAM.PARTNER_DECEDENT.name + '=OFF');
		end;
		writeON_OFF (outFile, g_GENPARAM.ALL_EGO_PARTNERS_GENEALOGY);
		
		writeON_OFF (outFile, g_GENPARAM.OUTPUT_EXCLUDE_ABORTION);
		writeON_OFF (outFile, g_GENPARAM.OUTPUT_FERT_SURVEY);
		writeON_OFF (outFile, g_GENPARAM.OUTPUT_SHORTFILENAME);

		writeBlankLine (outFile);
		writeComment (outFile, '! Other kind of results tables that can be written');
		writeBlankLine (outFile);
		
		for res := low (outputKind_boolean) to high(outputKind_boolean) do begin
			writeBooleanValue (outFile, g_GENPARAM.outputs_opt[res]);
		end;

		writeBlankLine (outFile);
		writeComment (outFile, '! Format of results');
		writeBlankLine (outFile);
		writeLongintValue (outFile, g_GENPARAM.outputs_fmt[res_numUnion]);
		writeLongintValue (outFile, g_GENPARAM.outputs_fmt[res_numBirths]);
		writeLongintValue (outFile, g_GENPARAM.outputs_fmt[res_floatingNumberDigits]);
		writeLongintValue (outFile, g_GENPARAM.outputs_fmt[res_floatingNumberPrecision]);
		writeLongintValue (outFile, g_GENPARAM.outputs_fmt[res_fertSurvey_ageMin]);
		writeLongintValue (outFile, g_GENPARAM.outputs_fmt[res_fertSurvey_ageMax]);
		writeLongintValue (outFile, g_GENPARAM.outputs_fmt[res_maxThreads]);
		
		if closeFile then
			outFile.Destroy;
		
	onExit:
		   gWritingConfigFile := false;
	end;

	{THE FINGERPRINTS. A fingerprint is a short text that represents all the values of a kind, taken
	 at one moment, so that two moments can be compared without keeping a copy of every value: if
	 one value differs, the fingerprints differ. The values are written with the routines that
	 write the settings file and the cohort file, to a temporary file read back at once, and the
	 fingerprint is a hash of that text without its comment lines. No field is added to the
	 parameters, and a parameter added later is covered as soon as the writers write it.

	 Two are kept:
	 - the cohort values, taken when the cohort file is read (cohortFileWasRead). A later one that
	   differs means that the values were changed in the window: only then is the question asked
	   whether to write the cohort file when the settings are saved, and the copy of the cohort file
	   in the results folder is written from memory instead of copied;
	 - the start-up of the regimes, taken at its end (regimeStartUpDone): the settings and the
	   cohort values. When the next run finds the same, the regimes are kept as the previous run
	   left them, adjusted values included, and their start-up is not repeated.
	 The start-up changes a few of the values itself (the number of women of each cohort is scaled
	 to NUMBER_WOMEN, for instance), always to the same result. So the cohort values count as
	 unchanged after a start-up when they were unchanged before it. The adjusted values the
	 searches find are left out of both fingerprints.}

	function fingerprintOfFile (const fileName: string): string;
	{FNV-1a, 64 bits, over the lines that are not comments, with the number of lines}
	var
		lines: TStringList;
		i: SizeInt;	{the type length gives: a longint here made the compiler warn of a size mismatch}
		nLines: longint;
		lineRead: string;
		h: qword;
		aLine: string;
	begin
		result := '';
		if not FileExists (fileName) then exit;
		lines := TStringList.Create;
		try
			lines.LoadFromFile (fileName);
			{$PUSH}{$Q-}{$R-}
			h := qword ($CBF29CE484222325);
			nLines := 0;
			for lineRead in lines do begin
				aLine := Trim (lineRead);
				if (aLine = '') or (aLine [1] in ['!', '*', '#', '/']) then continue;
				Inc (nLines);
				for i := 1 to length (aLine) do begin
					h := h xor ord (aLine [i]);
					h := h * qword ($100000001B3);
				end;
				h := h xor 10;
				h := h * qword ($100000001B3);
			end;
			{$POP}
			result := IntToHex (h, 16) + '/' + IntToStr (nLines);
		finally
			lines.Free;
		end;
	end;

	function fingerprintFileName (const kind: string): string;
	begin
		result := IncludeTrailingPathDelimiter (GetTempDir (false)) + 'kinfert_fingerprint_' + kind + '_' +
				IntToStr (GetProcessID) + '.txt';
	end;

	function cohortValuesPrint: string;
	var
		tmp: string;
		detailed: boolean;
	begin
		result := '';
		if (g_FileName_DemographicRegime.value = '') then exit;
		tmp := fingerprintFileName ('cohorts');
		detailed := g_GENPARAM.DETAILED_COHORT_DATA.value;
		g_GENPARAM.DETAILED_COHORT_DATA.value := false;	{no detailed files for a fingerprint}
		try
			{the cohorts of the file only, without the optional columns (the adjusted values)}
			DemRegimeCollection_writeData (true, tmp, true, true);
		finally
			g_GENPARAM.DETAILED_COHORT_DATA.value := detailed;
		end;
		result := fingerprintOfFile (tmp);
		DeleteFile (tmp);
	end;

	function settingsPrint: string;
	var
		tmp: string;
		f: TFileType;
	begin
		tmp := fingerprintFileName ('settings');
		gWritingFingerprint := true;
		try
			GenParamSetChangedValues;
			DumpCmdFile (ExtractFilePath (tmp), ExtractFileName (tmp), f);
		finally
			gWritingFingerprint := false;
		end;
		result := fingerprintOfFile (tmp);
		DeleteFile (tmp);
	end;

	procedure cohortFileWasRead (const fileNameWithPath: string);
	begin
		gCohortSource := fileNameWithPath;
		gCohortPrintRead := cohortValuesPrint;
		gStartUpPrint := '';
	end;

	function cohortValuesChanged: boolean;
	begin
		result := (g_FileName_DemographicRegime.value <> '') and
				((gCohortPrintRead = '') or (cohortValuesPrint <> gCohortPrintRead));
	end;

	function regimeStartUpCanBeSkipped (out why: string): boolean;
	begin
		result := false;
		why := '';
		if (gStartUpPrint = '') then exit;	{no start-up yet with these settings, or the settings were read again}
		if (settingsPrint + cohortValuesPrint <> gStartUpPrint) then begin
			why := 'Demographic regimes: the settings or the cohort values have changed since the previous run, ' +
					'so the regimes are started up again';
			exit;
		end;
		if g_GENPARAM.INIT_RANDOM_NUMBERS.value and not runDrawsFromSeveralThreads then begin
			why := 'Demographic regimes: the settings have not changed since the previous run, but the regimes are ' +
					'started up again: INIT_RANDOM_NUMBERS asks every run to draw the same random numbers, and the ' +
					'start-up draws some of them, so the run would otherwise differ from the same run made first';
			exit;
		end;
		if gAdjustedValuesPutBack then begin
			why := 'Demographic regimes: the adjusted values were put back to those read, so the regimes are ' +
					'started up again';
			exit;
		end;
		result := true;
	end;

	procedure regimeStartUpBegin;
	begin
		gCohortPrintBeforeStartUp := cohortValuesPrint;
	end;

	procedure regimeStartUpDone;
	var
		cohortPrint: string;
	begin
		cohortPrint := cohortValuesPrint;
		if (gCohortPrintRead <> '') and (gCohortPrintBeforeStartUp = gCohortPrintRead) then
			gCohortPrintRead := cohortPrint;
		gStartUpPrint := settingsPrint + cohortPrint;
		gAdjustedValuesPutBack := false;
	end;

	{THE COPIES OF THE COHORT FILE. A settings file names its cohort file without a folder, so the
	 cohort file must stand beside it, in the folder of the settings and in the results folder.}

	function copyOneFile (const fromName, toName: string): boolean;
	var
		src, dst: TFileStream;
	begin
		result := false;
		src := nil;
		dst := nil;
		try
			try
				src := TFileStream.Create (fromName, fmOpenRead or fmShareDenyWrite);
				dst := TFileStream.Create (toName, fmCreate);
				dst.CopyFrom (src, 0);
				result := true;
			except
				on E: Exception do
					memoWriteLn (['===> WARNING: ', fromName, ' could not be copied to ', toName, ': ', E.Message]);
			end;
		finally
			dst.Free;
			src.Free;
		end;
	end;

	function sameFile (const a, b: string): boolean;
	begin
		result := SameFileName (ExpandFileName (a), ExpandFileName (b));
	end;

	procedure keepBackup (const fileName: string);
	{an existing file about to be replaced is kept as <name>.bak, replacing an older .bak}
	begin
		if not FileExists (fileName) then exit;
		if FileExists (fileName + '.bak') then DeleteFile (fileName + '.bak');
		if not RenameFile (fileName, fileName + '.bak') then
			memoWriteLn (['===> WARNING: ', fileName, ' could not be kept as ', fileName, '.bak']);
	end;

	procedure writeCohortFile (const fileNameWithPath: string);
	begin
		DemRegimeCollection_writeData (true, fileNameWithPath, not g_GENPARAM.WRITE_ADJUSTED_VALUES.value, true);
	end;

	procedure saveCohortFileBesideSettings (const folder: string);
	{after the settings have been saved in folder: the cohort file they name must be there. With
	 the values as read, the file read is copied there, if it is not already the same file. With
	 values changed in the window, the window has asked first (cohortValuesChanged); this writes them.}
	var
		target: string;
	begin
		if (g_FileName_DemographicRegime.value = '') then exit;
		target := IncludeTrailingPathDelimiter (folder) + g_FileName_DemographicRegime.value;
		if cohortValuesChanged then begin
			keepBackup (target);
			writeCohortFile (target);
			memoWriteLn (['The cohort file ', target, ' was written with the values in memory']);
			cohortFileWasRead (target);
		end else if (gCohortSource <> '') and FileExists (gCohortSource) and not sameFile (gCohortSource, target) then begin
			keepBackup (target);
			if copyOneFile (gCohortSource, target) then begin
				memoWriteLn (['The cohort file ', gCohortSource, ' was copied to ', target]);
				gCohortSource := target;
			end;
		end;
	end;

	procedure copyCohortFileToResults;
	{at the end of a run: the cohort file beside the settings file of the run in the results folder,
	 so that the results folder has everything needed to make the run again. With values changed
	 in the window, the values used are written from memory. If the results folder is the folder of
	 the cohort file read, that file is not touched: the values changed are written under the name
	 of the run instead.}
	var
		target: string;
	begin
		if (g_FileName_DemographicRegime.value = '') then exit;
		target := gPathToResult + g_FileName_DemographicRegime.value;
		if cohortValuesChanged or (gCohortSource = '') or not FileExists (gCohortSource) then begin
			if (gCohortSource <> '') and sameFile (gCohortSource, target) then begin
				target := gPathToResult + g_FileName.value + '_' + g_FileName_DemographicRegime.value;
				memoWriteLn (['===> The cohort values of this run were changed in the window and are written to ', target,
						'; the settings file of the run names ', g_FileName_DemographicRegime.value, ', which still has the values read']);
			end;
			writeCohortFile (target);
		end else if not sameFile (gCohortSource, target) then
			copyOneFile (gCohortSource, target);
	end;
	
	{the tables the program builds that a settings file cannot give, written at the end of a
	 detailed file (DUMPALL) for information. Every line is a comment, so a file read back is not
	 changed by them. Each table is written by columns side by side; the rows after the last one at
	 which a value changes are not written, and a line says how far they go.}
	type
		TInfoColumns = array of array of double;

	procedure writeInfoTable (outFile: TFileType; const name, comment, rowLabel: string;
				const colLabels: array of string; firstRow: longint; const t: TInfoColumns);
	var
		nRows, last, r, c: longint;
		s: string;
		differs: boolean;
	begin
		nRows := 0;
		for c := 0 to high (t) do
			nRows := max (nRows, length (t [c]));
		if (nRows = 0) then exit;
		last := nRows - 1;
		while (last > 0) do begin
			differs := false;
			for c := 0 to high (t) do
				if (last < length (t [c])) and (t [c][last] <> t [c][last - 1]) then differs := true;
			if differs then break;
			Dec (last);
		end;
		cWriteLn (outFile);
		cWriteLn (outFile, '! ' + name + ': ' + comment + '. For information only (cannot be read by KINFERT)');
		s := '! ' + rowLabel;
		for c := 0 to high (colLabels) do
			s := s + tab + colLabels [c];
		cWriteLn (outFile, s);
		for r := 0 to last do begin
			s := '! ' + IntToStr (firstRow + r);
			for c := 0 to high (t) do
				if (r < length (t [c])) then
					s := s + tab + doubleToMinString (t [c][r])
				else
					s := s + tab;
			cWriteLn (outFile, s);
		end;
		if (last < nRows - 1) then
			cWriteLn (outFile, '! the rows from ' + IntToStr (firstRow + last + 1) + ' to ' + IntToStr (firstRow + nRows - 1) +
					' repeat row ' + IntToStr (firstRow + last));
	end;

	procedure writeInformationTables (outFile: TFileType; p: pStructDemographicRegimeSettings);
	var
		t: TInfoColumns;
		labels: array of string;
		i, j: longint;
		nb: nbChildrenEnum;
	begin
		if (p = nil) or (p^.pCurrUnionInfo = nil) then exit;
		cWriteLn (outFile);
		cWriteLn (outFile, '! Tables the program builds from the other settings, which a settings file cannot give');

		{the relative risk of separation by the living children of the woman}
		SetLength (t, 2);
		for nb := oneChild to twoChildrenMore do begin
			SetLength (t [ord (nb)], kMaxDurationUnionInMonths + 12);
			for i := -11 to kMaxDurationUnionInMonths do
				t [ord (nb)][i + 11] := p^.separationInfo.relRisk_separation_children_duration [nb, i];
		end;
		writeInfoTable (outFile, 'SEPARATION_REL_RISK_CHILDREN', 'Relative risk of separation by the age in lunar months ' +
				'of the youngest living child (negative during a pregnancy), for one living child and for two or more',
				'age', ['one child', 'two or more'], -11, t);

		{repartnering, by age at the end of the previous union and by duration since it}
		SetLength (t, 2);
		for i := 0 to 1 do
			t [i] := copy (p^.pCurrUnionInfo^.prop_repartnering [i], kMinAgeUnion, kMaxAgeSingle - kMinAgeUnion + 1);
		writeInfoTable (outFile, 'REPARTNERING_PROP', 'Proportion entering another union after a separation, by age ' +
				'at the end of the previous union', 'age', ['men', 'women'], kMinAgeUnion, t);
		for i := 0 to 1 do
			t [i] := copy (p^.pCurrUnionInfo^.prop_repartnering_widowhood [i], kMinAgeUnion, kMaxAgeSingle - kMinAgeUnion + 1);
		writeInfoTable (outFile, 'REPARTNERING_WIDOWHOOD_PROP', 'Proportion entering another union after widowhood, by ' +
				'age at the end of the previous union', 'age', ['men', 'women'], kMinAgeUnion, t);
		for i := 0 to 1 do
			t [i] := copy (p^.pCurrUnionInfo^.prop_repartnering_duration [i]);
		writeInfoTable (outFile, 'REPARTNERING_DURATION', 'Cumulative proportion entering another union after a ' +
				'separation, by lunar month since the separation', 'month', ['men', 'women'], 0, t);
		for i := 0 to 1 do
			t [i] := copy (p^.pCurrUnionInfo^.prop_repartnering_widowhood_duration [i]);
		writeInfoTable (outFile, 'REPARTNERING_WIDOWHOOD_DURATION', 'Cumulative proportion entering another union ' +
				'after widowhood, by lunar month since the death of the partner', 'month', ['men', 'women'], 0, t);

		{the ages of the two partners at union, built from the difference between the two mean ages}
		SetLength (t, kMaxAgeUnion_women - kMinAgeUnion_women + 1);
		SetLength (labels, length (t));
		for i := kMinAgeUnion_women to kMaxAgeUnion_women do begin
			labels [i - kMinAgeUnion_women] := 'woman ' + IntToStr (i);
			t [i - kMinAgeUnion_women] := copy (p^.pCurrUnionInfo^.union_women_men [i, normal],
					kMinAgeUnion_men, kMaxAgeUnion_men - kMinAgeUnion_men + 1);
		end;
		writeInfoTable (outFile, 'AGE_OF_MAN_AT_UNION', 'Distribution of the age of the man at union (rows) for each ' +
				'age of the woman at union (columns)', 'man', labels, kMinAgeUnion_men, t);
		SetLength (t, kMaxAgeUnion_men - kMinAgeUnion_men + 1);
		SetLength (labels, length (t));
		for i := kMinAgeUnion_men to kMaxAgeUnion_men do begin
			labels [i - kMinAgeUnion_men] := 'man ' + IntToStr (i);
			t [i - kMinAgeUnion_men] := copy (p^.pCurrUnionInfo^.union_men_women [i, normal],
					kMinAgeUnion_women, kMaxAgeUnion_women - kMinAgeUnion_women + 1);
		end;
		writeInfoTable (outFile, 'AGE_OF_WOMAN_AT_UNION', 'Distribution of the age of the woman at union (rows) for ' +
				'each age of the man at union (columns)', 'woman', labels, kMinAgeUnion_women, t);

		{the waiting times of spacing contraception, one column per birth interval}
		SetLength (t, kMaxIndBirthIntervals + 1);
		SetLength (labels, length (t));
		for j := 0 to kMaxIndBirthIntervals do begin
			labels [j] := 'interval ' + IntToStr (j);
			t [j] := copy (p^.AccDurationWaitingTime [j]);
		end;
		writeInfoTable (outFile, 'WAITING_TIME_SPACING_DISTRIB', 'Cumulative distribution of the waiting time of spacing ' +
				'contraception, by lunar month, for each birth interval (built from WAITING_TIME_SPACING and ' +
				'PROP_USING_SPACING)', 'month', labels, 0, t);
		SetLength (t, 0);
		SetLength (labels, 0);
	end;

	procedure DumpAllCmdFile ( path, filename: string );
	var
		outFile: TFileType;
		i, resFile: integer;
		label onExit;
	begin
		gDumpingAll := true;
		DumpCmdFile ( path, filename, outFile, false );
		
		gWritingConfigFile := true;
		if checkDir (path) then begin
{			IOResult;
			outFile := TFileType.Create (path + filename, resFile, 'DUMPALLCMDFILE', f_append);
			if resFile <> 0 then exit;
}		end else begin
			goto onExit;
		end;
				
		writeBlankLine (outFile);
		writeComment (outFile, '! KINFERT extended config file');
		writeBlankLine (outFile);
		for i := low(gInitValueExtended) to high(gInitValueExtended) do begin
			if onlyChanges and (not gInitValueExtended [i].g.changed) then continue;
			writeComment (outFile, gInitValueExtended [i].g.comment);
			bWriteLn (outFile, ['[', gInitValueExtended [i].g.name, ']']);
			writeValue (outFile, gInitValueExtended [i]);
		end;
		writeBlankLine (outFile);
		writeComment (outFile, '! KINFERT internals array config file');
		writeBlankLine (outFile);
		for i:=low(gInitValueInternals) to high(gInitValueInternals) do begin
			if onlyChanges and (not gInitValueInternals [i].g.changed) then continue;
			writeComment (outFile, gInitValueInternals [i].g.comment);
			bWriteLn (outFile, ['[', gInitValueInternals [i].g.name, ']']);
			writeValue (outFile, gInitValueInternals [i]);
		end;
		// HERE WE DON'T WRITE 2D STRUCTURES AS AT THE MOMENT THE ROUTINE THAT READ THEM IS NOT IMPLEMENTED
		{
		for i:=low(gInitValueExtended2D) to high(gInitValueExtended2D) do begin
			writeComment (outFile, gInitValueExtended2D [i].g.comment);
			bWriteLn (outFile, ['[', gInitValueExtended2D [i].g.name, ']']);
			writeValue2D (outFile, gInitValueExtended2D [i]);
		end;
		}

		{the other tables the program builds, as comments: REPARTNERING_PROP above is among them}
		writeInformationTables (outFile, gTablesRegime);

		outFile.Destroy;
		
	onExit:
		gWritingConfigFile := false;
		gDumpingAll := false;

	end;
	
	function ProcessCommand ( aCommand: string; aBooleanState: boolean; aState, aState_NotProcessed: string ): boolean;
	var
		code: word;
		pfd: paramDemReg_double;
		pfl: paramDemReg_longint;
		pl: runtimeParam_longint;
		fp: fixedParameterKind;
		res: outputKind_boolean;
		fmt: outputKind_longint;
		dValue: double;
		
		pFirstDemReg: pStructDemographicRegimeSettings;
		
	begin
		ProcessCommand := true;
		code := 1;
		pFirstDemReg := DemRegimeCollection_first ();
		
		for pfd := low(paramDemReg_double) to high(paramDemReg_double) do begin
			if ( aCommand = pFirstDemReg^.dp[pfd].name ) then begin
				code := pFirstDemReg^.dp[pfd].readValue (aState);
				ProcessCommand := checkCode (  aCommand, code );
				exit;
			end;
		end;
		
		for pfl := low(paramDemReg_longint) to high(paramDemReg_longint) do begin
			if ( aCommand = pFirstDemReg^.lp[pfl].name ) then begin
				code := pFirstDemReg^.lp[pfl].readValue (aState);
				ProcessCommand := checkCode (  aCommand, code );
				exit;
			end;
		end;
		
		for pl := low(runtimeParam_longint) to high(runtimeParam_longint) do begin
			if ( aCommand = g_GENPARAM.RUNTIME[pl].name ) then begin
				code := g_GENPARAM.RUNTIME[pl].readValue (aState);
				ProcessCommand := checkCode (  aCommand, code );
				exit;
			end;
		end;
		
		for fp := low(fixedParameterKind) to high(fixedParameterKind) do begin
			if ( aCommand = g_GENPARAM.fixedParameters[fp].name ) then begin
				code := g_GENPARAM.fixedParameters[fp].readValue (aState, aBooleanState);
				ProcessCommand := checkCode (  aCommand, code );
				exit;
			end;
		end;
		
		for res := low (outputKind_boolean) to high(outputKind_boolean) do begin
			if aCommand = g_GENPARAM.outputs_opt[res].name then begin
				{the same test as booleanState in command}
				if not ((aState = 'ON') or (aState = 'OFF') or (aState = 'TRUE') or (aState = 'FALSE')) then begin
					writeAndWaitConst (['===> ERROR: ', aCommand, ' = ', aState, ' is not ON, OFF, TRUE or FALSE']);
					ProcessCommand := FALSE;
					exit;
				end;
				code := g_GENPARAM.outputs_opt[res].readValue (aBooleanState);
				ProcessCommand := checkCode (  aCommand, code );
				exit;
			end;
		end;

		for fmt := low(outputKind_longint) to high(outputKind_longint) do begin
			if ( aCommand = g_GENPARAM.outputs_fmt[fmt].name ) then begin
				code := g_GENPARAM.outputs_fmt[fmt].readValue (aState);
				ProcessCommand := checkCode (  aCommand, code );
				exit;
			end;
		end;
		
		if ( aCommand = g_FileName.name ) then begin
			g_FileName.value := aState_NotProcessed;
			g_FileName.readInConfigFile := true;
			exit;
		end else if ( aCommand = g_FileName_DemographicRegime.name ) then begin
			g_FileName_DemographicRegime.value := aState_NotProcessed;
			g_FileName_DemographicRegime.readInConfigFile := true;
			exit;
		end else if ( aCommand = g_FileName_DemographicRegime_save.name ) then begin
			g_FileName_DemographicRegime_save.value := aState_NotProcessed;
			g_FileName_DemographicRegime_save.readInConfigFile := true;
			exit;
		end;
		
		if ( aCommand = 'EDUCATION' ) then begin
			code := g_GENPARAM.eduKind.readValue (aState);
			ProcessCommand := checkCode (  aCommand, code );
			exit;
		end else if ( aCommand = 'KINSHIP_INDIV_FORMAT') then begin
			code := g_GENPARAM.kinIndFmt.readValue (aState);
			ProcessCommand := checkCode ( aCommand, code );
			exit;
		end else if ( aCommand = 'COUNTRY_INHERITANCE_RULES') then begin
			code := g_GENPARAM.countryInheritance.readValue (aState);
			ProcessCommand := checkCode ( aCommand, code );
			exit;
		end else if ( aCommand = 'MOTHER_ALGORITHM') then begin
			code := g_GENPARAM.motherAlgorithm.readValue (aState);
			ProcessCommand := checkCode ( aCommand, code );
			exit;
		end else if ( aCommand = 'HEIRS_KINTYPES') or ( aCommand = 'DECEDENTS_KINTYPES') then begin
			{removed on 18 November 2026: read and ignored, so that older settings files still run}
			memoWriteLn (['===> NOTE: ', aCommand, ' is no longer used and is ignored: the kin needed by FIND_HEIRS ',
					'and FIND_DECEDENTS are checked at the start of the run']);
			ProcessCommand := true;
			exit;
		end else if ( aCommand = 'OUTPUT_KINTYPES') then begin
			g_GENPARAM.OUTPUT_KINTYPES.value := readKinSet ( aState_NotProcessed, code );
			ProcessCommand := checkCode ( aCommand, code );
			if ProcessCommand then
				g_GENPARAM.OUTPUT_KINTYPES.readInConfigFile := true;
			exit;
		end else if ( aCommand = 'OUTPUT_FIELDS') then begin
			g_GENPARAM.OUTPUT_FIELDS.value := readFieldSet ( aState_NotProcessed, code );
			ProcessCommand := checkCode ( aCommand, code );
			if ProcessCommand then
				g_GENPARAM.OUTPUT_FIELDS.readInConfigFile := true;
			exit;
		end;

		memoWriteLn(['UNKNOWN COMMAND: ', aCommand]);
		ProcessCommand := FALSE;
	end;
			
	function command ( aLine: string ): boolean;
	var
		aCommand: string;
		aCommand_raw: string;	{throwaway: see the second extractCommand call}
		aState, aState_NotProcessed: string;
		aBooleanState: boolean;
		badBooleanState: boolean = false;

		{The value of a command that takes a logical value must be ON, OFF, TRUE or FALSE.
		 Anything else used to read as OFF, so KINSHIP=TREU switched kinship off without a word;
		 now the command is refused, and with it the file. The commands that also accept a file
		 name, DUMP and the others read through dumpCommand, keep their grammar.}
		function booleanState (): boolean;
		begin
			if not ((aState = 'ON') or (aState = 'OFF') or (aState = 'TRUE') or (aState = 'FALSE')) then begin
				writeAndWaitConst (['===> ERROR: ', aCommand, ' = ', aState, ' is not ON, OFF, TRUE or FALSE']);
				badBooleanState := true;
			end;
			booleanState := aBooleanState;
		end;

		{BOOTSTRAP_NRUNS, from a configuration file written before November 2026}
		function ignoredBootstrapRuns (): boolean;
		var
			n: longint;
			code: word;
		begin
			val (aState, n, code);
			if (code <> 0) or (n < 1) then begin
				writeAndWaitConst (['===> ERROR: ', aCommand, ' = ', aState, ' is not a whole number of at least 1']);
				exit (false);
			end;
			if (n > 1) then
				memoWriteLn (['===> WARNING: BOOTSTRAP_NRUNS = ', n, ' is ignored: bootstrapping was removed,',
						' and the configuration is simulated once']);
			result := true;
		end;

		function dumpCommand (): boolean;
		begin
			if ( aBooleanState ) then begin
				dumpCommand := true;
				{dumpFileName := defaultDumpFileName;}
			end else begin
				aBooleanState := (aState = 'OFF') or (aState = 'FALSE');
				if ( aBooleanState ) then begin
					dumpCommand := FALSE;
				end else begin
					dumpCommand := true;
					dumpFileName := aState;
				end;
			end;
		end;
		
		function extractCommand (aLine: string; out c, s: string; var b: boolean; cleanLine: boolean = true): boolean;
		begin
			if (Pos ('=', aLine) > 0) then begin
				if cleanLine then StripBlank ( aLine );
				c := LeftStr ( aLine, Pos ('=', aLine) - 1);
				s := RightStr ( aLine, length (aLine) - Pos ('=', aLine));
//   Misspelled logical values are read as false
//   extractCommand sets b := (aState = 'ON') or (aState = 'TRUE'), so KINSHIP=TREU disables kinship
//   silently. On the file-name-capable commands the grammar is the other way round: DUMP=TREU turns
//   dumping on and writes to a file called TREU. Refuse anything that is not ON, OFF, TRUE or
//   FALSE.
				b := (aState = 'ON') or (aState = 'TRUE');
				extractCommand := true;
			end else begin
				extractCommand := FALSE;
			end;
		end;
		
	begin
		command := FALSE;
		if not extractCommand (aLine, aCommand, aState, aBooleanState) then exit;
		{a throwaway for the command name: this second call exists ONLY to recover the
		 VALUE in its original case. Passing aCommand here overwrote the clean upper-cased
		 name with the raw one, so a hand-written 'kinship=on' matched no branch.}
		extractCommand (gLineReadString_NotProcessed, aCommand_raw, aState_NotProcessed, aBooleanState, false);
		stripBlankBeginEnd (aState_NotProcessed);
		command := true;
		if ( aCommand = 'DUMPALL') then
			g_GENPARAM.DUMPALL.readValue (dumpCommand ())
		else if ( aCommand = 'DUMP') then
			memoWriteLn (['===> WARNING: DUMP is no longer an option and is ignored: the settings of a run ',
					'are always written in <FILENAME>_CONFIG.TXT'])
		else if ( aCommand = 'DUMPALLCOHORTS') then
			g_GENPARAM.DUMPALLCOHORTS.readValue (dumpCommand ())
		else if ( aCommand = 'CREATE_COHORT_FILE') then
			memoWriteLn (['===> WARNING: CREATE_COHORT_FILE is no longer an option and is ignored. To write ',
					'a cohort file, use the button Create cohort file of the configuration window'])
		else if ( aCommand = 'ZIP_INDIVIDUAL') then
			g_GENPARAM.ZIP_INDIVIDUAL.readValue (booleanState ())
		else if ( aCommand = 'SAVE_LOG') then
			g_GENPARAM.SAVE_LOG.readValue (dumpCommand ())
		else if ( aCommand = 'TALKATIVE') then
			g_GENPARAM.TALKATIVE.readValue (booleanState ())
		else if ( aCommand = 'MULTITHREADING') then
			g_GENPARAM.MULTITHREADING.readValue (booleanState ())
		else if ( aCommand = 'MULTITHREADING_INIT') then
			g_GENPARAM.MULTITHREADING_INIT.readValue (booleanState ())
		else if ( aCommand = 'MULTITHREADING_INITMOTHERHOOD') then
			g_GENPARAM.MULTITHREADING_INITMOTHERHOOD.readValue (booleanState ())
		else if ( aCommand = 'MULTITHREADING_SIMKIN') then
			g_GENPARAM.MULTITHREADING_SIMKIN.readValue (booleanState ())
		else if ( aCommand = 'FORCE_NUM_THREADS') then
			g_GENPARAM.FORCE_NUM_THREADS.readValue (booleanState ())
		else if ( aCommand = 'DETAILED_COHORT_DATA') then
			g_GENPARAM.DETAILED_COHORT_DATA.readValue (booleanState ())
		else if ( aCommand = 'WRITE_ADJUSTED_VALUES') then
			g_GENPARAM.WRITE_ADJUSTED_VALUES.readValue (booleanState ())
		else if ( aCommand = 'WRITE_ONLY_CHANGES') then
			g_GENPARAM.WRITE_ONLY_CHANGES.readValue (booleanState ())
		else if ( aCommand = 'WRITE_FOLDER') then
			g_GENPARAM.WRITE_FOLDER.readValue (booleanState ())
		else if ( aCommand = 'FERTILITY' ) then
			g_GENPARAM.FERTILITY.readValue (booleanState ())
		else if ( aCommand = 'KINSHIP' ) then
			g_GENPARAM.KINSHIP.readValue (booleanState ())
		else if ( aCommand = 'OUTPUT_AGGREGATE_KINSHIP' ) then 
			g_GENPARAM.OUTPUT_AGGREGATE_KINSHIP.readValue (booleanState ())
		else if ( aCommand = 'OUTPUT_AGGREGATE_FERTILITY' ) then 
			g_GENPARAM.OUTPUT_AGGREGATE_FERTILITY.readValue (booleanState ())
		else if ( aCommand = 'SURVIVALPARENTS' ) then
			g_GENPARAM.SURVIVALPARENTS.readValue (booleanState ())
		else if ( aCommand = 'FIXED_FERTILITY' ) then
			g_GENPARAM.FIXED_FERTILITY.readValue (booleanState ())
		else if ( aCommand = 'FIXED_FERTILITY_VALUE' ) then
			command := checkCode (aCommand, g_GENPARAM.FIXED_FERTILITY_VALUE.readValue (aState_NotProcessed))
		else if ( aCommand = 'STABLE_POPULATION' ) then
			g_GENPARAM.STABLE_POPULATION.readValue (booleanState ())
		else if ( aCommand = 'PPR_TARGET' ) then
			g_GENPARAM.PPR_TARGET.readValue (booleanState ())
		else if ( aCommand = 'FORCE_PPR_TARGET' ) then
			g_GENPARAM.FORCE_PPR_TARGET.readValue (booleanState ())
		else if ( aCommand = 'PPR_ADJUST_METHOD' ) then
			command := checkCode (aCommand, g_GENPARAM.PPR_ADJUST_METHOD.readValue (aState_NotProcessed))
		else if ( aCommand = 'SEP_TARGET' ) then
			g_GENPARAM.SEP_TARGET.readValue (booleanState ())
		else if ( aCommand = 'FORCE_SEP_ITER' ) then
			g_GENPARAM.FORCE_SEP_ITER.readValue (booleanState ())
		else if ( aCommand = 'MODEGO' ) then
			command := checkCode (aCommand, g_GENPARAM.MODEGO.readValue (aState_NotProcessed))
		else if ( aCommand = 'OPTIMAL_TREES' ) then
			command := checkCode (aCommand, g_GENPARAM.OPTIMAL_TREES.readValue (aState_NotProcessed))
		else if ( aCommand = 'INIT_RANDOM_NUMBERS' ) then
			g_GENPARAM.INIT_RANDOM_NUMBERS.readValue (booleanState ())
		else if ( aCommand = 'CAMSIM_1993_ANY_AGE_UNION' ) then
			g_GENPARAM.CAMSIM_1993_ANY_AGE_UNION.readValue (booleanState ())
		else if ( aCommand = 'OUTPUT_INDIVIDUAL_FERTILITY_INFO' ) then
			g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO.readValue (booleanState ())
		else if ( aCommand = 'OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED' ) then
			g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED.readValue (booleanState ())
		else if ( aCommand = 'OUTPUT_INDIVIDUAL_KINSHIP_INFO' ) then
			g_GENPARAM.OUTPUT_INDIVIDUAL_KINSHIP_INFO.readValue (booleanState ())
		else if ( aCommand = 'OUTPUT_INDIVIDUAL_AGE_FLOAT' ) then
			g_GENPARAM.OUTPUT_INDIVIDUAL_AGE_FLOAT.readValue (booleanState ())
		else if ( aCommand = 'DEMOCARE_LARGE_FIELDS' ) then
			g_GENPARAM.DEMOCARE_LARGE_FIELDS.readValue (booleanState ())
		else if ( aCommand = 'DEMOKIN_INPUT' ) then
			g_GENPARAM.DEMOKIN_INPUT.readValue (booleanState ())
		else if ( aCommand = 'SOCSIM_INPUT' ) then
			g_GENPARAM.SOCSIM_INPUT.readValue (booleanState ())
		else if ( aCommand = 'NON_BIO_KIN' ) then
			g_GENPARAM.NON_BIO_KIN.readValue (booleanState ())
		else if ( aCommand = 'INHERITANCE' ) then
			g_GENPARAM.INHERITANCE.readValue (booleanState ())
		else if ( aCommand = 'FIND_HEIRS' ) then
			g_GENPARAM.FIND_HEIRS.readValue (booleanState ())
		else if ( aCommand = 'FIND_DECEDENTS' ) then
			g_GENPARAM.FIND_DECEDENTS.readValue (booleanState ())
		else if ( aCommand = 'PARTNER_FIRST_HEIR' ) or ( aCommand = 'PARTNER_FULL_HEIR' ) then
			{removed on 18 November 2026: read and ignored, so that older settings files still run}
			memoWriteLn (['===> NOTE: ', aCommand, ' is no longer used and is ignored: the place of the partner ',
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
//					'among the heirs is set by COUNTRY_INHERITANCE_RULES (0 Spain, 1 Catalonia)'])
					'among the heirs is set by COUNTRY_INHERITANCE_RULES (0 Spain, 1 Catalonia, 2 Sweden, 3 Akan, ',
					'4 Akan shared)'])
// <<< Claude 2026-11-27 end
		else if ( aCommand = 'PARTNER_DECEDENT' ) then
		begin
			g_GENPARAM.PARTNER_DECEDENT.readValue (booleanState ());
			gPartnerDecedentInFile := true;
		end
		else if ( aCommand = 'ALL_EGO_PARTNERS_GENEALOGY' ) then
			g_GENPARAM.ALL_EGO_PARTNERS_GENEALOGY.readValue (booleanState ())
		{Bootstrapping was removed in November 2026, but configuration files written
		 before carry these two lines. They are still checked, then ignored; a number of runs
		 above 1 gets a warning, since the file asked for something the program no longer does.}
		else if ( aCommand = 'OUTPUT_BOOTSTRAP_MULTIPLE_INDIV_FILES' ) then
			booleanState ()
		else if ( aCommand = 'BOOTSTRAP_NRUNS' ) then
			command := ignoredBootstrapRuns ()
		else if ( aCommand = 'OUTPUT_EXCLUDE_ABORTION' ) then
			g_GENPARAM.OUTPUT_EXCLUDE_ABORTION.readValue (booleanState ())
		else if ( aCommand = 'OUTPUT_FERT_SURVEY' ) then
			g_GENPARAM.OUTPUT_FERT_SURVEY.readValue (booleanState ())
		else if ( aCommand = 'OUTPUT_SHORTFILENAME' ) then
			g_GENPARAM.OUTPUT_SHORTFILENAME.readValue (booleanState ())
		else if ( aCommand = 'OUTPUT_DIRECTORY' ) then begin
			g_GENPARAM.OUTPUT_DIRECTORY.readValue (aState_NotProcessed);
		end else if ( aCommand = 'DEBUG' ) then
			g_GENPARAM.DEBUG.readValue (booleanState ())
		else if ( aCommand = 'NEW_INIT_MOTHERHOOD' ) then
			g_GENPARAM.NEW_INIT_MOTHERHOOD.readValue (booleanState ())
		else
			command := processCommand ( aCommand, aBooleanState, aState, aState_NotProcessed );
		if badBooleanState then
			command := FALSE;
	end;
		
	function cmdFileName ( aLine: string ): boolean;
	var
		filename, commandName: string;
	begin
		cmdFileName := FALSE;
		if (Pos ('=', aLine) = 0) then exit;
		commandName := LeftStr (aLine, Pos ('=', aLine) - 1);
		stripBlank (commandName);
		if (commandName <> 'COMMANDFILE') then exit;
		if (Pos ('COMMANDFILE', aLine) > 0) and (Pos ('=', aLine) > 0) and (Pos ('=', aLine) > Pos ('COMMANDFILE', aLine)) then begin
			filename := RightStr (gLineReadString_NotProcessed, length (gLineReadString_NotProcessed) - Pos ('=', gLineReadString_NotProcessed));
			stripBlankBeginEnd (filename);
{the settings files a COMMANDFILE line names are collected, in both programs, and run one
			 after the other by the caller: the main thread of KinFert, the main loop of kinfertcli}
			setLength (gConfigFileCollection, length(gConfigFileCollection) + 1);
			gConfigFileCollection [length(gConfigFileCollection) - 1] := filename;
			memoWriteLn(['Command file: ', filename, ' added...']);
			cmdFileName := true;
		end;
	end;
	
	function processLine (inFile: TFileType; var aLineReadString: string): longint;		
	begin
		processLine := kNoCommand;
		gLineReadString_NotProcessed := aLineReadString;
		upCase (aLineReadString);
		tabToBlank (aLineReadString);
		commaToPeriod (aLineReadString);
		stripBlankBeginEnd (aLineReadString);
		if aLineReadString = 'DOCUMENTATION' then
			processLine := kDocumentation
		else if commentLine ( aLineReadString ) then
			processLine := kComment
		else if cmdFileName ( aLineReadString ) then
		begin
			{if we read an external command file, we will not execute any other commands beside running another command file}
			processLine := kExternalCommandFile
		end
		else if command ( aLineReadString ) then
			processLine := kCommand
		else if valueName ( inFile, aLineReadString ) then
			processLine := kArrayValue;
	end;
	
	{Once the whole settings file is read: the biological tables it gives are checked, then
	 compared with the tables the options of the same file build; those that differ are kept and
	 replace the built ones at every run. An unedited table (written by DUMPALL and read back) is
	 the same as the built one and is not kept, so a later change of an option still acts on it.}
	function resolveTablesRead: boolean;
	var
		i, ind: longint;
		why, used, ignoredRegime, info: string;
		p: pStructDemographicRegimeSettings;

		{An unedited SEPARATION_RISK is the risk of the end of the run that wrote the file, which the
		 search for the adjusted separation may have moved away from the one SEPARATION builds: it is
		 then the risk SEPARATION_ADJUSTED builds, when the file gives that value.}
		function sameAsAdjustedSeparation (i, ind: longint): boolean;
		begin
			result := false;
			if (p = nil) or (gTablesRead [i].name <> 'SEPARATION_RISK') or
					(p^.dp[freqSeparationFirstIteration].value <= 0) then exit;
			calcSeparation (p^.dp[freqSeparationFirstIteration].value, p^.separationInfo);
			result := not tableDiffersFromBuilt (ind, gTablesRead [i].firstIndex, gTablesRead [i].values, p);
			calcSeparation (p^.separationInfo.freqSeparation, p^.separationInfo);
		end;

	begin
		result := true;
		if (length (gTablesRead) = 0) then exit;
		for i := 0 to high (gTablesRead) do begin
			ind := overridableTableIndex (gTablesRead [i].name);
			if (ind >= 0) and not tableValuesValid (ind, gTablesRead [i].firstIndex, gTablesRead [i].values, why) then begin
				writeAndWaitConst (['===> ERROR: ', gTablesRead [i].name, ': ', why]);
				result := false;
			end;
		end;
		if not result then begin
			setLength (gTablesRead, 0);
			exit;
		end;
		{the tables the options of this file build}
		clearTableOverrides;
		initFixedParameters;
		p := gTablesRegime;
		if (p <> nil) then begin
			init_temporary_sterility (p, p^.dp[amenorrhea_alpha].value, p^.dp[amenorrhea_beta].value);
			init_waiting_time_distribution (kMaxDurationContraceptionUnionInMonths, p^.AccDurationContrAfterUnion,
					p^.dp[meanTimeContraceptionAfterUnionHigh].value, p^.dp[propContraceptionAfterUnion].value);
			{and the life tables, the schedules of first union and the separation risk, as
			 DemographicRegimeSettings_initMain builds them from the parameters of this file}
			mortality_level (p, p^.dp[e0_women].value, p^.dp[e0_men].value);
			initStandardNuptiality (p, p^.nuptialityInfo);
			initStandardSeparation (p);
			p^.separationInfo.freqSeparation := p^.dp[freqSeparation].value;
			calcSeparation (p^.separationInfo.freqSeparation, p^.separationInfo);
		end;
		used := ''; ignoredRegime := ''; info := '';
		for i := 0 to high (gTablesRead) do begin
			ind := overridableTableIndex (gTablesRead [i].name);
			if (ind < 0) then begin
				if (info <> '') then info := info + ', ';
				info := info + gTablesRead [i].name;
			end else if isRegimeTable (ind) and (g_FileName_DemographicRegime.value <> '') then begin
				if (ignoredRegime <> '') then ignoredRegime := ignoredRegime + ', ';
				ignoredRegime := ignoredRegime + gTablesRead [i].name;
			end else if tableDiffersFromBuilt (ind, gTablesRead [i].firstIndex, gTablesRead [i].values, p) and
					not sameAsAdjustedSeparation (i, ind) then begin
				addTableOverride (ind, gTablesRead [i].firstIndex, gTablesRead [i].values);
				if (used <> '') then used := used + ', ';
				used := used + gTablesRead [i].name;
			end;
		end;
		{the global tables again, now with those of the file, and the tables of the regime}
		initFixedParameters;
		applyRegimeTableOverrides (p);
		if (used <> '') then
			memoWriteLn (['The settings file gives its own table for ', used, '; it replaces the table the program ',
					'builds, in every run of this file']);
		if (ignoredRegime <> '') then
			memoWriteLn (['===> WARNING: ', ignoredRegime, ' in the settings file is not used: with a cohort file ',
					'(DEM_REG_FILENAME) this table is built for each cohort from its own values']);
		if (info <> '') then
			memoWriteLn (['The tables ', info, ' of the settings file are written for information only and are not used: ',
					'they are built from the life expectancies, the separation and the union parameters']);
		setLength (gTablesRead, 0);
	end;

function readCmdFile (	filename: string;
                        var numberOfSimulations: longint;
                        readFile: boolean): boolean;
	var
		inFile: TFileType;
		aLineReadString: string;
		process, resFile: longint;

		label onExit;

	begin
		readCmdFile := FALSE;
		if (not readFile) then begin
			readCmdFile := true;
			exit;
		end;
		{the tables of the file read before are forgotten}
		setLength (gTablesRead, 0);
		clearTableOverrides;
		gPartnerDecedentInFile := false;

		inFile := TFileType.Create (gPathToConfig + filename, resFile, 'READCMDFILE', f_reset);
		if (resFile <> 0) then begin
			gConfigFileInError := true;
			if not DirectoryExists(gPathToConfig) then begin
				writeAndWait('===> ERROR: directory not found: ' + gPathToConfig);
			end else begin
				writeAndWait('===> ERROR: ' + gPathToConfig + filename + ' does not exist or cannot be read');
			end;
			goto onExit;
		end;

		while not Eof (inFile.fileHandle) do begin
			readLn (inFile.fileHandle, aLineReadString);
			process := processLine(inFile, aLineReadString);
			if (process = kExternalCommandFile) and readFile then begin
				{if we read an external command file, we will not execute any other commands beside running another command file}
				Inc (numberOfSimulations);
				readCmdFile := FALSE;
			end else if process = kDocumentation then begin
				g_GENPARAM.DOCUMENTATION.changed := true;
				g_GENPARAM.DOCUMENTATION.value := '';
				readLn (inFile.fileHandle, aLineReadString);
				while not Eof (inFile.fileHandle) and (copy (aLineReadString, 1, length (kEndDocShort)) <> kEndDocShort) do begin
					g_GENPARAM.DOCUMENTATION.value := g_GENPARAM.DOCUMENTATION.value + aLineReadString + LineEnding;
					readLn (inFile.fileHandle, aLineReadString);
				end;
				if (copy (aLineReadString, 1, length (kEndDocShort)) <> kEndDocShort) then begin
					gConfigFileInError := true;
					writeAndWaitConst(['===> ERROR: the DOCUMENTATION block is not ended by a line starting with ', kEndDocShort]);
					goto onExit;
				end;
			end else if process = kNoCommand then begin
				gConfigFileInError := true;	{doIt refuses to run on it}
				writeAndWaitConst(['===> ERROR: Problem with line ', aLineReadString]);
				FlushIO;
				goto onExit;
			end;
		end;
		
		if not resolveTablesRead then begin
			gConfigFileInError := true;
			goto onExit;
		end;
		{the partner's ancestors are simulated whenever ego's decedents are looked for under the
		 Spanish or the Catalan rules, unless the file says otherwise (and a file that turns them off
		 there is refused by checkInheritanceStatus); without the decedents the option means nothing}
		if g_GENPARAM.FIND_DECEDENTS.value and not gPartnerDecedentInFile then
			g_GENPARAM.PARTNER_DECEDENT.value := partnerAncestorsNeeded (true);
		if not g_GENPARAM.FIND_DECEDENTS.value then
			g_GENPARAM.PARTNER_DECEDENT.value := false;

		if (g_FileName_DemographicRegime.value <> '') then begin
			if not DemRegimeCollection_readData (g_FileName_DemographicRegime.value) then
			begin
				gConfigFileInError := true;	{the cohort file named in it has an error}
				goto onExit;
			end;
		end;
		DemRegimeCollection_SetChangedDefaultValues;
		GenParamSetChangedValues ();
		DemRegimeCollection_adjustData ();
		DemRegimeCollection_saveAdjustedValues ();
		gStartUpPrint := '';
		if (g_FileName_DemographicRegime.value <> '') then
			cohortFileWasRead (gPathToConfig + g_FileName_DemographicRegime.value);

		gConfigFileInError := false;
		readCmdFile := true;

	onExit:
{$I-}
		inFile.Destroy;
{$I+}
	end;
	
	procedure storeFileName ( filename: string );
	var
		s: string;
	begin
		upCase (g_FileName.value);
		upCase (filename);
		s := g_FileName.value;
		s := copy ( filename, 1, Pos ('.', fileName) - 1 );
		if not (filename = 'CONFIG.TXT' ) then begin
			if g_FileName.value = '' then g_FileName.value := s;
			dumpFileName := 'DUMP_' + filename;
		end;
	end;
	
	procedure initConfigValues;
	begin
		initGeneralCmd;
		initFixedParameters();
	end;
	
	procedure defaultConfig ();
	begin
		DemRegimeCollection_destroy ();
		DemRegimeCollection_create ();
		clearTableOverrides;	{the tables of a settings file go with it}
		initConfigValues;
		gConfigFileInError := false;	{the defaults have no error}
		gCohortSource := '';
		gCohortPrintRead := '';
		gStartUpPrint := '';
	end;

    procedure initAdjustedValues;
    begin
		DemRegimeCollection_initAdjustedValues;
		{the adjusted values are gone: the next run must start the regimes up again}
		gAdjustedValuesPutBack := true;
	end;

    procedure saveAdjustedValues;
    begin
		DemRegimeCollection_saveAdjustedValues;
	end;
	
    function adjustedValuesSaved(): boolean;
    begin
		result := DemRegimeCollection_adjustedValuesSaved();
	end;

	{THE LOG OF A RUN AFTER ITS END. A run started with initAndReadFile, as every file of a
	 list is, ends with end_runs, whose closeAll releases every parameter object of
	 g_GENPARAM.listOfParams. The fields of g_GENPARAM still point to them. kinfertcli and the main
	 window read g_GENPARAM.SAVE_LOG.value after doIt to decide whether to save the log, that is
	 from a released object. The memory usually still held the old value, but when the heap had
	 given those pages back to the system the read stopped kinfertcli with an access violation,
	 after the run had finished and before its log was saved. The two values are now kept
	 before end_runs and read from here.}
	var
		gRunSaveLog: boolean = false;
		gRunLogFile: string = '';
		gParamsReleased: boolean = false;

	procedure rememberRunLog;
	begin
		if gParamsReleased then
			exit;
		gRunSaveLog := (g_GENPARAM.SAVE_LOG <> nil) and g_GENPARAM.SAVE_LOG.value;
		if (g_FileName <> nil) then
			gRunLogFile := gPathToResult + g_FileName.value + '_LOG.TXT'
		else
			gRunLogFile := gPathToResult + 'KINFERT_LOG.TXT';
	end;

	function runSaveLog: boolean;
	begin
		result := gRunSaveLog;
	end;

	function runLogFile: string;
	begin
		result := gRunLogFile;
	end;

	procedure init_runs;
	begin
		gParamsReleased := false;
		initGeneral;
		initConfigValues;
		DemRegimeCollection_create ();
		initCmd();
	end;
	
	procedure end_runs;
	begin
		forgetCmd ();
		DemRegimeCollection_destroy ();
		closeAll;
		gParamsReleased := true;
	end;
	
	procedure dumpConfigInfo (path, dumpFileName: string; forceSave: boolean = false; writeDemRegFile: boolean = false; writeDumpFile: boolean = true);
	var
		outFile: TFileType;
	begin
		if writeDumpFile then begin
			GenParamSetChangedValues;
			if ( g_GENPARAM.DUMPALL.value ) and (length (dumpFileName) > 0) then begin
				DumpAllCmdFile ( path, dumpFileName );
			end else if (length (dumpFileName) > 0) then begin	{always on (forceSave is no longer needed)}
				DumpCmdFile ( path, dumpFileName, outFile );
			end;
		end;
		if (writeDemRegFile) then begin
			{the complete cohort file with DUMPALLCOHORTS; otherwise, with a cohort file and a target, the
			 cohorts read, with their adjusted values}
			DemRegimeCollection_writeData (g_GENPARAM.DUMPALLCOHORTS.value or
						((g_FileName_DemographicRegime.value <> '') and g_GENPARAM.WRITE_ADJUSTED_VALUES.value and
						 (g_GENPARAM.PPR_TARGET.value or g_GENPARAM.SEP_TARGET.value)),
					path + dumpFileName, not g_GENPARAM.WRITE_ADJUSTED_VALUES.value, not g_GENPARAM.DUMPALLCOHORTS.value);
		end;

	end;
	
	{The tests that concern two parameters at once, or a value the dialog cannot refuse, made
	 once before a run whichever way the values arrived. Each one that fails writes its message in the log, and the run is refused.
	 The ranges of single values are applied earlier, by the reader and by the dialog.}
	function checkRunParameters: boolean;
	var
		step: runtimeParam_longint;
		sweptSteps: string;
	begin
		result := true;
		with g_GENPARAM do begin
			{Without a cohort file the population is stable and
			 every cohort has the same regime, so one cohort only is simulated: FIRST_COHORT. LAST_COHORT
			 and STEP_COHORT are ignored, with a warning at the start and at the end of the run. In the
			 dialog the two fields cannot be edited without a cohort file, so this is reached from a
			 settings file.}
			gIgnoredCohortsMessage := '';
			if StablePopulation and (RUNTIME[cmd_lastCohort].value <> RUNTIME[cmd_firstCohort].value) then begin
				gIgnoredCohortsMessage := 'WARNING: without a cohort file (DEM_REG_FILENAME) the population is stable ' +
					'and every cohort has the same regime, so only the cohort FIRST_COHORT = ' +
					IntToStr (RUNTIME[cmd_firstCohort].value) + ' is simulated; LAST_COHORT = ' +
					IntToStr (RUNTIME[cmd_lastCohort].value) + ' and STEP_COHORT = ' +
					IntToStr (RUNTIME[cmd_stepCohort].value) + ' are ignored';
				memoWriteLn (['===> ', gIgnoredCohortsMessage]);
				RUNTIME[cmd_lastCohort].value := RUNTIME[cmd_firstCohort].value;
			end;
			if (RUNTIME[cmd_stepCohort].value < kMinStepCohort) then begin
				memoWriteLn (['===> ERROR: STEP_COHORT = ', RUNTIME[cmd_stepCohort].value, ' must be at least ', kMinStepCohort]);
				result := false;
			end;
			if (RUNTIME[cmd_firstCohort].value > RUNTIME[cmd_lastCohort].value) then begin
				memoWriteLn (['===> ERROR: FIRST_COHORT = ', RUNTIME[cmd_firstCohort].value,
						' is after LAST_COHORT = ', RUNTIME[cmd_lastCohort].value]);
				result := false;
			end;
			if (PPR_ADJUST_METHOD.value < kPPRMethodByTotal) or (PPR_ADJUST_METHOD.value > kPPRMethodBoth) then begin
				memoWriteLn (['===> ERROR: PPR_ADJUST_METHOD = ', PPR_ADJUST_METHOD.value, ' must be 0 (by total fertility), ',
						'1 (by parity) or 2 (both, compared)']);
				result := false;
			end;
			if (MODEGO.value < kMinModEgo) then begin
				memoWriteLn (['===> ERROR: MODEGO = ', MODEGO.value, ' must be at least ', kMinModEgo]);
				result := false;
			end;
			if (RUNTIME[cmd_numberWomen].value < kMinPopulationSize) then begin
				memoWriteLn (['===> ERROR: NUMBER_WOMEN = ', RUNTIME[cmd_numberWomen].value, ' must be at least ', kMinPopulationSize]);
				result := false;
			end;
			if FIXED_FERTILITY.value and ((FIXED_FERTILITY_VALUE.value < kMinFixedFertilityValue) or
					(FIXED_FERTILITY_VALUE.value > kMaxFixedFertilityValue)) then begin
				memoWriteLn (['===> ERROR: FIXED_FERTILITY_VALUE = ', FIXED_FERTILITY_VALUE.value,
						' names no fixed fertility schedule; the schedules are ', kMinFixedFertilityValue, ' to ', kMaxFixedFertilityValue]);
				result := false;
			end;
			if OUTPUT_FERT_SURVEY.value and
					(outputs_fmt[res_fertSurvey_ageMin].value >= outputs_fmt[res_fertSurvey_ageMax].value) then begin
				memoWriteLn (['===> ERROR: FERT_SURVEY_MIN = ', outputs_fmt[res_fertSurvey_ageMin].value,
						' must be below FERT_SURVEY_MAX = ', outputs_fmt[res_fertSurvey_ageMax].value]);
				result := false;
			end;
			{a cohort of egos outside the cohort file is given the regime of the nearest cohort
			 the file has, which is allowed but deserves a line in the log}
			if KINSHIP.value and not StablePopulation and
					((RUNTIME[cmd_firstCohort].value < DemRegimeCollection_firstCohort) or
					 (RUNTIME[cmd_lastCohort].value > DemRegimeCollection_lastCohort)) then
				memoWriteLn (['===> WARNING: the cohorts of egos, ', RUNTIME[cmd_firstCohort].value, ' to ',
						RUNTIME[cmd_lastCohort].value, ', go beyond the cohorts of the cohort file, ',
						DemRegimeCollection_firstCohort, ' to ', DemRegimeCollection_lastCohort,
						'; a cohort outside them takes the regime of the nearest one']);
			{the steps (NSTEP_...) sweep the parameters of the fertility model. The kinship part runs
			 once, after the sweep, so its results and its key column would belong to no step: a run
			 with steps and kinship, or with steps and no fertility, is not run.}
			sweptSteps := '';
			for step := nStepsUnion_mean to nStepsContrUseAfterUnion do
				if (RUNTIME[step].value > 1) then
					sweptSteps := sweptSteps + ' ' + RUNTIME[step].name + ' = ' + IntToStr (RUNTIME[step].value);
			if (sweptSteps <> '') and (KINSHIP.value or not FERTILITY.value) then begin
				memoWriteLn (['===> ERROR: the steps are for the fertility model alone, and this run has',
						sweptSteps, '. Set every step to 1, or run the fertility model alone (FERTILITY=ON, KINSHIP=OFF)']);
				result := false;
			end;
		end;
	end;

	function doItBody ( filename: string; mode: DoItModes ): boolean;
	var
		numberOfSimulations:  longint;
		currCohort: longint;
		loopPhase: loopTypes;
		nLOOPS: longint = 0;
		doInit, readFile, mem_bool: boolean;
		pDemReg: pStructDemographicRegimeSettings;
		// Measure execution time
		tStart: TDateTime;  // Begin and end of measurement, and difference
		outFile: TFileType;

		label error;
	var
		readOK: boolean;	{the configuration was read without error; see below}

	begin
		result := false;
		
		tStart:= Now();  // Get date+time
		memoWriteLn(['*******************************************************']);
		memoWriteLn(['******************  S T A R T E D  ********************']);
		memoWriteLn(['*******************************************************']);
		memoWriteLn( ['Started: ', DateTimeToStr( tStart )] );
		
		case mode of
			initAndReadFile:
			begin
				doInit := true;
				readFile := true;
			end;
			initAndNoReadFile:
			begin
				doInit := true;
				readFile := false;
			end;
			noInitAndReadFile:
			begin
				doInit := false;
				readFile := true;
			end;
			noInitAndNoReadFile:
			begin
				doInit := false;
				readFile := false;
			end;
		end;
		
		initFiles;
		initResults (filename, g_nRuns);
		numberOfSimulations := 0;
		if doInit then begin
			init_runs;
		end;
		if readFile then
			storeFileName (filename);
		
		{A configuration read with an error is not run, whether the error is in the file read
		 now or in the file the dialog read before (readFile false). readCmdFile also answers
		 false, with no error, for a file that lists other files and for a file that does not
		 exist; both keep the behaviour they had.}
		gRunStopped := false;
		gIgnoredCohortsMessage := '';
		readOK := readCmdFile ( filename, numberOfSimulations, readFile );
		if gConfigFileInError then begin
			if readFile then
				memoWriteLn (['===> ERROR: ', filename, ' was not run, because of the errors above'])
			else
				memoWriteLn (['===> ERROR: the configuration file read last has errors (see the log',
						' when it was read). Correct it and read it again']);
			goto error;
		end;
		if readOK and not checkRunParameters then begin
			memoWriteLn (['===> ERROR: ', filename, ' was not run, because of the errors above']);
			goto error;
		end;
		if readOK then begin
			if (readFile) then begin
                gPathToResult := gMainPathToResult;
 				memoWriteLn(['=============================================================']);
	            if checkDirResult () then begin
					memoWriteLn(['Running: ', filename]);
                end else begin
                    memoWriteLn(['Problem with output directory for: ', filename]);
					goto error;
                end;
			end;

    		if g_GENPARAM.MULTITHREADING.value then begin
    			if (g_GENPARAM.FORCE_NUM_THREADS.value) then
    			begin
    				gMaxThreads := g_GENPARAM.outputs_fmt[res_maxThreads].value;
				{the recommended number is the number of physical cores, not of logical processors}
    				memoWriteLn(['Using: ', gMaxThreads, ' threads for multithreading, as MAX_THREADS asks (this computer has ',
							gNumCoresForMultiThreading, ' physical cores and ', gNumLogicalThreadsForMultiThreading,
							' logical processors; one thread per physical core is usually the fastest)']);
    			end else
    				memoWriteLn(['Using: ', gMaxThreads, ' threads for multithreading, one per physical core (',
							gNumLogicalThreadsForMultiThreading, ' logical processors)']);
   		end;

			if g_GENPARAM.INIT_RANDOM_NUMBERS.value and runDrawsFromSeveralThreads then begin
				memoWriteLn (['=====================================================================']);
// ==> Claude level 5  KF-100 CHECK-MEDIUM
//   KF-100: Multithreading: state the position and test it
//   A multithreaded run is not reproducible even with a fixed sequence; the program says so at the
//   start of such a run; the aggregate results agree with the single-threaded run within sampling
//   error. The ordering and lifetime items of level 4 stay listed as open.
// <== Claude end
				memoWriteLn (['WARNING: INIT_RANDOM_NUMBERS (same random sequence) is ON but IGNORED,']);
				memoWriteLn (['because MULTITHREADING is ON. The order in which the threads draw']);
				memoWriteLn (['random numbers is not determined, so this run is NOT reproducible.']);
				memoWriteLn (['Set MULTITHREADING=OFF if you need the same sequence in every run.']);
				memoWriteLn (['=====================================================================']);
			end;
            if g_GENPARAM.INIT_RANDOM_NUMBERS.value and not runDrawsFromSeveralThreads then begin
// ==> Claude level 5  KF-069 CHECK-MEDIUM
//   KF-069: Determinism and the seed
//   R1 twice with the same seed, single-threaded: files identical byte for byte. R1 with a different
//   seed: individual files differ, aggregate tables agree within sampling error.
// <== Claude end
				gRandomGenerator.init();
    			memoWriteLn (['First random number (fixed): ', floatToStr (gRandomGenerator.alea0)]);
			end
			else begin
				randomize;
				gRandomGenerator.initRandomized();
    			memoWriteLn (['First random number (variable): ', floatToStr (gRandomGenerator.alea0)]);
			end;
			FlushIO;

			if g_GENPARAM.KINSHIP.value then begin
				gCohortSet := [];
				currCohort := g_GENPARAM.RUNTIME[cmd_firstCohort].value;
// ==> Claude level 5  KF-083 CHECK-HIGH
//   KF-083: A multi-cohort run
//   Every cohort present, identifiers continuous, none repeated.
//   Passed on 19 November 2026 (R2-cohorts.txt, egos of 1968, 1978 and 1988, 3,000 each, the full kin
//   set, DEBUG): 9,000 egos, families 1 to 9,000 with no gap, 4,281,815 person identifiers, none
//   repeated with other data. The marker can go.
// <== Claude end
				while (currCohort <= g_GENPARAM.RUNTIME[cmd_lastCohort].value) do begin
					addToCohortSet (currCohort, gCohortSet);
					currCohort := currCohort + g_GENPARAM.RUNTIME[cmd_stepCohort].value;
				end;
				setInfoParents;
				initComputeStatesKinship (gCohortSet);
			end;

			{bootstrapping removed (8 November 2026). The cohorts are simulated once, in a
			 single pass, and the key file of a sweep is opened before the pass and closed after it.}
			openFileKeys;
			nLOOPS := 0;
			if (g_GENPARAM.RUNTIME[cmd_firstCohort].value = g_GENPARAM.RUNTIME[cmd_lastCohort].value) or
			   (g_GENPARAM.RUNTIME[cmd_firstCohort].value + g_GENPARAM.RUNTIME[cmd_stepCohort].value >
					g_GENPARAM.RUNTIME[cmd_lastCohort].value) then
				loopPhase := k_onlyOne
			else
				loopPhase := k_first;
			currCohort := g_GENPARAM.RUNTIME[cmd_firstCohort].value;
			while (currCohort <= g_GENPARAM.RUNTIME[cmd_lastCohort].value) do begin
				Inc (nLOOPS);
				if (nLOOPS > 1) then begin
					if (currCohort + g_GENPARAM.RUNTIME[cmd_stepCohort].value > g_GENPARAM.RUNTIME[cmd_lastCohort].value) then
						loopPhase := k_last
					else
						loopPhase := k_second;
				end;
				pDemReg := getCohort_p (currCohort);
				initCmd (pDemReg);
				memoWriteLn(['Cohort simulated: ', currCohort]);
// Calculating the actual time it took
// stopTime (tStart, '===== Init phase lasted: ');
				if
					not run_all (gRandomGenerator, currCohort, loopPhase)
				then begin
					closeFileKeys;
					goto error;
				end;
// Calculating the actual time it took
stopTime (tStart, '***=====*** Total main computation lasted: ');
				currCohort := currCohort + g_GENPARAM.RUNTIME[cmd_stepCohort].value;
			end;
			closeFileKeys;
			dumpConfigInfo (gPathToResult, g_FileName.value + '_CONFIG.TXT', false, false, true);
//			g_GENPARAM.WRITE_ONLY_CHANGES.value := mem_bool;
			dumpConfigInfo (gPathToResult, g_FileName.value + '_ALLCOHORTS.TXT', false, true, false);
			copyCohortFileToResults;

			if	(g_GENPARAM.WRITE_ADJUSTED_VALUES.value) and
				(g_GENPARAM.PPR_TARGET.value or g_GENPARAM.SEP_TARGET.value) then
				DemRegimeCollection_writeAdjustedValues;

 			if g_GENPARAM.KINSHIP.value then begin
				computeStatesKinship;
				computeMenWomen2WaysTable;
			end;

		end else begin
			if (numberOfSimulations = 0) then DumpCmdFile ( gPathToResult, dumpFileName, outFile );
		end;

		result := true;
		
	error:
		rememberRunLog;
		if doInit then
			end_runs;

		AsyncCloseFiles ();
		// Calculating the actual time it took
		stopTime (tStart, '===== Post computation and cleanup phase lasted: ');

		if gIgnoredCohortsMessage <> '' then
			memoWriteLn (['===> ', gIgnoredCohortsMessage]);
		{the banner says whether the run went to its end}
		if result then begin
			memoWriteLn(['Finished: ', DateTimeToStr( Now() )]);
			memoWriteLn(['*******************************************************']);
			memoWriteLn(['****************** F I N I S H E D ********************']);
			memoWriteLn(['*******************************************************']);
		end else begin
			gRunStopped := true;
			memoWriteLn(['Stopped: ', DateTimeToStr( Now() )]);
			memoWriteLn(['*******************************************************']);
			memoWriteLn(['****************** S T O P P E D **********************']);
			memoWriteLn(['*******************************************************']);
		end;
		
	end ; // doItBody

	function doIt ( filename: string; mode: DoItModes ): boolean;
	begin
		result := false;
		try
			result := doItBody (filename, mode);
		except
			on E: Exception do begin
				gRunStopped := true;
				{the parameters are still there unless the error came from end_runs itself}
				rememberRunLog;
				writeAndWaitConst (['===> ERROR: the run stopped on an error: ', E.Message]);
				closeAllFiles;
				memoWriteLn(['Stopped: ', DateTimeToStr( Now() )]);
				memoWriteLn(['*******************************************************']);
				memoWriteLn(['****************** S T O P P E D **********************']);
				memoWriteLn(['*******************************************************']);
				result := false;
			end;
		end;
	end;

end.
