{$I Defines.pas}
{$I Defines.pas}
unit FertilityRuntime;


interface
uses
	{$IFDEF UNIX}
	cthreads,
	{$ENDIF}
	Declarations, DemographicRegime, Mortality, Fertility, StablePop, Parenthood, Nuptiality, Utilities, RandomNumbers, StringResources, StringOfLib,
	Verification,
	{$IFDEF VerboseProfiler}Profiler,{$ENDIF} Math, SysUtils;

	procedure writeGeneralTables (objOutputFert: TOutputFertility);
	procedure resetFertilityCounts;
	procedure resetFertilityCountsThisSetting;
	procedure keepSchedulesOfThisSetting (pDemReg: pStructDemographicRegimeSettings);
	procedure saveCountsOfThisSetting;
	procedure restoreCountsOfThisSetting;
	procedure reportFertilityChecks (pDemReg: pStructDemographicRegimeSettings);
	var
		{FALSE while run_all simulates a cohort that is not the last of the run. The
		 individual fertility file belongs to the run: it is opened with its first woman and
		 must be closed, and zipped, after the last cohort only.}
		gLastCohortOfRun: boolean = true;
	function outputFileNameHeader (
							pDemReg: pStructDemographicRegimeSettings;
							openFiles: boolean): boolean;
	procedure checkStepsAndStablePopulation;
	procedure RunHeader (pRP: pRunParamRec; pDemReg: pStructDemographicRegimeSettings);
	procedure MessControlFec (pDemReg: pStructDemographicRegimeSettings);

	function calcCompleteFertilityWoman ( 
							randomGenerator: TRandomNumberGenerator;							
							pDemReg: pStructDemographicRegimeSettings; 
							param_deathWoman, param_deathMan: boolean;
							param_ageUnion: double;
							param_currentUnionNumber: longint;
							var unionStates: TUnionsType;
							var ageChildren: TabCompFertAge;
							var pChild: pInfoChildType;
							var fecundLife: FecundLifeType;
							objOutputFert: TOutputFertility;
							var arrayPartners: ArrayOfPersonMemoryBlock;
							useArrayGrooms: boolean = false;
							param_newPartnershipLife: boolean = true;
							isThreaded: boolean = false;
							yearBirthMother: double = kNotDefined): longint;	{the woman's date of birth, when known}

	procedure calcFecGenNuptMas (
								randomGenerator: TRandomNumberGenerator;							
								pDemReg: pStructDemographicRegimeSettings;
								objOutputFert: TOutputFertility;
								objUnionTable: TUnionTable;
								computeDemReg: boolean;
								var idWoman: longint;
								isInitFertility: boolean = false);
	{the interview ages of the survey file come from a generator of their own, so that
	 switching the survey file on does not change the simulated population. Called at the start
	 of each run, so that a run with the same random sequence draws the same interview ages.}
	procedure resetSurveyRandom;

implementation

const
	{The parity progression adjustment of computeGenFert. Four passes was the fixed count before
	 N7 was fixed and is kept as the ceiling; the loop now leaves as soon as the cohort total
	 fertility the adjusted ratios produce is within the tolerance of the one asked for.
	 One hundredth of a child is below what the model can distinguish, since computeTFRfromPPRs
	 rounds its result to three decimals.}
	{at most ten passes: each parity settles after the ones below it,
	 so the passes go down the parities}
	kMaxIterationsPPR = 10;
	{the search by total fertility keeps its four passes}
	kMaxPassesByTotal = 4;
	{and its tolerance on the cohort total fertility}
	kPPRTargetTolerance = 0.01;
	{a parity is adjusted on its own while at least this many women of the calibration sample
	 reach it, and from the first parity reached by fewer, all the parities above are adjusted
	 together, on their mean progression ratio (Devolder 2018, Population 73(1), equation 5)}
	kMinWomenOwnPPR = 500;
	{a ratio is within its target when the gap is at most twice its sampling error, and in any
	 case when it is at most this}
	kPPRMinTolerance = 0.005;
	{an adjusted ratio at this level means that nobody stops by choice: the biological limit}
	kPPRNaturalLimit = 0.999;
	{the largest gap allowed between the life expectancy of a survival table and the value it was
	 built from. The table interpolates the model life tables between two levels and then between
	 five-year ages, which moves its expectation a little away from the published value: by 0.17
	 year at e0 = 20, 0.11 at 32, 0.05 at 50 and less above (measured on 16 November 2026).}
	kE0TableTolerance = 0.25;

var
	gSchedulesOfSettingKept: boolean = false;
	gSetting_temporary_sterility: array of double;
	gSetting_AccDurationWaitingTime: array [0..kMaxIndBirthIntervals] of array of double;
	{and the counts of that setting, set aside while FERTILITY_loops rebuilds the first regime}
	gSaved_amenorrhea: array [0..kMaxMonthTemporarySterility] of longint;
	gSaved_intrauterine_month: array [0..8] of longint;
	gSaved_spacing: array [0..kMaxIndBirthIntervals, 0..kMaxDurationContraceptionInBirthIntervals] of longint;
	gSaved_birthsBySex: array [Sex] of longint;
	{the deaths drawn for the newborns, in thousandths of a year, and what the tables they were
	 drawn from give, for the check of life expectancy. 64 bit, since a large run sums more than
	 two thousand million thousandths.}
	gE0_n, gE0_sum, gE0_sumSquares, gE0_sumExpected: array [Sex] of int64;

	function compute_aprioriDF(pDemReg: pStructDemographicRegimeSettings): double;
	var
		DF_apriori, DF_rang: double;
		i: longint;
	begin
		{Calcul fécondité à priori}
		DF_apriori := 0;
		DF_rang := 1;
		for i := 0 to kMaxNbChildren do
		begin
			DF_rang := DF_rang * pDemReg^.curr_contracepStopping[i];
			DF_apriori := DF_apriori + DF_rang;
		end;
		pDemReg^.DF_apriori := DF_apriori;
		compute_aprioriDF := DF_apriori;
	end;
	
{ ----------------------------------------------------------------------------------
  Does the simulation give back the distributions it was given?

  Each of these compares what was drawn during the run with the input that governs the
  draw. A sampler reading the wrong table, or a table built wrongly, shows here and
  nowhere else: the aggregate output of the model can look reasonable while a schedule is
  read one cell out.

  Each observed curve is also stored in the same form as its input, cumulative against a
  cumulative input and survival against a survival schedule, so that the graph window can
  draw the two on one chart.
  ---------------------------------------------------------------------------------- }
	procedure resetFertilityCounts;
	{once at the start of a run, for everything}
	var
		i: longint;
		aSexE0: Sex;
	begin
		for i := kMinAgeFert to kMaxAgeFert do gCount_ageSterile [i] := 0;
		for i := 0 to kMaxAgeFert do begin
			gCount_conceptions [i] := 0;
			gCount_intrauterine_byAge [i] := 0;
			gCount_stillbirth_byAge [i] := 0;
		end;
		gHasObserved_definitive_sterility := false;
		gHasObserved_intrauterine_risk := false;
		gHasObserved_stillbirth_risk := false;
		for aSexE0 := low (Sex) to high (Sex) do begin
			gE0_n [aSexE0] := 0;
			gE0_sum [aSexE0] := 0;
			gE0_sumSquares [aSexE0] := 0;
			gE0_sumExpected [aSexE0] := 0;
		end;
		resetNuptialityCounts;
		gCountSimulationSettings := 0;
		resetFertilityCountsThisSetting;
		gCountSimulationSettings := 0;			{the first setting counts itself when it starts}
	end;

	procedure resetFertilityCountsThisSetting;
	{At the start of each simulation setting, for the quantities the demographic regime defines:
	 the amenorrhea schedule, the distribution of the month a pregnancy is lost, the waiting time
	 of the spacing contraception and the proportion female at birth. A sweep and a run of several
	 cohorts simulate several settings, and a histogram pooled over settings that were given
	 different inputs cannot be read against any one of them. The other counters are left alone:
	 the tables behind them are the same in every setting, so pooling makes them more precise.}
	var
		i, k: longint;
		aSex: Sex;
	begin
		for i := 0 to kMaxMonthTemporarySterility do gCount_amenorrhea [i] := 0;
		for i := 0 to 8 do gCount_intrauterine_month [i] := 0;
		for i := 0 to kMaxIndBirthIntervals do
			for k := 0 to kMaxDurationContraceptionInBirthIntervals do gCount_spacing [i, k] := 0;
		for aSex := low (Sex) to high (Sex) do gCount_birthsBySex [aSex] := 0;
		gHasObserved_temporary_sterility := false;
		gHasObserved_distrib_intrauterine := false;
		Inc (gCountSimulationSettings);
		gSchedulesOfSettingKept := false;
	end;

	procedure keepSchedulesOfThisSetting (pDemReg: pStructDemographicRegimeSettings);
	var
		parity: longint;
	begin
		gSetting_temporary_sterility := copy (pDemReg^.temporary_sterility);
		for parity := 0 to kMaxIndBirthIntervals do
			gSetting_AccDurationWaitingTime [parity] := copy (pDemReg^.AccDurationWaitingTime [parity]);
		gSchedulesOfSettingKept := true;
	end;

	procedure saveCountsOfThisSetting;
	begin
		Move (gCount_amenorrhea, gSaved_amenorrhea, SizeOf (gCount_amenorrhea));
		Move (gCount_intrauterine_month, gSaved_intrauterine_month, SizeOf (gCount_intrauterine_month));
		Move (gCount_spacing, gSaved_spacing, SizeOf (gCount_spacing));
		Move (gCount_birthsBySex, gSaved_birthsBySex, SizeOf (gCount_birthsBySex));
	end;

	procedure restoreCountsOfThisSetting;
	begin
		Move (gSaved_amenorrhea, gCount_amenorrhea, SizeOf (gCount_amenorrhea));
		Move (gSaved_intrauterine_month, gCount_intrauterine_month, SizeOf (gCount_intrauterine_month));
		Move (gSaved_spacing, gCount_spacing, SizeOf (gCount_spacing));
		Move (gSaved_birthsBySex, gCount_birthsBySex, SizeOf (gCount_birthsBySex));
	end;

	type
		TWomenByAgeAtUnion = array [kMinAgeFert..kMaxAgeFert] of longint;

	procedure womenByAgeAtUnion (pDemReg: pStructDemographicRegimeSettings; out numWomen: TWomenByAgeAtUnion);
	{how many of the nWomenPar women of the FERTILITY model enter their first union at each
	 whole age from kMinAgeFert to kMaxAgeFert. Each age used to receive round (nWomenPar *
	 union_women [age]) women on its own. That drops every age whose share is below half a woman,
	 which cuts both tails of the schedule, and lets the rounding errors add up: with 1,000 women
	 and a mean age at union of 21.36 years, the ages simulated had a standard deviation of 5.29
	 for a schedule of 5.41, and with 200 women of 4.99. The cumulative schedule is rounded
	 instead, and each age receives the difference between two successive rounded values. The
	 total is then the share of the schedule rounded once, each age is within one woman of its
	 share, and the tails are kept: an age worth 0.3 women receives one woman wherever the share
	 accumulated so far crosses a half, about three times in ten.
	 The schedule beyond kMaxAgeFert is not simulated, as before. Those women are counted with the
	 women never in union, which changes nothing in their fertility.}
	var
		age, allocated: longint;
		cumulative: double;
	begin
		allocated := 0;
		cumulative := 0.0;
		for age := kMinAgeFert to kMaxAgeFert do
			if g_GENPARAM.FIXED_FERTILITY.value then begin
				if (age = g_FIXED_FERTILITY_DATA.ageUnionWoman) then
					numWomen [age] := pDemReg^.lp[nWomenPar].value
				else
					numWomen [age] := 0;
			end else begin
				cumulative := cumulative + pDemReg^.lp[nWomenPar].value * pDemReg^.pCurrUnionInfo^.union_women [age];
				numWomen [age] := round (cumulative) - allocated;
				allocated := allocated + numWomen [age];
			end;
	end;

	procedure reportFirstUnionChecks (pDemReg: pStructDemographicRegimeSettings);
	{At the end of the run by reportFertilityChecks. Three comparisons:

	 1. chk_nup_ageUnionSchedule: the schedule of ages at first union built for each regime and
	    each sex, against the mean, the standard deviation and the proportion ever in union asked
	    for. This tests initStandardNuptiality and RodTrussFirstUnion. The schedule is cut at the
	    last age at union, 74 for women and 79 for men, and rescaled, which lowers its mean and
	    its standard deviation when the mean asked for is high: for women the standard deviation
	    falls more than 2 per cent short from a mean of about 31 years.
	 2. chk_nup_ageUnionRealised: the ages drawn by calc_ageUnion against the schedule each of
	    them was drawn from, within sampling error, which tests the sampler. In the FERTILITY
	    model the women are allotted to the ages at union rather than drawn, and the allotment of
	    womenByAgeAtUnion is compared with the part of the schedule it covers.
	 3. chk_nup_everInUnion: the share of the draws in which staying single was possible that end
	    in a union, against the schedule. In the FERTILITY model, the share of the nWomenPar women
	    allotted an age at union, against the part of the schedule up to kMaxAgeFert.

	 The schedule check takes the largest gap over all the regimes of the run (the cohorts of a
	 cohort file each have one), and the log shows the schedule of the regime of the run.}
	const
		kMeanTolerance = 0.1;			{years}
		kMeanToleranceFixed = 0.5;		{a fixed age at union is the whole year trunc (mean), drawn at mid year}
		kStdRelativeTolerance = 0.02;
		kEverTolerance = 1.0e-6;
		{The standard error of a standard deviation estimated from n draws is
		 sd sqrt ((kurtosis - 1) / (4 n)). The schedules of age at first union have a kurtosis
		 between 4 and 6.5; 9 is taken to be safe.}
		kKurtosisBound = 9.0;
	var
		ind, nRegimes, age: longint;
		pReg: pStructDemographicRegimeSettings;
		pN: pNuptialitySettings;
		aSex: Sex;
		fixedAge: boolean;
		pEver, mean, meanSquares, sd, meanAsked, sdAsked, everAsked, tolerance: double;
		worstMeanRatio, worstMean, worstMeanAsked, worstMeanTolerance: double;
		worstSdRatio, worstSd, worstSdAsked, worstSdTolerance: double;
		worstEver, worstEverAsked: double;
		n: int64;
		meanObserved, meanExpected, sdObserved, sdExpected, propObserved, propExpected: double;
		numWomen: TWomenByAgeAtUnion;
		total, sumAges, sumSquares, share, meanSchedule, squaresSchedule, weight: double;
	begin
		fixedAge := g_GENPARAM.FIXED_FERTILITY.value or
				g_GENPARAM.fixedParameters [fixedUnionAge].state.value;

		{1. the schedules against the parameters}
		worstMeanRatio := -1.0;
		worstMean := 0.0;  worstMeanAsked := 0.0;  worstMeanTolerance := kMeanTolerance;
		worstSdRatio := -1.0;
		worstSd := 0.0;  worstSdAsked := 0.0;  worstSdTolerance := 0.0;
		worstEver := 0.0;  worstEverAsked := 0.0;
		nRegimes := 0;
		for ind := -1 to high (longint) do begin
			if ind = -1 then
				pReg := pDemReg
			else if (g_pCOHORT_COLLECTION <> nil) and (ind <= g_pCOHORT_COLLECTION^.nCohorts) and
					(ind < Length (g_pCOHORT_COLLECTION^.data)) then
				pReg := g_pCOHORT_COLLECTION^.data [ind]
			else
				break;
			if (pReg = nil) or (pReg^.pCurrUnionInfo = nil) then continue;
			{the regime of the run is often also the first cohort of the collection}
			if (ind >= 0) and (pReg = pDemReg) then continue;
			pN := pReg^.pCurrUnionInfo;
			for aSex := low (Sex) to high (Sex) do begin
				if aSex = woman then
					scheduleOfFirstUnion (pN^.prop_cel_women, kMinAgeUnion_women, kMaxAgeUnion_women, pEver, mean, meanSquares)
				else
					scheduleOfFirstUnion (pN^.prop_cel_men, kMinAgeUnion_men, kMaxAgeUnion_men, pEver, mean, meanSquares);
				{a schedule that was never built, or in which nobody enters a union, which
				 chk_nup_everInUnionZero reports}
				if (pEver <= 0.0) then continue;
				Inc (nRegimes);
				sd := sqrt (max (0.0, meanSquares - sqr (mean)));
				meanAsked := pN^.unionParam [aSex, meanUnion];
				sdAsked := pN^.unionParam [aSex, stdUnion];
				everAsked := pN^.unionParam [aSex, freqFinUnion];
				{a schedule given in the settings file is not built from the parameters, so it is not
				 compared with them}
				if ((aSex = woman) and tableOverridden ('PROP_SINGLE_WOMEN')) or
						((aSex = man) and tableOverridden ('PROP_SINGLE_MEN')) then begin
					if (ind = -1) then
						memoWriteLn (['Age at first union (', sSex [aSex], '), schedule given in the settings file: mean ', mean,
								', standard deviation ', sd, ', ever in union ', pEver]);
					Dec (nRegimes);
					continue;
				end;
				if fixedAge then
					tolerance := kMeanToleranceFixed
				else
					tolerance := kMeanTolerance;
				if (abs (mean - meanAsked) / tolerance > worstMeanRatio) then begin
					worstMeanRatio := abs (mean - meanAsked) / tolerance;
					worstMean := mean;
					worstMeanAsked := meanAsked;
					worstMeanTolerance := tolerance;
				end;
				{a fixed age at union asks for no spread}
				if not fixedAge and (sdAsked > 0.0) then
					if (abs (sd - sdAsked) / (kStdRelativeTolerance * sdAsked) > worstSdRatio) then begin
						worstSdRatio := abs (sd - sdAsked) / (kStdRelativeTolerance * sdAsked);
						worstSd := sd;
						worstSdAsked := sdAsked;
						worstSdTolerance := kStdRelativeTolerance * sdAsked;
					end;
				if (abs (pEver - everAsked) >= abs (worstEver - worstEverAsked)) then begin
					worstEver := pEver;
					worstEverAsked := everAsked;
				end;
				if (ind = -1) then
					memoWriteLn (['Age at first union (', sSex [aSex], '), schedule: mean ', mean,
							', standard deviation ', sd, ', ever in union ', pEver,
							'; asked for: mean ', meanAsked, ', standard deviation ', sdAsked,
							', ever in union ', everAsked]);
			end;
		end;
		if (nRegimes > 0) then begin
			checkValue (chk_nup_ageUnionSchedule, worstMean, worstMeanAsked, worstMeanTolerance);
			if (worstSdRatio >= 0.0) then
				checkValue (chk_nup_ageUnionSchedule, worstSd, worstSdAsked, worstSdTolerance);
			checkValue (chk_nup_ageUnionSchedule, worstEver, worstEverAsked, kEverTolerance);
			if (nRegimes > 2) then
				memoWriteLn (['Age at first union, largest gaps over the ', nRegimes,
						' schedules of the run: mean ', worstMean, ' for ', worstMeanAsked,
						', standard deviation ', worstSd, ' for ', worstSdAsked,
						', ever in union ', worstEver, ' for ', worstEverAsked]);
		end;

		{2 and 3. the ages drawn in the network against the schedules they were drawn from}
		for aSex := low (Sex) to high (Sex) do begin
			n := gNupDraw_n [aSex];
			if (n > 1) then begin
				meanObserved := gNupDraw_sum [aSex] / n / 1000.0;
				meanExpected := gNupDraw_sumExpected [aSex] / n / 1000.0;
				sdObserved := sqrt (max (0.0, gNupDraw_sumSquares [aSex] / n / 1.0e6 - sqr (meanObserved)));
				sdExpected := sqrt (max (0.0, gNupDraw_sumExpectedSquares [aSex] / n / 1.0e6 - sqr (meanExpected)));
				{the rounding to a thousandth of a year adds at most half of one to each mean}
				checkValue (chk_nup_ageUnionRealised, meanObserved, meanExpected,
						4.0 * sdExpected / sqrt (n) + 0.001);
				checkValue (chk_nup_ageUnionRealised, sdObserved, sdExpected,
						4.0 * sdExpected * sqrt ((kKurtosisBound - 1.0) / (4.0 * n)) + 0.001);
				memoWriteLn (['Age at first union drawn (', sSex [aSex], '): mean ', meanObserved,
						', standard deviation ', sdObserved, ', over ', n, ' unions; the schedules give ',
						meanExpected, ' and ', sdExpected]);
			end;
			n := gNupEver_n [aSex];
			if (n > 0) then begin
				propObserved := gNupEver_inUnion [aSex] / n;
				propExpected := gNupEver_sumExpected [aSex] / n / 1.0e6;
				checkValue (chk_nup_everInUnion, propObserved, propExpected,
						4.0 * sqrt (propExpected * (1.0 - propExpected) / n) + 1.0e-6);
				memoWriteLn (['Ever in union (', sSex [aSex], '): drawn ', propObserved,
						', over ', n, ' persons; the schedules give ', propExpected]);
			end;
		end;

		{2 and 3 in the FERTILITY model: the women allotted to each age at union. Each of them
		 enters her union at a moment drawn evenly over the year centred on that age, so the
		 allotment and the schedule are both read with 1/12 added to the square of each age.
		 Rounding the cumulative schedule moves each partial sum by at most half a woman, which
		 bounds the error on the mean at kMaxAgeFert - kMinAgeFert + 1 years divided by the number
		 of women allotted.}
		if g_GENPARAM.FERTILITY.value and (pDemReg <> nil) and (pDemReg^.pCurrUnionInfo <> nil) and
				(pDemReg^.lp[nWomenPar].value > 0) then begin
			womenByAgeAtUnion (pDemReg, numWomen);
			total := 0.0;  sumAges := 0.0;  sumSquares := 0.0;
			share := 0.0;  meanSchedule := 0.0;  squaresSchedule := 0.0;
			for age := kMinAgeFert to kMaxAgeFert do begin
				total := total + numWomen [age];
				sumAges := sumAges + numWomen [age] * age;
				sumSquares := sumSquares + numWomen [age] * (sqr (age) + 1.0 / 12.0);
				weight := pDemReg^.pCurrUnionInfo^.union_women [age];
				share := share + weight;
				meanSchedule := meanSchedule + weight * age;
				squaresSchedule := squaresSchedule + weight * (sqr (age) + 1.0 / 12.0);
			end;
			if (total > 0.0) and (share > 0.0) then begin
				meanObserved := sumAges / total;
				sdObserved := sqrt (max (0.0, sumSquares / total - sqr (meanObserved)));
				meanExpected := meanSchedule / share;
				sdExpected := sqrt (max (0.0, squaresSchedule / share - sqr (meanExpected)));
				tolerance := (kMaxAgeFert - kMinAgeFert + 1) / total;
				checkValue (chk_nup_ageUnionRealised, meanObserved, meanExpected, tolerance);
				checkValue (chk_nup_ageUnionRealised, sdObserved, sdExpected,
						kStdRelativeTolerance * sdExpected + tolerance);
				propObserved := total / pDemReg^.lp[nWomenPar].value;
				checkValue (chk_nup_everInUnion, propObserved, share, 1.0 / pDemReg^.lp[nWomenPar].value);
				memoWriteLn (['Age at first union of the women of the FERTILITY model: mean ', meanObserved,
						', standard deviation ', sdObserved, ', for ', round (total), ' women in union out of ',
						pDemReg^.lp[nWomenPar].value, '; the schedule up to age ', kMaxAgeFert, ' gives ',
						meanExpected, ' and ', sdExpected, ', ever in union ', share,
						', and puts ', (1.0 - pDemReg^.pCurrUnionInfo^.prop_cel_women [kMaxAgeSingle_women]) - share,
						' of the women in a first union after that age']);
			end;
		end;
	end;

	procedure reportEndOfUnionCheck;
	{the age of a woman at the end of her unions, on her own age scale. A union ends at
	 the first of her death, her partner's death and a separation, and calc_ageDeath puts every
	 person still alive at the last age of the survival table, kMaxAgeLife, into that year. The
	 model life tables leave at most about 5 in a hundred thousand births alive at that age (at
	 a life expectancy of 112 years), so the share of unions ending in that year must stay close
	 to zero. A larger share means the ends of union pile up against the limit of the tables, for
	 instance with a survival table read from a settings file that does not fall to zero. A
	 partner who dies at the limit of his own table ends the union at that age moved by the
	 difference between the two ages at union, so the log also gives the share at 100 and over.}
	const
		kOldestShareTolerance = 0.001;
	var
		age: longint;
		total, sumAges, aged100, oldest: double;
	begin
		total := 0.0;
		sumAges := 0.0;
		aged100 := 0.0;
		for age := low (gEndUnion_count) to high (gEndUnion_count) do begin
			total := total + gEndUnion_count [age];
			sumAges := sumAges + gEndUnion_count [age] * (age + 0.5);
			if (age >= 100) then
				aged100 := aged100 + gEndUnion_count [age];
		end;
		if (total > 0.0) then begin
			oldest := (gEndUnion_count [kMaxAgeLife] + gEndUnion_count [kMaxAgeLife + 1]) / total;
			checkValue (chk_nup_endUnionOldestAge, oldest, 0.0, kOldestShareTolerance);
			memoWriteLn (['Unions ended: ', round (total), ', mean age of the woman at the end ', sumAges / total,
					', share at 100 and over ', aged100 / total, ', share in the last year of the survival tables ',
					oldest, ', unions with no end ', gEndUnion_none]);
		end;
	end;

	procedure reportFertilityChecks (pDemReg: pStructDemographicRegimeSettings);
	var
		i, k, k2, parity, n: longint;
		theoretical: array [0..kMaxDurationContraceptionInBirthIntervals] of double;
		counts: array [0..kMaxDurationContraceptionInBirthIntervals] of longint;
		total, running, propWomen, expected, standardError: double;
		nConceptions, nAbortions, nStillbirths: double;
		expectedAbortion, expectedStillbirth: double;
		sterilitySchedule: array of double;
		waitingSchedule: array [0..kMaxIndBirthIntervals] of array of double;
		aSex: Sex;
		meanObserved, meanExpected, variance, e0Param, e0Table, worstGap, worstParam, worstTable: double;
		nRegimes, ind: longint;
		pReg: pStructDemographicRegimeSettings;
	begin
		if gSchedulesOfSettingKept then begin
			sterilitySchedule := gSetting_temporary_sterility;
			for parity := 0 to kMaxIndBirthIntervals do
				waitingSchedule [parity] := gSetting_AccDurationWaitingTime [parity];
		end else begin
			sterilitySchedule := pDemReg^.temporary_sterility;
			for parity := 0 to kMaxIndBirthIntervals do
				waitingSchedule [parity] := pDemReg^.AccDurationWaitingTime [parity];
		end;
		{what the run actually drew, so that a check with nothing to compare says why}
		n := 0;
		for i := kMinAgeFert to kMaxAgeFert do n := n + gCount_ageSterile [i];
		k := 0;
		for i := 0 to kMaxMonthTemporarySterility do k := k + gCount_amenorrhea [i];
		parity := 0;
		for i := 0 to 8 do parity := parity + gCount_intrauterine_month [i];
		total := 0;
		for i := 1 to kMaxIndBirthIntervals do
			for k2 := 0 to kMaxDurationContraceptionInBirthIntervals do
				total := total + gCount_spacing [i, k2];
		memoWriteLn (['Draws counted this run: ', n, ' ages at sterility, ', k, ' amenorrhea, ',
					parity, ' pregnancy losses, ', round (total), ' spacing spells, ',
					gCount_birthsBySex [woman] + gCount_birthsBySex [man], ' live births']);
		if (gCountSimulationSettings > 1) then
			memoWriteLn ([gCountSimulationSettings, ' simulation settings ran. The amenorrhea, the month ',
						'a pregnancy is lost, the spacing and the sex ratio are counted for the last of them ',
						'alone, since the regime defines them and they differ between settings. The age at ',
						'sterility, the fecundability, the intrauterine risk and the stillbirth risk are ',
						'counted over the whole run, their inputs being the same in every setting.']);

		{Age at onset of sterility, against the cumulative risk the draw reads}
		n := 0;
		for i := kMinAgeFert to kMaxAgeFert do begin
			counts [i - kMinAgeFert] := gCount_ageSterile [i];
			n := n + gCount_ageSterile [i];
			if (i = kMinAgeFert) then
				theoretical [0] := gDefinitive_sterility [i]
			else
				theoretical [i - kMinAgeFert] := gDefinitive_sterility [i] - gDefinitive_sterility [i-1];
		end;
		if (n > 0) then begin
			checkDistribution (chk_fer_ageAtSterility, slice (counts, kMaxAgeFert - kMinAgeFert + 1),
					slice (theoretical, kMaxAgeFert - kMinAgeFert + 1));
			running := 0.0;
			for i := 0 to kMinAgeFert - 1 do gObserved_definitive_sterility [i] := 0.0;
			for i := kMinAgeFert to kMaxAgeFert do begin
				running := running + gCount_ageSterile [i] / n;
				gObserved_definitive_sterility [i] := running;
			end;
			gHasObserved_definitive_sterility := true;
		end;

		{Amenorrhea after a live birth, against the schedule of temporary sterility}
		n := 0;
		for i := 0 to kMaxMonthTemporarySterility do begin
			counts [i] := gCount_amenorrhea [i];
			n := n + gCount_amenorrhea [i];
			if (i = 0) then
				theoretical [0] := 1.0 - sterilitySchedule [0]
			else
				theoretical [i] := sterilitySchedule [i-1] - sterilitySchedule [i];
		end;
		if (n > 0) then begin
			checkDistribution (chk_fer_amenorrhea, slice (counts, kMaxMonthTemporarySterility + 1),
					slice (theoretical, kMaxMonthTemporarySterility + 1));
			running := 1.0;
			for i := 0 to kMaxMonthTemporarySterility do begin
				running := running - gCount_amenorrhea [i] / n;
				gObserved_temporary_sterility [i] := max (0.0, running);
			end;
			gHasObserved_temporary_sterility := true;
		end;

		{Month at which a pregnancy is lost, against Barrett's distribution}
		n := 0;
		for i := 0 to 8 do begin
			counts [i] := gCount_intrauterine_month [i];
			n := n + gCount_intrauterine_month [i];
			if (i <= 1) then
				theoretical [i] := gDistrib_intrauterine_mortality_risk [i]
			else
				theoretical [i] := gDistrib_intrauterine_mortality_risk [i] - gDistrib_intrauterine_mortality_risk [i-1];
		end;
		if (n > 0) then begin
			checkDistribution (chk_fer_intrauterineMonth, slice (counts, 9), slice (theoretical, 9));
			running := 0.0;
			for i := 0 to 8 do begin
				running := running + gCount_intrauterine_month [i] / n;
				gObserved_distrib_intrauterine [i] := running;
			end;
			gHasObserved_distrib_intrauterine := true;
		end;

		{The outcome of a conception, against the two risk schedules it is drawn from. Both are
		 read on one uniform draw, the abortion below gIntrauterine_mortality_risk and the
		 stillbirth in the band above it, so each age carries the risk its schedule states. The
		 curves are risks by age, for the chart; the check is on the two pooled proportions,
		 against the risk expected from the ages at which the conceptions actually occurred,
		 which is what makes one number out of fifty.}
		nConceptions := 0.0; nAbortions := 0.0; nStillbirths := 0.0;
		for i := 0 to kMaxAgeFert do begin
			nConceptions := nConceptions + gCount_conceptions [i];
			nAbortions := nAbortions + gCount_intrauterine_byAge [i];
			nStillbirths := nStillbirths + gCount_stillbirth_byAge [i];
		end;
		if (nConceptions > 0) then begin
			expectedAbortion := 0.0;
			expectedStillbirth := 0.0;
			for i := 0 to kMaxAgeFert do begin
				if (gCount_conceptions [i] > 0) then begin
					gObserved_intrauterine_risk [i] := gCount_intrauterine_byAge [i] / gCount_conceptions [i];
					gObserved_stillbirth_risk [i] := gCount_stillbirth_byAge [i] / gCount_conceptions [i];
				end else begin
					gObserved_intrauterine_risk [i] := 0.0;
					gObserved_stillbirth_risk [i] := 0.0;
				end;
				expectedAbortion := expectedAbortion + gCount_conceptions [i] * gIntrauterine_mortality_risk [i];
				expectedStillbirth := expectedStillbirth + gCount_conceptions [i] * gStillbirth_mortality_risk [i];
			end;
			expectedAbortion := expectedAbortion / nConceptions;
			expectedStillbirth := expectedStillbirth / nConceptions;
			gHasObserved_intrauterine_risk := true;
			gHasObserved_stillbirth_risk := true;

			standardError := sqrt (max (1e-12, expectedAbortion * (1.0 - expectedAbortion) / nConceptions));
			checkValue (chk_fer_intrauterineRisk, nAbortions / nConceptions, expectedAbortion, 4.0 * standardError);

			standardError := sqrt (max (1e-12, expectedStillbirth * (1.0 - expectedStillbirth) / nConceptions));
			checkValue (chk_fer_stillbirthRisk, nStillbirths / nConceptions, expectedStillbirth, 4.0 * standardError);

			memoWriteLn (['Conceptions: ', round (nConceptions), ', of which ', round (nAbortions),
						' ended in a spontaneous abortion and ', round (nStillbirths), ' in a stillbirth']);
		end;

		{Spacing contraception, one distribution per birth interval. Parity 0 is left out: the
		 two calls made before the first birth read two different inputs and would be pooled.}
		for parity := 1 to kMaxIndBirthIntervals do begin
			n := 0;
			for k := 0 to kMaxDurationContraceptionInBirthIntervals do begin
				counts [k] := gCount_spacing [parity, k];
				n := n + counts [k];
				if (k = 0) then
					theoretical [0] := waitingSchedule [parity] [0]
				else
					theoretical [k] := waitingSchedule [parity] [k] - waitingSchedule [parity] [k-1];
			end;
			if (n > 0) then begin
				checkDistribution (chk_fer_spacingContraception,
						slice (counts, kMaxDurationContraceptionInBirthIntervals + 1),
						slice (theoretical, kMaxDurationContraceptionInBirthIntervals + 1));
				running := 0.0;
				for k := 0 to kMaxDurationContraceptionInBirthIntervals do begin
					running := running + counts [k] / n;
					gObserved_spacing [parity, k] := running;
				end;
			end;
		end;

		{Sex ratio at birth, against the proportion female the regime was given}
		total := gCount_birthsBySex [woman] + gCount_birthsBySex [man];
		if (total > 0) then begin
			propWomen := gCount_birthsBySex [woman] / total;
			expected := pDemReg^.dp[propWomenAtBirth].value;
			standardError := sqrt (expected * (1.0 - expected) / total);
			checkValue (chk_fer_sexRatioAtBirth, propWomen, expected, 4.0 * standardError);
			memoWriteLn (['Proportion female at birth: simulated ', propWomen, ', asked for ', expected,
						', over ', round (total), ' births']);
		end;

		{Life expectancy. First the deaths drawn for the newborns against the mean the tables
		 they were drawn from give, which tests the sampler (with a cohort file each newborn adds the
		 expectation of its own cohort). Then the table of each regime against the life expectancy it
		 was asked for, which tests the construction of the table from the model life tables.}
		for aSex := low (Sex) to high (Sex) do
			if (gE0_n [aSex] > 1) then begin
				meanObserved := gE0_sum [aSex] / gE0_n [aSex] / 1000.0;
				meanExpected := gE0_sumExpected [aSex] / gE0_n [aSex] / 1000.0;
				variance := max (0.0, gE0_sumSquares [aSex] / gE0_n [aSex] / 1.0e6 - sqr (meanObserved));
				standardError := sqrt (variance / gE0_n [aSex]);
				{the rounding to a thousandth of a year adds at most half of one to the mean}
				checkValue (chk_mor_e0Realised, meanObserved, meanExpected, 4.0 * standardError + 0.0005);
				memoWriteLn (['Life expectancy at birth of the newborns (', sSex [aSex], '): simulated ',
						meanObserved, ', expected from the tables ', meanExpected, ', over ', gE0_n [aSex], ' births']);
			end;
		worstGap := -1.0;
		worstParam := 0.0;
		worstTable := 0.0;
		nRegimes := 0;
		for ind := -1 to high (longint) do begin
			if ind = -1 then
				pReg := g_pDEM_REG
			else if (g_pCOHORT_COLLECTION <> nil) and (ind <= g_pCOHORT_COLLECTION^.nCohorts) and
					(ind < Length (g_pCOHORT_COLLECTION^.data)) then
				pReg := g_pCOHORT_COLLECTION^.data [ind]
			else
				break;
			if (pReg = nil) then continue;
			for aSex := low (Sex) to high (Sex) do
				if tableAndParameterE0 (pReg, aSex, e0Param, e0Table) then begin
					Inc (nRegimes);
					if abs (e0Table - e0Param) > worstGap then begin
						worstGap := abs (e0Table - e0Param);
						worstParam := e0Param;
						worstTable := e0Table;
					end;
				end;
		end;
		if (nRegimes > 0) then begin
			checkValue (chk_mor_e0Table, worstTable, worstParam, kE0TableTolerance);
			memoWriteLn (['Life expectancy of the survival tables: largest gap to the value asked for ',
					worstGap, ' years (', worstTable, ' for ', worstParam, ')']);
		end;

		{the age at first union and the proportion ever in union; the age at
		 the end of a union}
		reportFirstUnionChecks (pDemReg);
		reportEndOfUnionCheck;
	end;

	procedure writeGeneralTables (objOutputFert: TOutputFertility);
	var
		ageAtUnion: ageQuinq;
		i, j: longint;
		n: longint;
	begin
		{Total fertility according to age at first union and level of parameters for postpartum amenorrhea}
		{First we determine how many levels to write}
		if writeResults (res_fert_ageFirstUnion) then
			begin
			aWriteLn (gOutFileFec, ['### Total fertility and age at first union (option ' + g_GENPARAM.outputs_opt[res_fert_ageFirstUnion].name + ')']);
			n := 1;
			while ( objOutputFert.TOT_descFinaleAgeUnion[f1519, 1, n + 1] <> 0 ) do
				Inc ( n );
		
			for j := 1 to n do
			begin
				aWrite (gOutFileFec, ['Age', tab]);
				for i := 0 to kMaxNbChildren do
					aWrite (gOutFileFec, [i, tab]);
				aWriteLn (gOutFileFec, ['']);
				for ageAtUnion := f1519 to f4549 do
				begin
					aWrite (gOutFileFec, [ageQuinqToStr (ageAtUnion), tab]);
					for i := 0 to kMaxNbChildren do
						aWrite (gOutFileFec, [objOutputFert.TOT_descFinaleAgeUnion[ageAtUnion, i, j], tab]);
					aWriteLn (gOutFileFec, ['']);
				end;
			end;
		end;
	end;
		
	{============ OUTPUT FILE NAME AND HEADER ============}
	function outputFileNameHeader (pDemReg: pStructDemographicRegimeSettings; openFiles: boolean): boolean;
	var
			fileName: string;
			resultat: boolean;
			ind: longint;
			WriteExtendedHeader: boolean = false; // lot of not very useful things // obsolete
			label error;
	begin
		resultat := false;
		
		fileName := g_FileName.value;
		
		if (NOT g_GENPARAM.OUTPUT_SHORTFILENAME.value) then begin
		   // OBSOLETE: when having a filename with information on options was meaningful (a long time ago...)
			if g_GENPARAM.fixedParameters [stdUnionDanielOrCampbellWood].state.value then
			begin
				fileName := fileName + 'MDan_';
			end else begin
				fileName := fileName + 'MCW_';
			end;
		
			if pDemReg^.dp[meanTimeContraceptionAfterUnionHigh].value > 0.0 then
				fileName := fileName + cStringOf (['MContAfterUnion_', pDemReg^.dp[meanTimeContraceptionAfterUnionHigh].value]);
		
			if pDemReg^.dp[freqSeparation].value > 0.0 then
				fileName := fileName + cStringOf (['Sep_', pDemReg^.dp[freqSeparation].value]);
			
			if pDemReg^.dp[repartnering_men_par].value > 0.0 then
				fileName := fileName + cStringOf (['_RM_', pDemReg^.dp[repartnering_men_par].value, '_', pDemReg^.dp[repartnering_women_par].value]);
		
			fileName := fileName + cStringOf ([
										'_nStepsUnionMean_', g_GENPARAM.RUNTIME[nStepsUnion_mean].value,
										'_nStepsUnionProp_', g_GENPARAM.RUNTIME[nStepsUnion_prop].value,
										'_nStepsUnion_Dev_', g_GENPARAM.RUNTIME[nStepsUnion_Dev].value,
										'_nStepsContrFert_', g_GENPARAM.RUNTIME[nStepsContrFert].value,
										'_nStepsAmeno_', g_GENPARAM.RUNTIME[nStepsAmeno].value,
										'_nStepsSeparation_', g_GENPARAM.RUNTIME[nStepsSeparation].value,
										'_nStepsContrUseAfterUnion_', g_GENPARAM.RUNTIME[nStepsContrUseAfterUnion].value
									]);
		end;
		
		if g_GENPARAM.FERTILITY.value and openFiles and not g_silentMode then
			if not initSpecificFileOut( fileName ) then
				goto error;
		
		if 	g_GENPARAM.KINSHIP.value and openFiles then
			if not initAggrKinshipFile ( fileName, true ) then
				goto error;
			
		{First line in case there are steps}
		ind :=
			g_GENPARAM.RUNTIME[nStepsUnion_prop].value *
			g_GENPARAM.RUNTIME[nStepsUnion_Dev].value *
			g_GENPARAM.RUNTIME[nStepsAmeno].value *
			g_GENPARAM.RUNTIME[nStepsContrFert].value *
			g_GENPARAM.RUNTIME[nStepsSeparation].value *
			g_GENPARAM.RUNTIME[nStepsContrUseAfterUnion].value;
		
		if (ind > 1) then
			aWriteLnAll (cStringOf ([
									ind,
									tab, g_GENPARAM.RUNTIME[nStepsUnion_mean].value, tab]));
		
		{Date and Time}
		aWriteLnAll (dateAndTime());

		if WriteExtendedHeader then begin // obsolete
			if g_GENPARAM.fixedParameters [stdUnionDanielOrCampbellWood].state.value then
				fileName := ' STD UNION DANIEL'
			else
				fileName := ' STD UNION CAMPBELL AND WOOD';
	
			aWriteLnAll (fileName);

			info_FixParameter ();
	
			aWriteLnAll ( cStringOf (['MContrAfterUnionMax_', tab, pDemReg^.dp[meanTimeContraceptionAfterUnionHigh].value]) );
	
			aWriteLnAll ( cStringOf (['SeparationMax', tab, pDemReg^.dp[freqSeparation].value]) );
		
			aWriteLnAll ( cStringOf (['Repartnering men', tab, pDemReg^.dp[repartnering_men_par].value, tab, 'women', tab, pDemReg^.dp[repartnering_women_par].value]) );		

			aWriteLnAll ( cStringOf (['nStepsUnionMean', tab, g_GENPARAM.RUNTIME[nStepsUnion_mean].value]) );
			aWriteLnAll ( cStringOf (['nStepsUnionProp', tab, g_GENPARAM.RUNTIME[nStepsUnion_prop].value]) );
			aWriteLnAll ( cStringOf (['nStepsUnion_Dev', tab, g_GENPARAM.RUNTIME[nStepsUnion_Dev].value]) );
			aWriteLnAll ( cStringOf (['nStepsContrFert', tab, g_GENPARAM.RUNTIME[nStepsContrFert].value]) );
			aWriteLnAll ( cStringOf (['nStepsAmeno', tab, g_GENPARAM.RUNTIME[nStepsAmeno].value]) );
			aWriteLnAll ( cStringOf (['nStepsSeparation', tab, g_GENPARAM.RUNTIME[nStepsSeparation].value]) );
			aWriteLnAll ( cStringOf (['nStepsContrUseAfterUnion', tab, g_GENPARAM.RUNTIME[nStepsContrUseAfterUnion].value]) );
		
		end;
		
		resultat := true;
		error:
		
		outputFileNameHeader := resultat;
		
	end;
	
	procedure MessSeparation (pRP: pRunParamRec; pDemReg: pStructDemographicRegimeSettings);
	begin
			aWriteLnAll (cStringOf (['freqSeparation', tab, pDemReg^.separationInfo.freqSeparation]));
	end;
	
	procedure MessAmeno (pRP: pRunParamRec; pDemReg: pStructDemographicRegimeSettings);
	begin
		if ( g_GENPARAM.RUNTIME[nStepsAmeno].value > 1 ) then begin
			aWriteLnAll ( cStringOf (['amenorrhea alpha:', tab, pRP^.valFertAmeno]) );
		end else begin
			aWriteLnAll ( cStringOf (['amenorrhea alpha:', tab, pDemReg^.dp[amenorrhea_alpha].value]) );
		end;
		aWriteLnAll ( cStringOf (['amenorrhea beta:', tab, pDemReg^.dp[amenorrhea_beta].value]) );
	end;
	
	procedure MessControlFec (pDemReg: pStructDemographicRegimeSettings);
		var
			ind: longint;
	begin
		if not g_GENPARAM.FERTILITY.value or not g_silentMode then exit;

		aWriteLn (gOutFilePPR, ['A priori PPR']);
		for ind := 0 to kMaxNbChildrenCalc do
			aWrite (gOutFilePPR, [ind, tab]);
		aWriteLn (gOutFilePPR, [tab]);
		for ind := 0 to kMaxNbChildrenCalc do
			aWrite (gOutFilePPR, [pDemReg^.aPrioriPPR.value[ind], tab]);
		aWriteLn (gOutFilePPR, [tab]);
		aWriteLn (gOutFilePPR, ['A priori PPR - ADJUSTED']);
		for ind := 0 to kMaxNbChildrenCalc do
			aWrite (gOutFilePPR, [ind, tab]);
		aWriteLn (gOutFilePPR, [tab]);
		for ind := 0 to kMaxNbChildrenCalc do
			aWrite (gOutFilePPR, [pDemReg^.curr_contracepStopping[ind], tab]);
		aWriteLn (gOutFilePPR, [tab]);
	end;
	
	procedure MessCelibacy (pRP: pRunParamRec);
	begin
	end;
	
	procedure MessTimeControlFecInUnion (pRP: pRunParamRec; pDemReg: pStructDemographicRegimeSettings);
	begin
		aWriteLnAll (cStringOf (['MeanTimeContraceptionAfterUnion', tab, pDemReg^.MeanTimeContraceptionAfterUnion]));
	end;

	procedure checkStepsAndStablePopulation;
	begin
		if not StablePopulation() then begin
			g_GENPARAM.RUNTIME[nStepsUnion_mean].value := 1;
			g_GENPARAM.RUNTIME[nStepsUnion_prop].value := 1;
			g_GENPARAM.RUNTIME[nStepsUnion_Dev].value := 1;
			g_GENPARAM.RUNTIME[nStepsAmeno].value := 1;
			g_GENPARAM.RUNTIME[nStepsContrFert].value := 1;
			g_GENPARAM.RUNTIME[nStepsSeparation].value := 1;
			g_GENPARAM.RUNTIME[nStepsContrUseAfterUnion].value := 1;
		end;
	end;

	procedure RunHeader (pRP: pRunParamRec; pDemReg: pStructDemographicRegimeSettings);
	var
		mess: string;
		finalWrite: boolean = FALSE;
		WriteExtendedHeader: boolean = false; // obsolete
		UseSteps: boolean = false;
		
	begin
		UseSteps := (
					g_GENPARAM.RUNTIME[nStepsUnion_mean].value +
					g_GENPARAM.RUNTIME[nStepsUnion_prop].value +
					g_GENPARAM.RUNTIME[nStepsUnion_Dev].value +
 					g_GENPARAM.RUNTIME[nStepsContrFert].value +
					g_GENPARAM.RUNTIME[nStepsSeparation].value +
					g_GENPARAM.RUNTIME[nStepsContrUseAfterUnion].value +
					g_GENPARAM.RUNTIME[nStepsAmeno].value > 7 );
 
		mess := g_fileName.value;
		
		if UseSteps then
			mess := mess		+ cStringOf ([pRP^.indAgeUnion]) + '$'
								+ cStringOf ([pRP^.indCelibacy]) + '$'
								+ cStringOf ([pRP^.indStdCel]) + '$'
								+ cStringOf ([pRP^.indFertControl]) + '$'
								+ cStringOf ([pRP^.indFertSeparation]) + '$'
								+ cStringOf ([pRP^.indFertContrUseAfterUnion]) + '$'
								+ cStringOf ([pRP^.indFertAmeno])
								+ tab
								+ 'GenFertVar e0=' + cStringOf ([pDemReg^.dp[e0_women].value])  + tab
								+ 'AgeUnion' + tab + cStringOf ([pRP^.indAgeUnion]) + tab
								+ 'EverInUnion' + tab + cStringOf ([pRP^.indCelibacy]) + tab
								+ 'StdUnion' + tab + cStringOf ([pRP^.indStdCel]) + tab
								+ 'FertCont' + tab + cStringOf ([pRP^.indFertControl]) + tab
								+ 'PropSep' + tab + cStringOf ([pRP^.indFertSeparation]) + tab
								+ 'FertContUnion' + tab + cStringOf ([pRP^.indFertContrUseAfterUnion]) + tab
								+ 'Ameno' + tab + cStringOf ([pRP^.indFertAmeno])
								;
								
		aWriteLnAll (mess);
		
		mess := cStringOf (['Year of birth: ', pDemReg^.yearOfBirth.value]);
		aWriteLnAll (mess);

		if WriteExtendedHeader then begin // obsolete
			if (g_GENPARAM.RUNTIME[nStepsUnion_mean].value + g_GENPARAM.RUNTIME[nStepsUnion_prop].value + g_GENPARAM.RUNTIME[nStepsUnion_Dev].value > 3) then begin
				mess := 'Variable celibacy, ';
			end else begin
				mess := 'Fixed celibacy, ';
			end;
			mess := mess + 'e0=' + doubleToMinStringHelper (pDemReg^.dp[e0_women].value);
			screenFileWriteLn(mess);
									
			mess := 'Rodriguez and Trussell''s parameters: ';
			screenFileWriteLn(mess);
			aWriteLnAll (mess);
									
			mess := cStringOf (['freqFin_Cel ', tab, pDemReg^.pCurrUnionInfo^.unionParam [woman, freqFinUnion], tab,
										'mean ', tab, pDemReg^.pCurrUnionInfo^.unionParam [woman, meanUnion], tab,
										'std ', tab, pDemReg^.pCurrUnionInfo^.unionParam [woman, stdUnion]]);
			screenFileWriteLn
			(mess);
			aWriteLnAll (mess);
		
			MessSeparation (pRP, pDemReg);
			MessTimeControlFecInUnion (pRP, pDemReg);
			MessAmeno (pRP, pDemReg);
		end;
		

		screenFileWriteLn('');
		screenFileWriteLn('============================================');
		mess := '';
		if ( g_GENPARAM.RUNTIME[nStepsUnion_mean].value > 1 ) then begin
			finalWrite := TRUE;
			mess := mess + '==indAgeUnion step ';
			mess := mess + IntToStr(pRP^.indAgeUnion);
		end;
		if ( g_GENPARAM.RUNTIME[nStepsUnion_prop].value > 1 ) then begin
			finalWrite := TRUE;
			mess := mess + '==indSinglewood step ';
			mess := mess + IntToStr(pRP^.indCelibacy);
		end;
		if ( g_GENPARAM.RUNTIME[nStepsUnion_Dev].value > 1 ) then begin
			finalWrite := TRUE;
			mess := mess + '==StdCel step ';
			mess := mess + IntToStr(pRP^.indStdCel);
		end;
		if ( g_GENPARAM.RUNTIME[nStepsContrFert].value > 1 ) then begin
			finalWrite := TRUE;
			mess := mess + '==Fertility control step ';
			mess := mess + IntToStr(pRP^.indFertControl);
		end;
		if ( g_GENPARAM.RUNTIME[nStepsSeparation].value > 1 ) then begin
			finalWrite := TRUE;
			mess := mess + '==Separation step ';
			mess := mess + IntToStr(pRP^.indFertSeparation);
		end;
		if ( g_GENPARAM.RUNTIME[nStepsContrUseAfterUnion].value > 1 ) then begin
			finalWrite := TRUE;
			mess := mess + '==Fertility control after first union step ';
			mess := mess + IntToStr(pRP^.indFertContrUseAfterUnion);
		end;
		if ( g_GENPARAM.RUNTIME[nStepsAmeno].value > 1 ) then begin
			finalWrite := TRUE;
			mess := mess + '==Amenorrhea step ';
			mess := mess + IntToStr(pRP^.indFertAmeno);
		end;
		if finalWrite then begin
			screenFileWriteLn (mess);
			screenFileWriteLn('============================================');
		end;

		
	end;

{when we enter this procedure, the pointer to DemographicRegimeSettings refers to the woman birth cohort, so we need to change it to compute man age at death}
	function InitPartnershipLife (
									randomGenerator: TRandomNumberGenerator;
									pDemReg: pStructDemographicRegimeSettings;
									deathWoman, deathMan: boolean;
									fecundLife: FecundLifeType;
									var ageDurationEvents: UnionAgeDurationsType): boolean;
	var
		dummy: double = 0;
		cohort_man: longint;
		mem_ages, mem_ages2, mem_ages3: TabAgeEvents;

	begin
		result := true;
		
if gRunFromIDE then
	mem_ages := ageDurationEvents.ages;	{a copy to look at in the debugger; the same type, so no move is needed}

		{woman's age at first union}
		ageDurationEvents.ages[le_union, woman] := max ( kMinAgeUnion, ageDurationEvents.ages[le_union, woman] );

if (ageDurationEvents.ages[le_union, woman] > 75) then
	writeAndWait ('ERROR ==> ageDurationEvents.ages[le_union, woman] greater than 75 in initPartnershipLife');

try // 1
		{Age at union of man (we don't know whether this is a first union, as we do not have the past history of the man, before this union)}
		if ageDurationEvents.ages[le_union, man] = kNotDefined then
		begin
			dummy := randomGenerator.alea0;
			ageDurationEvents.ages[le_union, man] := kMinAgeUnion_men;
			{the walk always ends inside the row. aggregateNupt sets every cell of the cumulative
			 row from the last age at union of men (79) to kMaxAgeUnion to exactly 1.0, and dummy is below 1,
			 so no end condition is needed. The fixed ages at union build rows that end at 1.0 too.}
			while dummy > pDemReg^.pCurrUnionInfo^.union_women_men[trunc (ageDurationEvents.ages[le_union, woman]), aggregated, trunc (ageDurationEvents.ages[le_union, man])] do
			begin
				ageDurationEvents.ages[le_union, man] := ageDurationEvents.ages[le_union, man] + 1;
			end;
			{Month of the man's age at union}
			{ages at union are at midyear, so we subtract 0.5}
			{floored at kMinAgeUnion_men rather than at kMinAgeUnion.
			 The whole age is drawn from kMinAgeUnion_men up, and the shift to mid year put half of the men
			 drawn at that age between 13.5 and 14, below the axis of the groom index; they are now 14.0.}
			ageDurationEvents.ages[le_union, man] := max (kMinAgeUnion_men, ageDurationEvents.ages[le_union, man] + randomGenerator.alea(0.0, 0.99999999) - 0.5 );
		end;

if gRunFromIDE then
	mem_ages2 := ageDurationEvents.ages;	{a copy to look at in the debugger; the same type, so no move is needed}

		{Age at death of the man}
		{age at death are NOT at midyear}
		if deathMan and (ageDurationEvents.ages[le_death, man] = kNotDefined) then
		begin
			{Year of death of man}
			cohort_man := pDemReg^.yearOfBirth.value -
				trunc (ageDurationEvents.ages[le_union, man] - ageDurationEvents.ages[le_union, woman]);
			ageDurationEvents.ages[le_death, man] := max (ageDurationEvents.ages[le_union, man] + 1.0 / 730.0,
					calc_ageDeath(randomGenerator, ageDurationEvents.ages[le_union, man], getCohort_p(cohort_man)^.mortalityInfo.survival_men, man)
				);
			if g_GENPARAM.FIXED_FERTILITY.value and (ageDurationEvents.ages[le_death, man] < 40) then
				ageDurationEvents.ages[le_death, man] := 40;
		end;
{Age at death of the woman}
{age at death are NOT at midyear}
		if deathWoman then
		begin
			{age at death of the woman}
			if ageDurationEvents.ages[le_death, woman] = kNotDefined then begin
				ageDurationEvents.ages[le_death, woman] := max (ageDurationEvents.ages[le_union, woman] + 1.0 / 730.0,
						calc_ageDeath(randomGenerator, ageDurationEvents.ages[le_union, woman], pDemReg^.mortalityInfo.survival_women, woman)
					);
			if g_GENPARAM.FIXED_FERTILITY.value and (ageDurationEvents.ages[le_death, woman] < 40) then
				ageDurationEvents.ages[le_death, woman] := 40;
			end;
if gRunFromIDE then
	mem_ages3 := ageDurationEvents.ages;	{a copy to look at in the debugger; the same type, so no move is needed}
		end;

		if	(ageDurationEvents.ages[le_union, woman] <> kNotDefined) and (ageDurationEvents.ages[le_death, woman] <> kNotDefined) and
			(ageDurationEvents.ages[le_union, woman] > ageDurationEvents.ages[le_death, woman]) then
			exit (false);
		if	(ageDurationEvents.ages[le_union, man] <> kNotDefined) and (ageDurationEvents.ages[le_death, man] <> kNotDefined) and
			(ageDurationEvents.ages[le_union, man] > ageDurationEvents.ages[le_death, man]) then
			exit (false);

{Duration of the fertile period}
		ageDurationEvents.durations.durationFecundInMonths := max ( 0, ageToLunarMonths (fecundLife.ageSterile - ageDurationEvents.ages[le_union, woman]) );
{Duration of life of the woman after union}
		if deathWoman then
			begin
				ageDurationEvents.durations.durationAliveWoman := ageToLunarMonths (ageDurationEvents.ages[le_death, woman] - ageDurationEvents.ages[le_union, woman]);
				ageDurationEvents.durations.durationAliveWoman := ageDurationEvents.durations.durationAliveWoman - kLivingBirth_durationPregnancyInMonths; {pregnancy time is taken into account}
			end
		else
			ageDurationEvents.durations.durationAliveWoman := ageToLunarMonths (kMaxAgeLife+1 - ageDurationEvents.ages[le_union, woman]);
{Duration of life of the man after union}
		if deathMan then
			begin
				ageDurationEvents.durations.durationAliveMan := ageToLunarMonths (ageDurationEvents.ages[le_death, man] - ageDurationEvents.ages[le_union, man]);
			end
		else
			ageDurationEvents.durations.durationAliveMan := ageToLunarMonths (kMaxAgeLife+1 - ageDurationEvents.ages[le_union, man]);
{Duration of union in months}
		if deathWoman and deathMan then begin
			ageDurationEvents.durations.durationUnionInMonths := min(ageDurationEvents.durations.durationAliveMan, ageDurationEvents.durations.durationAliveWoman);
		end else if deathMan then begin
			ageDurationEvents.durations.durationUnionInMonths := ageDurationEvents.durations.durationAliveMan;
		end else begin
			ageDurationEvents.durations.durationUnionInMonths := ageDurationEvents.durations.durationAliveWoman;
		end;
		
		if ageDurationEvents.durations.durationUnionInMonths < 0 then
			ageDurationEvents.durations.durationUnionInMonths := 0;

except // 1
on E: Exception do begin
		writeAndWaitConst(['===> ERROR: ', E.Message]);
breakOnFailure;
	end;
end;

	end;
	
	function calcAgeFatherAtChildbirth (ageMotherAtChildbirth: double; currUnion: longint; unionStates: TUnionsType): double;
	begin
		with unionStates.Unions [currUnion - 1] do
			result := ageMotherAtChildbirth + ages [le_union, man] - ages [le_union, woman];
	end;
	
	function calcStartInterval (pCurrChild: pInfoChildType; monthStart: longint): longint;
	begin
		if pCurrChild^.previous = nil then
			// first conception
			result := monthStart
		else if pCurrChild^.motherUnionNumber = pCurrChild^.previous^.motherUnionNumber then
			// there is a previous conception in the same union
			result := pCurrChild^.previous^.monthEndPregnancy
		else
			// there is a previous conception but in a previous union, se we use the start of current union
			result := monthStart;
	end;

	procedure addChild (age: FecundAges; order: DistribChildrenCalc; number: longint; var ageChildren: TabCompFertAge);
	begin
		ageChildren[age, 0] := ageChildren[age, 0] + number;
		ageChildren[age, order] := ageChildren[age, order] + number;
	end;
				
	function fixedNumChildren (
							randomGenerator: TRandomNumberGenerator;							
							pDemReg: pStructDemographicRegimeSettings;
							var unionStates: TUnionsType;
							var ageChildren: TabCompFertAge;
							var pChild: pInfoChildType;
							var fecundLife: FecundLifeType;
							objOutputFert: TOutputFertility;
							var arrayPartners: ArrayOfPersonMemoryBlock
							): longint;
	var
		indChild: longint;
		monthStart, currMonth: longint;
	begin
		fixedNumChildren := g_FIXED_FERTILITY_DATA.nbChildren;
		
		unionStates.nbUnions := 1;
		unionStates.Unions [0].ages[le_union, woman] := g_FIXED_FERTILITY_DATA.ageUnionWoman;
		if unionStates.Unions [0].ages[le_endUnion, woman] = kNotDefined then
			unionStates.Unions [0].ages[le_endUnion, woman] := g_FIXED_FERTILITY_DATA.ageEndUnionWoman;
		unionStates.Unions [0].ages[le_union, man] := g_FIXED_FERTILITY_DATA.ageUnionMan;
		unionStates.partnershipStatusAt50 := firstUnion;
		unionStates.nbChildren := g_FIXED_FERTILITY_DATA.nbChildren;
		fecundLife.ageSterile := 55;
		for indChild := 1 to unionStates.nbChildren do begin
			addChild (trunc (g_FIXED_FERTILITY_DATA.ageFert [indChild-1]), indChild, 1, ageChildren);

			newChild (pChild);

			with pChild^ do
			begin
				livingAtBirth := true;
				sex := sexAtBirth(randomGenerator, pDemReg, 0);
				birthOrder := indChild;
				yearBirth := kNotDefined;
				motherUnionNumber := unionStates.nbUnions;
				ageMotherAtFecundation := g_FIXED_FERTILITY_DATA.ageFert [indChild-1] - kLivingBirth_durationPregnancyInMonths / 12;
				ageMotherAtChildbirth := g_FIXED_FERTILITY_DATA.ageFert [indChild-1];
				ageFatherAtChildbirth := calcAgeFatherAtChildbirth (ageMotherAtChildbirth, 1, unionStates);
				if sex = man then
					ageDeath := calc_ageDeath(randomGenerator, 0, pDemReg^.mortalityInfo.survival_men, man)
				else
					ageDeath := calc_ageDeath(randomGenerator, 0, pDemReg^.mortalityInfo.survival_women, woman);

				{date ---}
				monthStart := trunc (unionStates.Unions [0].ages[le_union, woman] * 12);
				currMonth := trunc (ageMotherAtChildbirth * 12);
				{currMonth is here the month of the birth, not of the conception as in the
				 simulation, so the duration of the union and the end of the pregnancy are taken at
				 currMonth and the conception nine months before. Before, the birth was stored nine
				 months late (a first birth at 26.5 at month 327 instead of 318) and the conception
				 was not defined. Nothing else depends on these fields here: the ages are unchanged.}
				durationUnion := currMonth - monthStart;
				deathChildSinceBirthOfMotherInMonths := ageToLunarMonths (ageDeath + ageMotherAtChildbirth);
				monthStartInterval := calcStartInterval (pChild, monthStart);
				monthFecundation := currMonth - kLivingBirth_durationPregnancyInMonths;
				monthEndPregnancy := currMonth;
				monthNewOvulation := kNotDefined;
			end;
		end;
	end;

{Reproductive life of a woman: simulate all the offsprings of a woman who enter a union at age param_ageUnion.
If param_currentUnionNumber is equal to 1, then this will be the first union for the woman and she had no
previous child (pChild will be set to nil and ageChildren table will be zeroed)}
{unionStates should have been initialised before calling that function and may contain values like age of woman at death,
or age at union and at death for previous partners}
{if param_deathWoman is TRUE, we take into account the age at woman's death which interrupts her reproductive life}
{CHECK THAT IT REALLY WORKS WITH deathWoman TRUE... AS WE MADE MANY CHANGES SINCE}
{if param_deathMan is TRUE, the age at death of the man (or the men if there are second unions) is taken into account}
{The function returns the number of children born to that woman.
Other results are man's (men if there are various partners) age at union and death (if not set beforehand),
ages at childbearing as well as a linked list with info on each child.
FecundLife (age at sterility, relative level of fecundability, etc.) will also be obtained as result if the fertility life
is created anew, but if param_newPartnershipLife is FALSE, then FecundLife parameters are specified beforehand
isThreaded is true if the function is called from a parallel thread,
which will prevent some things, like the use of the time profiler as well as writing to files or to the screen
}
// ==> Claude level 8  KF-148 OPEN-LOW
//   KF-148: A second implementation of calcNbChildren as a cross-check
//   calcNbChildren and its nested routines share currMonth, nbChildren, endUnion, monthStart and
//   pCurrChild by scope, and every bug found in it this year came from that. A rewrite from the
//   demographic description, in its own unit, run beside the first on a sample of women with the
//   same random numbers (copy and restore the generator state), compared on the whole outcome
//   (months of conceptions and births, sexes, end of union and why, stopping, non-susceptible
//   periods). Built in order: one union, separation, several unions, stopping. The DemoKin
//   comparison does part of this from outside at lower cost.
// <== Claude end
	function calcCompleteFertilityWoman (
							randomGenerator: TRandomNumberGenerator;							
							pDemReg: pStructDemographicRegimeSettings;
							param_deathWoman, param_deathMan: boolean;
							param_ageUnion: double;
							param_currentUnionNumber: longint;
							var unionStates: TUnionsType;
							var ageChildren: TabCompFertAge;
							var pChild: pInfoChildType;
							var fecundLife: FecundLifeType;
							objOutputFert: TOutputFertility;
							var arrayPartners: ArrayOfPersonMemoryBlock;
							useArrayGrooms: boolean = false;
							param_newPartnershipLife: boolean = true;
							isThreaded: boolean = false;
							yearBirthMother: double = kNotDefined): longint;	{the woman's date of birth, when known}
	var
		currPartnershipStatus: PartnershipStatusesType;

		procedure calcNbChildren (	pDemReg: pStructDemographicRegimeSettings;
									currUnion: longint;
									var ageDurationEvents: UnionAgeDurationsType;
									var nbChildren: longint;
									var pCurrChild: pInfoChildType );
		{Number of children in current union}
		var
			aleaFecundability: double;
			fecundabilityThisCycle: double;	{RESHUFFLED_FECUNDABILITY}
			pPreviousChild: pInfoChildType;
			currAge: FecundAges;
			ageThisCycle: longint;	{the age at the current cycle, before it is tested and
									 brought inside the bounds of FecundAges}
			{monthStart, monthEnd and currMonth count lunar months since the woman's birth,
			 so lunarMonthsToAge turns any of them into an age}
			monthStart, monthEnd, currMonth: longint;
			monthsElapsed: longint;	{months already applied out of the current monthIncrement}
			monthIncrement: longint = 0;
			nbPregnanciesInCurrentUnion: longint;
			
			testStopping: boolean;
			endUnion: boolean;

			procedure paramSeparation (monthOfSeparation: longint);
			var
				durationUnionWoman: double;
			begin
			{DEBUG: CHECK CURRMONTH COUNT SINCE BIRTH}
				endUnion := true;
				ageDurationEvents.ages[le_endUnion, woman] := lunarMonthsToAge (monthOfSeparation);
				currPartnershipStatus := separated;
				// age at end of union for man is computed adding the duration of union
				durationUnionWoman := (ageDurationEvents.ages[le_endUnion, woman] - ageDurationEvents.ages[le_union, woman]);
				ageDurationEvents.ages[le_endUnion, man] := ageDurationEvents.ages[le_union, man] + durationUnionWoman;
				// we may have an incoherence with the man, who may have died before separation
				if ((ageDurationEvents.ages[le_death, man] > 0) and
					(ageDurationEvents.ages[le_death, man] < ageDurationEvents.ages[le_endUnion, man])
				) then begin
					ageDurationEvents.ages[le_endUnion, woman] := ageDurationEvents.ages[le_endUnion, woman] -
					(ageDurationEvents.ages[le_endUnion, man] - ageDurationEvents.ages[le_death, man]);
					ageDurationEvents.ages[le_endUnion, man] := ageDurationEvents.ages[le_death, man];
					currPartnershipStatus := widow;
				end;
				if ((ageDurationEvents.ages[le_death, woman] > 0) and
					(ageDurationEvents.ages[le_death, woman] < ageDurationEvents.ages[le_endUnion, woman])
				) then begin
					ageDurationEvents.ages[le_endUnion, woman] := ageDurationEvents.ages[le_death, woman];
				end;
				ageDurationEvents.durations.durationUnionInMonthsWithSeparation := monthOfSeparation - monthStart + 1;
				if (ageDurationEvents.durations.durationUnionInMonthsWithSeparation < ageDurationEvents.durations.durationUnionInMonths) then
					ageDurationEvents.durations.durationUnionInMonths := ageDurationEvents.durations.durationUnionInMonthsWithSeparation;
			end;

			function waiting_time_contraception (
							pDemReg: pStructDemographicRegimeSettings;
							const AccDurationContr: array of double;
							propContraception: double;
							monthEnd: longint;
							monthSpacingStarts: longint;
							testSeparationHere: boolean): longint;
			{Draws the length of a spell of contraceptive waiting and returns it as a count of
			 months. It does not move currMonth: the caller decides how the woman's clock
			 advances, which is what keeps the wait from being applied twice.
			 monthSpacingStarts is the month at which the waiting begins, on the same clock as
			 currMonth, so that the separation tests below fall on the right dates.

			 testSeparationHere says whether this routine is the one that applies the risk of
			 separation to the months it walks}
			var
				monthsOfContraception: longint;	{months of contraceptive waiting drawn in this call}
				intendedMonths: longint;		{the length before any interruption, for the check}
				monthNow: longint;				{running month inside the waiting, counted like currMonth}
				aleaContraception: double;
			begin
				waiting_time_contraception := 0;
				aleaContraception := randomGenerator.alea0;
				monthNow := monthSpacingStarts;
				if ( AccDurationContr [0] < 1.0 ) and ( aleaContraception < propContraception) and (monthNow <= monthEnd) then
				begin
					aleaContraception := randomGenerator.alea0;
					monthsOfContraception := 0;
					{The length this spell would have had if nothing interrupted it, which is what
					 the input distribution describes. The loop below stops early when the union
					 ends, when the woman stops, or when the fertile life is over, so the spells
					 actually lived are censored and cannot be read against the input directly.}
					intendedMonths := 0;
					while (intendedMonths < high (AccDurationContr)) and
							(aleaContraception > AccDurationContr [intendedMonths]) do
						Inc (intendedMonths);
					InterLockedIncrement (gCount_spacing [min (kMaxIndBirthIntervals, nbChildren),
							min (kMaxDurationContraceptionInBirthIntervals, intendedMonths)]);
					while	(monthNow <= monthEnd) and
							(aleaContraception > AccDurationContr [monthsOfContraception]) and
							(not endUnion) and
							( effectivenessContraceptionStopping(pDemReg, nbChildren) >= randomGenerator.alea0 ) do
					begin
						if testSeparationHere and pDemReg^.separationInfo.separationPossible and
							endBySeparation (randomGenerator, monthStart, monthNow, nbPregnanciesInCurrentUnion,
								pCurrChild, pDemReg^.separationInfo, pDemReg^.dp, unionStates)
						then begin
							paramSeparation (monthNow);
							ageDurationEvents.monthStop := min (monthNow, ageDurationEvents.monthStop);
							ageDurationEvents.monthStopIsStopping := false;
						end else begin
							Inc ( monthsOfContraception );
							Inc ( monthNow );
						end;
					end;
					waiting_time_contraception := monthsOfContraception;
				end;
			end;
			
			function pregnancy (	pDemReg: pStructDemographicRegimeSettings;
									var pCurrChild: pInfoChildType;
									monthEnd: longint): longint;
			var
				dummy: double;
				currAge: FecundAges;
				durationPregnancyInMonths: longint;
				nonSusceptibleLiveBirth: longint;	{gestation and amenorrhea, counted from conception}
				monthsSpacing: longint;				{months of spacing contraception after the birth}
				
				function AbortionOrStillBorn (nonSusceptiblePeriod, pregnancyLength: longint): longint;
				{nonSusceptiblePeriod is the time from the conception to the return of ovulation, which
				 decides the exposure and is returned. pregnancyLength is the time from the conception to
				 the end of the pregnancy, which gives the dates written in the record. For a miscarriage
				 the two differ by the month of recovery; before, the record took the first one, so the
				 loss and the age of the mother were dated one month late.}
				begin
					newChild (pCurrChild);

					with pCurrChild^ do
					begin
						livingAtBirth := false;
						birthOrder := 0;
						ageMotherAtChildbirth := lunarMonthsToAge (currMonth + pregnancyLength);
						ageFatherAtChildbirth := calcAgeFatherAtChildbirth (ageMotherAtChildbirth, currUnion, unionStates);
						ageDeath := lunarMonthsToAge (pregnancyLength - kLivingBirth_durationPregnancyInMonths);
						
						{date ---}
						monthEndPregnancy := currMonth + pregnancyLength;
						durationUnion := currMonth - monthStart + pregnancyLength;
						motherUnionNumber := unionStates.nbUnions;
						monthStartInterval := calcStartInterval (pCurrChild, monthStart);

						{the separation (endBySeparation) counts a record as a child of the union while this
						 month is not past, so the pregnancy in progress counts from the conception, as for a
						 live birth. For a loss it must stop at the end of the pregnancy. The negative ageDeath
						 added to the age at the end gave a month before the end, a miscarriage of 2 months
						 never counted and one of 8 months counted one month after it ended; with the
						 corrected end above, the error would only have moved.}
						deathChildSinceBirthOfMotherInMonths := monthEndPregnancy;
					end;

					AbortionOrStillBorn := nonSusceptiblePeriod;
				end;
				
				function LivingBirth (pDemReg: pStructDemographicRegimeSettings): longint;
				var
					dummy: double;
					monthDeathChild: array [1..kMaxMultipleBirths] of longint; {To account for multiple births}
					currAge: FecundAges;
					ageDeathChild: double;
					monthsNonSusceptible: longint;	{period from conception during which the woman is not susceptible: gestation plus amenorrhea}
					maxMonthDeathChild: longint;
					nbBirthsInDelivery, indBirthInDelivery: longint;
					sexNewBorn: Sex;
					pDemRegNewBorn: pStructDemographicRegimeSettings;	{the regime of the newborn's cohort}
					thousandths: int64;	{the age at death in thousandths of a year}

				begin {LivingBirth}					
					testStopping := true;
					currAge := trunc ( lunarMonthsToAge (currMonth + kLivingBirth_durationPregnancyInMonths) ); {Age at birth}

					nbBirthsInDelivery := multipleBirths ( currAge );

					{amenorrea post-partum}
					dummy := randomGenerator.alea0;
					monthsNonSusceptible := kLivingBirth_durationPregnancyInMonths;
					while dummy < pDemReg^.temporary_sterility[monthsNonSusceptible - kLivingBirth_durationPregnancyInMonths] do
						Inc ( monthsNonSusceptible );
					{counted for the comparison with the amenorrhea schedule at the end of the run}
					InterLockedIncrement (gCount_amenorrhea [min (kMaxMonthTemporarySterility,
							monthsNonSusceptible - kLivingBirth_durationPregnancyInMonths)]);
					
					{Case of the possible early death of the newborn, before weaning,
					which may shorten the temporary sterility period}
					maxMonthDeathChild := 0;
					for indBirthInDelivery := 1 to nbBirthsInDelivery do begin // we take care of multiple births
						sexNewBorn := sexAtBirth (randomGenerator, pDemReg, 0);
						InterLockedIncrement (gCount_birthsBySex [sexNewBorn]);	{for the sex ratio at birth}
						{The death of the newborn was drawn from pDemReg, the
						 regime of the mother's cohort, born some thirty years earlier. That death is kept
						 by the genealogy (see calcSiblings), so with a cohort file the whole life of a
						 child followed the mortality of its mother's cohort. When the woman's date of
						 birth is known (the women of the pool, the women and brides of a network), the
						 death is drawn from the regime of the child's own cohort, before it can shorten
						 the period of amenorrhea. Without it (the fertility part, the alternative mother
						 algorithms) pDemReg is used, as before. In a stable population every cohort has
						 the same regime, so nothing changes there.}
						if yearBirthMother >= 0 then
							pDemRegNewBorn := getCohort_p (trunc (yearBirthMother +
									lunarMonthsToAge (currMonth + kLivingBirth_durationPregnancyInMonths)))
						else
							pDemRegNewBorn := pDemReg;
						if sexNewBorn = woman then
							ageDeathChild := calc_ageDeath (randomGenerator, 0,
													pDemRegNewBorn^.mortalityInfo.survival_women, woman)
						else
							ageDeathChild := calc_ageDeath (randomGenerator, 0,
													pDemRegNewBorn^.mortalityInfo.survival_men, man);
						{for the check of life expectancy at the end of the run}
						thousandths := round (1000.0 * ageDeathChild);
						InterLockedIncrement64 (gE0_n [sexNewBorn]);
						InterLockedExchangeAdd64 (gE0_sum [sexNewBorn], thousandths);
						InterLockedExchangeAdd64 (gE0_sumSquares [sexNewBorn], thousandths * thousandths);
						if sexNewBorn = woman then
							InterLockedExchangeAdd64 (gE0_sumExpected [sexNewBorn], round (1000.0 *
									expectedAgeDeath (pDemRegNewBorn^.mortalityInfo.survival_women, woman)))
						else
							InterLockedExchangeAdd64 (gE0_sumExpected [sexNewBorn], round (1000.0 *
									expectedAgeDeath (pDemRegNewBorn^.mortalityInfo.survival_men, man)));
// ==> Claude level 5  KF-074 CHECK-HIGH
//   KF-074: The interval after an infant death
//   Shorter than after a surviving child, by the order of the shortening of breastfeeding and not by
//   nine months.
// <== Claude end
						if ageDeathChild < 4 then
							monthDeathChild [indBirthInDelivery] := ageToLunarMonths (ageDeathChild)
						else
							monthDeathChild [indBirthInDelivery] := ageToLunarMonths (ageDeathChild) + 6;
							
						maxMonthDeathChild := max (maxMonthDeathChild, monthDeathChild [indBirthInDelivery]);
						
						Inc ( nbChildren );
						Inc ( ageDurationEvents.nBirths );

						newChild (pCurrChild);

						with pCurrChild^ do
						begin
							livingAtBirth := true;
							birthOrder := nbChildren;
							sex := sexNewBorn;
							ageMotherAtChildbirth := lunarMonthsToAge (currMonth + kLivingBirth_durationPregnancyInMonths);
							ageFatherAtChildbirth := calcAgeFatherAtChildbirth (ageMotherAtChildbirth, currUnion, unionStates);
							ageDeath := ageDeathChild;
							
							{date ---}
							monthEndPregnancy := currMonth + kLivingBirth_durationPregnancyInMonths;
							durationUnion := currMonth - monthStart + kLivingBirth_durationPregnancyInMonths;
							motherUnionNumber := unionStates.nbUnions;
							monthStartInterval := calcStartInterval (pCurrChild, monthStart);
							
							deathChildSinceBirthOfMotherInMonths := ageToLunarMonths (ageDeath + ageMotherAtChildbirth);
						end;
					end;
					
					addChild (currAge, min (nbChildren, kMaxNbChildrenCalc), nbBirthsInDelivery, ageChildren);

					{maxMonthDeathChild counts from birth, monthsNonSusceptible from conception}
					LivingBirth := min (monthsNonSusceptible, kLivingBirth_durationPregnancyInMonths + maxMonthDeathChild + 1);	
									
				end; {LivingBirth}
				
			begin {pregnancy}
				pregnancy := 1; // number of months of non susceptible period
				{CONCEPTION}
				Inc ( nbPregnanciesInCurrentUnion );
				{We look to see if we have a spontaneous abortion / intrauterine death or a stillborn or live birth}
				dummy := randomGenerator.alea0;
				currAge := trunc ( lunarMonthsToAge (currMonth) ); {Age at conception} {DEBUG check whether currMonth start from birth}
				
				{the outcome of this conception, by the mother's age, for the two risk schedules}
				InterLockedIncrement (gCount_conceptions [max (0, min (kMaxAgeFert, currAge))]);
				if (dummy < gIntrauterine_mortality_risk[currAge] + gStillbirth_mortality_risk[currAge]) then
				begin
					if (dummy < gIntrauterine_mortality_risk[currAge]) then
					begin
						{spontaneous abortion}
						InterLockedIncrement (gCount_intrauterine_byAge [max (0, min (kMaxAgeFert, currAge))]);
						dummy := randomGenerator.alea0;
						{Barrett's schedule runs from the SECOND month of gestation: losses in the
						 first month are absorbed into fecundability, not drawn here. See the note
						 on gDistrib_intrauterine_mortality_risk in Fertility.pas.}
						durationPregnancyInMonths := 2;
						while dummy > gDistrib_intrauterine_mortality_risk[durationPregnancyInMonths] do
							Inc ( durationPregnancyInMonths );
						{counted for the comparison with Barrett's distribution at the end of the run}
						InterLockedIncrement (gCount_intrauterine_month [min (8, durationPregnancyInMonths)]);
						
						pregnancy := AbortionOrStillBorn (kIntrauterineMort_NonSusceptPeriod_minInMonths + durationPregnancyInMonths,
									durationPregnancyInMonths);
					end else
					begin
						{stillbirth}
						InterLockedIncrement (gCount_stillbirth_byAge [max (0, min (kMaxAgeFert, currAge))]);
						pregnancy := AbortionOrStillBorn (kStillBirth_durationPregnancyInMonths, kStillBirth_durationPregnancyInMonths);
					end;
				end else
				begin
					{Live birth. Two spells run from the same conception: the gestation followed by
					 the amenorrhea, and, one month after the birth, any spacing contraception. The
					 couple is exposed again when the later of the two ends, so the interval takes
					 the larger of the two and not their sum. The calls are written as two
					 statements because both have side effects and Pascal does not define the order
					 in which the operands of + are evaluated: LivingBirth increments nbChildren,
					 which decides the spacing distribution read below.}
					nonSusceptibleLiveBirth := LivingBirth (pDemReg);
					monthsSpacing := waiting_time_contraception (
											pDemReg,
											pDemReg^.AccDurationWaitingTime [min(nbChildren, kMaxIndBirthIntervals)],
											effectivenessContraceptionSpacing(pDemReg, nbChildren),
											monthEnd,
											currMonth + kLivingBirth_durationPregnancyInMonths + 1,
											false);	{the advance loop of calcNbChildren walks these months so we don't test for separation here}
					if (monthsSpacing > 0) then
						pregnancy := max (nonSusceptibleLiveBirth,
										kLivingBirth_durationPregnancyInMonths + 1 + monthsSpacing)
					else
						pregnancy := nonSusceptibleLiveBirth;
				end;
				
			end; {pregnancy}
			
			var
				monthOfEndOfFecundLife: longint;
				monthWaitingTime: longint;
				waiting_time_firstUnion: boolean = false;
				
		begin {calcNbChildren}
			monthOfEndOfFecundLife := ageToLunarMonths ( fecundLife.ageSterile );

			monthStart := ageToLunarMonths (ageDurationEvents.ages[le_union, woman]);
			monthEnd := min (kMaxAgeFertInMonths,
				monthStart +
				ageDurationEvents.durations.durationUnionInMonths +
				round(randomGenerator.alea0)
				);
			
			monthEnd := min (monthEnd, monthOfEndOfFecundLife);

			ageDurationEvents.nBirths := 0;
			{Provisional values - may change, depending on contraception use and separation}
			ageDurationEvents.monthStart := monthStart;
			ageDurationEvents.monthStop := kMaxAgeLifeInMonths;
			ageDurationEvents.monthStopIsStopping := false;
			
			currMonth := monthStart;
			endUnion := false;
			testStopping := true;
			nbPregnanciesInCurrentUnion := 0;
			
try // 1
			{Birth control after union. Only first union}
			if currUnion = 1 then begin
				monthWaitingTime := waiting_time_contraception (
					pDemReg,
					pDemReg^.AccDurationContrAfterUnion,
					pDemReg^.propContraceptionAfterUnion_var,
					monthEnd,
					currMonth,
					true);	{nothing else walks these months, so the risk of separation is applied here}
				{the function no longer moves the clock, so the wait is applied here}
				currMonth := currMonth + monthWaitingTime;
				waiting_time_firstUnion := (monthWaitingTime > 0);
			end;
			
			{Birth control any union, before first birth (only if the previous waiting time is zero)}
			if not waiting_time_firstUnion and (nbChildren = 0) then begin
				monthWaitingTime := waiting_time_contraception (
					pDemReg,
					pDemReg^.AccDurationWaitingTime [0],
					effectivenessContraceptionSpacing(pDemReg, 0),
					monthEnd,
					currMonth,
					true); {again nothing else walks these months, so the risk of separation is applied here}
				currMonth := currMonth + monthWaitingTime;
			end;
except // 1
	on E: Exception do begin
		if not isThreaded then begin
			writeAndWaitConst(['===> ERROR: ', E.Message]);
breakOnFailure;
		end;
	end;
end;
try // 2
			{Effective value of start of fertile life without contraception use}
			ageDurationEvents.monthStart := currMonth;
			while (currMonth <= monthEnd) and (not endUnion) do
			begin
				ageThisCycle := trunc ( lunarMonthsToAge (currMonth) );
				{The test is on the index into the fecundability tables and not on the fractional
				 age. The last month of the fertile life is 719, whose fractional age is 59.92,
				 above kMaxAgeFert, so a test on the fraction would report a failure for every
				 woman still in a union at that age. What has to hold is that the index is inside
				 the bounds of the tables.
				 The value tested is ageThisCycle, a plain longint, and not currAge, whose type
				 FecundAges has kMinAgeFert and kMaxAgeFert as its own bounds. Written on currAge
				 the test could never report anything: with range checking on, an age outside the
				 bounds raises a range error on the assignment, before the test is reached, and
				 with range checking off the two comparisons are constantly false. The value is
				 brought inside the bounds only after the test, so that a run which is not stopped
				 at the failure carries on with a legal index instead of failing on the assignment.}
				if checkFalse (chk_currAgeInFecundRange,
					(ageThisCycle < kMinAgeFert) or (ageThisCycle > kMaxAgeFert),
					['month ', currMonth, ', age ', ageThisCycle]) then breakOnFailure;
				currAge := max (kMinAgeFert, min (kMaxAgeFert, ageThisCycle));
				aleaFecundability := randomGenerator.alea0 ();
try // 2-1
				{The fecundability that governs this cycle. With RESHUFFLED_FECUNDABILITY off,
				 it is the woman's own schedule read at her age, as before, and no draw is added,
				 so the sequence of random numbers and every result are unchanged.
				 With the switch on, the heterogeneity multiplier is drawn again for this cycle and
				 nothing else changes: invRelativeFecundabilityLevel takes out the multiplier the
				 schedule was built with, leaving the general schedule of fecundability by age and
				 the woman's own Leridon taper, and the new multiplier is applied to that. The unit
				 of the redraw is the cycle of exposure, which is where this test sits, so the
				 months of a non susceptible period, which the loop steps over, draw nothing.
				 This is a different model of heterogeneity and not a correction of the other one:
				 a multiplier drawn afresh each cycle turns variation between women into variation
				 within a woman. The between-woman variance the Leridon parameterisation asks for
				 is then absent, and with it the selection by which the most fecund conceive first,
				 so waiting times and parity progression differ from a run made with the switch
				 off. The switch is off by default.}
				if g_GENPARAM.fixedParameters [reshuffledFecundability].state.value then
					fecundabilityThisCycle := fecundabilityLevel (randomGenerator)
							* fecundLife.invRelativeFecundabilityLevel
							* fecundLife.levelFecundabilityAge [currAge]
				else
					fecundabilityThisCycle := fecundLife.levelFecundabilityAge [currAge];
				if fecundabilityThisCycle >= aleaFecundability then
				{we have a fecundation!}
				begin
					if (not fecundLife.stopping) and testStopping then
					begin
						fecundLife.stopping := (pDemReg^.curr_contracepStopping [nbChildren] < randomGenerator.alea0);
						testStopping := false; // stopping condition is reached: we don't test twice
						if (fecundLife.stopping) then begin
							ageDurationEvents.monthStop := min (currMonth, ageDurationEvents.monthStop);
							ageDurationEvents.monthStopIsStopping := true;
						end;
					end;

					if not fecundLife.stopping then
					begin
						monthIncrement := pregnancy ( pDemReg, pCurrChild, monthEnd );
					end else
					begin
						{stopping contraception effectiveness}						
						if effectivenessContraceptionStopping(pDemReg, nbChildren) < randomGenerator.alea0 then
						begin
							monthIncrement := pregnancy ( pDemReg, pCurrChild, monthEnd );
						end
						else
							// no fecundation
							monthIncrement := 1;
					end;
				end else
				begin
					{we go to the next month}
					monthIncrement := 1;
				end; {fecundabilityThisCycle >= aleaFecundability then}
except // 2-1
	on E: Exception do begin
		if not isThreaded then begin
			writeAndWaitConst(['===> ERROR: ', E.Message]);
			breakOnFailure;
		end;
	end;
end;
try // 2-2

				if ( monthIncrement > 1 ) then begin
					{There is a pregnancy}
					with pCurrChild^ do begin
						monthFecundation := currMonth;
						
						{the second half is the one that can fail: a pregnancy that ends before it
						 begins is what N6 produced, the clock having moved between the two records}
						if checkFalse (chk_pregnancyLength,
							(monthEndPregnancy > monthFecundation + 11) or (monthEndPregnancy < monthFecundation),
							['conception ', monthFecundation, ', end of pregnancy ', monthEndPregnancy]) then breakOnFailure;
						ageMotherAtFecundation := lunarMonthsToAge (currMonth);
						monthNewOvulation := currMonth + monthIncrement;
					end;
				end;

				{Separation over the non-susceptible period that follows this conception.

				 The risk is applied to every month of that period, so the union can end during the
				 pregnancy and during the amenorrhea. What cannot change is the union the child
				 belongs to: motherUnionNumber is written inside pregnancy, that is at conception,
				 before this loop runs, so the birth is recorded under the union in force when the
				 child was conceived, and with the civil status the woman had then. A child born
				 more than nine months after the end of that union, or after the mother's death, is
				 dropped further down, where the test reads 9/12 of a year although the comment
				 beside it says ten months.

				 Since the N6 fix, monthIncrement also covers the months of any spacing
				 contraception drawn for this interval, because the interval takes the later of the
				 two spells rather than their sum. This loop therefore walks those months too, which
				 is why waiting_time_contraception no longer tests separation on them (N6b): every
				 month of the interval is walked here, exactly once.}
				monthsElapsed := 0;
				while (monthsElapsed < monthIncrement) and (currMonth <= monthEnd) do
				begin
					Inc ( monthsElapsed );
					if pDemReg^.separationInfo.separationPossible and
						endBySeparation (randomGenerator, monthStart, currMonth, nbPregnanciesInCurrentUnion, pCurrChild, pDemReg^.separationInfo, pDemReg^.dp, unionStates)
						then
					begin
						paramSeparation (currMonth);
						ageDurationEvents.monthStop := min (currMonth, ageDurationEvents.monthStop);
						ageDurationEvents.monthStopIsStopping := false;
						monthsElapsed := monthIncrement;
					end else
						Inc ( currMonth );
				end;
except // 2-2
	on E: Exception do begin
		if not isThreaded then begin
			writeAndWaitConst(['===> ERROR: ', E.Message]);
			breakOnFailure;
		end;
	end;
end;

			end; {while (currMonth <= monthEnd) and (not endUnion)}
except // 2
	on E: Exception do begin
		if not isThreaded then begin
			writeAndWaitConst(['===> ERROR: ', E.Message]);
			breakOnFailure;
		end;
	end;
end;
try // 3
			if (currPartnershipStatus <> separated) and (ageDurationEvents.durations.durationFecundInMonths > ageDurationEvents.durations.durationAliveMan) then
			begin
				currPartnershipStatus := widow;
			end;
except // 3
	on E: Exception do begin
		writeAndWaitConst(['===> ERROR: ', E.Message]);
		breakOnFailure;
	end;
end;
try // 4
			{for debugging purposes only. We should never have (monthStop = kMaxAgeLifeInMonths) and (currMonth < monthEnd)}
			if checkFalse (chk_monthStopSet,
				(ageDurationEvents.monthStop = kMaxAgeLifeInMonths) and (currMonth < monthEnd),
				['month ', currMonth, ', end of union ', monthEnd]) then breakOnFailure;
			if (ageDurationEvents.monthStop = kMaxAgeLifeInMonths) and (currMonth < monthEnd ) then
				ageDurationEvents.monthStop := currMonth - 1;
except // 4
	on E: Exception do begin
		writeAndWaitConst(['===> ERROR: ', E.Message]);
		breakOnFailure;
	end;
end;
			
			{separation after the end of fecund life - TO BE DEBUGGED !!!}
			if ((currPartnershipStatus = firstUnion) or (currPartnershipStatus = secondUnions)) then
			begin
try // 5
				endUnion := false;
				monthEnd := kMaxAgeLifeInMonths;  {We could take into account the death of the spouse...}

				if ageDurationEvents.durations.durationAliveMan >= 0 then
					monthEnd := monthStart + ageDurationEvents.durations.durationAliveMan; {That's good??}
				if param_deathWoman then
					monthEnd := min (monthEnd, ageToLunarMonths ( ageDurationEvents.ages[le_death, woman] ));
except // 5
	on E: Exception do begin
		writeAndWaitConst(['===> ERROR: ', E.Message]);
		breakOnFailure;
	end;
end;
try // 6
				while (currMonth < monthEnd) and (not endUnion) do
				begin
				if pDemReg^.separationInfo.separationPossible and
					endBySeparation (randomGenerator, monthStart, currMonth, nbPregnanciesInCurrentUnion,
							pCurrChild, pDemReg^.separationInfo, pDemReg^.dp, unionStates) then
					begin
						paramSeparation (currMonth);
						ageDurationEvents.monthStop := min (currMonth, ageDurationEvents.monthStop);
						ageDurationEvents.monthStopIsStopping := false;
					end else
						Inc ( currMonth );
				end;
except // 6
	on E: Exception do begin
		writeAndWaitConst (['===> ERROR: exception in the separation loop of a union: ', E.Message]);
		breakOnFailure;
	end;
end;
			end;
			
			if ( ageDurationEvents.monthStop = kMaxAgeLifeInMonths ) then begin
				{If the recorded month that end the reproductive life is the maximum life,
				 we use the end of the union life instead}
				ageDurationEvents.monthStop := monthStart + ageDurationEvents.durations.durationUnionInMonths;
				if ageDurationEvents.durations.durationUnionInMonthsWithSeparation > 1 then
					ageDurationEvents.monthStop := min (ageDurationEvents.monthStop, monthStart + ageDurationEvents.durations.durationUnionInMonthsWithSeparation);
				ageDurationEvents.monthStopIsStopping := false;
			end;
			
			if nbChildren > 0 then
			begin
				// exclude children whose childbirth occurred 10 months or more after separation
				// or after mother's death
				while 	((ageDurationEvents.ages[le_endUnion, woman] <> kNotDefined) and (pCurrChild^.ageMotherAtChildbirth > ageDurationEvents.ages[le_endUnion, woman] + 9/12)) or
						((ageDurationEvents.ages[le_death, woman] <> kNotDefined) and (pCurrChild^.ageMotherAtChildbirth > ageDurationEvents.ages[le_death, woman])) do begin
					if pCurrChild^.LivingAtBirth then
						Dec (nbChildren);
					if pCurrChild^.previous <> nil then begin
						pPreviousChild := pCurrChild^.previous;
 						disposeChild (pCurrChild);
						pCurrChild := pPreviousChild;
					end else begin
						disposeChild (pCurrChild);
						break;
					end;
					if (nbChildren = 0) then break;
				end;
			end;


		end; {calcNbChildren}

	var
		currUnion: longint = 1;
		ageNextUnion: double;
		nbChildren: longint;
		indChild: DistribChildrenCalc;
		age: FecundAges;
		initAges: boolean = false;
		mem_param_currentUnionNumber, indUnion: longint;
		statusEndDummy: PartnershipStatusesType;
		label onExit;

	begin {calcCompleteFertilityWoman}
	
		mem_param_currentUnionNumber := param_currentUnionNumber;

		if param_newPartnershipLife then begin
			nbChildren := 0;
			disposeChild ( pChild );
		
			for age := kMinAgeFert to kMaxAgeFert do
				for indChild := 0 to kMaxNbChildrenCalc do
					ageChildren[age, indChild] := 0;
					
			initFecundLife (randomGenerator, fecundLife);
			unionStates.nbUnions := 0;
			currUnion := param_currentUnionNumber;
		end else begin
			nbChildren := numChildrenBornAlive (pChild);
			currUnion := param_currentUnionNumber;
			fecundLife.stopping := false;
		end;

		if g_GENPARAM.FIXED_FERTILITY.value then begin
			nbChildren := fixedNumChildren (
            		   	  	randomGenerator,
                            pDemReg,
							unionStates,
							ageChildren,
							pChild,
							fecundLife,
							objOutputFert,
							arrayPartners
						);
			InitPartnershipLife (
            	randomGenerator,
            	pDemReg,
                param_deathWoman,
                param_deathMan,
                unionStates.fecundLife,
                unionStates.Unions [param_currentUnionNumber - 1]);
			goto onExit;
		end;
				
		ageNextUnion := max (kMinAgeUnion, param_ageUnion);
		unionStates.Unions [currUnion - 1].ages[le_union, woman] := ageNextUnion;
//try // 1
		while (ageNextUnion <> kNotDefined) do
		begin

			unionStates.newUnion(initAges);
			initAges := true; // subsequent unions will need that...

			if unionStates.nbUnions = 1 then begin
				currPartnershipStatus := firstUnion;
			end
			else begin
				currPartnershipStatus := secondUnions;
				unionStates.Unions [currUnion - 1].ages[le_union, woman] := ageNextUnion;
				unionStates.Unions [currUnion - 1].ages[le_death, woman] := unionStates.Unions [currUnion - 2].ages[le_death, woman];
			end;
			if InitPartnershipLife (randomGenerator, pDemReg, param_deathWoman, param_deathMan, unionStates.fecundLife, unionStates.Unions [currUnion - 1]) then
			begin
				calcNbChildren (pDemReg, currUnion, unionStates.Unions [currUnion - 1], nbChildren, pChild);
				if repartnering_duration (randomGenerator, woman, unionStates.Unions [currUnion - 1], ageNextUnion, pDemReg^.pCurrUnionInfo, objOutputFert) then
					Inc ( currUnion )
				else
					ageNextUnion := kNotDefined;
			end else begin
				Dec (currUnion);
				Dec (unionStates.nbUnions);
				ageNextUnion := kNotDefined;
			end;

		end; {while (ageNextUnion <> kNotDefined)}

{except // 1
	on E: Exception do begin
		if not isThreaded then begin
			writeAndWaitConst(['===> ERROR: ', E.Message]);
			breakOnFailure;
		end;
	end;
end;}

	onExit:

		goBackToFirstChild ( pChild );
		
		finalPartnershipStatus (unionStates);
		
		unionStates.nbChildren := nbChildren;
		{if DEBUG then writeDebugInfo ( unionStates, pChild );}
					
		timeToConception ( unionStates, pChild, objOutputFert );

		calcCompleteFertilityWoman := nbChildren;

		{We verify ages at start and end of union and age at death are in correct sequences}
		for indUnion := mem_param_currentUnionNumber to unionStates.nbUnions do begin
			if checkFalse (chk_manUnionBeforeEnd,
				(unionStates.Unions [indUnion-1].ages[le_union, man] >
				unionStates.Unions [indUnion-1].ages[le_endUnion, man]) and
				(unionStates.Unions [indUnion-1].ages[le_endUnion, man] <> kNotDefined),
				['union ', indUnion]) then breakOnFailure;
			if checkFalse (chk_womanUnionBeforeEnd,
				(unionStates.Unions [indUnion-1].ages[le_union, woman] >
				unionStates.Unions [indUnion-1].ages[le_endUnion, woman]) and
				(unionStates.Unions [indUnion-1].ages[le_endUnion, woman] <> kNotDefined),
				['union ', indUnion]) then breakOnFailure;
			if param_deathWoman then begin
				if checkFalse (chk_womanUnionBeforeDeath,
					unionStates.Unions [indUnion-1].ages[le_union, woman] >
					unionStates.Unions [indUnion-1].ages[le_death, woman],
					['union ', indUnion]) then breakOnFailure;
				if checkFalse (chk_womanEndUnionBeforeDeath,
					unionStates.Unions [indUnion-1].ages[le_endUnion, woman] >
					unionStates.Unions [indUnion-1].ages[le_death, woman],
					['union ', indUnion]) then breakOnFailure;
			end;
			if param_deathMan then begin
				if checkFalse (chk_manUnionBeforeDeath,
					unionStates.Unions [indUnion-1].ages[le_union, man] >
					unionStates.Unions [indUnion-1].ages[le_death, man],
					['union ', indUnion]) then breakOnFailure;
				if checkFalse (chk_manEndUnionBeforeDeath,
					unionStates.Unions [indUnion-1].ages[le_endUnion, man] >
					unionStates.Unions [indUnion-1].ages[le_death, man],
					['union ', indUnion]) then breakOnFailure;
			end;
			{the age of the woman at the end of the union, for the check made at the end of
			 the run. The test of a union with no end is not repeated here.}
			recordEndOfUnion (ageWomenEndUnion (unionStates.Unions [indUnion-1].ages, statusEndDummy, false));
		end;

	end; {calcCompleteFertilityWoman}


	procedure computeDFprobAgr (pDemReg: pStructDemographicRegimeSettings);

		var
			i, i_1: longint;
			partnershipStatus: PartnershipStatusesType;

	begin
		
		for i := kMaxNbChildren - 1 downto 0 do
		begin
			for partnershipStatus := neverInUnion to any do
			begin
				pDemReg^.completeFertility[i, partnershipStatus] := pDemReg^.completeFertility[i, partnershipStatus] + pDemReg^.completeFertility[i + 1, partnershipStatus];
			end;
		end;
		
		// include women who never entered a union
		pDemReg^.completeFertility[0, any] := pDemReg^.lp[nWomenPar].value;
		
		pDemReg^.parityProgressionRatio[0, firstUnion] := pDemReg^.completeFertility[0, firstUnion] / pDemReg^.lp[nWomenPar].value;
		pDemReg^.parityProgressionRatio[0, everInUnion] := pDemReg^.completeFertility[0, everInUnion] / pDemReg^.lp[nWomenPar].value;
		pDemReg^.parityProgressionRatio[0, any] := pDemReg^.completeFertility[0, any] / pDemReg^.lp[nWomenPar].value;

		for i := 1 to (kMaxNbChildren - 1) do
		begin
			i_1 := i - 1;
			if ( pDemReg^.completeFertility[i_1, firstUnion] > 0 ) then begin
				pDemReg^.parityProgressionRatio[i, firstUnion] := pDemReg^.completeFertility[i, firstUnion] / pDemReg^.completeFertility[i_1, firstUnion];
			end else begin
				pDemReg^.parityProgressionRatio[i, firstUnion] := 0;
			end;
			if ( pDemReg^.completeFertility[i_1, everInUnion] > 0 ) then begin
				pDemReg^.parityProgressionRatio[i, everInUnion] := pDemReg^.completeFertility[i, everInUnion] / pDemReg^.completeFertility[i_1, everInUnion];
			end else begin
				pDemReg^.parityProgressionRatio[i, everInUnion] := 0;
			end;
			if ( pDemReg^.completeFertility[i_1, any] > 0 ) then begin
				pDemReg^.parityProgressionRatio[i, any] := pDemReg^.completeFertility[i, any] / pDemReg^.completeFertility[i_1, any];
			end else begin
				pDemReg^.parityProgressionRatio[i, any] := 0;
			end;
		end;

		for i := 0 to kMaxNbChildrenCalc - 1 do begin
			pDemReg^.aPrioriPPR_result.value[i] := pDemReg^.parityProgressionRatio[i+1, everInUnion];
		end;
		// smooth values...
		for i := kMaxNbChildrenCalc to kMaxNbChildren do begin
			pDemReg^.aPrioriPPR_result.value[i] := pDemReg^.aPrioriPPR_result.value[i-1];
		end;
		
	end;

	procedure writeDFprogRatio (pDemReg: pStructDemographicRegimeSettings);

		var
			i, i_1: longint;
			partnershipStatus: PartnershipStatusesType;
			nbWomen: array [PartnershipStatusesType] of longint;
			nbChildren: array [PartnershipStatusesType] of longint;
			
			DF_apriori_total, DF_apriori: double;

	begin
		DF_apriori := compute_aprioriDF(pDemReg);
		DF_apriori_total := DF_apriori * pDemReg^.pCurrUnionInfo^.unionParam [woman, freqFinUnion];
		
		for partnershipStatus := neverInUnion to any do
		begin
			nbWomen [partnershipStatus] := 0;
			nbChildren [partnershipStatus] := 0;
		end;
		
		{Cohort Total Fertility by order and union status}
		if writeResults (res_fert_TotFert) then
		begin
			aWriteLn(gOutFileFec, ['### Cohort total fertility (option ' + g_GENPARAM.outputs_opt[res_fert_TotFert].name + ')']);
			aWriteLn(gOutFileFec, ['order', tab, 'firstUnion', tab, 'ever in union']);
			for i := 0 to kMaxNbChildren do
			begin
				for partnershipStatus := neverInUnion to any do
				begin
					nbWomen [partnershipStatus] := nbWomen [partnershipStatus] + pDemReg^.completeFertility[i, partnershipStatus];
					nbChildren [partnershipStatus] := nbChildren  [partnershipStatus] + pDemReg^.completeFertility[i, partnershipStatus] * i;
				end;
				aWriteLn(gOutFileFec, [i, tab, pDemReg^.completeFertility[i, firstUnion], tab, pDemReg^.completeFertility[i, everInUnion]]);
			end;

			aWriteLn(gOutFileFec, [nbWomen [firstUnion], tab, 'women, DF still in union at age 50: ', tab, nbChildren [firstUnion] / nbWomen [firstUnion]]);
			aWrite(gOutFileFec, [nbWomen [everInUnion], tab, 'women, DF ever in union: ', tab, nbChildren [everInUnion] / nbWomen [any]]);
			aWriteLn(gOutFileFec, [tab, 'à priori', tab, DF_apriori] );
			aWrite(gOutFileFec, [pDemReg^.lp[nWomenPar].value, tab, 'women, DF tot: ', tab, nbChildren [any] / pDemReg^.lp[nWomenPar].value]);
			aWriteLn(gOutFileFec, [tab, 'à priori', tab, DF_apriori_total] );
		
		end;
		
		if writeResults (res_fert_fertility_unionStatus) then
		begin
			aWriteLn(gOutFileFec, ['### Total Fertility by parity and union status (option ' + g_GENPARAM.outputs_opt[res_fert_fertility_unionStatus].name + ')']);
			aWrite(gOutFileFec, ['parity']);
			for partnershipStatus := neverInUnion to any do
				aWrite(gOutFileFec, [tab, PartnershipStatusToStr (partnershipStatus)] );
			aWriteLn(gOutFileFec, ['']);
			
			for i := 0 to kMaxNbChildren do
			begin
				aWrite(gOutFileFec, [i]);
				for partnershipStatus := neverInUnion to any do
				begin
					aWrite(gOutFileFec, [tab, pDemReg^.completeFertility[i, partnershipStatus]])
				end;
				aWriteLn(gOutFileFec, ['']);
			end;
		end;
		
		if writeResults (res_fert_PPRs) then
		begin
			aWriteLn(gOutFileFec, ['### Parity Progression Ratios by union status (option ' + g_GENPARAM.outputs_opt[res_fert_PPRs].name + ')']);
			aWriteLn(gOutFilePPR, ['parity progression ratio', tab, 'firstUnion', tab , 'ever in union', tab, 'all']);
			aWriteLn(gOutFilePPR, ['prop. in state ', tab, pDemReg^.parityProgressionRatio[0, firstUnion], tab, pDemReg^.parityProgressionRatio[0, everInUnion], tab, pDemReg^.parityProgressionRatio[0, any]]);

			for i := 1 to (kMaxNbChildrenCalc - 1) do
			begin
				i_1 := i - 1;
				if pDemReg^.completeFertility[i - 1, firstUnion] > 0 then
				begin
					aWriteLn(gOutFilePPR, [i_1, '->', i, tab, pDemReg^.parityProgressionRatio[i, firstUnion], tab, pDemReg^.parityProgressionRatio[i, everInUnion], tab, pDemReg^.parityProgressionRatio[i, any]]);
				end else
				begin
					aWriteLn(gOutFilePPR, [i_1, '->', i, tab, 0.0, tab, 0.0, tab, 0.0]);
				end;
			end;
		
			aWriteLn(gOutFilePPR, [longint(kMaxNbChildrenCalc - 1), '+ ->', kMaxNbChildrenCalc, '+', tab, pDemReg^.parityProgressionRatio[kMaxNbChildrenCalc, firstUnion], tab, pDemReg^.parityProgressionRatio[kMaxNbChildrenCalc, everInUnion], tab, pDemReg^.parityProgressionRatio[kMaxNbChildrenCalc, any]]);
		end;
	end;

	function strDurType ( durType: durationEventType ): string;
	begin
		if durType = eventLiveBirth then
			strDurType := 'birth'
		else if durType = eventEndUnion then
			strDurType := 'endM'
		else if durType = totalEvents then
			strDurType := 'total';
	end;
	
	procedure write_no_fecundation (objOutputFert: TOutputFertility);
	var
		durType: durationEventType;
		i: integer;
		nParity: integer;
		ageFec: FecundAges;
				
	begin
		aWriteLn(gOutFileFec, ['### Time to conception: total (option ' + g_GENPARAM.outputs_opt[res_fert_no_fecundation].name + ')']);
		aWrite(gOutFileFec, ['event', tab, 'parity', tab]);
		for i := 0 to high(durationValues) do begin
			aWrite(gOutFileFec, [i, tab]);
		end;
		aWriteLn(gOutFileFec, ['']);
		for durType := low (durationEventType) to high (durationEventType) do begin
			for nParity := 0 to kMaxNbChildrenCalc do begin
				aWrite(gOutFileFec, [strDurType (durType), tab]);
				aWrite(gOutFileFec, [nParity, tab]);
				for i := 0 to high(durationValues) do begin
					aWrite(gOutFileFec, [objOutputFert.noFecundation [nParity].number_tot[i, durType], tab]);
				end;
				aWriteLn(gOutFileFec, ['']);
			end;
		end;
	
		aWriteLn(gOutFileFec, ['Time to conception: by age at duration 0']);
		aWrite(gOutFileFec, ['event', tab, 'parity', tab, 'age', tab]);
		for i := 0 to high(durationValues) do begin
			aWrite(gOutFileFec, [i, tab]);
		end;
		aWriteLn(gOutFileFec, ['']);
		for durType := low (durationEventType) to high (durationEventType) do begin
			for nParity := 0 to kMaxNbChildrenCalc do begin
				for ageFec := kMinAgeFert to kMaxAgeFert do begin
				aWrite(gOutFileFec, [strDurType (durType), tab]);
				aWrite(gOutFileFec, [nParity, tab]);
				aWrite(gOutFileFec, [ageFec, tab]);
				for i := 0 to high(durationValues) do begin
					aWrite(gOutFileFec, [objOutputFert.noFecundation [nParity].numbers[ageFec, i, durType], tab]);
				end;
				aWriteLn(gOutFileFec, ['']);
				end;
			end;
		end;
	end;
	
	const
		kSurveySeed = 271828;	{the seed of the interview ages when the random sequence is fixed}
	var
		gSurveyRandom: TRandomNumberGenerator = nil;

	procedure resetSurveyRandom;
	begin
		if (gSurveyRandom <> nil) then begin
			gSurveyRandom.Destroy;
			gSurveyRandom := nil;
		end;
	end;

	procedure write_INDIVIDUAL_INFO (pDemReg: pStructDemographicRegimeSettings;
	idWoman: longint;
	unionStates: TUnionsType;
	var pFirstChild: pInfoChildType);
	{This procedure write the union and reproductive history for one woman. It writes the file header for the woman with idWoman = 1}
	var
		sep: char = comma;
		unionStates_copy: TUnionsType;
		ageSurvey: double;
		
		procedure writeHeader();
		var
			i: longint;
		begin
			if RP.wKey then bWrite (gOutFileIndivFec, ['nKey', sep]);
			bWrite(gOutFileIndivFec, ['id', sep, 'cohort', sep, 'nUnion', sep, 'nTotBirths', sep, 'nAbortions', sep, 'status50', sep, 'ageSterility']);
			if g_GENPARAM.OUTPUT_FERT_SURVEY.value then bWrite(gOutFileIndivFec, [sep, 'ageSurvey']);
			if g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED.value then begin
				bWrite(gOutFileIndivFec, [sep, 'relFecundability']);
				for i := kMinAgeFert to kMaxAgeFert do
					bWrite(gOutFileIndivFec, [sep, 'F', i]);
			end;
			for i := 1 to g_GENPARAM.outputs_fmt[res_numUnion].value do
				bWrite (gOutFileIndivFec, [sep, 'ageUnionWoman', i, sep, 'ageUnionMan', i, sep, 'ageSepWoman', i, sep, 'ageSepMan', i, sep,
						'ageDeathWoman', i, sep, 'ageDeathMan', i, sep, 'nBirths', i]);
			for i := 1 to g_GENPARAM.outputs_fmt[res_numBirths].value do begin
				bWrite (gOutFileIndivFec, [sep, 'ageMother', i, sep, 'sex', i, sep, 'order', i, sep, 'nUnion', i]);
				if g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED.value then
					bWrite (gOutFileIndivFec,
							[sep, 'ageFather', i,
							sep, 'durationUnion', i,
							sep, 'monthStartInterval', i,
							sep, 'monthNewOvulation', i,
							sep, 'monthEndPregnancy', i,
							sep, 'monthFecundation', i]);
			end;
			cWriteLn(gOutFileIndivFec);
		end;

		procedure writeInfo(unionStates: TUnionsType);
		var
			i: longint;
			a, aF: double;
			s, l, n, r, dU, mS, mN, mE, mF: longint;
			nChildrenAlive: longint = 0;
			nAbortions: longint = 0;
			pCurrChild: pInfoChildType;

			procedure valuesNotDefined;
			begin
				a := kNotDefined;
				aF := kNotDefined;
				s := kNotDefined;
				l := kNotDefined;
				n := kNotDefined;
				r := kNotDefined;
				dU := kNotDefined;
				mS := kNotDefined;
				mN := kNotDefined;
				mE := kNotDefined;
				mF := kNotDefined;
			end;
						
		begin
			pCurrChild := pFirstChild;
			while pCurrChild <> nil do begin
				if pCurrChild^.livingAtBirth then
					Inc ( nChildrenAlive )
				else
					Inc ( nAbortions );
				pCurrChild := pCurrChild^.next;
			end;
			if checkFalse (chk_childrenCounted, unionStates_copy.nbChildren <> nChildrenAlive,
				['woman ', idWoman, ', counted ', unionStates_copy.nbChildren, ', in the list ', nChildrenAlive]) then breakOnFailure;
				
			if RP.wKey then
				bWrite (gOutFileIndivFec, [RP.key, sep]);
			bWrite(gOutFileIndivFec, [idWoman, sep, pDemReg^.yearOfBirth.value, sep, unionStates_copy.nbUnions, sep, unionStates_copy.nbChildren, sep, nAbortions, sep,
					unionStates_copy.partnershipStatusAt50, sep, doubleToMinString (unionStates_copy.fecundLife.ageSterile)]);
			if g_GENPARAM.OUTPUT_FERT_SURVEY.value then bWrite(gOutFileIndivFec, [sep, doubleToMinString (ageSurvey)]);
			if g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED.value then begin
				bWrite(gOutFileIndivFec, [sep, doubleToMinString (unionStates_copy.fecundLife.relativeFecundabilityLevel)]);
				for i := kMinAgeFert to kMaxAgeFert do
					if g_GENPARAM.OUTPUT_FERT_SURVEY.value and (i > ageSurvey) then
						bWrite(gOutFileIndivFec, [sep, kNotDefined])	{an age not reached at the interview}
					else
						bWrite(gOutFileIndivFec, [sep, doubleToMinString (unionStates_copy.fecundLife.levelFecundabilityAge[i])]);
			end;

			for i := 1 to g_GENPARAM.outputs_fmt[res_numUnion].value do
				if (i <= unionStates_copy.nbUnions) then
					bWrite (gOutFileIndivFec,
							[sep, doubleToMinString (unionStates_copy.Unions [i - 1].ages[le_union, woman]),
							sep, doubleToMinString (unionStates_copy.Unions [i - 1].ages[le_union, man]),
							sep, doubleToMinString (unionStates_copy.Unions [i - 1].ages[le_endUnion, woman]),
							sep, doubleToMinString (unionStates_copy.Unions [i - 1].ages[le_endUnion, man]),
							sep, doubleToMinString (unionStates_copy.Unions [i - 1].ages[le_death, woman]),
							sep, doubleToMinString (unionStates_copy.Unions [i - 1].ages[le_death, man]),
							sep, unionStates_copy.Unions [i - 1].nBirths]
							)
				else
					bWrite (gOutFileIndivFec,
							[sep, kNotDefined,
							sep, kNotDefined,
							sep, kNotDefined,
							sep, kNotDefined,
							sep, kNotDefined,
							sep, kNotDefined,
							sep, kNotDefined]
							);

			pCurrChild := pFirstChild;
			for i := 1 to g_GENPARAM.outputs_fmt[res_numBirths].value do begin
				{with the losses left out, they are passed over before the slot is filled. Before, a
				 loss took a slot and was then skipped, so with one loss before two live births and two
				 slots the second live birth was missing although it existed.}
				if g_GENPARAM.OUTPUT_EXCLUDE_ABORTION.value then
					while (pCurrChild <> nil) and (not pCurrChild^.livingAtBirth) do
						pCurrChild := pCurrChild^.next;
				if (pCurrChild <> nil) then begin
					a := pCurrChild^.ageMotherAtChildbirth;
					aF := pCurrChild^.ageFatherAtChildbirth;
					s := pCurrChild^.sex;
					if pCurrChild^.livingAtBirth then begin
						l := 1;
						n := pCurrChild^.birthOrder;
					end else begin
						l := 0;
						n := 0;
					end;
					r := pCurrChild^.motherUnionNumber;
					dU := pCurrChild^.durationUnion;
					mS := pCurrChild^.monthStartInterval;
					mN := pCurrChild^.monthNewOvulation;
					mE := pCurrChild^.monthEndPregnancy;
					mF := pCurrChild^.monthFecundation;
					pCurrChild := pCurrChild^.next;
				end else begin
					valuesNotDefined;
				end;
					bWrite (gOutFileIndivFec, [sep, doubleToMinString (a), sep, s, sep, n, sep, r]);
					if g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO_EXTENDED.value then begin
						bWrite (gOutFileIndivFec, [sep, doubleToMinString (aF), sep, dU, sep, mS, sep, mN, sep, mE, sep, mF]);
					end;
			end;
			cWriteLn(gOutFileIndivFec);
		end;

		procedure truncateAt (ageTruncate: double; unionStates: TUnionsType);
		{everything written for a woman of the survey file is
		 what an interview at ageTruncate would learn. Before, the live births and unions after the
		 interview were removed, but the losses after it stayed, the births of each union and the
		 status were those of the whole life, and a union still going on kept the later death of the
		 partner. It works on the copy of the history made for this file and on the list of children
		 given to the writer, which is disposed of just after it.}
		var
			pCurrChild: pInfoChildType;
			i, nUnions_truncate, nChildren_truncate: longint;
			ageEnd, partnerOnHerScale: double;
			statusEnd: PartnershipStatusesType;
		begin
			{the unions begun by the interview}
			nUnions_truncate := 0;
			for i := 1 to unionStates.nbUnions do begin
				if (unionStates.Unions[i-1].ages[le_union, woman] > ageTruncate) then break;
				nUnions_truncate := i;
			end;
			{in those unions, what happens after the interview is not known yet: the separation, her
			 death, and the death of the partner, which is on his age scale}
			for i := 1 to nUnions_truncate do
				with unionStates.Unions[i-1] do begin
					if (ages[le_endUnion, woman] > ageTruncate) then begin
						ages[le_endUnion, woman] := kNotDefined;
						ages[le_endUnion, man] := kNotDefined;
					end;
					if (ages[le_death, woman] > ageTruncate) then
						ages[le_death, woman] := kNotDefined;
					if (ages[le_death, man] <> kNotDefined) and (ages[le_union, man] <> kNotDefined) then begin
						partnerOnHerScale := ages[le_death, man] + ages[le_union, woman] - ages[le_union, man];
						if (partnerOnHerScale > ageTruncate) then
							ages[le_death, man] := kNotDefined;
					end;
				end;
			unionStates.nbUnions := nUnions_truncate;
			{the status at the interview (written in the column status50), from the last union begun}
			if (nUnions_truncate = 0) then
				unionStates.partnershipStatusAt50 := neverInUnion
			else begin
				ageEnd := ageWomenEndUnion (unionStates.Unions[nUnions_truncate - 1].ages, statusEnd);
				if (ageEnd <> kNotDefined) and (statusEnd in [widow, separated]) then
					unionStates.partnershipStatusAt50 := statusEnd
				else if (nUnions_truncate = 1) then
					unionStates.partnershipStatusAt50 := firstUnion
				else
					unionStates.partnershipStatusAt50 := secondUnions;
			end;
			{the pregnancies ended by the interview, losses included; one still going on is not known.
			 The return of ovulation after a birth can come after the interview.}
			pCurrChild := pFirstChild;
			while (pCurrChild <> nil) do begin
				if (pCurrChild^.ageMotherAtChildbirth > ageTruncate) then begin
					if (pCurrChild = pFirstChild) then pFirstChild := nil;
					disposeChild (pCurrChild);	{this one and the ones after it}
					break;
				end;
				if (pCurrChild^.monthNewOvulation > ageToLunarMonths (ageTruncate)) then
					pCurrChild^.monthNewOvulation := kNotDefined;
				pCurrChild := pCurrChild^.next;
			end;
			{the live births, in all and in each union, counted again on what is left}
			for i := 0 to nUnions_truncate - 1 do
				unionStates.Unions[i].nBirths := 0;
			nChildren_truncate := 0;
			pCurrChild := pFirstChild;
			while (pCurrChild <> nil) do begin
				if pCurrChild^.livingAtBirth then begin
					Inc (nChildren_truncate);
					i := pCurrChild^.motherUnionNumber;
					if (i >= 1) and (i <= nUnions_truncate) then
						Inc (unionStates.Unions[i-1].nBirths);
				end;
				pCurrChild := pCurrChild^.next;
			end;
			unionStates.nbChildren := nChildren_truncate;
			{the age at permanent sterility is known only once reached}
			if (unionStates.fecundLife.ageSterile > ageTruncate) then
				unionStates.fecundLife.ageSterile := kNotDefined;
		end;
			
	begin {write_INDIVIDUAL_INFO}
		if idWoman = 1 then begin
			if openFileOut(g_FileName.value + '_INDIVIDUAL_FERTILITY_INFO.CSV', 'INDIVIDUAL_FERTILITY_INFO', gOutFileIndivFec, kAsyncFalse) then
				writeHeader()
			else begin
				raise EKinFertStop.Create ('the individual fertility file ' + g_FileName.value +
						'_INDIVIDUAL_FERTILITY_INFO.CSV could not be created');
			end;
		end;
		if gOutFileIndivFec = nil then exit;

		// we make a copy of unionStates object in case we modify its data
		// especially useful in case of creating a fertility survey	
		unionStates.copyMe(unionStates_copy);
		if g_GENPARAM.OUTPUT_FERT_SURVEY.value then begin
			if (gSurveyRandom = nil) then begin
				gSurveyRandom := TRandomNumberGenerator.Create (false);
				if g_GENPARAM.INIT_RANDOM_NUMBERS.value then
					gSurveyRandom.initWithSeed (kSurveySeed)
				else
					gSurveyRandom.initRandomized ();
			end;
			ageSurvey := gSurveyRandom.alea(
				g_GENPARAM.outputs_fmt[res_fertSurvey_ageMin].value,
				g_GENPARAM.outputs_fmt[res_fertSurvey_ageMax].value - 0.0000000001);
			truncateAt (ageSurvey, unionStates_copy);
		end;

		writeInfo(unionStates_copy);

		unionStates_copy.destroy();

	end; {write_INDIVIDUAL_INFO}

	procedure incrementIntervConc (unionStates: TUnionsType; pChild: pInfoChildType; var intervals_between_conceptions: array3doubletype);
	var
		monthPrev, monthNext, duration, child: longint;
	begin
		if unionStates.nbUnions = 0 then exit;
		monthPrev := ageToLunarMonths ( unionStates.Unions [0].ages[le_union, woman] );
		{A pregnancy loss is a record of birth order 0 in the list,
		 and the loop stopped at the first one: every later interval of the woman was lost, so the
		 table described the women without a loss better than the others. The table counts the
		 intervals between the conceptions of live births, as its index (the live birth order)
		 implies, so a loss is passed over and the time it took stays inside the interval that ends
		 with the next live birth (confirmed 16 November 2026).}
		while ( pChild <> nil ) and ( pChild^.motherUnionNumber = 1 ) do begin
			if ( pChild^.birthOrder <= 0 ) then begin
				pChild := pChild^.next;
				continue;
			end;
			monthNext := ageToLunarMonths ( pChild^.ageMotherAtChildbirth ) - kLivingBirth_durationPregnancyInMonths;
			child := pChild^.birthOrder;
			child := min (kMaxNbChildrenCalc, child); 
			duration := min (kMaxDurationIntervalsInMonth, monthNext-monthPrev);
			if checkFalse (chk_conceptionInterval, duration < -2, ['interval ', duration]) then breakOnFailure;
			if duration >= 0 then begin
				intervals_between_conceptions [g_nRuns-1, child-1, kMaxDurationIntervalsInMonth+1] :=
					intervals_between_conceptions [g_nRuns-1, child-1, kMaxDurationIntervalsInMonth+1] + 1;
				intervals_between_conceptions [g_nRuns-1, child-1, duration] :=
					intervals_between_conceptions [g_nRuns-1, child-1, duration] + 1;
			end;
			monthPrev := monthNext;
			pChild := pChild^.next;
		end;
	end;

	procedure incrementPopWomen_Children (unionStates: TUnionsType; ageChildren: TabCompFertAge; var popWomen : WomenPopType; var TotalAgeChildren: TabCompFertAgeStates);
	var
		ageWomen: longint;
		ageUnion, ageEndUnion: double;
		nUnion: longint;
		currentStatus, statutEndUnion: PartnershipStatusesType;
		
		procedure increments (ageWomen: FecundAges; currentStatus: PartnershipStatusesType);
		var
			i : longint;
		begin
			Inc ( popWomen[ageWomen, any] );
			Inc ( popWomen[ageWomen, currentStatus] );
			if currentStatus in [firstUnion, secondUnions, separated, widow] then
				Inc ( popWomen[ageWomen, everInUnion] );

			for i := 0 to kMaxNbChildrenCalc do begin
				TotalAgeChildren[ageWomen, i, any, endedAge50] :=
					TotalAgeChildren[ageWomen, i, any, endedAge50] + ageChildren[ageWomen, i];
				TotalAgeChildren[ageWomen, i, unionStates.partnershipStatusAt50, endedAge50] :=
					TotalAgeChildren[ageWomen, i, unionStates.partnershipStatusAt50, endedAge50] + ageChildren[ageWomen, i];
				if unionStates.partnershipStatusAt50 in [firstUnion, secondUnions, widow, separated] then
					TotalAgeChildren[ageWomen, i, everInUnion, endedAge50] :=
						TotalAgeChildren[ageWomen, i, everInUnion, endedAge50] + ageChildren[ageWomen, i];

				TotalAgeChildren[ageWomen, i, any, ongoing] :=
					TotalAgeChildren[ageWomen, i, any, ongoing] + ageChildren[ageWomen, i];
				TotalAgeChildren[ageWomen, i, currentStatus, ongoing] :=
					TotalAgeChildren[ageWomen, i, currentStatus, ongoing] + ageChildren[ageWomen, i];
				if currentStatus in [firstUnion, secondUnions, widow, separated] then
					TotalAgeChildren[ageWomen, i, everInUnion, ongoing] :=
						TotalAgeChildren[ageWomen, i, everInUnion, ongoing] + ageChildren[ageWomen, i];
			end;
		end;

	begin
		currentStatus := neverInUnion;
		nUnion := 0;
		if unionStates.nbUnions > nUnion then begin
			Inc ( nUnion );
			ageUnion := unionStates.Unions [nUnion - 1].ages[le_union, woman];
			ageEndUnion := ageWomenEndUnion (unionStates.Unions [nUnion - 1].ages, statutEndUnion);
		end else begin
			ageUnion := kNotDefined; {no union}
			ageEndUnion := kNotDefined;
		end;
		ageWomen := kMinAgeFert;
		while ageWomen <= kMaxAgeFert do begin
			if (ageWomen < trunc(ageUnion)) or (ageUnion < 0) then begin
				increments (ageWomen, currentStatus);
				Inc ( ageWomen );
			end else if (ageWomen >= trunc(ageUnion)) and (ageWomen < trunc(ageEndUnion)) then begin
				if nUnion = 1 then
					currentStatus := firstUnion
				else
					currentStatus := secondUnions;
				increments (ageWomen, currentStatus);
				Inc ( ageWomen );
			end else if ageWomen >= trunc(ageEndUnion) then begin
			{We do it that way because we can have the end of one union and the start of the following one in the same year}
				currentStatus := statutEndUnion;
				if unionStates.nbUnions > nUnion then begin
					Inc ( nUnion );
					ageUnion := unionStates.Unions [nUnion - 1].ages[le_union, woman];
					ageEndUnion := ageWomenEndUnion (unionStates.Unions [nUnion - 1].ages, statutEndUnion);
				end else begin
					ageUnion := kNotDefined; {no further union}
					ageEndUnion := kNotDefined;
				end;
			end;
		end;
	end;

	procedure incrementFertDuration (
					unionStates: TUnionsType;
					pChild: pInfoChildType; 
					objOutputFert: TOutputFertility);
	var
		ageUnion, ageEndUnion: longint;
		nUnion, nUnionMin: longint;
		duration, durationMin, nDuration: longint;
		nbChildren: longint;
		statutEndUnion: PartnershipStatusesType;
	begin
		if objOutputFert = nil then exit; // only for FERTILITY results
		nUnion := 0;
		while (nUnion < unionStates.nbUnions) do begin
			Inc ( nUnion );
			nUnionMin := min (2, nUnion);
			ageUnion := trunc (unionStates.Unions [nUnion - 1].ages[le_union, woman]);
			ageEndUnion := trunc (ageWomenEndUnion (unionStates.Unions [nUnion - 1].ages, statutEndUnion)) + 1; {you can have a child up to a year after the end of the union}
			nDuration := ageEndUnion - ageUnion;
			for duration := 0 to nDuration do begin
				durationMin := min (kMaxShownDurationUnion, duration);
				Inc ( objOutputFert.pWomanDuration^ [ageUnion, durationMin, 0] );
				Inc ( objOutputFert.pWomanDuration^ [ageUnion, durationMin, nUnionMin] );
				Inc ( objOutputFert.pWomanDuration^ [kMaxAgeUnion+1, durationMin, 0] );
				Inc ( objOutputFert.pWomanDuration^ [kMaxAgeUnion+1, durationMin, nUnionMin] );
			end;
		end;
		nbChildren := 0;
		while nbChildren < unionStates.nbChildren do begin
			Inc ( nbChildren );
			nUnion := pChild^.motherUnionNumber;
			nUnionMin := min (2, nUnion);
			ageUnion := trunc (unionStates.Unions [nUnion - 1].ages[le_union, woman]);
			ageEndUnion := trunc (ageWomenEndUnion (unionStates.Unions [nUnion - 1].ages, statutEndUnion)) + 1; {you can have a child up to a year after the end of the union}
			duration := trunc (pChild^.ageMotherAtChildbirth - unionStates.Unions [nUnion - 1].ages[le_union, woman]);
			if checkFalse (chk_birthWithinUnion, duration > ageEndUnion - ageUnion + 1,
				['union at ', ageUnion, ', ended at ', ageEndUnion, ', birth after ', duration]) then breakOnFailure;
			durationMin := min (kMaxShownDurationUnion, duration);
			Inc ( objOutputFert.pBirthDuration^ [ageUnion, durationMin, 0] );
			Inc ( objOutputFert.pBirthDuration^ [ageUnion, durationMin, nUnionMin] );
			Inc ( objOutputFert.pBirthDuration^ [kMaxAgeUnion+1, durationMin, 0] );
			Inc ( objOutputFert.pBirthDuration^ [kMaxAgeUnion+1, durationMin, nUnionMin] );
			pChild := pChild^.next;
		end;
	end;

	procedure writePartnershipStatusTable(f: TFileType; computeGenFert_WomenPop: WomenPopType; forceFile: boolean = false);
	var
		age: FecundAges;
		status: PartnershipStatusesType;
	begin
		aWriteLn (f, ['### Female population by civil status and age' + ' (option ' + g_GENPARAM.outputs_opt[res_fert_dump_UnionStates].name + ')'], forceFile);
		aWriteLn (f, ['age', tab, 'neverInUnion', tab, 'firstUnion', tab, 'secondUnions', tab, 'widow', tab, 'separated', tab, 'ever in union', tab, 'any'], forceFile);
		for age:=kMinAgeFert to kMaxAgeFert do begin
			aWrite (f, [age], forceFile);
			for status := neverInUnion to any do
				aWrite (f, [tab, computeGenFert_WomenPop[age, status]], forceFile);
			aWriteLn(f, [], forceFile);
		end;
	end;

type
	pComputeGenFertDataGroup = ^computeGenFertDataGroup;
	computeGenFertDataGroup = record
		WomenPop: WomenPopType;
		childrenAge: TabCompFertAge;
		childrenAgeTot: TabCompFertAgeStates;
		
		{destinyUnion: destinyUnionType;} {obsolete}
		varianceCompFert: double;
		durationSinceLastEvent: DurationSincePreviousEventType;			
		finalParity: FinalParityType; {we count the number of women who reach parity and the number who go on to the next parity, according to their age}

		{Results}
		propFinalSeparation: double;
		{the number of first unions propFinalSeparation is computed from, for the sampling error the
		 search of the separation risk accepts (goodValueSep)}
		nFirstUnions: double;
	end;

	procedure compute_fecGen_tables (
					pDemReg: pStructDemographicRegimeSettings;
					pData: pComputeGenFertDataGroup;
					objUnionTable: TUnionTable);
	var
		i: longint;
		ageWomen: FecundAges;
		partnershipStatus: PartnershipStatusesType;
		unionGenState: UnionGenStatesType;
	
	begin
		
		for i := 0 to kMaxNbChildrenCalc do
		begin
			for partnershipStatus := neverInUnion to any do
				for unionGenState := ongoing to endedAge50 do begin
					pDemReg^.ageChildbearing [i, partnershipStatus, unionGenState] := 0.0;
					pDemReg^.df [i, partnershipStatus, unionGenState] := 0
				end;
		end;
	
		{Fertility by age}
		for ageWomen := kMinAgeFert to kMaxAgeFert do
		begin
			for i := 0 to kMaxNbChildrenCalc do
				for partnershipStatus := neverInUnion to any do begin
					if ( pData^.WomenPop[ageWomen, partnershipStatus] > 0 ) then begin
						objUnionTable.pGenFert^[i, partnershipStatus, ongoing, ageWomen] :=
						pData^.childrenAgeTot[ageWomen, i, partnershipStatus, ongoing] / pData^.WomenPop[ageWomen, partnershipStatus];
					end else begin
						objUnionTable.pGenFert^[i, partnershipStatus, ongoing, ageWomen] := 0;
					end;

					pDemReg^.ageChildbearing [i, partnershipStatus, ongoing] := pDemReg^.ageChildbearing [i, partnershipStatus, ongoing] + (ageWomen + 0.5) * objUnionTable.pGenFert^[i, partnershipStatus, ongoing, ageWomen];
					pDemReg^.df [i, partnershipStatus, ongoing] := pDemReg^.df [i, partnershipStatus, ongoing] + objUnionTable.pGenFert^[i, partnershipStatus, ongoing, ageWomen];

					if ( pData^.WomenPop[50, partnershipStatus] > 0 ) then begin
						objUnionTable.pGenFert^[i, partnershipStatus, endedAge50, ageWomen] := pData^.childrenAgeTot[ageWomen, i, partnershipStatus, endedAge50] / pData^.WomenPop[50, partnershipStatus];
					end else begin
						objUnionTable.pGenFert^[i, partnershipStatus, endedAge50, ageWomen] := 0;
					end;
					pDemReg^.ageChildbearing [i, partnershipStatus, endedAge50] := pDemReg^.ageChildbearing [i, partnershipStatus, endedAge50] + (ageWomen + 0.5) * objUnionTable.pGenFert^[i, partnershipStatus, endedAge50, ageWomen];
					pDemReg^.df [i, partnershipStatus, endedAge50] := pDemReg^.df [i, partnershipStatus, endedAge50] + objUnionTable.pGenFert^[i, partnershipStatus, endedAge50, ageWomen];
				end;
		end;
									
		computeDFprobAgr(pDemReg);
		
	end;

	procedure write_fecGen_tables (
					pDemReg: pStructDemographicRegimeSettings;
					objUnionTable: TUnionTable;
					objOutputFert: TOutputFertility;
					pData: pComputeGenFertDataGroup);
	const
		kNumIntervals = 5;
	var
		age, ageUnion, nUnion: longint;
		duration, durationUnion: longint;
		child: longint;
		numRepartnering: longint;
		propRepartnering: double;
		ageQ: ageQuinq;
		i, i_1, j: longint;
		ageWomen: FecundAges;

	begin
		if writeResults (res_fert_dump_UnionTable) then
		begin
			writeUnionTable(g_FileName.value + '_UNION_TABLE.TXT', objUnionTable);
		end;
	
		if writeResults (res_fert_dump_UnionStates) then
		begin
			writePartnershipStatusTable(gOutFileAgeMat, pData^.WomenPop);
		end;
	
		if writeResults (res_fert_prop_single) then
		begin
			aWriteLn(gOutFileAgeMat, [UnionFormRateAndSingleProp + ' (option ' + g_GENPARAM.outputs_opt[res_fert_prop_single].name + ')']);
			for age := kMinAgeUnion to kMaxAgeUnion do
				aWriteLn (gOutFileAgeMat, [age, tab, pDemReg^.pCurrUnionInfo^.union_women[age], tab, pDemReg^.pCurrUnionInfo^.prop_cel_women[age]]);
		end;

		aWriteLn(gOutFileAgeMat, ['observed proportion of separation for first union:', tab, 100.0 * pData^.propFinalSeparation]);
		{Write destinyUnion gOutFileAgeMat - obsolete}
		
{			if writeResults (res_destinyUnion) then
		begin
		 
			aWriteLn(gOutFileAgeMat, ['### Destiny union (option ' + g_GENPARAM.outputs_opt[res_destinyUnion].name + ')']);
			for durationUnion := 0 to kMaxDurationUnion do
				aWrite(gOutFileAgeMat, [tab, durationUnion]);
			aWriteLn(gOutFileAgeMat, ['']);
			for unionState := ongoing_union to ended_widowhood do
			begin
				aWrite(gOutFileAgeMat, [UnionStateToStr (unionState), tab]);
				for durationUnion := 0 to kMaxDurationUnion do
					aWrite(gOutFileAgeMat, [destinyUnion [durationUnion, unionState], tab]);
				aWriteLn(gOutFileAgeMat, ['']);
			end;
		end;
}		
		{Write gRepartneringStates gOutFileAgeMat}
		if writeResults (res_fert_repartneringStatesType) then
		begin
			aWriteLn(gOutFileAgeMat, ['### Repartnering: age at end of previous union, number entering a second union and duration in year since end of previous (option ' + g_GENPARAM.outputs_opt[res_fert_repartneringStatesType].name + ')']);
			aWrite(gOutFileAgeMat, ['Age', tab, 'prop', tab, 'Tot']);
			{for durationUnion := 0 to kMaxDurationUnion do}
			for durationUnion := 0 to 20 do
				aWrite(gOutFileAgeMat, [tab, durationUnion]);
			aWriteLn(gOutFileAgeMat, ['']);
		
			age := kMinAgeUnion;
			while age <= kMaxAgeSingle_women do
			begin
				aWrite(gOutFileAgeMat, [age, tab]);
				numRepartnering := 0;
				for durationUnion := 0 to kMaxDurationUnion do
					numRepartnering := numRepartnering + objOutputFert.RepartneringStates [woman, age, durationUnion];
				
				if objOutputFert.RepartneringStates [woman, age, kNotDefined] > 0 then
					propRepartnering := 100.0 * numRepartnering / objOutputFert.RepartneringStates [woman, age, kNotDefined]
				else
					propRepartnering := 0.0;
				
				aWrite(gOutFileAgeMat, [propRepartnering, tab]);
				{for durationUnion := -1 to kMaxDurationUnion do}
				for durationUnion := -1 to 20 do
					aWrite(gOutFileAgeMat, [objOutputFert.RepartneringStates [woman, age, durationUnion], tab]);
				aWriteLn(gOutFileAgeMat, ['']);
			
				age := age + 5;
			end;
		end;
		
		{Write intervals between union and first conception, and following births}
		if writeResults (res_fert_intervals_conceptions) then
		begin
			aWriteLn(gOutFileFec, ['### Intervals between union and first conception, and intervals between following 4 births, in lunar month (option ' + g_GENPARAM.outputs_opt[res_fert_intervals_conceptions].name + ')']);
			aWriteLn(gOutFileFec, ['Duration', tab, 'First', tab, 'Second', tab, 'Third', tab, 'Fourth', tab, 'Fifth and more']);
			{aggregate births kNumIntervals+1 to kMaxNbChildrenCalc to birth kNumIntervals}
			for duration := 0 to kMaxDurationIntervalsInMonth + 1 do
				for child := kNumIntervals to kMaxNbChildrenCalc-1 do
					gOut_intervals_between_conceptions [g_nRuns-1, kNumIntervals-1, duration] :=
					gOut_intervals_between_conceptions [g_nRuns-1, kNumIntervals-1, duration] +
					gOut_intervals_between_conceptions [g_nRuns-1, child, duration];
			for duration := 0 to kMaxDurationIntervalsInMonth do begin
				aWrite(gOutFileFec, [duration]);
				for child := 0 to kNumIntervals-1 do begin
					if gOut_intervals_between_conceptions [g_nRuns-1, child, kMaxDurationIntervalsInMonth + 1] > 0 then
						gOut_intervals_between_conceptions [g_nRuns-1, child, duration] :=
						gOut_intervals_between_conceptions [g_nRuns-1, child, duration] /
						gOut_intervals_between_conceptions [g_nRuns-1, child, kMaxDurationIntervalsInMonth + 1]
					else
						gOut_intervals_between_conceptions [g_nRuns-1, child, duration] := 0;

					aWrite(gOutFileFec, [tab, gOut_intervals_between_conceptions [g_nRuns-1, child, duration]]);
				end;
				aWriteLn (gOutFileFec, []);
			end;
			aWriteLn(gOutFileFec, ['nbIntervals']);
			for child := 0 to kNumIntervals-1 do
				aWrite (gOutFileFec, [tab,
									gOut_intervals_between_conceptions [g_nRuns-1, child, kMaxDurationIntervalsInMonth + 1]]);
			aWriteLn(gOutFileFec, []);
			aWriteLn(gOutFileFec, []);
		end;
		
		{Write intervals}
		if writeResults (res_fert_intervals) then
		begin
			calcIntervals (objOutputFert.OUT_intervals);
					
			aWriteLn(gOutFileFec, ['### Intervals between births (option ' + g_GENPARAM.outputs_opt[res_fert_intervals].name + ')']);
		
			for ageQ := f1519 to f3539 do
			begin
				aWriteLn(gOutFileFec, ['age at union:', ageQuinqToStr (ageQ)]);
				aWrite(gOutFileFec,  ['NumChildren', tab, 'NumWomen', tab]);
				for i := 1 to kMaxNbChildrenCalc do
				begin
					aWrite(gOutFileFec,  [i, tab]);
				end;
				aWriteLn(gOutFileFec, ['']);
			
				for i := 1 to kMaxNbChildrenCalc do
				begin
					aWrite (gOutFileFec, [i, tab]);
					for j := 0 to kMaxNbChildrenCalc do
					begin
						aWrite(gOutFileFec,  [objOutputFert.OUT_intervals [ageQ, i, j], tab]);
					end;
					aWriteLn(gOutFileFec, ['']);
				end;
			end;
		
			for ageQ := fTotal to fTotal do
			begin
				aWriteLn(gOutFileFec, ['age at union:', ageQuinqToStr (ageQ)]);
				aWrite(gOutFileFec,  ['NumChildren', tab, 'NumWomen', tab]);
				for i := i to kMaxNbChildrenCalc do
				begin
					aWrite(gOutFileFec,  [i, tab]);
				end;
				aWriteLn(gOutFileFec, ['']);
			
				for i := 1 to kMaxNbChildrenCalc do
				begin
					aWrite (gOutFileFec, [i, tab]);
					for j := 0 to kMaxNbChildrenCalc do
					begin
						aWrite(gOutFileFec,  [objOutputFert.OUT_intervals [ageQ, i, j], tab]);
					end;
					aWriteLn(gOutFileFec, ['']);
				end;
			end;
		end;
	
		{Duration since last event}
		if writeResults (res_fert_durationPreviousEvent) then
		begin
			calcDurationSinceLastEvent (pData^.durationSinceLastEvent);

			aWriteLn(gOutFileFec, ['### Duration since previous event (option ' + g_GENPARAM.outputs_opt[res_fert_durationPreviousEvent].name + ')']);

			aWrite(gOutFileFec, ['order', tab, 'nbLiveBirths']);
			for j := 0 to 15 do
				aWrite(gOutFileFec, [tab, j]);
			aWriteLn(gOutFileFec, ['']);
			for i := 1 to kMaxNbChildrenCalc do
			begin
				i_1 := i - 1;
				aWrite(gOutFileFec, [i_1, '->', i]);
				aWrite(gOutFileFec, [tab, pData^.durationSinceLastEvent [i, -1]]);
				for j := 0 to 15 do
					aWrite(gOutFileFec, [tab, pData^.durationSinceLastEvent [i, j]]);
				aWriteLn(gOutFileFec, ['']);
			end;
		end;
	
		{age at last child}
		if writeResults (res_fert_LastChild) then
		begin
			calcAgeLastChild (objOutputFert.OUT_lastChildren);
			
			aWriteLn(gOutFileFec, ['### Age at last birth (option ' + g_GENPARAM.outputs_opt[res_fert_LastChild].name + ')']);
			aWriteLn(gOutFileFec, ['Nb Children', tab, 'Nb cases', tab, 'age']);
		
			aWriteLn(gOutFileFec, ['Total', tab, objOutputFert.OUT_lastChildren.distrib [0, 1], tab, objOutputFert.OUT_lastChildren.distrib [0, 2]]);
			for i := 1 to kMaxNbChildrenCalc do
				aWriteLn(gOutFileFec, [i, tab, objOutputFert.OUT_lastChildren.distrib [i, 1], tab, objOutputFert.OUT_lastChildren.distrib [i, 2]]);

			aWriteLn(gOutFileFec, ['Distribution of last birth by age']);
			for ageWomen := kMinAgeFert to kMaxAgeFert do
				aWriteLn(gOutFileFec, [ageWomen, tab, objOutputFert.OUT_lastChildren.Age [ageWomen]]);
		end;
				
		if writeResults (res_fert_GenFert) then
		begin
			aWriteLn(gOutFileFec, ['### Gross general fertility by age and order (option ' + g_GENPARAM.outputs_opt[res_fert_GenFert].name + ')']);
			aWrite(gOutFileFec, ['Age', tab, 'Total'] );
			for i := 1 to kMaxNbChildrenCalc do
				aWrite(gOutFileFec, [tab, i]);
			aWriteLn(gOutFileFec, ['']);

			for ageWomen := kMinAgeFert to kMaxAgeFert do
			begin
				aWrite(gOutFileFec, [ageWomen]);
				for i := 0 to kMaxNbChildrenCalc do
				begin
					aWrite(gOutFileFec, [tab, objUnionTable.pGenFert^[i, any, endedAge50, ageWomen]]);
				end;
				aWriteLn(gOutFileFec, ['']);
			end;
		end;
	
		{Complete Total Fertility and by parity}
		if writeResults (res_fert_CTFR) then
		begin
			pData^.varianceCompFert := pData^.varianceCompFert / pDemReg^.lp[nWomenPar].value - pDemReg^.df [0, any, endedAge50] * pDemReg^.df [0, any, endedAge50];
			aWriteLn(gOutFileFec, ['### Total Fertility (option ' + g_GENPARAM.outputs_opt[res_fert_CTFR].name + ')']);
			aWriteLn(gOutFileFec, ['DF ', tab, pDemReg^.df [0, any, endedAge50], tab, 'Variance DF ', tab, pData^.varianceCompFert]);
			for i := 1 to kMaxNbChildrenCalc do
				aWriteLn(gOutFileFec, ['DF', i , tab, pDemReg^.df [i, any, endedAge50], tab]);
		end;
	
		{Age at childbearing}
		if writeResults (res_fert_AgeChildbearing) then
		begin
			multWriteLn([@gOutFileFec, @gOutFilePPR],  ['### Age at childbearing (option ' + g_GENPARAM.outputs_opt[res_fert_AgeChildbearing].name + ')']);

			multWriteLn([@gOutFileFec, @gOutFilePPR], ['Order', tab, 'firstUnion', tab, 'ever in union', tab, 'total']);			
			if ( pDemReg^.df [0, firstUnion, endedAge50] > 0 ) then begin
				multWrite([@gOutFileFec, @gOutFilePPR],  ['Total', tab, pDemReg^.ageChildbearing [0, firstUnion, endedAge50] / pDemReg^.df [0, firstUnion, endedAge50]]);
			end else begin
				multWrite([@gOutFileFec, @gOutFilePPR],  ['Total', tab, 0.0]);
			end;
			if ( pDemReg^.df [0, everInUnion, endedAge50] > 0 ) then begin
				multWrite([@gOutFileFec, @gOutFilePPR],  [tab, pDemReg^.ageChildbearing [0, everInUnion, endedAge50] / pDemReg^.df [0, everInUnion, endedAge50]]);
			end else begin
				multWrite([@gOutFileFec, @gOutFilePPR],  [tab, 0.0]);
			end;
			if ( pDemReg^.df [0, any, endedAge50] > 0 ) then begin
				multWriteLn([@gOutFileFec, @gOutFilePPR],  [tab, pDemReg^.ageChildbearing [0, any, endedAge50] / pDemReg^.df [0, any, endedAge50]]);
			end else begin
				multWriteLn([@gOutFileFec, @gOutFilePPR],  [tab, 0.0]);
			end;
			for i := 1 to kMaxNbChildrenCalc do begin
				if ( pDemReg^.df [i, firstUnion, endedAge50] > 0 ) then begin
					multWrite([@gOutFileFec, @gOutFilePPR],  [i, tab, pDemReg^.ageChildbearing [i, firstUnion, endedAge50] / pDemReg^.df [i, firstUnion, endedAge50]]);
				end else begin
					multWrite([@gOutFileFec, @gOutFilePPR],  [i, tab, 0.0]);
				end;
				if ( pDemReg^.df [i, everInUnion, endedAge50] > 0 ) then begin
					multWrite([@gOutFileFec, @gOutFilePPR],  [tab, pDemReg^.ageChildbearing [i, everInUnion, endedAge50] / pDemReg^.df [i, everInUnion, endedAge50]]);
				end else begin
					multWrite([@gOutFileFec, @gOutFilePPR],  [tab, 0.0]);
				end;
				if ( pDemReg^.df [i, any, endedAge50] > 0 ) then begin
					multWriteLn([@gOutFileFec, @gOutFilePPR],  [tab, pDemReg^.ageChildbearing [i, any, endedAge50] / pDemReg^.df [i, any, endedAge50]]);
				end else begin
					multWriteLn([@gOutFileFec, @gOutFilePPR],  [tab, 0.0]);
				end;
			end;
		end;
	
		if writeResults (res_fert_fertility_durationUnion) then
		begin
			for ageUnion := kMinAgeUnion to kMaxAgeUnion+1 do begin
				for nUnion := 0 to 2 do begin
					objOutputFert.pFertDuration^ [ageUnion, kMaxShownDurationUnion+1, nUnion] := 0;
					for i:= 0 to kMaxShownDurationUnion do begin
						if objOutputFert.pWomanDuration^ [ageUnion, i, nUnion] > 0 then
							objOutputFert.pFertDuration^ [ageUnion, i, nUnion] := objOutputFert.pBirthDuration^ [ageUnion, i, nUnion] / objOutputFert.pWomanDuration^ [ageUnion, i, nUnion]
						else
							objOutputFert.pFertDuration^ [ageUnion, i, nUnion] := 0;
						objOutputFert.pFertDuration^ [ageUnion, kMaxShownDurationUnion+1, nUnion] := objOutputFert.pFertDuration^ [ageUnion, kMaxShownDurationUnion+1, nUnion] + objOutputFert.pFertDuration^ [ageUnion, i, nUnion];
					end;
				end;
			end;
			aWriteLn (gOutFileFec,  ['### Fertility by duration of union (option ' + g_GENPARAM.outputs_opt[res_fert_fertility_durationUnion].name + ')']);
			aWriteLn (gOutFileFec,  ['Duration', tab, 'all union', tab, 'First Union', tab, 'Other unions']);
			for i:= 0 to kMaxShownDurationUnion do begin
				aWrite (gOutFileFec, [i]);
				for nUnion := 0 to 2 do begin
					aWrite (gOutFileFec, [tab, objOutputFert.pFertDuration^ [kMaxAgeUnion+1, i, nUnion]]);
				end;
				aWriteLn (gOutFileFec, []);
			end;
			aWrite (gOutFileFec, ['ISF']);
			for nUnion := 0 to 2 do begin
				aWrite (gOutFileFec, [tab, objOutputFert.pFertDuration^ [kMaxAgeUnion+1, kMaxShownDurationUnion+1, nUnion]]);
			end;
			aWriteLn (gOutFileFec, []);
		end;
		
		{Final parity, by age and current parity}
		if writeResults (res_fert_FinalParity_parity_age) then
		begin
			aWriteLn(gOutFilePPR,  ['### Parity reached, by age (option ' + g_GENPARAM.outputs_opt[res_fert_FinalParity_parity_age].name + ')']);
			aWrite(gOutFilePPR, ['Age', tab]);
			for i := 0 to kMaxNbChildrenCalc do
				aWrite(gOutFilePPR,  [i , tab, i+1, tab]);
			aWriteLn(gOutFilePPR, ['']);
		
			for age := kMinAgeFert to kMaxAgeFert do
			begin
				aWrite(gOutFilePPR, [age, tab]);
				for i := 0 to kMaxNbChildrenCalc do
					aWrite(gOutFilePPR, [pData^.finalParity [i, age, 0] , tab, pData^.finalParity [i, age, 1] , tab]);
			aWriteLn(gOutFilePPR, ['']);
			end;
		end;

		{Duration without fecundation}
		if writeResults (res_fert_no_fecundation) then begin
			write_no_fecundation (objOutputFert);
		end;

		writeDFprogRatio(pDemReg);
		
	end;

	function lastStepOfSweep: boolean;
	begin
		with g_GENPARAM do
			result := 	(RP.indAgeUnion >= RUNTIME[nStepsUnion_mean].value) and
						(RP.indCelibacy >= RUNTIME[nStepsUnion_prop].value) and
						(RP.indStdCel >= RUNTIME[nStepsUnion_Dev].value) and
						(RP.indFertControl >= RUNTIME[nStepsContrFert].value) and
						(RP.indFertSeparation >= RUNTIME[nStepsSeparation].value) and
						(RP.indFertContrUseAfterUnion >= RUNTIME[nStepsContrUseAfterUnion].value) and
						(RP.indFertAmeno >= RUNTIME[nStepsAmeno].value);
	end;

	procedure init_fecGen (
				randomGenerator: TRandomNumberGenerator;							
				mute: boolean;
				collectReportIntervals: boolean;	{whether this pass fills the report table of conception intervals}
				pDemReg: pStructDemographicRegimeSettings;
				pData: pComputeGenFertDataGroup;
				objUnionTable: TUnionTable;
				objOutputFert: TOutputFertility;
				var idWoman: longint);
	var
		unionStates: TUnionsType = nil;
		pChildrenList: pInfoChildType = nil;
	
		descFinaleAgeUnion: array[ageQuinq, DistribChildren] of longint; {For women still in union at the age of 50}

		ageWomen: FecundAges;
		ageUnionInt: longint;
		ageUnionReal: double;
		
		i, j: longint;
		fem, numFem, nbChildren: longint;
		womenAtAgeUnion: TWomenByAgeAtUnion;
			
		ageAtUnionQ: ageQuinq;
		duration: longint;
		partnershipStatus: PartnershipStatusesType;
		unionGenState: UnionGenStatesType;
f: TFileType;
		filenameWithPath: string;

	begin {init_fecGen}

		{Init code}
		pData^.varianceCompFert := 0.0;
		if objOutputFert <> nil then objOutputFert.init();
		if objUnionTable <> nil then objUnionTable.init();
	
		for partnershipStatus := neverInUnion to any do
		begin
			for i := 0 to kMaxNbChildren do begin
				pDemReg^.completeFertility[i, partnershipStatus] := 0;
				pDemReg^.parityProgressionRatio[i, partnershipStatus] := 0;
			end;
		end;

		for ageWomen := kMinAgeFert to kMaxAgeFert do
		begin
			for i := 0 to kMaxNbChildrenCalc do
				for partnershipStatus := neverInUnion to any do begin
					pData^.WomenPop[ageWomen, partnershipStatus] := 0;
					for unionGenState := ongoing to endedAge50 do begin
						pData^.childrenAgeTot[ageWomen, i, partnershipStatus, unionGenState] := 0;
					end;
				end;
		end;

		for i := 0 to kMaxNbChildrenCalc do
			for j := -1 to 15 do
				pData^.durationSinceLastEvent [i, j] := 0.0;

		for ageAtUnionQ := f1014 to f5559 do
			for i := 0 to kMaxNbChildren do
				descFinaleAgeUnion[ageAtUnionQ, i] := 0;

		for i := 0 to kMaxNbChildrenCalc do
			for ageUnionInt := kMinAgeFert to kMaxAgeFert do
				for j := 0 to 1 do
					pData^.finalParity [i, ageUnionInt, j] := 0;

		{gOut_intervals_between_conceptions is one table for the run, read by the report.
		 The calibration passes (the separation search, the PPR passes while the cohorts are
		 initialised, possibly in several threads at once) used to clear it and add to it as
		 well, so that two cohorts calibrated together mixed their counts and lost some of them,
		 and the calibration run at the end of a sweep overwrote the last production table. Only
		 a production pass, collectReportIntervals true, now clears and fills it.}
		if collectReportIntervals then
		for nbChildren := 0 to kMaxNbChildrenCalc-1 do
			for duration := 0 to kMaxDurationIntervalsInMonth+1 do
				gOut_intervals_between_conceptions [g_nRuns-1, nbChildren, duration] := 0;
				
		if g_GENPARAM.DEBUG.value and not g_GENPARAM.MULTITHREADING.value then begin
			writeDebugHeader ();
		end;

		if g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO.value and not g_silentMode then begin
			memoWriteLn(['======================================================================']);
			memoWriteLn (['================ Writing individual Fertility file ... =============='])
		end;
	
		womenByAgeAtUnion (pDemReg, womenAtAgeUnion);
		for ageUnionInt := kMinAgeFert to kMaxAgeFert do
		begin
try // 1
			numFem := womenAtAgeUnion [ageUnionInt];
			if not mute then memoWriteLn(['Women aged: ', tab, ageUnionInt, tab, 'number: ', tab, numFem]);

			if numFem > 0 then
			begin

				for fem := 1 to numFem do
				begin
					Inc ( idWoman );
try // 2
{*********************************************************************************************************}
					unionStates := TUnionsType.Create (idWoman, woman);
					ageUnionReal := ageUnionInt + randomGenerator.alea(0.0, 0.99999999) - 0.5; // age at union are at midyear
					nbChildren := calcCompleteFertilityWoman(
										randomGenerator,
										pDemReg,
										kNoDeathOfMother,
										kDeathOfFatherPossible,
										ageUnionReal,
										1,
										unionStates,
										pData^.childrenAge,
										pChildrenList,
										unionStates.fecundLife,
										objOutputFert,
										gNilBlock,
										false);
{*********************************************************************************************************}

except // 2
on E: Exception do begin
raise;	{the exception goes on to the handler of the run, with its class and its message; it was turned into a halt here}
end;
end; // try 2
					if checkFalse (chk_childrenInUnion, nbChildren <> numChildrenInUnion (pChildrenList, 0),
						['counted ', nbChildren, ', in the list ', numChildrenInUnion (pChildrenList, 0)]) then breakOnFailure;
			
					pData^.varianceCompFert := pData^.varianceCompFert + nbChildren * nbChildren;

					Inc ( pDemReg^.completeFertility[nbChildren, unionStates.partnershipStatusAt50] );
					Inc ( pDemReg^.completeFertility[nbChildren, any] );
					if unionStates.partnershipStatusAt50 <> neverInUnion then
						Inc ( pDemReg^.completeFertility[nbChildren, everInUnion] );

					{Intervals duration}
					if nbChildren > 0 then
						addDurationSinceLastEvent (pData^.durationSinceLastEvent, pChildrenList, unionStates);
			
					{Current parity, parity achieved}
					processParity (nbChildren, pChildrenList, pData^.finalParity);

					if (objOutputFert <> nil) and (unionStates.partnershipStatusAt50 = firstUnion) then
					begin
						addIntervals (unionStates, pChildrenList, objOutputFert.OUT_intervals);
						addAgeLastChild (nbChildren, objOutputFert.OUT_lastChildren, pChildrenList);
													descFinaleAgeUnion[toAgeQuinq (ageUnionInt), nbChildren] :=
																				  descFinaleAgeUnion[toAgeQuinq (ageUnionInt), nbChildren] + 1;
						Inc ( objOutputFert.TOT_descFinaleAgeUnion[toAgeQuinq (ageUnionInt), nbChildren, gParam_descFinaleAgeUnion] );
					end;

					incrementPopWomen_Children(unionStates, pData^.childrenAge, pData^.WomenPop, pData^.childrenAgeTot);
			
					if collectReportIntervals and g_GENPARAM.FERTILITY.value then
						incrementIntervConc (unionStates, pChildrenList, gOut_intervals_between_conceptions);
								
					{the 'modern' way to compute propSeparation}
					incrementTableUnions (unionStates, pChildrenList, objUnionTable);
				
					incrementFertDuration (unionStates, pChildrenList, objOutputFert);
				
					if g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO.value and not g_silentMode then begin
						write_INDIVIDUAL_INFO (pDemReg, idWoman, unionStates, pChildrenList);
					end;
	
					disposeChild ( pChildrenList );
					FreeAndNil ( unionStates );
				end; {for fem := 1 to numFem do}

			end; {if numFem > 0 then}
except // 1
	on E: Exception do begin
	raise;
	end;
end;

		end; {for ageUnionInt := kMinAgeFert to kMaxAgeFert do}

		if g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO.value and not g_silentMode and lastStepOfSweep
				and gLastCohortOfRun and (gOutFileIndivFec <> nil) then begin
			filenameWithPath := gPathToResult + g_FileName.value + '_INDIVIDUAL_FERTILITY_INFO.CSV';
			gOutFileIndivFec.myCloseFile;
			if (g_GENPARAM.ZIP_INDIVIDUAL.value) then
				zipIt (filenameWithPath);
			memoWriteLn (['============================== ... done! ============================']);
			memoWriteLn (['=====================================================================']);
		end;

		{women who never get in a union}
		numFem := pDemReg^.lp[nWomenPar].value - pData^.WomenPop[kMinAgeUnion, any];
		for ageWomen := kMinAgeFert to kMaxAgeFert do begin
			pData^.WomenPop [ageWomen, neverInUnion] := pData^.WomenPop [ageWomen, neverInUnion] + numFem;
			pData^.WomenPop [ageWomen, any] := pData^.WomenPop [ageWomen, any] + numFem;
		end;

if g_GENPARAM.DEBUG.value and not g_GENPARAM.MULTITHREADING.value then begin
	if ( openFileOut(g_FileName.value + '_statusTable.txt', 'STATUSTABLE', f, kAsyncFalse) ) then begin
		writePartnershipStatusTable (f, pData^.WomenPop, true);
		f.Destroy;
	end;
end;
		
		{the 'modern' way to compute propSeparation}
		pData^.propFinalSeparation := separationFinalProp(objUnionTable);
		{the first unions, of every age and number of children, in the cell separationFinalProp has
		 just filled with the sums}
		pData^.nFirstUnions := objUnionTable.pTableUnions^[1, kMaxAgeUnion+1, kMaxDurationUnion+1, end_allTypes, kMaxNbChildren+1];
	
	end; {init_fecGen}

//   The iteration converges within its maximum number of passes and the proportion separated reaches
//   the target. The case SEP_TARGET on, FORCE_SEP_ITER off behaves as documented
	procedure findCorrectPropSeparation (
					randomGenerator: TRandomNumberGenerator;							
					pDemReg: pStructDemographicRegimeSettings;
					objUnionTable: TUnionTable;
					objOutputFert: TOutputFertility;
					pData: pComputeGenFertDataGroup);
	const
		maxIterationFindSeparation = 20;
	
	type
		convSteps = -1..maxIterationFindSeparation;
		convValues = (prior, post);

	var
		nWomen_mem: longint;
		OUTPUT_INDIVIDUAL_FERTILITY_INFO_mem: boolean;
		equal_objectif_resultat_separation: boolean;
		nIterSeparation: longint;
		// we use this array to converge to the 'true' value of apriori separation proportion
		history: array[convValues, convSteps] of double;
		temp, prov_freqSeparation, diff_objective_approx, best_prov_freqSeparation, factorConv: double;
		idWoman: longint;
		trialOffset: longint;
		best_result: double;
		outputFlagChanged: boolean;
		useStoredSeparation: boolean;
		sepRandomState: TRandomState;	{the generator before the first trial: every trial starts from it}
		idWomanStart: longint;
		
		function iterValue(): double;
		var
			alpha, minv1, minv2, freq, iterValue_result: double;
			denom: double;
		begin
		// objective: pDemReg^.separationInfo.freqSeparation
			{Two trials can give the same proportion with a finite number of women. The
			 step is then undefined, and the division raised a floating point error. The last
			 input is scaled by the ratio of the target to its result instead, or moved half way
			 to 1 when that result is 0.}
			denom := history[post, nIterSeparation-2] - history[post, nIterSeparation-1];
			if denom = 0 then begin
				if history[post, nIterSeparation-1] > 0 then
					iterValue_result := history[prior, nIterSeparation-1] * pDemReg^.separationInfo.freqSeparation /
										history[post, nIterSeparation-1]
				else
					iterValue_result := (history[prior, nIterSeparation-1] + 1.0) / 2.0;
				if (iterValue_result <= 0) or (iterValue_result >= 1) then
					iterValue_result := ( history[prior, nIterSeparation-2] + history[prior, nIterSeparation-1] ) / 2.0;
				exit (iterValue_result);
			end;
			alpha := 	( history[post, nIterSeparation-2] - pDemReg^.separationInfo.freqSeparation ) / denom;
  
			if (alpha < 0.01) then alpha := 0.01;
					
			iterValue_result := history[prior, nIterSeparation-2] - alpha * (history[prior, nIterSeparation-2] - history[prior, nIterSeparation-1]);
			if (iterValue_result <= 0) or (iterValue_result >= 1) then
			begin
				if ( (history[post, nIterSeparation-2] > pDemReg^.separationInfo.freqSeparation) and
					(history[post, nIterSeparation-1] > pDemReg^.separationInfo.freqSeparation) ) or
				   ( (history[post, nIterSeparation-2] < pDemReg^.separationInfo.freqSeparation) and
				   (history[post, nIterSeparation-1] < pDemReg^.separationInfo.freqSeparation) ) then
				begin
					minv1 := min(history[prior, nIterSeparation-2], history[prior, nIterSeparation-1]);
					minv2 := min(history[post, nIterSeparation-2], history[post, nIterSeparation-1]);
					freq := pDemReg^.separationInfo.freqSeparation;
					if minv2 > 0 then
						iterValue_result := minv1 * freq / minv2
					else
						iterValue_result := ( history[prior, nIterSeparation-2] + history[prior, nIterSeparation-1] ) / 2.0;
				end else begin
					iterValue_result := ( history[prior, nIterSeparation-2] + history[prior, nIterSeparation-1] ) / 2.0;
				end;
			end;
			iterValue := iterValue_result;
		end;

		function goodValueSep (calc, target: double; iter: longint = 1): boolean;
		const
			maxIterationFindSeparation = 20;
			threshold_absolute = 0.003;
			threshold_relative = 0.015;
		var
			diff: double;
			tolerance: double;

		begin
			diff := abs(calc - target);
			{THE TOLERANCE OF THE SEARCH. A result was accepted
			 within 0.003 of the target or within 1.5 % of it, whichever was looser. For a low target the
			 absolute tolerance was very loose: 0.003 is 30 % of a target of 0.01, so the first guess was
			 accepted at once in every run, and the cohorts asking for 0.01 got about 0.0083 (49 runs of
			 23 and 24 November). The absolute tolerance is now the sampling error of the result, the
			 standard error of a proportion among the first unions of the trial, and 1.5 % of the target
			 is kept as the lower limit. With about 19,000 first unions: 0.0007 for a target of 0.01
			 (0.003 before), 0.0022 for 0.10 (0.003), unchanged from 0.30 up, where 1.5 % is the larger.
			 The old rule is kept when the number of unions is not known.}
			if (pData^.nFirstUnions > 0) and (target > 0) and (target < 1) then
				tolerance := sqrt (target * (1.0 - target) / pData^.nFirstUnions)
			else
				tolerance := threshold_absolute;
			tolerance := max (tolerance, threshold_relative * target);
			if (diff < tolerance) then
				exit (true);
			if (iter > maxIterationFindSeparation) then
				exit (true);
			exit (false);
		end;
		
		label onExit;
		
	begin {findCorrectPropSeparation}
		{a separation risk given in the settings file is used as it is, with no search}
		if tableOverridden ('SEPARATION_RISK') then exit;

		pDemReg^.separationInfo.freqSeparation_result := kNotDefined;
		// If there is no separation or everybody separates, no need to search for the right a priori value
		if (pDemReg^.separationInfo.freqSeparation = 0) or (pDemReg^.separationInfo.freqSeparation = 1) then exit;
		// We do not try to adjust freqSeparation and treat it as 'apriori' risk
		if g_GENPARAM.SEP_TARGET.value = false then exit;
	
		nWomen_mem := pDemReg^.lp[nWomenPar].value;
		pDemReg^.lp[nWomenPar].value := g_GENPARAM.RUNTIME[cmd_numberWomen].value;
		OUTPUT_INDIVIDUAL_FERTILITY_INFO_mem := g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO.value;
		outputFlagChanged := not g_silentMode;
		if outputFlagChanged then
			g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO.value := FALSE;
		trialOffset := 0;
		best_result := kNotDefined;

		idWoman := 0;
		{COMMON RANDOM NUMBERS. Each trial drew new random numbers, so two trials differed by
		 their adjusted risk and by chance as well, and the search could not tell the two apart. With
		 the tolerance of the sampling error, a trial that came near the target by chance was accepted,
		 and the adjusted risk kept gave less than the target on average. Every trial now starts from
		 the same state of the generator, as in the search of the parity progression ratios: the
		 result changes with the adjusted risk only, the search settles on the risk that gives the
		 target with these random numbers, and the women simulated afterwards use new ones.}
		randomGenerator.getState (sepRandomState);
		idWomanStart := idWoman;
		{no trial has been run yet: a result read before the first trial is not defined}
		pData^.propFinalSeparation := kNotDefined;
		pData^.nFirstUnions := 0;
		nIterSeparation := 1;
		equal_objectif_resultat_separation := FALSE;
		// very approximate factor for multiplying input level in order to obtain apriori value
		factorConv := 1.1 + pDemReg^.DF_apriori / 30;
		diff_objective_approx := 1000; // high initial value to get it working
		prov_freqSeparation := 0.1; // an init value
		// we monitor the best approximation obtained during the iteration
		{FORCE_SEP_ITER is off by default, as FORCE_PPR_TARGET.
		 An adjusted value read from a settings or cohort file is then applied as it is, so that a
		 run of the file written by an earlier run reproduces it exactly. The search still runs when
		 there is no such value (a first run), when the value was not read from a file (found by an
		 earlier run of this session, or typed in the window: it is then the first guess), and in a
		 sweep of the separation, where each step has its own target.}
		useStoredSeparation := (not g_GENPARAM.FORCE_SEP_ITER.value)
				and (pDemReg^.dp[freqSeparationFirstIteration].value > 0)
				and pDemReg^.dp[freqSeparationFirstIteration].readInConfigFile
				and (g_GENPARAM.RUNTIME[nStepsSeparation].value <= 1);
		if (not g_GENPARAM.FORCE_SEP_ITER.value) and pDemReg^.dp[freqSeparationFirstIteration].readInConfigFile
				and (pDemReg^.dp[freqSeparationFirstIteration].value > 0) and not useStoredSeparation then
			memoWriteLn ([pDemReg^.yearOfBirth.value, ': SEPARATION_ADJUSTED is the first guess only: each step of the ',
					'sweep of the separation searches its own adjusted value']);
		if not useStoredSeparation then
			best_prov_freqSeparation := 0
		else begin
			best_prov_freqSeparation := pDemReg^.dp[freqSeparationFirstIteration].value;
			calcSeparation (best_prov_freqSeparation, pDemReg^.separationInfo);
			// Copy it so we can write it in the dump file if needed
			pDemReg^.dp[freqSeparationFirstIteration].value := best_prov_freqSeparation;
			// again
			pDemReg^.separationInfo.freqSeparation_adjusted := best_prov_freqSeparation;
			// result value
			pDemReg^.separationInfo.freqSeparation_result := kNotDefined;
			goto onExit;
		end;
		if (pDemReg^.dp[freqSeparationFirstIteration].value > 0) then
		begin
		// the user has given a value for the first step
			prov_freqSeparation := pDemReg^.dp[freqSeparationFirstIteration].value;
			// we try it
			calcSeparation(prov_freqSeparation, pDemReg^.separationInfo);
			randomGenerator.setState (sepRandomState);
			idWoman := idWomanStart;
			init_fecGen (randomGenerator, true, false, pDemReg, pData, objUnionTable, objOutputFert, idWoman);

			memoWriteLn([pDemReg^.yearOfBirth.value, ': iterating propSeparation: ', nIterSeparation, ' objective: ',
				pDemReg^.separationInfo.freqSeparation, ' apriori prop: ', prov_freqSeparation, ' (saved) approximation: ', pData^.propFinalSeparation]);
			
			if goodValueSep (pData^.propFinalSeparation, pDemReg^.separationInfo.freqSeparation) then
			begin
				// good we exit
				pDemReg^.separationInfo.freqSeparation_adjusted := pDemReg^.dp[freqSeparationFirstIteration].value;
				pDemReg^.separationInfo.freqSeparation_result := pData^.propFinalSeparation;
				goto onExit;
			end;
			history[prior, -1] := pDemReg^.dp[freqSeparationFirstIteration].value;
			history[post, -1] := pData^.propFinalSeparation;
			history[prior, 0] := min(pDemReg^.dp[freqSeparationFirstIteration].value * factorConv, 0.99);
			history[post, 0] := min(pData^.propFinalSeparation * factorConv, 0.99);
			trialOffset := 1;
			diff_objective_approx := abs (pData^.propFinalSeparation - pDemReg^.separationInfo.freqSeparation);
			best_prov_freqSeparation := prov_freqSeparation;
			best_result := pData^.propFinalSeparation;
		end else begin
		// no initial value
			history[prior, -1] := min(pDemReg^.separationInfo.freqSeparation * factorConv, 0.99);
			history[post, -1] := pDemReg^.separationInfo.freqSeparation;
			history[prior, 0] := min(pDemReg^.separationInfo.freqSeparation * factorConv * 1.1, 0.95);
			history[post, 0] := min(pDemReg^.separationInfo.freqSeparation * factorConv, 0.90);
		end;

		while ( (prov_freqSeparation > 0) and (prov_freqSeparation < 1) and
				(equal_objectif_resultat_separation = FALSE)
				{homogeneous separation no longer stops the search. It only removes the effect of the
				 children on the risk (endBySeparation); here it prevented every trial, so a target of
				 0.20 ended with an adjusted value of 0, no separation at all, and a result read from
				 data no trial had filled.}
				) do begin
			prov_freqSeparation := IterValue();
			calcSeparation(prov_freqSeparation, pDemReg^.separationInfo);
			randomGenerator.setState (sepRandomState);
			idWoman := idWomanStart;
			init_fecGen (randomGenerator, true, false, pDemReg, pData, objUnionTable, objOutputFert, idWoman);
		
			{with the number of first unions of the trial, from which the tolerance is computed}
			memoWriteLn([pDemReg^.yearOfBirth.value, ': iterating propSeparation: ', nIterSeparation + trialOffset, ' objective: ',
				pDemReg^.separationInfo.freqSeparation, ' apriori prop: ', prov_freqSeparation, ' approximation: ', pData^.propFinalSeparation,
				' first unions: ', round (pData^.nFirstUnions)]);
			
			history[prior, nIterSeparation] := prov_freqSeparation;
			history[post, nIterSeparation] := pData^.propFinalSeparation;
			// keep the best value
			if (abs (pData^.propFinalSeparation - pDemReg^.separationInfo.freqSeparation) < diff_objective_approx) then begin
				diff_objective_approx := abs (pData^.propFinalSeparation - pDemReg^.separationInfo.freqSeparation);
				best_prov_freqSeparation := prov_freqSeparation;
				best_result := pData^.propFinalSeparation;
			end;
			Inc ( nIterSeparation );
			equal_objectif_resultat_separation :=
					goodValueSep (
						pData^.propFinalSeparation,
						pDemReg^.separationInfo.freqSeparation,
						nIterSeparation + trialOffset);
		end;

		// Use best value
		if (prov_freqSeparation <> best_prov_freqSeparation) then
			calcSeparation (best_prov_freqSeparation, pDemReg^.separationInfo);
		// Copy it so we can write it in the dump file if needed
		pDemReg^.dp[freqSeparationFirstIteration].value := best_prov_freqSeparation;
		// again
		pDemReg^.separationInfo.freqSeparation_adjusted := best_prov_freqSeparation;
		// result value
		if best_result = kNotDefined then
			best_result := pData^.propFinalSeparation;
		pDemReg^.separationInfo.freqSeparation_result := best_result;
		
		if ( not goodValueSep (best_result, pDemReg^.separationInfo.freqSeparation) ) then
		begin
			memoWriteLn(['No convergence: objective: ',
			pDemReg^.separationInfo.freqSeparation, ' apriori prop: ', best_prov_freqSeparation, ' difference: ', diff_objective_approx]);
		end;

onExit:		
		pDemReg^.lp[nWomenPar].value := nWomen_mem;
		if outputFlagChanged then
			g_GENPARAM.OUTPUT_INDIVIDUAL_FERTILITY_INFO.value := OUTPUT_INDIVIDUAL_FERTILITY_INFO_mem;
	end;  {findCorrectPropSeparation}

		
//   With a target set, the progression ratios reach it within the stated tolerance, and the reported
//   adjusted values reproduce the run when fed back as a priori values.
	procedure computeGenFert (
					randomGenerator: TRandomNumberGenerator;							
					pDemReg: pStructDemographicRegimeSettings;
					objOutputFert: TOutputFertility;
					objUnionTable: TUnionTable;
					var idWoman: longint;
					isInitFertility: boolean = false);
	var
		computeGenFertData: computeGenFertDataGroup;
		
var
		{utility}
		ind, ind1: longint;
temp : double;
		
	a, b, c: double;
	CTFR_result: double;
	idWomanTemp: longint = 1;
	targetCTFR, distanceCTFR: double;	{the others moved into the two searches}
	{bestParityNotReached belongs to the pass that was kept. nParityNotReached used to be
	 cleared once, before the loop over passes, and added to inside it, so the figure the
	 report printed was the sum over every pass: a cohort that took four passes showed four
	 times the number of parities, which reads as nonsense beside a maximum of
	 kMaxNbChildrenCalc + 1, that is 16.}
	collectReportIntervals: boolean;	{the production passes of this call fill the report table}
	{the search for the adjusted ratios (see THE SEARCH below): one cell per parity adjusted on its
	 own, and the cell poolFrom for the parities adjusted together}
	poolFrom, blk, nOutside, passes1, passes2: longint;
	tgt, r1, r2: array [0..kMaxNbChildrenCalc] of double;
	startPPR, ppr1, ppr2: array of double;
	score1, score2, gap1, gap2: double;
	why, methodUsed: string;
	randomStateBefore: TRandomState;
	idWomanBefore: longint;
	{the table of the first nine ratios printed after the search}
	poolFromShown: longint;
	starShown: string;

	{the first parity reached by fewer than kMinWomenOwnPPR women of the simulation just run}
	function pprPoolFrom: longint;
	var
		n: longint;
	begin
		result := kMaxNbChildrenCalc;
		for n := 1 to kMaxNbChildrenCalc do
			if (pDemReg^.completeFertility [n, everInUnion] < kMinWomenOwnPPR) then
				exit (n);
	end;

	{the targets: the ratio asked for at each parity below poolFrom, and the mean ratio of the
	 ones asked for from poolFrom up, F(m+1)+ / F(m+), with F the proportions reaching each parity}
	procedure pprTargets (m: longint; out t: array of double);
	var
		n: longint;
		Fn, sumFrom, sumAbove: double;
	begin
		for n := 0 to m - 1 do
			t [n] := pDemReg^.aPrioriPPR.value [n];
		Fn := 1.0;
		sumFrom := 0.0;
		sumAbove := 0.0;
		for n := 0 to kMaxNbChildren do begin
			if (n >= m) then sumFrom := sumFrom + Fn;
			if (n > m) then sumAbove := sumAbove + Fn;
			if (n < kMaxNbChildren) then Fn := Fn * pDemReg^.aPrioriPPR.value [n];
		end;
		if (sumFrom > 0) then t [m] := sumAbove / sumFrom else t [m] := 0.0;
	end;

	{the same from the simulation: completeFertility [n, everInUnion] is the number of women ever
	 in union who reached parity n; r receives the ratios, w the women at risk of each}
	procedure pprResults (m: longint; out r, w: array of double);
	var
		n: longint;
		sumFrom, sumAbove: double;
	begin
		for n := 0 to m - 1 do begin
			w [n] := pDemReg^.completeFertility [n, everInUnion];
			r [n] := pDemReg^.parityProgressionRatio [n + 1, everInUnion];
		end;
		sumFrom := 0.0;
		sumAbove := 0.0;
		for n := m to kMaxNbChildren do begin
			sumFrom := sumFrom + pDemReg^.completeFertility [n, everInUnion];
			if (n > m) then sumAbove := sumAbove + pDemReg^.completeFertility [n, everInUnion];
		end;
		w [m] := sumFrom;
		if (sumFrom > 0) then r [m] := sumAbove / sumFrom else r [m] := 0.0;
	end;

	{twice the standard error of a proportion p among n women, and at least kPPRMinTolerance}
	function pprTolerance (p, n: double): double;
	begin
		result := kPPRMinTolerance;
		if (n > 0) and (p > 0) and (p < 1) then
			result := max (result, 2.0 * sqrt (p * (1.0 - p) / n));
	end;

	function strIfPooled (n, m: longint): string;
	begin
		if (n = m) then result := ' and above (mean ratio)' else result := '';
	end;

	function strIfAll (nOut: longint): string;
	begin
		if (nOut = 0) then result := 'every parity within its sampling error'
		else result := IntToStr (nOut) + ' outside (see the warnings above)';
	end;

	{THE TWO SEARCHES FOR THE ADJUSTED PARITY PROGRESSION RATIOS (17 November 2026), chosen by
	 PPR_ADJUST_METHOD: 0 searchByTotal, 1 searchByParity (the default), 2 both from the same
	 starting values, compared on the same random numbers, the better one kept. Each leaves the
	 adjusted ratios it settles on in aPrioriPPR_adjusted and the tables of its kept pass in place,
	 and returns the number of passes it made.}

	{BY TOTAL FERTILITY: the search the program used until 17 November 2026, kept as it was, with
	 the corrections of N7. Each pass multiplies every adjusted ratio by target / simulated (a
	 parity nobody reached is skipped, and the parities above kMaxNbChildrenCalc take the factor
	 of the last parity reached); a pass is judged on the cohort total fertility implied by the
	 simulated ratios, the best pass is kept, and the search stops at a distance of
	 kPPRTargetTolerance or after kMaxPassesByTotal passes. Each pass draws new random numbers.}
	procedure searchByTotal (out nPasses: longint);
	var
		ind, ind1, iterFec, bestIteration, nParityNotReached, bestParityNotReached: longint;
		a, b, c, factHighOrder, distanceCTFR, bestDistance: double;
		useOdds: boolean;
		bestPPR: array of double;
		keptDiffers: boolean;
	begin
		useOdds := false;
		bestDistance := kNotDefined;
		bestIteration := 0;
		bestParityNotReached := 0;
		iterFec := 0;
		SetLength (bestPPR{%H-}, kMaxNbChildren + 1);
		for iterFec := 1 to kMaxPassesByTotal do begin
			nParityNotReached := 0;
			if g_GENPARAM.TALKATIVE.value then
				memoWriteLn (['Iteration CTFR: ', iterFec, ', cohort: ', pDemReg^.yearOfBirth.value]);
			factHighOrder := 1.0;	{the factor of the last parity actually reached}
			for ind := 0 to kMaxNbChildrenCalc do begin
				c := pDemReg^.aPrioriPPR.value[ind];
				a := pDemReg^.aPrioriPPR_adjusted.value[ind];
				// First parityProgressionRatio value is for transition to union, so we add 1 to index
				b := pDemReg^.parityProgressionRatio[ind+1, everInUnion];
				ind1 := ind + 1;
				if g_GENPARAM.TALKATIVE.value then
					memoWriteLn (['p', ind, '->', ind1, ' Tgt: ', c, ' adj: ', a, ' res: ', b]);
				if (b <= 0.0) then begin
					{nobody reached this parity: nothing to learn, so nothing to adjust}
					Inc (nParityNotReached);
					continue;
				end;
				if (useOdds) then begin
					if (a >= 1) then a := 0.99999;
					if (b >= 1) then b := 0.99999;
					factHighOrder := (c / (1-c)) / (b / (1-b));
					a := (a / (1-a)) * factHighOrder;
					a := (a / (1+a));
				end else begin
					factHighOrder := c / b;
					a := a * factHighOrder;
					if a > 1 then a := 0.99999;
				end;
				pDemReg^.aPrioriPPR_adjusted.value[ind] := a;
			end;
			// the factor of the last parity that was reached is extended to higher parities
			for ind := kMaxNbChildrenCalc+1 to kMaxNbChildren do begin
				a := pDemReg^.aPrioriPPR_adjusted.value[ind];
				if useOdds then begin
					a := (a / (1-a)) * factHighOrder;
					a := (a / (1+a));
				end else begin
					a := a * factHighOrder;
					if a > 1 then a := 1;
				end;
				pDemReg^.aPrioriPPR_adjusted.value[ind] := a;
			end;

			adjustContraception (pDemReg);
			pDemReg^.DF_apriori := compute_aprioriDF(pDemReg);
			init_fecGen (randomGenerator, g_silentMode, collectReportIntervals, pDemReg, @computeGenFertData, objUnionTable, objOutputFert, idWomanTemp);
			compute_fecGen_tables(pDemReg, @computeGenFertData, objUnionTable);

			distanceCTFR := abs (computeTFRfromPPRs (pDemReg^.aPrioriPPR_result) - targetCTFR);
			if (bestIteration = 0) or (distanceCTFR < bestDistance) then begin
				bestDistance := distanceCTFR;
				bestIteration := iterFec;
				bestParityNotReached := nParityNotReached;
				for ind := 0 to kMaxNbChildren do
					bestPPR[ind] := pDemReg^.aPrioriPPR_adjusted.value[ind];
			end;
			nPasses := iterFec;
			if (distanceCTFR <= kPPRTargetTolerance) then break;
		end; {for iterFec}

		{rebuild from the best pass when the last one was not it}
		if (bestIteration > 0) then begin
			keptDiffers := false;
			for ind := 0 to kMaxNbChildren do
				if (pDemReg^.aPrioriPPR_adjusted.value[ind] <> bestPPR[ind]) then
					keptDiffers := true;
			if keptDiffers then begin
				for ind := 0 to kMaxNbChildren do
					pDemReg^.aPrioriPPR_adjusted.value[ind] := bestPPR[ind];
				adjustContraception (pDemReg);
				pDemReg^.DF_apriori := compute_aprioriDF(pDemReg);
				init_fecGen (randomGenerator, g_silentMode, collectReportIntervals, pDemReg, @computeGenFertData, objUnionTable, objOutputFert, idWomanTemp);
				compute_fecGen_tables(pDemReg, @computeGenFertData, objUnionTable);
			end;
			memoWriteLn (['PPR adjustment by total fertility, cohort ', pDemReg^.yearOfBirth.value,
					': pass ', bestIteration, ' of ', nPasses, ' kept, cohort total fertility ',
					str_float (bestDistance), ' from the target of ', str_float (targetCTFR),
					'. Parities skipped for want of anyone reaching them: ', bestParityNotReached]);
		end;
		SetLength (bestPPR, 0);
	end;

	{WHETHER A PARITY IS AT THE BIOLOGICAL LIMIT. Below poolFrom a parity has its own adjusted ratio,
	 and the test is on that ratio. The
	 cell poolFrom is the group of every parity from poolFrom up, adjusted together: nobody stops by
	 choice in that group only when every adjusted ratio from poolFrom to kMaxNbChildren is at the
	 limit, the range searchByParity updates. The test was on the ratio of poolFrom alone. When the
	 adjusted ratios of the group differed (supplied with ADJUSTED_PPR, or left by searchByTotal for
	 PPR_ADJUST_METHOD = 2), the first could be at the limit while the higher ones still made women
	 stop: pprScore left the group out, the search stopped too early, and reportUnreached said
	 "nobody stops by choice" when it was not so. In the audit case, the final fertility was 1.81
	 children per woman instead of 2.74. When the ratios of the group are equal, as they are when
	 they start equal (the usual case), the result is the same as before.}
	function pprBlockAtNaturalLimit (blk: longint): boolean;
	var
		ind: longint;
	begin
		if (blk < poolFrom) then
			exit (pDemReg^.aPrioriPPR_adjusted.value [blk] >= kPPRNaturalLimit);
		for ind := poolFrom to kMaxNbChildren do
			if (pDemReg^.aPrioriPPR_adjusted.value [ind] < kPPRNaturalLimit) then
				exit (false);
		result := true;
	end;

	{the worst gap of the simulated ratios to their targets, in tolerances, from the tables in
	 place. A parity at the biological limit and still short of its target cannot be brought
	 nearer, so it is left out: it neither keeps a search going nor chooses a pass. allWithin
	 says whether every other parity is within its tolerance.}
	procedure pprScore (const r, w: array of double; out tl: array of double; out sc: double; out allWithin: boolean);
	var
		blk: longint;
	begin
		sc := 0.0;
		allWithin := true;
		for blk := 0 to poolFrom do begin
			tl [blk] := pprTolerance (tgt [blk], w [blk]);
			if (w [blk] <= 0) then continue;
			if (r [blk] < tgt [blk]) and pprBlockAtNaturalLimit (blk) then
				continue;
			if (abs (r [blk] - tgt [blk]) > tl [blk]) then allWithin := false;
			sc := max (sc, abs (r [blk] - tgt [blk]) / tl [blk]);
		end;
	end;

	{the cohort simulated again from the adjusted ratios in place, with the random numbers of the
	 first simulation}
	procedure simulatePPR;
	begin
		adjustContraception (pDemReg);
		pDemReg^.DF_apriori := compute_aprioriDF(pDemReg);
		randomGenerator.setState (randomStateBefore);
		idWomanTemp := idWomanBefore;
		init_fecGen (randomGenerator, g_silentMode, collectReportIntervals, pDemReg, @computeGenFertData, objUnionTable, objOutputFert, idWomanTemp);
		compute_fecGen_tables(pDemReg, @computeGenFertData, objUnionTable);
	end;

	{BY PARITY (see THE SEARCH below for the method)}
	procedure searchByParity (out nPasses: longint);
	var
		ind, iterFec, bestIteration, blk: longint;
		res, nAtRisk, tol: array [0..kMaxNbChildrenCalc] of double;
		score, bestScore, factor: double;
		allWithin: boolean;
		bestPPR: array of double;
	begin
		bestIteration := -1;
		bestScore := 0.0;
		SetLength (bestPPR{%H-}, kMaxNbChildren + 1);
		iterFec := 0;
		while true do begin
			{the pass just simulated (iterFec = 0: the first simulation, made before the search)}
			pprResults (poolFrom, res, nAtRisk);
			pprScore (res, nAtRisk, tol, score, allWithin);
			if g_GENPARAM.TALKATIVE.value then
				for blk := 0 to poolFrom do
					if (nAtRisk [blk] > 0) then
						memoWriteLn (['PPR pass ', iterFec, ', parity ', blk, strIfPooled (blk, poolFrom), ': target ', tgt [blk],
								', adjusted ', pDemReg^.aPrioriPPR_adjusted.value [blk], ', simulated ', res [blk],
								', women ', round (nAtRisk [blk])]);
			if (bestIteration < 0) or (score < bestScore) then begin
				bestScore := score;
				bestIteration := iterFec;
				for ind := 0 to kMaxNbChildren do
					bestPPR [ind] := pDemReg^.aPrioriPPR_adjusted.value [ind];
			end;
			if allWithin or (iterFec >= kMaxIterationsPPR) then break;

			{correct the parities outside their tolerance}
			for blk := 0 to poolFrom do begin
				if (nAtRisk [blk] <= 0) or (res [blk] <= 0.0) then continue;
				if (abs (res [blk] - tgt [blk]) <= tol [blk]) then continue;
				factor := tgt [blk] / res [blk];
				if (blk < poolFrom) then
					pDemReg^.aPrioriPPR_adjusted.value [blk] := min (0.99999, pDemReg^.aPrioriPPR_adjusted.value [blk] * factor)
				else
					for ind := poolFrom to kMaxNbChildren do
						pDemReg^.aPrioriPPR_adjusted.value [ind] := min (0.99999, pDemReg^.aPrioriPPR_adjusted.value [ind] * factor);
			end;
			Inc (iterFec);
			simulatePPR;
		end;
		nPasses := iterFec;
		{rebuild from the best pass when the last one was not it: the same random numbers give
		 exactly the tables of that pass}
		if (bestIteration <> iterFec) then begin
			for ind := 0 to kMaxNbChildren do
				pDemReg^.aPrioriPPR_adjusted.value [ind] := bestPPR [ind];
			simulatePPR;
		end;
		memoWriteLn (['PPR adjustment by parity, cohort ', pDemReg^.yearOfBirth.value, ': pass ', bestIteration, ' of ', nPasses,
				' kept; parities 0 to ', poolFrom - 1, ' adjusted one by one, ', poolFrom, ' and above together']);
		SetLength (bestPPR, 0);
	end;

	{a set of adjusted ratios, simulated with the random numbers of the first simulation and
	 scored, for the comparison of the two searches}
	procedure evaluatePPR (const ppr: array of double; out r: array of double; out sc, ctfrGap: double);
	var
		ind: longint;
		w, tl: array [0..kMaxNbChildrenCalc] of double;
		within: boolean;
	begin
		for ind := 0 to kMaxNbChildren do
			pDemReg^.aPrioriPPR_adjusted.value [ind] := ppr [ind];
		simulatePPR;
		pprResults (poolFrom, r, w);
		pprScore (r, w, tl, sc, within);
		ctfrGap := abs (computeTFRfromPPRs (pDemReg^.aPrioriPPR_result) - targetCTFR);
	end;

	{what the kept ratios leave unreached, and why, from the tables in place}
// >>> Claude 2026-11-18 start  KF-228 CLOSED-HIGH
	{KF-228, decided on 18 November 2026. Births happen only within a union, so the ratio of parity 0
	 can be out of reach: with R2-cohorts.txt (cohorts 1968 to 1988) it was in every cohort, for
	 instance 1958 reached 0.880 for 0.900 asked and 1978 0.826 for 0.858. The targets of the cohort
	 file are the author's own reading of the data; he lowers them to values the program can reach.
	 This procedure is what tells him which ones are out of reach.}
// <<< Claude 2026-11-18 end
	procedure reportUnreached (out nOut: longint);
	var
		blk: longint;
		r, w: array [0..kMaxNbChildrenCalc] of double;
		tl: double;
	begin
		nOut := 0;
		pprResults (poolFrom, r, w);
		for blk := 0 to poolFrom do begin
			if (w [blk] <= 0) then continue;
			tl := pprTolerance (tgt [blk], w [blk]);
			if (abs (r [blk] - tgt [blk]) <= tl) then continue;
			Inc (nOut);
			if (r [blk] < tgt [blk]) and pprBlockAtNaturalLimit (blk) then
				why := ' cannot be reached with these settings: nobody stops by choice and the simulation gives ' +
						str_float (r [blk]) + '. Check the age at union, the waiting times, sterility, separation and mortality'
			else
				why := ' was not reached by the search: the simulation gives ' + str_float (r [blk]) +
						' with a tolerance of ' + str_float (tl);
			memoWriteLn (['===> WARNING: cohort ', pDemReg^.yearOfBirth.value, ', parity progression ratio ', blk, strIfPooled (blk, poolFrom),
					' asked ', str_float (tgt [blk]), why]);
			reportFailure (chk_fer_pprTarget, ['cohort ', pDemReg^.yearOfBirth.value, ', parity ', blk, strIfPooled (blk, poolFrom),
					', asked ', tgt [blk], ', simulated ', r [blk], ', adjusted ', pDemReg^.aPrioriPPR_adjusted.value [blk]]);
		end;
	end;


	begin {computeGenFert}
	collectReportIntervals := g_GENPARAM.FERTILITY.value and (not isInitFertility) and (not g_silentMode);
try
	if not g_GENPARAM.FIXED_FERTILITY.value then
		findCorrectPropSeparation(randomGenerator, pDemReg, objUnionTable, objOutputFert, @computeGenFertData);
except
	on E: Exception do begin
	raise;
	end;
end;
	{the state of the generator before the first simulation, for the search below (3)}
	randomGenerator.getState (randomStateBefore);
	idWomanBefore := idWomanTemp;
try
		init_fecGen (randomGenerator, g_silentMode, collectReportIntervals, pDemReg, @computeGenFertData, objUnionTable, objOutputFert, idWoman);
except
	on E: Exception do begin
	raise;
	end;
end;

		compute_fecGen_tables(pDemReg, @computeGenFertData, objUnionTable);

		if 	isInitFertility and
			((g_GENPARAM.PPR_TARGET.value and not pDemReg^.adjustedValues) or
			(g_GENPARAM.FORCE_PPR_TARGET.value)) then begin
		// adjust a priori PPR in order to get them closer to the input values
		// we do it only in a few passes but do not iterate until converging, like we do for separation risk
			
			{THE SEARCH FOR THE ADJUSTED PARITY PROGRESSION RATIOS. The ratios asked for (aPrioriPPR)
			 are the targets. The adjusted ratios are the probabilities of going on to the next birth
			 that the simulation uses; sterility, the end of the union, death and the end of the fertile
			 ages bring the simulated ratios below them. Two searches are available (PPR_ADJUST_METHOD):
			 searchByTotal, the one used until 17 November 2026, and searchByParity, described here.

			 (1) Parity by parity. The simulated ratio at parity n depends on the adjusted ratios of
			 parities 0 to n, never on the higher ones, so each pass corrects every parity by the ratio
			 of its target to its result, and the passes settle the parities from the bottom up. A pass
			 is judged on every parity, not on the total fertility, where errors of opposite sign
			 cancelled. A parity within its sampling error (twice the standard error of a proportion
			 among the women who reached that parity) is left as it is, so the search does not chase
			 noise. The search stops when every parity is within, or after kMaxIterationsPPR passes, and
			 the best pass is kept: the one whose worst parity is nearest to its target, in tolerances.

			 (2) Pooling. From the first parity reached by fewer than kMinWomenOwnPPR women of the
			 calibration sample (poolFrom, chosen once, from the first simulation), the parities are too
			 thinly populated to be adjusted one by one. They are adjusted together, on the mean
			 progression ratio a(m+) = F(m+1)+ / F(m+), where F(n+) is the number of women who reached
			 parity n or more (Devolder 2018, equation 5): the target is computed from the ratios asked
			 for, the result from the simulation, and one factor is applied to every adjusted ratio from
			 poolFrom up, which keeps the shape of the ratios asked for.

			 (3) The same random numbers in every pass. The generator is put back to the state it had
			 before the first simulation, so two passes differ by their parameters and not by chance.

			 (4) What cannot be reached is said, whichever search ran. A parity that ends outside its
			 tolerance while its adjusted ratio is at the biological limit (nobody stops by choice) is
			 out of reach with these settings: a late age at union, long waiting times, sterility,
			 separation or mortality. The log and verification.txt say so, parity by parity, and they
			 also report a parity the search did not bring within its tolerance.

			 With PPR_ADJUST_METHOD = 2 both searches run from the same starting values; the two sets of
			 adjusted ratios they settle on are then simulated with the same random numbers (those of
			 the first simulation) and compared parity by parity, and the one whose worst parity is
			 nearer to its target, in tolerances, is kept. The log gives the comparison.}
			targetCTFR := computeTFRfromPPRs (pDemReg^.aPrioriPPR);
			poolFrom := pprPoolFrom;
			pprTargets (poolFrom, tgt);
			passes1 := 0;
			passes2 := 0;
			case g_GENPARAM.PPR_ADJUST_METHOD.value of
				kPPRMethodByTotal: begin
					searchByTotal (passes1);
					methodUsed := 'by total fertility';
				end;
				kPPRMethodBoth: begin
					SetLength (startPPR{%H-}, kMaxNbChildren + 1);
					SetLength (ppr1{%H-}, kMaxNbChildren + 1);
					SetLength (ppr2{%H-}, kMaxNbChildren + 1);
					for ind := 0 to kMaxNbChildren do
						startPPR [ind] := pDemReg^.aPrioriPPR_adjusted.value [ind];
					searchByTotal (passes1);
					for ind := 0 to kMaxNbChildren do
						ppr1 [ind] := pDemReg^.aPrioriPPR_adjusted.value [ind];
					{back to the start: the starting ratios and the tables of the first simulation}
					for ind := 0 to kMaxNbChildren do
						pDemReg^.aPrioriPPR_adjusted.value [ind] := startPPR [ind];
					simulatePPR;
					searchByParity (passes2);
					for ind := 0 to kMaxNbChildren do
						ppr2 [ind] := pDemReg^.aPrioriPPR_adjusted.value [ind];
					evaluatePPR (ppr1, r1, score1, gap1);
					evaluatePPR (ppr2, r2, score2, gap2);
					memoWriteLn (['PPR searches compared, cohort ', pDemReg^.yearOfBirth.value,
							', on the same random numbers. By total fertility: ', passes1, ' passes, worst parity ',
							str_float (score1), ' tolerances from its target, total fertility ', str_float (gap1),
							' from the target. By parity: ', passes2, ' passes, worst parity ', str_float (score2),
							' tolerances, total fertility ', str_float (gap2), '.']);
					for blk := 0 to poolFrom do
						memoWriteLn (['   parity ', blk, strIfPooled (blk, poolFrom), ': target ', str_float (tgt [blk]),
								', by total fertility ', str_float (r1 [blk]), ' (adjusted ', str_float (ppr1 [blk]),
								'), by parity ', str_float (r2 [blk]), ' (adjusted ', str_float (ppr2 [blk]), ')']);
					{the tables in place are those of ppr2, evaluated last}
					if (score1 < score2) then begin
						evaluatePPR (ppr1, r1, score1, gap1);
						methodUsed := 'by total fertility, the better of the two';
					end else
						methodUsed := 'by parity, the better of the two';
					SetLength (startPPR, 0);
					SetLength (ppr1, 0);
					SetLength (ppr2, 0);
				end;
				else begin
					searchByParity (passes2);
					methodUsed := 'by parity';
				end;
			end;
			pDemReg^.adjustedValues := true;
			reportUnreached (nOutside);
			distanceCTFR := abs (computeTFRfromPPRs (pDemReg^.aPrioriPPR_result) - targetCTFR);
			memoWriteLn (['PPR adjustment, cohort ', pDemReg^.yearOfBirth.value, ': ratios kept ', methodUsed, '; ',
					strIfAll (nOutside), '; cohort total fertility ', str_float (distanceCTFR), ' from the target of ', str_float (targetCTFR)]);
 
 			pDemReg^.CTFR.value := computeTFRfromPPRs (pDemReg^.aPrioriPPR);
 			pDemReg^.CTFR_adjusted.value := computeTFRfromPPRs (pDemReg^.aPrioriPPR_adjusted);
 			CTFR_result := computeTFRfromPPRs (pDemReg^.aPrioriPPR_result);
 			
			if g_GENPARAM.TALKATIVE.value then
				memoWriteLn (['result for: ', pDemReg^.yearOfBirth.value]);
		   	for ind := 0 to kMaxNbChildrenCalc do begin
				c := pDemReg^.aPrioriPPR.value[ind];
  				a := pDemReg^.aPrioriPPR_adjusted.value[ind];
  				// This are the values computed in a previous step
  				// First parityProgressionRatio value is for transition to union, so we add 1 to index
  				b := pDemReg^.parityProgressionRatio[ind+1, everInUnion];
				ind1 := ind + 1;
				if g_GENPARAM.TALKATIVE.value then
  					memoWriteLn (['p', ind, '->', ind1, ' Tgt: ', c, ' adj: ', a, ' res: ', b]);
  			end;
  			memoWriteLn (['Iterated CTFR value for cohort: ', pDemReg^.yearOfBirth.value, ', CTFR tgt: ', pDemReg^.CTFR.value, ' adj: ', pDemReg^.CTFR_adjusted.value, ' res: ', CTFR_result]);
			{the first nine parity progression ratios of women ever in union: asked for, given to the
			 simulation at the end of the search, and obtained from it, with the number of women at the
			 parity the ratio starts from and the sampling tolerance the search worked to. The parities
			 from poolFrom up, marked with a star, were adjusted together on their mean ratio, so it is
			 that mean and not each ratio that is expected to come back.}
			poolFromShown := pprPoolFrom;
			memoWriteLn (['Parity progression ratios of cohort ', pDemReg^.yearOfBirth.value, ', women ever in union:']);
			memoWriteLn (['  parity      asked  adjusted  simulated  difference  women  tolerance']);
			for ind := 0 to min (8, kMaxNbChildrenCalc - 1) do begin
				c := pDemReg^.aPrioriPPR.value[ind];
				a := pDemReg^.aPrioriPPR_adjusted.value[ind];
				b := pDemReg^.parityProgressionRatio[ind+1, everInUnion];
				if (ind >= poolFromShown) then starShown := '*' else starShown := ' ';
				memoWriteLn ([Format ('  %d -> %d%s %9.4f %9.4f %10.4f %11s %6d %10.4f',
						[ind, ind + 1, starShown, c, a, b, FormatFloat ('+0.0000;-0.0000;0.0000', b - c), pDemReg^.completeFertility [ind, everInUnion],
						 pprTolerance (c, pDemReg^.completeFertility [ind, everInUnion])])]);
			end;
			if (poolFromShown <= 8) then
				memoWriteLn (['  * adjusted together from parity ', poolFromShown, ' up, on their mean ratio (fewer than ',
						kMinWomenOwnPPR, ' women at the parity)']);
		end;
		
		if g_GENPARAM.FERTILITY.value and not g_silentMode then
			write_fecGen_tables(
				pDemReg,
				objUnionTable, objOutputFert, @computeGenFertData
			);

	end; {computeGenFert}

	procedure calcGrowthRate (pDemReg: pStructDemographicRegimeSettings; objUnionTable: TUnionTable);
		var
			ageWomen: FecundAges;
			sum, tnr, Total_NetFertility: double;
            fWomen: double;
	begin
		pDemReg^.r := intrinsicRate (pDemReg, objUnionTable);

		sum := 0;
		tnr := 0.0;
		screenFileWriteLn(cStringOf(['======================================================================']));
		screenFileWriteLn(cStringOf(['Net general fertility by age']));
		for ageWomen := kMinAgeFert to kMaxAgeFert do
			begin
				Total_NetFertility := objUnionTable.pGenFert^[0, any, endedAge50, ageWomen] * pDemReg^.mortalityInfo.survivalAdult_women[ageWomen];
				tnr := tnr + Total_NetFertility * pDemReg^.dp[propWomenAtBirth].value;
				screenFileWriteLn(cStringOf([ageWomen, tab, Total_NetFertility]));
				pDemReg^.distribStableFert^[ageWomen] := Total_NetFertility * exp(-pDemReg^.r * (ageWomen + 0.5));
				sum := sum + pDemReg^.distribStableFert^[ageWomen];
			end;
		if (sum > 0) then begin
			pDemReg^.distribStableFert^[kMinAgeFert] := pDemReg^.distribStableFert^[kMinAgeFert] / sum;
			for ageWomen := kMinAgeFert + 1 to kMaxAgeFert do begin
				pDemReg^.distribStableFert^[ageWomen] := pDemReg^.distribStableFert^[ageWomen - 1] + pDemReg^.distribStableFert^[ageWomen] / sum;
			end;
		end else
			writeAndWaitConst (['===> ERROR: cohort ', pDemReg^.yearOfBirth.value,
					': no birth at any age, so the stable age distribution of mothers cannot be computed']);
		{sum: sex ratio at birth}
		if (sum > 0) then
			sum := 1.0 / sum;

		pDemReg^.distribStableFert^[kMaxAgeFert] := 1.0;
		
		ageWomen := kMaxAgeFert;
		while (pDemReg^.distribStableFert^[ageWomen] = pDemReg^.distribStableFert^[ageWomen - 1]) do
			begin
				pDemReg^.distribStableFert^[ageWomen] := 1.0;
				ageWomen := ageWomen - 1;
			end;
		screenFileWriteLn(cStringOf(['Growth rate (per thousand): ', tab, 1000.0 * pDemReg^.r, tab, 'Net reproduction rate: ', tab, tnr]));
	end;

	procedure calcFecGenNuptMas (
								randomGenerator: TRandomNumberGenerator;							
								pDemReg: pStructDemographicRegimeSettings;
								objOutputFert: TOutputFertility;
								objUnionTable: TUnionTable;
								computeDemReg: boolean;
								var idWoman: longint;
								isInitFertility: boolean = false);
	begin
try
		screenFileWriteLn('General fertility, with survival of the mother up to 50 years after the birth of ego');

		adjustContraception (pDemReg);
		writeSMAM(pDemReg);

		pDemReg^.DF_apriori := compute_aprioriDF(pDemReg);
		if computeDemReg then begin
			computeGenFert(randomGenerator, pDemReg, objOutputFert, objUnionTable, idWoman, isInitFertility);
			calcGrowthRate (pDemReg, objUnionTable);
		end;
		
except
	on E: Exception do begin
	raise;
	end;
end;
	end;

end.
