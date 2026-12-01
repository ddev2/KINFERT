{$I Defines.pas}
unit Init;
interface

uses
	{$IFDEF UNIX}
	cthreads,
	{$ENDIF}
	SysUtils, Math, NumCPULib, Declarations, DemographicRegime, Fertility, RandomNumbers, {$IFDEF VerboseProfiler}Profiler,{$ENDIF} Utilities, Memory;

	procedure initGeneral;
	procedure clearResults ( var nSimul: longint );
	procedure initResults ( filename: string; nSimul: longint );
	function initParams(randomGenerator: TRandomNumberGenerator): boolean;
	procedure initGeneralCmd;
	procedure initResultats;
	procedure publishResult (res: outputKind_boolean; state: boolean; name: string = ''; comment: string = '');
	procedure closeAll;
	
	procedure zero_kinshipStruct (var tabKinship: KinshipStruct);
	procedure zero_KinByAgeEgoStruct (var tabKinship: KinByAgeEgoStruct);

	function init_kinshipStruct: pKinshipStruct;

	function initKinshipTree(var nbTotRelatives: longint): pRelativeType;

	function newRelative (	pLastRelative: pRelativeType;
							kinOf: pRelativeType;
							var nbTotRelatives: longint;
							typeOfKin: KinTypes = kt_none
							): pRelativeType;
	procedure initRelative (par: KinTypes; var pLastRelative: pRelativeType; parKinOf: pRelativeType;
							var  nbTotRelatives: longint);

	procedure disposeKinship (var pEgo: pRelativeType);

implementation
uses
	{EducationalLevel is here, in the implementation, not in the interface above: Init needs only
	 reportEduDataSource, at the end of initParams, and the interface of Init says nothing about
	 education.}
	FertilityRuntime, EducationalLevel, ReadCmdFileUnit;
var
	memoryAllocated: boolean = FALSE;
		
	procedure initEcran;

	begin
//		SetRect(r, 0, 40, 512, 342);
//		SetTextRect(r);
//		ShowText;
	end; {Ecran}

	procedure initMemory_fec;
	begin
		SetLength (gFecundability, kMaxAgeFert+1);
		SetLength (gDefinitive_sterility, kMaxAgeFert+1);
		SetLength (gDefinitive_sterility_PW, kMaxAgeFert+1);
		SetLength (gDefinitive_sterility_Leridon, kMaxAgeFert+1);
		SetLength (gDefinitive_sterility_Kinfert, kMaxAgeFert+1);
	end;

	procedure releaseMemory_fec;
	begin
		SetLength (gFecundability, 0);
		SetLength (gDefinitive_sterility, 0);
		SetLength (gDefinitive_sterility_PW, 0);
		SetLength (gDefinitive_sterility_Leridon, 0);
		SetLength (gDefinitive_sterility_Kinfert, 0);
	end;

	procedure initMemory;
	begin
		g_GENPARAM.memoryAllocatedPIN := 0;
		memoryAllocated := true;

		initMemory_fec;

		gIntrauterine_mortality_risk := SetLengthDoubleZero (kMaxAgeFert+1);
		gStillbirth_mortality_risk := SetLengthDoubleZero (kMaxAgeFert+1);
		gIntrauterine_mortality_risk_Leridon := SetLengthDoubleZero (kMaxAgeFert+1);
		gIntrauterine_mortality_risk_Magnus := SetLengthDoubleZero (kMaxAgeFert+1);
		gStillbirth_mortality_risk_Barrett := SetLengthDoubleZero (kMaxAgeFert+1);
		gStillbirth_mortality_risk_US2023 := SetLengthDoubleZero (kMaxAgeFert+1);
		gDistrib_intrauterine_mortality_risk := SetLengthDoubleZero (9);
		

		gDistrib_fecundability := SetLengthDoubleZero (kMaxDistribFecundability+1);
	
	end;

	procedure clearResults ( var nSimul: longint );
	{Called by the "Reset run count" button, and nowhere else. It forgets the results kept from
	 earlier runs: the output charts draw one curve per simulation made since the program started,
	 so without this they accumulate from run to run.}
	begin
		nSimul := 0;
		resetFertilityCounts;
		resetFecundabilityCheck;

		g_nRuns_aggrKinship := 0;
		
		SetLength(g_FileNames, 0);
		SetLength(g_FileNames, 1);
		SetLength(gOut_totKinship, 0);
		SetLength(gOut_totKinship, 1);
		SetLength(g_NumKinByAgeEgo, 0);
		SetLength(g_NumKinByAgeEgo, 1);

		SetLength(gOut_intervals_between_conceptions, 0);
		SetLength(gOut_intervals_between_conceptions, 1, kMaxNbChildrenCalc, kMaxDurationIntervalsInMonth+2);		
	end;

	procedure initResults ( filename: string; nSimul: longint );
	begin
		if (g_GENPARAM.KINSHIP.value) then begin
			Inc (g_nRuns_aggrKinship);
			SetLength(g_FileNames, g_nRuns_aggrKinship);
			g_FileNames [g_nRuns_aggrKinship-1] := filename;
			SetLength(gOut_totKinship, g_nRuns_aggrKinship);
			SetLength(g_NumKinByAgeEgo, g_nRuns_aggrKinship);
		end;

		SetLength (gOut_intervals_between_conceptions, nSimul, kMaxNbChildrenCalc, kMaxDurationIntervalsInMonth+2);		
	end;
	
	procedure disposeUnionList (var aUnion: pUnionInfoType);
	begin
		if aUnion = nil then exit;
		disposeUnionList (aUnion^.next);
		disposePtr(ptr(aUnion), 'pU');
		aUnion := nil;
	end;

	procedure disposeKinshipOld (var pEgo: pRelativeType);
	begin
		if pEgo = nil then exit;
		disposeKinship (pEgo^.nextRelative);
		disposeUnionList (pEgo^.UList);
		pEgo^.childrenList.Destroy;
		disposePtr(ptr(pEgo), 'pR');
		pEgo := nil;
	end;

	procedure disposeKinship (var pEgo: pRelativeType);
	var
		pRel: pRelativeType;
	begin
		while (pEgo <> nil) do begin
			disposeUnionList (pEgo^.UList);
			pEgo^.childrenList.Destroy;
			setLength(pEgo^.Heirs, 0);
			setLength(pEgo^.Inheritances, 0);
			setLength(pEgo^.Heirs_2, 0);
			setLength(pEgo^.Inheritances_2, 0);
			pRel := pEgo^.nextRelative;
			disposePtr(ptr(pEgo), 'pR');
			pEgo := pRel;
		end;
		pEgo := nil;
	end;

	procedure releaseMemory;
		procedure releaseNamedObjects (obj: GenericName);
		begin
			if obj = nil then exit;
			if obj.next <> nil then releaseNamedObjects (obj.next);
			obj.Destroy;
		end;
	begin
		memoryAllocated := FALSE;
		g_GENPARAM.memoryAllocatedPIN := 0;
		
		releaseNamedObjects (g_GENPARAM.listOfParams);
		g_GENPARAM.listOfParams := nil;
		
		releaseMemory_fec;

		{dispose(gIntrauterine_mortality_risk);
		dispose(gStillbirth_mortality_risk);}
		SetLength(gIntrauterine_mortality_risk, 0);
		SetLength(gStillbirth_mortality_risk, 0);
		SetLength (gDistrib_intrauterine_mortality_risk, 0);

		SetLength (gDistrib_fecundability, 0);

	end;

	procedure initRelative (par: KinTypes; var pLastRelative: pRelativeType; parKinOf: pRelativeType;
							var  nbTotRelatives: longint);
	begin
		{initialize just created kin by new}
		Inc (nbTotRelatives);
		with pLastRelative^ do begin
			typeOfKin := par;
			kinOf := parKinOf;
			birthOrder := kNotDefined;
			ageMotherAtChildbirth := kNotDefined;
			ageFatherAtChildbirth := kNotDefined;
			indNumber := nbTotRelatives;
			gender := man;
			status := '';
			scanned := FALSE;
			descendanceSimulated := FALSE;
			cohort := kNotDefined;
			cohortDemReg := kNotDefined;
			ageAtBirthOfEgo := kNotDefined;
			yearBirth := kNotDefined;
			ageDeath := kNotDefined;
			yearDeath := kNotDefined;
			nUnions := 0;
			partnershipStatusAt50 := any;
			typeHeir := th_doNotApply;
			partnerCanInherit := false;
			//egoAsHeir := eh_doNotApply;
			nHeirs := 0;
			setLength (heirs, 0);			
			nInheritances := 0;
			setLength (inheritances, 0);	
			fullTree := false;
			nHeirs_2 := 0;
			setLength (heirs_2, 0);			
			nInheritances_2 := 0;
			setLength (inheritances_2, 0);			
			inKinSet := false;
			UList := nil;
			childrenList := TChildList.Create();
			father := nil;
			mother := nil;
			motherUnionNumber := kNotDefined;
			fatherUnionNumber := kNotDefined;
			prevRelative := nil;
			nextRelative := nil;
		end;
	end;

	function initKinshipTree(var nbTotRelatives: longint): pRelativeType;
	var
		pEgo: pRelativeType = nil;
	begin
		new(pEgo);
		newPtr (ptr(pEgo), 'pEgo');
		initRelative(kt_ego, pEgo, pEgo, nbTotRelatives);
		result := pEgo;
	end;

	function newRelative (pLastRelative: pRelativeType; kinOf: pRelativeType;
		var nbTotRelatives: longint; typeOfKin: KinTypes = kt_none): pRelativeType;
	var
		pRelative: pRelativeType;
	begin

		new(pRelative);
		newPtr (ptr(pRelative), 'relative');
		if (pLastRelative <> nil) then begin
			pLastRelative^.nextRelative := pRelative;
		end;
		initRelative(typeOfKin, pRelative, kinOf, nbTotRelatives);
		pRelative^.prevRelative := pLastRelative;

		newRelative := pRelative;
	end;

	procedure zero_kinshipStruct (var tabKinship: KinshipStruct);
	var
		age: longint;
		par: KinTypes;
		state: KinStates;
		sexT: SexTotal;
	begin
		for sexT := men to all do
			for state := born to alive do
				for par := kFirstKinInEnum to kt_total do
					for age := kMinAgeLife to kMaxAgeLife + 1 do
						tabKinship[sexT, state, par, age] := 0;
	end;

	procedure zero_KinByAgeEgoStruct (var tabKinship: KinByAgeEgoStruct);
	// Probably not necessary, but we err on the side of caution...
	var
		age: agesLife;
		par: KinTypes;
		aSex: SexTotal;
	begin
		for age := low(agesLife) to high(agesLife) do
			for par := low(KinTypes) to high(KinTypes) do
				for aSex := low(SexTotal) to high(SexTotal) do
					tabKinship [aSex, age, par] := 0;
	end;

	function init_kinshipStruct: pKinshipStruct;
	var
		tabKinship: pKinshipStruct;
	begin
		tabKinship := nil;
		new(tabKinship);
		newPtr (ptr(tabKinship), 'tabKinship');
		zero_kinshipStruct(tabKinship^);
		init_kinshipStruct := tabKinship;
	end;

	procedure initRuntime ();
		procedure initRuntimeValues;
		begin
			g_GENPARAM.RUNTIME[nStepsUnion_mean].value := 1;
			g_GENPARAM.RUNTIME[nStepsUnion_prop].value := 1;
			g_GENPARAM.RUNTIME[nStepsUnion_Dev].value := 1;
			g_GENPARAM.RUNTIME[nStepsAmeno].value := 1;
			g_GENPARAM.RUNTIME[nStepsContrFert].value := 1;
			g_GENPARAM.RUNTIME[nStepsSeparation].value := 1;
			g_GENPARAM.RUNTIME[nStepsContrUseAfterUnion].value := 1;
			g_GENPARAM.RUNTIME[cmd_firstCohort].value := kInitCohort;
			g_GENPARAM.RUNTIME[cmd_lastCohort].value := kInitCohort;
			g_GENPARAM.RUNTIME[cmd_stepCohort].value := 1;
			g_GENPARAM.RUNTIME[cmd_numberWomen].value := 10000;
			g_GENPARAM.outputs_fmt[res_floatingNumberDigits].value := 3;
			g_GENPARAM.outputs_fmt[res_floatingNumberPrecision].value := 10;
			g_GENPARAM.outputs_fmt[res_fertSurvey_ageMin].value := 15;
			g_GENPARAM.outputs_fmt[res_fertSurvey_ageMax].value := 50;
			g_GENPARAM.outputs_fmt[res_numUnion].value := 5;
			g_GENPARAM.outputs_fmt[res_numBirths].value := 15;
			g_GENPARAM.outputs_fmt[res_maxThreads].value := gNumCoresForMultiThreading;
		
		end;
	begin
		if g_GENPARAM.memoryAllocatedPIN <> kMemoryAllocatedPIN then begin

			{============ NUMBER AND TYPES OF RUNS =============}
			g_GENPARAM.RUNTIME[nStepsUnion_mean] := LongintName.Create(1, 'NSTEP_UNION_MEAN',
				'Number of steps for mean age at union' + LineEnding +
				'(taking extreme values between MEAN_AGE_UNION and MEAN_AGE_UNION_HIGH)', g_GENPARAM.listOfParams); {Change age at union}
			g_GENPARAM.RUNTIME[nStepsUnion_prop] := LongintName.Create(1, 'NSTEP_UNION_PROP',
				'Number of steps for proportion ever in union at age 50' + LineEnding +
				'(taking extreme values between EVER_INUNION_PROP and EVER_INUNION_PROP_HIGH)', g_GENPARAM.listOfParams); {Change in the proportion ever in union}
			g_GENPARAM.RUNTIME[nStepsUnion_Dev] := LongintName.Create(1, 'NSTEP_UNION_STDDEV',
				'Number of steps for standard deviation of age at union' + LineEnding +
				'(taking values between 0.5 and 1.5 time STD_DEV_AGE_UNION)', g_GENPARAM.listOfParams); {For variable union standard deviation if > 1}
			g_GENPARAM.RUNTIME[nStepsAmeno] := LongintName.Create(1, 'NSTEP_AMENORRHEA',
				'Number of steps for amenorrhea, taking values of alpha from AMENO_ALPHA to AMENO_ALPHA_HIGH', g_GENPARAM.listOfParams);
			g_GENPARAM.RUNTIME[nStepsContrFert] := LongintName.Create(1, 'NSTEP_CONTRACEPTION',
				'Number of steps for contraception within union,' + LineEnding +
				'taking values from 0 to the value of (1-APRIORI_PPR) for each order', g_GENPARAM.listOfParams);
			g_GENPARAM.RUNTIME[nStepsSeparation] := LongintName.Create(1, 'NSTEP_SEPARATION',
				'Number of steps for separation, taking values from 0 to the value in SEPARATION', g_GENPARAM.listOfParams);
			g_GENPARAM.RUNTIME[nStepsContrUseAfterUnion] := LongintName.Create(1, 'NSTEP_CONTRACEP_BEFORE_FIRST_CHILD',
				'Number of steps for contraception use in first union before the first birth,' + LineEnding +
				'taking values from 0 to the value in CONTRACEP_TIME_AFTER_FIRST_UNION', g_GENPARAM.listOfParams);

			g_GENPARAM.RUNTIME[cmd_firstCohort] := LongintName.Create(kInitCohort, 'FIRST_COHORT',
				'First birth cohort for KINSHIP', g_GENPARAM.listOfParams);
			g_GENPARAM.RUNTIME[cmd_lastCohort] := LongintName.Create(kInitCohort, 'LAST_COHORT',
				'Last birth cohort for KINSHIP', g_GENPARAM.listOfParams);
			g_GENPARAM.RUNTIME[cmd_stepCohort] := LongintName.Create(1, 'STEP_COHORT',
				'Number of steps between first and last cohort for KINSHIP', g_GENPARAM.listOfParams);
			g_GENPARAM.RUNTIME[cmd_numberWomen] := LongintName.Create(10000, 'NUMBER_WOMEN',
				'Base number of women for the children and brides-grooms algorithm in the Kinship module', g_GENPARAM.listOfParams);
				
			{=========== Format for outputs_opt ==========}
			g_GENPARAM.outputs_fmt[res_numUnion] := LongintName.Create (5, 'OUTPUT_MAXNUMUNION',
				'Number of unions in individual output file (maximum value of ' + IntToStr (kMaxNbUnion) + ')', g_GENPARAM.listOfParams);
			g_GENPARAM.outputs_fmt[res_numBirths]:= LongintName.Create (15, 'OUTPUT_MAXNUMBIRTHS',
				'Number of births in individual output file (maximum value of ' + IntToStr (kMaxNbChildren) + ')', g_GENPARAM.listOfParams);

			g_GENPARAM.outputs_fmt[res_floatingNumberDigits] := LongintName.Create(3, 'FLOATING_POINT_DIGITS',
				'Number of digits for the fractional part', g_GENPARAM.listOfParams);
			g_GENPARAM.outputs_fmt[res_floatingNumberPrecision] := LongintName.Create(10, 'FLOATING_POINT_PRECISION',
				'Maximum number of digits for real numbers (scientific format used if low value)', g_GENPARAM.listOfParams);
			g_GENPARAM.outputs_fmt[res_fertSurvey_ageMin] := LongintName.Create(15, 'FERT_SURVEY_MIN',
				'Minimum age of women for the fertility survey file', g_GENPARAM.listOfParams);
			g_GENPARAM.outputs_fmt[res_fertSurvey_ageMax] := LongintName.Create(50, 'FERT_SURVEY_MAX',
				'Maximum age of women for the fertility survey file', g_GENPARAM.listOfParams);
			{the comment said logical threads, but the default has always been the physical cores}
			g_GENPARAM.outputs_fmt[res_maxThreads] := LongintName.Create(gNumCoresForMultiThreading, 'MAX_THREADS',
				'Maximum number of threads used by the application, with FORCE_NUM_THREADS' + LineEnding +
				'(the default value is the number of physical cores of this computer, not the number of' + LineEnding +
				'logical processors, which is twice as large with hyperthreading and slower for this program)', g_GENPARAM.listOfParams);

		end;
		initRuntimeValues;
	end;

	procedure Settings_in_out ();

	begin
		{============ OUTPUT OPTIONS =============}
		if g_GENPARAM.memoryAllocatedPIN <> kMemoryAllocatedPIN then begin
			//g_FileName should be persistent, so we do not include it in the linked list of parameters to be cleared at the end...
			g_FileName := StringName.Create ('KINFERT', 'FILENAME', 
				'File name root if different from the CONFIG file name (the output files name will start with that root)', nil);
		
			g_FileName_DemographicRegime := StringName.Create ('', 'DEM_REG_FILENAME', 
				'File with values changing for each cohort', g_GENPARAM.listOfParams);
		
			g_FileName_DemographicRegime_save := StringName.Create ('', 'DEM_REG_FILENAME_SAVE', 
				'Save the state of some variables to speed up computation', g_GENPARAM.listOfParams);
		end;

	end;

// ==> Claude level 5  KF-085 KF-086 KF-087 KF-088 KF-089 KF-090 KF-091 KF-092 CHECK-MEDIUM
//   KF-085: Options: what the program runs
//   KF-086: Options: the fertility model
//   KF-087: Options: unions
//   KF-088: Options: the seven steps
//   KF-089: Options: education, the five modes
//   KF-090: Options: kinship, inheritance, individual formats
//   KF-091: Options: output and files
//   KF-092: Options: threads, random numbers, debug
//   The tests of every option family, one family per item (what the program runs; the fertility
//   model; unions; the seven steps; education; kinship, inheritance and individual formats; output
//   and files; threads, random numbers and debug). Run each option on and off and compare with the
//   reference runs; the options are created in this routine.
// <== Claude end
	procedure initGeneralCmd;
	var
		stdFieldSet: FieldSetType;
		
		procedure initGeneralCmd_values;
		begin
			if g_FileName <> nil then begin
            	g_FileName.value := 'KINFERT';
                g_FileName_DemographicRegime.value := '';
                g_FileName_DemographicRegime_save.value := '';
            end;
			g_GENPARAM.eduKind.value := eduNone;
			g_GENPARAM.kinIndFmt.value := out_EgoGenealogy;
			g_GENPARAM.countryInheritance.value := inher_Spain;
			g_GENPARAM.motherAlgorithm.value := mother_KINFERT;
			g_GENPARAM.CAMSIM_1993_ANY_AGE_UNION.value := TRUE;

			g_GENPARAM.DUMPALL.value := FALSE;
			g_GENPARAM.ZIP_INDIVIDUAL.value := TRUE;
			g_GENPARAM.SAVE_LOG.value := TRUE;
			g_GENPARAM.TALKATIVE.value := FALSE;
			g_GENPARAM.MULTITHREADING.value := TRUE;
			g_GENPARAM.MULTITHREADING_INIT.value := TRUE;
			g_GENPARAM.MULTITHREADING_INITMOTHERHOOD.value := TRUE;
			g_GENPARAM.MULTITHREADING_SIMKIN.value := TRUE;
			g_GENPARAM.FORCE_NUM_THREADS.value := FALSE;
			g_GENPARAM.MODEGO.value := 200;
			g_GENPARAM.OPTIMAL_TREES.value := 200;
			g_GENPARAM.DUMPALLCOHORTS.value := FALSE;
			g_GENPARAM.DETAILED_COHORT_DATA.value := FALSE;
			g_GENPARAM.WRITE_ADJUSTED_VALUES.value := TRUE;
			g_GENPARAM.WRITE_FOLDER.value := TRUE;
			g_GENPARAM.WRITE_ONLY_CHANGES.value := TRUE;
			g_GENPARAM.FERTILITY.value := FALSE;
			g_GENPARAM.KINSHIP.value := TRUE;
			g_GENPARAM.SURVIVALPARENTS.value := FALSE;
			g_GENPARAM.FIXED_FERTILITY.value := FALSE;
			g_GENPARAM.FIXED_FERTILITY_VALUE.value := 3;
			g_GENPARAM.STABLE_POPULATION.value := FALSE;
			g_GENPARAM.PPR_TARGET.value := TRUE;
			g_GENPARAM.FORCE_PPR_TARGET.value := FALSE;
			g_GENPARAM.PPR_ADJUST_METHOD.value := kPPRMethodByParity;
			g_GENPARAM.SEP_TARGET.value := TRUE;
			g_GENPARAM.FORCE_SEP_ITER.value := FALSE;
			g_GENPARAM.INIT_RANDOM_NUMBERS.value := TRUE;
			g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO.value := FALSE;
			g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED.value := FALSE;
			g_GENPARAM.OUTPUT_INDIVIDUAL_KINSHIP_INFO.value := FALSE;
			g_GENPARAM.OUTPUT_INDIVIDUAL_AGE_FLOAT.value := TRUE;
			g_GENPARAM.NON_BIO_KIN.value := FALSE;
			g_GENPARAM.INHERITANCE.value := FALSE;
			g_GENPARAM.FIND_HEIRS.value := TRUE;
			g_GENPARAM.FIND_DECEDENTS.value := FALSE;
			g_GENPARAM.PARTNER_DECEDENT.value := FALSE;
			g_GENPARAM.ALL_EGO_PARTNERS_GENEALOGY.value := FALSE;
			g_GENPARAM.OUTPUT_AGGREGATE_FERTILITY.value := TRUE;
			g_GENPARAM.OUTPUT_AGGREGATE_KINSHIP.value := TRUE;
			g_GENPARAM.OUTPUT_EXCLUDE_ABORTION.value := TRUE;
			g_GENPARAM.OUTPUT_FERT_SURVEY.value := FALSE;
			g_GENPARAM.OUTPUT_SHORTFILENAME.value := TRUE;
			g_GENPARAM.DEMOCARE_LARGE_FIELDS.value := FALSE;
			g_GENPARAM.DEMOKIN_INPUT.value := FALSE;
			g_GENPARAM.SOCSIM_INPUT.value := FALSE;
			g_GENPARAM.DEBUG.value := gDebugSession;
			g_GENPARAM.NEW_INIT_MOTHERHOOD.value := TRUE;

			g_GENPARAM.DOCUMENTATION.value := '';
			
			g_GENPARAM.OUTPUT_KINTYPES.value := gStdKinSet;
			g_GENPARAM.OUTPUT_KINTYPES_STD.value := gStdKinSet;
			g_GENPARAM.OUTPUT_KINTYPES_DEMOCARE.value := gDemoCareKinSet;
			g_GENPARAM.OUTPUT_FIELDS.value := stdFieldSet;
			g_GENPARAM.OUTPUT_DIRECTORY.value := '';
		end;
	begin
		stdFieldSet := [fn_yBirth, fn_mBirth, fn_yBirthFloat, fn_yDeathFloat, fn_nChildren, fn_birthOrder, fn_ageRelEgo, fn_ageDeath, fn_ageUnion, fn_ageEndUnion, fn_causeEnd];
		
		//g_GENPARAM.listOfParams := nil;
		
		if g_GENPARAM.memoryAllocatedPIN <> kMemoryAllocatedPIN then begin
			g_GENPARAM.FERTILITY := BooleanName.Create(FALSE, 'FERTILITY', 'Run the fertility model');
			// The first element in the linked list will be whether to run the FERTILITY model
			g_GENPARAM.listOfParams := g_GENPARAM.FERTILITY;
			g_GENPARAM.KINSHIP := BooleanName.Create(TRUE, 'KINSHIP', 'Run the kinship model', g_GENPARAM.listOfParams);
			g_GENPARAM.eduKind := EduStatusName.Create(eduNone, 'EDUCATION',
					'Values can be 0 (none, not taken into account), 1 (the three levels with equal chances),' + LineEnding +
					'2 (drawn from the levels observed for the cohort and the sex, person by person),' + LineEnding +
					'3 (the same observed levels, with the family taken into account),' + LineEnding +
					'4 (the three levels with equal chances, with the family taken into account).' + LineEnding +
					'2 and 3 read the EDU_ and EDUPARTNER_ distributions from the cohort file; 1 and 4 need no input',
					g_GENPARAM.listOfParams);
			g_GENPARAM.kinIndFmt := KinFileFmtName.Create(out_EgoGenealogy, 'KINSHIP_INDIV_FORMAT',
					'Values can be 0 (Ego genealogy), 1 (DemoCare), 2 (GEDCOM)',
					g_GENPARAM.listOfParams);
			g_GENPARAM.countryInheritance := CountryInheritanceName.Create(inher_Spain, 'COUNTRY_INHERITANCE_RULES',
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
//					'Values can be 0 (Spain, the common civil code), 1 (Catalonia). They decide the order of the' + LineEnding +
//					'heirs and the place of the partner: after the ascendants in Spain, before them in Catalonia',
					'Values can be 0 (Spain, the common civil code), 1 (Catalonia), 2 (Sweden), 3 (Akan, one' + LineEnding +
					'successor in the mother''s line), 4 (Akan, the first category of the mother''s line shares' + LineEnding +
					'equally). They decide the order of the heirs and the place of the partner: after the' + LineEnding +
					'ascendants in Spain, before them in Catalonia, first in Sweden, never an heir among the Akan',
// <<< Claude 2026-11-27 end
					g_GENPARAM.listOfParams);
			g_GENPARAM.motherAlgorithm := MotherAlgorithmName.Create(mother_KINFERT, 'MOTHER_ALGORITHM',
					'Algorithm used to find the mother of a reference child, by name or by number:' + LineEnding +
					'KINFERT (0), the algorithm of the model, the one the published results rest on;' + LineEnding +
					'BACKFOR (1), Le Bras'' original algorithm;' + LineEnding +
					'BACKFOR_MIXED (2), the same with the mother taken from the set of mothers rather than simulated;' + LineEnding +
					'CAMSIM_1987 (3) and CAMSIM_1993 (4), the two published CAMSIM algorithms.' + LineEnding +
					'The four alternates exist so that the five can be run on one configuration and compared.',
					g_GENPARAM.listOfParams);
			g_GENPARAM.CAMSIM_1993_ANY_AGE_UNION := BooleanName.Create(TRUE, 'CAMSIM_1993_ANY_AGE_UNION',
					'With MOTHER_ALGORITHM=CAMSIM_1993, draw the age at union of the mother without an upper bound (ON) or bounded by the age at childbearing selected (OFF). Read only by that algorithm',
					g_GENPARAM.listOfParams);

			g_GENPARAM.DUMPALL := BooleanName.Create(FALSE, 'DUMPALL',
					'Write a detailed config file, which includes all tables for the fertility model generated by the main input commands',
					g_GENPARAM.listOfParams);
			g_GENPARAM.ZIP_INDIVIDUAL := BooleanName.Create(TRUE, 'ZIP_INDIVIDUAL',
					'Zip the files with individual information',
					g_GENPARAM.listOfParams);
			g_GENPARAM.SAVE_LOG := BooleanName.Create(TRUE, 'SAVE_LOG',
					'Automatically save the output log from the main window',
					g_GENPARAM.listOfParams);
			g_GENPARAM.TALKATIVE := BooleanName.Create(FALSE, 'TALKATIVE',
					'Give lots of feedback when running the Kinship simulation in multithreading (just to let you know that the programme is not dead ;-)',
					g_GENPARAM.listOfParams);
			g_GENPARAM.MULTITHREADING := BooleanName.Create(TRUE, 'MULTITHREADING',
					'Accelerate lengthly computations with parallelism',
					g_GENPARAM.listOfParams);
			g_GENPARAM.MULTITHREADING_INIT := BooleanName.Create(TRUE, 'MULTITHREADING_INIT',
					'Init Demographic Regime',
					g_GENPARAM.listOfParams);
			g_GENPARAM.MULTITHREADING_INITMOTHERHOOD := BooleanName.Create(TRUE, 'MULTITHREADING_INITMOTHERHOOD',
					'Simulate Kinship',
					g_GENPARAM.listOfParams);
			g_GENPARAM.MULTITHREADING_SIMKIN := BooleanName.Create(TRUE, 'MULTITHREADING_SIMKIN',
					'Accelerate lengthly computations with parallelism',
					g_GENPARAM.listOfParams);
			g_GENPARAM.FORCE_NUM_THREADS := BooleanName.Create(FALSE, 'FORCE_NUM_THREADS',
					'Forces the application to use the maximum number of threads specified',
					g_GENPARAM.listOfParams);
			g_GENPARAM.MODEGO := LongintName.Create(200, 'MODEGO',
					'Count step for visualizing ego simulation',
					g_GENPARAM.listOfParams);
			g_GENPARAM.OPTIMAL_TREES := LongintName.Create(200, 'OPTIMAL_TREES',
					'Number of trees for each thread, when doing multithreading',
					g_GENPARAM.listOfParams);
			g_GENPARAM.DUMPALLCOHORTS := BooleanName.Create(FALSE, 'DUMPALLCOHORTS',
				'Write a file with demographic regime data for all cohorts', g_GENPARAM.listOfParams);
			g_GENPARAM.DETAILED_COHORT_DATA := BooleanName.Create(FALSE, 'DETAILED_COHORT_DATA',
				'Write a detailed file for each cohort', g_GENPARAM.listOfParams);
			g_GENPARAM.WRITE_ADJUSTED_VALUES := BooleanName.Create(TRUE, 'WRITE_ADJUSTED_VALUES',
				'Write adjusted fertility and/or separation parameters when TARGET options are selected', g_GENPARAM.listOfParams);
			g_GENPARAM.WRITE_ONLY_CHANGES := BooleanName.Create(TRUE, 'WRITE_ONLY_CHANGES',
				'Write only in the configuration file the parameters which value has changed (is not the default one)', g_GENPARAM.listOfParams);
			g_GENPARAM.WRITE_FOLDER := BooleanName.Create(TRUE, 'WRITE_FOLDER',
				'Write the output files in a folder in the same directory than the CONFIG file', g_GENPARAM.listOfParams);
			g_GENPARAM.SURVIVALPARENTS := BooleanName.Create(FALSE, 'SURVIVALPARENTS',
				'Write tables giving results for the survival of parents at various age of ego', g_GENPARAM.listOfParams);
			g_GENPARAM.FIXED_FERTILITY := BooleanName.Create(FALSE, 'FIXED_FERTILITY',
				'All the women have the exact same fertility (no heterogeneity)', g_GENPARAM.listOfParams);
			g_GENPARAM.FIXED_FERTILITY_VALUE := LongintName.Create(3, 'FIXED_FERTILITY_VALUE',
				'Number of children with fixed fertility', g_GENPARAM.listOfParams);
			g_GENPARAM.STABLE_POPULATION := BooleanName.Create(FALSE, 'STABLE_POPULATION',
				'Inactive, kept for a later use: a run without a cohort file is a stable population', g_GENPARAM.listOfParams);
			g_GENPARAM.PPR_TARGET := BooleanName.Create(TRUE, 'PPR_TARGET',
				'PPR values are treated as targets (ON) or *a priori* one (OFF) for all cohorts', g_GENPARAM.listOfParams);
			g_GENPARAM.FORCE_PPR_TARGET := BooleanName.Create(FALSE, 'FORCE_PPR_TARGET',
				'Force PPT TARGET computation, even if we have adjusted values in the configuration file', g_GENPARAM.listOfParams);
			g_GENPARAM.PPR_ADJUST_METHOD := LongintName.Create(kPPRMethodByParity, 'PPR_ADJUST_METHOD',
				'Search for the adjusted PPRs when PPR_TARGET is on: 0 by total fertility (the search used until' + LineEnding +
				'November 2026), 1 parity by parity, with the higher parities pooled (default), 2 both, compared on' + LineEnding +
				'the same random numbers, the better one kept', g_GENPARAM.listOfParams);
			g_GENPARAM.SEP_TARGET := BooleanName.Create(TRUE, 'SEP_TARGET',
				'Separation and second union values are treated as targets (ON) or *a priori* one (OFF) for all cohorts', g_GENPARAM.listOfParams);
			g_GENPARAM.FORCE_SEP_ITER := BooleanName.Create(FALSE, 'FORCE_SEP_ITER',
				'Force separation TARGET computation, even if we have an adjusted value in the configuration file', g_GENPARAM.listOfParams);
			g_GENPARAM.INIT_RANDOM_NUMBERS := BooleanName.Create(TRUE, 'INIT_RANDOM_NUMBERS',
				'If the simulation is NOT multithreaded, whether the sequence of random numbers and the results will be the same for all the runs of this file (TRUE) or different for each run (FALSE)',
				g_GENPARAM.listOfParams);
			g_GENPARAM.DOCUMENTATION := StringName.Create('', 'DOCUMENTATION',
				'A text that document the simulation' + LineEnding +
				'Enter as many lines as you need, separated with RETURNS' + LineEnding +
				'If you write it directly in the config file, the text should end with a line of at least three dash (---)', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO := BooleanName.Create(FALSE, 'OUTPUT_INDIVIDUAL_FERTILITY_INFO', 'Write all the individual information for FERTILITY', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED := BooleanName.Create(FALSE, 'OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED', 'Simple (OFF) or extended (ON) individual FERTILITY file', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_INDIVIDUAL_KINSHIP_INFO := BooleanName.Create(FALSE, 'OUTPUT_INDIVIDUAL_KINSHIP_INFO', 'Write all the individual information for KINSHIP', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_INDIVIDUAL_AGE_FLOAT := BooleanName.Create(TRUE, 'OUTPUT_INDIVIDUAL_AGE_FLOAT', 'Write all ages in individual files as Float (TRUE) or Integer (FALSE)', g_GENPARAM.listOfParams);
			g_GENPARAM.NON_BIO_KIN := BooleanName.Create(FALSE, 'NON_BIO_KIN',
				'Write individual information for all kin' + LineEnding +
				'including non ego''s blood kin', g_GENPARAM.listOfParams);
			g_GENPARAM.INHERITANCE := BooleanName.Create(FALSE, 'INHERITANCE',
				'Inheritance: the heirs of ego (FIND_HEIRS) and the relatives ego inherits from' + LineEnding +
				'(FIND_DECEDENTS), under the rules of COUNTRY_INHERITANCE_RULES', g_GENPARAM.listOfParams);
			g_GENPARAM.FIND_HEIRS := BooleanName.Create(TRUE, 'FIND_HEIRS',
				'With INHERITANCE: find the heirs of ego and their shares. The kin set must include every' + LineEnding +
				'possible heir of ego, and the fields heirs, share heirs and kintype heirs must be selected', g_GENPARAM.listOfParams);
			g_GENPARAM.FIND_DECEDENTS := BooleanName.Create(FALSE, 'FIND_DECEDENTS',
				'With INHERITANCE: find the relatives ego inherits from and ego''s shares. The kin set must include' + LineEnding +
				'them and their own heirs, and the fields decedents, share inheritance and kintype decedents' + LineEnding +
				'must be selected. Off by default: it needs every biological kin type', g_GENPARAM.listOfParams);
			g_GENPARAM.PARTNER_DECEDENT := BooleanName.Create(FALSE, 'PARTNER_DECEDENT',
				'With FIND_DECEDENTS: ego can inherit from her or his partner, so the partner''s ancestors' + LineEnding +
				'are simulated. On when FIND_DECEDENTS is on and the settings file does not say otherwise;' + LineEnding +
				'ignored when FIND_DECEDENTS is off', g_GENPARAM.listOfParams);
			g_GENPARAM.ALL_EGO_PARTNERS_GENEALOGY := BooleanName.Create(FALSE, 'ALL_EGO_PARTNERS_GENEALOGY',
				'Simulate genealogy for all ego''s partners' + LineEnding +
				'with the same kin set', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_AGGREGATE_FERTILITY := BooleanName.Create(TRUE, 'OUTPUT_AGGREGATE_FERTILITY', 'Write tables giving results for the fertility model', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_AGGREGATE_KINSHIP := BooleanName.Create(TRUE, 'OUTPUT_AGGREGATE_KINSHIP', 'Write tables giving results for the kinship at various age of ego', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_EXCLUDE_ABORTION := BooleanName.Create(TRUE, 'OUTPUT_EXCLUDE_ABORTION',
			'Do not write individual information for dead born children or natural abortion (default is ON)', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_FERT_SURVEY := BooleanName.Create(FALSE, 'OUTPUT_FERT_SURVEY',
			'Write as a fertility survey, truncating the information for each woman at a random age: the age range can be adjusted below (default is OFF)', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_SHORTFILENAME := BooleanName.Create(TRUE, 'OUTPUT_SHORTFILENAME', 'The name of output file is short and does not contain information on the steps (default is ON)', g_GENPARAM.listOfParams);
			g_GENPARAM.DEMOCARE_LARGE_FIELDS := BooleanName.Create(FALSE, 'DEMOCARE_LARGE_FIELDS',
			'DemoCare individual file: write the extended set of columns instead of the short one (default is OFF)',
			g_GENPARAM.listOfParams);
			g_GENPARAM.DEMOKIN_INPUT := BooleanName.Create(FALSE, 'DEMOKIN_INPUT',
			'Kinship, stable population: write a zip file with the rates of the run (fertility of the female egos, ' +  LineEnding
			+ 'by age and by age and parity, and the KinFert life tables) and an R script that runs DemoKin on them ' +  LineEnding
			+ '(default is OFF)', g_GENPARAM.listOfParams);
			g_GENPARAM.SOCSIM_INPUT := BooleanName.Create(FALSE, 'SOCSIM_INPUT',
			'Kinship, stable population: write a zip file with the supervisory file and the rate files of Socsim ' +  LineEnding
			+ 'built from the rates of the run, and an R script that runs it with rsocsim (default is OFF)',
			g_GENPARAM.listOfParams);
			g_GENPARAM.DEBUG := BooleanName.Create(FALSE, 'DEBUG', 'Debug mode', g_GENPARAM.listOfParams);
			g_GENPARAM.NEW_INIT_MOTHERHOOD := BooleanName.Create(TRUE, 'NEW_INIT_MOTHERHOOD',
			'New algo for mothers and brides mode: for stable populations, we separate the generation of mothers and brides', g_GENPARAM.listOfParams);

			g_GENPARAM.OUTPUT_KINTYPES := KinListName.Create(gStdKinSet, 'OUTPUT_KINTYPES', 'Kin types written in individual file (apply only to Genealogy files)', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_KINTYPES_STD := KinListName.Create(gStdKinSet, 'OUTPUT_KINTYPES_STD', 'Kin types written in individual file, ego genealogy format', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_KINTYPES_DEMOCARE := KinListName.Create(gDemoCareKinSet, 'OUTPUT_KINTYPES_DEMOCARE', 'Kin types written in individual file, DemoCare format', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_FIELDS := FieldListName.Create(stdFieldSet, 'OUTPUT_FIELDS', 'Optional fields in individual file (apply only to Genealogy files)', g_GENPARAM.listOfParams);
			g_GENPARAM.OUTPUT_DIRECTORY := StringName.Create('', 'OUTPUT_DIRECTORY', 'The complete path for output files', g_GENPARAM.listOfParams);
		end;
		Settings_in_out ();

		initGeneralCmd_values;
		
		initRuntime();
		
		initialSetFixedParameters;
		initResultats;
		
		g_GENPARAM.memoryAllocatedPIN := kMemoryAllocatedPIN;
				
	end;

	procedure publishResult (res: outputKind_boolean; state: boolean; name: string = ''; comment: string = '');
	begin
		// We check we are not doing this two times with kMemoryAllocatedPIN
		if g_GENPARAM.memoryAllocatedPIN <> kMemoryAllocatedPIN then
			g_GENPARAM.outputs_opt [res] := BooleanName.Create (state, name, comment, g_GENPARAM.listOfParams)
		else
			g_GENPARAM.outputs_opt [res].value := state;
	end;
		
	procedure initResultats;
	begin
		publishResult (res_fert_GenFert, true, 'GENERAL_FERTILITY');
		publishResult (res_fert_intervals, false, 'INTERVAL_TABLE');
		publishResult (res_fert_intervals_conceptions, true, 'INTERVAL_CONCEPTION_UNION_TABLE');
		publishResult (res_fert_LastChild, false, 'LAST_BIRTH');
		publishResult (res_fert_durationPreviousEvent, true, 'DURATION_TABLE');
		publishResult (res_fert_FinalParity_parity_age, false, 'PARITY_AGE_TABLE');
		publishResult (res_fert_repartneringStatesType, false, 'REPARTNERING_STATE_TABLE', 'Can be TRUE only if separation and repartnering risks are non zero. Will be FALSE if not');
		publishResult (res_fert_CTFR, true, 'COHORT_TFR');
		publishResult (res_fert_AgeChildbearing, true, 'AGE_CHILDBEARING');
		publishResult (res_fert_TotFert, false, 'COHORT_FERTILITY_TABLE');
		publishResult (res_fert_prop_single, true, 'PROP_CELIBACY');
		publishResult (res_fert_no_fecundation, false, 'NO_FECUNDATION');
		publishResult (res_fert_dump_UnionTable, false, 'DUMP_UNION_TABLE');
		publishResult (res_fert_dump_UnionStates, false, 'INUNION_STATE_TABLE');
		publishResult (res_fert_fertility_durationUnion, false, 'FERTILITY_BY_UNION_DURATION');
		publishResult (res_fert_fertility_unionStatus, true, 'FERTILITY_BY_UNION_STATUS');
		publishResult (res_fert_PPRs, true, 'PPRS_BY_UNION_STATUS');
		publishResult (res_fert_ageFirstUnion, true, 'PARITY_BY_AGE_AT_UNION');
		publishResult (res_kin_stats, true, 'KIN_STATISTICS');
		publishResult (res_kin_fathers_son, false, 'KIN_FATHERS_SONS');
		publishResult (res_kin_dist, false, 'KIN_DISTRIBUTION');
		publishResult (res_kin_reldist, true, 'KIN_RELATIVE_DISTRIBUTION');
		publishResult (res_kin_agedist, false, 'KIN_AGE_DISTRIBUTION');
		publishResult (res_kin_numByAge, false, 'NUM_KIN_AGE');
		publishResult (res_kin_unionTable, true, 'UNION_TABLE');
		publishResult (res_kin_totalNumbers, true, 'KIN_TOTAL_NUMBERS');
		publishResult (cmd_outputtomainfile, true, 'OUTPUT_MAIN_FILE', 'Aggregate results for Fertility model are written in only one file');
	end;
	
	procedure initFixedFertility (TFR: longint);
	begin
		case TFR of
			1: with g_FIXED_FERTILITY_DATA do begin
				ageUnionWoman := 25;
				ageEndUnionWoman := kNotDefined;
				ageUnionMan := 27;
				nbChildren := 1;
				setLength (ageFert, nbChildren);
				ageFert[0] := trunc (ageUnionWoman) + 1.5;
			end;
			2: with g_FIXED_FERTILITY_DATA do begin
				ageUnionWoman := 25;
				ageEndUnionWoman := kNotDefined;
				ageUnionMan := 27;
				nbChildren := 2;
				setLength (ageFert, nbChildren);
				ageFert[0] := trunc (ageUnionWoman) + 1.5;
				ageFert[1] := 39.5;
			end;
			3: with g_FIXED_FERTILITY_DATA do begin
				ageUnionWoman := 25;
				ageEndUnionWoman := kNotDefined;
				ageUnionMan := 27;
				nbChildren := 3;
				setLength (ageFert, nbChildren);
				ageFert[0] := trunc (ageUnionWoman) + 1.5;
				ageFert[1] := ageFert[0] + 3;
				ageFert[2] := 39.5;
			end;
			4: with g_FIXED_FERTILITY_DATA do begin
				ageUnionWoman := 25;
				ageEndUnionWoman := kNotDefined;
				ageUnionMan := 27;
				nbChildren := 4;
				setLength (ageFert, nbChildren);
				ageFert[0] := trunc (ageUnionWoman) + 1.5;
				ageFert[1] := ageFert[0] + 3;
				ageFert[2] := ageFert[1] + 3;
				ageFert[3] := 39.5;
			end;
		else
			writeAndWaitConst (['===> ERROR: FIXED_FERTILITY_VALUE = ', TFR, ' names no fixed fertility schedule; the schedules are ',
					kMinFixedFertilityValue, ' to ', kMaxFixedFertilityValue]);
		end;
	end;
	
	procedure initGeneral;
	var
		i, j: longint;
		ageAtUnion: ageQuinq;
		
	begin
		{$IFDEF darwin}
		gMac := True;
		{$ELSE}
		gMac := False;
		{$ENDIF}
		gFormatSettings := DefaultFormatSettings;
		gFormatSettings.DecimalSeparator := '.';
		initRandomNumbers;
		gNumCoresForMultiThreading := TNumCPULib.GetPhysicalCPUCount();
		gNumLogicalThreadsForMultiThreading := TNumCPULib.GetLogicalCPUCount();
		gMaxThreads := max(2, gNumCoresForMultiThreading);

		if (not memoryAllocated) then
			initMemory;

		initEcran;

{		for ageAtUnion := f1519 to f5559 do
			for i := 0 to kMaxNbChildren do
				for j := 1 to kMax_param_TotalFertAgeUnion do
					gTOT_descFinaleAgeUnion[ageAtUnion, i, j] := 0;
}

		{initStandardRepartnering;}
		
		initFertilityModel;

		//memoWriteLn(['init ended']);
	end;

	function initParams(randomGenerator: TRandomNumberGenerator): boolean;
	label error;
    var
        ind: longint;
		// Measure execution time
		tStart: TDateTime;  // Begin and end of measurement, and difference
		whyStartUp: string;

	begin
		tStart := Now();
		for ind := 1 to 100 do
			gBlanks := gBlanks + ' ';
		initParams := false;
		if not initDebugFile() then goto error;
		if g_GENPARAM.FIXED_FERTILITY.value then
			initFixedFertility (g_GENPARAM.FIXED_FERTILITY_VALUE.value);
		resetSurveyRandom;	{the interview ages start again with each run}
		initFixedParameters();
		reportTableOverrides;	{the log says which tables come from the settings file}
		{A DemoCare file carries the educational level in its status column, and with EDUCATION
		 set to none every person is written with that column empty, which is not a file DemoCare
		 can read. The level is forced in that case, and only in that case, to the mode that gives
		 the three levels equal chances and lets the members of one family resemble one another.
		 That mode is chosen because it needs no input of its own: the two modes that follow
		 observed levels read the EDU_ and EDUPARTNER_ distributions from the cohort file, and
		 forcing one of those on a run without such a file would draw every person from a
		 neighbouring cohort's distribution, or leave the status empty after all.

		 A mode the user has chosen is never overridden, and the line below says what happened, so
		 a run cannot change the meaning of its own output in silence.}
		if g_GENPARAM.OUTPUT_INDIVIDUAL_KINSHIP_INFO.value and
			(g_GENPARAM.kinIndFmt.value = out_DemoCare) and
			(g_GENPARAM.eduKind.value = eduNone) then begin
			g_GENPARAM.eduKind.value := eduStochasticFamily;
			memoWriteLn (['===> Education: the individual kinship file is written in the DemoCare ',
					'format, whose status column is the educational level, so EDUCATION has been ',
					'set from none to the stochastic mode with the family taken into account, ',
					'which would otherwise leave that column empty. It gives the three levels ',
					'equal chances and lets the members of one family resemble one another, and ',
					'it needs no input. Set it yourself to one of the two observed modes, with the ',
					'EDU_ distributions in the cohort file, for levels that follow observed data.']);
		end;
		{The stochastic education mode gives every person an equal chance of each of the three
		 levels and reads none of the EDU_* parameters. That is what the mode is, a uniform test
		 distribution, but nothing said so, and a run made with it looked as though the parameters
		 had been used. One line at the start of the run now says which mode is in force whenever it
		 is not the one that reads them.}
		if (g_GENPARAM.eduKind.value = eduStochastic) then
			memoWriteLn (['===> Education: EDU_STATUS is on the stochastic mode, which gives every person ',
					'an equal chance of the three levels and reads none of the EDU_ parameters. ',
					'Use the cohort or the intra-family mode to have those read.']);
		{The regimes are started up again only when something they depend on has changed since the
		 previous run (ReadCmdFileUnit, the fingerprints). Otherwise they are kept as that run left
		 them, adjusted values included, and the searches are not repeated.}
		if regimeStartUpCanBeSkipped (whyStartUp) then
			memoWriteLn (['Demographic regimes: the settings and the cohort values have not changed since ',
					'the previous run, so the regimes are kept as that run left them, with their adjusted ',
					'values, and are not started up again'])
		else begin
			if (whyStartUp <> '') then memoWriteLn ([whyStartUp]);
			regimeStartUpBegin;
			DemRegimeCollection_init(randomGenerator);
			regimeStartUpDone;
		end;
		{after the cohort file has been read and the cohorts between the ones read have been
		 interpolated, so that the report can say whether the educational distributions came from
		 the file or from the values built into the program}
		reportEduDataSource;
		initParams := true;
		
		stopTime (tStart, '===== General init phase lasted: ');
	error:
	end;

	procedure closeAll;
	begin
		stopRandomNumbers;
		if (memoryAllocated) then
			releaseMemory;
	end;

end.
