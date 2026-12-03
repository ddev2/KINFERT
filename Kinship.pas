{$I Defines.pas}
unit Kinship;
interface
uses
	{$IFDEF UNIX}
	cthreads,
	{$ENDIF}
    Classes,
	Math, SysUtils, Typinfo,
	{$IFDEF VerboseProfiler}Profiler,{$ENDIF}
    StringOfLib, Declarations, Parenthood, DemographicRegime, Fertility, FertilityRuntime, Inheritance, Nuptiality, Mortality,
	EducationalLevel, RandomNumbers, Utilities, Init, StringResources, Verification;
var
	gAllBirths: array of longint;
    g_endInitMotherhood: boolean;
	// Birth cohorts of egos or egos' ancestors to be simulated by the backward algorithm:
	// they are the years of births of egos as simulated by their possible mothers
	// as well as the years of births of egos' parents as simulated by their possible grand mothers
	// (we go upward for two generations only)
	gFirstCohortAncestorsChildren, gLastCohortAncestorsChildren: longint;
	// Birth cohorts of women possible mothers or grand mothers of egos
	gFirstCohortWomen, gLastCohortWomen: longint;
	// Birth cohorts of women possible brides or grand mothers of egos
	gFirstCohortBrides, gLastCohortBrides: longint;
	// Birth cohorts of grooms simulated in the backward algorithm
	gFirstCohortGrooms, gLastCohortGrooms: longint;
	// year range for unions with brides
	gFirstYearUnions, gLastYearUnions: longint;
	
	// When using the backward algorithms of BACKFOR and CAMSIM (various versions)
	{These five are set from MOTHER_ALGORITHM and CAMSIM_1993_ANY_AGE_UNION by
	 applyMotherAlgorithm, which initMotherhood calls before it allocates anything, and from
	 the checkboxes of the Utiles form when the configuration file said nothing about the
	 algorithm. They must not change between the pre-simulation and the kinship stage: the
	 first two of them decide whether the index each alternate algorithm reads is built at
	 all.}
	gBACKFOR_mode: boolean = false;
	gBACKFOR_mode_pure: boolean = false;
	gCAMSIM_1987: boolean = false;
	gCAMSIM_1993: boolean = false;
	gCAMSIM_1993_unbounded: boolean = true;
	gBACKFOR_women, gBACKFOR_nTries: longint;
	gWriteTableToScreen: boolean = false;
	
	{The following arrays record the number of access to the range arrays for children, brides, grooms,
	etc, by birth or calendar year, in order to check whether the ranges of years used are wide enough.
	In order to do that, these arrays use wider ranges of years (plus or minus kStateRangeLengthLimit),
	so that we can check whether we need a wider range for each of the preceding ones}
	{In fact we will use only the arrays for Children (by year of birth) and Grooms (by year of birth and age at union).
	Tracking mothers, brides and year of union was useful in alternate and now obsolete versions of the algorithm}
	{Both are now kept by generation as well as by cohort. The first index is the row that holds
	 one generation, from the great grandchildren to the great grandparents, see kinGeneration
	 and kinGenerationRow in Declarations; the second is the cohort over the widened range.
	 Pooling the generations made these two charts very hard to read: the lookups for ego fall
	 in the cohorts being simulated, those for the parents, the grandparents and the great
	 grandparents roughly one, two and three mean ages at childbearing earlier, and those for
	 the children and the grandchildren as much later. The sum of seven such curves has no
	 natural reading. Kept apart, each curve is the cohort distribution of one generation, and
	 the point mass at ego's own cohort is visible as such.
	 The descendants have their own rows rather than being counted with ego. On the groom side
	 they are most of what is looked up, since the men whose unions are simulated are ego's own
	 line, the siblings and the descendants, so folding them into ego put three quite different
	 cohort distributions into one curve.
	 The lower margin is wider than kStateRangeLengthLimit for children, because the deepest
	 ascendants are looked up several generations before the first cohort of the range; see
	 gChildStateMarginBelow.}
	gStateChildren, gStateGrooms: array of arrayOfLongint;
	{The question these charts exist to answer is not how many lookups were made but whether
	 each one found what it asked for: whether a child, or an ascendant of a child, found a
	 mother in its own birth cohort, and whether a man found a bride of the cohort and age at
	 union he was looking for. A search that misses is answered from a neighbouring cell, so the
	 relative is drawn from a slightly different regime, and the number of years between what
	 was asked for and what was used is the size of the error.
	 Three arrays for each search, all with the geometry of gStateChildren and gStateGrooms
	 respectively, first index the generation, second the cohort the search was keyed by:
	   ...Search       one count per search made;
	   ...SearchMiss   the searches answered from another cell;
	   ...SearchYears  the sum of the distances in years, so that the mean distance per search
	                   can be drawn beside the share that missed.}
	gMotherSearch, gMotherSearchMiss, gMotherSearchYears: array of arrayOfLongint;
	gBrideSearch, gBrideSearchMiss, gBrideSearchYears: array of arrayOfLongint;
	{The groom index is indexed by cohort AND by age at union, so a one dimensional count
	 by cohort cannot tell a shortage concentrated at particular ages at union from one
	 spread evenly across them. gStateGroomsByAge keeps both dimensions.
	 Unlike gStateGrooms, which lookInRange fills on the READ side with queries that were
	 clamped into the range, this one is filled by addGroomsInfo on the WRITE side, with
	 every union the simulation actually produced, whether or not it could be indexed. That
	 is the quantity N35 is about: what the kinship reconstruction never gets to see.
	 First index: cohort of the groom, over the range widened by kStateRangeLengthLimit on
	 each side, as gStateGrooms is, and clamped into that span at the two ends.
	 Second index: the band his age at union falls in, see kGroomAgeBandFirst.}
	gStateGroomsByAge: array of array of longint;
	{THE TWO POOLS, DRAWN AS MAPS
	 The kinship reconstruction asks two questions of what the pre-simulation built, and each
	 is answered from an index with a shape of its own.
	   the birth index   a child, or an ascendant of a child, asks for a woman who gave birth
	                     in the child's own year. The index is keyed by the year of the birth,
	                     and what it carries for that year is a list of births, one entry per
	                     birth, each of a woman of a known cohort.
	   the bride index   a man asks for a woman who entered a union with a man of his cohort at
	                     his age at union. That index is keyed by the two together.
	 The five arrays below describe those indexes as maps, so that the Children-Grooms tab can
	 draw them. Each is a cohort by age table:
	   gPoolMotherSupply  births the index holds, by year of the birth and age of the mother
	   gPoolMotherChosen  how often each of those cells was drawn from
	   gPoolBrideSupply   women the index holds, by cohort of the groom and his age at union
	   gPoolBrideChosen   how often each of those cells was drawn from
	   gPoolBrideMissed   how often a cell was asked for and found empty, so that the search
	                      had to move to a neighbouring age at union
	 They are statistics and nothing reads them back into the model. They are kept after the
	 indexes themselves are freed, because the graph window is opened once the run is over, and
	 they cost (cohorts times ages) longints each, which is some tens of kilobytes.
	 The supply cells are filled in the main thread, as the indexes are built. The chosen and
	 missed cells are filled from the worker threads while the kinship is built, so they are
	 incremented atomically.
	 First index: the cohort, counted from gPoolMotherFirstCohort or gPoolBrideFirstCohort.
	 Second index: the age, counted from kMinAgeFert for the mothers and from kMinAgeUnion_men
	 for the grooms.}
	gPoolMotherSupply, gPoolMotherChosen: array of arrayOfLongint;
	gPoolBrideSupply, gPoolBrideChosen, gPoolBrideMissed: array of arrayOfLongint;
	gPoolMotherFirstCohort: longint = 0;
	gPoolBrideFirstCohort: longint = 0;
	{How far outside the groom cohort range the run actually went, filled by addGroomsInfo
	 and reported once at the end of initMotherhood. The counts say how many unions could
	 not be indexed; the shortfalls say by how many years the range would have to widen to
	 take them all.}
	gGroomUnionsSeen: longint = 0;
	gGroomCohortSkipped: longint = 0;
	gGroomShortfallBelow: longint = 0;
	gGroomShortfallAbove: longint = 0;
	gChildrenSeen: longint = 0;
	gChildrenSkipped: longint = 0;
	gChildShortfallBelow: longint = 0;
	gChildShortfallAbove: longint = 0;
	{The READ side for children, which is the measure that matters. selectMother always
	 looks for a mother in [gFirstCohortAncestorsChildren, gLastCohortAncestorsChildren]
	 even when the child was born outside it, so a query outside the range is answered from
	 a neighbouring cohort's mothers. Under a stable population that substitution is exact,
	 since every cohort has the same regime; under variable rates it means the mother is
	 drawn from a different fertility regime than the one the child belongs to, and the
	 distance in years is how wrong it can be.}
	{brides, write side: a woman born outside the bride cohort range contributes none of
	 her unions to the bride index, silently. Same class as N35 on the groom side.}
	gBrideWomenSeen: longint = 0;
	gBrideWomenSkipped: longint = 0;
	gBrideShortfallBelow: longint = 0;
	gBrideShortfallAbove: longint = 0;
	gChildLookupsSeen: longint = 0;
	gChildLookupsClamped: longint = 0;
	gChildClampWorst: longint = 0;
	// OBSOLETE
	gStateBrides, gStateMothers, gStateYearUnions: array of longint;
	gAgeChildbearing, gAgeChildbearingBACKFOR, gAgeChildbearingBACKFOR_post: array [FecundAges] of longint;
	// set of cohorts for which we simulate the kinship
	gCohortSet: setCohorts;
	// count of feminine egos who reach 50 years of age by number of offsprings
	// 0 to 49 are the number of women having 0, 1, ..., 49 children
	// 50 is the total number of women
	gChildren: array of array of longint; // MADE THREAD SAFE (using InterlockedIncrement)
	
const
	// when looking at mothers, brides or year of unions, we may have a lot of values out of range
	// when accessing the RangeXXXX arrays.
	// we keep track of that through the statesXXXX arrays which record the index values used
	// when accessing RangeXXXX arrays. RangeXXXX arrays each have a range of possible values for the index.
	// stateXXXX arrays have a wider range of values, with kStateRangeLengthLimit more on the left and on the right
	// That way we know whether RangeXXXX ranges are too short and should be extended
	kStateRangeLengthLimit = 30;
	{Age at union of the groom, in bands, for gStateGroomsByAge. Six bands keep the chart
	 readable while separating the young and the old unions, which are the ones that push a
	 groom cohort outside the range. kGroomAgeBandFirst gives the lower bound of each band;
	 the last band runs to kMaxAgeUnion_men.}
	kNbGroomAgeBands = 6;
	kGroomAgeBandFirst: array [0..kNbGroomAgeBands-1] of longint = (0, 20, 25, 30, 35, 45);
var
	{margins actually used by gStateChildren and gStateGrooms, in years below the first cohort of
	 the index and above the last. Set in initMotherhood from the depth of the kinship tree the
	 kin set requires: one mean age at childbearing per generation, below for the ascendants and
	 above for the descendants. Declared here rather than beside the two arrays because
	 kStateRangeLengthLimit is only in scope from this point on.}
	gChildStateMarginBelow: longint = kStateRangeLengthLimit;
	gChildStateMarginAbove: longint = kStateRangeLengthLimit;
	gGroomStateMarginBelow: longint = kStateRangeLengthLimit;
	gGroomStateMarginAbove: longint = kStateRangeLengthLimit;
	{deepest ascendant generation the current kin set requires, from maxAscendantGeneration}
	gMaxGenerationSimulated: longint = 0;
	{Sets the five algorithm flags from MOTHER_ALGORITHM and CAMSIM_1993_ANY_AGE_UNION when the
	 configuration file gave the algorithm, and the other way round when it did not, so that
	 whichever of the two said it, the parameter written to a dumped configuration file is the
	 algorithm that actually ran. initMotherhood calls it before it allocates anything.}
	procedure applyMotherAlgorithm;
	{The name of the algorithm in force, as str_motherAlgorithm spells it}
	function motherAlgorithmInForce: longint;
	procedure initMotherhood (randomGenerator: TRandomNumberGenerator);
	procedure disposeMotherhood;
	procedure disposeMotherhood_DemReg;
	{What the pool of women and its indices occupy, structure by structure, in the log}
	procedure memoryReportPool;
	procedure survivalParents (randomGenerator: TRandomNumberGenerator; cohort: longint; writeAges, writeSurvival: boolean);
	procedure setInfoParents;
	procedure setKinshipToSimulate (kinToSimulate: KinSetType; writeIt: boolean = false);
	function kinWithImplied (kinSelected: KinSetType): KinSetType;
	procedure initComputeStatesKinship (sCohorts: setCohorts);
	function simulateKinship (randomGenerator: TRandomNumberGenerator; cohortToSimulate: longint; loopPhase: loopTypes): boolean;
	procedure computeStatesKinship;
	procedure computeMenWomen2WaysTable;
	function readDemocareFile (path, filename: string): boolean;
	procedure setChildren (pMain, pKinOf: pRelativeType; kinTypeChild, kinTypeGrandChild: KinTypes);
	procedure setPartners (pMain, pKinOf: pRelativeType; kinTypeChild, kinTypeGrandChild: KinTypes);
	function byUnion (pEgo, pRelative: pRelativeType): boolean;
	function getNumChildren (pRelative: pRelativeType): longint;
	function getChildFromRelative (pRelative: pRelativeType; ind: longint): pRelativeType;
	procedure addToCohortSet (cohort: longint; var sC: setCohorts);
var
	gViewFromEgo: longint = 0;
	gViewToEgo: longint = 0;
	gViewEgos: array of longint;
	gIndEgo: longint = 0;
implementation
{$IFDEF LAZARUS_GUI}
	uses LazUtiles;	{the range of families of the Debug window}
{$ENDIF}
	const
		kMaxAgeUnionMale = 71;
		// value used to grow RangeBirthsXXX arrays by SetLength
		kSetLengthBirths = 50;
		// value used to grow RangeBridesXXX arrays by SetLength
		kSetLengthBrides = 50;
		// value used to grow RangeGroomsXXX arrays by SetLength
		kSetLengthGrooms = 50;
		// value used to grow RangeYearUnionXXX arrays by SetLength
		kSetLengthUnions = 50;
		// value used to grow gBig_ArrayWomen by SetLength
		kSetWomen = 1000;
		kDKMaxAge = 110;	{the last age of the rate tables of DemoKin and Socsim}
		kDKMaxParity = 5;	{the parity classes 0 to 5, the last open}
	Type
		CohortDataType = record
			pDemReg: pStructDemographicRegimeSettings;
			nWomen, cohort: longint;
		end;
		
		pThreadCohortDataArray = ^ThreadCohortDataArray;
		ThreadCohortDataArray = record
			arrayOfData: array of CohortDataType;
			womenType: string;
			womenCollection: TPersonMemoryManager;
		end;
		pThreadCohortData = ^ThreadCohortData;
		ThreadCohortData = record
			pDemReg: pStructDemographicRegimeSettings;
			nWomen, cohort: longint;
			womenType: string;
			womenCollection: TPersonMemoryManager;
		end;
		TBigCohortsWomenSet = class(TThread)
		private
			FAFinished: boolean;
			myThreadNumber: longint;
			myData: ThreadCohortDataArray;
            myRandomGenerator: TRandomNumberGenerator;
            MyWomenCount: longint;
		public	
			Constructor Create(CreateSuspended : boolean; pData: pThreadCohortDataArray; ind: longint); overload;
            Destructor Destroy (); override;
			procedure Execute; override;
			property AFinished: boolean read FAFinished write FAFinished;
		end;
		TCohortWomenSet = class(TThread)
		private
			FAFinished: boolean;
			myThreadNumber: longint;
			myData: ThreadCohortData;
			myRandomGenerator: TRandomNumberGenerator;
		public	
			Constructor Create(CreateSuspended : boolean; pData: pThreadCohortData; ind: longint); overload;
			Destructor Destroy(); override;
			procedure Execute; override;
			property AFinished: boolean read FAFinished write FAFinished;
		end;
		pEgoTreeData = ^EgoTreeData;
		EgoTreeData = record
			yearOfBirthEgo: longint;
		end;
		TSimulEgoTree = class(TThread)
		private
			FAFinished: boolean;
			myExecuteIt: boolean;
			myThreadNumber: longint;
			pMyData: pEgoTreeData;
			myTotalKinCount: longint;
			pMyEgos: arrayOfRelatives;
			myNumTreesStored: longint;
			myRandomGenerator: TRandomNumberGenerator;
			myFailed: boolean;
			myErrorMessage: string;
			
		public
			tCompute, tWrite, tSetup: TDateTime;
			Constructor Create(pData: pEgoTreeData; ind: longint; maxNumTrees: longint); overload;
			Destructor Destroy; override;
			procedure Terminate; overload;
			procedure initTrees (num: longint);
			procedure Execute; override;
			procedure CleanUp;
			function Simulate(numEgos: longint): boolean;
			function meanNumberOfKin: double;
			function UpdateKinNumber (offsetNumber: longint): boolean;
			{read through GetAFinished, which adds the read barrier the main thread
			 needs before it uses the trees of a finished batch}
			function GetAFinished: boolean;
			property AFinished: boolean read GetAFinished write FAFinished;
		end;
		arrayOfSimulEgoTree = array of TSimulEgoTree;
		
		TSimulEgoTreeCleanUp = class(TThread)
		private
			myObjs: array of TSimulEgoTree;
			myThreadsUsed: longint;
		public
			Constructor Create(objs: arrayOfSimulEgoTree; nThreadsUsed: longint); overload;
			Destructor Destroy; override;
			procedure Execute; override;
		end;
				
		personsOrBirths = (cf_persons, cf_births);
		catUnion = (cu_person, cu_firstUnion, cu_firstSeparation, cu_firstWidowhood,
					cu_secondUnionAfterSeparation, cu_secondUnionAfterWidowhood);
		catMulti = (cm_person, cm_firstUnion, cm_firstSeparation, cm_firstWidowhood,
					cm_secondUnionAfterSeparation, cm_secondUnionAfterWidowhood,
					cm_death_single, cm_death_firstUnion, cm_death_firstSeparation, cm_death_firstWidowhood,
					cm_death_secondUnionAfterSeparation, cm_death_secondUnionAfterWidowhood);
		KinshipInfo = record
			pEgo: pRelativeType;
			nKin: longint;
		end;
		arraySexCatUnionAgeType = array [Sex] of array [catMulti] of array [agesLife] of longint;
		arraySexCatUnionDurationType = array [Sex] of array [catMulti] of array [durationsUnion] of longint;
		resMultipleType = (mu_never, mu_FirstWidowhood, mu_FirstSeparation, mu_SecondUnionWidowhood, mu_SecondUnionSeparation);
		arrayMultipleType = array [Sex] of array [resMultipleType] of double;
		
		{column order of the DemoCare individual file, as written by header_democare and writeKinDemoCare.
		 The short layout stops after dt_ego; the extended layout writes all of them.}
		DemocareTypes = (dt_idFamily, dt_id,dt_sex,dt_age,dt_ageDef,dt_status,dt_tickIn,dt_tickOut,dt_ego,dt_partnershipStatus,dt_cohort,dt_cohortRegDem,dt_relative,dt_alliance,dt_ageAtTickZero,dt_nChildren);
	var
		gThisIsNotAnArrayOfBrides: boolean = true; // this is a mothers' array!!
		
        gMyThreadObjects: array of TSimulEgoTree; // for multithreading when simulating kinship
        gNumThreadsUsed: longint = 0;
	var
gCheckRelativesCount: longint = 0;
gIndMother: longint = 0;
		// DemoCare file does not have info for ego's mother or father so 'g_InfoParents' keeps track of that...
		// if false then we don't keep track of info about parents and siblings
		g_InfoParents: boolean = true;
		{first family number and first individual number of the cohort being written:
		 they keep the numbering unique across the cohorts that share one output file}
		gFirstFamilyInFile: longint = 0;
		gFirstRelativeInFile: longint = 0;
		gIndividualsInFile: longint = 0;
		// Arrays used for computing fertility and nuptiality levels from kin networks in order to check the results
		// 1. Fertility by age for egos' mothers, taking the sex of ego into account
		g_fertilityEgoMothers: array of array [Sex] of array [personsOrBirths] of array [FecundAges] of longint; // MAIN THREAD
		// 2. Fertility by age of egos with at least one child, for comparison sake with egos' mother fertility
		g_fertilityEgosWithAtLeastOneChild: array of array [Sex] of array [personsOrBirths] of array [FecundAges] of longint; // MAIN THREAD
		// 3. Distribution of number of children of egos' mothers, taking the sex of ego into account
		g_NumChildrenEgoMothers: array of array [Sex] of array [DistribChildren] of longint; // MAIN THREAD
		// 4. Fertility by age of egos, for computing age rates
		g_fertilityEgos: array of array [personsOrBirths] of array [Sex] of array [FecundAges] of longint; // MAIN THREAD
		// 5. Distribution of number of children of egos, taking her/his sex into account
		g_NumChildrenEgos: array of array [Sex] of array [DistribChildren] of longint; // MAIN THREAD
		{The two sums that give the fertility of the mothers of egos to be expected in a stable
		 population growing at rate r, computed from the birth histories of female egos alive at 50.
		 For each such woman, n is her number of children and S the sum of exp(-r a) over the ages a
		 at which she bore them; g_SibGrowthNum adds n * S and g_SibGrowthDen adds S. The ratio is the
		 target with which TFR1+_egosMother is compared; with r = 0 it equals TFR_Siblings}
		g_SibGrowthNum, g_SibGrowthDen: array of double; // MAIN THREAD
		{The exposure (woman-years) and the births of the female egos by single year of age
		 and parity (the last class open), and their births by sex, from which the input files of
		 DemoKin and Socsim are written. Filled only when one of the two is asked for.}
		gDK_expo, gDK_births: array [0..kDKMaxAge, 0..kDKMaxParity] of double; // MAIN THREAD
		gDK_birthsBySex: array [Sex] of double;
		gDK_nEgos: longint;
		// 6. Fertility by age of egos' first partner, for computing age rates
		g_fertilityEgoPartners: array of array [personsOrBirths] of array [Sex] of array [FecundAges] of longint; // MAIN THREAD
		// 7. Distribution of number of children of egos' first partner, taking her/his sex into account
		g_NumChildrenEgoPartners: array of array [Sex] of array [DistribChildren] of longint; // MAIN THREAD
		// 8. Distribution of number of children of egos by union status at age 50
		g_DistNbChildren: array of arrayNbChildren; // MAIN THREAD
		// 9. Arrays used for computing union formation and separation indicators and frequencies from kin network
		// For computing mean age at first union of ego and their parents 
		g_UnionTable: array of array [Sex] of array [agesUnion] of longint; // MAIN THREAD
		g_UnionTableEgoParents: array of array [Sex] of array [agesUnion] of longint; // MAIN THREAD
		// Table for union formation and separation: we follow only first union formation and separation
		g_Union: array of array [Sex] of array [catUnion] of longint; // MAIN THREAD
		// Count of persons and events for computing the multistate table by for union formation and separation
		g_UnionMultiState: array of arraySexCatUnionAgeType; // MAIN THREAD
		g_UnionDurationMultiState: array of arraySexCatUnionDurationType; // MAIN THREAD
		// old results...
		gAgeFatherAgeSon: array[FatherChildrenState] of longint; // MADE THREAD SAFE (using InterlockedIncrement)
		
	var
		{We simulate the lifecycle of a set of women who could be mothers of ego
		or her/his parents, or even her/his grand parents, when we look for the ancestry of kin.
		First each kin has a mother, who is then linked to a father, then in turn each one
		is attributed a mother in the same stochastic way, then a father, etc
		Then each couple of parents or grand parents may have children than
		will be siblings or aunts and uncles of ego, and those in turn may have children that
		will be nieces/nephews or fist cousins of the representative person (ego)
		This set of women is also useful when looking for brides of kin,
		especially in the case when there are separations and second unions. When we are
		simulating the life of a male kin, we set first an age at first union
		and then the age at union of his bride then in case of a separation, we determine
		an age at second union and again look for a bride, etc. But this woman could have had previous
		unions, so we select a woman from the already
		set of simulated women and we retain her lifecycle up to the age at union with the
		kin we simulate (so we truncate her lifecycle after this age).
		There are two mechanisms to select a bride:
		1. The old one is based on the age of the groom, then the age of the bride which allow determining her year of birth
		2. The new one is based on the range of bride who form an union in a specific year with a groom with a specific age at union. We then select a bride at random and
		we have at a result her age at union, which micmic the mechanism for selecting a mother from her births
		}
// for stable populations, we use a separate array for brides in order to minimize memory
		gBig_ArrayBrides: TPersonMemoryManager; // possible brides // global used in MAIN THREAD only
// Array of possible grooms
// ==> Claude level 8  KF-147 DECISION-LOW
//   KF-147: A pool of grooms, planned and never built
//   gBig_ArrayGrooms is declared and never used. A man enters as the partner of a simulated woman
//   with the one union he was created for; he has no earlier unions or children, and his age at
//   first union is the one the match implied. Building the pool means deciding whose reproductive
//   history is the master when two simulated people form a union. A design decision, documented as a
//   limit in the README.
// <== Claude end
		gBig_ArrayGrooms: TPersonMemoryManager; // possible grooms // global used in MAIN THREAD only
// Array of women who are possible ego's mother or mother of other relatives when simulating ancestry
		gBig_ArrayWomen: TPersonMemoryManager; // possible mothers // global used in MAIN THREAD only
		{The following two arrays keeps track of possible mothers according to
		the year of birth of their children and the age at childbearing}
		g_RangeBirthsNb: array of longint; // global used in MAIN THREAD only
		g_RangeBirthsInfo: array of array of longint; // global used in MAIN THREAD only
		{======== MAIN ALGORITHM USE THESE ARRAYS ==============}
		// BRIDES FOR GROOMS
		{Two arrays to keep track of brides classified by grooms' birth cohort and age at union}
		g_RangeBridesForGrooms_Nb: array of array of longint; // global used in MAIN THREAD only
		g_RangeBridesForGrooms_Info: array of array of array of longint; // global used in MAIN THREAD only
		// one array of statistical nature to keep track of grooms by cohort and age at union with no corresponding bride
		g_RangeBridesForGrooms_NotFound: array of array of longint; // written from the worker threads (using InterlockedIncrement)
		{The rows of g_RangeBridesForGrooms_Info that have enough brides to be drawn from, as row
		 indices, set at the end of initMotherhood by setCoveredGroomRows. Under variable regimes
		 the range of groom cohorts is wider than the cohorts the women can marry, so the rows at
		 its two ends are thin or empty. A groom born outside the covered rows takes his bride
		 from one of the kNearestGroomRows covered rows nearest to his cohort.}
		gFirstCoveredGroomRow: longint = 0;
		gLastCoveredGroomRow: longint = -1;
		gGroomsOutsideCoveredRows: longint = 0;	{counted from the worker threads}
		{======== END ==============}
		{******* ALTERNATE AND OBSOLETE *****}
		{Two more arrays to keep track of possible brides according to year of union and age at union of grooms}
		g_RangeYearUnionsNb: array of array of longint; // global used in MAIN THREAD only
		g_RangeYearUnionsNotFound: array of array of longint; // written from the worker threads (using InterlockedIncrement)
		g_RangeYearUnionsInfo: array of array of array of longint; // global used in MAIN THREAD only
		{******* END *****}
		{******* ALTERNATE AND OBSOLETE *****}
		{Two arrays to keep track of possible brides according to their year of birth
		and age at union}
		g_RangeBridesNb: array of array of longint; // global used in MAIN THREAD only
		g_RangeBridesInfo: array of array of array of longint; // global used in MAIN THREAD only
		{******* END *****}
		{Keep track of mothers according to year of birth of their children, and age at current union (in order to test Le Bras's BACKFOR algorithm)}
		RangeBirthsBACKFORNb: array of array of longint;
		RangeBirthsBACKFORInfo: array of array of array of longint;
		{The following two arrays keeps track of possible mothers according to
		the year of birth of their children, the age at childbearing and the number of births (for CAMSIM1993)}
		CAMSIM_RangeBirthsNb: array [DistribChildrenCalc] of array of longint;
		CAMSIM_RangeBirthsInfo: array [DistribChildrenCalc] of array of array of longint;
		{First union of men by birth cohort, age at union and age at union of bride}
		gMen_Women : array of array of array of longint; // MADE THREAD SAFE (using InterlockedIncrement)
	function getWomanFromBigArray (personInd: longint; arrayMothers: boolean = true): TPersonMemoryBlock;
	begin
		if arrayMothers then begin
			result := gBig_ArrayWomen.getPerson (personInd);
		end else begin
			result := gBig_ArrayBrides.getPerson (personInd);
		end;
		
	end;
	function isChildAlreadyInList (pRelative, pChild: pRelativeType): boolean;
	begin
		result := pRelative^.childrenList.isChildInList (pChild);
	end;
	function getNumChildren (pRelative: pRelativeType): longint;
	begin
		result := pRelative^.childrenList.nbChildren();
	end;
	procedure emptyRelativeChildList (pRelative: pRelativeType);
	begin
		pRelative^.childrenList.Destroy();
		pRelative^.childrenList := TChildList.Create()
	end;
	
	procedure addChildToRelative (pRelative, pChild: pRelativeType);
	begin
		pRelative^.childrenList.addChild (pChild);
	end;
	
	function getChildFromRelative (pRelative: pRelativeType; ind: longint): pRelativeType;
	begin
		result := pRelative^.childrenList.getChild (ind);
	end;
	
	procedure checkEndUnions (pEgo: pRelativeType);
	var
		indUnion, indUnionPartner: longint;
		pUnionInfo: pUnionInfoType;
		pRelative, pPartner: pRelativeType;
        ageEndUnion1, ageEndUnion2: double;
        yearEndUnion1, yearEndUnion2: double;
	begin
		pRelative := pEgo;
		while (pRelative <> nil) do begin
			if not byUnion (pEgo, pRelative) and (pRelative^.typeOfKin <> kt_partner) then begin
				// only ego or ego's kin by blood
				for indUnion := 1 to pRelative^.nUnions do begin
					pPartner := getPartner (pRelative, indUnion);
                    if (pPartner = nil) then continue;
					indUnionPartner := getIndUnion(pPartner, pRelative);
					{getIndUnion returns kNotDefined when the partner
					 does not carry this person as the partner of any of his or her unions, that
					 is when the reciprocal link is broken. Every line below then passes that
					 index to a getter, which answers kNotDefined, and to a setter, which used to
					 read the missing record as an instruction to create one: the comparison was
					 made against nothing and a phantom union was added to the partner. The
					 broken link is itself worth knowing about, so it is reported here and this
					 union is skipped rather than checked against a record that does not exist.}
					if (indUnionPartner = kNotDefined) then begin
						if reportFailure (chk_kin_noReciprocalUnion,
								['relative ', pRelative^.indNumber, ', union ', indUnion,
								 ', partner ', pPartner^.indNumber, ' with ', pPartner^.nUnions,
								 ' unions, none of them with this relative']) then
							breakOnFailure;
						continue;
					end;
                    yearEndUnion1 := getYearEndUnion(pRelative, indUnion);
                    ageEndUnion1 := getAgeEndUnion(pRelative, indUnion);
                    yearEndUnion2 := getYearEndUnion(pPartner, indUnionPartner);
                    ageEndUnion2 := getAgeEndUnion(pPartner, indUnionPartner);
					if abs (yearEndUnion1 - yearEndUnion2) > 0.00001 then begin
	                    if reportFailure (chk_kin_yearEndUnionIndividuals, [yearEndUnion1-yearEndUnion2, pRelative^.indNumber, pPartner^.indNumber]) then
	                    	breakOnFailure;
	                end;
					case getCauseEndUnion (pRelative, indUnion) of
						end_by_death:
							begin
								// kin's year of death and year of end of union should coincide
								if (abs (pRelative^.yearDeath - getYearEndUnion(pRelative, indUnion)) > 0.00001) then begin
									yearEndUnion1 := getYearEndUnion(pRelative, indUnion);
									setYearEndUnion (pRelative, indUnion, pRelative^.yearDeath);
                                    if reportFailure (chk_kin_diffBetweenYearEnd, [yearEndUnion1, pRelative^.yearDeath]) then
                                    	breakOnFailure;
								end;
								// the kin should have died before her/his partner;
								if pRelative^.yearDeath > pPartner^.yearDeath then begin
									// bad
                                    if reportFailure (chk_kin_endUnionByDeath, [pPartner^.yearDeath, pRelative^.yearDeath]) then
                                    	breakOnFailure;
								end;
								if abs (getYearEndUnion(pRelative, indUnion) - getYearEndUnion(pPartner, indUnionPartner)) > 0.00001 then begin
				                    if reportFailure (chk_kin_relativePartnerDiffYear, [getYearEndUnion(pPartner, indUnionPartner), getYearEndUnion(pRelative, indUnion)]) then
				                    	breakOnFailure;
									setYearEndUnion (pPartner, indUnionPartner, getYearEndUnion(pRelative, indUnion));
								end;
							end;
						end_by_widowhood:
							begin
								// partner's  year of death and of end of union should be the same
								if abs (pPartner^.yearDeath - getYearEndUnion(pPartner, indUnionPartner)) > 0.00001 then begin
                                    if reportFailure (chk_kin_deathEndUnionDiff, [pPartner^.yearDeath, getYearEndUnion(pPartner, indUnionPartner)]) then
                                    	breakOnFailure;
									setYearEndUnion (pPartner, indUnionPartner, pPartner^.yearDeath);
								end;
								// kin should have died after the partner (and partner's death is the master);
								if pRelative^.yearDeath < pPartner^.yearDeath then begin
									// bad
                                    if reportFailure (chk_kin_diedAfterRelativeWho, [pPartner^.yearDeath, pRelative^.yearDeath]) then
                                    	breakOnFailure;
									pRelative^.yearDeath := pPartner^.yearDeath;
								end;
								if abs (getYearEndUnion(pRelative, indUnion) - getYearEndUnion(pPartner, indUnionPartner)) > 0.00001 then begin
                                	if reportFailure (chk_kin_partnerEndUnionDiff, [getYearEndUnion(pPartner, indUnionPartner), getYearEndUnion(pRelative, indUnion)]) then
                                		breakOnFailure;
									setYearEndUnion (pRelative, indUnion, getYearEndUnion(pPartner, indUnionPartner));
								end;
							end;
						end_by_separation:
							begin
								if pRelative^.yearDeath < getYearEndUnion(pRelative, indUnion) then begin
                                	if reportFailure (chk_kin_relativeDiedBeforeSeparation, [pRelative^.yearDeath, getYearEndUnion(pRelative, indUnion)]) then
                                		breakOnFailure;
									setYearEndUnion (pRelative, indUnion, pRelative^.yearDeath);
								end;
								if pPartner^.yearDeath < getYearEndUnion(pPartner, indUnionPartner) then begin
                                	if reportFailure (chk_kin_partnerDiedBeforeSeparation, [pPartner^.yearDeath, getYearEndUnion(pPartner, indUnionPartner)]) then
                                		breakOnFailure;
									setYearEndUnion (pPartner, indUnionPartner, pPartner^.yearDeath);
								end;
								if abs (getYearEndUnion(pRelative, indUnion) - getYearEndUnion(pPartner, indUnionPartner)) > 0.00001 then begin
                                	if reportFailure (chk_kin_relativeEndUnionDiff, [getYearEndUnion(pRelative, indUnion), getYearEndUnion(pPartner, indUnionPartner)]) then
                                		breakOnFailure;
									// kin's year value is the master
									setYearEndUnion (pPartner, indUnionPartner, getYearEndUnion(pRelative, indUnion));
								end;
							end;
					end; // end case
					if checkFalse (chk_kin_diffEndUnionEvenAfter, abs (getYearEndUnion(pRelative, indUnion) - getYearEndUnion(pPartner, indUnionPartner)) > 0.00001,
							['ego ', pEgo^.indNumber, ', kin ', pRelative^.indNumber]) then
						breakOnFailure;
				end;
			end;
			pRelative := pRelative^.nextRelative;
		end;
	end;
	
	procedure computeYears (pEgo: pRelativeType);
	var
		indUnion, indUnionPartner: longint;
		pUnionInfo: pUnionInfoType;
		pRelative: pRelativeType;
	begin
		pRelative := pEgo;
		while (pRelative <> nil) do begin
			pRelative^.yearDeath := pRelative^.ageDeath + pRelative^.yearBirth;
			for indUnion := 1 to pRelative^.nUnions do begin
				pUnionInfo := getUnionInfoByIndex (pRelative, indUnion);
				with pUnionInfo^ do begin
					yearUnion := ageUnion + pRelative^.yearBirth;
					if ageEndUnion > 0 then begin
						yearEndUnion := ageEndUnion + pRelative^.yearBirth;
					end else begin
						yearEndUnion := kNotDefined;
					end;
				end;
			end;
			pRelative := pRelative^.nextRelative;
        end;
        if gRunFromIDE then
        	checkEndUnions (pEgo);
	end;
	procedure unScan (pRelative: pRelativeType);
	// reset scanned flag to false for all the kinship network
	begin
		while (pRelative <> nil) do begin
			pRelative^.scanned := FALSE;
			pRelative := pRelative^.nextRelative;
		end;
	end;
	procedure addLastPartner (pRelative, pPartner: pRelativeType);
	var
		Uinfo: pUnionInfoType = nil;
	begin
		if (pRelative = nil) or (pPartner = nil) then
			exit;
		UInfo := getLastUnionInfo (pRelative);
		if (UInfo = nil) then
			UInfo := newUnionInfo (pRelative)
		else if (UInfo^.partner <> nil) then begin
			UInfo^.next := newUnionInfo (pRelative);
			UInfo := UInfo^.next;
		end;
		UInfo^.partner := pPartner;
	end;
	procedure addChildToParent (pRelative, pChild: pRelativeType);
	var
		indCh: longint;
	begin
		if (pRelative = nil) or (pChild = nil) then
			exit;
if g_GENPARAM.DEBUG.value then
begin
	if isChildAlreadyInList (pRelative, pChild) then
	// check we don't add the same child two times
		myHalt (['Repeated children in addChildToParent']);
	if pRelative^.gender = man then begin
		if pChild^.father <> pRelative then
			myHalt (['Not child of that father!']);
	end else begin
		if pChild^.mother <> pRelative then
			myHalt (['Not child of that mother!']);
	end;
end;
		addChildToRelative (pRelative, pChild);
	end;
{returns the first blood relative of kin pBaseKin, of gender genderRelative, of kin type kinType, that we have not yet scanned. If there is none, we return nil}
	function LookingForRelative (	pBaseKin: pRelativeType;
									kinType: KinTypes;
									genderRelative: Sex;
									hint: pRelativeType = nil): pRelativeType;
		var
			pRelative: pRelativeType;
			found: boolean;
	begin
{$IFDEF VerboseProfiler} timeProfile_start_proc('LookingForRelative'); {$ENDIF}
		found := FALSE;
		pRelative := pBaseKin;
		while (pRelative <> nil) and not found do
		begin
			with pRelative^ do begin
				found := (typeOfKin = kinType) and (kinOf = pBaseKin) and (gender = genderRelative) and not scanned;
				if found and (hint <> nil) then
					found := (hint = pRelative);
			end;
			if not found then pRelative := pRelative^.nextRelative;
		end;
		if found then
			begin
				pRelative^.scanned := true;
				result := pRelative;
			end
		else
			result := nil;
{$IFDEF VerboseProfiler} timeProfile_end_proc('LookingForRelative'); {$ENDIF}
	end;
	function inCohortSet (cohort: longint; sC: setCohorts): longint;
	var
		ind: longint;
	begin
		result := -1;
		if sC = nil then exit;
		for ind := 0 to length (sC) - 1 do
			if sC [ind] = cohort then begin
				result := ind;
				exit;
			end;
	end;
	procedure addToCohortSet (cohort: longint; var sC: setCohorts);
	var
		nC: longint;
	begin
		if (inCohortSet (cohort, sC) < 0) then begin
			nC := length (sC);
			setLength(sC, nC+1);
			sC [nC] := cohort;
		end;
	end;
	
	procedure sortCohortSet (var sC: setCohorts);
	var
		ind1, ind2, temp: longint;
	begin
		// sort cohorts (bubble sort!!)
		for ind1 := 0 to length (sC) - 2 do
			for ind2 := ind1 + 1 to length (sC) - 1 do
				if sC [ind2] < sC [ind1] then begin
					temp := sC [ind1];
					sC [ind1] := sC [ind2];
					sC [ind2] := temp;
				end;
	end;
	
	function kinshipSearchCohorts (const pRels: array of KinshipInfo; nKinships: longint): setCohorts;
	var
		sC: setCohorts;
		ind: longint;
		pEgo: pRelativeType;
	begin
		sC := [];
		for ind := 1 to nKinships do begin
			pEgo := pRels[ind-1].pEgo;
			addToCohortSet (pEgo^.cohort, sC);
		end;
		sortCohortSet (sC);
		result := sC;
	end;
	
	procedure initComputeStatesKinship (sCohorts: setCohorts);
	{compute total and by cohort for egos and her/his parents:
	1. proportion single (only egos!)
	2. age at union (if possible)
	3. total fertility and fertility of mothers (of ego and of ego's mother and father)
	}
	var
		ageFec: FecundAges;
		ageUnion: agesUnion;
		age: agesLife;
		durUnion: durationsUnion;
		indCohort, indChild, nCohorts: longint;
		aSex: Sex;
		aUnionState: catUnion;
		aUnionMultiState: catMulti;
	begin
		nCohorts := length (sCohorts);
		gCohortSet := sCohorts;
		setLength (gChildren, nCohorts, 51);
		SetLength (g_fertilityEgosWithAtLeastOneChild, nCohorts);
		SetLength (g_fertilityEgos, nCohorts);
		SetLength (g_fertilityEgoPartners, nCohorts);
		SetLength (g_NumChildrenEgos, nCohorts);
		SetLength (g_SibGrowthNum, nCohorts);
		SetLength (g_SibGrowthDen, nCohorts);
		for indCohort := 0 to nCohorts - 1 do begin
			g_SibGrowthNum [indCohort] := 0;
			g_SibGrowthDen [indCohort] := 0;
		end;
		FillChar (gDK_expo, SizeOf (gDK_expo), 0);
		FillChar (gDK_births, SizeOf (gDK_births), 0);
		gDK_birthsBySex [man] := 0;
		gDK_birthsBySex [woman] := 0;
		gDK_nEgos := 0;
		SetLength (g_NumChildrenEgoPartners, nCohorts);
		SetLength (g_DistNbChildren, nCohorts);
		SetLength (g_UnionTable, nCohorts);
		if g_InfoParents then begin
			SetLength (g_UnionTableEgoParents, nCohorts);
			SetLength (g_fertilityEgoMothers, nCohorts);
			SetLength (g_NumChildrenEgoMothers, nCohorts);
		end;
		SetLength (g_Union, nCohorts);
		SetLength (g_UnionMultiState, nCohorts);
		SetLength (g_UnionDurationMultiState, nCohorts);
		// Is it necessary to zero the arrays after a SetLength? Anyway we get on the safe side...
		for indCohort := 0 to nCohorts-1 do begin
			for aSex := man to woman do begin
				for ageFec := low(FecundAges) to high(FecundAges) do begin
					if g_InfoParents then begin
						g_fertilityEgoMothers[indCohort, aSex, cf_persons, ageFec] := 0;
						g_fertilityEgoMothers[indCohort, aSex, cf_births, ageFec] := 0;
					end;
					g_fertilityEgosWithAtLeastOneChild[indCohort, aSex, cf_persons, ageFec] := 0;
					g_fertilityEgosWithAtLeastOneChild[indCohort, aSex, cf_births, ageFec] := 0;
					g_fertilityEgos[indCohort, cf_persons, aSex, ageFec] := 0;
					g_fertilityEgos[indCohort, cf_births, aSex, ageFec] := 0;
					g_fertilityEgoPartners[indCohort, cf_persons, aSex, ageFec] := 0;
					g_fertilityEgoPartners[indCohort, cf_births, aSex, ageFec] := 0;
				end;
				for indChild := 0 to kMaxNbChildren do begin
					if g_InfoParents then
						g_NumChildrenEgoMothers [indCohort, aSex, indChild] := 0;
					g_NumChildrenEgos [indCohort, aSex, indChild] := 0;
					g_NumChildrenEgoPartners [indCohort, aSex, indChild] := 0;
				end;
				for indChild := 0 to kMaxNbChildren+1 do begin
					g_DistNbChildren [indCohort, allStates50, indChild] := 0;
					g_DistNbChildren [indCohort, alive50EverInUnion, indChild] := 0;
					g_DistNbChildren [indCohort, aliveWithFirstPartner50, indChild] := 0;
				end;
				for ageUnion := kMinAgeUnion to kMaxAgeUnion do begin
					g_UnionTable[indCohort, aSex, ageUnion] := 0;
					g_UnionTable[indCohort, aSex, ageUnion] := 0;
					if g_InfoParents then begin
						g_UnionTableEgoParents[indCohort, aSex, ageUnion] := 0;
						g_UnionTableEgoParents[indCohort, aSex, ageUnion] := 0;
					end;
				end;
 				for aUnionState := low(catUnion) to high(catUnion) do
					g_Union[indCohort, aSex, aUnionState] := 0;
     			for aUnionMultiState := low(catMulti) to high(catMulti) do begin
					for age := low(agesLife) to high(agesLife) do begin
						g_UnionMultiState[indCohort, aSex, aUnionMultiState, age] := 0;
					end;
					for durUnion := low(durationsUnion) to high(durationsUnion) do begin
						g_UnionDurationMultiState[indCohort, aSex, aUnionMultiState, durUnion] := 0;
					end;
				end;
			end;
		end;
	end;
	
	function relativeDiedBefore (pRelativeOne, pRelativeTwo: pRelativeType; var ageEndUnion: double): boolean;
	// returns true if relative two died before relative one, than if true also returns 'ageEndUnion', the age of end of union / age of widowhood of relative one
	begin
		ageEndUnion := pRelativeTwo^.ageDeath - pRelativeTwo^.ageAtBirthOfEgo + pRelativeOne^.ageAtBirthOfEgo;
		relativeDiedBefore := ageEndUnion < pRelativeOne^.ageDeath;
	end;
	
	procedure addEgoToDemoKinTables (pEgo: pRelativeType);
	{The exposure and the births of one female ego, by single year of age and by parity:
	 her parity is k from her k-th birth (from her birth for k = 0) to the next birth or to her
	 death, and a birth is counted at the parity she had before it, the children of a multiple
	 birth one after the other. The ages are those of her life history, in decimal years.}
	var
		nB, ind, ind2, k, a: longint;
		agesB: array of double;
		tmp, s, e, death: double;
		pChild: pRelativeType;
	begin
		if (pEgo^.gender <> woman) or (pEgo^.ageDeath < 0) then exit;
		Inc (gDK_nEgos);
		death := min (pEgo^.ageDeath, kDKMaxAge + 1);
		nB := getNumChildren (pEgo);
		SetLength (agesB, nB);
		for ind := 1 to nB do begin
			pChild := getChildFromRelative (pEgo, ind);
			agesB [ind - 1] := pChild^.ageMotherAtChildbirth;
			gDK_birthsBySex [pChild^.gender] := gDK_birthsBySex [pChild^.gender] + 1;
		end;
		for ind := 1 to nB - 1 do begin
			tmp := agesB [ind];
			ind2 := ind - 1;
			while (ind2 >= 0) and (agesB [ind2] > tmp) do begin
				agesB [ind2 + 1] := agesB [ind2];
				Dec (ind2);
			end;
			agesB [ind2 + 1] := tmp;
		end;
		for ind := 0 to nB - 1 do begin
			a := trunc (agesB [ind]);
			if (a >= 0) and (a <= kDKMaxAge) then
				gDK_births [a, min (ind, kDKMaxParity)] := gDK_births [a, min (ind, kDKMaxParity)] + 1;
		end;
		for k := 0 to nB do begin
			if k = 0 then s := 0 else s := agesB [k - 1];
			if k < nB then e := agesB [k] else e := death;
			if e > death then e := death;
			if e <= s then continue;
			a := trunc (s);
			while (a <= kDKMaxAge) and (a < e) do begin
				gDK_expo [a, min (k, kDKMaxParity)] := gDK_expo [a, min (k, kDKMaxParity)] + min (e, a + 1) - max (s, a);
				Inc (a);
			end;
		end;
		SetLength (agesB, 0);
	end;
	procedure addToTFRtables(pEgo: pRelativeType);
	var
		egoMother, egoSibling, partner: pRelativeType;
		ageMother, ageChildbearing: longint;
		aSex: Sex;
		indCohort: longint;
		nC: longint = 0;
		indUnion: longint;
		
		procedure UnionMultiStateCounts (pEgo: pRelativeType; indCohort: longint);
		var
			ageDeath, ageFirstUnion, ageEndFirstUnion, ageSecondUnion: longint;
			age: agesLife;
			durUnion: durationsUnion;
			cat: catMulti;
{			catMulti = (cm_person, cm_firstUnion, cm_firstSeparation, cm_firstWidowhood,
					cm_secondUnionAfterSeparation, cm_secondUnionAfterWidowhood,
					cm_death_single, cm_death_firstUnion, cm_death_firstSeparation, cm_death_firstWidowhood,
					cm_death_secondUnionAfterSeparation, cm_death_secondUnionAfterWidowhood);
}
			causeEndFirstUnion: CausesEndUnionType;
			{end_by_death = 1;
			end_by_widowhood = 2;
			end_by_separation = 3;}
			aSex: Sex;
		begin {UnionMultiStateCounts}
			ageDeath := trunc (pEgo^.ageDeath);
			aSex := pEgo^.gender;
			// persons-year lived
			for age := low(agesLife) to min (ageDeath, high(agesLife)) do
				Inc (g_UnionMultiState [indCohort, aSex, cm_person, age]);
			ageFirstUnion := kNotDefined;
			ageEndFirstUnion := kNotDefined;
			ageSecondUnion := kNotDefined;
			if (pEgo^.nUnions > 0) then begin
				ageFirstUnion := trunc (getAgeUnion(pEgo, 1));
				Inc (g_UnionMultiState [indCohort, aSex, cm_firstUnion, ageFirstUnion]);
				ageEndFirstUnion := trunc (getAgeEndUnion(pEgo, 1));
				causeEndFirstUnion := getCauseEndUnion(pEgo, 1);
				if (pEgo^.nUnions > 1) then
					ageSecondUnion := trunc (getAgeUnion(pEgo, 2));
					
				// DURATION (only for ever in union)
				if (ageEndFirstUnion > 0) then begin
					// the union ended
					durUnion := min (high(durationsUnion), trunc (getAgeEndUnion(pEgo, 1) - getAgeUnion(pEgo, 1))) ;
					case causeEndFirstUnion of
						end_by_death:
							// ego's death
							Inc (g_UnionDurationMultiState [indCohort, aSex, cm_death_firstUnion, durUnion]);
						end_by_widowhood: begin
							// partner's death
							Inc (g_UnionDurationMultiState [indCohort, aSex, cm_firstWidowhood, durUnion]);
							if ageSecondUnion > 0 then begin
								// ego entered a second union
								durUnion := min (high(durationsUnion), trunc (getAgeUnion(pEgo, 2) - getAgeEndUnion(pEgo, 1)));
								Inc (g_UnionDurationMultiState [indCohort, aSex, cm_secondUnionAfterWidowhood, durUnion]);
								// we count only ego's death after the second union (we ignore further separations or widowhoods)
								durUnion := min (high(durationsUnion), trunc (pEgo^.ageDeath - getAgeUnion(pEgo, 2)));
								Inc (g_UnionDurationMultiState [indCohort, aSex, cm_death_secondUnionAfterWidowhood, durUnion])
							end else begin
								// ego did not enter a second union after widowhood
								durUnion := min (high(durationsUnion), trunc (pEgo^.ageDeath - getAgeEndUnion(pEgo, 1)));
								Inc (g_UnionDurationMultiState [indCohort, aSex, cm_death_firstWidowhood, durUnion])
							end
						end;
						end_by_separation: begin
							Inc (g_UnionDurationMultiState [indCohort, aSex, cm_firstSeparation, durUnion]);
							if ageSecondUnion > 0 then begin
								// ego entered a second union
								durUnion := min (high(durationsUnion), trunc (getAgeUnion(pEgo, 2) - getAgeEndUnion(pEgo, 1)));
								Inc (g_UnionDurationMultiState [indCohort, aSex, cm_secondUnionAfterSeparation, durUnion]);
								// we count only ego's death after the second union (we ignore further separations or widowhoods)
								durUnion := min (high(durationsUnion), trunc (pEgo^.ageDeath - getAgeUnion(pEgo, 2)));
								Inc (g_UnionDurationMultiState [indCohort, aSex, cm_death_secondUnionAfterSeparation, durUnion])
							end else begin
								// ego did not enter a second union after separating
								durUnion := min (high(durationsUnion), trunc (pEgo^.ageDeath - getAgeEndUnion(pEgo, 1)));
								Inc (g_UnionDurationMultiState [indCohort, aSex, cm_death_firstSeparation, durUnion])
							end
						end;
					end;
				end else begin
					// ego's death (but this case should have been already taken into account with end_by_death)
					durUnion := min (high(durationsUnion), trunc (pEgo^.ageDeath - getAgeUnion(pEgo, 1)));
					Inc (g_UnionDurationMultiState [indCohort, aSex, cm_death_firstUnion, durUnion])
				end;
				// AGE
				if (ageEndFirstUnion > 0) then begin
					case causeEndFirstUnion of
						end_by_death: Inc (g_UnionMultiState [indCohort, aSex, cm_death_firstUnion, ageEndFirstUnion]);
						end_by_widowhood: begin
								Inc (g_UnionMultiState [indCohort, aSex, cm_firstWidowhood, ageEndFirstUnion]);
								if ageSecondUnion > 0 then begin
									Inc (g_UnionMultiState [indCohort, aSex, cm_secondUnionAfterWidowhood, ageSecondUnion]);
									Inc (g_UnionMultiState [indCohort, aSex, cm_death_secondUnionAfterWidowhood, ageDeath])
								end else
									Inc (g_UnionMultiState [indCohort, aSex, cm_death_firstWidowhood, ageDeath])
							end;
						end_by_separation: begin
								Inc (g_UnionMultiState [indCohort, aSex, cm_firstSeparation, ageEndFirstUnion]);
								if ageSecondUnion > 0 then begin
									Inc (g_UnionMultiState [indCohort, aSex, cm_secondUnionAfterSeparation, ageSecondUnion]);
									Inc (g_UnionMultiState [indCohort, aSex, cm_death_secondUnionAfterSeparation, ageDeath])
								end else
									Inc (g_UnionMultiState [indCohort, aSex, cm_death_firstSeparation, ageDeath])
							end;
					else
						WriteAndWait('causeEndFirstUnion wrong value');
					end;
				end else begin
					// ego's death (but this case should have been already taken into account with end_by_death)
 					Inc (g_UnionMultiState [indCohort, aSex, cm_death_firstUnion, ageDeath]);
					if reportFailure (chk_kin_firstUnionEndCause, ['ego ', pEgo^.indNumber]) then breakOnFailure;
 				end;
			end else
				Inc (g_UnionMultiState [indCohort, aSex, cm_death_single, ageDeath]);
		end; {UnionMultiStateCounts}
		
		procedure egoPartnerAddPersonsAndBirths (pPartner: pRelativeType; ageLimit: longint; indCohort: longint);
		var
			ageFecund, ind: longint;
			aSex: Sex;
			aChild: pRelativeType;
		begin
			// 1. number of children for partner who survive up to ageLimit
			if (pPartner^.ageDeath >= ageLimit) then
				Inc (g_NumChildrenEgoPartners[indCohort, pPartner^.gender, getNumChildren (pPartner)]);
			// 2. Person-year and childbirth by age to compute rates
			{adding persons' years}
			for ageFecund := low(fecundAges) to high(fecundAges) do begin
				if ageFecund < trunc(pPartner^.ageDeath) then begin
					Inc ( g_fertilityEgoPartners[indCohort, cf_persons, pPartner^.gender, ageFecund] );
				end;
			end;
			// adding children
			for ind := 1 to getNumChildren (pPartner) do begin
				aChild := getChildFromRelative (pPartner, ind);
				ageChildbearing := trunc (aChild^.ageMotherAtChildbirth);
				Inc ( g_fertilityEgoPartners[indCohort, cf_births, pPartner^.gender, ageChildbearing] );
			end;
		end; {procedure egoPartnerAddPersonsAndBirths}
		procedure egoAddPersonsAndBirths (pEgo: pRelativeType; ageLimit: longint; indCohort: longint);
		var
			ageFecund: longint;
			aSex: Sex;
			egoChild: pRelativeType;
			pRelative, pMother: pRelativeType;
			rGrowth, sumBirthWeights: double;
			indChild: longint;
		begin
			// 1. number of children for egos who survive up to ageLimit
			if (pEgo^.ageDeath >= ageLimit) then
				Inc (g_NumChildrenEgos[indCohort, pEgo^.gender, getNumChildren (pEgo)]);
			{the sums for the target of the mothers' fertility under growth. Each birth of a woman
			 alive at 50 is weighted by exp(-r a), a being her age at that birth, because in a
			 stable population the cohort of a mother who bears a child in a given year at age a is
			 in proportion exp(-r a). Outside a stable population r is taken as zero}
			if (pEgo^.ageDeath >= ageLimit) and (pEgo^.gender = woman) then begin
				if StablePopulation() then
					rGrowth := getCohort_p (pEgo^.cohort)^.r
				else
					rGrowth := 0;
				sumBirthWeights := 0;
				for indChild := 1 to getNumChildren (pEgo) do
					sumBirthWeights := sumBirthWeights +
						exp (-rGrowth * getChildFromRelative (pEgo, indChild)^.ageMotherAtChildbirth);
				g_SibGrowthNum [indCohort] := g_SibGrowthNum [indCohort] + getNumChildren (pEgo) * sumBirthWeights;
				g_SibGrowthDen [indCohort] := g_SibGrowthDen [indCohort] + sumBirthWeights;
			end;
			// 2. Person-year and childbirth by age to compute rates
			{adding persons' years}
			for ageFecund := low(fecundAges) to high(fecundAges) do begin
				if ageFecund < trunc(pEgo^.ageDeath) then begin
					Inc ( g_fertilityEgos[indCohort, cf_persons, pEgo^.gender, ageFecund] );
					if (getNumChildren (pEgo) > 0) then
						Inc ( g_fertilityEgosWithAtLeastOneChild[indCohort, pEgo^.gender, cf_persons, ageFecund] );
				end;
			end;
			// 3. adding ego's children. Sons then daughters
			nC := 0;
			for aSex := man to woman do begin
				egoChild := LookingForRelative(pEgo, kt_child, aSex);
				while (egoChild <> nil) do begin
					Inc (nC);
					ageChildbearing := trunc (egoChild^.ageMotherAtChildbirth);
	if checkFalse (chk_kin_ageChildbearingAddToTFTtables, not checkDebugLongint (ageChildbearing, kMinAgeFert, kMaxAgeFert),
			[]) then breakOnFailure;
					Inc ( g_fertilityEgosWithAtLeastOneChild[indCohort, pEgo^.gender, cf_births, ageChildbearing] );
					Inc ( g_fertilityEgos[indCohort, cf_births, pEgo^.gender, ageChildbearing] );
					egoChild := LookingForRelative(pEgo, kt_child, aSex);
				end;
			end;
			if nC <> getNumChildren (pEgo) then begin
				if reportFailure (chk_kin_numberChildrenDoesCheck, []) then breakOnFailure;
			end;
			// 4. counts for union multistate table
			UnionMultiStateCounts (pEgo, indCohort);
			// 5. count of children
			incrementNbChildren (
				g_DistNbChildren [indCohort],
				getNumChildren (pEgo),
				pEgo^.nUnions,
				pEgo^.ageDeath,
				getAgeEndUnion (pEgo, 1));
		end; {procedure egoAddPersonsAndBirths}
		
	begin {addToTFRtables}
		indCohort := inCohortSet (pEgo^.cohort, gCohortSet);
		// CHECKING: adding info to compute fertility of egos' mother (will be TFR for women with at least one child)
		// First we set the whole kinship network to unscanned state in order to find relatives
		unScan (pEgo);
		egoMother := LookingForRelative(pEgo, kt_mother, woman);
		if egoMother <> nil then begin
			if (egoMother^.ageDeath >= 50) then
				Inc (g_NumChildrenEgoMothers[indCohort, pEgo^.gender, getNumChildren (egoMother)]);
			// adding to women's years
			for ageMother := low(fecundAges) to high(fecundAges) do begin
				if ageMother < trunc(egoMother^.ageDeath) then begin
					Inc ( g_fertilityEgoMothers[indCohort, pEgo^.gender, cf_persons, ageMother] );
				end;
			end;
			// adding birth of ego
			ageChildbearing := trunc (pEgo^.ageMotherAtChildbirth);
			Inc ( g_fertilityEgoMothers[indCohort, pEgo^.gender, cf_births, ageChildbearing] );
			// adding births of ego's siblings. Brothers then sisters
			for aSex := man to woman do begin
				egoSibling := LookingForRelative(pEgo, kt_sibling, aSex);
				while (egoSibling <> nil) do begin
					ageChildbearing := trunc (egoSibling^.ageMotherAtChildbirth);
					Inc ( g_fertilityEgoMothers[indCohort, pEgo^.gender, cf_births, ageChildbearing] );
					egoSibling := LookingForRelative(pEgo, kt_sibling, aSex);
				end;
			end;
		end else
			if checkFalse (chk_kin_noMother, g_InfoParents,
					[]) then breakOnFailure;
		// Fertility of egos
		// in order to compare with egos' mother
		// First we set the whole kinship network to unscanned state in order to find relatives
		unScan (pEgo);
		if (pEgo^.gender = woman) then
			egoAddPersonsAndBirths (pEgo, 50, indCohort)
		else
			egoAddPersonsAndBirths (pEgo, 60, indCohort);
		if g_GENPARAM.DEMOKIN_INPUT.value or g_GENPARAM.SOCSIM_INPUT.value then
			addEgoToDemoKinTables (pEgo);
		// Fertility of ego's partners
		if (pEgo^.nUnions > 0) then begin
			for indUnion := 1 to pEgo^.nUnions do begin
				partner := getPartner (pEgo, indUnion);
if checkFalse (chk_kin_partnerNilAddWoman, partner = nil,
		[]) then breakOnFailure;
				{The partner is followed to 50 if a woman and to 60 if a man, as ego is
				 just above. Only the partner's children present in the network are counted: see
				 the note written under the table of TFR_egoPartners when repartnering is in force.}
				if (partner <> nil) then begin
					if (partner^.gender = woman) then
						egoPartnerAddPersonsAndBirths (partner, 50, indCohort)
					else
						egoPartnerAddPersonsAndBirths (partner, 60, indCohort);
				end;
			end;
		end;
	end; {addToTFRtables}
	procedure addToNuptialityTables(pEgo: pRelativeType);
	var
		aSex: Sex;
		indCohort: longint;
		ageUnionInt: longint;
		causeEndPartnership: CausesEndUnionType;
	begin {addToNuptialityTables}
		if pEgo^.ageDeath < 50 then exit;
		indCohort := inCohortSet (pEgo^.cohort, gCohortSet);
		aSex := pEgo^.gender;
		if pEgo^.nUnions > 0 then begin
			// first union only
			ageUnionInt := trunc(getAgeUnion (pEgo, 1));
			Inc ( g_UnionTable[indCohort, aSex, ageUnionInt]);
		end;
		if g_InfoParents then begin
			ageUnionInt := trunc(getAgeUnion (pEgo^.mother, 1));
			Inc (g_UnionTableEgoParents[indCohort, woman, ageUnionInt]);
			ageUnionInt := trunc(getAgeUnion (pEgo^.father, 1));
			Inc (g_UnionTableEgoParents[indCohort, man, ageUnionInt]);
		end;
		
		{catUnion = (cu_person, cu_firstUnion, cu_firstSeparation, cu_firstWidowhood,
					cu_secondUnionAfterSeparation, cu_secondUnionAfterWidowhood);}
		//end_by_death = 1;
		//end_by_widowhood = 2;
		//end_by_separation = 3;
		Inc ( g_Union [indCohort, aSex, cu_person] );
		if pEgo^.nUnions > 0 then begin
			Inc ( g_Union [indCohort, aSex, cu_firstUnion] );
			causeEndPartnership := getCauseEndUnion (pEgo, 1);
			if ( causeEndPartnership = end_by_separation ) then begin
				Inc ( g_Union [indCohort, aSex, cu_firstSeparation] );
				if pEgo^.nUnions > 1 then
					Inc ( g_Union [indCohort, aSex, cu_secondUnionAfterSeparation] );
			end;
			if ( causeEndPartnership = end_by_widowhood ) then begin
				Inc ( g_Union [indCohort, aSex, cu_firstWidowhood] );
				if pEgo^.nUnions > 1 then
					Inc ( g_Union [indCohort, aSex, cu_secondUnionAfterWidowhood] );
			end;
		end;
	end; {addToNuptialityTables}
	procedure addToStatesKinship (pEgo: pRelativeType);
	begin
		addToTFRtables(pEgo);
		addToNuptialityTables(pEgo);
	end;
	procedure writeAgeMultiState (cohort: longint; table: arraySexCatUnionAgeType; writeToFile: boolean; writeToScreen: boolean = true);
	// arraySexCatUnionAgeType = array [Sex] of array [catMulti] of array [agesLife] of longint;
{			catMulti = (cm_person, cm_firstUnion, cm_firstSeparation, cm_firstWidowhood,
					cm_secondUnionAfterSeparation, cm_secondUnionAfterWidowhood,
					cm_death_single, cm_death_firstUnion, cm_death_firstSeparation, cm_death_firstWidowhood,
					cm_death_secondUnionAfterSeparation, cm_death_secondUnionAfterWidowhood);
}
	var
		aSex: Sex;
		aCat: catMulti;
		age: agesLife;
	begin
		fileScreenWriteLn (gOutFileKin, ['======================================================================'], col_none, writeToFile, writeToScreen);
		fileScreenWriteLn (gOutFileKin, ['=========== Union life table: population and events (age) ============'], col_none, writeToFile, writeToScreen);
		fileScreenWriteLn (gOutFileKin,
					[
					'Cohort', tab,
					'Age', tab,
					'Gender', tab,
					'person', tab,
					'1stUnion', tab,
					'1stSep', tab,
					'1stWid', tab,
					'2UnionAfterSep', tab,
					'2UnionAfterWid', tab,
					'death_single', tab,
					'death_1Union', tab,
					'death_1Sep', tab,
					'death_1Wid', tab,
					'death_2UnionSep', tab,
					'death_2UnionWid'
					], col_header, writeToFile, writeToScreen);
		for aSex := man to woman do
			for age := low(agesLife) to high(agesLife) do
				fileScreenWriteLn (gOutFileKin,
							[
							cohort, tab,
							age, tab,
							str_gender[aSex], tab,
							table[aSex, cm_person, age], tab,
							table[aSex, cm_firstUnion, age], tab,
							table[aSex, cm_firstSeparation, age], tab,
							table[aSex, cm_firstWidowhood, age], tab,
							table[aSex, cm_secondUnionAfterSeparation, age], tab,
							table[aSex, cm_secondUnionAfterWidowhood, age], tab,
							table[aSex, cm_death_single, age], tab,
							table[aSex, cm_death_firstUnion, age], tab,
							table[aSex, cm_death_firstSeparation, age], tab,
							table[aSex, cm_death_firstWidowhood, age], tab,
							table[aSex, cm_death_secondUnionAfterSeparation, age], tab,
							table[aSex, cm_death_secondUnionAfterWidowhood, age]
							], col_table, writeToFile, writeToScreen);
		fileScreenWriteLn (gOutFileKin, ['======================================================================'], col_none, writeToFile, writeToScreen);
	end;
	
	procedure writeDurationMultiState (cohort: longint; table: arraySexCatUnionDurationType; writeToFile: boolean; writeToScreen: boolean = true);
	// arraySexCatUnionDurationType = array [Sex] of array [catMulti] of array [durationsUnion] of longint;
{			catMulti = (cm_person, cm_firstUnion, cm_firstSeparation, cm_firstWidowhood,
					cm_secondUnionAfterSeparation, cm_secondUnionAfterWidowhood,
					cm_death_single, cm_death_firstUnion, cm_death_firstSeparation, cm_death_firstWidowhood,
					cm_death_secondUnionAfterSeparation, cm_death_secondUnionAfterWidowhood);
}
	var
		aSex: Sex;
		aCat: catMulti;
		durUnion: durationsUnion;
	begin
		fileScreenWriteLn (gOutFileKin, ['======================================================================'], col_none, writeToFile, writeToScreen);
		fileScreenWriteLn (gOutFileKin, ['=========== Union life table: population and events (duration) ======='], col_none, writeToFile, writeToScreen);
		fileScreenWriteLn (gOutFileKin,
					[
					'Cohort', tab,
					'Duration', tab,
					'Gender', tab,
					'person', tab,
					'1Union', tab,
					'1Sep', tab,
					'1Wid', tab,
					'2UnionAfterSep', tab,
					'2UnionAfterWid', tab,
					'death_single', tab,
					'death_1Union', tab,
					'death_1Sep', tab,
					'death_1Wid', tab,
					'death_2UnionSep', tab,
					'death_2UnionWid'
					], col_header, writeToFile, writeToScreen);
		for aSex := man to woman do
			for durUnion := low(durationsUnion) to high(durationsUnion) do
				fileScreenWriteLn (gOutFileKin,
							[
							cohort, tab,
							durUnion, tab,
							str_gender[aSex], tab,
							table[aSex, cm_person, durUnion], tab,
							table[aSex, cm_firstUnion, durUnion], tab,
							table[aSex, cm_firstSeparation, durUnion], tab,
							table[aSex, cm_firstWidowhood, durUnion], tab,
							table[aSex, cm_secondUnionAfterSeparation, durUnion], tab,
							table[aSex, cm_secondUnionAfterWidowhood, durUnion], tab,
							table[aSex, cm_death_single, durUnion], tab,
							table[aSex, cm_death_firstUnion, durUnion], tab,
							table[aSex, cm_death_firstSeparation, durUnion], tab,
							table[aSex, cm_death_firstWidowhood, durUnion], tab,
							table[aSex, cm_death_secondUnionAfterSeparation, durUnion], tab,
							table[aSex, cm_death_secondUnionAfterWidowhood, durUnion]
							], col_table, writeToFile, writeToScreen);
		fileScreenWriteLn (gOutFileKin, ['======================================================================'], col_none, writeToFile, writeToScreen);
	end;
	
	function computeUnionMultistate (indCohort: longint; writeToFile: boolean): arrayMultipleType;
	// arraySexCatUnionAgeType = array [Sex] of array [catMulti] of array [ageLife] of longint;
{		catMulti = (cm_person, cm_firstUnion, cm_firstSeparation, cm_firstWidowhood,
					cm_secondUnionAfterSeparation, cm_secondUnionAfterWidowhood,
					cm_death_single, cm_death_firstUnion, cm_death_firstSeparation, cm_death_firstWidowhood,
					cm_death_secondUnionAfterSeparation, cm_death_secondUnionAfterWidowhood);
}
	type
		personAgeUnionStates = (pa_Total, pa_Single, pa_FirstUnion, pa_FirstSep, pa_FirstWid, pa_2ndUnionSep, pa_2ndUnionWid);
		AgeLifeTableUnionStates = (pu_FirstUnion, pu_FirstWid, pu_FirstSep, pu_2ndUnionSep, pu_2ndUnionWid);
		eventUnionType = (eu_firstUnion, eu_firstWid, eu_firstSep, eu_secondUnionWid, eu_secondUnionSep);
		personDurationStates = (pd_FirstUnion, pd_FirstSep, pd_FirstWid);
		
	var
		aSex: Sex;
		aCat: catMulti;
		age: agesLife;
		duration: durationsUnion;
		persons: double;
		personAge: array [Sex] of array [personAgeUnionStates] of array [agesLife] of longint;
		ageRates: array [Sex] of array [eventUnionType] of array [agesLife] of double;
		ageMultiLifeTable: array [Sex] of array [AgeLifeTableUnionStates] of array [agesLife] of double;
		personDuration: array [Sex] of array [personDurationStates] of array [durationsUnion] of longint;
		durRates: array [Sex] of array [eventUnionType] of array [durationsUnion] of double;
		durMultiLifeTable: array [Sex] of array [eventUnionType] of array [durationsUnion] of double;
		
	begin {computeUnionMultistate}
		if g_GENPARAM.outputs_opt[res_kin_unionTable].value then begin
			writeAgeMultiState (gCohortSet [indCohort], g_UnionMultiState[indCohort], writeToFile, gWriteTableToScreen);
			writeDurationMultiState (gCohortSet [indCohort], g_UnionDurationMultiState[indCohort], writeToFile, gWriteTableToScreen);
		end;
		
		// UNION BY AGE
		for aSex := man to woman do begin
			// observed life table of union states
			for age := low(agesLife) to high(agesLife) do begin
				personAge [aSex, pa_Total, age] := g_UnionMultiState[indCohort, aSex, cm_person, age];
			end;
			personAge [aSex, pa_Single, low(agesLife)] := personAge [aSex, pa_Total, low(agesLife)];
			personAge [aSex, pa_FirstUnion, low(agesLife)] := 0;
			personAge [aSex, pa_FirstSep, low(agesLife)] := 0;
			personAge [aSex, pa_FirstWid, low(agesLife)] := 0;
			personAge [aSex, pa_2ndUnionSep, low(agesLife)] := 0;
			personAge [aSex, pa_2ndUnionWid, low(agesLife)] := 0;
			for age := low(agesLife) + 1 to high(agesLife) do begin
				personAge [aSex, pa_Single, age] := personAge [aSex, pa_Single, age-1] -
					g_UnionMultiState[indCohort, aSex, cm_firstUnion, age-1] -
					g_UnionMultiState[indCohort, aSex, cm_death_single, age-1];
				personAge [aSex, pa_FirstUnion, age] := personAge [aSex, pa_FirstUnion, age-1] +
					g_UnionMultiState[indCohort, aSex, cm_firstUnion, age-1] -
					g_UnionMultiState[indCohort, aSex, cm_firstSeparation, age-1] -
					g_UnionMultiState[indCohort, aSex, cm_firstWidowhood, age-1] -
					g_UnionMultiState[indCohort, aSex, cm_death_firstUnion, age-1];
				personAge [aSex, pa_FirstSep, age] := personAge [aSex, pa_FirstSep, age-1] +
					g_UnionMultiState[indCohort, aSex, cm_firstSeparation, age-1] -
					g_UnionMultiState[indCohort, aSex, cm_secondUnionAfterSeparation, age-1] -
					g_UnionMultiState[indCohort, aSex, cm_death_firstSeparation, age-1];
				personAge [aSex, pa_FirstWid, age] := personAge [aSex, pa_FirstWid, age-1] +
					g_UnionMultiState[indCohort, aSex, cm_firstWidowhood, age-1] -
					g_UnionMultiState[indCohort, aSex, cm_secondUnionAfterWidowhood, age-1] -
					g_UnionMultiState[indCohort, aSex, cm_death_firstWidowhood, age-1];
				personAge [aSex, pa_2ndUnionSep, age] := personAge [aSex, pa_2ndUnionSep, age-1] +
					g_UnionMultiState[indCohort, aSex, cm_secondUnionAfterSeparation, age-1] -
					g_UnionMultiState[indCohort, aSex, cm_death_secondUnionAfterSeparation, age-1];
				personAge [aSex, pa_2ndUnionWid, age] := personAge [aSex, pa_2ndUnionWid, age-1] +
					g_UnionMultiState[indCohort, aSex, cm_secondUnionAfterWidowhood, age-1] -
					g_UnionMultiState[indCohort, aSex, cm_death_secondUnionAfterWidowhood, age-1];
			end;
		
			// computing rates
			for age := low(agesLife) to high(agesLife) do begin
				persons := (personAge [aSex, pa_Single, age] - g_UnionMultiState[indCohort, aSex, cm_death_single, age] / 2);
				if (persons > 0) then
					ageRates[aSex, eu_firstUnion, age] := g_UnionMultiState[indCohort, aSex, cm_firstUnion, age] / persons
				else
					ageRates[aSex, eu_firstUnion, age] := 0;
				persons := (personAge [aSex, pa_FirstUnion, age] - g_UnionMultiState[indCohort, aSex, cm_death_firstUnion, age] / 2
																- g_UnionMultiState[indCohort, aSex, cm_firstWidowhood, age] / 2);
				if (persons > 0) then
					ageRates[aSex, eu_firstSep, age] := g_UnionMultiState[indCohort, aSex, cm_firstSeparation, age] / persons
				else
					ageRates[aSex, eu_firstSep, age] := 0;
				persons := (personAge [aSex, pa_FirstUnion, age] - g_UnionMultiState[indCohort, aSex, cm_death_firstUnion, age] / 2
																- g_UnionMultiState[indCohort, aSex, cm_firstSeparation, age] / 2);
				if (persons > 0) then
					ageRates[aSex, eu_firstWid, age] := g_UnionMultiState[indCohort, aSex, cm_firstWidowhood, age] / persons
				else
					ageRates[aSex, eu_firstWid, age] := 0;
				persons := (personAge [aSex, pa_FirstSep, age] - g_UnionMultiState[indCohort, aSex, cm_death_firstSeparation, age] / 2);
				if (persons > 0) then
					ageRates[aSex, eu_secondUnionSep, age] := g_UnionMultiState[indCohort, aSex, cm_secondUnionAfterSeparation, age] / persons
				else
					ageRates[aSex, eu_secondUnionSep, age] := 0;
				persons := (personAge [aSex, pa_FirstWid, age] - g_UnionMultiState[indCohort, aSex, cm_death_firstWidowhood, age] / 2);
				if (persons > 0) then
					ageRates[aSex, eu_secondUnionWid, age] := g_UnionMultiState[indCohort, aSex, cm_secondUnionAfterWidowhood, age] / persons
				else
					ageRates[aSex, eu_secondUnionWid, age] := 0;
						
			end;
		
			// age multi life table
			ageMultiLifeTable[aSex, pu_FirstUnion, low(agesLife)] := 10000;
			ageMultiLifeTable[aSex, pu_FirstWid, low(agesLife)] := 10000;
			ageMultiLifeTable[aSex, pu_FirstSep, low(agesLife)] := 10000;
			ageMultiLifeTable[aSex, pu_2ndUnionSep, low(agesLife)] := 10000;
			ageMultiLifeTable[aSex, pu_2ndUnionWid, low(agesLife)] := 10000;
			for age := (low(agesLife)+1) to high(agesLife) do begin
				ageMultiLifeTable[aSex, pu_FirstUnion, age] := ageMultiLifeTable[aSex, pu_FirstUnion, age - 1] *
															(1 - ageRates[aSex, eu_firstUnion, age - 1]);
				ageMultiLifeTable[aSex, pu_FirstWid, age] := ageMultiLifeTable[aSex, pu_FirstWid, age - 1] *
															(1 - ageRates[aSex, eu_firstWid, age - 1]);
				ageMultiLifeTable[aSex, pu_FirstSep, age] := ageMultiLifeTable[aSex, pu_FirstSep, age - 1] *
															(1 - ageRates[aSex, eu_firstSep, age - 1]);
				ageMultiLifeTable[aSex, pu_2ndUnionSep, age] := ageMultiLifeTable[aSex, pu_2ndUnionSep, age - 1] *
															(1 - ageRates[aSex, eu_secondUnionSep, age - 1]);
				ageMultiLifeTable[aSex, pu_2ndUnionWid, age] := ageMultiLifeTable[aSex, pu_2ndUnionWid, age - 1] *
															(1 - ageRates[aSex, eu_secondUnionWid, age - 1]);
			end;
		end; {aSex}
		// UNION BY DURATION
		for aSex := man to woman do begin
			// observed life table of union states by duration
			personDuration [aSex, pd_FirstUnion, high(durationsUnion)] :=
				g_UnionDurationMultiState [indCohort, aSex, cm_firstSeparation, high(durationsUnion)] +
				g_UnionDurationMultiState [indCohort, aSex, cm_firstWidowhood, high(durationsUnion)] +
				g_UnionDurationMultiState [indCohort, aSex, cm_death_firstUnion, high(durationsUnion)];
			personDuration [aSex, pd_FirstSep, high(durationsUnion)] :=
				g_UnionDurationMultiState [indCohort, aSex, cm_secondUnionAfterSeparation, high(durationsUnion)] +
				g_UnionDurationMultiState [indCohort, aSex, cm_death_firstSeparation, high(durationsUnion)];
			personDuration [aSex, pd_FirstWid, high(durationsUnion)] :=
				g_UnionDurationMultiState [indCohort, aSex, cm_secondUnionAfterWidowhood, high(durationsUnion)] +
				g_UnionDurationMultiState [indCohort, aSex, cm_death_firstWidowhood, high(durationsUnion)];
				
			for duration := (high(durationsUnion)-1) downto low(durationsUnion) do begin
				personDuration [aSex, pd_FirstUnion, duration] :=
					personDuration [aSex, pd_FirstUnion, duration + 1] +
					g_UnionDurationMultiState [indCohort, aSex, cm_firstSeparation, duration] +
					g_UnionDurationMultiState [indCohort, aSex, cm_firstWidowhood, duration] +
					g_UnionDurationMultiState [indCohort, aSex, cm_death_firstUnion, duration];
				personDuration [aSex, pd_FirstSep, duration] :=
					personDuration [aSex, pd_FirstSep, duration + 1] +
					g_UnionDurationMultiState [indCohort, aSex, cm_secondUnionAfterSeparation, duration] +
					g_UnionDurationMultiState [indCohort, aSex, cm_death_firstSeparation, duration];
				personDuration [aSex, pd_FirstWid, duration] :=
					personDuration [aSex, pd_FirstWid, duration + 1] +
					g_UnionDurationMultiState [indCohort, aSex, cm_secondUnionAfterWidowhood, duration] +
					g_UnionDurationMultiState [indCohort, aSex, cm_death_firstWidowhood, duration];
			end;
			// duration rates
			for duration := (low(durationsUnion)) to high(durationsUnion) do begin
				persons :=
					(
						personDuration [aSex, pd_FirstUnion, duration] -
						(g_UnionDurationMultiState [indCohort, aSex, cm_death_firstUnion, duration] / 2) -
						(g_UnionDurationMultiState [indCohort, aSex, cm_firstWidowhood, duration] / 2)
					);
				if persons > 0 then
					durRates [aSex, eu_firstSep, duration] :=
						g_UnionDurationMultiState [indCohort, aSex, cm_firstSeparation, duration] / persons
				else
					durRates [aSex, eu_firstSep, duration] := 0;
				persons :=
					(
						personDuration [aSex, pd_FirstUnion, duration] -
						(g_UnionDurationMultiState [indCohort, aSex, cm_death_firstUnion, duration] / 2) -
						(g_UnionDurationMultiState [indCohort, aSex, cm_firstSeparation, duration] / 2)
					);
				if persons > 0 then
					durRates [aSex, eu_firstWid, duration] :=
						g_UnionDurationMultiState [indCohort, aSex, cm_firstWidowhood, duration] / persons
				else
					durRates [aSex, eu_firstWid, duration] := 0;
				persons :=
					(
						personDuration [aSex, pd_FirstSep, duration] -
						(g_UnionDurationMultiState [indCohort, aSex, cm_death_firstSeparation, duration] / 2)
					);
				if persons > 0 then
					durRates [aSex, eu_secondUnionSep, duration] :=
						g_UnionDurationMultiState [indCohort, aSex, cm_secondUnionAfterSeparation, duration] / persons
				else
					durRates [aSex, eu_secondUnionSep, duration] := 0;
				persons :=
					(
						personDuration [aSex, pd_FirstWid, duration] -
						(g_UnionDurationMultiState [indCohort, aSex, cm_death_firstWidowhood, duration] / 2)
					);
				if persons > 0 then
					durRates [aSex, eu_secondUnionWid, duration] :=
						g_UnionDurationMultiState [indCohort, aSex, cm_secondUnionAfterWidowhood, duration] / persons
				else
					durRates [aSex, eu_secondUnionWid, duration] := 0;
			end;
			// duration multi life table
			durMultiLifeTable[aSex, eu_firstSep, low(durationsUnion)] := 10000;
			durMultiLifeTable[aSex, eu_firstWid, low(durationsUnion)] := 10000;
			durMultiLifeTable[aSex, eu_secondUnionSep, low(durationsUnion)] := 10000;
			durMultiLifeTable[aSex, eu_secondUnionWid, low(durationsUnion)] := 10000;
			for duration := (low(durationsUnion)+1) to high(durationsUnion) do begin
				durMultiLifeTable[aSex, eu_firstSep, duration] := durMultiLifeTable[aSex, eu_firstSep, duration - 1] *
															(1 - durRates[aSex, eu_firstSep, duration - 1]);
				durMultiLifeTable[aSex, eu_firstWid, duration] := durMultiLifeTable[aSex, eu_firstWid, duration - 1] *
															(1 - durRates[aSex, eu_firstWid, duration - 1]);
				durMultiLifeTable[aSex, eu_secondUnionSep, duration] := durMultiLifeTable[aSex, eu_secondUnionSep, duration - 1] *
															(1 - durRates[aSex, eu_secondUnionSep, duration - 1]);
				durMultiLifeTable[aSex, eu_secondUnionWid, duration] := durMultiLifeTable[aSex, eu_secondUnionWid, duration - 1] *
															(1 - durRates[aSex, eu_secondUnionWid, duration - 1]);
			end;
		end;
		
		// results...
		for aSex := man to woman do begin
			result [aSex, mu_never] := 1 - ageMultiLifeTable[aSex, pu_FirstUnion, high(agesLife)] / 10000;
			result [aSex, mu_FirstWidowhood] := 1 - durMultiLifeTable[aSex, eu_firstWid, high(durationsUnion)] / 10000;
			result [aSex, mu_FirstSeparation] := 1 - durMultiLifeTable[aSex, eu_firstSep, high(durationsUnion)] / 10000;
			result [aSex, mu_SecondUnionWidowhood] := 1 - durMultiLifeTable[aSex, eu_secondUnionWid, high(durationsUnion)] / 10000;
			result [aSex, mu_SecondUnionSeparation] := 1 - durMultiLifeTable[aSex, eu_secondUnionSep, high(durationsUnion)] / 10000;
		end;
	end; {computeUnionMultistate}
	
	procedure computeStatesKinship;
	var
		writeToFile: boolean;
		ageFec: FecundAges;
		ageUnion: agesUnion;
		sumRates: double;
		sumParents: longint;
		sumEgos, sumEgoMothers, sumEgoPartners: longint;
		aSex: Sex;
		rate: double;
		indCohort, nCohorts, cohort: longint;
		indChildren: longint;
		MultiRes: array of arrayMultipleType;
		PropSingle, PropSeparation, PropWidowhood, PropSecondUnionAfterSep, PropSecondUnionAfterWidowhood,
			meanAgeUnion_egos, meanAgeUnion_egoParents: array of array [Sex] of double;
		TFR_input, TFR_adjusted, TFR_output: double;
		TFR1PLUS_egoMothers, TFR_egoMothers_NC: array of array [sex] of double;
		TFR_egos, TFR1PLUS_egos, TFR_egos_NC, VAR_egos: array of array [Sex] of double;
		TFR_Siblings_r: double;	{target of TFR1+_egosMother in a stable population growing at rate r}
		TFR_egoPartners, TFR_egoPartners_NC: array of array [Sex] of double;
		MotherLookup: string;
		TFR, VARIANCE: array [sex] of array [StatusAge50] of double;
		ind: longint;
		repartneringInForce: boolean = false;	{is any repartnering risk above zero in a cohort?}
		
	begin
		nCohorts := length(gCohortSet);
		writeToFile := g_GENPARAM.OUTPUT_AGGREGATE_KINSHIP.value;
		// UNION FORMATION AND SEPARATION
		setLength (PropSingle{%H-}, nCohorts);
		setLength (PropSeparation{%H-}, nCohorts);
		setLength (PropWidowhood{%H-}, nCohorts);
		setLength (PropSecondUnionAfterSep{%H-}, nCohorts);
		setLength (PropSecondUnionAfterWidowhood{%H-}, nCohorts);
		setLength (meanAgeUnion_egos{%H-}, nCohorts);
		setLength (meanAgeUnion_egoParents{%H-}, nCohorts);
		// FERTILITY
		setLength (TFR1PLUS_egoMothers{%H-}, nCohorts);
		setLength (TFR1PLUS_egos{%H-}, nCohorts);
		setLength (TFR_egos{%H-}, nCohorts);
		setLength (TFR_egoPartners{%H-}, nCohorts);
		setLength (TFR_egoMothers_NC{%H-}, nCohorts);
		setLength (TFR_egos_NC{%H-}, nCohorts);
		setLength (TFR_egoPartners_NC{%H-}, nCohorts);
		setLength (VAR_egos{%H-}, nCohorts);
		setLength (MultiRes{%H-}, nCohorts);
		
		for indCohort := 0 to nCohorts - 1 do begin
			MultiRes [indCohort] := computeUnionMultistate (indCohort, writeToFile);
			{Union formation and separation of egos, as well as their age at union and of their parents}
			for aSex := man to woman do begin
				sumRates := 0;
				sumParents := 0;
				meanAgeUnion_egos [indCohort, aSex] := 0;
				meanAgeUnion_egoParents [indCohort, aSex] := 0;
				for ageUnion := kMinAgeUnion to kMaxAgeUnion do begin
					rate := 0;
					if g_Union [indCohort, aSex, cu_person] > 0 then
						rate := g_UnionTable[indCohort, aSex, ageUnion] / g_Union[indCohort, aSex, cu_person];
					sumRates := sumRates + rate;
					meanAgeUnion_egos [indCohort, aSex] := meanAgeUnion_egos [indCohort, aSex] + ( ageUnion + 0.5 ) * rate;
					if g_InfoParents then begin
						sumParents := sumParents + g_UnionTableEgoParents[indCohort, aSex, ageUnion];
						meanAgeUnion_egoParents [indCohort, aSex] := meanAgeUnion_egoParents [indCohort, aSex] + ( ageUnion + 0.5 ) * g_UnionTableEgoParents[indCohort, aSex, ageUnion];
					end;
				end;
				meanAgeUnion_egos [indCohort, aSex] := meanAgeUnion_egos [indCohort, aSex] / sumRates;
				if g_InfoParents then
					meanAgeUnion_egoParents [indCohort, aSex] := meanAgeUnion_egoParents [indCohort, aSex] / sumParents;
				if g_Union [indCohort, aSex, cu_person] > 0 then
					PropSingle [indCohort, aSex] := g_Union [indCohort, aSex, cu_firstUnion] /
						g_Union [indCohort, aSex, cu_person];
				if g_Union [indCohort, aSex, cu_firstUnion] > 0 then
					PropSeparation [indCohort, aSex] := g_Union [indCohort, aSex, cu_firstSeparation] /
						(g_Union [indCohort, aSex, cu_firstUnion] - g_Union [indCohort, aSex, cu_firstWidowhood] / 2);
				if g_Union [indCohort, aSex, cu_firstUnion] > 0 then
					PropWidowhood [indCohort, aSex] := g_Union [indCohort, aSex, cu_firstWidowhood] /
						(g_Union [indCohort, aSex, cu_firstUnion] - g_Union [indCohort, aSex, cu_firstSeparation] / 2);
				if g_Union [indCohort, aSex, cu_firstSeparation] > 0 then
					PropSecondUnionAfterSep [indCohort, aSex] := g_Union [indCohort, aSex, cu_secondUnionAfterSeparation] /
						g_Union [indCohort, aSex, cu_firstSeparation];
				if g_Union [indCohort, aSex, cu_firstWidowhood] > 0 then
					PropSecondUnionAfterWidowhood [indCohort, aSex] := g_Union [indCohort, aSex, cu_secondUnionAfterWidowhood] /
						g_Union [indCohort, aSex, cu_firstWidowhood];
				PropSeparation [indCohort, aSex] := MultiRes [indCohort, aSex, mu_FirstSeparation];
				PropWidowhood [indCohort, aSex] := MultiRes [indCohort, aSex, mu_FirstWidowhood];
				PropSecondUnionAfterSep [indCohort, aSex] := MultiRes [indCohort, aSex, mu_SecondUnionSeparation];
				PropSecondUnionAfterWidowhood [indCohort, aSex] := MultiRes [indCohort, aSex, mu_SecondUnionWidowhood];
			end;
			{Fertility of egos' mother and father and of egos}
			for ageFec := low (FecundAges) to high(FecundAges) do
				for aSex := man to woman do begin
					if g_InfoParents then begin
						rate := 0;
						if g_fertilityEgoMothers[indCohort, aSex, cf_persons, ageFec] > 0 then
							rate := g_fertilityEgoMothers[indCohort, aSex, cf_births, ageFec] /
								g_fertilityEgoMothers[indCohort, aSex, cf_persons, ageFec];
						TFR1PLUS_egoMothers[indCohort, aSex] := TFR1PLUS_egoMothers[indCohort, aSex] + rate;
					end;
					rate := 0;
					if g_fertilityEgosWithAtLeastOneChild[indCohort, aSex, cf_persons, ageFec] > 0 then
						rate := g_fertilityEgosWithAtLeastOneChild[indCohort, aSex, cf_births, ageFec] /
							g_fertilityEgosWithAtLeastOneChild[indCohort, aSex, cf_persons, ageFec];
					TFR1PLUS_egos[indCohort, aSex] := TFR1PLUS_egos[indCohort, aSex] + rate;
					rate := 0;
					if g_fertilityEgos[indCohort, cf_persons, aSex, ageFec] > 0 then
						rate := g_fertilityEgos[indCohort, cf_births, aSex, ageFec] /
							g_fertilityEgos[indCohort, cf_persons, aSex, ageFec];
					TFR_egos[indCohort, aSex] := TFR_egos[indCohort, aSex] + rate;
					rate := 0;
					if g_fertilityEgoPartners[indCohort, cf_persons, aSex, ageFec] > 0 then
						rate := g_fertilityEgoPartners[indCohort, cf_births, aSex, ageFec] /
							g_fertilityEgoPartners[indCohort, cf_persons, aSex, ageFec];
					TFR_egoPartners[indCohort, aSex] := TFR_egoPartners[indCohort, aSex] + rate;
				end;
			{Fertility levels based on number of children, not age at childbearing and measure of the 'siblings effect'}
			for aSex := man to woman do begin
				sumEgos := 0;
				sumEgoMothers := 0;
				sumEgoPartners := 0;
				for indChildren := 0 to kMaxNbChildren do begin
					sumEgos := sumEgos + g_NumChildrenEgos [indCohort, aSex, indChildren];
					if g_InfoParents then
						sumEgoMothers := sumEgoMothers + g_NumChildrenEgoMothers [indCohort, aSex, indChildren];
					sumEgoPartners := sumEgoPartners + g_NumChildrenEgoPartners [indCohort, aSex, indChildren];
					TFR_egos_NC [indCohort, aSex] := TFR_egos_NC [indCohort, aSex] +
						indChildren * g_NumChildrenEgos [indCohort, aSex, indChildren];
					if g_InfoParents then
						TFR_egoMothers_NC [indCohort, aSex] := TFR_egoMothers_NC [indCohort, aSex] +
							indChildren * g_NumChildrenEgoMothers [indCohort, aSex, indChildren];
					TFR_egoPartners_NC [indCohort, aSex] := TFR_egoPartners_NC [indCohort, aSex] +
						indChildren * g_NumChildrenEgoPartners [indCohort, aSex, indChildren];
					VAR_egos [indCohort, aSex] := VAR_egos [indCohort, aSex] +
						indChildren * indChildren * g_NumChildrenEgos [indCohort, aSex, indChildren];
				end;
				{a sum can legitimately be zero when the kin set contains no mother, no father
				 or no partner: do not divide in that case}
				if sumEgos > 0 then
					TFR_egos_NC [indCohort, aSex] := TFR_egos_NC [indCohort, aSex] / sumEgos;
				if sumEgoMothers > 0 then
					TFR_egoMothers_NC [indCohort, aSex] := TFR_egoMothers_NC [indCohort, aSex] / sumEgoMothers;
				if sumEgoPartners > 0 then
					TFR_egoPartners_NC [indCohort, aSex] := TFR_egoPartners_NC [indCohort, aSex] / sumEgoPartners;
				if sumEgos > 0 then
					VAR_egos [indCohort, aSex] := VAR_egos [indCohort, aSex] / sumEgos -
						 TFR_egos_NC [indCohort, aSex] * TFR_egos_NC [indCohort, aSex];
			end;
		end; {indCohort}
	
		{one place spells the five names, str_motherAlgorithm, and it is the same place the
		 MOTHER_ALGORITHM parameter reads and writes, so the name in the results file is the
		 name to put in a configuration file to obtain them again}
		MotherLookup := str_motherAlgorithm [motherAlgorithmInForce];
		if gCAMSIM_1993 and gCAMSIM_1993_unbounded then
			MotherLookup := MotherLookup + '_unbounded';
        writeToFile := true;
		fileScreenWriteLn (gOutFileKin, ['======================================================================'], col_none, writeToFile);
		fileScreenWriteLn (gOutFileKin, ['Demographic statistics computed on kinship networks'], col_none, writeToFile);
		fileScreenWriteLn (gOutFileKin, ['Algorithm for ascendant genealogies: ', MotherLookup], col_none, writeToFile);
		fileScreenWriteLn (gOutFileKin, ['Union formation and separation'], col_none, writeToFile);
		fileScreenWriteLn (gOutFileKin,
					[
					'Cohort', tab,
					'Gender', tab,
					'pEverUnion', tab,
					'pFirstSep', tab,
					'pFirstWid', tab,
					'pSecUnionAfSep', tab,
					'pSecUnionAfWid', tab,
					'AgeUnion'
					], col_header, writeToFile);
		for indCohort := 0 to nCohorts - 1 do begin
			cohort := gCohortSet[indCohort];
			for aSex := man to woman do begin
				fileScreenWriteLn (gOutFileKin,
							[
							cohort, tab,
							sSex[aSex], tab,
							PropSingle [indCohort, aSex], tab,
							PropSeparation [indCohort, aSex], tab,
							PropWidowhood [indCohort, aSex], tab,
							PropSecondUnionAfterSep [indCohort, aSex], tab,
							PropSecondUnionAfterWidowhood [indCohort, aSex], tab,
							meanAgeUnion_egos [indCohort, aSex]
							], col_table, writeToFile);
			end;
		end;
		EndTableWithHeader();
		
		fileScreenWriteLn (gOutFileKin, ['Total fertility of egos and their mothers'], col_none, writeToFile);
		fileScreenWriteLn (gOutFileKin,
					[
					'Cohort', tab,
					'Gender', tab,
					'TFR_egos', tab,
					'Variance Fert.', tab,
					'TFR1+_egosMother', tab,
					'TFR_Siblings', tab,
					'TFR_egoPartners', tab,
					'TFR_Siblings_r'
					], col_header, writeToFile);
		for indCohort := 0 to nCohorts - 1 do begin
			cohort := gCohortSet[indCohort];
			TFR_Siblings_r := 0;
			if g_SibGrowthDen [indCohort] > 0 then
				TFR_Siblings_r := g_SibGrowthNum [indCohort] / g_SibGrowthDen [indCohort];
			for aSex := man to woman do begin
				fileScreenWriteLn (gOutFileKin,
							[
							cohort, tab,
							sSex[aSex], tab,
							TFR_egos_NC[indCohort, aSex], tab,
							VAR_egos[indCohort, aSex], tab,
							TFR_egoMothers_NC[indCohort, aSex], tab,
							TFR_egos_NC[indCohort, aSex] + VAR_egos[indCohort, aSex] / TFR_egos_NC[indCohort, aSex], tab,
							TFR_egoPartners_NC[indCohort, aSex], tab,
							TFR_Siblings_r
							], col_table, writeToFile);
			end;
		end;
		EndTableWithHeader();
		{TFR_Siblings is m + var / m, the fertility of the mothers of egos that a correct backward
		 algorithm recovers when the growth rate is zero. TFR_Siblings_r is the same target in the
		 stable population growing at rate r: births are weighted by exp(-r a), which gives fewer
		 mothers from the older cohorts, and the value is computed from the female egos alive at 50,
		 so it is the same on the rows of both sexes. It replaces the fitted correction exp(1.2 r)}
		if StablePopulation() then
			fileScreenWriteLn (gOutFileKin, ['Note: TFR_Siblings_r is the value that TFR1+_egosMother should ',
				'reach in the stable population; TFR_Siblings is the same value for a growth rate of zero'], col_none, writeToFile);
		{TFR_egoPartners is the mean number of children, present in the kinship network, of
		 ego's partners who were themselves alive at 50 (a woman) or 60 (a man); its rows give the sex
		 of the partner, not of ego. A man exists only from the union for which he was created, and the
		 children a partner had in a union other than the one with ego may not be in the network,
		 so with repartnering in force the value can be too low. Say so under the table.}
		for indCohort := 0 to nCohorts - 1 do
			if (getCohort_p (gCohortSet[indCohort])^.dp[repartnering_men_par].value > 0) or
			   (getCohort_p (gCohortSet[indCohort])^.dp[repartnering_women_par].value > 0) or
			   (getCohort_p (gCohortSet[indCohort])^.dp[repartnering_wid_men_par].value > 0) or
			   (getCohort_p (gCohortSet[indCohort])^.dp[repartnering_wid_women_par].value > 0) then
				repartneringInForce := true;
		if repartneringInForce then
			fileScreenWriteLn (gOutFileKin, ['Note: repartnering is in force, so TFR_egoPartners counts only ',
				'the children of a partner that are in the kinship network and may be too low'], col_none, writeToFile);
				
		fileScreenWriteLn (gOutFileKin, ['Fertility of female egos who entered at least one union and were living at age 50'], col_none, writeToFile);
		fileScreenWriteLn (gOutFileKin,
					[
					'Cohort', tab,
					'TFR_input', tab,
					'TFR_adjusted', tab,
					'TFR_output', tab,
					'TFR_Kinship', tab
					], col_header, writeToFile);
		for indCohort := 0 to nCohorts - 1 do begin
			cohort := gCohortSet[indCohort];
			calcFertility_NC (g_DistNbChildren[indCohort, allStates50], TFR[woman, allStates50], VARIANCE[woman, allStates50]);
			calcFertility_NC (g_DistNbChildren[indCohort, alive50EverInUnion], TFR[woman, alive50EverInUnion], VARIANCE[woman, alive50EverInUnion]);
			calcFertility_NC (g_DistNbChildren[indCohort, aliveWithFirstPartner50], TFR[woman, aliveWithFirstPartner50], VARIANCE[woman, aliveWithFirstPartner50]);
			TFR_output := computeTFRfromPPRs(getCohort_p (cohort)^.aPrioriPPR_result);
			if g_GENPARAM.FIXED_FERTILITY.value then begin
				TFR_input := TFR_output;
				TFR_adjusted := TFR_output;
			end else begin
				TFR_input := computeTFRfromPPRs(getCohort_p (cohort)^.aPrioriPPR);
				TFR_adjusted := computeTFRfromPPRs(getCohort_p (cohort)^.aPrioriPPR_adjusted);
			end;
			fileScreenWriteLn (gOutFileKin,
						[
						cohort, tab,
						TFR_input, tab,
						TFR_adjusted, tab,
						TFR_output, tab,
						TFR[woman, alive50EverInUnion], tab
						], col_table, writeToFile);
		end;
		EndTableWithHeader();
		if g_GENPARAM.DEBUG.value then begin		
			fileScreenWriteLn (gOutFileKin, ['=========== distNbChildren ========================'], col_none, writeToFile);
			fileScreenWriteLn (gOutFileKin,
						[
						'Cohort', tab,
						'nbChildren', tab,
						'allStates50', tab,
						'alive50EverInUnion', tab,
						'aliveWithFirstPartner50', tab
						], col_header, writeToFile);
			for indCohort := 0 to nCohorts - 1 do begin
				for ind := 0 to kMaxNbChildren do begin
					cohort := gCohortSet[indCohort];
					fileScreenWriteLn (gOutFileKin,
							[
							cohort, tab,
							ind, tab,
							g_DistNbChildren[inCohortSet (cohort, gCohortSet), allStates50, ind], tab,
							g_DistNbChildren[inCohortSet (cohort, gCohortSet), alive50EverInUnion, ind], tab,
							g_DistNbChildren[inCohortSet (cohort, gCohortSet), aliveWithFirstPartner50, ind], tab
							], col_table, writeToFile);
					end;
			end;
		end;
		
		EndTableWithHeader();
		fileScreenWriteLn (gOutFileKin, ['======================================================================'], col_none, writeToFile);
		setLength (PropSingle, 0);
		setLength (meanAgeUnion_egos, 0);
		setLength (meanAgeUnion_egoParents, 0);
		setLength (TFR1PLUS_egoMothers, 0);
		setLength (TFR1PLUS_egos, 0);
		setLength (TFR_egos, 0);
		setLength (TFR_egoMothers_NC, 0);
		setLength (TFR_egos_NC, 0);
		setLength (VAR_egos, 0);
		setLength (MultiRes, 0);
		setLength (gCohortSet, 0);
		setLength (gChildren, 0);
		SetLength (g_fertilityEgosWithAtLeastOneChild, 0);
		SetLength (g_fertilityEgos, 0);
		SetLength (g_NumChildrenEgos, 0);
		SetLength (g_SibGrowthNum, 0);
		SetLength (g_SibGrowthDen, 0);
		SetLength (g_DistNbChildren, 0);
		SetLength (g_UnionTable, 0);
		if g_InfoParents then begin
			SetLength (g_fertilityEgoMothers, 0);
			SetLength (g_NumChildrenEgoMothers, 0);
			SetLength (g_UnionTableEgoParents, 0);
		end;
		SetLength (g_Union, 0);
		SetLength (g_UnionMultiState, 0);
		SetLength (g_UnionDurationMultiState, 0);
	end;
	procedure stuffStringsInRelative (Header, A: TStringArray; cohortEgo, offset_idFamily: longint; var pRelative: pRelativeType);
	var
		s: string;
		longHeader: boolean = true;
		age, ageDef, tickIn, tickOut, cohortIn: longint;
	begin
	// idFamily,id,sex,age,ageDef,status,tickIn,tickOut,linked,ego,useful
		longHeader := (length (Header) > 12);
		age := StrToInt (A[ord(dt_age) + offset_idFamily]);
		ageDef := StrToInt (A[ord(dt_agedef) + offset_idFamily]);
		tickIn := StrToInt (A[ord(dt_tickin) + offset_idFamily]);
		tickOut := StrToInt (A[ord(dt_tickOut) + offset_idFamily]);
		with pRelative^ do begin
			//typeOfKin: KinTypes;
			//kinOf: pRelativeType;
			//birthOrder : longint;
			//ageMotherAtChildbirth: double;
			indNumber := StrToInt (A[ord(dt_id) + offset_idFamily]);
			s := A[ord(dt_sex) + offset_idFamily];
			if s = 'M' then
				gender := man
			else
				gender := woman;
			status := A[ord(dt_status) + offset_idFamily];
			//scanned: boolean;
			ageDeath := ageDef;
			ageAtBirthOfEgo := age - tickIn - 50;
			if longHeader then begin
				cohort := StrToInt (A[ord(dt_cohort) + offset_idFamily]);
				cohortDemReg := StrToInt (A[ord(dt_cohortRegDem) + offset_idFamily]);
			end;
			cohortIn := cohortEgo - ageAtBirthOfEgo;
			if not longHeader then cohort := cohortIn;
			//yearBirth: double;
			//father, mother, prevRelative, nextRelative: pRelativeType;
			//motherUnionNumber: longint; {Union number of biological mother}
			//nUnions: longint;
			//ageUnion: array [1..kMaxNbUnion] of double;
			//ageEndUnion: array [1..kMaxNbUnion] of double;
			//partners: array [1..kMaxNbUnion] of pRelativeType;
			//endOfPartnership: array [1..kMaxNbUnion] of CausesEndUnionType;
			//nbChildren := StrToInt (A[ord(dt_nChildren)]);
			//children: array [1..kMaxNbChildren] of pRelativeType; {only biological children}
		end;
	end;
	function lookForCohortInName (filename: string): longint;
	begin
		result := StrToInt ( copy (filename, 4, 4) );
	end;
	function lookForRelativeById (pRelative: pRelativeType; id: longint): pRelativeType;
	begin
		result := nil;
		while (pRelative <> nil) do begin
			if pRelative^.indNumber = id then begin
				result := pRelative;
				exit;
			end;
			pRelative := pRelative^.nextRelative;
		end;
	end;
	procedure setPartners (pMain, pKinOf: pRelativeType;  kinTypeChild, kinTypeGrandChild: KinTypes);
	var
		pPartner: pRelativeType;
		indPartner: longint;
	begin
		if pMain <> nil then
			for indPartner := 1 to pMain^.nUnions do begin
				pPartner := getPartner (pMain, indPartner);
				if pPartner <> nil then begin
					pPartner^.TypeOfKin := kt_partner;
					pPartner^.kinOf := pKinOf;
					setChildren (pPartner, pMain^.kinOf, kinTypeChild, kinTypeGrandChild);
				end;
			end;
	end;
	
	procedure setChildren (pMain, pKinOf: pRelativeType; kinTypeChild, kinTypeGrandChild: KinTypes);
	var
		pChild: pRelativeType;
		indChildren: longint;
	begin
		if pMain <> nil then
			for indChildren := 1 to getNumChildren (pMain) do begin
				pChild := getChildFromRelative (pMain, indChildren);
				pChild^.TypeOfKin := kinTypeChild;
				pChild^.kinOf := pKinOf;
				if kinTypeGrandChild <> kt_none then begin
					setChildren (pChild, pChild^.kinOf, kinTypeGrandChild, kt_none);
					setPartners (pChild, pChild, kinTypeGrandChild, kt_none);
				end;
			end;
	end;
	
	function readDemocareFile (path, filename: string): boolean;
	const
		kRelativeNetworks = 100;
	var
		f: TFileType;  // Main thread only
		pEgo, pLastRelative, pId, pIdLink: pRelativeType;
		pRels: array of KinshipInfo;
		cohortEgo: longint;
		nRel, indEgo, res: longint;
		aLine: string;
		A, Header: TStringArray;
		democareFields: DemocareTypes;
		kt: KinTypes;
		id,idLink,idFamily: longint;
		linkType: string;
		indKinship, ind: longint;
		indKt: longint;
		nbTotRelatives: longint = 0;
		offset_idFamily: longint = 0;
	begin
		result := false;
		g_InfoParents := false;
		memoWriteLn(['File: ' + path + filename]);
		f := TFileType.Create (path + filename, res, 'READDEMOCAREFILE', f_reset);
		if res <> 0 then begin
			f.Destroy;
			exit;
		end;
		cohortEgo := lookForCohortInName (filename);
		// read header
		readLn (f.fileHandle, aLine);
		Header := aLine.Split (',');
		{the leading idFamily column is optional: files written before it was added
		 start directly with 'id'. offset_idFamily shifts every column index accordingly}
		if (length (Header) > 0) and (CompareText (Header[0], 'idFamily') = 0) then
			offset_idFamily := 0
		else
			offset_idFamily := -1;
		if (length (Header) < ord(dt_tickIn) + offset_idFamily + 1) or
			(CompareText (Header[ord(dt_tickIn) + offset_idFamily], 'tickIn') <> 0) then begin
			if reportFailure (chk_kin_democareKinshipFile, []) then breakOnFailure;
			f.Destroy;
			exit;
		end;
		nRel := 0;
		SetLength (pRels{%H-}, kRelativeNetworks);
		// the two layouts, short (9 columns) and extended (16 columns):
		// [idFamily,]id,sex,age,ageDef,status,tickIn,tickOut,ego
		// [idFamily,]id,sex,age,ageDef,status,tickIn,tickOut,ego,partnershipStatus,cohort,cohortRegDem,relative,byUnion,ageAtTickZero,nChildren
		while not eof (f.fileHandle) do begin
			readLn (f.fileHandle, aLine);
			A := aLine.Split (',');
			indEgo := ord(dt_ego) + offset_idFamily;
			if A[indEgo] = 'TRUE' then begin
				Inc (nRel);
				if nRel > length (pRels) then
				SetLength (pRels, length (pRels) + kRelativeNetworks);
				pEgo := newRelative(nil, nil, nbTotRelatives, kt_ego);
				pEgo^.kinOf := pEgo;
				pLastRelative := pEgo;
				pRels[nRel-1].pEgo := pEgo;
				pRels[nRel-1].nKin := 1;
			end else begin
				{the extended layout records the true kin type in the 'relative' column.
				 Without this a child or a grandchild came back as kt_nonBio and the kin
				 taxonomy of the file was lost on read-back.}
				kt := kt_nonBio;
				if (length (Header) > 12) and (length (A) > ord(dt_relative) + offset_idFamily) then begin
					indKt := GetEnumValue (TypeInfo(KinTypes), A[ord(dt_relative) + offset_idFamily]);
					if (indKt >= ord(low(KinTypes))) and (indKt <= ord(high(KinTypes))) then
						kt := KinTypes (indKt);
				end;
				pLastRelative := newRelative(pLastRelative, pEgo, nbTotRelatives, kt);
				Inc (pRels[nRel-1].nKin);
			end;
			stuffStringsInRelative (Header, A, cohortEgo, offset_idFamily, pLastRelative);
		end;
		f.Destroy;
		// Link file
		filename := copy ( filename, 1, Pos ('.', fileName) - 1 ) + '_link.txt';
		f := TFileType.Create (path + filename, res, 'READDEMOCAREFILE', f_reset);
		if res <> 0 then begin
			f.Destroy;
			exit;
		end;
		readLn (f.fileHandle, aLine);
		Header := aLine.Split (',');
		while not eof (f.fileHandle) do begin
			readLn (f.fileHandle, aLine);
			A := aLine.Split (',');
			id := StrToInt (A[0]);
			idLink := StrToInt (A[1]);
			linkType := A[2];
			idFamily := StrToInt (A[3]);
			pEgo := pRels[idFamily-1].pEgo;
			pId := lookForRelativeById (pEgo, id);
			pIdLink := lookForRelativeById (pEgo, idLink);
			if (pId = nil) or (pIdLink = nil) then begin
				if reportFailure (chk_kin_linkFound, []) then breakOnFailure;
				continue;
			end;
			if linkType = 'M' then begin
				addLastPartner (pId, pIdLink);
				{a marriage row is written from BOTH partners, so the reverse row would
				 otherwise turn a child or a grandchild of ego into a partner. Only a
				 relative whose type is still unknown may be typed here.}
				if (pIdLink^.typeOfKin = kt_nonBio) then begin
					pIdLink^.typeOfKin := kt_partner;
					pIdLink^.kinOf := pId;
				end;
			end else begin
				addChildToParent (pId, pIdLink);
				pIdLink^.mother := pId;
			end;
		end;
		f.Destroy;
		for indKinship := 0 to nRel-1 do begin
			pEgo := pRels[indKinship].pEgo;
			setChildren (pEgo, pEgo, kt_child, kt_grandChild);
			setPartners (pEgo, pEgo, kt_child, kt_grandChild);
		end;
		
		initComputeStatesKinship ( kinshipSearchCohorts (pRels, nRel) );
		for ind := 1 to nRel do begin
			addToStatesKinship (pRels[ind-1].pEgo);
		end;
		computeStatesKinship;
		SetLength (pRels, 0);
		result := true;
	end;
	procedure calcDateBirth (var yearBirthToCompute: double; yearBirthRef: double; ageObjective, ageRef: double);
	// yearBirthRef is a known year of birth and age 'ageRef' is age at a precise moment of time
	// we are going to compute year of birth 'yearBirthToCompute' of a person who is aged 'ageObjective' at the same moment
	var
		diffAge: double;
	begin
		diffAge := ageRef - ageObjective;
		yearBirthToCompute := yearBirthRef + diffAge;
	end;
	function isBloodKin (pRelative: pRelativeType): boolean;
	begin
		result := (pRelative^.kinOf^.typeOfKin = kt_ego);
	end;
	
	function byUnion (pEgo, pRelative: pRelativeType): boolean;
	begin
		//all kin by union except ego's partner who has ego as 'kinOf'
		result := (pRelative^.kinOf <> pEgo);
	end;
	function fieldEnabled (fn: FieldNamesTypes): boolean;
	begin
		result := fn in g_GENPARAM.OUTPUT_FIELDS.value;
	end;
	
	{'marginBelow' is the number of years the state array extends below minVal. It used to be
	 kStateRangeLengthLimit for every array; the children and groom arrays now reach further
	 down, because the deepest ascendants are looked up several generations before the first
	 cohort of the range and the old margin of 30 years piled all of them into the first cell.}
	function lookInRange (index, minVal, maxVal: longint; var state: array of longint;
							marginBelow: longint = kStateRangeLengthLimit): longint;
	// Given a range of years for birth cohorts with precalculated information,
	//  returns the closest birth cohort in the range when asking for year 'index'
	var
		indexInExtraRange: longint;
	begin
		if length (state) > 0 then begin
			indexInExtraRange := max (0, index - (minVal - marginBelow));
			indexInExtraRange := min (length (state) - 1, indexInExtraRange);
			InterlockedIncrement (state [indexInExtraRange]);
		end;
		result := min (maxVal, max (minVal, index)) - minVal;
	end;
	{Row of the diagnostic arrays for the person the lookup is made for: ego's own generation in
	 the middle, the ascendants above it and the descendants below.}
	function generationRowOfKin (typeOfKin: KinTypes): longint;
	begin
		result := kinGenerationRow (kinGeneration [typeOfKin]);
	end;
	{Records one search and how far it had to go from what it asked for. 'cell' is the cohort
	 asked for, already turned into an index of the array, and is clamped here because a search
	 can be for a cohort outside even the widened span. 'distance' is in years, zero when the
	 search found exactly what it asked for.}
	procedure countSearch (var total, missed, years: array of arrayOfLongint;
							gen, cell, distance: longint);
	begin
		if (gen < 0) or (length (total) <= gen) then exit;
		if (length (total [gen]) = 0) then exit;
		if (cell < 0) then cell := 0;
		if (cell > length (total [gen]) - 1) then cell := length (total [gen]) - 1;
		InterLockedIncrement (total [gen, cell]);
		if (distance <> 0) then begin
			InterLockedIncrement (missed [gen, cell]);
			InterLockedExchangeAdd (years [gen, cell], abs (distance));
		end;
	end;
	function lookInChildrenRange (cohortChild: longint; typeOfKin: KinTypes = kt_ego): longint;
	var
		gen: longint;
	begin
		gen := generationRowOfKin (typeOfKin);
		InterLockedIncrement (gChildLookupsSeen);
		if (cohortChild < gFirstCohortAncestorsChildren) then begin
			InterLockedIncrement (gChildLookupsClamped);
			gChildClampWorst := max (gChildClampWorst, gFirstCohortAncestorsChildren - cohortChild);
		end else if (cohortChild > gLastCohortAncestorsChildren) then begin
			InterLockedIncrement (gChildLookupsClamped);
			gChildClampWorst := max (gChildClampWorst, cohortChild - gLastCohortAncestorsChildren);
		end;
		if (length (gStateChildren) > gen) then
			result := lookInRange (cohortChild, gFirstCohortAncestorsChildren, gLastCohortAncestorsChildren,
									gStateChildren [gen], gChildStateMarginBelow)
		else
			result := min (gLastCohortAncestorsChildren, max (gFirstCohortAncestorsChildren, cohortChild))
						- gFirstCohortAncestorsChildren;
	end;
	function lookInMothersRange (cohortMother: longint): longint;
	begin
		result := lookInRange (cohortMother, gFirstCohortWomen, gLastCohortWomen, gStateMothers);
	end;
	
	function lookInBridesRange (cohortBride: longint): longint;
	begin
		result := lookInRange (cohortBride, gFirstCohortBrides, gLastCohortBrides, gStateBrides);
	end;
	
	function lookInGroomsRange (cohortGroom: longint; typeOfKin: KinTypes = kt_ego): longint;
	var
		gen: longint;
	begin
		gen := generationRowOfKin (typeOfKin);
		if (length (gStateGrooms) > gen) then
			result := lookInRange (cohortGroom, gFirstCohortGrooms, gLastCohortGrooms,
									gStateGrooms [gen], gGroomStateMarginBelow)
		else
			result := min (gLastCohortGrooms, max (gFirstCohortGrooms, cohortGroom)) - gFirstCohortGrooms;
	end;
	
	function lookInYearsUnionRange (yearUnion: longint): longint;
	begin
		result := lookInRange (yearUnion, gFirstYearUnions, gLastYearUnions, gStateYearUnions);
	end;
	
	procedure checkBrides (where: string; arrayMothers: boolean = true);
	var
		cohortWomanInd, ageUnionWomanInd, ind, size, res: longint;
		cohortWoman, ageUnionWoman: longint;
		womanInd, indUnion: longint;
        womanMemBlock: TPersonMemoryBlock;
		check: boolean = true;
		brideFound: boolean;
		f: TFileType;
	begin
		if checkDirResult () then begin
			f := TFileType.Create(gPathToResult + 'ProblemBrides.txt', res, 'ProblemBrides');
			if res <> 0 then begin
				f.Destroy;
				exit;
			end;
			for cohortWomanInd := 0 to (gLastCohortBrides - gFirstCohortBrides) do begin
				cohortWoman := cohortWomanInd + gFirstCohortBrides;
				for ageUnionWomanInd := 0 to kMaxAgeUnion_women-kMinAgeUnion_women do begin
					ageUnionWoman := ageUnionWomanInd + kMinAgeUnion_women;
					size := g_RangeBridesNb[cohortWomanInd, ageUnionWomanInd] - 1;
					for ind := 0 to size do begin
						womanInd := g_RangeBridesInfo[cohortWomanInd, ageUnionWomanInd, ind];
                        womanMemBlock := getWomanFromBigArray (womanInd, arrayMothers);
						if (not womanMemBlock.checkOwnUnionStates) or not (womanMemBlock.checkOwnChildrenList)  then begin
							memoWriteLn (['===> ERROR: ', womanMemBlock.idPerson, ' has problems, stored at (', cohortWomanInd, ',', ageUnionWomanInd, ',', ind, ')']);
							bWriteLn (f, ['===> ERROR: ', womanMemBlock.idPerson, ' has problems, stored at (', cohortWomanInd, ',', ageUnionWomanInd, ',', ind, ')']);
							check := false;
						end;
						if (cohortWoman <> womanMemBlock.cohort) then begin
							memoWriteLn (['===> ERROR: ', womanMemBlock.idPerson, ' bad cohort (', cohortWomanInd, ',', ageUnionWomanInd, ',', ind, ')']);
							bWriteLn (f, ['===> ERROR: ', womanMemBlock.idPerson, ' bad cohort (', cohortWomanInd, ',', ageUnionWomanInd, ',', ind, ')']);
							check := false;
						end;
						brideFound := false;
						indUnion := 0;
						while (indUnion < womanMemBlock.unionStates.nbUnions) and not brideFound do begin
							brideFound := ageUnionWoman = trunc ( womanMemBlock.unionStates.Unions [indUnion].ages[le_union, woman]);
							Inc (indUnion);
						end;
						if not brideFound then begin
							memoWriteLn ([womanMemBlock.idPerson, ' bad age union (', cohortWomanInd, ',', ageUnionWomanInd, ',', ind, ')']);
							bWriteLn (f, [womanMemBlock.idPerson, ' bad age union (', cohortWomanInd, ',', ageUnionWomanInd, ',', ind, ')']);
							check := false;
						end;
					end;
				end;
			end;
			if check then begin
				memoWriteLn ([Where, ': all brides checked OK!']);
				bWriteLn (f, [Where, ': all brides checked OK!']);
			end else begin
				if reportFailure (chk_kin_brides, []) then breakOnFailure;
			end;
			f.Destroy;
		end;
end;
procedure checkChildren (where: string);
	var
		cohortChildInd, ind, size, res: longint;
		cohortChild: longint;
		womanInd: longint;
		check: boolean = true;
		f: TFileType;
	begin
		if checkDirResult () then begin
			f := TFileType.Create (gPathToResult + 'ProblemChildren.txt', res, 'ProblemChildren');
			if (res <> 0) then begin
				f.Destroy;
				exit;
			end;
			for cohortChildInd := 0 to (gLastCohortAncestorsChildren - gFirstCohortAncestorsChildren) do begin
				cohortChild := cohortChildInd + gFirstCohortAncestorsChildren;
				if g_RangeBirthsNb[cohortChildInd] > 0 then
				begin
					size := g_RangeBirthsNb[cohortChildInd] - 1;
					for ind := 0 to size do begin
						womanInd := g_RangeBirthsInfo[cohortChildInd, ind];
						if (not getWomanFromBigArray (womanInd).checkOwnUnionStates) or not (getWomanFromBigArray (womanInd).checkOwnChildrenList)  then begin
							memoWriteLn (['===> ERROR: ', getWomanFromBigArray (womanInd).idPerson, ' has problems, stored at (', cohortChildInd, ',', ind, ')']);
							bWriteLn (f, [getWomanFromBigArray (womanInd).idPerson, ' has problems, stored at (', cohortChildInd, ',', ind, ')']);
							check := false;
						end;
						if not getWomanFromBigArray (womanInd).hasChild (cohortChild) then begin
							memoWriteLn (['===> ERROR: ', getWomanFromBigArray (womanInd).idPerson, ' child missing (', cohortChildInd, ',', ind, ')']);
							bWriteLn (f, [getWomanFromBigArray (womanInd).idPerson, ' child missing (', cohortChildInd, ',', ind, ')']);
							check := false;
						end;
					end;
					if not getWomanFromBigArray (womanInd).hasChild (cohortChild) then begin
						memoWriteLn (['===> ERROR: ', getWomanFromBigArray (womanInd).idPerson, ' child missing (', cohortChildInd, ',', ind, ')']);
						bWriteLn (f, [getWomanFromBigArray (womanInd).idPerson, ' child missing (', cohortChildInd, ',', ind, ')']);
						check := false;
					end;
				end;
			end;
			if check then begin
				memoWriteLn ([Where, ': all children checked OK!']);
				bWriteLn (f, [Where, ': all children checked OK!']);
			end else
				if reportFailure (chk_kin_childrenCheckChildren, []) then breakOnFailure;
			f.Destroy;
		end;
end;
	function findEgo (pRelative: pRelativeType): pRelativeType;
	begin
		while (pRelative^.prevRelative <> nil) do
			pRelative := pRelative^.prevRelative;
		result := pRelative;
	end;
	
	function getAgeUnionSelected (randomGenerator: TRandomNumberGenerator;
                                    womanInd: longint;
                                    ageUnionWoman: longint;
                                    ageUnionMan: longint = kNotDefined;
                                    arrayMothers: boolean = true): double;
	{Get exact woman age at union based on age at union woman in integer or age at union of a partner}
	var
		indUnion, indUnionSelected, numPossibleGrooms, ageUnion: longint;
		distance, bestDistance: longint;	{the union nearest in age, when none is at the age asked}
		setGrooms: set of char;
		sexSel: Sex;
		womanMemBlock: TPersonMemoryBlock;
	begin
		result := 0;
		setGrooms := [];
// look for a specific union, taking into account that the women could have had two or more in the same year
		numPossibleGrooms := 0;
		indUnionSelected := 0;
		if ageUnionWoman > 0 then begin
			sexSel := woman;
			ageUnion := ageUnionWoman;
		end else begin
			sexSel := man;
			ageUnion := ageUnionMan;
		end;
		womanMemBlock := getWomanFromBigArray (womanInd, arrayMothers);
		for indUnion := 1 to womanMemBlock.unionStates.nbUnions do
			if (trunc (womanMemBlock.unionStates.Unions [indUnion - 1].ages[le_union, sexSel]) = ageUnion) or
			(trunc (womanMemBlock.unionStates.Unions [indUnion - 1].ages[le_union, sexSel]) + 1 = ageUnion) then begin
				numPossibleGrooms := numPossibleGrooms + 1;
				setGrooms := setGrooms + [char (indUnion)];
				indUnionSelected := indUnion;
			end;
		if numPossibleGrooms > 1 then begin
			indUnionSelected := longint ( elementInSet (setGrooms, trunc (randomGenerator.alea (0, numPossibleGrooms-0.0000000001))) );
		end;
		{No union at the age at union the index gave (the age may have been clamped into the
		 axis of the index): the union nearest in age is taken, and the case is counted in the
		 verification table and named in the log. Without this, indUnionSelected stayed 0 and the
		 line below read the union of index -1. A woman with no union at all cannot be in a bride
		 index, so that case stops the run with its reason.}
		bestDistance := 0;
		if (indUnionSelected = 0) then begin
			if (womanMemBlock.unionStates.nbUnions = 0) then begin
				if reportFailure (chk_kin_possibleGroomExists, ['woman ', womanMemBlock.idPerson, ': no union at all']) then
					breakOnFailure;
				myHalt (['getAgeUnionSelected: woman ', womanMemBlock.idPerson, ' of a bride index has no union']);
			end;
			bestDistance := maxLongint;
			for indUnion := 1 to womanMemBlock.unionStates.nbUnions do begin
				distance := abs (trunc (womanMemBlock.unionStates.Unions [indUnion - 1].ages[le_union, sexSel]) - ageUnion);
				if (distance < bestDistance) then begin
					bestDistance := distance;
					indUnionSelected := indUnion;
				end;
			end;
		end;
		checkFalse (chk_kin_possibleGroomExists, (numPossibleGrooms = 0),
				['woman ', womanMemBlock.idPerson, ', age at union asked ', ageUnion,
				 ', union ', indUnionSelected, ' taken, ', bestDistance, ' years away']);
// >>> Claude 2026-12-03 start  KF-270 the text said 6 for a test at 9, and writeAndWait lit the error indicator: a
// warning above kWarnNbUnion (15), which does not
//if (indUnionSelected > 9) then
//	writeAndWait ('WARNING ==> indUnionSelected greater than 6 in getAgeUnionSelected');
		if (indUnionSelected > kWarnNbUnion) then
			memoWriteLn (['===> WARNING: getAgeUnionSelected: union ', indUnionSelected, ' of woman ',
					womanMemBlock.idPerson, ' chosen (more than ', kWarnNbUnion, ' unions)']);
// <<< Claude 2026-12-03 end
		result := womanMemBlock.unionStates.Unions [indUnionSelected - 1].ages[le_union, woman];
	end;
	
	function lookingForABrideByAgeAndCohort (randomGenerator: TRandomNumberGenerator;
                                    cohortWoman, ageUnionWoman: longint;
                                    out ageUnionSelected: double
									{type of kin of the man this bride is for, so that the search outcome
									 can be counted by generation as the other two algorithms are}
									; typeOfKinMan: KinTypes = kt_ego
									): longint;
	var
		cohortWomanInd, indBride, ageUnionWomanInd: longint;
		womanInd: longint;
		nAges, indTried, step, ageUnionWomanIndAsked: longint;
	begin
		cohortWomanInd := lookInBridesRange (cohortWoman);
		{the clamp into the axis of the index is now counted and named in the log}
		ageUnionWomanInd := ageUnionWoman - kMinAgeUnion_women;
		checkFalse (chk_kin_ageUnionWomanIndex, (ageUnionWomanInd < 0) or (ageUnionWomanInd > high (g_RangeBridesNb [cohortWomanInd])),
				['bride looked up in cohort ', cohortWoman, ' at age ', ageUnionWoman]);
		ageUnionWomanInd := min (high (g_RangeBridesNb [cohortWomanInd]), max (0, ageUnionWomanInd));
		{Look for a bride with approximately the same age at union. This loop used to be
		 unbounded: it stepped the age index up or down until it found a non empty cell, with
		 nothing stopping it at the ends of the array. One thinly populated cohort would have
		 walked it off the end, a range error with checking on and a read out of bounds
		 without. selectMother does the same kind of search for a neighbouring cohort and
		 bounds it, which is the pattern followed here.
		 The preferred direction is kept, up for a young bride and down for an older one, but
		 the search now stops at the array bounds and then tries the other direction before
		 giving up. Giving up is reported through the verification table rather than silently.}
		nAges := length (g_RangeBridesNb[cohortWomanInd]);
		ageUnionWomanIndAsked := ageUnionWomanInd;
		indTried := ageUnionWomanInd;
		if (ageUnionWoman < 20) then step := 1 else step := -1;
		while (indTried >= 0) and (indTried < nAges) and
				(g_RangeBridesNb[cohortWomanInd, indTried] = 0) do
			indTried := indTried + step;
		if (indTried < 0) or (indTried >= nAges) or
				(g_RangeBridesNb[cohortWomanInd, indTried] = 0) then begin
			{nothing in the preferred direction, so sweep the other way from where we started}
			indTried := ageUnionWomanInd - step;
			while (indTried >= 0) and (indTried < nAges) and
					(g_RangeBridesNb[cohortWomanInd, indTried] = 0) do
				indTried := indTried - step;
		end;
		if (indTried < 0) or (indTried >= nAges) or
				(g_RangeBridesNb[cohortWomanInd, indTried] = 0) then begin
			{The caller feeds the result straight into getWomanFromBigArray without testing it,
			 so returning a sentinel would only move the out of bounds access one line down.
			 selectMother halts in the same situation, for the same reason, and this follows
			 it. The message names the cohort so the cause is diagnosable: an empty bride
			 cohort means the bride cohort range covers years the simulation produced no
			 brides for. Trying neighbouring cohorts first, as selectMother does, would make
			 this much rarer and is the obvious next improvement.}
			if reportFailure (chk_kin_noBrideAvailable,
					['cohort ', cohortWoman, ', age at union ', ageUnionWoman,
					 ': no bride at any age at union in that cohort']) then
				breakOnFailure;
			myHalt (['Bad, bad: no bride in g_RangeBridesInfo for cohort ', cohortWoman,
					' at any age at union']);
		end;
		ageUnionWomanInd := indTried;
		{Did this man find a bride of the cohort and age at union he was looking for? The cohort
		 is clamped by lookInBridesRange and the age at union may have moved in the sweep above,
		 both counted in years. The cell is the cohort the bride index was keyed by, which is
		 the woman's own cohort here and the man's in the other two algorithms, so the axis is
		 'the cohort the search was keyed by' rather than any one person's cohort.}
		countSearch (gBrideSearch, gBrideSearchMiss, gBrideSearchYears,
				generationRowOfKin (typeOfKinMan),
				cohortWoman - (gFirstCohortGrooms - gGroomStateMarginBelow),
				abs ((gFirstCohortBrides + cohortWomanInd) - cohortWoman) +
				abs (ageUnionWomanInd - ageUnionWomanIndAsked));
		indBride := trunc ( randomGenerator.alea ( 0, g_RangeBridesNb[cohortWomanInd, ageUnionWomanInd] - 0.00000000001 ) );
		womanInd := g_RangeBridesInfo[cohortWomanInd, ageUnionWomanInd, indBride];
		
		ageUnionSelected := getAgeUnionSelected (randomGenerator, womanInd, ageUnionWomanInd + kMinAgeUnion_women, kNotDefined, gThisIsNotAnArrayOfBrides);
		result := womanInd;
	end;
	function sharePct (part, whole: longint): string;
	begin
		if (whole <= 0) then
			result := 'n/a'
		else
			result := str_float (100.0 * part / whole) + ' per cent';
	end;
	function groomAgeBand (ageUnionMan: longint): longint;
	{which band of kGroomAgeBandFirst this age at union falls in}
	begin
		result := 0;
		while (result < kNbGroomAgeBands - 1) and (ageUnionMan >= kGroomAgeBandFirst [result + 1]) do
			Inc (result);
	end;

	procedure countPoolCell (var a: array of arrayOfLongint; cohortInd, ageInd: longint);
	{one cell of one of the pool maps. Everything is bounds checked here rather than at the
	 half dozen call sites: these are statistics, and a cohort or an age outside the map is a
	 reason to count nothing, never a reason to stop a run. The increment is atomic because
	 three of the five maps are filled from the worker threads.}
	begin
		if (cohortInd < 0) or (cohortInd >= length (a)) then exit;
		if (ageInd < 0) or (ageInd >= length (a [cohortInd])) then exit;
		InterLockedIncrement (a [cohortInd, ageInd]);
	end;
	procedure countGroomUnion (cohortMan, ageUnionMan: longint);
	{one union the simulation produced, entered in the two way count whether or not its
	 groom cohort is inside the range. The cohort is clamped into the widened span, so the
	 two end cells hold everything beyond kStateRangeLengthLimit years out; the chart says
	 so in its axis labels.}
	var
		cohortInd: longint;
	begin
		if (length (gStateGroomsByAge) = 0) then exit;
		cohortInd := cohortMan - (gFirstCohortGrooms - kStateRangeLengthLimit);
		cohortInd := min (length (gStateGroomsByAge) - 1, max (0, cohortInd));
		InterLockedIncrement (gStateGroomsByAge [cohortInd, groomAgeBand (ageUnionMan)]);
	end;

	const
		kNearestGroomRows = 3;		{the covered cohorts a groom born outside them draws from}
		kCoveredRowShare = 0.25;	{a row is covered when it has at least this share of the
									 median of the rows that have any bride}
		kCoveredRowMinimum = 100;	{and at least this number of brides}

	{Which rows of the index of brides by groom cohort can answer a groom. A row is covered
	 when its brides, all ages at union together, are at least kCoveredRowShare of the median row
	 and at least kCoveredRowMinimum. The covered rows are taken as one block from the first such
	 row to the last. Under a stable population every groom is looked up in one cohort, and the
	 whole range is left as it is.}
	procedure setCoveredGroomRows;
	var
		nRows, row, ind, tmp, nNonEmpty: longint;
		totals, sorted: array of longint;
		median, threshold: double;
	begin
		nRows := length (g_RangeBridesForGrooms_Nb);
		gFirstCoveredGroomRow := 0;
		gLastCoveredGroomRow := nRows - 1;
		gGroomsOutsideCoveredRows := 0;
		if StablePopulation () or (nRows = 0) then
			exit;
		setLength (totals{%H-}, nRows);
		setLength (sorted{%H-}, 0);
		nNonEmpty := 0;
		for row := 0 to nRows - 1 do begin
			totals [row] := 0;
			for ind := 0 to high (g_RangeBridesForGrooms_Nb [row]) do
				totals [row] := totals [row] + g_RangeBridesForGrooms_Nb [row, ind];
			if (totals [row] > 0) then begin
				Inc (nNonEmpty);
				setLength (sorted, nNonEmpty);
				sorted [nNonEmpty - 1] := totals [row];
			end;
		end;
		if (nNonEmpty = 0) then
			exit;
		{the median of the rows that have any bride, by a plain insertion sort: a few hundred rows}
		for row := 1 to nNonEmpty - 1 do begin
			ind := row;
			while (ind > 0) and (sorted [ind - 1] > sorted [ind]) do begin
				tmp := sorted [ind]; sorted [ind] := sorted [ind - 1]; sorted [ind - 1] := tmp;
				Dec (ind);
			end;
		end;
		median := sorted [nNonEmpty div 2];
		threshold := max (kCoveredRowMinimum, kCoveredRowShare * median);
		gFirstCoveredGroomRow := 0;
		while (gFirstCoveredGroomRow < nRows - 1) and (totals [gFirstCoveredGroomRow] < threshold) do
			Inc (gFirstCoveredGroomRow);
		gLastCoveredGroomRow := nRows - 1;
		while (gLastCoveredGroomRow > gFirstCoveredGroomRow) and (totals [gLastCoveredGroomRow] < threshold) do
			Dec (gLastCoveredGroomRow);
		memoWriteLn (['Brides for grooms born ', gFirstCohortGrooms + gFirstCoveredGroomRow, ' to ',
				gFirstCohortGrooms + gLastCoveredGroomRow, ' (each of these cohorts has at least ',
				round (threshold), ' brides); a groom born outside takes his bride from one of the ',
				kNearestGroomRows, ' nearest of these cohorts']);
		setLength (totals, 0);
		setLength (sorted, 0);
	end;

	{groomWarning below is the text of the groom range warning, kept in a variable because it
	 now goes to two places: the memo and the note of the check that caught each case.}
	procedure reportIndexCoverage;
	{Says once, at the end of initMotherhood, how much of what the simulation produced actually
	 reached the two indexes that the kinship reconstruction reads from, and which compile time
	 constant to widen when something was lost.
	 Two separate losses, both on the WRITE side:
	   grooms   a union whose implied groom cohort falls outside [gFirstCohortGrooms,
	            gLastCohortGrooms] is not entered in g_RangeBridesForGrooms_Info, so that
	            groom can never be found when a bride is looked up by his cohort.
	   children a child born outside [gFirstCohortAncestorsChildren,
	            gLastCohortAncestorsChildren] is not entered in g_RangeBirthsInfo, so it can
	            never be chosen as a relative.
	 Note that this is NOT what gStateGrooms and gStateChildren measure. Those are filled by
	 lookInRange, on the READ side, and record queries that fell outside the range and were
	 then clamped to the nearest cohort in it. A run can have no read overflow at all and
	 still be losing unions and children here, which is why the two charts never showed N35.
	 The ranges come from constants in Declarations.pas and cannot be set from the
	 configuration file, so the advice names the constant and the number of years.}
	var
		advice, groomWarning, childrenNote: string;
	begin
		{What the share of children outside the index means depends on the run, and until now the
		 line said only the first of the two. Under a stable population the index covers one
		 cohort on purpose and almost every child is born outside it, so the share is close to a
		 hundred per cent by construction and says nothing. Under variable regimes a child born
		 outside the range is a child the kinship reconstruction can never pick, and the two
		 shortfalls say how many years the range would have to widen to take them all. They were
		 counted and never reported, which is what made them look like dead counters.}
		if StablePopulation () then
			childrenNote := ' outside the indexed cohorts, which is by design: the index has the ' +
					'mothers who gave birth in each cohort, and a stable population run indexes ' +
					'one cohort only). '
		else if (gChildrenSkipped = 0) then
			childrenNote := ' outside the indexed cohorts). '
		else
			childrenNote := ' outside the indexed cohorts, and under variable regimes that is a ' +
					'loss: the range would have to widen by ' + IntToStr (gChildShortfallBelow) +
					' years below and ' + IntToStr (gChildShortfallAbove) +
					' years above to take them all). ';
		memoWriteLn (['Index coverage. Unions in the groom index: ',
				gGroomUnionsSeen - gGroomCohortSkipped, ' of ', gGroomUnionsSeen,
				' (', sharePct (gGroomCohortSkipped, gGroomUnionsSeen), ' lost, and a loss it is). ',
				'Children in the birth index: ',
				gChildrenSeen - gChildrenSkipped, ' of ', gChildrenSeen,
				' (', sharePct (gChildrenSkipped, gChildrenSeen),
				childrenNote,
				'Women in the bride index: ',
				gBrideWomenSeen - gBrideWomenSkipped, ' of ', gBrideWomenSeen,
				' (', sharePct (gBrideWomenSkipped, gBrideWomenSeen), ' lost, and a loss it is). ',
				'Searches for a mother answered from another cohort: ',
				gChildLookupsClamped, ' of ', gChildLookupsSeen,
				' (', sharePct (gChildLookupsClamped, gChildLookupsSeen),
				'), at most ', gChildClampWorst, ' years away']);
		if (gGroomCohortSkipped > 0) then begin
			{The advice this warning used to give was wrong, and wrong in the direction that costs a
			 rebuild for nothing. It named kMaxAgeUnion_men as the constant to raise, but in the branch
			 that computes the range for variable regimes the lower bound did not mention that constant
			 at all, so raising it would have moved nothing. The range itself is now derived from the
			 ages the union model can produce, in initMotherhood, so under variable regimes it covers
			 every groom cohort the model can imply and this warning should no longer appear. If it does,
			 the range computation is at fault and not the constants.
			 Under a stable population the pools are deliberately narrow, to save memory: the brides are
			 restricted to the cohorts within kMaxDiffAgeUnion_men_olderWomen and
			 kMaxDiffAgeUnion_women_olderMen of the children being simulated, and the groom range is
			 built from the same two constants. Nothing in the union model enforces them, so a union with
			 a wider age gap is produced and lost from the index. There the two constants are the ones to
			 widen, at the price of a larger bride pool.}
			advice := '';
			if StablePopulation () then begin
				if (gGroomShortfallBelow > 0) then
					advice := advice + ' The pools of a stable population run are bounded by the two ' +
							'age difference constants. Raise kMaxDiffAgeUnion_women_olderMen from ' +
							IntToStr (kMaxDiffAgeUnion_women_olderMen) + ' to at least ' +
							IntToStr (kMaxDiffAgeUnion_women_olderMen + gGroomShortfallBelow) + '.';
				if (gGroomShortfallAbove > 0) then
					advice := advice + ' Raise kMaxDiffAgeUnion_men_olderWomen from ' +
							IntToStr (kMaxDiffAgeUnion_men_olderWomen) + ' to at least ' +
							IntToStr (kMaxDiffAgeUnion_men_olderWomen + gGroomShortfallAbove) + '.';
			end else
				advice := advice + ' Under variable demographic regimes the range is computed in ' +
						'initMotherhood from kMinAgeUnion_women, kMaxAgeUnion_women, kMinAgeUnion_men ' +
						'and kMaxAgeUnion_men, and is meant to cover every groom cohort the union model ' +
						'can imply. A failure here means that computation is wrong, not that one of the ' +
						'constants is too small.';
			{This used to go through writeAndWait, which counts the message as a problem of its
			 own in the verification table. But every union this warning is about was already
			 caught, one by one, by chk_kin_groomCohortRange in addGroomsInfo, so the one fault
			 was counted twice: as the failures of a check and as a reported problem. The run that
			 showed it announced three failures where two unions had fallen outside one range.
			 The summary and the advice are now written to the memo as an ordinary warning, and
			 the same text is attached to that check as its note, so it appears under the check in
			 verification.txt beside the cases it caught. Nothing is lost: the red indicator is
			 lit by the check, which is where the fault was seen.}
			groomWarning := '===> WARNING: the range of groom birth cohorts is too narrow. ' +
					IntToStr (gGroomCohortSkipped) + ' unions of ' + IntToStr (gGroomUnionsSeen) +
					' (' + sharePct (gGroomCohortSkipped, gGroomUnionsSeen) +
					') could not be entered in the groom index, whose cohorts run ' +
					IntToStr (gFirstCohortGrooms) + ' to ' + IntToStr (gLastCohortGrooms) +
					'. Widest miss: ' + IntToStr (gGroomShortfallBelow) + ' years below and ' +
					IntToStr (gGroomShortfallAbove) + ' years above.' + advice +
					' The constants are in Declarations.pas and the program must be rebuilt after changing them.';
			memoWriteLn ([groomWarning]);
			setCheckNote (chk_kin_groomCohortRange, groomWarning);
		end;
		{No warning for children not entered in the birth index. That index holds, for each
		 cohort, the mothers who gave birth in it, and selectMother deliberately answers every
		 query from inside the range even when the child was born outside it: see the comment
		 at the head of selectMother. Under a stable population the program simulates ONE
		 cohort on purpose and reuses it for all years, so almost every child is born outside
		 the indexed year and the share not indexed is close to 100 per cent by construction.
		 Reporting that as a fault was alarming and wrong.
		 What does matter is the read side: how often a mother had to be taken from a cohort
		 other than the child's, and how many years away. Under a stable population that
		 substitution is exact. Under variable rates it draws the mother from a different
		 fertility regime, so the distance is a measure of the error.}
		if (gBrideWomenSkipped > 0) then
			writeAndWait ('===> WARNING: the range of bride birth cohorts is too narrow. ' +
					IntToStr (gBrideWomenSkipped) + ' women of ' + IntToStr (gBrideWomenSeen) +
					' (' + sharePct (gBrideWomenSkipped, gBrideWomenSeen) +
					') were born outside the cohorts ' + IntToStr (gFirstCohortBrides) + ' to ' +
					IntToStr (gLastCohortBrides) + ', so NONE of their unions are in the bride index. ' +
					'Widest miss: ' + IntToStr (gBrideShortfallBelow) + ' years below and ' +
					IntToStr (gBrideShortfallAbove) + ' years above. The range comes from ' +
					'kMaxDiffAgeUnion_men_olderWomen and kMaxDiffAgeUnion_women_olderMen for a stable ' +
					'population, and from kMaxAgeUnion_women and kMinAgeUnion_women otherwise, all in ' +
					'Declarations.pas.');
	end;
	{The READ side, reported at the END of the run rather than at the end of initMotherhood: the
	 searches counted here are made while the kinship is being built, which happens after
	 initMotherhood returns, so reporting them there would only ever print zeros.
	 What it says, for each of the two searches the reconstruction depends on: how many were
	 answered exactly, that is from the cohort and the age at union asked for, and how far the
	 others had to go. A search answered from a neighbouring cell still produces a relative, so
	 nothing is lost in the sense N35 loses unions, but the relative comes from a slightly
	 different regime, and under variable rates that is an error whose size is the distance.}
	procedure reportSearchOutcome;
	var
		searches, missed, years: longint;
		totSearches, totMissed, totYears: longint;
		procedure sumOne (const total, miss, yrs: array of arrayOfLongint; row: longint);
		var
			c: longint;
		begin
			searches := 0;
			missed := 0;
			years := 0;
			if (row >= length (total)) then exit;
			for c := 0 to length (total [row]) - 1 do begin
				searches := searches + total [row, c];
				missed := missed + miss [row, c];
				years := years + yrs [row, c];
			end;
		end;
		procedure reportOne (const total, miss, yrs: array of arrayOfLongint; what: string);
		var
			gen, genRow: longint;
		begin
			totSearches := 0;
			totMissed := 0;
			totYears := 0;
			for gen := kMinKinGeneration to kMaxKinGeneration do begin
				genRow := kinGenerationRow (gen);
				sumOne (total, miss, yrs, genRow);
				totSearches := totSearches + searches;
				totMissed := totMissed + missed;
				totYears := totYears + years;
				if (searches > 0) and (missed > 0) then
					memoWriteLn ([what, ' for the ', str_kinGeneration [gen], ': ', searches,
							', of which ', missed, ' answered from another cell (',
							sharePct (missed, searches), '), on average ',
							str_float (years / missed), ' years away']);
			end;
			{Say something in every case, including the case where the count is zero, which is
			 otherwise indistinguishable from the report not having run.}
			{The old wording gave one reason, that no kinship was built, which is false whenever
			 the kin asked for do not call for that search at all. A run of ego, partner, children
			 and grandchildren builds ten thousand trees and never looks for a mother, since it
			 asks for no ancestors, and the report then said the counts were empty because nothing
			 had been built.}
			if (totSearches = 0) then
				memoWriteLn ([what, ': none recorded, which means either that no kinship was built ',
						'or that the kin asked for never call for this search. A run with no ',
						'ancestors among the selected kin never looks for a mother'])
			else if (totMissed = 0) then
				memoWriteLn ([what, ', all generations: ', totSearches,
						', every one found the cell it asked for'])
			else
				memoWriteLn ([what, ', all generations: ', totSearches, ', of which ', totMissed,
						' answered from another cell (', sharePct (totMissed, totSearches),
						'), on average ', str_float (totYears / max (1, totMissed)),
						' years away over the ones that missed']);
		end;
	begin
		reportOne (gMotherSearch, gMotherSearchMiss, gMotherSearchYears, 'Searches for a mother');
		reportOne (gBrideSearch, gBrideSearchMiss, gBrideSearchYears, 'Searches for a bride');
		if (gChildLookupsClamped > 0) and not StablePopulation () then
			writeAndWait ('===> WARNING: under variable rates, ' + IntToStr (gChildLookupsClamped) +
					' of ' + IntToStr (gChildLookupsSeen) + ' searches for a mother (' +
					sharePct (gChildLookupsClamped, gChildLookupsSeen) +
					') were for a child born outside the indexed cohorts ' +
					IntToStr (gFirstCohortAncestorsChildren) + ' to ' + IntToStr (gLastCohortAncestorsChildren) +
					', so the mother came from a cohort up to ' + IntToStr (gChildClampWorst) +
					' years away and therefore from a different fertility regime. The range is set in ' +
					'initMotherhood from the first and last cohort asked for, widened by one mean age ' +
					'at childbearing per ascendant generation below.');
	end;
	procedure addGroomsInfo (womanInd: longint; arrayMothers: boolean = true);
	var
		ind, cohortMan, cohortManInd, ageUnionMan, ageUnionManInd, cohortWoman, ageUnionWoman: longint;
		womanMemBlock: TPersonMemoryBlock;
	begin
		womanMemBlock := getWomanFromBigArray (womanInd, arrayMothers);
		with womanMemBlock do begin
			cohortWoman := cohort;
			for ind := 1 to unionStates.nbUnions do begin
				ageUnionMan := trunc ( unionStates.Unions [ind - 1].ages[le_union, man] );
				ageUnionWoman := trunc ( unionStates.Unions [ind - 1].ages[le_union, woman] );
				{an age at union outside the axis of the groom index is entered at the nearest
				 age of the axis, and the case is counted in the verification table and named in the log.
				 The bottom end was already held at 0, silently; the top end had no test.}
				ageUnionManInd := ageUnionMan - kMinAgeUnion_men;
				checkFalse (chk_kin_groomIndexAgeClamped, (ageUnionManInd < 0) or (ageUnionManInd > kMaxAgeUnion_men - kMinAgeUnion_men),
						['groom index: woman ', idPerson, ' born ', cohortWoman, ', union ', ind,
						 ', man aged ', ageUnionMan]);
				ageUnionManInd := min (kMaxAgeUnion_men - kMinAgeUnion_men, max (0, ageUnionManInd));
				InterLockedIncrement (gGroomUnionsSeen);
				{The union implies a groom born in cohortMan. If that falls outside the groom
				 cohort range there is nowhere to index it, so the union is skipped.
				 This used to be exit rather than continue. The loop is over one woman's
				 unions, so as soon as one union implied a groom cohort outside the range,
				 every LATER union of the same woman was dropped from the groom index as well.
				 The first union is the one most often outside, so what was lost was mostly
				 second and third unions, which biased the two ways table of unions and the
				 search for a bride by the groom's cohort.
				 Skipping is still a loss, and the range is set from compile time constants,
				 not from anything the user can change in the configuration. So rather than
				 lose unions quietly, the run counts them and records how far outside they
				 fell, and initMotherhood says at the end which constant to widen and by how
				 much. Reaching for a groom in a neighbouring cohort instead would keep the
				 union but falsify the age gap it was drawn with, which is worse: the age gap
				 is the thing the groom index exists to reproduce.}
				cohortMan := cohortWoman - ageUnionMan + ageUnionWoman;
				countGroomUnion (cohortMan, ageUnionMan);
				if (cohortMan < gFirstCohortGrooms) or (cohortMan > gLastCohortGrooms) then begin
					InterLockedIncrement (gGroomCohortSkipped);
					if (cohortMan < gFirstCohortGrooms) then
						gGroomShortfallBelow := max (gGroomShortfallBelow, gFirstCohortGrooms - cohortMan)
					else
						gGroomShortfallAbove := max (gGroomShortfallAbove, cohortMan - gLastCohortGrooms);
					{No breakOnFailure here. That trap is for an invariant the code should never
					 break, and it stops the debugger on the first occurrence. A groom cohort
					 outside the range is not a programming error: it means the range is too
					 narrow for the population being simulated, which is a legitimate outcome
					 that reportIndexCoverage advises on at the end of the run. Trapping here
					 stopped the run in the IDE on the first union, which is not useful.}
					checkFalse (chk_kin_groomCohortRange, true,
							['woman born ', cohortWoman, ', union ', ind,
							 ' at ages ', ageUnionWoman, ' and ', ageUnionMan,
							 ', implies a groom born ', cohortMan,
							 ' outside [', gFirstCohortGrooms, ', ', gLastCohortGrooms, ']']);
					continue;
				end;
				cohortManInd := cohortMan - gFirstCohortGrooms;
				
				if g_RangeBridesForGrooms_Nb[cohortManInd, ageUnionManInd] >= length(g_RangeBridesForGrooms_Info[cohortManInd, ageUnionManInd]) then
					setLength (g_RangeBridesForGrooms_Info[cohortManInd, ageUnionManInd], length(g_RangeBridesForGrooms_Info[cohortManInd, ageUnionManInd]) + kSetLengthGrooms);
				g_RangeBridesForGrooms_Info[cohortManInd, ageUnionManInd, g_RangeBridesForGrooms_Nb[cohortManInd, ageUnionManInd]] := womanInd;
				Inc (g_RangeBridesForGrooms_Nb[cohortManInd, ageUnionManInd]);
				{the same count, kept for the map of the pool after the index is freed}
				countPoolCell (gPoolBrideSupply, cohortManInd, ageUnionManInd);
			end;
		end;
	end;
	
	procedure addBridesInfo (womanInd: longint; arrayMothers: boolean = true);
	var
		ind, cohortWoman, cohortWomanInd, ageUnionWoman, ageUnionWomanInd: longint;
		womanMemBlock: TPersonMemoryBlock;
	begin
		womanMemBlock := getWomanFromBigArray (womanInd, arrayMothers);
		with womanMemBlock do begin
			cohortWoman := cohort;
			InterLockedIncrement (gBrideWomenSeen);
			if (cohortWoman < gFirstCohortBrides) then begin
				InterLockedIncrement (gBrideWomenSkipped);
				gBrideShortfallBelow := max (gBrideShortfallBelow, gFirstCohortBrides - cohortWoman);
			end else if (cohortWoman > gLastCohortBrides) then begin
				InterLockedIncrement (gBrideWomenSkipped);
				gBrideShortfallAbove := max (gBrideShortfallAbove, cohortWoman - gLastCohortBrides);
			end;
			if (cohortWoman >= gFirstCohortBrides) and (cohortWoman <= gLastCohortBrides) then begin
				cohortWomanInd := cohortWoman - gFirstCohortBrides;
				for ind := 1 to unionStates.nbUnions do begin
					ageUnionWoman := trunc ( unionStates.Unions [ind - 1].ages[le_union, woman] );
					ageUnionWomanInd := ageUnionWoman - kMinAgeUnion_women;
					{an age at union outside the axis of the bride index is entered at the
					 nearest age, counted in the verification table and named in the log}
					checkFalse (chk_kin_brideIndexAgeClamped, (ageUnionWomanInd < 0) or (ageUnionWomanInd > high (g_RangeBridesNb [cohortWomanInd])),
							['bride index: woman ', idPerson, ' born ', cohortWoman, ', union ', ind,
							 ', aged ', ageUnionWoman]);
					ageUnionWomanInd := min (high (g_RangeBridesNb [cohortWomanInd]), max (0, ageUnionWomanInd));
					
					if g_RangeBridesNb[cohortWomanInd, ageUnionWomanInd] >= length(g_RangeBridesInfo[cohortWomanInd, ageUnionWomanInd]) then
						setLength (g_RangeBridesInfo[cohortWomanInd, ageUnionWomanInd], length(g_RangeBridesInfo[cohortWomanInd, ageUnionWomanInd]) + kSetLengthBrides);
					g_RangeBridesInfo[cohortWomanInd, ageUnionWomanInd, g_RangeBridesNb[cohortWomanInd, ageUnionWomanInd]] := womanInd;
					
					Inc (g_RangeBridesNb[cohortWomanInd, ageUnionWomanInd]);
				end;
			end;
		end;
	end;
	function yearIntFromDatePlusAge (yearBirth: double; age: double): longint;
	begin
		result := trunc (yearBirth + age);
	end;

	procedure addUnionsInfo (womanInd: longint; arrayMothers: boolean = true);
	// Take all the unions of women and store them in data structures indexed by year of union and age of man at union
	var
		n: longint;
		yearUnion, yearUnionInd: longint;
		ageUnionMan, ageUnionManInd: longint;
		womanMemBlock: TPersonMemoryBlock;
	begin
		womanMemBlock := getWomanFromBigArray (womanInd, arrayMothers);
		with womanMemBlock do begin
			if unionStates.nbUnions = 0 then exit; // we keep track only of brides
			for n := 1 to unionStates.nbUnions do begin
				yearUnion := yearIntFromDatePlusAge (yearBirth, unionStates.Unions [n - 1].ages[le_union, woman]);
				ageUnionMan := trunc (unionStates.Unions [n - 1].ages[le_union, man]);
				yearUnionInd := yearUnion - gFirstYearUnions;
				ageUnionManInd := ageUnionMan - kMinAgeUnion_men;
				{The test of the year let through the index one past the end (it compared
				 with the number of years rather than the last index), and a union outside the range
				 ended the loop, so the later unions of the same woman were lost with it. A year or an
				 age outside the index is now entered at the nearest one, and the case is counted in the
				 verification table and named in the log.}
				checkFalse (chk_kin_unionYearOutRange, (yearUnionInd < 0) or (yearUnionInd > high (g_RangeYearUnionsNb)),
						['woman ', idPerson, ', union ', n, ' in ', yearUnion, ', index of years ',
						 gFirstYearUnions, ' to ', gLastYearUnions]);
				yearUnionInd := min (high (g_RangeYearUnionsNb), max (0, yearUnionInd));
				checkFalse (chk_kin_groomIndexAgeClamped, (ageUnionManInd < 0) or (ageUnionManInd > high (g_RangeYearUnionsNb [yearUnionInd])),
						['index of unions by year: woman ', idPerson, ', union ', n, ', man aged ', ageUnionMan]);
				ageUnionManInd := min (high (g_RangeYearUnionsNb [yearUnionInd]), max (0, ageUnionManInd));
				
				if g_RangeYearUnionsNb [yearUnionInd, ageUnionManInd] >= length(g_RangeYearUnionsInfo[yearUnionInd, ageUnionManInd]) then
					setLength (g_RangeYearUnionsInfo[yearUnionInd, ageUnionManInd], length(g_RangeYearUnionsInfo[yearUnionInd, ageUnionManInd]) + kSetLengthUnions);
					g_RangeYearUnionsInfo[yearUnionInd, ageUnionManInd, g_RangeYearUnionsNb [yearUnionInd, ageUnionManInd]] := womanInd;
				
				Inc (g_RangeYearUnionsNb [yearUnionInd, ageUnionManInd]);
			end;
		end;
	end;
	procedure addChildrenInfo (randomGenerator: TRandomNumberGenerator; womanInd: longint);
	// Take all the children of a mother and store them in a data structure indexed by year of birth that will allow later to select
	// a mother, a grand mother, etc.
	// All the children will have a birth order
	// and mother's union number and age at childbearing as basic info.
	// Sex and age at death will be determined when included in ego's kinship (if the child is not ego)
	var
		pChild: pInfoChildType;
		n, indCohort: longint;
		nbChildrenTemp: longint;
	begin
		with getWomanFromBigArray (womanInd) do begin
			if nbChildren = 0 then exit; // we keep track only of mothers
			n := 0;
			pChild := pChildrenList;
			gotoToFirstLiveBornChild(pChild);
			while pChild <> nil do begin
				n := n + 1;
				calcDateBirth (pChild^.yearBirth, getWomanFromBigArray (womanInd).yearBirth, 0, pChild^.ageMotherAtChildbirth);
				{a statistic, so a year outside its array is not counted rather than clamped}
				if (trunc (pChild^.yearBirth) >= 0) and (trunc (pChild^.yearBirth) <= high (gAllBirths)) then
					Inc(gAllBirths[trunc (pChild^.yearBirth)]);
				{Same loss as N35, on the children side: a child born outside the cohort range is
				 not entered in the birth index and can never be picked as a relative. There is
				 no exit here, so siblings are not lost with it, but the child is. Counted so
				 that reportIndexCoverage can say what share of births the index actually holds.}
				InterLockedIncrement (gChildrenSeen);
				if (trunc (pChild^.yearBirth) < gFirstCohortAncestorsChildren) then begin
					InterLockedIncrement (gChildrenSkipped);
					gChildShortfallBelow := max (gChildShortfallBelow,
									gFirstCohortAncestorsChildren - trunc (pChild^.yearBirth));
				end else if (trunc (pChild^.yearBirth) > gLastCohortAncestorsChildren) then begin
					InterLockedIncrement (gChildrenSkipped);
					gChildShortfallAbove := max (gChildShortfallAbove,
									trunc (pChild^.yearBirth) - gLastCohortAncestorsChildren);
				end;
				if (trunc (pChild^.yearBirth) >= gFirstCohortAncestorsChildren) and (trunc (pChild^.yearBirth) <= gLastCohortAncestorsChildren) then begin
					indCohort := trunc (pChild^.yearBirth) - gFirstCohortAncestorsChildren;
					if g_RangeBirthsNb[indCohort] >= length(g_RangeBirthsInfo[indCohort]) then
						SetLength(g_RangeBirthsInfo[indCohort], length(g_RangeBirthsInfo[indCohort]) + kSetLengthBirths);
					g_RangeBirthsInfo[indCohort, g_RangeBirthsNb[indCohort]] := womanInd;
					Inc (g_RangeBirthsNb[indCohort]);
					{the same birth, placed on the map of the pool by the age the mother had
					 when she bore it}
					countPoolCell (gPoolMotherSupply, indCohort,
							longint (trunc (pChild^.ageMotherAtChildbirth)) - kMinAgeFert);
					if gCAMSIM_1993 then begin
						nbChildrenTemp := nbChildren;
						if nbChildrenTemp > kMaxNbChildrenCalc then
							nbChildrenTemp := kMaxNbChildrenCalc;
						if CAMSIM_RangeBirthsNb[nbChildrenTemp, indCohort] >= length(CAMSIM_RangeBirthsInfo[nbChildrenTemp, indCohort]) then
							SetLength(CAMSIM_RangeBirthsInfo[nbChildrenTemp, indCohort], length(CAMSIM_RangeBirthsInfo[nbChildrenTemp, indCohort]) + kSetLengthBirths);
						CAMSIM_RangeBirthsInfo[nbChildrenTemp, indCohort, CAMSIM_RangeBirthsNb[nbChildrenTemp, indCohort]] := womanInd;
						Inc (CAMSIM_RangeBirthsNb[nbChildrenTemp, indCohort]);
						Inc (CAMSIM_RangeBirthsNb[0, indCohort]);
					end;
				end;
				gotoToNextLiveBornChild(pChild);
			end;
			if checkFalse (chk_kin_mismatchNumberChildrenAdded, n <> nbChildren,
					[idPerson]) then breakOnFailure;
		end;
	end;
	
	procedure addChildrenBACKFORInfo (randomGenerator: TRandomNumberGenerator; womanInd: longint);
	{Take all the children of a mother and store them in a data structure indexed by year of birth,
	age at union of mother
	that will allow later to select a mother, a grand mother, etc.
	All the children will have a birth order
	and we will have also mother's union number and age at childbearing as basic info.
	Sex and age at death will be determined when included in ego's kinship (if the child is not ego)}
	var
		pCh: pInfoChildType;
		n, indCohort: longint;
		ageUnionWomanInd, indUnionWoman: longint;
	begin
		
		with getWomanFromBigArray (womanInd) do begin
			if nbChildren = 0 then exit; // we keep track only of mothers
			n := 0;
			pCh := pChildrenList;
			gotoToFirstLiveBornChild(pCh);
			while pCh <> nil do begin
				n := n + 1;
				calcDateBirth (pCh^.yearBirth, getWomanFromBigArray (womanInd).yearBirth, 0, pCh^.ageMotherAtChildbirth);
				indUnionWoman := pCh^.motherUnionNumber;
				ageUnionWomanInd := trunc (getWomanFromBigArray (womanInd).unionStates.Unions [indUnionWoman - 1].ages[le_union, woman]) - kMinAgeUnion_women;
				if (trunc (pCh^.yearBirth) >= gFirstCohortAncestorsChildren) and
					(trunc (pCh^.yearBirth) <= gLastCohortAncestorsChildren) and
					(ageUnionWomanInd >= 0) and (ageUnionWomanInd <= high (RangeBirthsBACKFORNb [0])) then begin
					indCohort := trunc (pCh^.yearBirth) - gFirstCohortAncestorsChildren;
					if RangeBirthsBACKFORNb[indCohort, ageUnionWomanInd] >=
						length(RangeBirthsBACKFORInfo[indCohort, ageUnionWomanInd]) then
						SetLength(
							RangeBirthsBACKFORInfo[indCohort, ageUnionWomanInd],
							length(RangeBirthsBACKFORInfo[indCohort, ageUnionWomanInd]) + kSetLengthBirths);
					RangeBirthsBACKFORInfo[indCohort, ageUnionWomanInd, RangeBirthsBACKFORNb[indCohort, ageUnionWomanInd]] := womanInd;
					Inc (RangeBirthsBACKFORNb[indCohort, ageUnionWomanInd]);
				end;
				gotoToNextLiveBornChild(pCh);
			end;
			if checkFalse (chk_kin_mismatchNumberChildrenAdded, n <> nbChildren,
					[idPerson]) then breakOnFailure;
		end;
	end;
	
	procedure writeAgeChildbearingStates;
	var
		f: TFileType; // Main thread only
		age: FecundAges;
		res: longint;
	begin
		if checkDirResult () then begin
			f := TFileType.Create (gPathToResult + 'ageChildbearing.txt', res, 'WRITEAGECHILDBEARINGSTATES');
			if res <> 0 then begin
				f.Destroy;
				exit;
			end;
			for age := kMinAgeFert to kMaxAgeFert do
				bWrite (f, [tab, age]);
			cWriteLn (f);
			bWrite (f, ['gAgeChildbearing', tab]);
			for age := kMinAgeFert to kMaxAgeFert do
				bWrite (f, [gAgeChildbearing [age], tab]);
			cWriteLn (f);
			if gBACKFOR_mode or gBACKFOR_mode_pure then begin
				bWrite (f, ['gAgeChildbearingBACKFOR', tab]);
				for age := kMinAgeFert to kMaxAgeFert do
					bWrite (f, [gAgeChildbearingBACKFOR [age], tab]);
				cWriteLn (f);
				if gBACKFOR_mode_pure then begin
					bWrite (f, ['gAgeChildbearingBACKFOR_post', tab]);
					for age := kMinAgeFert to kMaxAgeFert do
						bWrite (f, [gAgeChildbearingBACKFOR_post [age], tab]);
					cWriteLn (f);
				end;
			end;
			f.Destroy;
		end;
	end;
	
	procedure writeInfoWomenBrides (
			firstCohort, lastCohort: longint;
			const womenPopNumbers: array of longint;
			fileName, fileInfo: string
	);
	var
		cohortWomen, cohortWomenInd: longint;
		f: TFileType; // Main thread only
		res: longint;
	begin
		if not g_GENPARAM.DEBUG.value then exit;
		if checkDirResult () then begin
			f := TFileType.Create (gPathToResult + fileName, res, fileInfo);
			if res <> 0 then begin
				f.Destroy;
				exit;
			end;
			for cohortWomen := firstCohort to lastCohort do
				bWrite(f, [cohortWomen, tab]);
			cWriteLn (f);
			for cohortWomen := firstCohort to lastCohort do begin
				cohortWomenInd := cohortWomen - firstCohort;
				bWrite(f, [womenPopNumbers[cohortWomenInd], tab]);
			end;
			cWriteLn (f);
			f.Destroy;
		end;
	end;
	procedure writeInfoGrooms (table: array2OfLongint; s: string = '');
	var
		cohort, indCohort: longint;
		age, ageInd: longint;
		f: TFileType; // Main thread only
		res: longint;
	begin
		if not g_GENPARAM.DEBUG.value then exit;
		if checkDirResult () then begin
			f := TFileType.Create (gPathToResult + 'Grooms.txt', res, 'WRITEINFOGROOMS');
			if res <> 0 then begin
				f.Destroy;
				exit;
			end;
			for age := kMinAgeUnion_men to kMaxAgeUnion_men do
				bWrite(f, [tab, age]);
			cWriteLn (f);
			for cohort := gFirstCohortGrooms to gLastCohortGrooms do begin
				indCohort := cohort - gFirstCohortGrooms;
				bWrite(f, [cohort, tab]);
				for age := kMinAgeUnion_men to kMaxAgeUnion_men do begin
					ageInd := age - kMinAgeUnion_men;
					bWrite(f, [table[indCohort, ageInd], tab]);
				end;
				cWriteLn(f);
			end;
			f.Destroy;
		end;
	end;
	
	procedure writeInfoBridesYear (table: array2OfLongint; s: string = '');
	var
		year, yearInd: longint;
		age, ageInd: longint;
		f: TFileType; // Main thread only
		res: longint;
	begin
		if not g_GENPARAM.DEBUG.value then exit;
		if checkDirResult () then begin
			f := TFileType.Create (gPathToResult + 'unionsYear.txt', res, 'WRITEINFOBRIDESYEAR');
			if res <> 0 then begin
				f.Destroy;
				exit;
			end;
			for age := kMinAgeUnion_men to kMaxAgeUnion_men do
				bWrite(f, [tab, age]);
			cWriteLn (f);
			for year := gFirstYearUnions to gLastYearUnions do begin
				yearInd := year - gFirstYearUnions;
				bWrite(f, [year, tab]);
				for age := kMinAgeUnion_men to kMaxAgeUnion_men do begin
					ageInd := age - kMinAgeUnion_men;
					bWrite(f, [table[yearInd, ageInd], tab]);
				end;
				cWriteLn(f);
			end;
			f.Destroy;
		end;
	end;
	
	procedure writeInfoMenWomen;
	var
		cohort, indCohort: longint;
		ageMan, ageManInd: longint;
		ageWoman, ageWomanInd: longint;
		f: TFileType; // Main thread only
		res: longint;
	begin
		if not g_GENPARAM.DEBUG.value then exit;
		if checkDirResult () then begin
			f := TFileType.Create (gPathToResult + 'MenWomen.txt', res, 'WRITEINFOMENWOMEN');
			if res <> 0 then begin
				f.Destroy;
				exit;
			end;
			bWriteLn (f, ['Cohort', tab, 'ageMan', tab, 'ageWoman', tab, 'Number']);
			for cohort := gFirstCohortGrooms to gLastCohortGrooms do begin
				indCohort := cohort - gFirstCohortGrooms;
				for ageMan := kMinAgeUnion_men to kMaxAgeUnion_men do begin
					ageManInd := ageMan - kMinAgeUnion_men;
					for ageWoman := kMinAgeUnion_women to kMaxAgeUnion_women do begin
						ageWomanInd := ageWoman - kMinAgeUnion_women;
if checkFalse (chk_kin_ageUnionGMenWomen, (ageMan < 0) or (ageWoman < 0),
		[]) then breakOnFailure;
if checkFalse (chk_kin_valueCohortManGMenWomen, (indCohort < 0) or (indCohort >= length(gMen_Women)),
		[cohort]) then breakOnFailure;
if checkFalse (chk_kin_valueAgeUnionManGMenWomen, (ageManInd < kNotDefined) or (ageManInd >= length(gMen_Women[0])),
		[ageMan]) then breakOnFailure;
if checkFalse (chk_kin_valueAgeUnionWomanGMenWomen, (ageWomanInd < kNotDefined) or (ageWomanInd >= length(gMen_Women[0, 0])),
		[ageWoman]) then breakOnFailure;
						bWriteln(f, [cohort, tab, ageMan, tab, ageWoman, tab, gMen_Women[indCohort, ageManInd, ageWomanInd]]);
					end;
				end;
			end;
			f.Destroy;
		end;
	end;
	
	procedure writeState (s: string; table: arrayOfLongint; minY, maxY: longint);
	var
		index, indexInd, res: longint;
		f: TFileType; // Main thread only
	begin
		if not g_GENPARAM.DEBUG.value then exit;
		if checkDirResult () then begin
			f := TFileType.Create (gPathToResult + s + '.txt', res, 'WRITESTATE');
			if res = 0 then begin
				for index := minY - kStateRangeLengthLimit to maxY + kStateRangeLengthLimit do begin
					bWrite(f, [index, tab]);
				end;
				cWriteLn(f);
				for index := minY - kStateRangeLengthLimit to maxY + kStateRangeLengthLimit do begin
					indexInd := index - (minY - kStateRangeLengthLimit);
					bWrite(f, [trunc (table[indexInd]), tab]);
				end;
				cWriteLn(f);
			end;
			f.Destroy;
		end;
	end;
	
	{one row of counts per ascendant generation, the generation named in the first column}
	procedure writeStateByGeneration (s: string; table: array of arrayOfLongint;
							minY, maxY, marginBelow, marginAbove: longint);
	var
		index, indexInd, gen, res: longint;
		f: TFileType; // Main thread only
	begin
		if not g_GENPARAM.DEBUG.value then exit;
		if (length (table) = 0) then exit;
		if checkDirResult () then begin
			f := TFileType.Create (gPathToResult + s + '.txt', res, 'WRITESTATE');
			if res = 0 then begin
				bWrite (f, ['generation', tab]);
				for index := minY - marginBelow to maxY + marginAbove do
					bWrite (f, [index, tab]);
				cWriteLn (f);
				for gen := 0 to length (table) - 1 do begin
					if (gen < kNbKinGenerations) then
						bWrite (f, [str_kinGeneration [gen + kMinKinGeneration], tab])
					else
						bWrite (f, [gen, tab]);
					for index := minY - marginBelow to maxY + marginAbove do begin
						indexInd := index - (minY - marginBelow);
						bWrite (f, [table [gen, indexInd], tab]);
					end;
					cWriteLn (f);
				end;
			end;
			f.Destroy;
		end;
	end;
	procedure writeStates;
	begin
		if not g_GENPARAM.DEBUG.value then exit;
		writeStateByGeneration ('gStateChildren', gStateChildren,
				gFirstCohortAncestorsChildren, gLastCohortAncestorsChildren,
				gChildStateMarginBelow, gChildStateMarginAbove);
		//writeState ('gStateBrides', gStateBrides, gFirstCohortBrides, gLastCohortBrides);
		//writeState ('gStateMothers', gStateMothers, gFirstCohortWomen, gLastCohortWomen);
		writeStateByGeneration ('gStateGrooms', gStateGrooms,
				gFirstCohortGrooms, gLastCohortGrooms,
				gGroomStateMarginBelow, gGroomStateMarginAbove);
		{the search outcome behind the first charts of the Children-Grooms tab, so that the
		 shares drawn there can be checked against the counts they come from}
		writeStateByGeneration ('gMotherSearch', gMotherSearch,
				gFirstCohortAncestorsChildren, gLastCohortAncestorsChildren,
				gChildStateMarginBelow, gChildStateMarginAbove);
		writeStateByGeneration ('gMotherSearchMiss', gMotherSearchMiss,
				gFirstCohortAncestorsChildren, gLastCohortAncestorsChildren,
				gChildStateMarginBelow, gChildStateMarginAbove);
		writeStateByGeneration ('gMotherSearchYears', gMotherSearchYears,
				gFirstCohortAncestorsChildren, gLastCohortAncestorsChildren,
				gChildStateMarginBelow, gChildStateMarginAbove);
		writeStateByGeneration ('gBrideSearch', gBrideSearch,
				gFirstCohortGrooms, gLastCohortGrooms,
				gGroomStateMarginBelow, gGroomStateMarginAbove);
		writeStateByGeneration ('gBrideSearchMiss', gBrideSearchMiss,
				gFirstCohortGrooms, gLastCohortGrooms,
				gGroomStateMarginBelow, gGroomStateMarginAbove);
		writeStateByGeneration ('gBrideSearchYears', gBrideSearchYears,
				gFirstCohortGrooms, gLastCohortGrooms,
				gGroomStateMarginBelow, gGroomStateMarginAbove);
		//writeState ('gStateYearUnions', gStateYearUnions, gFirstYearUnions, gLastYearUnions);
	end;
	
	function getAgeChildbearing (pChildrenList: pInfoChildType; cohortChild: longint): double;
	begin
		result := kNotDefined;
		while pChildrenList <> nil do begin
			if trunc (pChildrenList^.yearBirth) = cohortChild then begin
				result := pChildrenList^.ageMotherAtChildbirth;
				exit;
			end;
			pChildrenList := pChildrenList^.next;
		end;
		WriteAndWait ('Child not found in getAgeChildbearing');
	end;
	function CreateWomenSetForCohort(randomGenerator: TRandomNumberGenerator;
            				pData: pThreadCohortData;
							threadNumber: longint;
							var totalWomenBridesCreated: longint): boolean;
	var
		womanObj: TPersonMemoryBlock;
		unionStates: TUnionsType = nil;
		pChildrenList: pInfoChildType = nil;
		ageChildren: TabCompFertAge;
		indWoman, nbChildren, idWoman: longint;
		isThreaded: boolean;
		yearBirthWoman: double;
	begin
		{We build the list of women possible mothers or brides
		We do it for each cohort separately. We have a number of women by cohort
		and for each one we select an age at first union in a random way.
		The latter is very important. The alternative way would be to iterate on the age at first union,
		for lower to higher ages, but this would have the undesired effect of having
		distributions of women ordered in a non stochastic way: first women with a lower union age and then
		higher fertility level}
		result := false;
		isThreaded := (threadNumber > 0);
		memoWriteLn(['Cohort: ', pData^.cohort, ', ', pData^.womenType, ': ', pData^.nWomen, ', thread: ', threadNumber]);
		for indWoman := 0 to pData^.nWomen - 1 do begin
if not isThreaded then begin
	Inc (gIndMother);
end;
			// all the women should enter an union to be considered as possible bride or mother
			// this is controlled setting kNoSinglehood in calc_ageUnion...
			pChildrenList := nil;
			if isThreaded then
				unionStates := TUnionsType.Create(pData^.pDemReg^.yearOfBirth.value * 100000 + indWoman, woman)
			else
				unionStates := TUnionsType.Create(gIndMother, woman);
			{her date of birth first (it was drawn in TPersonMemoryBlock.Create, after her
			 fertility), so that each child's death is drawn from the regime of its own cohort}
			yearBirthWoman := pData^.cohort + randomGenerator.alea (0, 0.9999999999999999);
				
{$push}{$warn 5057 off}	{ageChildren is filled by calcCompleteFertilityWoman, which empties it for a new reproductive life}
			nbChildren := calcCompleteFertilityWoman(
								randomGenerator,
								pData^.pDemReg,
								kDeathOfMotherPossible,
								kDeathOfFatherPossible,
								calc_ageUnion(randomGenerator, kMinAgeUnion_women, kMaxAgeUnion_women,
									pData^.pDemReg^.pCurrUnionInfo^.prop_cel_women, kNoSinglehood),
								1,
								unionStates,
								ageChildren{%H-},
								pChildrenList,
								unionStates.fecundLife,
								nil,
								gNilBlock,
								false,
								kNewReproductiveLife,
								isThreaded,
								yearBirthWoman
							);
{$pop}
			if g_GENPARAM.MULTITHREADING.value and g_GENPARAM.MULTITHREADING_INITMOTHERHOOD.value and (gMaxThreads > 1) then begin
				idWoman := indWoman + 1;
			end else begin
				Inc (totalWomenBridesCreated);
				idWoman := totalWomenBridesCreated;
			end;
			if not pData^.womenCollection.addPerson (
						TPersonMemoryBlock.Create(
						// when in a thread, idWoman is specific for each cohort: important for multithreading
						randomGenerator, idWoman,
						pData^.cohort, nbChildren, unionStates, pChildrenList, 0.0, true, yearBirthWoman)
					) then
				exit;
			disposeChild (pChildrenList);
			FreeAndNil (unionStates);
		end; {indWoman}
		result := true;
	end;
	Constructor TCohortWomenSet.Create(CreateSuspended : boolean; pData: pThreadCohortData; ind: longint);
	begin
		inherited Create(CreateSuspended);
		myData.pDemReg := pData^.pDemReg;
		myData.nWomen := pData^.nWomen;
		myData.cohort := pData^.cohort;
		myData.womenType := pData^.womenType;
		myData.womenCollection := pData^.womenCollection;
		myThreadNumber := ind;
		myRandomGenerator := TRandomNumberGenerator.Create(false);
		{seeded here, on the main thread. Seeding inside Execute used the RTL random(),
		 which is not thread safe: two threads could receive the same seed and then
		 generate identical sequences.}
		myRandomGenerator.initWithSeed (nextThreadSeed);
		FAFinished := false;
	end;
	Destructor TCohortWomenSet.Destroy();
	begin
		inherited Destroy;
		if Assigned (myRandomGenerator) then myRandomGenerator.Destroy;
	end;
	
	procedure TCohortWomenSet.Execute;
	var
		dummy: longint = 0;
		ran: double;
	begin
		FAFinished := false;
		ran := myRandomGenerator.alea0;
		if g_GENPARAM.DEBUG.value then
            memoWriteLn (['TCohortWomenSet.Execute first random number: ', ran]);
		CreateWomenSetForCohort (myRandomGenerator, @myData, myThreadNumber, dummy);
		FAFinished := true;
	end;
	Constructor TBigCohortsWomenSet.Create(CreateSuspended : boolean; pData: pThreadCohortDataArray; ind: longint);
	begin
		inherited Create(CreateSuspended);
		myData.arrayOfData := Copy (pData^.arrayOfData);
		myData.womenType := pData^.womenType;
		myData.womenCollection := pData^.womenCollection;
		myThreadNumber := ind;
		MyWomenCount := 0;
		myRandomGenerator := TRandomNumberGenerator.Create (false);
		{seeded here, on the main thread. Seeding inside Execute used the RTL random(),
		 which is not thread safe: two threads could receive the same seed and then
		 generate identical sequences.}
		myRandomGenerator.initWithSeed (nextThreadSeed);
		FAFinished := false;
	end;
	Destructor TBigCohortsWomenSet.Destroy();
    begin
		inherited Destroy;			{waits for Execute to return: see TCohortWomenSet.Destroy}
		if Assigned (myRandomGenerator) then myRandomGenerator.Destroy;
	end;

	procedure TBigCohortsWomenSet.Execute;
	var
		ind: longint;
		cohortData: ThreadCohortData;
		ran: double;
	begin
		FAFinished := false;
		cohortData.womenType := myData.womenType;
		cohortData.womenCollection := myData.womenCollection;
		ran := myRandomGenerator.alea0;
		if g_GENPARAM.DEBUG.value then
            memoWriteLn (['TBigCohortsWomenSet.Execute first random number: ', ran]);
		for ind := low(myData.arrayOfData) to high(myData.arrayOfData) do begin
			cohortData.pDemReg := myData.arrayOfData[ind].pDemReg;
			cohortData.nWomen := myData.arrayOfData[ind].nWomen;
			cohortData.cohort := myData.arrayOfData[ind].cohort;
			CreateWomenSetForCohort (myRandomGenerator, @cohortData, myThreadNumber, MyWomenCount);
		end;
		FAFinished := true;
	end;
	procedure initPopNumber (firstCohort, lastCohort: longint; r: double; var womenPopNumbers: array of longint);
	var
		cohort, indCohort: longint;
		pDemReg: pStructDemographicRegimeSettings;
	begin
		for cohort := firstCohort to lastCohort do begin
			pDemReg := getCohort_p (cohort);
			indCohort := cohort - firstCohort;
			// should be a number equivalent to births
			if StablePopulation() then begin
			// exponential growth of births, with the rate of the associated stable population
			// this is why we limit the value of r: if too high or too low, we reach very high values
				womenPopNumbers[indCohort] := trunc ( g_GENPARAM.RUNTIME[cmd_numberWomen].value * exp ( -r * ( lastCohort - cohort )) );
			end else begin
			// number of births read in the cohort file
				womenPopNumbers[indCohort] := pDemReg^.lp[nWomenPar].value;
			end;
		end; {cohort}
	end;
	procedure multiThreaded_initMotherhood (
				firstCohort, lastCohort: longint;
				r: double;
				womenBridesType: string;
				var womenPopNumbers: array of longint;
				var totalWomenBridesCreated: longint;
				var bigArrayWomen: TPersonMemoryManager);
	var
		threadNumber, ind: longint;
		indCohort, indWoman, cohort: longint;
		firstCohort_inter, lastCohort_inter, interCohorts: longint;
		numberWomenCollection: longint;
		womanObj: TPersonMemoryBlock;
		cohortArrayOfWomen: array of TPersonMemoryManager;
		BigCohortWomenThreads: array of TBigCohortsWomenSet;
		cohortThreadDataArray: ThreadCohortDataArray;
        numThreadsUsed: longint = 0;
        numCohortsLeft: longint = 0;
        offsetCohort: longint = 0;
        nCohorts: longint;
		workerError: string = '';	{the first exception a worker ended on}
	begin
        nCohorts := lastCohort - firstCohort + 1;
        numThreadsUsed := min (nCohorts, gMaxThreads);
		setLength (cohortArrayOfWomen{%H-}, numThreadsUsed);
		setLength (BigCohortWomenThreads{%H-}, numThreadsUsed);
		initPopNumber(firstCohort, lastCohort, r, womenPopNumbers);
		
		threadNumber := 0;
		setLength (BigCohortWomenThreads, numThreadsUsed);
		interCohorts := trunc (nCohorts / numThreadsUsed);
        numCohortsLeft := nCohorts - interCohorts * numThreadsUsed;
		if (nCohorts > numThreadsUsed) then
        	offsetCohort := 1;
		cohortThreadDataArray.womenType := womenBridesType;
        lastCohort_inter := firstCohort - 1;
		for ind := 1 to numThreadsUsed do begin
			firstCohort_inter := lastCohort_inter + 1;
			lastCohort_inter := firstCohort_inter + interCohorts + offsetCohort - 1;
            Dec (numCohortsLeft);
            if numCohortsLeft = 0 then
            	offsetCohort := 0;
            if ind = numThreadsUsed then
            	lastCohort_inter := lastCohort;
			setLength (cohortThreadDataArray.arrayOfData, lastCohort_inter - firstCohort_inter + 1);
			numberWomenCollection := 0;
			for indCohort := 0 to (lastCohort_inter - firstCohort_inter) do begin
				cohort := indCohort + firstCohort_inter;
				numberWomenCollection := numberWomenCollection + womenPopNumbers[cohort - firstCohort];
				cohortThreadDataArray.arrayOfData[indCohort].pDemReg := getCohort_p(cohort);
				cohortThreadDataArray.arrayOfData[indCohort].cohort := cohort;
				cohortThreadDataArray.arrayOfData[indCohort].nWomen := womenPopNumbers[cohort - firstCohort];
			end;
			cohortThreadDataArray.womenCollection := TPersonMemoryManager.Create (numberWomenCollection, false);
			cohortArrayOfWomen [ind-1] := cohortThreadDataArray.womenCollection;
			BigCohortWomenThreads[ind-1] := TBigCohortsWomenSet.Create(true, @cohortThreadDataArray, ind);
			setLength (cohortThreadDataArray.arrayOfData, 0);
		end;
		for ind := Low(BigCohortWomenThreads) to High(BigCohortWomenThreads) do
			BigCohortWomenThreads[ind].Start;
		for ind := Low(BigCohortWomenThreads) to High(BigCohortWomenThreads) do begin
			BigCohortWomenThreads[ind].WaitFor;
			{An exception that ends Execute is kept by TThread in FatalException and the thread simply
			 ends: the women of that worker were missing and the run went on. It is now raised again
			 here, in the thread that waits, once every worker has ended.}
			if (BigCohortWomenThreads[ind].FatalException <> nil) and (workerError = '') then begin
				if (BigCohortWomenThreads[ind].FatalException is Exception) then
					workerError := Exception (BigCohortWomenThreads[ind].FatalException).Message
				else
					workerError := BigCohortWomenThreads[ind].FatalException.ClassName;
			end;
			BigCohortWomenThreads[ind].Free;
			BigCohortWomenThreads[ind] := nil;
		end;
		setLength (BigCohortWomenThreads, 0);
		if (workerError <> '') then begin
			for ind := low(cohortArrayOfWomen) to high(cohortArrayOfWomen) do
				cohortArrayOfWomen [ind].Destroy;
			raise EKinFertStop.Create ('a worker of the pool of ' + womenBridesType + ' failed: ' + workerError);
		end;
		// copy women of each cohort collection to the big table of women
		for ind := low(cohortArrayOfWomen) to high(cohortArrayOfWomen) do begin
			for indWoman := 1 to cohortArrayOfWomen [ind].numPersons() do begin
				Inc (totalWomenBridesCreated);
				womanObj := cohortArrayOfWomen [ind].getPerson (indWoman - 1);
				womanObj.idPerson := totalWomenBridesCreated;
				bigArrayWomen.addPerson (womanObj);
			end;
			cohortArrayOfWomen [ind].Destroy;
		end;
		setLength(cohortArrayOfWomen, 0);
	end;
	
	procedure nonMulti_initMotherhood (
                randomGenerator: TRandomNumberGenerator;
				firstCohort, lastCohort: longint;
				r: double;
				womenBridesType: string;
				var womenPopNumbers: array of longint;
				var totalWomenBridesCreated: longint;
				var bigArrayWomen: TPersonMemoryManager);
	var
		threadNumber: longint;
		cohort, indCohort: longint;
		pDemReg: pStructDemographicRegimeSettings;
		cohortThreadData: ThreadCohortData;
 	begin
		initPopNumber(firstCohort, lastCohort, r, womenPopNumbers);
		
		threadNumber := 0;
		for cohort := firstCohort to lastCohort do begin
			pDemReg := getCohort_p (cohort);
			indCohort := cohort - firstCohort;
			cohortThreadData.pDemReg := pDemReg;
			cohortThreadData.nWomen := womenPopNumbers[indCohort];
			cohortThreadData.cohort := cohort;
			cohortThreadData.womenType := womenBridesType;
			cohortThreadData.womenCollection := bigArrayWomen;
		
			CreateWomenSetForCohort(randomGenerator, @cohortThreadData, threadNumber, totalWomenBridesCreated);
		end; {cohort}
	end;
	
	function motherAlgorithmInForce: longint;
	{Which of the five is in force, read from the flags themselves, in the order in which
	 ancestorsAndTheirOffspring tests them, so that this function and the dispatcher can never
	 disagree}
	begin
		if gBACKFOR_mode then
			result := mother_BACKFOR_mixed
		else if gBACKFOR_mode_pure then
			result := mother_BACKFOR
		else if gCAMSIM_1987 then
			result := mother_CAMSIM_1987
		else if gCAMSIM_1993 then
			result := mother_CAMSIM_1993
		else
			result := mother_KINFERT;
	end;
	procedure applyMotherAlgorithm;
	{Two sources can name the algorithm: the configuration file, through MOTHER_ALGORITHM, and
	 the checkboxes of the Utiles form. The configuration file wins when it named one, because a
	 run started from a command file should do what the file says. When it did not, the
	 checkboxes stand and the parameter is set from them instead, so that a dumped
	 configuration file records the algorithm that actually ran rather than the default.}
	var
		alg: longint;
	begin
		if g_GENPARAM.motherAlgorithm.readInConfigFile then begin
// ==> Claude level 5  KF-081 CHECK-MEDIUM
//   KF-081: The mother algorithms against the criterion
//   For each of the five settings, the mean number of children of the mothers found by the backward
//   search satisfies the mean-variance relation of the forward distribution with the growth
//   correction (annex in JASS/). The default algorithm is the control. Expected to fire sometimes:
//   womenFoundInBackfor, backforAgeDrawnAgain; expected silent: backforAgeChildbearing,
//   camsimParityIndexEmpty.
//   First run, 12 November 2026, after KF-172. One configuration (cohort 2000, default regime, 4000
//   women, 4000 egos, fixed random sequence, one thread; growth rate -5.96 per thousand, so the
//   correction factor e^(1.2 r) is 0.993). Female egos; m1egos is TFR1+_egosMother of the kinship
//   results. The target m + var/m, computed from the 4000 women of the fertility part, common to all
//   runs, is 2.75; each run's own female egos give the last column.
//   | Algorithm | m1egos | corrected | m + var/m of the run's egos | |---|---|---|---| | KINFERT |
//   2.792 | 2.772 | 2.766 | | BACKFOR | 3.509 | 3.484 | 2.844 | | BACKFOR_MIXED | 2.874 | 2.854 |
//   2.886 | | CAMSIM_1987 | 2.386 | 2.369 | 2.862 | | CAMSIM_1993 | 2.816 | 2.796 | 2.865 | |
//   CAMSIM_1993, age at union bounded | 2.794 | 2.774 | 2.837 |
//   (the rest of the description is in the checklist)
// <== Claude end
			alg := g_GENPARAM.motherAlgorithm.value;
			gBACKFOR_mode := (alg = mother_BACKFOR_mixed);
			gBACKFOR_mode_pure := (alg = mother_BACKFOR);
			gCAMSIM_1987 := (alg = mother_CAMSIM_1987);
			gCAMSIM_1993 := (alg = mother_CAMSIM_1993);
			gCAMSIM_1993_unbounded := g_GENPARAM.CAMSIM_1993_ANY_AGE_UNION.value;
		end else begin
			g_GENPARAM.motherAlgorithm.value := motherAlgorithmInForce;
			g_GENPARAM.CAMSIM_1993_ANY_AGE_UNION.value := gCAMSIM_1993_unbounded;
		end;
		g_GENPARAM.motherAlgorithm.setChanged;
		g_GENPARAM.CAMSIM_1993_ANY_AGE_UNION.setChanged;
	end;
	procedure initMotherhood (randomGenerator: TRandomNumberGenerator);
	var
		cohort, age, indMother, indBride, indCohort: longint;
		{Number of women simulated in each cohort for the big array}
		womenPopNumbers: array of longint;
		bridesPopNumbers: array of longint;
		pDemReg: pStructDemographicRegimeSettings;
		indChild: longint;
		tStart: TDateTime;  // Begin and end of measurement
		iHours, iMinutes, iSeconds, iMilliseconds: Word;  // Time components
{==============================================}
        MULTITHREADING: boolean;
{==============================================}
		totalWomenBridesCreated: longint;
		r: double;
ind, res: longint;
f: TFileType; // used in the main thread
		gen: longint;
	
	begin
		tStart:= Now();  // Get date+time
if g_GENPARAM.DEBUG.value then begin
	if checkDirResult () then begin
		f := TFileType.Create (gPathToResult + 'ProblemBrides.txt', res, 'PROBLEMBRIDES');
		if res = 0 then
			cWriteLn (f, 'Bad brides! (no problem if this is the only line)');
		f.Destroy;
		f := TFileType.Create (gPathToResult + 'ProblemChildren.txt', res, 'PROBLEMCHILDREN');
		if res = 0 then
			cWriteLn (f, 'Bad chidren! (no problem if this is the only line)');
		f.Destroy;
	end;
end;
		{The algorithm is settled here, before any index is allocated, and does not change
		 again during the run}
		applyMotherAlgorithm;
		if (motherAlgorithmInForce <> mother_KINFERT) then begin
			gBACKFOR_women := 0;
			gBACKFOR_nTries := 0;
			memoWriteLn (['Mother search algorithm: ', str_motherAlgorithm [motherAlgorithmInForce]]);
			if gCAMSIM_1993 and gCAMSIM_1993_unbounded then
				memoWriteLn (['   age at union of the mother drawn without an upper bound']);
		end;
		if StablePopulation() then begin
			gFirstCohortAncestorsChildren := g_GENPARAM.RUNTIME[cmd_firstCohort].value;
			gLastCohortAncestorsChildren := g_GENPARAM.RUNTIME[cmd_lastCohort].value;
			if g_GENPARAM.NEW_INIT_MOTHERHOOD.value then begin
				// For stable populations, we simulate only one birth cohort, and for variable rates simulation will use the same mothers and brides datasets
				// this explains why we use only 'gFirstCohortAncestorsChildren'
				// 'gFirstCohortBrides' is the year of birth of the oldest cohort of potential brides (women who may be brides of the youngest
				// grooms, and who are older, up to 'kMaxDiffAgeUnion_men_olderWomen', constant that fixes the highest difference of age at union_men_women
				// between a man and an older woman)
				// Example: if gFirstCohortAncestorsChildren=2000 and kMaxDiffAgeUnion_men_olderWomen=20 ==> gFirstCohortBrides=1980
				// which corresponds to brides who form unions with grooms 20 years younger
				gFirstCohortBrides := gFirstCohortAncestorsChildren - kMaxDiffAgeUnion_men_olderWomen;
				// 'gLastCohortBrides' is the year of birth of the youngest cohort of potential brides (women who may be brides of the oldest
				// grooms, and who are younger, aged less than 'kMaxDiffAgeUnion_women_olderMen' years)
				gLastCohortBrides := gFirstCohortAncestorsChildren + kMaxDiffAgeUnion_women_olderMen;
				// 'gFirstCohortGrooms' and 'gLastCohortGrooms' are the birth cohort range of grooms of the preceding women / brides
				// Observe that we keep track of age at union of grooms in that range only for computing a cross-tables of age at union
				// as in the simulation we will only form unions between men born in year 'gFirstCohortAncestorsChildren'
				// and brides that form a union with these grooms
				// 'gFirstCohortGrooms' is the year of birth of older grooms who form a union with the youngest women of the older birth cohort
				gFirstCohortGrooms := gFirstCohortBrides - (kMaxAgeUnion_men - kMinAgeUnion_women);
				// 'gLastCohortGrooms' corresponds to the grooms who are younger than the oldest brides of the last birth cohort
				gLastCohortGrooms := gLastCohortBrides + (kMaxAgeUnion_women - kMinAgeUnion_men);
				gFirstCohortWomen := gFirstCohortAncestorsChildren - kMaxAgeFert;
				gLastCohortWomen := gFirstCohortAncestorsChildren - kMinAgeFert;
			end else begin
				gFirstCohortBrides := gFirstCohortAncestorsChildren - kMaxAgeUnion_women;
				gLastCohortBrides := gLastCohortAncestorsChildren - kMinAgeUnion_women;
				gFirstCohortGrooms := gFirstCohortAncestorsChildren - kMaxAgeUnion_men;
				gLastCohortGrooms := gLastCohortAncestorsChildren - kMinAgeUnion_men;
				gFirstCohortWomen := gFirstCohortBrides;
				gLastCohortWomen := gLastCohortBrides;
			end;
						
			pDemReg := getCohort_p (gFirstCohortAncestorsChildren);
			r := pDemReg^.r;
			
			if g_GENPARAM.NEW_INIT_MOTHERHOOD.value then begin
			end else begin
				// hack. We should find a better solution
				if (r < -0.02) then begin
					r := -0.02;
					memoWriteLn (['===> WARNING: initMotherhood: stable population growth rate too low, limited to -0.02']);
				end;
				if (r > 0.02) then begin
					r := 0.02;
					memoWriteLn (['===> WARNING: initMotherhood: stable population growth rate too high, limited to 0.02']);
				end;
			end;
			
			if g_GENPARAM.DEBUG.value and not g_GENPARAM.NEW_INIT_MOTHERHOOD.value then begin
			// use non stable population values to check range
				gFirstCohortAncestorsChildren := g_GENPARAM.RUNTIME[cmd_firstCohort].value - 2 * kMaxAgeFert;
				gLastCohortAncestorsChildren := g_GENPARAM.RUNTIME[cmd_lastCohort].value;
				gFirstCohortBrides := gFirstCohortAncestorsChildren;
				gLastCohortBrides := gLastCohortAncestorsChildren + kMaxAgeUnion_women;
				{THE RANGE OF GROOM COHORTS.
				 A groom has no cohort of his own in this program: no man is simulated as an individual
				 before he enters a union. His cohort is implied by the bride's, at addGroomsInfo:
				       cohortMan = cohortWoman + ageUnionWoman - ageUnionMan
				 so it can fall outside any range taken from the cohorts of the women, and a union whose
				 groom falls outside is dropped from the index and lost to the search for a bride.
				 The range therefore has to hold every cohort the union model can imply, not every cohort
				 the program simulates. The oldest groom the model can produce is kMaxAgeUnion_men facing a
				 bride of kMinAgeUnion_women, so he is born that many years before the first bride cohort;
				 the youngest is kMinAgeUnion_men facing a bride of kMaxAgeUnion_women, so that many years
				 after the last.
				 kMaxDiffAgeUnion_women_olderMen and kMaxDiffAgeUnion_men_olderWomen are deliberately not
				 used here. They size the pools of the stable population mode, where the bride pool is kept
				 narrow to save memory, and nothing in the union model enforces them: a union with a wider
				 age gap is produced and has to be indexed all the same.
				 The cost of the wider range is empty cells. With the constants of today it grows from 199
				 to 322 cohorts, which is about 1.6 MB in g_RangeBridesForGrooms_Info.}
				gFirstCohortGrooms := gFirstCohortBrides - (kMaxAgeUnion_men - kMinAgeUnion_women);
				gLastCohortGrooms := gLastCohortBrides + (kMaxAgeUnion_women - kMinAgeUnion_men);
				gFirstCohortWomen := gFirstCohortBrides;
				gLastCohortWomen := gLastCohortBrides;
			end;
		end else begin
			// variable demographic regimes
			gFirstCohortAncestorsChildren := g_GENPARAM.RUNTIME[cmd_firstCohort].value - 2 * kMaxAgeFert;
			gLastCohortAncestorsChildren := g_GENPARAM.RUNTIME[cmd_lastCohort].value;
			
			gFirstCohortBrides := gFirstCohortAncestorsChildren;
			gLastCohortBrides := gLastCohortAncestorsChildren + kMaxAgeUnion_women;
			{THE RANGE OF GROOM COHORTS.
			 A groom has no cohort of his own in this program: no man is simulated as an individual
			 before he enters a union. His cohort is implied by the bride's, at addGroomsInfo:
			       cohortMan = cohortWoman + ageUnionWoman - ageUnionMan
			 so it can fall outside any range taken from the cohorts of the women, and a union whose
			 groom falls outside is dropped from the index and lost to the search for a bride.
			 The range therefore has to hold every cohort the union model can imply, not every cohort
			 the program simulates. The oldest groom the model can produce is kMaxAgeUnion_men facing a
			 bride of kMinAgeUnion_women, so he is born that many years before the first bride cohort;
			 the youngest is kMinAgeUnion_men facing a bride of kMaxAgeUnion_women, so that many years
			 after the last.
			 kMaxDiffAgeUnion_women_olderMen and kMaxDiffAgeUnion_men_olderWomen are deliberately not
			 used here. They size the pools of the stable population mode, where the bride pool is kept
			 narrow to save memory, and nothing in the union model enforces them: a union with a wider
			 age gap is produced and has to be indexed all the same.
			 The cost of the wider range is empty cells. With the constants of today it grows from 199
			 to 322 cohorts, which is about 1.6 MB in g_RangeBridesForGrooms_Info.
			 The two bounds no longer depend on NEW_INIT_MOTHERHOOD. The old lower bound was the first
			 cohort of children, which left no room at all for a groom older than the oldest bride, and
			 the old upper bound was measured from the last cohort of children while brides run
			 kMaxAgeUnion_women years beyond it. With a cohort file and NEW_INIT_MOTHERHOOD on, a run of
			 cohort 2000 lost 36195 unions of 3832599, 0.944 per cent, the widest 30 years below the
			 range; with NEW_INIT_MOTHERHOOD off the upper bound used kMinAgeUnion_men and was narrower
			 still. This changes results: those unions re-enter the index and the search for a bride by
			 the groom's cohort and age now sees them.}
			gFirstCohortGrooms := gFirstCohortBrides - (kMaxAgeUnion_men - kMinAgeUnion_women);
			gLastCohortGrooms := gLastCohortBrides + (kMaxAgeUnion_women - kMinAgeUnion_men);
			gFirstCohortWomen := gFirstCohortBrides;
			gLastCohortWomen := gLastCohortBrides;
		end;
		// obsolete
		gFirstYearUnions := gFirstCohortBrides + kMinAgeUnion_women;
		gLastYearUnions := gLastCohortBrides + kMaxAgeUnion_women;
		{sized here, not with the other state arrays further down: gStateGroomsByAge is filled
		 on the write side by addGroomsInfo, which runs BEFORE that point. gStateGrooms can be
		 sized late because lookInRange fills it later still, while kinship is being built.}
		SetLength (gStateGroomsByAge, 0, 0);
		SetLength (gStateGroomsByAge,
				(gLastCohortGrooms + kStateRangeLengthLimit) - (gFirstCohortGrooms - kStateRangeLengthLimit) + 1,
				kNbGroomAgeBands);
		gGroomUnionsSeen := 0;
		gGroomCohortSkipped := 0;
		gGroomShortfallBelow := 0;
		gGroomShortfallAbove := 0;
		gChildrenSeen := 0;
		gChildrenSkipped := 0;
		gChildShortfallBelow := 0;
		gChildShortfallAbove := 0;
		gBrideWomenSeen := 0;
		gBrideWomenSkipped := 0;
		gBrideShortfallBelow := 0;
		gBrideShortfallAbove := 0;
		gChildLookupsSeen := 0;
		gChildLookupsClamped := 0;
		gChildClampWorst := 0;
		{How deep the kinship tree goes for the kin set asked for, and from that how far outside
		 the index the lookups can reach: one mean age at childbearing per generation, for which
		 kMaxAgeFert is a safe upper bound, below for the ascendants and above for the
		 descendants. The margin is one generation wider than strictly needed for the children
		 array, since the deepest ascendant is never itself the person whose mother is sought.
		 Only the ascendants are looked up in the birth index, so the children array needs no
		 descendant margin. The grooms include ego's descendants, whose unions are simulated, so
		 that array needs both.}
		gMaxGenerationSimulated := maxAscendantGeneration (gKinToSimulate);
		gChildStateMarginBelow := kStateRangeLengthLimit + gMaxGenerationSimulated * kMaxAgeFert;
		gChildStateMarginAbove := kStateRangeLengthLimit;
		gGroomStateMarginBelow := gChildStateMarginBelow;
		gGroomStateMarginAbove := kStateRangeLengthLimit - kMinKinGeneration * kMaxAgeFert;
		SetLength (gAllBirths, 0);
		SetLength (gAllBirths, 3000);
		SetLength (g_RangeBirthsNb, gLastCohortAncestorsChildren - gFirstCohortAncestorsChildren + 1);
		SetLength (g_RangeBirthsInfo, gLastCohortAncestorsChildren - gFirstCohortAncestorsChildren + 1, kSetLengthBirths);
		{the map of the birth index, emptied and sized with the index itself}
		gPoolMotherFirstCohort := gFirstCohortAncestorsChildren;
		SetLength (gPoolMotherSupply, 0, 0);
		SetLength (gPoolMotherChosen, 0, 0);
		SetLength (gPoolMotherSupply, gLastCohortAncestorsChildren - gFirstCohortAncestorsChildren + 1,
				kMaxAgeFert - kMinAgeFert + 1);
		SetLength (gPoolMotherChosen, gLastCohortAncestorsChildren - gFirstCohortAncestorsChildren + 1,
				kMaxAgeFert - kMinAgeFert + 1);
		if gCAMSIM_1993 then begin
			for indChild := 0 to kMaxNbChildrenCalc do begin
				SetLength (CAMSIM_RangeBirthsNb [indChild], gLastCohortAncestorsChildren - gFirstCohortAncestorsChildren + 1);
				SetLength (CAMSIM_RangeBirthsInfo [indChild], gLastCohortAncestorsChildren - gFirstCohortAncestorsChildren + 1, kSetLengthBirths);
			end;
		end;
		
		gThisIsNotAnArrayOfBrides := true;
		gBig_ArrayWomen := TPersonMemoryManager.Create();
		SetLength (womenPopNumbers{%H-}, gLastCohortWomen - gFirstCohortWomen + 1);
		if g_GENPARAM.NEW_INIT_MOTHERHOOD.value then begin
			if StablePopulation() then begin
				gThisIsNotAnArrayOfBrides := false;
				gBig_ArrayBrides := TPersonMemoryManager.Create();
				SetLength (bridesPopNumbers{%H-}, gLastCohortBrides - gFirstCohortBrides + 1);
			end;
		end;
		SetLength (g_RangeBridesNb, gLastCohortBrides - gFirstCohortBrides + 1, kMaxAgeUnion_women - kMinAgeUnion_women + 1);
		SetLength (g_RangeBridesInfo, gLastCohortBrides - gFirstCohortBrides + 1, kMaxAgeUnion_women - kMinAgeUnion_women + 1, kSetLengthBrides);
		{the map of the bride index, emptied and sized with the index itself}
		gPoolBrideFirstCohort := gFirstCohortGrooms;
		SetLength (gPoolBrideSupply, 0, 0);
		SetLength (gPoolBrideChosen, 0, 0);
		SetLength (gPoolBrideMissed, 0, 0);
		SetLength (gPoolBrideSupply, gLastCohortGrooms - gFirstCohortGrooms + 1, kMaxAgeUnion_men - kMinAgeUnion_men + 1);
		SetLength (gPoolBrideChosen, gLastCohortGrooms - gFirstCohortGrooms + 1, kMaxAgeUnion_men - kMinAgeUnion_men + 1);
		SetLength (gPoolBrideMissed, gLastCohortGrooms - gFirstCohortGrooms + 1, kMaxAgeUnion_men - kMinAgeUnion_men + 1);
		SetLength (g_RangeBridesForGrooms_Nb, gLastCohortGrooms - gFirstCohortGrooms + 1, kMaxAgeUnion_men - kMinAgeUnion_men + 1);
		SetLength (g_RangeBridesForGrooms_NotFound, gLastCohortGrooms - gFirstCohortGrooms + 1, kMaxAgeUnion_men - kMinAgeUnion_men + 1);
		SetLength (g_RangeBridesForGrooms_Info, gLastCohortGrooms - gFirstCohortGrooms + 1, kMaxAgeUnion_men - kMinAgeUnion_men + 1, kSetLengthGrooms);
		SetLength (g_RangeYearUnionsNb, gLastYearUnions - gFirstYearUnions + 1, kMaxAgeUnion_men - kMinAgeUnion_men + 1);
		SetLength (g_RangeYearUnionsNotFound, gLastYearUnions - gFirstYearUnions + 1, kMaxAgeUnion_men - kMinAgeUnion_men + 1);
		SetLength (g_RangeYearUnionsInfo, gLastYearUnions - gFirstYearUnions + 1, kMaxAgeUnion_men - kMinAgeUnion_men + 1, kSetLengthUnions);
		
		if gBACKFOR_mode then begin
			SetLength (RangeBirthsBACKFORNb,
				gLastCohortAncestorsChildren - gFirstCohortAncestorsChildren + 1,
				kMaxAgeFert - kMinAgeFert + 1);
			SetLength (RangeBirthsBACKFORInfo, gLastCohortAncestorsChildren - gFirstCohortAncestorsChildren + 1,
				kMaxAgeFert - kMinAgeFert + 1,
				kSetLengthBirths);
		end;
		memoWriteLn(['============  Init cohort of women possible mothers and / or brides ========']);
		FlushIO ();
		totalWomenBridesCreated := 0;
		MULTITHREADING := g_GENPARAM.MULTITHREADING.value and g_GENPARAM.MULTITHREADING_INITMOTHERHOOD.value and (gMaxThreads > 1);
		if MULTITHREADING then
			multiThreaded_initMotherhood (
				gFirstCohortWomen, gLastCohortWomen, r, 'women',
				womenPopNumbers, totalWomenBridesCreated,
				gBig_ArrayWomen)
		else
			nonMulti_initMotherhood (
				randomGenerator, gFirstCohortWomen, gLastCohortWomen, r, 'women',
				womenPopNumbers, totalWomenBridesCreated,
				gBig_ArrayWomen);
		if g_GENPARAM.NEW_INIT_MOTHERHOOD.value then begin
			if StablePopulation() then begin
				if MULTITHREADING then
					multiThreaded_initMotherhood (
						gFirstCohortBrides, gLastCohortBrides, r, 'brides',
						bridesPopNumbers, totalWomenBridesCreated,
						gBig_ArrayBrides)
				else
					nonMulti_initMotherhood (
						randomGenerator, gFirstCohortBrides, gLastCohortBrides, r, 'brides',
						bridesPopNumbers, totalWomenBridesCreated,
						gBig_ArrayBrides);
			end; {StablePopulation}
		end;
		
		if StablePopulation() then begin
			if g_GENPARAM.NEW_INIT_MOTHERHOOD.value then begin
				for indMother := 0 to gBig_ArrayWomen.numPersons - 1 do begin
					// AS WE PARALLELIZE THE CREATION OF WOMAN OBJECTS, WE DO THAT OUT OF THIS LOOP
					// AFTER THE BIG ARRAY HAVE BEEN CREATED
					addChildrenInfo (randomGenerator, indMother);
					if gBACKFOR_mode then
						addChildrenBACKFORInfo (randomGenerator, indMother);
				end;
				for indBride := 0 to gBig_ArrayBrides.numPersons - 1 do begin
					// AS WE PARALLELIZE THE CREATION OF WOMAN OBJECTS, WE DO THAT OUT OF THIS LOOP
					// AFTER THE BIG ARRAY HAVE BEEN CREATED
					addBridesInfo (indBride, gThisIsNotAnArrayOfBrides);
					addGroomsInfo (indBride, gThisIsNotAnArrayOfBrides);
					addUnionsInfo (indBride, gThisIsNotAnArrayOfBrides);
				end;
			end else begin
				for indMother := 0 to gBig_ArrayWomen.numPersons - 1 do begin
					// AS WE PARALLELIZE THE CREATION OF WOMAN OBJECTS, WE DO THAT OUT OF THIS LOOP
					// AFTER THE BIG ARRAY HAVE BEEN CREATED
					addBridesInfo (indMother);
					addGroomsInfo (indMother);
					addChildrenInfo (randomGenerator, indMother);
					if gBACKFOR_mode then
						addChildrenBACKFORInfo (randomGenerator, indMother);
					addUnionsInfo (indMother);
				end;
			end;
		end else begin
			for indMother := 0 to gBig_ArrayWomen.numPersons - 1 do begin
				// AS WE PARALLELIZE THE CREATION OF WOMAN OBJECTS, WE DO THAT OUT OF THIS LOOP
				// AFTER THE BIG ARRAY HAVE BEEN CREATED
				addBridesInfo (indMother);
				addGroomsInfo (indMother);
				addChildrenInfo (randomGenerator, indMother);
				if gBACKFOR_mode then
					addChildrenBACKFORInfo (randomGenerator, indMother);
				addUnionsInfo (indMother);
			end;
		end;
		SetLength (gMen_Women, 0);
		SetLength (gStateMothers, 0);
		SetLength (gStateBrides, 0);
		SetLength (gStateYearUnions, 0);
		SetLength (gMen_Women, gLastCohortGrooms - gFirstCohortGrooms + 1, kMaxAgeUnion_men - kMinAgeUnion_men + 1, kMaxAgeUnion_women - kMinAgeUnion_women + 1);
		{one row per ascendant generation, and a lower margin wide enough to hold the cohorts of
		 the deepest ascendants instead of piling them all into the first cell}
		SetLength (gStateChildren, 0, 0);
		SetLength (gStateChildren, kNbKinGenerations,
				(gLastCohortAncestorsChildren + gChildStateMarginAbove) - (gFirstCohortAncestorsChildren - gChildStateMarginBelow) + 1);
		SetLength (gMotherSearch, 0, 0);
		SetLength (gMotherSearchMiss, 0, 0);
		SetLength (gMotherSearchYears, 0, 0);
		SetLength (gMotherSearch, kNbKinGenerations, length (gStateChildren [0]));
		SetLength (gMotherSearchMiss, kNbKinGenerations, length (gStateChildren [0]));
		SetLength (gMotherSearchYears, kNbKinGenerations, length (gStateChildren [0]));
		SetLength (gStateMothers, (gLastCohortWomen + kStateRangeLengthLimit) - (gFirstCohortWomen - kStateRangeLengthLimit) + 1);
		SetLength (gStateBrides, (gLastCohortBrides + kStateRangeLengthLimit) - (gFirstCohortBrides - kStateRangeLengthLimit) + 1);
		SetLength (gStateGrooms, 0, 0);
		SetLength (gStateGrooms, kNbKinGenerations,
				(gLastCohortGrooms + gGroomStateMarginAbove) - (gFirstCohortGrooms - gGroomStateMarginBelow) + 1);
		SetLength (gBrideSearch, 0, 0);
		SetLength (gBrideSearchMiss, 0, 0);
		SetLength (gBrideSearchYears, 0, 0);
		SetLength (gBrideSearch, kNbKinGenerations, length (gStateGrooms [0]));
		SetLength (gBrideSearchMiss, kNbKinGenerations, length (gStateGrooms [0]));
		SetLength (gBrideSearchYears, kNbKinGenerations, length (gStateGrooms [0]));
		SetLength (gStateYearUnions, (gLastYearUnions + kStateRangeLengthLimit) - (gFirstYearUnions - kStateRangeLengthLimit) + 1);
		LookMemory;
		memoryReport ('the pool of women and its indices built');
		{structure by structure only from Lazarus, where it is worth its time}
		if gRunFromIDE then
			memoryReportPool;
		
if gRunFromIDE then begin
	for age := kMinAgeFert to kMaxAgeFert do begin
		gAgeChildbearing [age] := 0;
		gAgeChildbearingBACKFOR [age] := 0;
		gAgeChildbearingBACKFOR_post [age] := 0;
	end;
	for cohort := gFirstCohortAncestorsChildren to gLastCohortAncestorsChildren do begin
		indCohort := cohort-gFirstCohortAncestorsChildren;
		if g_RangeBirthsNb[indCohort] > 0 then
			for indChild := 0 to g_RangeBirthsNb[indCohort] - 1 do begin
				Inc (gAgeChildbearing [ trunc (
					getAgeChildbearing (getWomanFromBigArray (g_RangeBirthsInfo[indCohort, indChild]).pChildrenList,
					cohort)
					)]);
			end;
	end;
	
	if g_GENPARAM.DEBUG.value then begin
		writeInfoWomenBrides (gFirstCohortWomen, gLastCohortWomen, womenPopNumbers, 'women.txt', 'WRITEINFOWOMEN');
		if (length(bridesPopNumbers) > 0) then writeInfoWomenBrides (gFirstCohortBrides, gLastCohortBrides, bridesPopNumbers, 'brides.txt', 'WRITEINFOBRIDES');
		writeInfoGrooms(g_RangeBridesForGrooms_Nb);
		writeInfoBridesYear(g_RangeYearUnionsNb);
		checkBrides ('End initMotherhood', gThisIsNotAnArrayOfBrides);
		checkChildren ('End initMotherhood');
		writeInfoParents ('gBig_ArrayWomen.txt', gBig_ArrayWomen, gFirstCohortWomen, gLastCohortWomen);
		if g_GENPARAM.NEW_INIT_MOTHERHOOD.value and StablePopulation() then
			writeInfoParents ('gBig_ArrayBrides.txt', gBig_ArrayBrides, gFirstCohortBrides, gLastCohortBrides);
	end;
end;
		SetLength (womenPopNumbers, 0);
		SetLength (bridesPopNumbers, 0);
		reportIndexCoverage;
		setCoveredGroomRows;
		stopTime (tStart, '===== initMotherhood lasted: ');
        g_endInitMotherhood := true;
	end; {initMotherhood}
	{The size of the main structures of a run, estimated from their lengths and the sizes of
	 their elements: the pool of women (the people, their unions and their lists of children), the
	 four indices that find a mother or a bride in it, and the regimes. An estimate: the memory
	 manager adds its own overhead to every block.}
	procedure memoryReportPool;
	var
		nPersons, nUnions, nChildren: int64;
		ind, i, j: longint;

		procedure countPool (pool: TPersonMemoryManager);
		var
			k: longint;
			woman: TPersonMemoryBlock;
			pChild: pInfoChildType;
		begin
			if pool = nil then exit;
			for k := 0 to pool.numPersons - 1 do begin
				woman := pool.getPerson (k);
				if woman = nil then continue;
				Inc (nPersons);
				if woman.unionStates <> nil then
					nUnions := nUnions + length (woman.unionStates.Unions);
				pChild := woman.pChildrenList;
				while pChild <> nil do begin
					Inc (nChildren);
					pChild := pChild^.next;
				end;
			end;
		end;

		function mb (bytes: int64): string;
		begin
			result := FormatFloat ('0.0', bytes / 1048576, gFormatSettings) + ' MB';
		end;

		var
			bytes: int64;
	begin
		nPersons := 0; nUnions := 0; nChildren := 0;
		countPool (gBig_ArrayWomen);
		if StablePopulation () and g_GENPARAM.NEW_INIT_MOTHERHOOD.value then
			countPool (gBig_ArrayBrides);
		memoWriteLn (['   pool of women: ', nPersons, ' women, ', nUnions, ' unions, ', nChildren,
				' children, about ', mb (nPersons * (TPersonMemoryBlock.InstanceSize + TUnionsType.InstanceSize) +
				nUnions * SizeOf (UnionAgeDurationsType) + nChildren * SizeOf (InfoChildType))]);
		bytes := length (g_RangeBirthsNb) * SizeOf (longint);
		for ind := 0 to high (g_RangeBirthsInfo) do
			bytes := bytes + length (g_RangeBirthsInfo [ind]) * SizeOf (longint);
		memoWriteLn (['   index of births (mothers by year of birth of the child): ', mb (bytes)]);
		bytes := 0;
		for ind := 0 to high (g_RangeBridesInfo) do
			for i := 0 to high (g_RangeBridesInfo [ind]) do
				bytes := bytes + length (g_RangeBridesInfo [ind, i]) * SizeOf (longint);
		memoWriteLn (['   index of brides (by cohort and age at union): ', mb (bytes)]);
		bytes := 0;
		for ind := 0 to high (g_RangeBridesForGrooms_Info) do
			for i := 0 to high (g_RangeBridesForGrooms_Info [ind]) do
				bytes := bytes + length (g_RangeBridesForGrooms_Info [ind, i]) * SizeOf (longint);
		memoWriteLn (['   index of brides by groom (cohort and age of the groom): ', mb (bytes)]);
		bytes := 0;
		for ind := 0 to high (g_RangeYearUnionsInfo) do
			for i := 0 to high (g_RangeYearUnionsInfo [ind]) do
				bytes := bytes + length (g_RangeYearUnionsInfo [ind, i]) * SizeOf (longint);
		memoWriteLn (['   index of unions by year: ', mb (bytes)]);
		j := DemRegimeCollection_nCohorts + 1;
		memoWriteLn (['   regimes: ', j, ' cohorts, at least ', mb (int64 (j) * SizeOf (structDemographicRegimeSettings))]);
	end;

	procedure disposeMotherhood;
	var
		ind: longint;
	begin
		reportSearchOutcome;
		if (gGroomsOutsideCoveredRows > 0) then
			memoWriteLn (['Grooms born outside the cohorts with brides: ', gGroomsOutsideCoveredRows,
					', each given a bride from one of the ', kNearestGroomRows, ' nearest of those cohorts']);
		if ( (gBACKFOR_mode_pure or gCAMSIM_1993) and (gBACKFOR_women > 0) ) then begin
			fileScreenWriteLn (gOutFileKin, ['BACKFOR Women: ', gBACKFOR_women, ', mean number of tries: ', gBACKFOR_nTries / gBACKFOR_women]);
		end;
		
if g_GENPARAM.DEBUG.value then begin
	writeAgeChildbearingStates;
	writeInfoBridesYear(g_RangeYearUnionsNotFound, 'NotFound_');
	writeInfoGrooms(g_RangeBridesForGrooms_NotFound, 'NotFound_');
	writeStates;
	writeInfoMenWomen;
	checkBrides ('disposeMotherhood', gThisIsNotAnArrayOfBrides);
	checkChildren ('disposeMotherhood');
end;
		SetLength (g_RangeBirthsNb, 0);
		SetLength (g_RangeBirthsInfo, 0);
		for ind := 0 to kMaxNbChildrenCalc do begin
			SetLength (CAMSIM_RangeBirthsNb [ind], 0);
			SetLength (CAMSIM_RangeBirthsInfo [ind], 0);
		end;
		SetLength (RangeBirthsBACKFORNb, 0);
		SetLength (RangeBirthsBACKFORInfo, 0);
		SetLength (g_RangeBridesNb, 0);
		SetLength (g_RangeBridesInfo, 0);
		SetLength (g_RangeYearUnionsNb, 0);
		SetLength (g_RangeYearUnionsNotFound, 0);
		SetLength (g_RangeYearUnionsInfo, 0);
		SetLength (g_RangeBridesForGrooms_Nb, 0);
		SetLength (g_RangeBridesForGrooms_NotFound, 0);
		SetLength (g_RangeBridesForGrooms_Info, 0);
		gBig_ArrayWomen.Destroy;
		if g_GENPARAM.NEW_INIT_MOTHERHOOD.value then
			if StablePopulation() then
				gBig_ArrayBrides.Destroy;
	end;
	procedure disposeMotherhood_DemReg;
	// This part is disposed of when the Demographic Regime Collection is destroyed
	begin
		SetLength (gMen_Women, 0);
		SetLength (gStateChildren, 0, 0);
		SetLength (gStateMothers, 0);
		SetLength (gStateBrides, 0);
		SetLength (gStateGrooms, 0, 0);
		SetLength (gMotherSearch, 0, 0);
		SetLength (gMotherSearchMiss, 0, 0);
		SetLength (gMotherSearchYears, 0, 0);
		SetLength (gBrideSearch, 0, 0);
		SetLength (gBrideSearchMiss, 0, 0);
		SetLength (gBrideSearchYears, 0, 0);
		SetLength (gStateYearUnions, 0);
	end;
	
	function getPartnershipStatus (pRelative: pRelativeType; isFirstUnion: boolean; ageRef: longint): PartnershipStatusesType;
	{ageRef is an age of EGO. The age of the relative at that moment is
	 ageRef + ageAtBirthOfEgo. Every union in this model is given an age and a cause
	 of ending (separation, widowhood, or the death of the relative), so a union that
	 has begun by the reference is either still running or has a known cause of ending.}
	var
		ageAtRef: double;
		ind, lastBegun: longint;
	begin
		if (pRelative^.typeOfKin in gKinWithNoDescendance) then begin
			getPartnershipStatus := any;
			exit;
		end;
		ageAtRef := ageRef + pRelative^.ageAtBirthOfEgo;
		if (pRelative^.ageDeath < ageAtRef) then begin
			{the relative was no longer alive when ego reached the reference age}
			getPartnershipStatus := dead;
			exit;
		end;
		if (pRelative^.nUnions = 0) then begin
			getPartnershipStatus := neverInUnion;
			exit;
		end;
		{index of the last union that had begun when ego reached the reference age}
		lastBegun := 0;
		for ind := 1 to pRelative^.nUnions do
			if getAgeUnion (pRelative, ind) <= ageAtRef then
				lastBegun := ind;
		if (lastBegun = 0) then
			{no union had begun yet}
			getPartnershipStatus := neverInUnion
		else if getAgeEndUnion (pRelative, lastBegun) > ageAtRef then begin
			{still in that union at the reference}
			if (lastBegun = 1) then
				getPartnershipStatus := firstUnion
			else
				getPartnershipStatus := secondUnions;
		end
		else if (getCauseEndUnion (pRelative, lastBegun) = end_by_separation) then
			getPartnershipStatus := separated
		else
			{end_by_widowhood. end_by_death cannot arrive here: it means the relative
			 died at the end of that union, which the 'dead' test above has caught.}
			getPartnershipStatus := widow;
		
	end;
	procedure copyWomanPartnershipInfoToManAsRelative (woman_unionStates: TUnionsType; woman_indUnion: longint; var pMan: pRelativeType);
	var
		ind: longint;
		durationUnionWoman, durationUnionMan: double;
	begin
		// we may have partial or incomplete union history for the man
		// so we need to be super cautious here and check everything
		with pMan^ do begin
			if ageDeath <= 0 then
				ageDeath := woman_unionStates.Unions [woman_indUnion - 1].ages[le_death, man];
			// first check whether there are already ages at union entered for that man
			ind := 0;
			while getAgeUnion (pMan, ind+1) > 0 do
				Inc (ind);
			// next we check that the last age at union is not the one for the current union
			if (ind >= 1) and (getAgeUnion (pMan, ind) = woman_unionStates.Unions [woman_indUnion - 1].ages[le_union, man]) then
				ind := ind - 1;
			// finally we set the union number to the correct position
			// if this is the first union for the man, than ind will be equal to 0
			// if there is already at least an age at union, ind will be equal to the number of previous Unions for the man
			// but if the last age at union is equal to the current one, than ind will be decreased by one
			nUnions := ind + 1;
			ind := nUnions;
			setAgeUnion (pMan, ind, woman_unionStates.Unions [woman_indUnion - 1].ages[le_union, man]);
			if 	(woman_unionStates.Unions [woman_indUnion - 1].ages[le_endUnion, man] > 0) then begin
				setAgeEndUnion (pMan, ind, woman_unionStates.Unions [woman_indUnion - 1].ages[le_endUnion, man]);
				setCauseEndUnion (pMan, ind, end_by_separation);
			end else begin
				durationUnionWoman := 	woman_unionStates.Unions [woman_indUnion - 1].ages[le_death, woman] -
										woman_unionStates.Unions [woman_indUnion - 1].ages[le_union, woman];
				durationUnionMan := 	woman_unionStates.Unions [woman_indUnion - 1].ages[le_death, man] -
										woman_unionStates.Unions [woman_indUnion - 1].ages[le_union, man];
				if durationUnionMan < durationUnionWoman then begin
					setAgeEndUnion (pMan, ind,
						woman_unionStates.Unions [woman_indUnion - 1].ages[le_death, man]);
					setCauseEndUnion (pMan, ind, end_by_death);
				end else begin
					setAgeEndUnion (pMan, ind,
						woman_unionStates.Unions [woman_indUnion - 1].ages[le_union, man] + durationUnionWoman);
					setCauseEndUnion (pMan, ind, end_by_widowhood);
				end;
			end;
			// references to partners should be added afterwards
			setPartner (pMan, ind, nil);
			// references to biological children should be added afterwards
			emptyRelativeChildList (pMan);
		end;
	end;
	procedure copyWomanPartnershipInfoToWomanAsRelative (unionStates: TUnionsType; var pWoman: pRelativeType);
	var
		ind: longint;
		durationUnionWoman, durationUnionMan: double;
	begin
		with pWoman^ do begin
			ageDeath := unionStates.Unions [0].ages[le_death, woman];
			nUnions := unionStates.nbUnions;
			for ind := 1 to nUnions do begin
				setAgeUnion (pWoman, ind, unionStates.Unions [ind - 1].ages[le_union, woman]);
				if 	(unionStates.Unions [ind - 1].ages[le_endUnion, woman] > 0) then begin
					setAgeEndUnion (pWoman, ind, unionStates.Unions [ind - 1].ages[le_endUnion, woman]);
					setCauseEndUnion (pWoman, ind, end_by_separation);
				end else begin
					durationUnionWoman := unionStates.Unions [ind - 1].ages[le_death, woman] - unionStates.Unions [ind - 1].ages[le_union, woman];
					durationUnionMan := unionStates.Unions [ind - 1].ages[le_death, man] - unionStates.Unions [ind - 1].ages[le_union, man];
					if durationUnionMan < durationUnionWoman then begin
						setAgeEndUnion (pWoman, ind, unionStates.Unions [ind - 1].ages[le_union, woman] + durationUnionMan);
						setCauseEndUnion (pWoman, ind, end_by_widowhood);
					end else begin
						setAgeEndUnion (pWoman, ind, unionStates.Unions [ind - 1].ages[le_death, woman]);
						setCauseEndUnion (pWoman, ind, end_by_death);
					end;
				end;
				// references to partners should be added afterwards
				setPartner (pWoman, ind, nil);
			end;
			// references to biological children should be added afterwards
			emptyRelativeChildList (pWoman);
		end;
	end;
	
	function calcAgeAtBirthOfEgo (pEgo, pRelative: pRelativeType): longint;
	var
		distanceInMonths, offset: longint;
	begin
if (pEgo^.yearBirth < 0)
	or (pRelative^.yearBirth < 0) then
	if reportFailure (chk_kin_datesCalcAgeAtBirthOfEgo, []) then breakOnFailure;
	{We compute age relative to ego in such a way that a person born at a distance of
	more or less 6 months is of the same age than ego. If the distance is higher than
	6 months, than that person will be at least 1 year older or younger (if the distance is negative)}
		distanceInMonths := trunc (( pEgo^.yearBirth - pRelative^.yearBirth ) * kNbLunarMonths);
		offset := 6;
		if distanceInMonths > 0 then begin
			distanceInMonths := distanceInMonths + offset;
		end else begin
			distanceInMonths := distanceInMonths - offset;
		end;
		result := trunc ( distanceInMonths / kNbLunarMonths );
	end;
	
{destiny of a newborn individual: normally it will be ego or a new born children}
{the relative will get a sex, an age at death and an age at first union (or none if single).
if the age at first union > age at death, then no union}
	procedure destiny (randomGenerator: TRandomNumberGenerator;
                kinType: KinTypes;
                pRelative: pRelativeType;
                setSex: boolean = true);
	var
		cohortCurr: longint;
		pDemReg: pStructDemographicRegimeSettings;
		
	begin
		cohortCurr:= trunc (pRelative^.yearBirth);
		{change DemographicRegime for the cohort}
		pDemReg := getCohort_p (cohortCurr);
		with pRelative^ do
			begin
				typeOfKin := kinType;
				if kinType = kt_ego then
					ageAtBirthOfEgo := 0;
				if setSex then gender := sexAtBirth (randomGenerator, pDemReg, 0);
				cohort := cohortCurr;
				if kinType = kt_ego then begin
					// yearBirth is still an integer, so add a fractional
					yearBirth := cohortCurr + randomGenerator.alea (0, 0.9999999999999);
				end;
				cohortDemReg := pDemReg^.yearOfBirth.value;
				nUnions := 1;
				if gender = man then
					begin
						if getAgeUnion (pRelative, nUnions) < 0 then
							if g_GENPARAM.FIXED_FERTILITY.value then
								setAgeUnion (pRelative, nUnions,
									g_FIXED_FERTILITY_DATA.ageUnionMan)
							else
								setAgeUnion (pRelative, nUnions,
									calc_ageUnion(randomGenerator, kMinAgeUnion_men, kMaxAgeUnion_men, pDemReg^.pCurrUnionInfo^.prop_cel_men));
						if ageDeath < 0 then begin
							ageDeath := calc_ageDeath(randomGenerator, 0, pDemReg^.mortalityInfo.survival_men, man);
							if g_GENPARAM.FIXED_FERTILITY.value and (ageDeath < 40) then
								ageDeath := 40;
						end;
					end
				else
					begin
						if getAgeUnion (pRelative, nUnions) < 0 then
							if g_GENPARAM.FIXED_FERTILITY.value then
								setAgeUnion (pRelative, nUnions,
									g_FIXED_FERTILITY_DATA.ageUnionWoman)
							else
								setAgeUnion (pRelative, nUnions,
								calc_ageUnion(randomGenerator, kMinAgeUnion_women, kMaxAgeUnion_women, pDemReg^.pCurrUnionInfo^.prop_cel_women));
						if ageDeath < 0 then begin
							ageDeath := calc_ageDeath(randomGenerator, 0, pDemReg^.mortalityInfo.survival_women, woman);
							if g_GENPARAM.FIXED_FERTILITY.value and (ageDeath < 40) then
								ageDeath := 40;
						end;
					end;
				if getAgeUnion (pRelative, nUnions) = kNotDefined then nUnions := nUnions - 1;
				if (nUnions > 0) and (ageDeath <= getAgeUnion (pRelative, nUnions)) then begin
					setAgeUnion (pRelative, nUnions, kNotDefined);
					nUnions := 0;
				end;
			end;
	end;
	function CalcChildren (pEgo: pRelativeType): longint;
	var
		n: longint = 0;
		pRelative: pRelativeType;
	begin
		if pEgo^.typeOfKin <> kt_ego then exit;
		pRelative := pEgo;
		while pRelative <> nil do begin
			if (pRelative^.typeOfKin = kt_child) and (pRelative^.kinOf = pEgo) then n := n + 1;
			pRelative := pRelative^.nextRelative;
		end;
		if n <> getNumChildren (pEgo) then
			memoWriteLn(['nbChildren bad']);
		CalcChildren := n;
	end;
	
	function aliveAtEgoAge (pRelative: pRelativeType; ageRefEgo: longint): boolean;
	{TRUE when the relative was still alive at the moment ego reached ageRefEgo.
	 The age of the relative at that moment is ageRefEgo + ageAtBirthOfEgo.}
	begin
		result := (pRelative <> nil) and
				  ( trunc (pRelative^.ageDeath) >= (ageRefEgo + pRelative^.ageAtBirthOfEgo) );
	end;
	function writeKinDemoCare (ageRefEgo, indFamily: longint; pEgo: pRelativeType; pRelative: pRelativeType): boolean;
	var
		i: longint = 1;
		tickIn, tickOut: longint;
		tickIn2, tickOut2: longint;
		ageRel, ageTickIn, ageRel2: longint;
				ageDeathInt: longint;
		isEgo: boolean;
		pPartner: pRelativeType;
		rank: longint;
		nChildren: longint = 0;
		
	begin
		isEgo := ( pEgo = pRelative );
		
		{the number of children is written for every row, not only for ego}
		nChildren := getNumChildren (pRelative);
		if isEgo then begin
			if checkFalse (chk_kin_inconsistentNumberChildrenEgo, ( CalcChildren (pRelative) <> getNumChildren (pEgo) ),
					[]) then breakOnFailure;
		end;
		
		with pRelative^ do begin
			// ageRel: age of relative -relative- to ego, vary when ego ages
			ageRel := ageRefEgo + ageAtBirthOfEgo;
			// ageTickIn: age when the person enters ego's life, when ego has age 50
			ageTickIn := max(0, ageRel);
			ageDeathInt := trunc (ageDeath);
			if byUnion (pEgo, pRelative) then begin
				tickIn := max(0, trunc (getAgeUnion (pRelative, 1))-ageRel);
				tickOut := ageDeathInt-ageRel;
				if (tickIn > 0) then ageRel := trunc (getAgeUnion (pRelative, 1));
			end else begin
				if (ageRel >= 0) then
					tickIn := 0
				else
					tickIn := max(0, -ageRel);
				tickOut := ageDeathInt-ageRel;
			end;
			ageRel := max(0, ageRel);
			
			if byUnion (pEgo, pRelative) then
				ageRel2 := trunc (getAgeUnion (pRelative, 1))
			else
				ageRel2 := 0;
			
			tickIn2 := ageRel2 - ageRefEgo - ageAtBirthOfEgo;
			if (tickIn2 < 0) then begin
				ageRel2 := ageRel2 - tickIn2;
				tickIn2 := 0;
			end;
			tickOut2 := ageDeathInt - ageRefEgo - ageAtBirthOfEgo;
			ageRel2 := ageRel - tickIn;
			
			{a relative who was already dead when ego reached the reference age is not
			 written to the DemoCare file. tickOut < 0 is exactly that case. No link row
			 may point at such a person either, see the two loops below.}
			if (tickOut < 0) then begin
				writeKinDemoCare := FALSE;
				exit;
			end;
			begin
				if RP.wKey then bWrite (gOutFileIndivKin, [RP.key, comma]);
				if g_GENPARAM.DEMOCARE_LARGE_FIELDS.value then begin
					bWriteLn(gOutFileIndivKin, [
						indFamily, comma,
						indNumber, comma,
						str_gender[gender], comma,
						ageRel, comma,
						ageDeathInt, comma,
						status, comma,
						tickIn, comma,
						tickOut, comma,
						//inKinSet, comma,
						isEgo, comma,
						//useful, comma,
						GetEnumName(TypeInfo(PartnershipStatusesType), Ord(getPartnershipStatus(pRelative, true, ageRefEgo))),
						comma,
						cohort, comma,
						cohortDemReg, comma,
						GetEnumName(TypeInfo(KinTypes), Ord(typeOfKin)), comma,
						GetEnumName(TypeInfo(boolean), Ord(byUnion (pEgo, pRelative))), comma,
						ageRel2, comma,
						nChildren
					]);
				end else begin
					bWriteLn(gOutFileIndivKin, [
						indFamily, comma,
						indNumber, comma,
						str_gender[gender], comma,
						ageRel, comma,
						ageDeathInt, comma,
						status, comma,
						tickIn, comma,
						tickOut, comma,
						//inKinSet, comma,
						isEgo
						//useful
					]);
				end;
			end;
			
			i := 1;
			while (i <= nUnions) and (getPartner (pRelative, i) <> nil) do begin
				pPartner := getPartner (pRelative, i);
				{skip the link when the partner was dropped, so the link file never names
				 an id that is absent from the main file}
				if aliveAtEgoAge (pPartner, ageRefEgo) then begin
					if RP.wKey then bWrite (gOutFileIndivKin_link, [RP.key, comma]);
					bWriteLn(gOutFileIndivKin_link, [indNumber, comma, pPartner^.indNumber, comma, 'M',comma, indFamily]);
				end;
				i := i + 1;
			end;
			if (typeOfKin in [kt_child, kt_grandChild]) and not byUnion (pEgo, pRelative) then begin
				if aliveAtEgoAge (mother, ageRefEgo) then begin
					if RP.wKey then bWrite (gOutFileIndivKin_link, [RP.key, comma]);
					bWriteLn(gOutFileIndivKin_link, [mother^.indNumber, comma, indNumber, comma, 'D',comma, indFamily]);
				end;
			end;
		end; {with pRelative^ do}
		writeKinDemoCare := true;
	end;
	procedure delLastChar (var s: string);
	begin
		s := Copy(s, 1, length(s)-1);
	end;
	
	function writeKinEgoGenealogy (indFamily: longint;
									pEgo: pRelativeType; pRelative: pRelativeType;
									indThread: longint = 0): boolean;
	var
		idSpouses: string;
		str_AgeUnion, str_AgeEndUnion, str_causeEnd: string;
		str_heir, str_inheritance, str_share, str_isHeir: string;
		str_heirs_2, str_shareHeirs_2, str_kinHeirs_2, str_isHeir_2: string;
		str_decedents_2, str_shareDecs_2, str_kinDecs_2: string;
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
		str_yearHeirs_2, str_yearDecs_2: string;	{the year each share is received}
// <<< Claude 2026-11-27 end
		writeHeirs, writeDecedents: boolean;	{ego's row, with the option on}
		chkHeirs_2: integer = 1; // 1 is good, 0 is bad
		chkInheritances_2: integer = 1; // 1 is good, 0 is bad
		checkSumShareHeirs: double = 0; // should sum 1...
		
		ind: longint;
		monthBirth, yearBirthInt: longint;
		idEgo: longint = 0;
		idFather: longint = kNoKin;
		idMother: longint = kNoKin;
		idBaseKin: longint = 0;
		sep: char=comma;
	begin
		result := False;
		idEgo := pEgo^.indNumber;
		with pRelative^ do begin
			if not (typeOfKin in g_GENPARAM.OUTPUT_KINTYPES.value) then exit;
			{the key must be written only once we know a row WILL be written for this
			 relative, otherwise the skipped relatives leave an orphan key in front of
			 the next row. gKinToSimulate is a superset of OUTPUT_KINTYPES, so the exit
			 above fires routinely.}
			if RP.wKey then bWrite (gOutFileIndivKin, [RP.key, sep]);
			if nUnions > 0 then begin
				idSpouses := '';
				str_AgeUnion := '';
				str_AgeEndUnion := '';
				str_causeEnd := '';
				for ind := 1 to nUnions do begin
					if getPartner (pRelative, ind) <> nil then
						idSpouses := idSpouses + intToStr(getPartner (pRelative, ind)^.indNumber) + ';'
					else
						idSpouses := idSpouses + IntToStr (kNotDefined) + ';';
					str_AgeUnion := str_AgeUnion + str_age (getAgeUnion (pRelative, ind), 5) + ';';
					str_AgeEndUnion := str_AgeEndUnion + str_age (getAgeEndUnion (pRelative, ind), 5) + ';';
					str_causeEnd := str_causeEnd + str_endUnion [getCauseEndUnion (pRelative, ind)] + ';';
				end;
				delLastChar(idSpouses);
				delLastChar(str_AgeUnion);
				delLastChar(str_AgeEndUnion);
				delLastChar(str_causeEnd);
			end else begin
				idSpouses := IntToStr (kNoKin);
				str_AgeUnion := IntToStr (kNotDefined);
				str_AgeEndUnion := IntToStr (kNotDefined);
				str_causeEnd := '';
			end;
			if nHeirs > 0 then begin
				str_heir := '';
				for ind := 1 to nHeirs do
					str_heir := str_heir + intToStr(heirs[ind-1]^.indNumber) + ';';
				delLastChar(str_heir);
			end else
				str_heir := IntToStr (kNoKin);
			if nInheritances > 0 then begin
				str_inheritance := '';
				str_share  := '';
				str_isHeir := '';
				for ind := 1 to nInheritances do begin
					str_inheritance := str_inheritance + intToStr(inheritances[ind-1].pDeadRelative^.indNumber) + ';';
					str_share := str_share + str_float(inheritances[ind-1].share) + ';';
					if (inheritances[ind-1].isHeir) then
						str_isHeir := str_isHeir + '1;'
					else
						str_isHeir := str_isHeir + '0;';
				end;
				delLastChar(str_inheritance);
				delLastChar(str_share);
				delLastChar(str_isHeir);
			end else begin
				str_inheritance := IntToStr (kNoKin);
				str_share  := IntToStr (kNotDefined);
				str_isHeir := '0';
			end;
			if nHeirs_2 > 0 then begin
				str_heirs_2 := '';
				str_isHeir_2 := '';
				str_shareHeirs_2 := '';
				str_kinHeirs_2 := '';
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
				str_yearHeirs_2 := '';
// <<< Claude 2026-11-27 end
				for ind := 1 to nHeirs_2 do begin
					str_heirs_2 := str_heirs_2 + intToStr(heirs_2[ind-1].heir^.indNumber) + ';';
                    if (heirs_2[ind-1].isHeir) then
					   str_isHeir_2 := str_isHeir_2 + '1;'
                    else
 					   str_isHeir_2 := str_isHeir_2 + '0;';
					str_shareHeirs_2 := str_shareHeirs_2 + str_float(heirs_2[ind-1].share) + ';';
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
//					checkSumShareHeirs := checkSumShareHeirs + heirs_2[ind-1].share;
					{a Swedish deferred inheritance is received later, and is not part of the estate
					 divided at the death}
					if (heirs_2[ind-1].yearReceipt = yearDeath) then
						checkSumShareHeirs := checkSumShareHeirs + heirs_2[ind-1].share;
					str_yearHeirs_2 := str_yearHeirs_2 + str_float(heirs_2[ind-1].yearReceipt) + ';';
// <<< Claude 2026-11-27 end
					str_kinHeirs_2 := str_kinHeirs_2 + str_kinship [heirs_2[ind-1].kinType] + ';';
				end;
				delLastChar(str_heirs_2);
				delLastChar(str_isHeir_2);
				delLastChar(str_shareHeirs_2);
				delLastChar(str_kinHeirs_2);
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
				delLastChar(str_yearHeirs_2);
// <<< Claude 2026-11-27 end
			end else begin
				str_heirs_2 := '';
				str_isHeir_2 := '0';
				str_shareHeirs_2 := '';
				str_kinHeirs_2 := '';
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
				str_yearHeirs_2 := '';
// <<< Claude 2026-11-27 end
			end;
			if nInheritances_2 > 0 then begin
				str_decedents_2 := '';
				str_shareDecs_2 := '';
				str_kinDecs_2 := '';
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
				str_yearDecs_2 := '';
// <<< Claude 2026-11-27 end
				for ind := 1 to nInheritances_2 do begin
					str_decedents_2 := str_decedents_2 + intToStr(inheritances_2[ind-1].decedent^.indNumber) + ';';
					str_shareDecs_2 := str_shareDecs_2 + str_float(inheritances_2[ind-1].share) + ';';
					str_kinDecs_2 := str_kinDecs_2 + str_kinship [inheritances_2[ind-1].kinType] + ';';
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
					str_yearDecs_2 := str_yearDecs_2 + str_float(inheritances_2[ind-1].yearReceipt) + ';';
// <<< Claude 2026-11-27 end
				end;
				delLastChar(str_decedents_2);
				delLastChar(str_shareDecs_2);
				delLastChar(str_kinDecs_2);
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
				delLastChar(str_yearDecs_2);
// <<< Claude 2026-11-27 end
			end else begin
				str_decedents_2 := '';
				str_shareDecs_2 := '';
				str_kinDecs_2 := '';
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
				str_yearDecs_2 := '';
// <<< Claude 2026-11-27 end
			end;
			
			{Everyone has a father and a mother, so a parent that is nil existed but was not
			 simulated, as for the parents of a grandparent or of ego's partner: kNotDefined, and no
			 longer 0, which is kept for a kin that does not exist.}
			if father <> nil then idFather := father^.indNumber else idFather := kNotDefined;
			if mother <> nil then idMother := mother^.indNumber else idMother := kNotDefined;
			idBaseKin := kinOf^.indNumber;
			bWrite (gOutFileIndivKin, 	[indFamily, sep, indNumber, sep, idBaseKin, sep, str_kinship [typeOfKin], sep,
										str_kinship [kinOf^.typeOfKin],
										sep, str_gender [gender], sep, idEgo, sep, idFather, sep, idMother, sep, nUnions, sep, idSpouses]);
										
			yearBirthInt := trunc (yearBirth);
            if fieldEnabled (fn_yBirth) then bWrite (gOutFileIndivKin, [sep, yearBirthInt]);
			monthBirth := 1 + trunc ((yearBirth - trunc (yearBirth)) * kNbLunarMonths);
			if fieldEnabled (fn_mBirth) then bWrite (gOutFileIndivKin, [sep, monthBirth]);
			if fieldEnabled (fn_yBirthFloat) then bWrite (gOutFileIndivKin, [sep, yearBirth]);
			if fieldEnabled (fn_yDeathFloat) then bWrite (gOutFileIndivKin, [sep, yearDeath]);
			if fieldEnabled (fn_nChildren) then bWrite (gOutFileIndivKin, [sep, getNumChildren (pRelative)]);
			if fieldEnabled (fn_birthOrder) then bWrite (gOutFileIndivKin, [sep, birthOrder]);
			if fieldEnabled (fn_ageRelEgo) then bWrite (gOutFileIndivKin, [sep, ageAtBirthOfEgo]);
			if fieldEnabled (fn_ageDeath) then bWrite (gOutFileIndivKin, [sep, ageDeath]);
			if fieldEnabled (fn_ageUnion) then bWrite (gOutFileIndivKin, [sep, str_AgeUnion]);
			if fieldEnabled (fn_ageEndUnion) then bWrite (gOutFileIndivKin, [sep, str_AgeEndUnion]);
			if fieldEnabled (fn_causeEnd) then bWrite (gOutFileIndivKin, [sep, str_causeEnd]);
			if fieldEnabled (fn_ageMotherAtChildbirth) then bWrite (gOutFileIndivKin, [sep, ageMotherAtChildbirth]);
			if fieldEnabled (fn_ageFatherAtChildbirth) then bWrite (gOutFileIndivKin, [sep, ageFatherAtChildbirth]);
			if fieldEnabled (fn_status) then bWrite (gOutFileIndivKin, [sep, status]);
			if fieldEnabled (fn_cohortDemReg) then bWrite (gOutFileIndivKin, [sep, cohortDemReg]);
			if fieldEnabled (fn_motherUnionNumber) then bWrite (gOutFileIndivKin, [sep, motherUnionNumber]);
			{the heirs and the decedents of ego, on ego's row only: their number, their person numbers,
			 their shares and their kin types, the three lists in the same order. The other rows, and ego's
			 row when the option is off, leave the cells empty.}
			writeHeirs := (typeOfKin = kt_ego) and g_GENPARAM.INHERITANCE.value and g_GENPARAM.FIND_HEIRS.value;
			writeDecedents := (typeOfKin = kt_ego) and g_GENPARAM.INHERITANCE.value and g_GENPARAM.FIND_DECEDENTS.value;
			if fieldEnabled (fn_heirs) then
				if writeHeirs then bWrite (gOutFileIndivKin, [sep, nHeirs_2]) else bWrite (gOutFileIndivKin, [sep]);
			if fieldEnabled (fn_idHeirs) then
				if writeHeirs then bWrite (gOutFileIndivKin, [sep, str_heirs_2]) else bWrite (gOutFileIndivKin, [sep]);
			if fieldEnabled (fn_shareHeirs) then
				if writeHeirs then bWrite (gOutFileIndivKin, [sep, str_shareHeirs_2]) else bWrite (gOutFileIndivKin, [sep]);
			if fieldEnabled (fn_kinHeirs) then
				if writeHeirs then bWrite (gOutFileIndivKin, [sep, str_kinHeirs_2]) else bWrite (gOutFileIndivKin, [sep]);
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
			if fieldEnabled (fn_yearHeirs) then
				if writeHeirs then bWrite (gOutFileIndivKin, [sep, str_yearHeirs_2]) else bWrite (gOutFileIndivKin, [sep]);
// <<< Claude 2026-11-27 end
			if fieldEnabled (fn_decedents) then
				if writeDecedents then bWrite (gOutFileIndivKin, [sep, nInheritances_2]) else bWrite (gOutFileIndivKin, [sep]);
			if fieldEnabled (fn_idDecedents) then
				if writeDecedents then bWrite (gOutFileIndivKin, [sep, str_decedents_2]) else bWrite (gOutFileIndivKin, [sep]);
			if fieldEnabled (fn_shareInheritance) then
				if writeDecedents then bWrite (gOutFileIndivKin, [sep, str_shareDecs_2]) else bWrite (gOutFileIndivKin, [sep]);
			if fieldEnabled (fn_kinDecedents) then
				if writeDecedents then bWrite (gOutFileIndivKin, [sep, str_kinDecs_2]) else bWrite (gOutFileIndivKin, [sep]);
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
			if fieldEnabled (fn_yearDecedents) then
				if writeDecedents then bWrite (gOutFileIndivKin, [sep, str_yearDecs_2]) else bWrite (gOutFileIndivKin, [sep]);
// <<< Claude 2026-11-27 end
			if g_GENPARAM.INHERITANCE.value and g_GENPARAM.DEBUG.value then begin
				bWrite (gOutFileIndivKin, [sep, nHeirs]);
				bWrite (gOutFileIndivKin, [sep, str_heir]);
				bWrite (gOutFileIndivKin, [sep, nHeirs_2]);
				bWrite (gOutFileIndivKin, [sep, str_heirs_2]);
				chkHeirs_2 := checkHeirs (pRelative);
				bWrite (gOutFileIndivKin, [sep, chkHeirs_2]);
				bWrite (gOutFileIndivKin, [sep, nInheritances]);
				bWrite (gOutFileIndivKin, [sep, str_inheritance]);
				bWrite (gOutFileIndivKin, [sep, str_share]);
				bWrite (gOutFileIndivKin, [sep, nInheritances_2]);
				bWrite (gOutFileIndivKin, [sep, str_decedents_2]);
				bWrite (gOutFileIndivKin, [sep, str_shareDecs_2]);
				chkInheritances_2 := checkInheritances (pRelative);
				bWrite (gOutFileIndivKin, [sep, chkInheritances_2]);
			end;
			bWriteLn (gOutFileIndivKin, []);
			result := True;
		end;
 		if gRunFromIDE and (checkSumShareHeirs > 0) and ( abs (checkSumShareHeirs-1) > 0.01) then
			checkSumShareHeirs := checkSumShareHeirs;
	end;
	{THE GEDCOM FILE (GEDCOM 5.5.1, lineage-linked form, UTF-8).
	 A GEDCOM file is made of INDI records, one per person, and FAM records, one per couple,
	 with the children of the couple. A person points to the family into which she or he was
	 born (FAMC) and to the families she or he formed (FAMS); a family points back to the
	 husband, the wife and the children. The two directions must agree, so the records cannot be
	 written one relative at a time as the other formats are: writeKinGEDCOM only decides
	 whether a relative is written (the kin types of OUTPUT_KINTYPES, as for the ego genealogy
	 file), and writeTreeGEDCOM, called by writeKinship once the whole network of an ego has been
	 seen, writes the records of that network.
	 Each ego's network is a tree of its own: the same person is never shared between two
	 networks, so the trees are disconnected in the file. The surname of every person of a
	 network is "Tree n", n being the family number of the other formats, and the given name is
	 the kin type and the KinFert identifier, so that a genealogy program shows who is who.
	 A family is identified by one of its two spouses and the number of the union for that
	 spouse: the woman when she is in the network, the man otherwise. A family is written when
	 one of its spouses or one of its children is written, and a spouse or a child who is not
	 written (kin type not selected, or not simulated) is left out of it.
	 Dates are decimal years in KinFert; they are written as day, month and year. Unions are
	 written as MARR events, whatever the type of union, and a separation as a DIV event.}
	function writeKinGEDCOM (indFamily: longint; pEgo: pRelativeType; pRelative: pRelativeType): boolean;
	begin
		result := pRelative^.typeOfKin in g_GENPARAM.OUTPUT_KINTYPES.value;
	end;
	function gedcomPrefix: string;
	{with a key (several runs written to the same file) the identifiers of each run start with
	 it, so that two runs never give the same identifier}
	begin
		if RP.wKey then
			result := 'K' + IntToStr (RP.key)
		else
			result := '';
	end;
	function gedcomIndiId (pRel: pRelativeType): string;
	begin
		result := '@' + gedcomPrefix + 'I' + IntToStr (pRel^.indNumber) + '@';
	end;
	function gedcomFamId (owner: pRelativeType; indOwner: longint): string;
	begin
		result := '@' + gedcomPrefix + 'F' + IntToStr (owner^.indNumber) + 'U' + IntToStr (indOwner) + '@';
	end;
	function gedcomDate (decimalYear: double): string;
	{a decimal year as a GEDCOM date, "12 MAR 1987"; empty outside the years a date can have}
	const
		months: array [1..12] of string = ('JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC');
	var
		yearInt, nDays, dayOfYear: longint;
		y, m, d: word;
	begin
		result := '';
		yearInt := floor (decimalYear);
		if (yearInt < 1) or (yearInt > 9999) then exit;
		if IsLeapYear (yearInt) then nDays := 366 else nDays := 365;
		dayOfYear := trunc ((decimalYear - yearInt) * nDays);
		if dayOfYear < 0 then dayOfYear := 0;
		if dayOfYear > nDays - 1 then dayOfYear := nDays - 1;
		DecodeDate (EncodeDate (yearInt, 1, 1) + dayOfYear, y, m, d);
		result := IntToStr (d) + ' ' + months [m] + ' ' + IntToStr (y);
	end;
	procedure gedcomFamilyOfUnion (pRel: pRelativeType; indUnion: longint; out owner: pRelativeType; out indOwner: longint);
	{the spouse that identifies the family of union indUnion of pRel, and the number of that
	 union for this spouse: the woman when the link back from her is there, pRel otherwise}
	var
		pPartner: pRelativeType;
		indPartner: longint;
	begin
		owner := pRel;
		indOwner := indUnion;
		if pRel^.gender = woman then exit;
		pPartner := getPartner (pRel, indUnion);
		if pPartner = nil then exit;
		indPartner := getIndUnion (pPartner, pRel);
		if (indPartner >= 1) and (indPartner <= pPartner^.nUnions) then begin
			owner := pPartner;
			indOwner := indPartner;
		end;
	end;
	function gedcomFamilyOfBirth (pRel: pRelativeType; out owner: pRelativeType; out indOwner: longint): boolean;
	{the family into which pRel was born, from the mother and her union number, or from the
	 father when the mother is not known; false when neither parent is in the network}
	begin
		result := false;
		owner := nil;
		indOwner := 0;
		if (pRel^.mother <> nil) and (pRel^.motherUnionNumber >= 1) and
		   (pRel^.motherUnionNumber <= pRel^.mother^.nUnions) then begin
			gedcomFamilyOfUnion (pRel^.mother, pRel^.motherUnionNumber, owner, indOwner);
			result := true;
		end else if (pRel^.father <> nil) and (pRel^.fatherUnionNumber >= 1) and
		   (pRel^.fatherUnionNumber <= pRel^.father^.nUnions) then begin
			gedcomFamilyOfUnion (pRel^.father, pRel^.fatherUnionNumber, owner, indOwner);
			result := true;
		end;
	end;
	procedure writeTreeGEDCOM (indFamily: longint; pEgo: pRelativeType);
	{the INDI and FAM records of the network of pEgo, for the relatives whose inKinSet is true}
	var
		pRel, pSpouse, owner, ownerBirth, pTmp: pRelativeType;
		indOwner, indOwnerBirth, ind, indFam, nFams, nChildren, i, j: longint;
		famOwners: array of pRelativeType;
		famIndex: array of longint;
		children: array of pRelativeType;
		kinLabel, dateStr: string;
		ageEvent: double;
		
		procedure addFamily (o: pRelativeType; io: longint);
		var
			k: longint;
		begin
			for k := 0 to nFams - 1 do
				if (famOwners[k] = o) and (famIndex[k] = io) then exit;
			if nFams >= length (famOwners) then begin
				SetLength (famOwners, 2 * nFams + 8);
				SetLength (famIndex, 2 * nFams + 8);
			end;
			famOwners[nFams] := o;
			famIndex[nFams] := io;
			Inc (nFams);
		end;
		
	begin
		nFams := 0;
		famOwners := nil;
		famIndex := nil;
		children := nil;
		{1. the families: each union of a written relative, and the union of the parents of a
		 written relative}
		pRel := pEgo;
		while pRel <> nil do begin
			if pRel^.inKinSet then begin
				for ind := 1 to pRel^.nUnions do begin
					gedcomFamilyOfUnion (pRel, ind, owner, indOwner);
					addFamily (owner, indOwner);
				end;
				if gedcomFamilyOfBirth (pRel, owner, indOwner) then
					addFamily (owner, indOwner);
			end;
			pRel := pRel^.nextRelative;
		end;
		{2. one INDI record per written relative}
		pRel := pEgo;
		while pRel <> nil do begin
			if pRel^.inKinSet then begin
				if (pRel^.kinOf = nil) or (pRel^.kinOf = pEgo) or (pRel = pEgo) then
					kinLabel := str_kinship [pRel^.typeOfKin]
				else
					kinLabel := str_kinship [pRel^.typeOfKin] + ' of ' + str_kinship [pRel^.kinOf^.typeOfKin];
				bWriteLn (gOutFileIndivKin, ['0 ', gedcomIndiId (pRel), ' INDI']);
				bWriteLn (gOutFileIndivKin, ['1 NAME ', kinLabel, ' ', pRel^.indNumber, ' /Tree ', indFamily, '/']);
				bWriteLn (gOutFileIndivKin, ['1 SEX ', str_gender [pRel^.gender]]);
				bWriteLn (gOutFileIndivKin, ['1 REFN ', pRel^.indNumber]);
				bWriteLn (gOutFileIndivKin, ['2 TYPE KinFert identifier']);
				dateStr := gedcomDate (pRel^.yearBirth);
				if dateStr <> '' then begin
					bWriteLn (gOutFileIndivKin, ['1 BIRT']);
					bWriteLn (gOutFileIndivKin, ['2 DATE ', dateStr]);
				end;
				if pRel^.ageDeath >= 0 then begin
					dateStr := gedcomDate (pRel^.yearBirth + pRel^.ageDeath);
					bWriteLn (gOutFileIndivKin, ['1 DEAT']);
					if dateStr <> '' then
						bWriteLn (gOutFileIndivKin, ['2 DATE ', dateStr]);
					bWriteLn (gOutFileIndivKin, ['2 AGE ', trunc (pRel^.ageDeath), 'y']);
				end;
				if gedcomFamilyOfBirth (pRel, owner, indOwner) then
					bWriteLn (gOutFileIndivKin, ['1 FAMC ', gedcomFamId (owner, indOwner)]);
				for ind := 1 to pRel^.nUnions do begin
					gedcomFamilyOfUnion (pRel, ind, owner, indOwner);
					bWriteLn (gOutFileIndivKin, ['1 FAMS ', gedcomFamId (owner, indOwner)]);
				end;
			end;
			pRel := pRel^.nextRelative;
		end;
		{3. one FAM record per family}
		for indFam := 0 to nFams - 1 do begin
			owner := famOwners[indFam];
			indOwner := famIndex[indFam];
			bWriteLn (gOutFileIndivKin, ['0 ', gedcomFamId (owner, indOwner), ' FAM']);
			{the two spouses, when written}
			for i := 1 to 2 do begin
				if i = 1 then
					pSpouse := owner
				else if (indOwner >= 1) and (indOwner <= owner^.nUnions) then
					pSpouse := getPartner (owner, indOwner)
				else
					pSpouse := nil;
				if (pSpouse <> nil) and pSpouse^.inKinSet then begin
					if pSpouse^.gender = man then
						bWriteLn (gOutFileIndivKin, ['1 HUSB ', gedcomIndiId (pSpouse)])
					else
						bWriteLn (gOutFileIndivKin, ['1 WIFE ', gedcomIndiId (pSpouse)]);
				end;
			end;
			{the written children, by date of birth}
			nChildren := 0;
			pRel := pEgo;
			while pRel <> nil do begin
				if pRel^.inKinSet and gedcomFamilyOfBirth (pRel, ownerBirth, indOwnerBirth) and
				   (ownerBirth = owner) and (indOwnerBirth = indOwner) then begin
					if nChildren >= length (children) then
						SetLength (children, 2 * nChildren + 8);
					children[nChildren] := pRel;
					Inc (nChildren);
				end;
				pRel := pRel^.nextRelative;
			end;
			for i := 1 to nChildren - 1 do begin
				pTmp := children[i];
				j := i - 1;
				while (j >= 0) and (children[j]^.yearBirth > pTmp^.yearBirth) do begin
					children[j + 1] := children[j];
					Dec (j);
				end;
				children[j + 1] := pTmp;
			end;
			for i := 0 to nChildren - 1 do
				bWriteLn (gOutFileIndivKin, ['1 CHIL ', gedcomIndiId (children[i])]);
			{the union and its end by separation}
			if (indOwner >= 1) and (indOwner <= owner^.nUnions) then begin
				ageEvent := getAgeUnion (owner, indOwner);
				if ageEvent >= 0 then begin
					bWriteLn (gOutFileIndivKin, ['1 MARR']);
					dateStr := gedcomDate (owner^.yearBirth + ageEvent);
					if dateStr <> '' then
						bWriteLn (gOutFileIndivKin, ['2 DATE ', dateStr]);
				end;
				if getCauseEndUnion (owner, indOwner) = end_by_separation then begin
					ageEvent := getAgeEndUnion (owner, indOwner);
					bWriteLn (gOutFileIndivKin, ['1 DIV']);
					if ageEvent >= 0 then begin
						dateStr := gedcomDate (owner^.yearBirth + ageEvent);
						if dateStr <> '' then
							bWriteLn (gOutFileIndivKin, ['2 DATE ', dateStr]);
					end;
				end;
			end;
		end;
		SetLength (famOwners, 0);
		SetLength (famIndex, 0);
		SetLength (children, 0);
	end;
	
	function writeKin (ageRefEgo, indFamily: longint;
						pEgo: pRelativeType; pRelative: pRelativeType;
						fileFormat: Kinship_FileFormat;
						indThread: longint = 0): boolean;
	begin
		writeKin := False;
		if fileFormat = out_DemoCare then
			writeKin := writeKinDemoCare (ageRefEgo, indFamily, pEgo, pRelative)
		else if fileFormat = out_EgoGenealogy then
			writeKin := writeKinEgoGenealogy (indFamily, pEgo, pRelative, indThread)
		else if fileFormat = out_GEDCOM then
			writeKin := writeKinGEDCOM (indFamily, pEgo, pRelative)
	end;
	function byUnionOfKinInSet (pEgo, pRelative: pRelativeType; relativesSet: KinSetType): boolean;
	begin
		if byUnion (pEgo, pRelative) then
			result := (pRelative^.kinOf^.typeOfKin in relativesSet)
		else
			result := false;
	end;
	function includeKinInNetwork (pEgo, pRelative: pRelativeType; relativesSet: KinSetType; fileFormat: Kinship_FileFormat): boolean;
	var
		inKinSet, kinByUnion, acceptNonBioKin: boolean;
	begin
		result := false;
		inKinSet := (pRelative^.typeOfKin in relativesSet);
		kinByUnion := byUnionOfKinInSet (pEgo, pRelative, relativesSet);
		acceptNonBioKin := g_GENPARAM.NON_BIO_KIN.value;
		if fileFormat = out_DemoCare then
			result := inKinSet or kinByUnion
		else if (fileFormat = out_EgoGenealogy) or (fileFormat = out_GEDCOM) then
			if acceptNonBioKin then
				result := inKinSet or kinByUnion
			else
				result := inKinSet and not byUnion (pEgo, pRelative);
	end;
	function writeKinship (indFamily: longint; pEgo: pRelativeType;
							relativesSet: KinSetType; fileFormat: Kinship_FileFormat; indThread: longint = 0): longint;
	var
		pRelative: pRelativeType;
		nbRelatives: longint = 0;
		ageRefEgo: longint;
	begin
		result := 0;
		
		if not g_GENPARAM.OUTPUT_INDIVIDUAL_KINSHIP_INFO.value then exit;
		if fileFormat = out_DemoCare then
			ageRefEgo := 50
		else if fileFormat = out_EgoGenealogy then
			ageRefEgo := 0
		else if fileFormat = out_GEDCOM then
			ageRefEgo := 0;
		pRelative := pEgo;
		while (pRelative <> nil) do begin
			pRelative^.inKinSet := false;
			if includeKinInNetwork (pEgo, pRelative, relativesSet, fileFormat) then
			begin
				{count only the relatives for which a row was really written: a writer can
				 still refuse one (kin type not selected, or dead before the reference age)}
				if writeKin (ageRefEgo, indFamily, pEgo, pRelative, fileFormat, indThread) then
				begin
					nbRelatives := nbRelatives + 1;
					pRelative^.inKinSet := true;
				end;
			end;
			pRelative := pRelative^.nextRelative;
		end;
		if (fileFormat = out_GEDCOM) and (nbRelatives > 0) then
			writeTreeGEDCOM (indFamily, pEgo);
		result := nbRelatives;
	end;
	procedure addAllPartners (randomGenerator: TRandomNumberGenerator;
                            pPartnerWoman: pRelativeType; unionStates: TUnionsType;
							pMan: pRelativeType; indUnionWoman: longint;
							var pLastRelative: pRelativeType; var nbTotRelatives: longint);
	{Add all the partners referenced in unionStates.
	They all will be kin of type kt_partner of this woman, except for pMan who is already created as a biological kin of ego
	and is partner indUnionWoman of this woman}
	var
		indUnion: longint;
		pPartner: pRelativeType;
	begin
		for indUnion := 1 to unionStates.nbUnions do begin
			if indUnion = indUnionWoman then begin
			{This is the partner who is a biological kin of ego, already entered into his kinship
			and who has already this woman in his list of partners, so we don't enter her two times}
				pPartner := pMan;
			end else begin
				pLastRelative := newRelative (pLastRelative, pPartnerWoman, nbTotRelatives, kt_partner);
				pPartner := pLastRelative;
				with pPartner^ do begin
					gender := man;
					copyWomanPartnershipInfoToManAsRelative (unionStates, indUnion, pPartner);
					calcDateBirth(yearBirth, pPartnerWoman^.yearBirth,
						unionStates.Unions [indUnion - 1].ages[le_union, man],
						unionStates.Unions [indUnion - 1].ages[le_union, woman]);
					ageAtBirthOfEgo := calcAgeAtBirthOfEgo (findEgo (pPartner), pPartner);
					cohort := trunc (yearBirth);
					cohortDemReg := getCohort_p(cohort)^.yearOfBirth.value;
				end;
				addLastPartner (pPartner, pPartnerWoman);
			end;
			addLastPartner (pPartnerWoman, pPartner);
		end;
	end;
	procedure copyInfoChildToRelative (aChild: pInfoChildType; pRelative: pRelativeType; destinyInfo: boolean = false);
	begin
		if destinyInfo then begin
		// this info will be changed later is destinyInfo is set to false
			pRelative^.gender := aChild^.sex;
			pRelative^.ageDeath := aChild^.ageDeath;
			pRelative^.yearBirth := aChild^.yearBirth;
		end;
		pRelative^.birthOrder := aChild^.birthOrder;
		pRelative^.ageMotherAtChildbirth := aChild^.ageMotherAtChildbirth;
		pRelative^.ageFatherAtChildbirth := aChild^.ageFatherAtChildbirth;
		pRelative^.motherUnionNumber := aChild^.motherUnionNumber;
	end;
	function lookingForRefChild (randomGenerator: TRandomNumberGenerator;
                            	cohortChild: longint;
                                pChildrenList: pInfoChildType;
                                pRefChild: pRelativeType): longint;
	// We look for a child born in year 'cohortChild' in the set contained in 'pChildrenList' and return it in 'pRefChild'.
	// If two or more children are born this year, we return one of them chosen in a random way.
	// The result of the function is the resultant birth order of the selected child
	var
		nChildrenBorninYear: longint = 0; // number of children born in year cohortChild
		indRefChild: longint = 1;
		n: longint;
		pChild: pInfoChildType;
		found: boolean = false;
	begin
		// First we count the number of children born from that mother in year 'cohortChild'
		pChild := pChildrenList;
		gotoToFirstLiveBornChild (pChild);
		while (pChild <> nil) do begin
			if trunc (pChild^.yearBirth) = cohortChild then
				nChildrenBorninYear := nChildrenBorninYear + 1;
			gotoToNextLiveBornChild (pChild);
		end;
		// we choose one of the children born that year
		if nChildrenBorninYear > 1 then
			indRefChild := trunc( randomGenerator.alea(1, nChildrenBorninYear+0.9999999999) );
		// now we select one of them
		n := 0;
		pChild := pChildrenList;
		gotoToFirstLiveBornChild (pChild);
		while (pChild <> nil) do begin
			if trunc (pChild^.yearBirth) = cohortChild then
				n := n + 1;
			if indRefChild = n then begin
				copyInfoChildToRelative (pChild, pRefChild);
				found := true;
				result := pRefChild^.birthOrder;
				{pRefChild found, so we exit the function...}
				exit;
			end;
            gotoToNextLiveBornChild (pChild);
		end;
		if not found then begin
			result := 0;
			pChild := pChildrenList;
			nChildrenBorninYear := 0;
			while (pChild <> nil) do begin
				if trunc (pChild^.yearBirth) = cohortChild then
					nChildrenBorninYear := nChildrenBorninYear + 1;
				pChild := pChild^.next;
			end;
			if reportFailure (chk_kin_foundLookingForRefChild, []) then breakOnFailure;
		end;
	end;
					
	{Four helpers of the alternative mother algorithms (BACKFOR, BACKFOR mixed,
	 CAMSIM 1987, CAMSIM 1993)}

	{Copies into pRefChild the live birth of order liveOrder of the list, as lookingForRefChild
	 copies the child it finds, and returns its birth order. The three algorithms that simulate a
	 mother of their own know which birth they accepted; looking again for a child born in the
	 reference year could pick another one (twins, or two births in one calendar year), with
	 another order and possibly another father.}
	function copyRefChildOfOrder (pChildrenList: pInfoChildType; liveOrder: longint; pRefChild: pRelativeType): longint;
	var
		pChild: pInfoChildType;
		n: longint;
	begin
		result := 0;
		n := 0;
		pChild := pChildrenList;
		gotoToFirstLiveBornChild (pChild);
		while (pChild <> nil) do begin
			Inc (n);
			if (n = liveOrder) then begin
				copyInfoChildToRelative (pChild, pRefChild);
				result := pRefChild^.birthOrder;
				exit;
			end;
			gotoToNextLiveBornChild (pChild);
		end;
		if reportFailure (chk_kin_foundLookingForRefChild, []) then breakOnFailure;
	end;

	{The age of the mother, in whole years, at her live birth of order liveOrder, or -1 when she
	 had fewer live births}
	function ageAtLiveBirthOfOrder (pChildrenList: pInfoChildType; liveOrder: longint): longint;
	var
		pChild: pInfoChildType;
		n: longint;
	begin
		result := -1;
		n := 0;
		pChild := pChildrenList;
		gotoToFirstLiveBornChild (pChild);
		while (pChild <> nil) do begin
			Inc (n);
			if (n = liveOrder) then begin
				result := trunc (pChild^.ageMotherAtChildbirth);
				exit;
			end;
			gotoToNextLiveBornChild (pChild);
		end;
	end;

	{BACKFOR mixed: as lookingForRefChild, but among the children born in year cohortChild of the
	 union whose age at union, in whole years, is ageUnionAsked. The index of the mixed algorithm
	 has one entry per such birth, so drawing an entry and then one of these children gives each
	 birth the same chance. Taking any child of that year could give a child of another union,
	 which did not match the age at union drawn. Falls back on lookingForRefChild if none
	 matches, which the index makes impossible.}
	function lookingForRefChildOfUnionAge (randomGenerator: TRandomNumberGenerator;
								cohortChild: longint;
								womanObj: TPersonMemoryBlock;
								ageUnionAsked: longint;
								pRefChild: pRelativeType): longint;
	var
		pChild: pInfoChildType;
		nMatching, indChosen, n: longint;
		function matches (p: pInfoChildType): boolean;
		begin
			result := (trunc (p^.yearBirth) = cohortChild) and
				(p^.motherUnionNumber >= 1) and (p^.motherUnionNumber <= womanObj.unionStates.nbUnions) and
				(trunc (womanObj.unionStates.Unions [p^.motherUnionNumber - 1].ages[le_union, woman]) = ageUnionAsked);
		end;
	begin
		nMatching := 0;
		pChild := womanObj.pChildrenList;
		gotoToFirstLiveBornChild (pChild);
		while (pChild <> nil) do begin
			if matches (pChild) then Inc (nMatching);
			gotoToNextLiveBornChild (pChild);
		end;
		if (nMatching = 0) then begin
			result := lookingForRefChild (randomGenerator, cohortChild, womanObj.pChildrenList, pRefChild);
			exit;
		end;
		indChosen := 1;
		if (nMatching > 1) then
			indChosen := trunc (randomGenerator.alea (1, nMatching + 0.9999999999));
		n := 0;
		result := 0;
		pChild := womanObj.pChildrenList;
		gotoToFirstLiveBornChild (pChild);
		while (pChild <> nil) do begin
			if matches (pChild) then begin
				Inc (n);
				if (n = indChosen) then begin
					copyInfoChildToRelative (pChild, pRefChild);
					result := pRefChild^.birthOrder;
					exit;
				end;
			end;
			gotoToNextLiveBornChild (pChild);
		end;
	end;

	{BACKFOR simulates the mother without her own mortality, as Le Bras (1982) does, where the
	 survival of the mother is computed afterwards. Her age at death was then left undefined, and
	 assignDestiny later treated her as a newborn with missing attributes: it could draw her sex
	 again, drew her death from age 0, and removed her union when that death came before it, which
	 is how BACKFOR runs stopped with noMother or with an index out of range. Her age at death is
	 now drawn here, conditional on her being alive at the last event of the history kept: her
	 last pregnancy, the start of her last union, the end of a union by separation, or the death
	 of a husband. It is written in every union, where the copy to the relative reads it.}
	procedure drawDeathOfMotherAfterHistory (randomGenerator: TRandomNumberGenerator;
								unionStates: TUnionsType;
								pChildrenList: pInfoChildType;
								survival: TabSurvival);
	var
		lastAge, ageDeathWoman: double;
		ind: longint;
		pChild: pInfoChildType;
	begin
		if (unionStates.nbUnions <= 0) then exit;
		if (unionStates.Unions [0].ages[le_death, woman] <> kNotDefined) then exit;
		lastAge := 0;
		for ind := 0 to unionStates.nbUnions - 1 do
			with unionStates.Unions [ind] do begin
				lastAge := max (lastAge, ages[le_union, woman]);
				if (ages[le_endUnion, woman] > 0) then
					lastAge := max (lastAge, ages[le_endUnion, woman]);
				if (ages[le_death, man] > 0) and (ages[le_union, man] > 0) then
					lastAge := max (lastAge, ages[le_union, woman] + ages[le_death, man] - ages[le_union, man]);
			end;
		pChild := pChildrenList;
		while (pChild <> nil) do begin
			lastAge := max (lastAge, pChild^.ageMotherAtChildbirth);
			pChild := pChild^.next;
		end;
		ageDeathWoman := calc_ageDeath (randomGenerator, lastAge, survival, woman);
		for ind := 0 to unionStates.nbUnions - 1 do
			unionStates.Unions [ind].ages[le_death, woman] := ageDeathWoman;
	end;

	procedure ageFatherAtUnionChild (pRefChild: pRelativeType);
	// statistics on age at death of father and age at union of his male children
		function goodSon (pSon: pRelativeType): boolean;
		begin
			result := (pSon^.gender = man) and (getAgeUnion (pSon, 1) > 0);
		end;
	var
		pFather, pChild: pRelativeType;
		ind: longint;
		dummy: longint;
		valAgeAtBirthFirst, valAgeAtBirthLast, valAgeDeathFather, valAgeAtUnionFirstChild, valAgeAtUnionLastChild: longint;
	begin
		pFather := pRefChild^.father;
		valAgeDeathFather := trunc(pFather^.ageDeath);
		valAgeAtBirthFirst := 0;
		valAgeAtBirthLast := 0;
		valAgeAtUnionFirstChild := 0;
		valAgeAtUnionLastChild := 0;
		for ind := 1 to getNumChildren (pFather) do begin
			pChild := getChildFromRelative (pFather, ind);
			if goodSon (pChild) then begin
				if valAgeAtBirthFirst = 0 then begin
					valAgeAtBirthFirst := trunc(pFather^.ageAtBirthOfEgo - pChild^.ageAtBirthOfEgo);
					valAgeAtUnionFirstChild := trunc((getAgeUnion (pChild, 1)));
				end;
				valAgeAtBirthLast := trunc(pFather^.ageAtBirthOfEgo - pChild^.ageAtBirthOfEgo);
				valAgeAtUnionLastChild := trunc((getAgeUnion (pChild, 1)));
			end;
		end;
		if valAgeAtBirthFirst > 0 then
			begin
				InterlockedIncrement (gAgeFatherAgeSon[numberCases]);
				dummy := InterlockedExchangeAdd(gAgeFatherAgeSon[ageAtBirthFirst], valAgeAtBirthFirst);
				dummy := InterlockedExchangeAdd(gAgeFatherAgeSon[ageAtBirthLast], valAgeAtBirthLast);
				dummy := InterlockedExchangeAdd(gAgeFatherAgeSon[ageDeathFather], valAgeDeathFather);
				dummy := InterlockedExchangeAdd(gAgeFatherAgeSon[ageAtUnionFirstChild], valAgeAtUnionFirstChild);
				dummy := InterlockedExchangeAdd(gAgeFatherAgeSon[ageAtUnionLastChild], valAgeAtUnionLastChild);
			end;
	end;
{we integrate the siblings of the pRefChild who has birth order 'birthOrder' into ego's kinship}
{as this individual can be either ego or one of his two parents, we take care not to add her/him twice in}
{ego's kinship, once as an ego and once as a brother, or once as a parent and once as an uncle...}
{the key variable is 'birthOrder'. If it is equal to 0, then all the children are added and pRefChild can be nil.
If 'birthOrder' is more than 0, then the individual pRefChild is not added and should not be nil}
	procedure calcSiblings (randomGenerator: TRandomNumberGenerator;
                            kinTypeChild: KinTypes;
							birthOrder: longint;
							pChildrenList: pInfoChildType;
							pEgo, pRefChild, pMother, pFatherBioKinOfEgo: pRelativeType;
							var pLastRelative: pRelativeType; var nbTotRelatives: longint;
							originalMotherYear: double = kNotDefined);	{the date of birth of the mother in the pool}
	var
first: longint = 0;
last: longint = 0;
		ind: longint = 0;
		pFather: pRelativeType = nil;
		pLastChild: pRelativeType = nil;
		pCh: pInfoChildType;
		pDemRegOriginal, pDemRegNow: pStructDemographicRegimeSettings;
	const
		{a death before this age is kept, since it shortened the next birth interval of the
		 mother (the effect of an infant death runs up to 44 months, and the fertility part dates
		 exactly the deaths before 4 years)}
		kAgeDeathKeptForInterval = 4;
	begin
{$IFDEF VerboseProfiler} timeProfile_start_proc('calcSiblings'); {$ENDIF}
        pCh := pChildrenList;
		gotoToFirstLiveBornChild (pCh);
		while (pCh <> nil) do begin
			pFather := getPartner (pMother, pCh^.motherUnionNumber);
			ind := ind + 1;
			if ind = birthOrder then begin
			// this one is the reference child. We don't include it again in ego's kinship
if first = 0 then
	first := pRefChild^.ageAtBirthOfEgo;
last := pRefChild^.ageAtBirthOfEgo;
			end else begin
			// other siblings
				pLastRelative := newRelative(pLastRelative, pEgo, nbTotRelatives, kt_child);
				pLastChild := pLastRelative;
				pLastChild^.mother := pMother;
				pLastChild^.father := pFather;
				if ( byUnion (pEgo, pMother) or (pMother^.typeOfKin = kt_partner) ) and (pFather <> pFatherBioKinOfEgo) then begin
					pLastChild^.typeOfKin := kt_child;
					pLastChild^.kinOf := pMother;
				end;
				copyInfoChildToRelative (pCh, pLastChild);
				// we compute date of birth of child (or sibling) pLastRelative based on mother's info
				calcDateBirth(pLastChild^.yearBirth, pMother^.yearBirth, 0, pLastChild^.ageMotherAtChildbirth);
				pLastChild^.cohort := trunc (pLastChild^.yearBirth);
				pLastChild^.ageAtBirthOfEgo := calcAgeAtBirthOfEgo(pEgo, pLastChild);
				pLastChild^.gender := pCh^.sex;
				pLastChild^.ageDeath := pCh^.ageDeath;
				{A family taken from the pool of another year is
				 moved so that the reference child is born when it should be, and the siblings move with it.
				 Their deaths had been drawn under the mortality of the year they were born in the pool. When
				 that year and the year they are moved to have different regimes, a sibling alive at 4 has
				 his or her age at death drawn again from the life table of the new year, given survival to
				 4. In a stable population every year has the same regime and nothing is drawn.}
				if (originalMotherYear >= 0) and (pCh^.ageDeath >= kAgeDeathKeptForInterval) then begin
					pDemRegOriginal := getCohort_p (trunc (originalMotherYear + pCh^.ageMotherAtChildbirth));
					pDemRegNow := getCohort_p (pLastChild^.cohort);
					if (pDemRegOriginal <> pDemRegNow) and (pDemRegNow <> nil) then begin
						if (pCh^.sex = woman) then
							pLastChild^.ageDeath := calc_ageDeath (randomGenerator, kAgeDeathKeptForInterval,
									pDemRegNow^.mortalityInfo.survival_women, woman)
						else
							pLastChild^.ageDeath := calc_ageDeath (randomGenerator, kAgeDeathKeptForInterval,
									pDemRegNow^.mortalityInfo.survival_men, man);
					end;
				end;
				destiny(randomGenerator, kinTypeChild, pLastChild, false);
if first = 0 then
	first := pLastChild^.ageAtBirthOfEgo;
last := pLastChild^.ageAtBirthOfEgo;
			end;
			gotoToNextLiveBornChild (pCh);
		end;
		if abs(last - first) > 42 then
			begin
				writeAndWaitConst(['===> WARNING: ', ProblemSiblings, ' in calcSiblings']);
				memoWriteLn(['mother: ', pMother^.indNumber,
					' ageRelEgoFirst: ', first,
					' ageRelEgoLast: ', last]);
			end;
		if pFather = nil then
			pFather := pFather;
		if (ind > 0) and (pRefChild <> nil) and (pRefChild^.typeOfKin = kt_ego) then
			ageFatherAtUnionChild(pRefChild);
{$IFDEF VerboseProfiler} timeProfile_end_proc('calcSiblings'); {$ENDIF}
	end;
	function updateInfoMother (randomGenerator: TRandomNumberGenerator;
                            	womanObj: TPersonMemoryBlock;
                                pRefChild: pRelativeType;
                                offsetCohort: longint;
                                var pMother: pRelativeType): longint;
	var
		cohortChildInd: longint;
	begin
		pMother^.cohortDemReg := getCohort_p (womanObj.cohort)^.yearOfBirth.value;
		copyWomanPartnershipInfoToWomanAsRelative (womanObj.unionStates, pMother);
		// we look for a child of that mother born in adjusted-year-of-birth of the reference child
		// this will give us the birth order as the result of this function
		cohortChildInd := lookInChildrenRange (trunc (pRefChild^.yearBirth), pRefChild^.typeOfKin) + offsetCohort;
		result := lookingForRefChild (	randomGenerator,
        								cohortChildInd + gFirstCohortAncestorsChildren,
										womanObj.pChildrenList, pRefChild);
		// Important: now we adjust mother's date of birth using pRefChild's one
		calcDateBirth(pMother^.yearBirth, pRefChild^.yearBirth, pRefChild^.ageMotherAtChildbirth, 0);
		pMother^.cohort := trunc (pMother^.yearBirth);
	end;
	
	function selectOneMother (randomGenerator: TRandomNumberGenerator;
                                cohortChild: longint;
                                out womanObj: TPersonMemoryBlock;	{always set before the function returns}
								{type of kin of the person whose mother is being looked for, so that the
								 diagnostic count of lookups can be kept by ascendant generation}
                                typeOfKinChild: KinTypes = kt_ego
								): longint;
	var
		cohortChildInd, offsetCohort, maxCohorts: longint;
		indMother: longint;
	begin
		// we use the available information,
		// so we always look for births in the range gFirstCohortAncestorsChildren to gLastCohortAncestorsChildren
		// even if the child was born outside of this range
		// the index starts at 0, so we adjust here and at the same time keep track of cohorts
		// that are out of range
		cohortChildInd := lookInChildrenRange (cohortChild, typeOfKinChild);
		result := 0;
		// we randomly select a mother who had a birth in year cohortChild
		offsetCohort := 0;
		if g_RangeBirthsNb[cohortChildInd] = 0 then
        begin
			// no mother with a birth in year cohortChild. We need to find one with a birth in the closest year
			// to speed up things, we look upward for lower values of cohortChild, and downward for higher one
			// This can occur only with variable fertility, not a stable population setting
			if length(g_RangeBirthsNb) > 1 then begin
				maxCohorts := trunc (length(g_RangeBirthsNb) / 4);
				if cohortChildInd < (length(g_RangeBirthsNb) / 2) then begin
					// upward
					offsetCohort := 1;
					while ((offsetCohort <= maxCohorts) and (g_RangeBirthsNb [cohortChildInd + offsetCohort] = 0)) do
						Inc (offsetCohort);
				end else begin
					// downward
					offsetCohort := -1;
					while ((offsetCohort >= -maxCohorts) and (g_RangeBirthsNb [cohortChildInd + offsetCohort] = 0)) do
						Dec (offsetCohort);
				end;
				if (g_RangeBirthsNb [cohortChildInd + offsetCohort] = 0) then begin
					// we didn't found a mother
					breakOnFailure;
					myHalt (['Bad, bad: no births in g_RangeBirthsInfo...'])
				end;
			end else begin
				// if we have births for only one year, we are in the stable population case
				// we should have births in g_RangeBirthsInfo, so there is an error somewhere
				breakOnFailure;
				myHalt (['Bad, bad: no births in g_RangeBirthsInfo...'])
			end;
		end;
// DEBUG
		if offsetCohort <> 0 then
			offsetCohort := offsetCohort;
// DEBUG
		indMother := trunc ( randomGenerator.alea ( 0, g_RangeBirthsNb[cohortChildInd + offsetCohort] - 0.00000000001 ) );
		// we have one!
		womanObj := getWomanFromBigArray (g_RangeBirthsInfo[cohortChildInd + offsetCohort, indMother]);
		result := offsetCohort;
		{the cell this search drew from, for the map of the pool. The age of the mother at that
		 birth is the year of the birth less her own year of birth, both of which are known
		 here, so nothing has to be looked up in her list of children.}
		countPoolCell (gPoolMotherChosen, cohortChildInd + offsetCohort,
				(gPoolMotherFirstCohort + cohortChildInd + offsetCohort) - longint (womanObj.cohort) - kMinAgeFert);
		{Did this child find a mother of its own cohort? Two things can move the answer away
		 from the cohort asked for: the clamp into the indexed range performed by
		 lookInChildrenRange, and the step to a neighbouring cohort taken just above when the
		 own cohort held no birth. The cohort finally used is the sum of the two, and the
		 distance in years between it and cohortChild is what the chart draws.}
		countSearch (gMotherSearch, gMotherSearchMiss, gMotherSearchYears,
				generationRowOfKin (typeOfKinChild),
				cohortChild - (gFirstCohortAncestorsChildren - gChildStateMarginBelow),
				(gFirstCohortAncestorsChildren + cohortChildInd + offsetCohort) - cohortChild);
	end;
	
	{we determine the direct ancestry of pRefChild, and at the same time we will have all the siblings}
	function LookingForMother (randomGenerator: TRandomNumberGenerator;
                            	pRefChild: pRelativeType;
								var pMother: pRelativeType;
								var womanObj: TPersonMemoryBlock): longint;
	// new version of the algorithm: instead of selecting the mother by an age at childbearing
	// we choose directly from a set of mothers who had a son in the birth year of the pRefChild
	// this set of mothers was constructed at start and are stored in arrays g_RangeBirthsInfo and gBig_ArrayWomen
	var
		cohortChild, offsetCohort: longint;
	begin
		// year of birth of the child whose mother we are looking for
		if g_GENPARAM.NEW_INIT_MOTHERHOOD.value then begin
			if StablePopulation then
				// this is not necessary, but we still enforce it
				cohortChild := gFirstCohortAncestorsChildren
			else
				cohortChild := trunc (pRefChild^.yearBirth);
		end else begin
			cohortChild := trunc (pRefChild^.yearBirth);
		end;
		
		offsetCohort := selectOneMother (randomGenerator, cohortChild, womanObj, pRefChild^.typeOfKin);
		
		// we copy the information from that mother and determine the birth order of the reference child
		result := updateInfoMother (randomGenerator, womanObj, pRefChild, offsetCohort, pMother);
	end; {LookingForMother}
	function BACKFOR_MotherAgeChildbearing (randomGenerator: TRandomNumberGenerator; pRefChild: pRelativeType): longint;
	// We use our set of mothers to select an age at childbearing (will work both for stable and non-stable population simulation)
	var
		indMother, birthOrder, cohortChild, cohortChildInd, offsetCohort: longint;
        womanObj: TPersonMemoryBlock;
	begin
		// year of birth of the child whose mother we are looking for
		cohortChild := trunc (pRefChild^.yearBirth);
		offsetCohort := selectOneMother (randomGenerator, cohortChild, womanObj{%H-}, pRefChild^.typeOfKin);
		// we select a child from that mother born in year cohortChild in order to obtain the age at childbearing
		cohortChildInd := lookInChildrenRange (cohortChild, pRefChild^.typeOfKin);
		{selectOneMother may take the mother from a neighbouring year when the year asked
		 has no birth, and says so through offsetCohort. The child was then looked for in the
		 year asked, where that mother has none, and the age at childbearing came back undefined
		 at every redraw. The child is now looked for in the year the mother was taken from, as
		 LookingForMother does through updateInfoMother.}
		birthOrder := lookingForRefChild (	randomGenerator,
        									cohortChildInd + offsetCohort + gFirstCohortAncestorsChildren,
											womanObj.pChildrenList, pRefChild);
		// age at childbearing !
		result := trunc ( pRefChild^.ageMotherAtChildbirth );
		{lookingForRefChild returns 0 when the mother it was given has no child born that
		 year, and then leaves ageMotherAtChildbirth as it was, so the age above can be any
		 leftover value, zero included. It is used by the callers as an upper age in
		 calc_ageUnion, which assigns round (ageMax) to a variable of type agesSingle, and as
		 an index into ageChildren and into the histogram below, both of them on the fertile
		 ages. Rather than let an unusable value reach any of the three, the function reports
		 it and returns 0, which the callers read as 'no age at childbearing'.}
		if (birthOrder = 0) or (result < kMinAgeFert) or (result > kMaxAgeFert) then begin
			reportFailure (chk_kin_backforAgeChildbearing, [cohortChild, birthOrder, result]);
			result := 0;
		end else
			Inc (gAgeChildbearingBACKFOR [result]);
	end;
	
	function BACKFOR_MotherAgeUnion (randomGenerator: TRandomNumberGenerator; cohortMother, ageChildbearing: longint): longint;
	begin
		result := trunc (
			calc_ageUnion (
							randomGenerator,
                            kMinAgeUnion_women,
							ageChildbearing,
							getCohort_p(cohortMother)^.pCurrUnionInfo^.prop_cel_women,
							kNoSinglehood,
							false	{the union comes before the year of the birth}
						)
			);
	end;
	
	const kMaxTries = 10000;
		{Bounds for the alternate mother searches. kMaxTries above is the number of complete
		 fertility histories simulated for one age at childbearing and one age at union before
		 the search gives up on that pair. kMaxRetreatsBACKFOR is the number of one year moves
		 of the age at childbearing allowed before a fresh age at childbearing is drawn, twenty
		 being enough to cross the fertile ages from either end. kMaxPassesBACKFOR is the total
		 number of passes allowed for one reference child, so it holds two sweeps of the
		 fertile ages with a fresh draw between them. A pass costs at most kMaxTries complete
		 fertility histories, so the worst case before the run stops with a message is
		 kMaxPassesBACKFOR times kMaxTries histories for one reference child, which is slow but
		 is reached only when the population simulated cannot produce the combination asked
		 for. kMaxDrawsBACKFOR bounds the redrawing of an age at childbearing that came back
		 undefined, which costs nothing.}
		kMaxRetreatsBACKFOR = 20;
		kMaxPassesBACKFOR = 40;
		kMaxDrawsBACKFOR = 10;
		{The range of ages at childbearing CAMSIM 1993 accepts, which were written as the
		 literals 13 and 54 in its reshuffle test}
		kMinAgeChildbearingCAMSIM = 13;
		kMaxAgeChildbearingCAMSIM = 54;
	function CAMSIM_NumberChildren (randomGenerator: TRandomNumberGenerator; pRefChild: pRelativeType): longint;
	var
		cohortChild, cohortChildInd, indChild: longint;
		dummy, sum: double;
	begin
		result := 0;
		cohortChild := trunc (pRefChild^.yearBirth);
		cohortChildInd := lookInChildrenRange (cohortChild, pRefChild^.typeOfKin);
		if (CAMSIM_RangeBirthsNb [0, cohortChildInd] <= 0) then begin
			reportFailure (chk_kin_camsimParityIndexEmpty, [cohortChild, cohortChildInd, 0]);
			exit;
		end;
		dummy := randomGenerator.alea0;
		sum := 0;
		indChild := 0;
		repeat
			Inc (indChild);
			sum := sum + CAMSIM_RangeBirthsNb [indChild, cohortChildInd] / CAMSIM_RangeBirthsNb [0, cohortChildInd];
		until (sum >= dummy) or (indChild >= kMaxNbChildrenCalc);
		result := indChild;
	end;
	{the birth order of the birth drawn is returned as well (orderDrawn), so that
	 CAMSIM 1993 keeps the parity, the order and the age at childbearing of one birth of the pool}
	function CAMSIM_MotherAgeChildbearing (randomGenerator: TRandomNumberGenerator;
                                			pRefChild: pRelativeType;
                                            numChildrenSelected: longint;
											out orderDrawn: longint): longint;
	var
		indMother, womanInd, birthOrder, cohortChild, cohortChildInd: longint;
	begin
		result := 0;
		orderDrawn := 0;
		cohortChild := trunc (pRefChild^.yearBirth);
		cohortChildInd := lookInChildrenRange (cohortChild, pRefChild^.typeOfKin);
		{The parity asked for has to be one the index can answer. Cell 0 of the parity axis is
		 the total for the cohort and not a parity, so a parity of zero is refused as well as
		 one outside the axis. Without this test, an empty cell gave a draw on a count of zero:
		 the draw returns 0, the row was allocated but never filled, so the woman read was the
		 first woman of the array, who has no reason to have had a birth that year.
		 lookingForRefChild then found no child, left ageMotherAtChildbirth as it was, and the
		 function returned the age at childbearing of an unrelated mother.}
		if (numChildrenSelected < 1) or (numChildrenSelected > kMaxNbChildrenCalc) then begin
			reportFailure (chk_kin_camsimParityIndexEmpty, [cohortChild, cohortChildInd, numChildrenSelected]);
			exit;
		end;
		if (CAMSIM_RangeBirthsNb [numChildrenSelected, cohortChildInd] <= 0) then begin
			reportFailure (chk_kin_camsimParityIndexEmpty, [cohortChild, cohortChildInd, numChildrenSelected]);
			exit;
		end;
		{We randomly select a mother who had a birth in year cohortChild, in order to obtain an age at childbearing }
		indMother := trunc ( randomGenerator.alea ( 0, CAMSIM_RangeBirthsNb[numChildrenSelected, cohortChildInd] - 0.00000000001 ) );
		// we have one!
		womanInd := CAMSIM_RangeBirthsInfo[numChildrenSelected, cohortChildInd, indMother];
		// we select a child from that mother born in year cohortChild in order to obtain the age at childbearing
		birthOrder := lookingForRefChild (	randomGenerator,
        									cohortChildInd + gFirstCohortAncestorsChildren,
											getWomanFromBigArray (womanInd).pChildrenList, pRefChild);
		// age at childbearing !
		result := trunc ( pRefChild^.ageMotherAtChildbirth );
		{the same guard as BACKFOR_MotherAgeChildbearing: a child that was not found leaves
		 ageMotherAtChildbirth untouched, so the age can be any leftover value}
		if (birthOrder = 0) or (result < kMinAgeFert) or (result > kMaxAgeFert) then begin
			reportFailure (chk_kin_backforAgeChildbearing, [cohortChild, birthOrder, result]);
			result := 0;
		end else
			orderDrawn := birthOrder;
	end;
	
	function infoRefChildToMotherAndSibling (
                                randomGenerator: TRandomNumberGenerator;
								yearBirthRefChildInd: double;
								cohortWoman, nbChildren: longint;
								unionStates: TUnionsType;
								pChild: pInfoChildType;
								pRefChild: pRelativeType;
								var pMother: pRelativeType;
								out birthOrder: longint;
								liveOrderAccepted: longint
							): TPersonMemoryBlock;
	var
		womanObj: TPersonMemoryBlock;
		pCh: pInfoChildType;
		
	begin
		// Create mother object
		womanObj := TPersonMemoryBlock.Create(
        							randomGenerator,
									0, cohortWoman,
									nbChildren,
									unionStates,
									pChild,
									0,
									false); {false, so that a mother simulated here is not added to the parity table of her
		 									cohort, which describes the women of the pool}
		
		// update date of birth of mother based on refChild's info
		calcDateBirth (womanObj.yearBirth, yearBirthRefChildInd, pRefChild^.ageMotherAtChildbirth, 0);
		calcDateBirth (pMother^.yearBirth, yearBirthRefChildInd, pRefChild^.ageMotherAtChildbirth, 0);
		// update date of birth of siblings from date of birth of mother (will recopy the info to the refChild also!)
		pCh := womanObj.pChildrenList;
		gotoToFirstLiveBornChild(pCh);
		while pCh <> nil do begin
			calcDateBirth (pCh^.yearBirth, womanObj.yearBirth, 0, pCh^.ageMotherAtChildbirth);
			gotoToNextLiveBornChild(pCh);
		end;
		// we copy the information from that mother and update the birth order of the reference child
		pMother^.cohortDemReg := getCohort_p (womanObj.cohort)^.yearOfBirth.value;
		copyWomanPartnershipInfoToWomanAsRelative (womanObj.unionStates, pMother);
		birthOrder := copyRefChildOfOrder (womanObj.pChildrenList, liveOrderAccepted, pRefChild);
		calcDateBirth(pMother^.yearBirth, pRefChild^.yearBirth, pRefChild^.ageMotherAtChildbirth, 0);
		pMother^.cohort := trunc (pMother^.yearBirth);
		result := womanObj;
	end;
	
	function LookingForMother_CAMSIM_1987 (
                                randomGenerator: TRandomNumberGenerator;
								pRefChild: pRelativeType;
								var pMother: pRelativeType;
								var womanObj: TPersonMemoryBlock
								): longint;
	{First version of CAMSIM:
	We look for a mother with at least one child
	Then we randomly select one of the children as ego}
	var
		birthOrderSelected: longint;
		cohortWoman, ageUnionWoman, nbChildren, n: longint;
		unionStates: TUnionsType = nil;
		ageChildren: TabCompFertAge;
		pChild: pInfoChildType = nil;
		pCh: pInfoChildType;
		yearBirthRefChildInd: double;
		birthOrder: longint;
		nTries: longint = 0;
		motherFound: boolean = false;
		nPasses: longint = 0;
		liveOrderAccepted: longint;
	begin
		result := -1; {No child found}
		yearBirthRefChildInd := lookInChildrenRange (trunc (pRefChild^.yearBirth), pRefChild^.typeOfKin) + gFirstCohortAncestorsChildren;
		yearBirthRefChildInd := yearBirthRefChildInd +
					pRefChild^.yearBirth - trunc (pRefChild^.yearBirth);
		// We don't have the age at childbearing, so we assign a year of birth for the mother equal to the ego's one
		{BUG DECISION NEEDED, left as it stands on purpose. The line below gives the mother the
		 year of birth of her own child, so the call to getCohort_p (cohortWoman) inside the
		 loop simulates her whole reproductive life with the fertility, nuptiality and
		 mortality of her child's cohort, one generation too late. Her cohort is corrected
		 about forty lines below, after the simulation, from the age at childbearing that came
		 out of it, so the woman ends with the history of one cohort and the identity of
		 another. This is not an oversight of the original author: the comment above says that
		 the age at childbearing is not known at this point, which is true of CAMSIM 1987 as
		 described. Changing it would change what the algorithm is, so it is left as it stands,
		 deliberately, and this comment is the record of the decision.}
		cohortWoman := trunc (yearBirthRefChildInd);
		{Smith (1987): the routine that simulates the complete life history of a female is
		 "re-run as many times as necessary" until she has at least one child. The age at union was
		 drawn once, before the loop, and only the fertility was simulated again, which kept the
		 unconditional distribution of the age at union among the mothers found, too many late
		 ages. It is now drawn at every trial, inside the loop. The life history also includes her
		 death, as in CAMSIM, where a death age is drawn for every person: kDeathOfMotherPossible
		 instead of kNoDeathOfMother. With no death of her own, assignDestiny later drew one from
		 age 0, which could remove her union and her sex, and the run stopped with noMother.}
		while (not motherFound) do begin
		repeat
			FreeAndNil (unionStates);
			Inc (nTries);
			ageUnionWoman := BACKFOR_MotherAgeUnion (randomGenerator, cohortWoman, kMaxAgeUnion_women);
			unionStates := TUnionsType.Create(0, woman);
{$push}{$warn 5057 off}	{ageChildren is filled by calcCompleteFertilityWoman, which empties it for a new reproductive life}
			nbChildren := calcCompleteFertilityWoman (
							randomGenerator,
							getCohort_p (cohortWoman),
							kDeathOfMotherPossible,
							kDeathOfFatherPossible,
							ageUnionWoman,
							1,
							unionStates,
							ageChildren{%H-},
							pChild,
							unionStates.fecundLife,
							nil,
							gNilBlock
						);
{$pop}
		until (nbChildren > 0) or (nTries > kMaxTries);
		Inc (nPasses);
		if (nTries > kMaxTries) then begin
			nTries := 0;
			{The outer loop had no cap: it drew another age at union and started again without
			 limit, so a cohort in which no woman ever bears a child gave a run that never
			 ends. A pass costs up to kMaxTries complete fertility histories, so the cap is
			 reached only when the cohort cannot produce a mother at all.}
			if (nPasses >= kMaxPassesBACKFOR) then begin
				if reportFailure (chk_kin_backforNoMother,
						[trunc (pRefChild^.yearBirth), cohortWoman, nPasses]) then breakOnFailure;
				myHalt (['CAMSIM 1987: no woman of cohort ', cohortWoman, ' bore a child in ',
						nPasses, ' passes of ', kMaxTries, ' simulated reproductive lives']);
			end;
		end
		else
			motherFound := true;
		end;
		// looking for the refChild in the list of children to update her/his info
		birthOrderSelected := trunc (randomGenerator.alea (1, nbChildren + 0.9999999999999));
		liveOrderAccepted := birthOrderSelected;
		pCh := pChild;
		gotoToFirstLiveBornChild(pCh);
		while pCh <> nil do begin
			Dec (birthOrderSelected);
				if (birthOrderSelected = 0) then begin
					pRefChild^.ageMotherAtChildbirth := pCh^.ageMotherAtChildbirth;
					pRefChild^.ageFatherAtChildbirth := pCh^.ageFatherAtChildbirth;
					break;
				end;
			gotoToNextLiveBornChild(pCh);
		end;
		{The regime label of the mother (cohortDemReg) is taken from the cohort passed
		 here. It was the cohort of her reconstructed year of birth, whereas her history was
		 simulated with the regime of cohortWoman, her child's cohort (see the note above); with
		 rates that vary by cohort the label named a regime that did not produce the history. It
		 now names the one that did. Her year of birth is still set from the birth accepted.}
		womanObj := infoRefChildToMotherAndSibling (
								randomGenerator,
                                yearBirthRefChildInd,
								cohortWoman, nbChildren,
								unionStates,
								pChild,
								pRefChild,
								pMother,
								birthOrder,
								liveOrderAccepted
							);
		disposeChild (pChild);
		FreeAndNil (unionStates);
		result := birthOrder;
	end;
	{CAMSIM 1993 rewritten after Laslett (1988, annex), Smith and Oeppen
	 (1993) and the KINFERT paper description (paragraphs 3.34 and 3.35).

	 The target is drawn once: a parity P of the mother, a birth order k for the reference child
	 and the age a of the mother at that birth. P comes from CAMSIM_NumberChildren, which draws
	 from the births of the pool in the reference year by the completed parity of their mother,
	 so that each birth, and not each mother, has the same chance (the weighting the 1987 version
	 lacked). k and a then come together from one birth of the pool by a mother of parity P, in
	 CAMSIM_MotherAgeChildbearing: this is Laslett's table of births by age of mother, birth order
	 and completed family size, read from the pool instead of from a separate run of 500 women,
	 and already cross-sectional, since the pool is built from cohorts in proportion to the
	 births of the stable population (or to the actual births).

	 Women are then simulated, each with her own age at first union and her own death, until one
	 has exactly P live births (P is top-coded at kMaxNbChildrenCalc, as in the index) and her
	 birth of order k at age a. That birth is the reference child.

	 Smith and Oeppen describe the same target reached by rejection, without drawing P first:
	 a woman with at least one child is accepted with a probability proportionate to her number
	 of births, then one of her births is drawn with equal probability and accepted with a
	 probability that gives the age distribution of the stable population. Both give the
	 distribution of births by order and by age of mother of the stable population; the
	 tabulated form is kept because it is the one the DEMOCARE text describes.

	 What changed (the old function is in comment below):
	 - the woman must have the parity drawn. Any parity was accepted.
	 - the birth order is drawn once, with the parity and the age, from one birth of the
	   pool. It was drawn again at every trial, uniformly among the births of each candidate,
	   whatever her parity, so the order did not belong to the parity drawn.
	 - the age at first union is drawn at every trial, as a whole life history is simulated at
	   every trial in CAMSIM. With anyAgeAtUnion (CAMSIM_1993_ANY_AGE_UNION), an age at union
	   above a makes the trial fail like any other, and is counted as a trial. It sent the search
	   back to a new pass, counted against kMaxPassesBACKFOR, which stopped the run (noMother)
	   whenever a was young.
	 - the mother's death is simulated with her history (kDeathOfMotherPossible). It was left
	   undefined, and assignDestiny drew one from age 0 afterwards (see drawDeathOfMotherAfterHistory).
	 - when kMaxTries trials fail, a moves by one year, P and k held (the device of the note to
	   Table A1 of the annex); when the moves are spent, a new target (P, k, a) is drawn.
	 - the birth accepted is kept through the reconstruction (copyRefChildOfOrder).}
	function LookingForMother_CAMSIM_1993 (
                                randomGenerator: TRandomNumberGenerator;
								pRefChild: pRelativeType;
								var pMother: pRelativeType;
								var womanObj: TPersonMemoryBlock;
								anyAgeAtUnion: boolean = true { random drawing of an unbounded age at unionfor the woman (TRUE) or bounded by selected age at childbearing or ego (FALSE)}
								): longint;
	var
		parityTarget, orderTarget, ageTarget: longint;
		ageUnionWoman, cohortWoman, nbChildren: longint;
		unionStates: TUnionsType = nil;
		ageChildren: TabCompFertAge;
		pChild: pInfoChildType = nil;
		pCh: pInfoChildType;
		nTries: longint = 0;
		motherFound: boolean = FALSE;
		accepted: boolean;
		yearBirthRefChildInd: double;
		birthOrder: longint;
		nPasses, nRetreats, step: longint;

		{draws a target (P, k, a) that the tables can answer, or stops the run}
		procedure drawTarget;
		var
			nDraws: longint;
		begin
			nDraws := 0;
			repeat
				Inc (nDraws);
//   CAMSIM 1993 redraws the birth order (and
//   parity) at every trial
//   the birth order and the age at childbearing are drawn
//   together, once, from one birth of the pool; the order is no longer drawn for each candidate.
				parityTarget := CAMSIM_NumberChildren (randomGenerator, pRefChild);
				ageTarget := CAMSIM_MotherAgeChildbearing (randomGenerator, pRefChild, parityTarget, orderTarget);
			until ((ageTarget >= kMinAgeChildbearingCAMSIM) and (ageTarget <= kMaxAgeChildbearingCAMSIM)
					and (orderTarget >= 1))
				or (nDraws >= kMaxDrawsBACKFOR);
			if (ageTarget < kMinAgeChildbearingCAMSIM) or (ageTarget > kMaxAgeChildbearingCAMSIM) or (orderTarget < 1) then begin
				if reportFailure (chk_kin_backforAgeChildbearing,
						[trunc (pRefChild^.yearBirth), parityTarget, ageTarget]) then breakOnFailure;
				myHalt (['CAMSIM 1993: no usable target (parity, birth order, age at childbearing) for a reference child born in ',
						trunc (pRefChild^.yearBirth), ' after ', nDraws, ' draws']);
			end;
		end;

	begin
		result := -1; {No child found}
		yearBirthRefChildInd := lookInChildrenRange (trunc (pRefChild^.yearBirth), pRefChild^.typeOfKin) + gFirstCohortAncestorsChildren;
		yearBirthRefChildInd := yearBirthRefChildInd +
					pRefChild^.yearBirth - trunc (pRefChild^.yearBirth);
		drawTarget;
		nPasses := 0;
		nRetreats := 0;
		step := 0;
		while not motherFound do begin
			Inc (nPasses);
			{the cohort of the woman follows from the age at childbearing sought}
			cohortWoman := trunc (yearBirthRefChildInd - ageTarget - 0.5);
			nTries := 0;
			accepted := false;
			repeat
				FreeAndNil (unionStates);
				Inc (nTries);
				if (anyAgeAtUnion) then
					ageUnionWoman := BACKFOR_MotherAgeUnion (randomGenerator, cohortWoman, kMaxAgeUnion_women)
				else
					ageUnionWoman := BACKFOR_MotherAgeUnion (randomGenerator, cohortWoman, ageTarget);
				{a first union after the age sought: she cannot be the mother; a failed trial}
				if (ageUnionWoman > ageTarget) then
					continue;
				unionStates := TUnionsType.Create(0, woman);
{$push}{$warn 5057 off}	{ageChildren is filled by calcCompleteFertilityWoman, which empties it for a new reproductive life}
				nbChildren := calcCompleteFertilityWoman (
								randomGenerator,
								getCohort_p (cohortWoman),
								kDeathOfMotherPossible,
								kDeathOfFatherPossible,
								ageUnionWoman,
								1,
								unionStates,
								ageChildren{%H-},
								pChild,
								unionStates.fecundLife,
								nil,
								gNilBlock
							);
{$pop}
//   CAMSIM 1993 does not require the parity it drew
//   the woman is accepted only with the parity drawn (top-coded at
//   kMaxNbChildrenCalc) and her birth of the order drawn at the age drawn.
				accepted := (min (nbChildren, kMaxNbChildrenCalc) = parityTarget)
						and (orderTarget <= nbChildren)
						and (ageAtLiveBirthOfOrder (pChild, orderTarget) = ageTarget);
			until accepted or (nTries >= kMaxTries);
			InterlockedExchangeAdd (gBACKFOR_nTries, nTries);
			if accepted then
				motherFound := true
			else begin
				if reportFailure (chk_kin_womenFoundInBackfor, [gBACKFOR_women + 1, ageTarget, ageUnionWoman]) then breakOnFailure;
				{one year move of the age at childbearing, P and k held, bounded on both sides;
				 a new target once the moves are spent}
				Inc (nRetreats);
				if (nRetreats <= kMaxRetreatsBACKFOR) then begin
					if (step = 0) then begin
						if (ageTarget > 30) then step := -1 else step := 1;
					end;
					if (ageTarget + step < kMinAgeChildbearingCAMSIM)
						or (ageTarget + step > kMaxAgeChildbearingCAMSIM) then
						step := -step;
					if (ageTarget + step >= kMinAgeChildbearingCAMSIM)
						and (ageTarget + step <= kMaxAgeChildbearingCAMSIM) then
						ageTarget := ageTarget + step;
				end else begin
					reportFailure (chk_kin_backforAgeDrawnAgain,
							[trunc (pRefChild^.yearBirth), parityTarget, nPasses]);
					drawTarget;
					nRetreats := 0;
					step := 0;
				end;
				if (nPasses >= kMaxPassesBACKFOR) then begin
					if reportFailure (chk_kin_backforNoMother,
							[trunc (pRefChild^.yearBirth), parityTarget, nPasses]) then breakOnFailure;
					myHalt (['CAMSIM 1993: no mother found for a reference child born in ',
							trunc (pRefChild^.yearBirth), ' after ', nPasses, ' passes']);
				end;
			end;
		end;
		InterlockedIncrement (gBACKFOR_women);
		// update age at childbearing of mother for refChild
		pCh := pChild;
		gotoToFirstLiveBornChild(pCh);
		birthOrder := 0;
		while pCh <> nil do begin
			Inc (birthOrder);
			if (birthOrder = orderTarget) then begin
				pRefChild^.ageMotherAtChildbirth := pCh^.ageMotherAtChildbirth;
				pRefChild^.ageFatherAtChildbirth := pCh^.ageFatherAtChildbirth;
				break;
			end;
			gotoToNextLiveBornChild(pCh);
		end;
		
		womanObj := infoRefChildToMotherAndSibling (
								randomGenerator,
                                yearBirthRefChildInd,
								cohortWoman, nbChildren,
								unionStates,
								pChild,
								pRefChild,
								pMother,
								birthOrder,
								orderTarget
							);
		disposeChild (pChild);
		FreeAndNil (unionStates);
		result := birthOrder;
	end;
	
	function LookingForMother_RealBACKFOR (
                                randomGenerator: TRandomNumberGenerator;
								pRefChild: pRelativeType;
								var pMother: pRelativeType;
								var womanObj: TPersonMemoryBlock
								): longint;
	{Original version of Le Bras' BACKFOR: we select an age at childbearing by random drawing on the probability distribution of births by age of mothers,
	then we select an age at first union for the mother (inferior to the age at childbearing)
	and then an age at union of a men (that possibly will not be the father if there is a separation or widowhood followed by a second union).
	We simulate the life of women of these characteristics until we have one with a birth at the needed age at childbearing (this is the BACKFOR algorithm).
	Observe that age at childbearing and age at first union of the women do not change for each simulation, but the age at union of the man
	changes each time we apply the fertility model, as stated in Le Bras' description}
	var
		ageChildbearing, ageUnionWoman, cohortWoman, nbChildren, n: longint;
		unionStates: TUnionsType = nil;
		ageChildren: TabCompFertAge;
		pChild: pInfoChildType = nil;
		pCh: pInfoChildType;
		nTries: longint = 0;
		motherFound: boolean = FALSE;
		selectedChild: longint;
		yearBirthRefChildInd: double;
		birthOrder: longint;
		nDraws, nRetreats, nPasses, step, ageChildbearingDrawnAgain: longint;
		liveOrder, liveOrderAccepted: longint;
	begin
		result := -1; {No child found}
		yearBirthRefChildInd := lookInChildrenRange (trunc (pRefChild^.yearBirth), pRefChild^.typeOfKin) + gFirstCohortAncestorsChildren;
		yearBirthRefChildInd := yearBirthRefChildInd +
						pRefChild^.yearBirth - trunc (pRefChild^.yearBirth);
		{1. Select an age at childbearing}
		ageChildbearing := BACKFOR_MotherAgeChildbearing (randomGenerator, pRefChild);
		{An undefined age at childbearing is drawn again rather than carried into
		 calc_ageUnion, where a zero upper age is an assignment out of the range of
		 agesSingle, and into ageChildren, whose first axis is the fertile ages. If the pool
		 of mothers cannot give one at all, the run stops here with the reason: the alternative
		 would be to invent an age at childbearing, and the whole point of this algorithm is
		 that the age at childbearing is drawn rather than assumed.}
		nDraws := 0;
		while (ageChildbearing = 0) and (nDraws < kMaxDrawsBACKFOR) do begin
			Inc (nDraws);
			ageChildbearing := BACKFOR_MotherAgeChildbearing (randomGenerator, pRefChild);
		end;
		if (ageChildbearing < kMinAgeFert) or (ageChildbearing > kMaxAgeFert) then begin
			if reportFailure (chk_kin_backforNoMother,
					[trunc (pRefChild^.yearBirth), nDraws, ageChildbearing]) then breakOnFailure;
			myHalt (['BACKFOR: no age at childbearing could be drawn for a reference child born in ',
					trunc (pRefChild^.yearBirth), ' after ', nDraws, ' draws']);
		end;
		{the direction of the one year move, decided on the first move and reversed at a bound}
		step := 0;
		nRetreats := 0;
		nPasses := 0;
		repeat
			Inc (nPasses);
			{2. Next, randomly select an age at union for the woman, lower or equal age at childbearing}
			cohortWoman := trunc (yearBirthRefChildInd - ageChildbearing - 0.5);
			ageUnionWoman := BACKFOR_MotherAgeUnion (randomGenerator, cohortWoman, ageChildbearing);
			pMother^.cohort := cohortWoman;
		
			{3. We now simulate the reproductive life of a woman with these two characteristics until we have one with a birth at age ageChildbearing}
			repeat
				FreeAndNil (unionStates);
				Inc (nTries);
				unionStates := TUnionsType.Create (0, woman);
{$push}{$warn 5057 off}	{ageChildren is filled by calcCompleteFertilityWoman, which empties it for a new reproductive life}
				nbChildren := calcCompleteFertilityWoman (
								randomGenerator,
								getCohort_p (cohortWoman),
								kNoDeathOfMother,
								kDeathOfFatherPossible,
								ageUnionWoman,
								1,
								unionStates,
								ageChildren{%H-},
								pChild,
								unionStates.fecundLife,
								nil,
								gNilBlock
							);
{$pop}
			until (ageChildren [ageChildbearing, 0] > 0) or (nTries > kMaxTries);
			InterlockedExchangeAdd (gBACKFOR_nTries, nTries);
			if nTries > kMaxTries then begin
				nTries := 0;
				if reportFailure (chk_kin_womenFoundInBackfor, [gBACKFOR_women + 1, ageChildbearing, ageUnionWoman]) then breakOnFailure;
				{The move of one year, bounded on both sides. The direction is the one the
				 original code used, downwards from above 30 and upwards otherwise, but it is
				 reversed when the bound is reached instead of walking out of the fertile ages,
				 which was an index out of range in the condition above and in the histogram
				 below.}
				Inc (nRetreats);
				if (nRetreats <= kMaxRetreatsBACKFOR) then begin
					if (step = 0) then begin
						if (ageChildbearing > 30) then step := -1 else step := 1;
					end;
					if (ageChildbearing + step < kMinAgeFert) or (ageChildbearing + step > kMaxAgeFert) then
						step := -step;
					if (ageChildbearing + step >= kMinAgeFert) and (ageChildbearing + step <= kMaxAgeFert) then
						ageChildbearing := ageChildbearing + step;
				end else begin
					{The moves are spent. A fresh age at childbearing is drawn from the
					 distribution of births by age of mother, and the search starts again from
					 there. Nothing is displaced by this: the new age is a draw from the same
					 distribution as the first one, and cohortWoman is recomputed from it at the
					 top of the next pass, so the woman is always simulated with the rates of
					 the cohort her age at childbearing implies. The alternative, keeping the
					 woman already simulated and moving the age at childbearing to one at which
					 she did give birth, would displace both the distribution of ages at
					 childbearing and her year of birth away from the cohort she was simulated
					 with.}
					ageChildbearingDrawnAgain := BACKFOR_MotherAgeChildbearing (randomGenerator, pRefChild);
					if (ageChildbearingDrawnAgain >= kMinAgeFert) and (ageChildbearingDrawnAgain <= kMaxAgeFert) then begin
						reportFailure (chk_kin_backforAgeDrawnAgain,
								[ageChildbearing, ageChildbearingDrawnAgain, nPasses]);
						ageChildbearing := ageChildbearingDrawnAgain;
					end;
					{whether the new draw was usable or not, the moves start again from here}
					nRetreats := 0;
					step := 0;
				end;
				if (not motherFound) and (nPasses >= kMaxPassesBACKFOR) then begin
					if reportFailure (chk_kin_backforNoMother,
							[gBACKFOR_women + 1, ageChildbearing, ageUnionWoman]) then breakOnFailure;
					myHalt (['BACKFOR: no mother found for a reference child born in ',
							trunc (pRefChild^.yearBirth), ' after ', nPasses, ' passes']);
				end;
			end else
				motherFound := true;
		until motherFound;
Inc (gAgeChildbearingBACKFOR_post [ageChildbearing]);
		
		InterlockedIncrement (gBACKFOR_women);
		// looking for the refChild in the list of children to update her/his info
		{The loop above is now left only with a woman who has a birth at this age, so the count
		 below is positive. It is tested all the same: a draw on an empty count returns zero,
		 the search through the children list then finds nothing, and the reference child
		 silently keeps the age at childbearing of another mother.}
		if (ageChildren [ageChildbearing, 0] <= 0) then begin
			if reportFailure (chk_kin_backforNoMother,
					[gBACKFOR_women, ageChildbearing, ageUnionWoman]) then breakOnFailure;
			myHalt (['BACKFOR: the mother kept has no birth at age ', ageChildbearing]);
		end;
		{The live order of the birth chosen is kept (liveOrderAccepted) and given to
		 infoRefChildToMotherAndSibling, which used to look again for a child born in the
		 reference year and could take another one. The mother's death is drawn here,
		 conditional on her history (drawDeathOfMotherAfterHistory): Le Bras simulates her
		 fertility without her mortality, which is kept, and her age at death was left undefined.}
		selectedChild := trunc ( randomGenerator.alea (0, ageChildren [ageChildbearing, 0] - 0.00000000001) );
		liveOrderAccepted := 0;
		liveOrder := 0;
		pCh := pChild;
		gotoToFirstLiveBornChild(pCh);
		while pCh <> nil do begin
			Inc (liveOrder);
			if (trunc (pCh^.ageMotherAtChildbirth) = ageChildbearing) then begin
				if (selectedChild = 0) then begin
					pRefChild^.ageMotherAtChildbirth := pCh^.ageMotherAtChildbirth;
					pRefChild^.ageFatherAtChildbirth := pCh^.ageFatherAtChildbirth;
					liveOrderAccepted := liveOrder;
					break;
				end;
				Dec (selectedChild);
			end;
			gotoToNextLiveBornChild(pCh);
		end;
		drawDeathOfMotherAfterHistory (randomGenerator, unionStates, pChild,
				getCohort_p (cohortWoman)^.mortalityInfo.survival_women);
		
		womanObj := infoRefChildToMotherAndSibling (
								randomGenerator,
                                yearBirthRefChildInd,
								cohortWoman, nbChildren,
								unionStates,
								pChild,
								pRefChild,
								pMother,
								birthOrder,
								liveOrderAccepted
							);
		disposeChild (pChild);
		FreeAndNil (unionStates);
		result := birthOrder;
	end;
	
	function LookingForMotherBACKFOR (
                                randomGenerator: TRandomNumberGenerator;
								var pRefChild: pRelativeType;
								var pMother: pRelativeType;
								out womanObj: TPersonMemoryBlock): longint; {We return the birth order of pRefChild}
	{Adaptation of Le Bras' version of the algorithm:
	we choose from a set of mothers who had a son in the birth year of the pRefChild
	(which is similar to randomly selecting an age at childbearing)
	but we also randomly select an age at union for the mother instead of having it as a result as is the case in our version of the algorithm
	The difference from the algorithm we prefer is that age at union of mother
	will be 'correct' in a sense (closer to overall population values) but incorrect for ego,
	who have a higher probability of having a mother with higher fertility, so with an age at union younger than average.
	Note that in Le Bras' original algorithm, other parameters are age of union of father as well as having for him an age of death higher than age at fatherhood,
	but they are integrated here, as if the potential father dies too young, then we would not have a birth to begin with}
	var
		{birthOrder and grow are gone with the code that used them: birthOrder held a result
		 that was never read, and grow was the direction of the one way sweep}
		indMother, numMother: longint;
		cohortChild, cohortChildInd: longint;
		ageChildbearing: longint;
		ageUnionWoman, ageUnionWomanTemp, ageUnionWomanInd: longint;
		nDraws: longint;
		function nearestAgeAtUnionHeld (ageAsked, ageChildbearingNow: longint; out ageUsed: longint): longint;
		{The number of mothers the index holds for this cohort at the age at union nearest
		 ageAsked, looking on both sides and staying between kMinAgeUnion_women and the age at
		 childbearing, or 0 if the whole row is empty.
		 The original walked in one direction only. Both of its loops carried the same pair of
		 bounds, and the second started from the value the first had left, so the bound that
		 stopped the first loop blocked the second at its own first test and it never ran a
		 single iteration. Reversing the direction therefore never happened, and half the row
		 was never examined. The bride search had the same defect, in
		 selectBrideByGroomCohortAndAgeAtUnion.}
		var
			d, a: longint;
		begin
			result := 0;
			ageUsed := ageAsked;
			for d := 0 to kMaxAgeFert - kMinAgeFert do begin
				a := ageAsked - d;
				if (a >= kMinAgeUnion_women) and (a <= ageChildbearingNow) then begin
					result := RangeBirthsBACKFORNb [cohortChildInd, a - kMinAgeUnion_women];
					if (result > 0) then begin
						ageUsed := a;
						exit;
					end;
				end;
				a := ageAsked + d;
				if (a >= kMinAgeUnion_women) and (a <= ageChildbearingNow) then begin
					result := RangeBirthsBACKFORNb [cohortChildInd, a - kMinAgeUnion_women];
					if (result > 0) then begin
						ageUsed := a;
						exit;
					end;
				end;
			end;
			result := 0;
		end;
	begin
		{1. Select an age at childbearing}
		ageChildbearing := BACKFOR_MotherAgeChildbearing (randomGenerator, pRefChild);
		{an age at childbearing that came back undefined is drawn again, rather than being used
		 as the upper age in calc_ageUnion, where a zero upper age is an assignment outside the
		 range of agesSingle, and as an index into the index row below}
		nDraws := 0;
		while (ageChildbearing = 0) and (nDraws < kMaxDrawsBACKFOR) do begin
			Inc (nDraws);
			ageChildbearing := BACKFOR_MotherAgeChildbearing (randomGenerator, pRefChild);
		end;
		if (ageChildbearing < kMinAgeFert) or (ageChildbearing > kMaxAgeFert) then begin
			if reportFailure (chk_kin_backforAgeChildbearing,
					[trunc (pRefChild^.yearBirth), nDraws, ageChildbearing]) then breakOnFailure;
			myHalt (['BACKFOR_MIXED: no age at childbearing could be drawn for a reference child born in ',
					trunc (pRefChild^.yearBirth), ' after ', nDraws, ' draws']);
		end;
		{3. No we look for a suitable mother, based on the previous age at union, in the set of mother who had a child
		at age ageChildbearing the year cohortChild}
		cohortChild := trunc (pRefChild^.yearBirth);
		cohortChildInd := lookInChildrenRange (cohortChild, pRefChild^.typeOfKin);
		{2. An age at union for the woman, not above the age at childbearing, and then the
		 nearest age at union the index can actually answer for this cohort. The sweep covers
		 every age from kMinAgeUnion_women to the age at childbearing, so when it finds nothing
		 the row is empty and drawing another age at union cannot help: what can help is a
		 larger age at childbearing, which widens the range of ages at union allowed, so that is
		 what is drawn again.}
		numMother := 0;
		nDraws := 0;
		while (numMother = 0) and (nDraws < kMaxDrawsBACKFOR) do begin
			Inc (nDraws);
			ageUnionWoman := BACKFOR_MotherAgeUnion (randomGenerator,
								trunc (pRefChild^.yearBirth - ageChildbearing - 0.5),
								ageChildbearing);
			numMother := nearestAgeAtUnionHeld (ageUnionWoman, ageChildbearing, ageUnionWomanTemp);
			if (numMother > 0) then begin
				ageUnionWomanInd := ageUnionWomanTemp - kMinAgeUnion_women;
				if (ageUnionWomanTemp <> ageUnionWoman) then
					reportFailure (chk_kin_motherFoundBACKFOR,
							[cohortChild, ageUnionWoman, ageUnionWomanTemp]);
			end else begin
				ageChildbearing := BACKFOR_MotherAgeChildbearing (randomGenerator, pRefChild);
				if (ageChildbearing < kMinAgeFert) or (ageChildbearing > kMaxAgeFert) then
					ageChildbearing := kMaxAgeFert;
			end;
		end;
		{This was the line that made the algorithm unusable. The comment said that the mother
		 found in the previous step would be used, but that mother was a local variable inside
		 BACKFOR_MotherAgeChildbearing and was gone when it returned, so womanObj was never
		 assigned on this path. It is an out parameter of a class type, which the compiler does
		 not clear, and the caller's own variable has no initial value either, so the call to
		 updateInfoMother below dereferenced whatever the stack held, as did two further uses of
		 womanObj in ancestorsAndTheirOffspring.
		 There is nothing to fall back on here: the whole point of the algorithm is to take the
		 mother from the set of mothers indexed by cohort and age at union, and the sweep above
		 has already looked at every age at union the index could answer. So the run stops with
		 the reason. If this is reached, the index was not built: it is filled only when
		 gBACKFOR_mode was already set while initMotherhood ran, which applyMotherAlgorithm now
		 settles before anything is allocated.}
		if (numMother = 0) then begin
			if reportFailure (chk_kin_backforNoMother,
					[cohortChild, ageChildbearing, ageUnionWoman]) then breakOnFailure;
			myHalt (['BACKFOR_MIXED: the set of mothers holds no birth in year ', cohortChild,
					' at any age at union up to ', ageChildbearing]);
		end;
		indMother := trunc ( randomGenerator.alea ( 0, RangeBirthsBACKFORNb[cohortChildInd, ageUnionWomanInd] - 0.00000000001 ) );
		// we have one!
		womanObj := getWomanFromBigArray (RangeBirthsBACKFORInfo[cohortChildInd, ageUnionWomanInd, indMother]);
		{The call to lookingForRefChild that stood here has been dropped. Its result was
		 assigned to birthOrder and never read, because updateInfoMother below returns its own,
		 and it repeated the same search of the same children list with the same arguments, so
		 it walked that list twice for every reference child.}
		// we copy the information from that mother and determine the birth order of the reference child
		{The index has one entry per birth, filed under the age at union of the union
		 that produced it. updateInfoMother then took any child of that year, possibly of another
		 union, whose age at union is not the one matched. What updateInfoMother does is done here,
		 with the child taken among the births of that year in a union of that age.}
		pMother^.cohortDemReg := getCohort_p (womanObj.cohort)^.yearOfBirth.value;
		copyWomanPartnershipInfoToWomanAsRelative (womanObj.unionStates, pMother);
		result := lookingForRefChildOfUnionAge (randomGenerator, cohortChildInd + gFirstCohortAncestorsChildren,
				womanObj, ageUnionWomanInd + kMinAgeUnion_women, pRefChild);
		calcDateBirth(pMother^.yearBirth, pRefChild^.yearBirth, pRefChild^.ageMotherAtChildbirth, 0);
		pMother^.cohort := trunc (pMother^.yearBirth);
	end; {LookingForMotherBACKFOR}
	
	function tailOfRelativeList (pRelative: pRelativeType): pRelativeType;
	// last relative of the linked list
	begin
		while (pRelative^.nextRelative <> nil) do begin
			pRelative := pRelative^.nextRelative;
		end;
		result := pRelative;
	end;
	
{offspring of a female in lineage 'kinType' and whose children will have the degree 'kinTypeChild'}
{we also introduce by union the husband into ego's kinship}
	function calcStateWoman (randomGenerator: TRandomNumberGenerator;
                            kinType, kinTypeChild: KinTypes;
							pEgo: pRelativeType;
							var pLastRelative: pRelativeType; var nbTotRelatives: longint): boolean;
		var
			pWoman, pPartnerMan: pRelativeType;
			cohortMen: longint;
			pDemReg: pStructDemographicRegimeSettings;
			ageWoman, indUnion: longint;
			unionStates: TUnionsType = nil;
			ageChildren: TabCompFertAge;
			pChildrenList: pInfoChildType = nil;
			nbChildren: longint;
			arrayPartners: ArrayOfPersonMemoryBlock;
	begin
{$IFDEF VerboseProfiler} timeProfile_start_proc('calcStateWoman'); {$ENDIF}
		calcStateWoman := FALSE;
		pWoman := LookingForRelative(pEgo, kinType, woman);
		if (pWoman <> nil) then begin
			if (pWoman^.descendanceSimulated) then
                           exit;
			pWoman^.descendanceSimulated := true;
			pDemReg := getCohort_p(pWoman^.cohort);
			if (pWoman^.nUnions > 0) then
			// that women entered at least one union so we reconstruct her partnership and fertile life cycle 
			begin
				unionStates := TUnionsType.Create(pWoman^.indNumber, woman);
				unionStates.Unions [0].ages[le_union, woman] := getAgeUnion (pWoman, 1);
				unionStates.Unions [0].ages[le_death, woman] := pWoman^.ageDeath;
				if (unionStates.Unions [0].ages[le_union, woman] < kMaxAgeSingle_women) and (unionStates.Unions [0].ages[le_death, woman] >= unionStates.Unions [0].ages[le_union, woman]) then
				begin
					// characteristics of male partners will be determined when reconstructing this woman life
					unionStates.Unions [0].ages[le_union, man] := kNotDefined;
					unionStates.Unions [0].ages[le_death, man] := kNotDefined;
					
					{we reconstruct the woman's reproductive life, including her various unions}
{$push}{$warn 5057 off}	{ageChildren is filled by calcCompleteFertilityWoman, which empties it for a new reproductive life}
					nbChildren := calcCompleteFertilityWoman(
													randomGenerator,
													pDemReg,
													kDeathOfMotherPossible,
													kDeathOfFatherPossible,
													getAgeUnion (pWoman, 1),
													1,
													unionStates,
													ageChildren{%H-},
													pChildrenList,
													unionStates.fecundLife,
													nil,
													arrayPartners, // not implemented at the moment
													true, // idem
													kNewReproductiveLife,
													false,
													pWoman^.yearBirth);
{$pop}

					if (pWoman^.typeOfKin = kt_ego) and (pWoman^.ageDeath >= 50) then
					begin
						{reached from every worker thread: a plain Inc loses increments}
						InterlockedIncrement (gChildren [inCohortSet (pWoman^.cohort, gCohortSet), 50]);
						InterlockedIncrement (gChildren [inCohortSet (pWoman^.cohort, gCohortSet), nbChildren]);
					end;
					
					copyWomanPartnershipInfoToWomanAsRelative (unionStates, pWoman);
					{we bring this woman's partners into the kinship}
					for indUnion := 1 to unionStates.nbUnions do begin
						pLastRelative := newRelative(pLastRelative, pWoman, nbTotRelatives, kt_partner);
						pPartnerMan := pLastRelative;
						// we compute date of birth of pLastRelative (who is a man) based on info of the woman and their respective age at union
						calcDateBirth (pPartnerMan^.yearBirth, pWoman^.yearBirth,
									unionStates.Unions [indUnion - 1].ages[le_union, man],
									unionStates.Unions [indUnion - 1].ages[le_union, woman]);
						cohortMen := trunc (pPartnerMan^.yearBirth);
						pDemReg := getCohort_p (cohortMen);
						with pPartnerMan^ do
						begin
							gender := man;
							ageAtBirthOfEgo := calcAgeAtBirthOfEgo (pEgo, pPartnerMan);
							cohort := cohortMen;
							cohortDemReg := pDemReg^.yearOfBirth.value;
							// note that we don't have the full partnership history of these male partners,
							// only the part of their life they spent with this woman
							copyWomanPartnershipInfoToManAsRelative (unionStates, indUnion, pPartnerMan);
						end;
						addLastPartner (pWoman, pPartnerMan);
						addLastPartner (pPartnerMan, pWoman);
					end;
					unionStates.checkMe (pWoman);
					{and now the children of these couples}
					{as we introduce them all into ego's kinship, we set the birth order to 0}
					{observe that we will need to identify the biological father for each one of the children}
					calcSiblings(randomGenerator, kinTypeChild, 0, pChildrenList, pEgo, nil, pWoman, nil, pLastRelative, nbTotRelatives);
				end;
			end;
			disposeChild ( pChildrenList );
			FreeAndNil (unionStates);
			calcStateWoman := true;
		end; // if (pWoman <> nil)
{$IFDEF VerboseProfiler} timeProfile_end_proc('calcStateWoman'); {$ENDIF}
	end; {calcStateWoman}
	function AnotherUnionPossible (unionAgeDur: UnionAgeDurationsType): boolean;
	var
		durationUnionWoman, durationUnionMan, ageEndUnion: double;
	begin
		result := false;
		if unionAgeDur.ages[le_endUnion, man] > 0 then begin
			ageEndUnion := unionAgeDur.ages[le_endUnion, man];
			result := true;
		end
		else begin
			durationUnionWoman := unionAgeDur.ages[le_death, woman] - unionAgeDur.ages[le_union, woman];
			durationUnionMan := unionAgeDur.ages[le_death, man] - unionAgeDur.ages[le_union, man];
			ageEndUnion := unionAgeDur.ages[le_union, man] + durationUnionWoman;
			result := durationUnionMan > durationUnionWoman; // whether the woman died before
		end;
	end;
	
	function getNumUnionMan (bride: TPersonMemoryBlock; ageUnionWomanSelected: double): longint;
	// get the woman's partner order from an age at union
	var
		indUnion: longint;
	begin
		result := 0;
		for indUnion := 1 to bride.unionStates.nbUnions do begin
			if ageUnionWomanSelected = bride.unionStates.Unions [indUnion - 1].ages[le_union, woman] then begin
				result := indUnion;
				exit;
			end;
		end;
		if reportFailure (chk_kin_foundPartnershipNumberAge, [ageUnionWomanSelected]) then breakOnFailure;
	end;
	
	procedure calcAgeChildrenTable (pChildrenList: pInfoChildType; out ageChildren: TabCompFertAge);
	var
		age: FecundAges;
		indChild: DistribChildrenCalc;
		pChild: pInfoChildType;
		order: longint;
	begin
		for age := kMinAgeFert to kMaxAgeFert do
			for indChild := 0 to kMaxNbChildrenCalc do
				ageChildren[age, indChild] := 0;
		pChild := pChildrenList;
		gotoToFirstLiveBornChild (pChild);
		while pChild <> nil do begin
			age := trunc (pChild^.ageMotherAtChildbirth);
			order := min (kMaxNbChildrenCalc, pChild^.birthOrder);
			ageChildren[age, order] := ageChildren[age, order] + 1;
			gotoToNextLiveBornChild (pChild);
		end;
	end;
	procedure writeRelConsole (pRelative: pRelativeType);
	var
		egoId: longint = 0;
	begin
		if pRelative = nil then begin
			if reportFailure (chk_kin_relativeNIL, []) then breakOnFailure;
			exit;
		end;
		if pRelative^.kinOf^.typeOfKin = kt_ego then
			egoId := pRelative^.kinOf^.indNumber;
		if reportFailure (chk_kin_relativeNumber, [pRelative^.indNumber, ' of sex ', str_gender[pRelative^.gender]]) then breakOnFailure;
		if egoId = 0 then
			memoWriteLn([', relative of a partner'])
		else
			memoWriteLn([', ego number ', egoId]);
	end;
	
	procedure addGroomForComputing2WaysTableOfUnion (pGroom: pRelativeType);
	var
		pBride: pRelativeType;
		ageUnionMan, ageUnionWoman, cohortMan, cohortManInd: longint;
		indUnionWoman: longint;
		state: array of double;
	begin {addGroomForComputing2WaysTableOfUnion}
		if (pGroom^.nUnions = 0) then exit;
		pBride := getPartner (pGroom, 1);
		ageUnionMan := trunc (getAgeUnion (pGroom, 1));
		for indUnionWoman := 1 to pBride^.nUnions do begin
			if getPartner (pBride, indUnionWoman) = pGroom then break;
		end;
		if getPartner (pBride, indUnionWoman) <> pGroom then begin
			if reportFailure (chk_kin_groomBrideMismatch, []) then breakOnFailure;
			writeRelConsole (pGroom);
			writeRelConsole (pBride);
			exit;
		end;
		ageUnionWoman := trunc (getAgeUnion (pBride, indUnionWoman));
		cohortMan := pGroom^.cohort;
if (ageUnionMan-kMinAgeUnion_men < kNotDefined) or (ageUnionMan-kMinAgeUnion_men >= length(gMen_Women[0])) then begin
	if reportFailure (chk_kin_valueAgeUnionManGMenWomen, [ageUnionMan]) then breakOnFailure;
	writeRelConsole (pGroom);
	exit;
end;
if (ageUnionWoman-kMinAgeUnion_women < kNotDefined) or (ageUnionWoman-kMinAgeUnion_women >= length(gMen_Women[0, 0])) then begin
	if reportFailure (chk_kin_valueAgeUnionWomanGMenWomen, [ageUnionWoman]) then breakOnFailure;
	writeRelConsole (pBride);
	exit;
end;
		ageUnionMan := max(kMinAgeUnion_men, ageUnionMan);
		ageUnionWoman := max(kMinAgeUnion_women, ageUnionWoman);
		cohortManInd := lookInGroomsRange (cohortMan, pGroom^.typeOfKin);
		InterlockedIncrement (gMen_Women[cohortManInd, ageUnionMan-kMinAgeUnion_men, ageUnionWoman-kMinAgeUnion_women]);
	end; {addGroomForComputing2WaysTableOfUnion}
	procedure computeMenWomen2WaysTable;
	var
		pDemReg: pStructDemographicRegimeSettings;
		ageUnionMan, ageUnionWoman, cohortMan: longint;
		tot: double;
	begin
		for cohortMan := gFirstCohortGrooms to gLastCohortGrooms do begin
			pDemReg := getCohort_p (cohortMan);
			if pDemReg^.nuptialityInfo.nupt_men_women_init then begin
				for ageUnionWoman := kMinAgeUnion to kMaxAgeUnion do begin
					for ageUnionMan := kMinAgeUnion to kMaxAgeUnion do begin
						pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, normal, ageUnionWoman] := 0;
						pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, aggregated, ageUnionWoman] := 0;
					end;
				end;
				pDemReg^.nuptialityInfo.nupt_men_women_init := false;
			end;
			for ageUnionWoman := kMinAgeUnion_women to kMaxAgeUnion_women do begin
				for ageUnionMan := kMinAgeUnion_men to kMaxAgeUnion_men do begin
					pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, normal, ageUnionWoman] := 
						pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, normal, ageUnionWoman] +
						gMen_Women[cohortMan-gFirstCohortGrooms, ageUnionMan-kMinAgeUnion_men, ageUnionWoman-kMinAgeUnion_women];
				end;
			end;
		end;
		for cohortMan := gFirstCohortGrooms to gLastCohortGrooms do begin
			pDemReg := getCohort_p (cohortMan);
			if not pDemReg^.nuptialityInfo.nupt_men_women_init then begin
				for ageUnionMan := kMinAgeUnion_men to kMaxAgeUnion_men do begin
					tot := 0;
					for ageUnionWoman := kMinAgeUnion_women to kMaxAgeUnion_women do begin
						tot := tot + pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, normal, ageUnionWoman];
					end;
					for ageUnionWoman := kMinAgeUnion_women to kMaxAgeUnion_women do begin
						if (tot > 0) then begin
							pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, normal, ageUnionWoman] :=
								pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, normal, ageUnionWoman] / tot;
						end else begin
							pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, normal, ageUnionWoman] := 0;
						end;
					end;
					pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, aggregated, kMinAgeUnion_women] :=
						pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, normal, kMinAgeUnion_women];
					for ageUnionWoman := kMinAgeUnion_women + 1 to kMaxAgeUnion_women do begin
						pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, aggregated, ageUnionWoman] :=
							pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, normal, ageUnionWoman] +
							pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, aggregated, ageUnionWoman - 1];
					end;
					for ageUnionWoman := kMaxAgeUnion_women to kMaxAgeUnion do
						pDemReg^.nuptialityInfo.union_men_women[ageUnionMan, aggregated, ageUnionWoman] := 1.0;
				end;
				pDemReg^.nuptialityInfo.nupt_men_women_init := true;
			end;
		end;
	end;
	
// Incorrect way of doing it: we use a two-way table of men age at union BY women age at union
// that is totally independent from the reverse one for women
	procedure selectBrideByHerAgeAtUnion (	randomGenerator: TRandomNumberGenerator;
                            				pMan: pRelativeType;
											var manUnionInfo: UnionAgeDurationsType;
											var pLastRelative: pRelativeType;
											out ageUnionWomanSelected: double;
											out womanInd: longint;
											var nbTotRelatives: longint);
	var
		dummy: double;
		pDemReg: pStructDemographicRegimeSettings;
	begin
		pDemReg := getCohort_p (pMan^.cohort);
	{Age at union of the woman}
		dummy := randomGenerator.alea0;
		manUnionInfo.ages[le_union, woman] := kMinAgeUnion;
		while dummy > pDemReg^.pCurrUnionInfo^.union_men_women[
											trunc (manUnionInfo.ages[le_union, man]),
											aggregated,
											trunc (manUnionInfo.ages[le_union, woman])]
		do
			manUnionInfo.ages[le_union, woman] := manUnionInfo.ages[le_union, woman] + 1;
		manUnionInfo.ages[le_union, woman] := max (kMinAgeUnion, manUnionInfo.ages[le_union, woman] + randomGenerator.alea(0.0, 0.99999999) - 0.5);
	{we're introducing this woman into pEgo's kinship}				
		pLastRelative := newRelative(pLastRelative, pMan, nbTotRelatives, kt_partner);
		// we compute her date of birth based on info of the man and their respective ages at union
		calcDateBirth (pLastRelative^.yearBirth, pMan^.yearBirth,
					manUnionInfo.ages[le_union, woman],
					manUnionInfo.ages[le_union, man]);
		pLastRelative^.cohort := trunc (pLastRelative^.yearBirth);
		{Looking in a random way for a woman who fits the 2 criteria: woman's birth cohort and union at the correct age}
		// the age at union for the woman can be slightly different than the one we looked for,
		// especially if the value is very low or very high (hopefully it will not choke with a previous partnership)
		womanInd := lookingForABrideByAgeAndCohort (randomGenerator, pLastRelative^.cohort, trunc(manUnionInfo.ages[le_union, woman]), ageUnionWomanSelected
					, pMan^.typeOfKin
					);
	end;
	// better way of doing it: everything is based 'in fine' on the two-way table of age at union of women BY age at union of men
	// as we use the man age at union to select a bride from a table of unions which took place a year equal to
	// man date of birth plus age at union
	procedure selectBrideByGroomAgeAtUnion (randomGenerator: TRandomNumberGenerator;
                                            pMan: pRelativeType;
											var manUnionInfo: UnionAgeDurationsType;
											var pLastRelative: pRelativeType;
											var ageUnionWomanSelected: double;
											var womanInd: longint;
											var nbTotRelatives: longint);
	var
		yearUnion, yearUnionInd, yearUnionTemp: longint;
		ageUnion, ageUnionInd: longint;
		nUnions, indUnion: longint;
		grow: boolean;
	begin
		yearUnion := yearIntFromDatePlusAge (pMan^.yearBirth, manUnionInfo.ages[le_union, man]);
		yearUnionInd := lookInYearsUnionRange (yearUnion);
		ageUnion := trunc (manUnionInfo.ages[le_union, man]);
		ageUnionInd := ageUnion - kMinAgeUnion_men;
		{an age outside the axis of the index is looked up at the nearest age, with a signal}
		checkFalse (chk_kin_groomIndexAgeClamped, (ageUnionInd < 0) or (ageUnionInd > high (g_RangeYearUnionsNb [yearUnionInd])),
				['selectBrideByGroomAgeAtUnion: man born ', pMan^.cohort, ' aged ', ageUnion]);
		ageUnionInd := min (high (g_RangeYearUnionsNb [yearUnionInd]), max (0, ageUnionInd));
		nUnions := g_RangeYearUnionsNb[yearUnionInd, ageUnionInd];
		grow := ( yearUnionInd < (length (g_RangeYearUnionsNb) / 2) ) and ( ageUnion < 40 );
		yearUnionTemp := yearUnionInd;
		if nUnions = 0 then
			{reached from every worker thread: a plain Inc loses increments}
			InterlockedIncrement (g_RangeYearUnionsNotFound [yearUnionInd, ageUnionInd]);
		{Each step is tested before it is taken. The two loops tested the year they stood on
		 and then moved, so the upward sweep could step one year past the end of the array. A year
		 found by the second sweep was not kept, so the draw below read the empty cell it started
		 from; and when both sweeps failed, the draw went ahead on a count of zero. Both now end as
		 in selectBrideByGroomCohortAndAgeAtUnion.}
		while (nUnions = 0) and ((grow and (yearUnionTemp < high (g_RangeYearUnionsNb))) or
				((not grow) and (yearUnionTemp > 0))) do begin
			if grow then
				Inc (yearUnionTemp)
			else
				Dec (yearUnionTemp);
			nUnions := g_RangeYearUnionsNb[yearUnionTemp, ageUnionInd];
		end;
		if nUnions = 0 then begin
			grow := not grow;
			yearUnionTemp := yearUnionInd;
			while (nUnions = 0) and ((grow and (yearUnionTemp < high (g_RangeYearUnionsNb))) or
					((not grow) and (yearUnionTemp > 0))) do begin
				if grow then
					Inc (yearUnionTemp)
				else
					Dec (yearUnionTemp);
				nUnions := g_RangeYearUnionsNb[yearUnionTemp, ageUnionInd];
			end;
		end;
		if nUnions = 0 then begin
			if reportFailure (chk_kin_unionFoundForGroomAge,
					['year of union ', yearUnion, ', man aged ', ageUnion, ': no union at any year for that age']) then
				breakOnFailure;
			myHalt (['Bad, bad: no union in g_RangeYearUnionsInfo for a man aged ', ageUnion, ' at union']);
		end;
		yearUnionInd := yearUnionTemp;
		{as in selectBrideByGroomCohortAndAgeAtUnion, but this algorithm moves the YEAR of union
		 rather than the age at union when the cell is empty. The distance is again in years and
		 is recorded against the man's own birth cohort, so that the three bride algorithms can
		 be read on the same chart.}
		countSearch (gBrideSearch, gBrideSearchMiss, gBrideSearchYears,
				generationRowOfKin (pMan^.typeOfKin),
				pMan^.cohort - (gFirstCohortGrooms - gGroomStateMarginBelow),
				yearUnionInd - lookInYearsUnionRange (yearUnion));
		indUnion := trunc ( randomGenerator.alea ( 0, nUnions - 0.00000000001 ) );
		womanInd := g_RangeYearUnionsInfo[yearUnionInd, ageUnionInd, indUnion];
		
		ageUnionWomanSelected := getAgeUnionSelected (randomGenerator, womanInd, kNotDefined, ageUnion, gThisIsNotAnArrayOfBrides);
		manUnionInfo.ages[le_union, woman] := ageUnionWomanSelected;
	{we're introducing this woman into pEgo's kinship}				
		pLastRelative := newRelative(pLastRelative, pMan, nbTotRelatives, kt_partner);
		// we compute her date of birth based on info of the man and their respective ages at union
		calcDateBirth (pLastRelative^.yearBirth, pMan^.yearBirth,
					manUnionInfo.ages[le_union, woman],
					manUnionInfo.ages[le_union, man]);
		pLastRelative^.cohort := trunc (pLastRelative^.yearBirth);
	end;
	{The best approach is to use a table of brides classified by the birth cohort of grooms and their age at union.  
		This allows us to find a suitable bride for each groom based on these two factors}
	procedure selectBrideByGroomCohortAndAgeAtUnion (
                                            randomGenerator: TRandomNumberGenerator;
											pMan: pRelativeType;
											var manUnionInfo: UnionAgeDurationsType;
											var pLastRelative: pRelativeType;
											var ageUnionWomanSelected: double;
											var womanInd: longint;
											var nbTotRelatives: longint);
	var
		cohortGroom, cohortGroomInd: longint;
		ageUnion, ageUnionInd, ageUnionIndTemp: longint;
		nBrides, indBride: longint;
		nAgesMen, step: longint;
	begin
		// groom's info: birth cohort and age at union
		if g_GENPARAM.NEW_INIT_MOTHERHOOD.value then begin
			if StablePopulation() then
				cohortGroom := gFirstCohortAncestorsChildren
			else
				cohortGroom := pMan^.cohort;
		end else begin
			cohortGroom := pMan^.cohort;
		end;
		cohortGroomInd := lookInGroomsRange (cohortGroom, pMan^.typeOfKin);
		{a groom born outside the covered rows takes his bride from one of the kNearestGroomRows
		 nearest covered rows. Her date of birth is computed below from his and from the two ages at
		 union, so only the regime of her fertility history comes from the other cohort. The
		 distance in years is recorded by countSearch and reported at the end of the run.}
		if (cohortGroomInd > gLastCoveredGroomRow) and (gLastCoveredGroomRow >= gFirstCoveredGroomRow) then begin
			InterlockedIncrement (gGroomsOutsideCoveredRows);
			cohortGroomInd := max (gFirstCoveredGroomRow,
					gLastCoveredGroomRow - trunc (randomGenerator.alea (0, kNearestGroomRows - 0.00000000001)));
		end else if (cohortGroomInd < gFirstCoveredGroomRow) and (gLastCoveredGroomRow >= gFirstCoveredGroomRow) then begin
			InterlockedIncrement (gGroomsOutsideCoveredRows);
			cohortGroomInd := min (gLastCoveredGroomRow,
					gFirstCoveredGroomRow + trunc (randomGenerator.alea (0, kNearestGroomRows - 0.00000000001)));
		end;
		ageUnion := trunc (manUnionInfo.ages[le_union, man]);
		// We check whether there are brides with corresponding age at union for the men
		ageUnionInd := ageUnion - kMinAgeUnion_men;
		{an age outside the axis of the index is looked up at the nearest age, with a signal}
		checkFalse (chk_kin_groomIndexAgeClamped, (ageUnionInd < 0) or (ageUnionInd > high (g_RangeBridesForGrooms_Nb [cohortGroomInd])),
				['selectBrideByGroomCohortAndAgeAtUnion: man born ', pMan^.cohort, ' aged ', ageUnion]);
		ageUnionInd := min (high (g_RangeBridesForGrooms_Nb [cohortGroomInd]), max (0, ageUnionInd));
		nBrides := g_RangeBridesForGrooms_Nb[cohortGroomInd, ageUnionInd];
		{The search for a bride at a neighbouring age at union, bounded at both ends.
		 Found by ChatGPT's independent review of 13 September, and it is the same defect as the
		 one corrected in lookingForABrideByAgeAndCohort on 11 September, in the algorithm that
		 is actually in force rather than in its sibling.
		 The loop tested only the upper bound. The direction is chosen from the man's age, and
		 for an age at union of 30 or more it decrements, so a run of empty cells walked the
		 index down through zero and past it: a range error with the checks of Defines.pas on,
		 and a read outside the array without them. Worse, the failure branch reported the
		 problem and then fell through to the two lines below, which draw an index from
		 nBrides = 0 and read a cell that holds nothing.
		 The sweep now stops at both ends, tries the other direction before giving up, and a
		 cohort row with no bride at any age at union ends the run rather than reading an empty
		 cell. Halting is a blunt answer: the caller uses womanInd on the next line and has no
		 failure channel, so giving it one is the better long-term shape, and it is the same
		 argument as in lookingForABrideByAgeAndCohort.}
		nAgesMen := kMaxAgeUnion_men - kMinAgeUnion_men + 1;
		if nBrides = 0 then
			// No bride for this age at union of the groom. We keep track of that
			// (reached from every worker thread: a plain Inc loses increments)
			InterlockedIncrement (g_RangeBridesForGrooms_NotFound [cohortGroomInd, ageUnionInd]);
		{the same, kept for the map of the pool: this is the cell that was asked for and had
		 nothing in it, which is the failure the map is drawn to show}
		if nBrides = 0 then
			countPoolCell (gPoolBrideMissed, cohortGroomInd, ageUnionInd);
		if (ageUnion < 30) then step := 1 else step := -1;
		ageUnionIndTemp := ageUnionInd;
		while (nBrides = 0) and (ageUnionIndTemp + step >= 0) and (ageUnionIndTemp + step < nAgesMen) do begin
			// if there is no bride, we change the men's age at union up or down, depending on its level
			ageUnionIndTemp := ageUnionIndTemp + step;
			nBrides := g_RangeBridesForGrooms_Nb[cohortGroomInd, ageUnionIndTemp];
		end;
		if (nBrides = 0) then begin
			{nothing in the preferred direction, so sweep the other way from where we started}
			ageUnionIndTemp := ageUnionInd;
			while (nBrides = 0) and (ageUnionIndTemp - step >= 0) and (ageUnionIndTemp - step < nAgesMen) do begin
				ageUnionIndTemp := ageUnionIndTemp - step;
				nBrides := g_RangeBridesForGrooms_Nb[cohortGroomInd, ageUnionIndTemp];
			end;
		end;
		if nBrides = 0 then begin
			// panic! No bride
			if reportFailure (chk_kin_brideFoundByCohortAndAge,
					['groom cohort ', cohortGroom, ' (index ', cohortGroomInd, '), age at union ',
					 ageUnion, ': no bride at any age at union in that cohort']) then
				breakOnFailure;
			myHalt (['Bad, bad: no bride in g_RangeBridesForGrooms_Info for groom cohort ',
					cohortGroom, ' at any age at union']);
		end else begin
			// We found brides at age 'ageUnionIndTemp'
			ageUnionInd := ageUnionIndTemp;
		end;
		{Did this man find a bride of the cohort and the age at union he was looking for? Two
		 things can move the answer: the clamp of his cohort into the indexed range, and the
		 step to another age at union taken just above when the cell was empty. Both are counted
		 in years, added together because either one draws the bride from a different regime.}
		countSearch (gBrideSearch, gBrideSearchMiss, gBrideSearchYears,
				generationRowOfKin (pMan^.typeOfKin),
				cohortGroom - (gFirstCohortGrooms - gGroomStateMarginBelow),
				abs ((gFirstCohortGrooms + cohortGroomInd) - cohortGroom) +
				abs (ageUnionInd - (ageUnion - kMinAgeUnion_men)));
		indBride := trunc ( randomGenerator.alea ( 0, nBrides - 0.00000000001 ) );
		womanInd := g_RangeBridesForGrooms_Info[cohortGroomInd, ageUnionInd, indBride];
		{the cell this search drew from, which is the one asked for unless the sweep above moved
		 the age at union}
		countPoolCell (gPoolBrideChosen, cohortGroomInd, ageUnionInd);
		
		ageUnionWomanSelected := getAgeUnionSelected (randomGenerator, womanInd, kNotDefined, ageUnionInd + kMinAgeUnion_men, gThisIsNotAnArrayOfBrides);
		manUnionInfo.ages[le_union, woman] := ageUnionWomanSelected;
		{we're introducing this woman into pEgo's kinship}				
		pLastRelative := newRelative(pLastRelative, pMan, nbTotRelatives, kt_partner);
		// we compute her date of birth based on info of the man and their respective ages at union
		calcDateBirth (pLastRelative^.yearBirth, pMan^.yearBirth,
					manUnionInfo.ages[le_union, woman],
					manUnionInfo.ages[le_union, man]);
		pLastRelative^.cohort := trunc (pLastRelative^.yearBirth);
	end;
	
{idem than calcStateWoman, but for a male relative of ego}
	function calcStateMan (	randomGenerator: TRandomNumberGenerator;
                            kinType, kinTypeChild: KinTypes;
							pEgo: pRelativeType;
							var pLastRelative: pRelativeType;
							var nbTotRelatives: longint): boolean;
		var
			unionStatesMan: TUnionsType;
			ageChildren: TabCompFertAge;
			nbChildren: longint;
			pMan, pPartnerWoman: pRelativeType;
			cohortMan, cohortWoman: longint;
			ageUnionWomanSelected: double;
			pDemReg: pStructDemographicRegimeSettings;
			ageWoman: longint;
			moreUnion: boolean = false;
			indUnionMan, indUnionWoman: longint;
			womanInd: longint;
			aNewBrideInfo: TPersonMemoryBlock;
			caseSelect: longint;
			ageNextUnion: double;
	begin
{$IFDEF VerboseProfiler} timeProfile_start_proc('calcStateMan'); {$ENDIF}
		calcStateMan := FALSE;
		pMan := LookingForRelative(pEgo, kinType, man);
		if (pMan <> nil) then begin
			if (pMan^.descendanceSimulated) then
				exit;
			pMan^.descendanceSimulated := true;
			unionStatesMan := TUnionsType.Create(pMan^.indNumber, man);
			pDemReg := getCohort_p (pMan^.cohort);
			if (pMan^.nUnions > 0) then begin
				indUnionMan := 0;
				ageNextUnion := getAgeUnion (pMan, indUnionMan+1);
				// this man entered at least one union, so we reconstruct his partnership and fertile life cycles
				repeat
					indUnionMan := indUnionMan + 1;
					unionStatesMan.newUnion;
					cohortMan := pMan^.cohort;
					unionStatesMan.Unions [indUnionMan - 1].ages[le_union, man] := ageNextUnion;
					unionStatesMan.Unions [indUnionMan - 1].ages[le_death, man] := pMan^.ageDeath;
					setAgeUnion (pMan, indUnionMan, ageNextUnion);
					if 	(unionStatesMan.Unions [indUnionMan - 1].ages[le_union, man] < kMaxAgeSingle_men) and
							(unionStatesMan.Unions [indUnionMan - 1].ages[le_death, man] >= unionStatesMan.Unions [indUnionMan - 1].ages[le_union, man]) then
					begin
						{The third algorithm, selectBrideByGroomCohortAndAgeAtUnion, is the one in
						 use, on purpose; the other two are kept to compare against it, which is why
						 their branches read as live code and their checks are reported as never run.}
						caseSelect := 2;
						case caseSelect of
							 0: selectBrideByHerAgeAtUnion (randomGenerator, pMan, unionStatesMan.Unions [indUnionMan - 1], pLastRelative, ageUnionWomanSelected, womanInd, nbTotRelatives);
							 1: selectBrideByGroomAgeAtUnion (randomGenerator, pMan, unionStatesMan.Unions [indUnionMan - 1], pLastRelative, ageUnionWomanSelected, womanInd, nbTotRelatives);
							 2: selectBrideByGroomCohortAndAgeAtUnion (randomGenerator, pMan, unionStatesMan.Unions [indUnionMan - 1], pLastRelative, ageUnionWomanSelected, womanInd, nbTotRelatives);
						end;
						pPartnerWoman := pLastRelative;
						pDemReg := getCohort_p (pPartnerWoman^.cohort);
						cohortWoman := pPartnerWoman^.cohort;
				
if gRunFromIDE then begin
	getWomanFromBigArray (womanInd, gThisIsNotAnArrayOfBrides).CheckOwnChildrenList;
	getWomanFromBigArray (womanInd, gThisIsNotAnArrayOfBrides).CheckChildrenList(
			getWomanFromBigArray (womanInd, gThisIsNotAnArrayOfBrides).nbChildren,
			getWomanFromBigArray (womanInd, gThisIsNotAnArrayOfBrides).pChildrenList);
end;
						{The variable 'ageUnionWomenSelected' contains the actual age at union for the women selected,
						which can be slightly different from the age we computed at first}
						indUnionWoman := getNumUnionMan (getWomanFromBigArray (womanInd, gThisIsNotAnArrayOfBrides), ageUnionWomanSelected);
						unionStatesMan.Unions [indUnionMan - 1].ages[le_union, woman] := ageUnionWomanSelected;
						unionStatesMan.Unions [indUnionMan - 1].ages[le_death, woman] := getWomanFromBigArray (womanInd, gThisIsNotAnArrayOfBrides).unionStates.Unions [indUnionWoman - 1].ages[le_death, woman];
						// actually we take the lifecycle of the women up to age ageUnionWomenSelected and the rest is truncated / discarded
						// we create for that a new 'bride' object, as we don't want to modify the original one
						aNewBrideInfo := TPersonMemoryBlock.Create(
											randomGenerator, 0,
											cohortWoman,
											getWomanFromBigArray (womanInd, gThisIsNotAnArrayOfBrides).nbChildren,
											getWomanFromBigArray (womanInd, gThisIsNotAnArrayOfBrides).unionStates,
											getWomanFromBigArray (womanInd, gThisIsNotAnArrayOfBrides).pChildrenList,
											ageUnionWomanSelected
										);
						// we substitute the information for the man in the woman's partnership history and put the correct values for union and death
						aNewBrideInfo.unionStates.Unions [indUnionWoman - 1].ages[le_union, man] := unionStatesMan.Unions [indUnionMan - 1].ages[le_union, man];
						aNewBrideInfo.unionStates.Unions [indUnionWoman - 1].ages[le_death, man] := unionStatesMan.Unions [indUnionMan - 1].ages[le_death, man];
						// now we reconstruct the lifecycle AFTER age ageUnionWomenSelected (by setting the the second-last parameter of the procedure call to FALSE)
						calcAgeChildrenTable (aNewBrideInfo.pChildrenList, ageChildren);
						nbChildren := calcCompleteFertilityWoman(
											randomGenerator,
											pDemReg,
											kDeathOfMotherPossible,
											kDeathOfFatherPossible,
											ageUnionWomanSelected,
											indUnionWoman,
											aNewBrideInfo.unionStates, ageChildren,
											aNewBrideInfo.pChildrenList, aNewBrideInfo.unionStates.fecundLife,
											nil,
											gNilBlock,
											false,
											not kNewReproductiveLife,
											false, // set to false to reconstruct only starting with ageUnionWomanSelected
											aNewBrideInfo.yearBirth
										);
						//The age at union of the man may have been modified by calcCompleteFertilityWomen function, so we update it here
						setAgeUnion (pMan, indUnionMan,
							aNewBrideInfo.unionStates.Unions [indUnionWoman - 1].ages[le_union, man]);
						unionStatesMan.Unions [indUnionMan - 1].ages[le_union, man] :=
                        	aNewBrideInfo.unionStates.Unions [indUnionWoman - 1].ages[le_union, man];
						//age at end of union copied from woman to man
                        unionStatesMan.Unions [indUnionMan - 1].ages[le_endUnion, man] := aNewBrideInfo.unionStates.Unions [indUnionWoman - 1].ages[le_endUnion, man];
                        unionStatesMan.Unions [indUnionMan - 1].ages[le_endUnion, woman] :=  aNewBrideInfo.unionStates.Unions [indUnionWoman - 1].ages[le_endUnion, woman];
						// update the number of children
						aNewBrideInfo.nbChildren := nbChildren;
if gRunFromIDE then begin
	aNewBrideInfo.CheckOwnUnionStates;
	aNewBrideInfo.CheckOwnChildrenList;
	unionStatesMan.checkMe (pMan);
end;
						copyWomanPartnershipInfoToManAsRelative (aNewBrideInfo.unionStates, indUnionWoman, pMan);
						copyWomanPartnershipInfoToWomanAsRelative (aNewBrideInfo.unionStates, pPartnerWoman);
						with pPartnerWoman^ do
						begin
							gender := woman;
							ageAtBirthOfEgo := calcAgeAtBirthOfEgo (pEgo, pPartnerWoman);
                            // geUnion may had been modified before by calcCompleteFertilityWomen
                            // therefore recompute the date of birth of the woman to be on the safe side
                    		calcDateBirth (yearBirth, pMan^.yearBirth,
                    					aNewBrideInfo.unionStates.Unions [indUnionWoman - 1].ages[le_union, woman],
                    					aNewBrideInfo.unionStates.Unions [indUnionWoman - 1].ages[le_union, man]);
							cohort := trunc (yearBirth);
							cohortDemReg := pDemReg^.yearOfBirth.value;
							{Age at death of the woman}
							unionStatesMan.Unions [indUnionMan - 1].ages[le_death, woman] := aNewBrideInfo.unionStates.Unions [indUnionWoman - 1].ages[le_death, woman];
							ageDeath := aNewBrideInfo.unionStates.Unions [indUnionWoman - 1].ages[le_death, woman];
						end;
						addLastPartner (pMan, pPartnerWoman);
						addAllPartners (randomGenerator, pPartnerWoman, aNewBrideInfo.unionStates, pMan, indUnionWoman, pLastRelative, nbTotRelatives);
						{and now the children of this couple}
						{as we introduce them all into ego's kinship, we set the birth order to 0.
						The biological father will be this man, but only for the children of his partnership with this woman}
						calcSiblings(randomGenerator, kinTypeChild, 0, aNewBrideInfo.pChildrenList, pEgo, nil, pPartnerWoman, pMan, pLastRelative, nbTotRelatives,
								aNewBrideInfo.yearBirth);
						aNewBrideInfo.destroy;
					end; {unionStatesMan.Unions [indUnionMan - 1] ...}
				
					{Is this the last union for this man? The man will possibly enter another union if there is a separation or he is a widower}
					pDemReg := getCohort_p (pMan^.cohort);
					moreUnion := AnotherUnionPossible (unionStatesMan.Unions [indUnionMan - 1]);
					if moreUnion then begin
						moreUnion := repartnering_duration (randomGenerator, man, unionStatesMan.Unions [indUnionMan - 1], ageNextUnion, pDemReg^.pCurrUnionInfo, nil);
					end;
				until not moreUnion;
			end; {(pMan^.nUnions > 0)}
			addGroomForComputing2WaysTableOfUnion (pMan);
			calcStateMan := true;
    		unionStatesMan.destroy;
		end; {(pMan <> nil)}
{$IFDEF VerboseProfiler} timeProfile_end_proc('calcStateMan'); {$ENDIF}
	end; {calcStateMan}
{
Looking for parents (ancestors) of pRefChild as well as the offspring of the mother (in all her partnerships).
We DO NOT have the offspring of the father in other partnerships
The ascendant kin have 'pBaseKin' as reference kin. pBaseKin can be 'ego'.
If 'pBaseKin' is in fact an ego's partner, the ascendants will not be blood kin of ego,
but all the kin are nevertheless stored in the main kinship linked list, with the true 'ego' as head of the list.
}
	procedure ancestorsAndTheirOffspring (
            randomGenerator: TRandomNumberGenerator;
			kinTypeAncestorMan, kinTypeAncestorWoman, kinTypeChild: KinTypes;
			pBaseKin: pRelativeType;
			pRefChild: pRelativeType;
			var pLastRelative: pRelativeType;
			var nbTotRelatives: longint);
		var
			pMother, pFather, pPartner: pRelativeType; // biological parents
			womanObj: TPersonMemoryBlock;
			destroyWomanObjOnExit: boolean = false;
			birthOrder: longint = 0; // birth order of pRefChild
			indUnion: longint;
	begin
{$IFDEF VerboseProfiler} timeProfile_start_proc('ancestorsAndTheirOffspring'); {$ENDIF}
	{ancestors}
	{mother}
		pLastRelative := newRelative(pLastRelative, pBaseKin, nbTotRelatives, kinTypeAncestorWoman);
		pMother := pLastRelative;
		// we look for a mother, equipped with a full union and birth history
		if gBACKFOR_mode then begin
			birthOrder := LookingForMotherBACKFOR(randomGenerator, pRefChild, pMother, womanObj);
		end else if gBACKFOR_mode_pure then begin
			birthOrder := LookingForMother_RealBACKFOR(randomGenerator, pRefChild, pMother, womanObj);
			destroyWomanObjOnExit := true;
		end else if gCAMSIM_1987 then begin
			birthOrder := LookingForMother_CAMSIM_1987(randomGenerator, pRefChild, pMother, womanObj);
			destroyWomanObjOnExit := true;
		end else if gCAMSIM_1993 then begin
			birthOrder := LookingForMother_CAMSIM_1993(randomGenerator, pRefChild, pMother, womanObj, gCAMSIM_1993_unbounded);
			destroyWomanObjOnExit := true;
		end else begin
			birthOrder := LookingForMother(randomGenerator, pRefChild, pMother, womanObj);
		end;
		
		pRefChild^.mother := pMother;
		with pMother^ do
		begin
			gender := woman;
			ageAtBirthOfEgo := calcAgeAtBirthOfEgo(pBaseKin, pMother);
		end;
	{partners and biological father}
		pFather := nil;
		for indUnion := 1 to pMother^.nUnions do begin
			pLastRelative := newRelative(pLastRelative, pBaseKin, nbTotRelatives, kinTypeAncestorMan);
			pPartner := pLastRelative;
			if indUnion = pRefChild^.motherUnionNumber then begin
				pFather := pPartner;
				pRefChild^.father := pFather;
			end;
			calcDateBirth(	pPartner^.yearBirth, pMother^.yearBirth,
							womanObj.unionStates.Unions [indUnion - 1].ages[le_union, man],
							womanObj.unionStates.Unions [indUnion - 1].ages[le_union, woman]
							);
			with pPartner^ do
			begin
				if pPartner <> pFather then begin
					typeOfKin := kt_partner;
					kinOf := pMother;
				end;
				gender := man;
				ageAtBirthOfEgo := calcAgeAtBirthOfEgo(pBaseKin, pPartner);
				cohort := trunc (yearBirth);
				cohortDemReg := getCohort_p (cohort)^.yearOfBirth.value;
				copyWomanPartnershipInfoToManAsRelative (womanObj.unionStates, indUnion, pPartner);
			end;
		
			addLastPartner (pMother, pPartner);
			addLastPartner (pPartner, pMother);
		end;
		
	{offspring of the woman}
		calcSiblings(randomGenerator, kinTypeChild, birthOrder, womanObj.pChildrenList, pBaseKin, pRefChild, pMother, pFather, pLastRelative, nbTotRelatives,
				womanObj.yearBirth);
		
		if destroyWomanObjOnExit then
			FreeAndNil (womanObj);
{$IFDEF VerboseProfiler} timeProfile_end_proc('ancestorsAndTheirOffspring'); {$ENDIF}
	end;
	procedure calcFatherMother (randomGenerator: TRandomNumberGenerator; pEgo: pRelativeType; var nbTotRelatives: longint);
	var
		pRelative: pRelativeType;
	begin
		pRelative := pEgo;
		ancestorsAndTheirOffspring(randomGenerator, kt_father, kt_mother, kt_sibling, pEgo, pEgo, pRelative, nbTotRelatives);
	end;
	procedure linksParentsAndChildren (pEgo: pRelativeType);
	var
		pRelative: pRelativeType;
	begin
		pRelative := pEgo;
		while (pRelative <> nil) do begin
			if (pRelative^.mother <> nil) then addChildToParent (pRelative^.mother, pRelative);
			if (pRelative^.father <> nil) then addChildToParent (pRelative^.father, pRelative);
			pRelative := pRelative^.nextRelative;
		end;
	end;
	{The status of a person is now drawn after the status of that person's parents, because
	 the intra-family mode gives anyone whose two parents are in the network the distribution
	 conditional on the two of them. The single pass that stood here walked the list in the order
	 the network was built, so a child could be reached before its mother or father and would then
	 fall back to the distribution of the cohort, losing exactly the correlation the mode is for.
	 assignOne climbs to the parents first and returns at once for anyone already assigned, so each
	 person is drawn once and the recursion is bounded by the number of ascendant generations the
	 network carries. The statuses are cleared first, since the relatives of a replicate are reached
	 again in the next one and an old status would stop the assignment.
	 One draw is still made for each person, so the stream is not lengthened or shortened; which
	 person receives which number does change, so the education of a given run differs from before
	 even where the distributions are the same.}
	procedure giveEdStatus (randomGenerator: TRandomNumberGenerator;pEgo: pRelativeType);
	var
		pRelative: pRelativeType;
		procedure assignOne (pRel: pRelativeType);
		begin
			if (pRel = nil) or (pRel^.status <> '') then exit;
			assignOne (pRel^.father);
			assignOne (pRel^.mother);
			pRel^.status := edStatus (randomGenerator, getCohort_p (pRel^.cohort), pRel, g_GENPARAM.eduKind.value);
		end;
	begin
		pRelative := pEgo;
		while (pRelative <> nil) do begin
			pRelative^.status := '';
			pRelative := pRelative^.nextRelative;
		end;
		pRelative := pEgo;
		while (pRelative <> nil) do begin
			assignOne (pRelative);
			pRelative := pRelative^.nextRelative;
		end;
	end;
	// check the kin network for completeness
	procedure checkRelatives (pRelative: pRelativeType; writeCounts: boolean = false);
	const
		bioKin = False; unionKin = True;
	type
		TListRelatives = record
			num: integer;
			table: arrayOfRelatives;
		end;
		TCountOfKinType = array [KinTypes] of array[boolean] of TListRelatives;
		
	var
		ind, a, b: longint;
		countKinNext, countKinCheck: TCountOfKinType;
		aKinType: KinTypes;
		pEgo: pRelativeType;
		errorKin: boolean;
		
		procedure initCountOfKin (out c: TCountOfKinType);
		var
			aKinType: KinTypes;
		begin
			for aKinType := kt_none to kt_total do begin
				c[aKinType, bioKin].num := 0;
				c[aKinType, unionKin].num := 0;
				setLength (c[aKinType, bioKin].table, 100);
				setLength (c[aKinType, unionKin].table, 100);
			end;
		end;
		procedure addKinInCount (kt: KinTypes; isUnion: boolean; pRelative: pRelativeType; var c: TCountOfKinType; checkAlreadyInList: boolean = true);
		var
			aKinType: KinTypes;
			ind: longint;
		begin
			if checkAlreadyInList then
				// check first that kin is not already counted
				for aKinType := kt_none to kt_total do begin
					for ind := 0 to c[aKinType, isUnion].num - 1 do
						if (pRelative = c[aKinType, isUnion].table[ind]) then begin
							// we have found it!
							// we check it is in the correct kin category
							if (aKinType <> kt) then memoWriteLn(['Misclassified kin']);
							exit; 
						end;
				end;
			// then add it if not
			with (c [kt, isUnion]) do begin
 				Inc (num);
				if (num > length(table)) then
					setLength(table, length(table) + 100);
				table [num-1] := pRelative;
			end;
		end;
		procedure countKin (pEgo, pRelative: pRelativeType; var c: TCountOfKinType; checkAlreadyInList: boolean = true);
		begin
			while (pRelative <> nil) do begin
				addKinInCount (pRelative^.typeOfKin, byUnion(pEgo, pRelative), pRelative, c, checkAlreadyInList);
				pRelative := pRelative^.nextRelative;
			end;
		end;
		
		procedure writeGeoList (pRelative: pRelativeType; relCount: longint);
			procedure writeKinInfo (pRelative: pRelativeType; pos: longint);
				function writeKinString (pRelative: pRelativeType): string;
				begin
					if (pRelative <> nil) then
						result := str_kinship[pRelative^.typeOfKin] + '_' + IntToStr(pRelative^.indNumber)
					else
						result := 'nil';
				end;
			var
				parentsInfo, unionsInfo, childrenInfo: string;
				ind: longint;
			begin
				parentsInfo := writeKinString (pRelative^.father) + tab;
				parentsInfo := parentsInfo + writeKinString (pRelative^.mother);
				unionsInfo := '';
				for ind := 1 to pRelative^.nUnions do
					unionsInfo := unionsInfo + writeKinString (getPartner (pRelative, ind)) + tab;
				unionsInfo := copy (unionsInfo, 1, length(unionsInfo)-1);
				childrenInfo := '';
				for ind := 1 to getNumChildren (pRelative) do
					childrenInfo := childrenInfo + writeKinString (getChildFromRelative (pRelative, ind)) + tab;
				childrenInfo := copy (childrenInfo, 1, length(childrenInfo)-1);
				with pRelative^ do begin
				memoWriteLn([pos, tab, indNumber, tab, str_kinship[typeOfKin], tab, str_gender[gender], tab,
					str_kinship[kinOf^.typeOfKin], tab, parentsInfo, tab,
					'U:', nUnions, tab, unionsInfo, tab,
					'C:', getNumChildren (pRelative), tab, childrenInfo]);
				end;
			end;
		var
			pos: longint;
		begin
			memoWriteLn(['======= Ego Tree: ', relCount]);
			memoWriteLn(['Id', tab, 'kinType', tab, 'sex', tab, 'kinOf', tab, 'kinFather', tab, 'kinMother', tab, 'kinUnion', tab, 'kinChildren']);
			pos := 0;
			while (pRelative <> nil) do begin
				Inc (pos);
				writeKinInfo (pRelative, pos);
				pRelative := pRelative^.nextRelative;
			end;
		end;
		function childOutsideUnions (pRelative: pRelativeType): boolean;
		// test whether this is a child whose father and mother are both not biological kin of Ego
		// if this is the case, we have no info on their unions and children thereof
		begin
			result :=	(pRelative^.father <> nil) and (pRelative^.father^.typeOfKin = kt_partner) and
						(pRelative^.mother <> nil) and (pRelative^.mother^.typeOfKin = kt_partner)
		end;
		procedure checkInfoUnion (pRel: pRelativeType);
		// coherence of information about unions between partners
		var
           	pPartner: pRelativeType;
			pUnionInfo: pUnionInfoType;
			indUnion: longint;
		begin
			// we focus on ego
			//if (pRel^.typeOfKin <> kt_ego) then exit;
			while pRel <> nil do begin
				if pRel^.nUnions = 0 then begin
					pRel := pRel^.nextRelative;
					Continue;
				end;
				for indUnion := 1 to pRel^.nUnions do begin
					pUnionInfo := getUnionInfoByIndex (pRel, indUnion);
					pPartner := pUnionInfo^.partner;
                    if pPartner = nil then
                    	// kin entered an union but has no assigned partner (end of genealogy)
                    	exit;
					if (pRel^.yearDeath < pUnionInfo^.yearUnion) or (pUnionInfo^.partner^.yearDeath < pUnionInfo^.yearUnion) then begin
						if reportFailure (chk_kin_egoPartnerShouldDied, ['kin ', pRel^.indNumber]) then breakOnFailure;
					end;
					if (pUnionInfo^.yearEndUnion < pUnionInfo^.yearUnion) then begin
						if reportFailure (chk_kin_endUnionShouldOccur, ['kin ', pRel^.indNumber]) then breakOnFailure;
					end;
					case pUnionInfo^.endOfPartnership of
						end_by_death:
							// ego should have died before the partner and on the date of end of union;
							if (pUnionInfo^.ageEndUnion <> pRel^.ageDeath) or
								(pRel^.yearDeath > pUnionInfo^.partner^.yearDeath) then begin
								if reportFailure (chk_kin_partnerShouldDiedAfter, ['kin ', pRel^.indNumber]) then breakOnFailure;
							end;
						end_by_widowhood:
							// ego should have died after the partner;
							if (pRel^.yearDeath < pUnionInfo^.partner^.yearDeath) then begin
								if reportFailure (chk_kin_partnerShouldDiedBefore, ['kin ', pRel^.indNumber]) then breakOnFailure;
							end;
						end_by_separation:
							if (pRel^.yearDeath < pUnionInfo^.yearEndUnion) or (pUnionInfo^.partner^.yearDeath < pUnionInfo^.yearEndUnion) then begin
								pUnionInfo^.partner^.yearDeath := pUnionInfo^.yearEndUnion;
								if reportFailure (chk_kin_egoPartnerShouldDied2, ['kin ', pRel^.indNumber]) then breakOnFailure;
							end;
							// both ego and the partner should have died after the end of union;
					end;
				end;
				pRel := pRel^.nextRelative;
			end; {while pRel <> nil do}
		end;
			
	var
		pos: longint;
		
	begin {checkRelatives}
		pEgo := pRelative;
		
		checkInfoUnion (pEgo);
		
		// count kin in two ways and compare
		initCountOfKin (countKinNext);
		countKin (pEgo, pEgo, countKinNext, false);
		
		if writeCounts then begin
			bWriteLn(gDebugFile, ['ego number: ', tab, pEgo^.indNumber]);
			bWriteLn(gDebugFile, ['kinType', tab, 'byUnion', tab, 'bioKin']);
			for aKinType := kt_none to kt_total do begin
				bWriteLn(gDebugFile, [str_kinship[aKinType], tab, countKinNext[aKinType, true].num, tab, countKinNext[aKinType, false].num])
			end;
		end;
		
		initCountOfKin (countKinCheck);
		addKinInCount (kt_ego, bioKin, pEgo, countKinCheck);
		countKin (pEgo, pEgo^.father, countKinCheck);
		countKin (pEgo, pEgo^.mother, countKinCheck);
		for ind := 1 to pEgo^.nUnions do begin
			countKin (pEgo, getPartner (pEgo, ind), countKinCheck);
		end;
		for ind := 1 to getNumChildren (pEgo) do begin
			countKin (pEgo, getChildFromRelative (pEgo, ind), countKinCheck);
		end;
		// total
		for aKinType := kt_none to kt_nonBio do begin
			countKinNext [kt_total, bioKin].num :=
						  countKinNext [kt_total, bioKin].num +
						  countKinNext [aKinType, bioKin].num;
			countKinNext [kt_total, unionKin].num :=
						  countKinNext [kt_total, unionKin].num +
						  countKinNext [aKinType, unionKin].num;
			countKinCheck [kt_total, bioKin].num :=
						  countKinCheck [kt_total, bioKin].num +
						  countKinCheck [aKinType, bioKin].num;
			countKinCheck [kt_total, unionKin].num :=
						  countKinCheck [kt_total, unionKin].num +
						  countKinCheck [aKinType, unionKin].num;
		end;
		errorKin := false;
		for aKinType := kt_none to kt_total do begin
			a := countKinNext [aKinType, bioKin].num;
			b := countKinCheck [aKinType, bioKin].num;
			if (a <> b) then
				errorKin := true;
			a := countKinNext [aKinType, unionKin].num;
			b := countKinCheck [aKinType, unionKin].num;
			if (a <> b) then
				errorKin := true;
		end;
		InterlockedIncrement (gCheckRelativesCount);
		{The first half of this test was gCheckRelativesCount <= gCheckRelativesMax, which was
		 meant to dump the first few kinship trees. gCheckRelativesMax was never assigned
		 anywhere, so it stayed at zero and the test was false from the first ego: only an
		 inconsistency ever reached this block. Nothing is lost by removing it, since the two
		 lines below dump the trees of a range of egos chosen in the Utiles window, which is the
		 same facility with a way of setting it.}
		if errorKin then begin
			memoWriteLn(['======= Ego: ', gCheckRelativesCount]);
			for aKinType := kt_none to kt_total do begin
				memoWriteLn([
							str_kinship[aKinType], ': ',
							countKinNext [aKinType, bioKin].num, ' ', countKinNext [aKinType, unionKin].num, ' ',
							countKinCheck [aKinType, bioKin].num, ' ', countKinCheck [aKinType, unionKin].num
					]);
			end;
			writeGeoList (pEgo, gCheckRelativesCount);			
		end;
		if (gCheckRelativesCount >= gViewFromEgo) and (gCheckRelativesCount <= gViewToEgo) then
			writeGeoList (pEgo, gCheckRelativesCount);
			
		// check consistency of info
		pos := 0;
		while (pRelative <> nil) do begin
			Inc (pos);
			with pRelative^ do begin
				if not childOutsideUnions (pRelative) then begin
					for ind := 1 to getNumChildren (pRelative) do begin
						if checkFalse (chk_kin_missingChildId, getChildFromRelative (pRelative, ind) = nil,
								[indNumber, ' at pos:', pos, ' kintype: ', str_kinship[typeOfKin], ' family: ', gCheckRelativesCount]) then breakOnFailure;
					end;
					for ind := 1 to nUnions do begin
                        if not isBloodKin (pRelative) then break;
						if checkFalse (chk_kin_missingPartnerIndividual, (getPartner (pRelative, ind) = nil) and not (typeOfKin in gKinWithNoDescendance),
								[indNumber, ' at pos:', pos, ' kintype: ', str_kinship[typeOfKin], ' family: ', gCheckRelativesCount]) then breakOnFailure;
						if checkFalse (chk_kin_missingAgeAtUnion, (getAgeUnion (pRelative, ind) < 0),
								[indNumber, ind, ' at pos:', pos, ' kintype: ', str_kinship[typeOfKin], ' family: ', gCheckRelativesCount]) then breakOnFailure;
						if checkFalse (chk_kin_missingAgeAtEnd, (getAgeEndUnion (pRelative, ind) < 0) and not (typeOfKin in gKinWithNoDescendance),
								[indNumber, ind, ' at pos:', pos, ' kintype: ', str_kinship[typeOfKin], ' family: ', gCheckRelativesCount]) then breakOnFailure;
						if (ind >= 2) then begin
							if checkFalse (chk_kin_currentAgeAtUnion, (getAgeUnion (pRelative, ind) < getAgeUnion (pRelative, ind - 1)),
									[indNumber, ind, ' at pos:', pos, ' kintype: ', str_kinship[typeOfKin], ' family: ', gCheckRelativesCount]) then breakOnFailure;
							if checkFalse (chk_kin_currentAgeAtEnd, (getAgeEndUnion (pRelative, ind) < getAgeEndUnion (pRelative, ind - 1)),
									[indNumber, ind, ' at pos:', pos, ' kintype: ', str_kinship[typeOfKin], ' family: ', gCheckRelativesCount]) then breakOnFailure;
							if checkFalse (chk_kin_currentAgeAtUnion2, (getAgeUnion (pRelative, ind) < getAgeEndUnion (pRelative, ind - 1)),
									[indNumber, ind, ' at pos:', pos, ' kintype: ', str_kinship[typeOfKin], ' family: ', gCheckRelativesCount]) then breakOnFailure;
						end;
					end;
				end;
			end;
			pRelative := pRelative^.nextRelative;
		end;
	end; {end checkRelatives}
	procedure setInfoParents;
	{Statistics about ego's mother and father only make sense when those parents are
	 actually simulated. With the DemoCare format the kin set never contains them, and
	 a user of the genealogy format can also choose a kin set without ascendants.
	 This must be called BEFORE initComputeStatesKinship, which sizes and zeroes the
	 g_fertilityEgoMothers / g_NumChildrenEgoMothers / g_UnionTableEgoParents arrays.}
	begin
		setKinshipToSimulate (g_GENPARAM.OUTPUT_KINTYPES.value);
		g_InfoParents := (kt_mother in gKinToSimulate) and (kt_father in gKinToSimulate);
	end;
	{The kin that have to be simulated for each kin type chosen: the line of ascendants and
	 collateral kin that leads from ego to it. setKinshipToSimulate and kinWithImplied read it.}
	function kinBranchUpTable: KinBranchType;
	var
		aKin: KinTypes;
		arrayKinBranchUp: KinBranchType;
	begin
		for aKin := low(kinTypes) to high(kinTypes) do
			arrayKinBranchUp [aKin] := [];
			
		arrayKinBranchUp [kt_partner] := [kt_ego] + arrayKinBranchUp [kt_ego];
		arrayKinBranchUp [kt_child] := [kt_partner] + arrayKinBranchUp [kt_partner];
		arrayKinBranchUp [kt_grandChild] := [kt_child] + arrayKinBranchUp [kt_child];
		arrayKinBranchUp [kt_greatGrandChild] := [kt_grandChild] + arrayKinBranchUp [kt_grandChild];
		arrayKinBranchUp [kt_mother] := [kt_ego] + arrayKinBranchUp [kt_ego];
		arrayKinBranchUp [kt_father] := [kt_mother] + arrayKinBranchUp [kt_mother];
		arrayKinBranchUp [kt_sibling] := [kt_father] + arrayKinBranchUp [kt_father];
		arrayKinBranchUp [kt_nieceNephew] := [kt_sibling] + arrayKinBranchUp [kt_sibling];
		arrayKinBranchUp [kt_grandNieceNephew] := [kt_nieceNephew] + arrayKinBranchUp [kt_nieceNephew];
		arrayKinBranchUp [kt_greatGrandNieceNephew] := [kt_grandNieceNephew] + arrayKinBranchUp [kt_grandNieceNephew];
		arrayKinBranchUp [kt_grandMother] := [kt_father] + arrayKinBranchUp [kt_father];
		arrayKinBranchUp [kt_grandFather] := [kt_grandMother] + arrayKinBranchUp [kt_grandMother];
		arrayKinBranchUp [kt_auntUncle] := [kt_grandFather] + arrayKinBranchUp [kt_grandFather];
		arrayKinBranchUp [kt_cousin] := [kt_auntUncle] + arrayKinBranchUp [kt_auntUncle];
		arrayKinBranchUp [kt_cousin_removed] := [kt_cousin] + arrayKinBranchUp [kt_cousin];
		arrayKinBranchUp [kt_cousin_twice_removed] := [kt_cousin_removed] + arrayKinBranchUp [kt_cousin_removed];
		arrayKinBranchUp [kt_cousin_thrice_removed] := [kt_cousin_twice_removed] + arrayKinBranchUp [kt_cousin_twice_removed];
		arrayKinBranchUp [kt_greatGrandMother] := [kt_grandFather] + arrayKinBranchUp [kt_grandFather];
		arrayKinBranchUp [kt_greatGrandFather] := [kt_greatGrandMother] + arrayKinBranchUp [kt_greatGrandMother];
		arrayKinBranchUp [kt_grandAuntUncle] := [kt_greatGrandFather] + arrayKinBranchUp [kt_greatGrandFather];
		arrayKinBranchUp [kt_great_cousin_removed] := [kt_grandAuntUncle] + arrayKinBranchUp [kt_grandAuntUncle];
		arrayKinBranchUp [kt_second_cousin] := [kt_great_cousin_removed] + arrayKinBranchUp [kt_great_cousin_removed];
		arrayKinBranchUp [kt_second_cousin_removed] := [kt_second_cousin] + arrayKinBranchUp [kt_second_cousin];
		arrayKinBranchUp [kt_second_cousin_twice_removed] := [kt_second_cousin_removed] + arrayKinBranchUp [kt_second_cousin_removed];
		result := arrayKinBranchUp;
	end;

	{The kin types a run simulates for a chosen kin set: the chosen ones, ego, and those their
	 line implies. The same set as gKinToSimulate, without non-biological kin, computed without
	 touching it, so that the Outputs window can ask before a run.}
	function kinWithImplied (kinSelected: KinSetType): KinSetType;
	var
		aKin: KinTypes;
		branchUp: KinBranchType;
	begin
		branchUp := kinBranchUpTable;
		result := [kt_ego];
		for aKin := low(KinTypes) to high(KinTypes) do
			if aKin in kinSelected then
				result := result + [aKin] + branchUp [aKin];
	end;
	procedure setKinshipToSimulate (kinToSimulate: KinSetType; writeIt: boolean = false);
	var
		aKin: KinTypes;
		arrayKinBranchUp: KinBranchType;	// kin that should be simulated if selected 'kin' is included
		arrayKinBranchDown: KinBranchType;	// descendance of selected 'kin' (to help construct gKinWithNoDescendance)
		arrayIncludedKin: KinBranchType;	// kin that are automatically simulated when selected 'kin' is included
		
	begin
		arrayKinBranchUp := kinBranchUpTable;

		for aKin := low(kinTypes) to high(kinTypes) do
			arrayKinBranchDown [aKin] := [];
		
		arrayKinBranchDown [kt_ego] := [kt_child];
		arrayKinBranchDown [kt_child] := [kt_grandChild];
		arrayKinBranchDown [kt_grandChild] := [kt_greatGrandChild];
		arrayKinBranchDown [kt_mother] := [kt_ego];
		arrayKinBranchDown [kt_father] := [kt_ego];
		arrayKinBranchDown [kt_sibling] := [kt_nieceNephew];
		arrayKinBranchDown [kt_nieceNephew] := [kt_grandNieceNephew];
		arrayKinBranchDown [kt_grandNieceNephew] := [kt_greatGrandNieceNephew];
		arrayKinBranchDown [kt_grandMother] := [kt_auntUncle];
		arrayKinBranchDown [kt_grandFather] := [kt_auntUncle];
		arrayKinBranchDown [kt_auntUncle] := [kt_cousin];
		arrayKinBranchDown [kt_cousin] := [kt_cousin_twice_removed];
		arrayKinBranchDown [kt_cousin_twice_removed] := [kt_cousin_thrice_removed];
		arrayKinBranchDown [kt_greatGrandMother] := [kt_grandAuntUncle];
		arrayKinBranchDown [kt_greatGrandFather] := [kt_grandAuntUncle];
		arrayKinBranchDown [kt_grandAuntUncle] := [kt_great_cousin_removed];
		arrayKinBranchDown [kt_great_cousin_removed] := [kt_second_cousin];
		arrayKinBranchDown [kt_second_cousin] := [kt_second_cousin_removed];
		arrayKinBranchDown [kt_second_cousin_removed] := [kt_second_cousin_twice_removed];
		for aKin := low(kinTypes) to high(kinTypes) do
			arrayIncludedKin [aKin] := [];
		
		arrayIncludedKin [kt_mother] := [kt_sibling];
		arrayIncludedKin [kt_grandMother] := [kt_auntUncle];
		arrayIncludedKin [kt_greatGrandMother] := [kt_grandAuntUncle];
		gKinToSimulate := [kt_ego];
		gKinWithNoDescendance := [];
		for aKin := low(KinTypes) to high(KinTypes) do begin
			gKinWithNoDescendance := gKinWithNoDescendance + [aKin];
		end;
		gKinWithNoDescendance := gKinWithNoDescendance - [kt_none, kt_nonBio, kt_total];
		for aKin := low(KinTypes) to high(KinTypes) do begin
			if aKin in kinToSimulate then begin
				gKinToSimulate := gKinToSimulate + [aKin] + arrayKinBranchUp[aKin];
				gKinWithNoDescendance := gKinWithNoDescendance - arrayKinBranchUp[aKin];
			end;
		end;
		gKinWithNoDescendance := gKinWithNoDescendance * gKinToSimulate;
		for aKin := low(KinTypes) to high(KinTypes) do begin
			if (aKin in gKinToSimulate) then
				if not (arrayIncludedKin[aKin] <= gKinToSimulate) then
					gKinWithNoDescendance := gKinWithNoDescendance + arrayIncludedKin[aKin];
		end;
		for aKin := low(KinTypes) to high(KinTypes) do begin
			if (aKin in gKinToSimulate) then
				if not (arrayKinBranchDown[aKin] <= gKinToSimulate) then
					gKinWithNoDescendance := gKinWithNoDescendance + [aKin];
		end;
		if g_GENPARAM.NON_BIO_KIN.value then begin
			gKinToSimulate := gKinToSimulate + [kt_nonBio];
		end;
		if writeIt then begin
			memoWriteLn(['============  Selected kin ==================']);
			for aKin in kinToSimulate do
				memoWriteLn([str_kinship[aKin]]);
			memoWriteLn(['============  Kin to be simulated ============']);
			for aKin in gKinToSimulate do
				memoWriteLn([str_kinship[aKin]]);
			memoWriteLn(['============  Kin with no descendance ========']);
			for aKin in gKinWithNoDescendance do
				memoWriteLn([str_kinship[aKin]]);
		end;
	end;
	procedure assignDestiny (randomGenerator: TRandomNumberGenerator; pRelative: pRelativeType);
	begin
		while (pRelative <> nil) do begin
			if (pRelative^.ageDeath = kNotDefined) then begin
				memoWrite ([str_kinship[pRelative^.TypeOfKin], ' age not defined']);
				destiny (randomGenerator, pRelative^.TypeOfKin, pRelative);
			end;
			pRelative := pRelative^.nextRelative;
		end;
	end;
	procedure ascendantsForPartner (randomGenerator: TRandomNumberGenerator; pEgo: pRelativeType; var pLastRelative: pRelativeType; var nbTotRelatives: longint; nPartner: longint);
	var
		pPartner, pMother, pFather: pRelativeType;
	begin
		if (nPartner > pEgo^.nUnions) then exit;
		pPartner := getPartner (pEgo, nPartner);
		ancestorsAndTheirOffspring(randomGenerator, kt_father, kt_mother, kt_sibling, pPartner, pPartner, pLastRelative, nbTotRelatives);
		pMother := pPartner^.mother;
		if checkFalse (chk_kin_motherThatMustExist, pMother = nil,
				[]) then breakOnFailure;
		ancestorsAndTheirOffspring(randomGenerator, kt_grandFather, kt_grandMother, kt_auntUncle, pPartner, pMother, pLastRelative, nbTotRelatives);
		pFather := pPartner^.father;
		if checkFalse (chk_kin_fatherThatMustExist, pFather = nil,
				[]) then breakOnFailure;
		ancestorsAndTheirOffspring(randomGenerator, kt_grandFather, kt_grandMother, kt_auntUncle, pPartner, pFather, pLastRelative, nbTotRelatives);
	end;
	
	procedure ascendantsForLastPartner (randomGenerator: TRandomNumberGenerator; pEgo: pRelativeType; var pLastRelative: pRelativeType; var nbTotRelatives: longint);
	begin
		ascendantsForPartner (randomGenerator, pEgo, pLastRelative, nbTotRelatives, pEgo^.nUnions);
	end;
	
	procedure calcCountSize (pRel: pRelativeType; writeIt: boolean = false; onlyOne: boolean = false);
	var
		totRelatives: longint = 0;
		sizeOne: longint = 0;
		totSize: longint = 0;
	begin
		while pRel <> nil do begin
			Inc (totRelatives);
			sizeOne := sizeOfRelativeType (pRel);
			totSize := totSize + sizeOne;
			if onlyOne then
				pRel := nil
			else
				pRel := pRel^.nextRelative;
		end;
		if writeIt then
			memoWriteLn (['Count relatives: ', totRelatives, ', total size: ', totSize, ' bytes']);
	end;
	
	procedure getDescendance_2_and_3 (
		randomGenerator: TRandomNumberGenerator;
		pOfWhom: pRelativeType;
        var pLastRelative: pRelativeType;
		var nbTotRelatives, nbTotRelatives_init, posInFamily: longint;
		relativeSet: KinSetType;
		allKin: boolean
	);
	begin
		if allKin or (kt_grandChild in relativeSet) or (kt_greatGrandChild in relativeSet) then begin
			while calcStateMan(randomGenerator, kt_child, kt_grandChild, pOfWhom, pLastRelative, nbTotRelatives) do
				  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
			while calcStateWoman(randomGenerator, kt_child, kt_grandChild, pOfWhom, pLastRelative, nbTotRelatives) do
				  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
			{partners of grandchildren and great-grandchildren => DESCENDANCE 3}
			if allKin or (kt_greatGrandChild in relativeSet) then begin
				while calcStateMan(randomGenerator, kt_grandChild, kt_greatGrandChild, pOfWhom, pLastRelative, nbTotRelatives) do
					  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
				while calcStateWoman(randomGenerator, kt_grandChild, kt_greatGrandChild, pOfWhom, pLastRelative, nbTotRelatives) do
					  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
			end;
		end;
	end;
	
	procedure getAncestry (
			randomGenerator: TRandomNumberGenerator;
			pOfWhom: pRelativeType;
            var pLastRelative: pRelativeType;
			var nbTotRelatives, nbTotRelatives_init, posInFamily: longint;
			relativeSet: KinSetType;
			allKin: boolean
		);
	var
		pMother, pFather, pGrandMother, pGrandFather, pGreatGrandParent: pRelativeType;
	begin
		{parents and siblings of pOfWhom => ASCENDANCE 1}
		if allKin or (kt_father in relativeSet) or (kt_mother in relativeSet) or (kt_sibling in relativeSet) then begin
			ancestorsAndTheirOffspring(randomGenerator, kt_father, kt_mother, kt_sibling, pOfWhom, pOfWhom, pLastRelative, nbTotRelatives);
			posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
		
			{partners of siblings and niece/nephews => LATERAL and DESCENDANCE 1}
			if allKin or (kt_nieceNephew in relativeSet) then begin
				while calcStateMan(randomGenerator, kt_sibling, kt_nieceNephew, pOfWhom, pLastRelative, nbTotRelatives) do
					  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
				while calcStateWoman(randomGenerator, kt_sibling, kt_nieceNephew, pOfWhom, pLastRelative, nbTotRelatives) do
					  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
				{grand niece/nephews => DESCENDANCE 2}
				if allKin or (kt_grandNieceNephew in relativeSet) then begin
					while calcStateMan(randomGenerator, kt_nieceNephew, kt_grandNieceNephew, pOfWhom, pLastRelative, nbTotRelatives) do
						  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
					while calcStateWoman(randomGenerator, kt_nieceNephew, kt_grandNieceNephew, pOfWhom, pLastRelative, nbTotRelatives) do
						  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
				end;
					{great grand niece/nephews => DESCENDANCE 3}
					if allKin or (kt_greatGrandNieceNephew in relativeSet) then begin
						while calcStateMan(randomGenerator, kt_grandNieceNephew, kt_greatGrandNieceNephew, pOfWhom, pLastRelative, nbTotRelatives) do
							  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
						while calcStateWoman(randomGenerator, kt_grandNieceNephew, kt_greatGrandNieceNephew, pOfWhom, pLastRelative, nbTotRelatives) do
							  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
					end;
			end; {partners of siblings and niece/nephews}
		
			{grandparents and aunts/uncles => ASCENDANCE 2 AND DESCENDANCE 1}
			if allKin or (kt_grandFather in relativeSet) or (kt_grandMother in relativeSet) or (kt_auntUncle in relativeSet) then begin
				pMother := LookingForRelative(pOfWhom, kt_mother, woman);
				if checkFalse (chk_kin_motherThatMustExist, pMother = nil,
						[]) then breakOnFailure;
				ancestorsAndTheirOffspring(randomGenerator, kt_grandFather, kt_grandMother, kt_auntUncle, pOfWhom, pMother, pLastRelative, nbTotRelatives);
				posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
				pFather := LookingForRelative(pOfWhom, kt_father, man);
				if checkFalse (chk_kin_fatherThatMustExist, pFather = nil,
						[]) then breakOnFailure;
				ancestorsAndTheirOffspring(randomGenerator, kt_grandFather, kt_grandMother, kt_auntUncle, pOfWhom, pFather, pLastRelative, nbTotRelatives);
				posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
				
				{partners of biological aunt/uncle and first cousins => LATERAL AND DESCENDANCE 2}
				if allKin or (kt_cousin in relativeSet) then begin
					while calcStateMan(randomGenerator, kt_auntUncle, kt_cousin, pOfWhom, pLastRelative, nbTotRelatives) do
						  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
					while calcStateWoman(randomGenerator, kt_auntUncle, kt_cousin, pOfWhom, pLastRelative, nbTotRelatives) do
						  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
					{partners of cousins and cousins once removed => DESCENDANCE 3}
					if allKin or (kt_cousin_removed in relativeSet) then begin
						while calcStateMan(randomGenerator, kt_cousin, kt_cousin_removed, pOfWhom, pLastRelative, nbTotRelatives) do
							  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
						while calcStateWoman(randomGenerator, kt_cousin, kt_cousin_removed, pOfWhom, pLastRelative, nbTotRelatives) do
							  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
						{partners of cousins once removed and cousins twice removed => DESCENDANCE 4}
						if allKin or (kt_cousin_twice_removed in relativeSet) then begin
							while calcStateMan(randomGenerator, kt_cousin_removed, kt_cousin_twice_removed, pOfWhom, pLastRelative, nbTotRelatives) do
								  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
							while calcStateWoman(randomGenerator, kt_cousin_removed, kt_cousin_twice_removed, pOfWhom, pLastRelative, nbTotRelatives) do
								  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
						end;
							{partners of cousins twice removed and cousins thrice removed => DESCENDANCE 5}
							if allKin or (kt_cousin_thrice_removed in relativeSet) then begin
								while calcStateMan(randomGenerator, kt_cousin_twice_removed, kt_cousin_thrice_removed, pOfWhom, pLastRelative, nbTotRelatives) do
									  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
								while calcStateWoman(randomGenerator, kt_cousin_twice_removed, kt_cousin_thrice_removed, pOfWhom, pLastRelative, nbTotRelatives) do
									  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
							end;
					end;
				end; {partners of biological aunt/uncle and cousins}
				
				{great-grandparents and great-aunts/uncles => ASCENDANCE 3 AND DESCENDANCE 1}
				if allKin or (kt_greatGrandFather in relativeSet) or (kt_greatGrandMother in relativeSet) or (kt_grandAuntUncle in relativeSet) then begin
					{ASCENDANCE of grandMother 1}
					pGrandMother := LookingForRelative(pOfWhom, kt_grandMother, woman, pMother^.mother);
					if checkFalse (chk_kin_motherThatMustExist, pGrandMother = nil,
							[]) then breakOnFailure;
					ancestorsAndTheirOffspring(randomGenerator, kt_greatGrandFather, kt_greatGrandMother, kt_grandAuntUncle, pOfWhom, pGrandMother, pLastRelative, nbTotRelatives);
					posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
					{ASCENDANCE of grandMother 2}
					pGrandMother := LookingForRelative(pOfWhom, kt_grandMother, woman, pFather^.mother);
					if checkFalse (chk_kin_motherThatMustExist, pGrandMother = nil,
							[]) then breakOnFailure;
					ancestorsAndTheirOffspring(randomGenerator, kt_greatGrandFather, kt_greatGrandMother, kt_grandAuntUncle, pOfWhom, pGrandMother, pLastRelative, nbTotRelatives);
					posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
					{ASCENDANCE of grandFather 1}
					pGrandFather := LookingForRelative(pOfWhom, kt_grandFather, man, pMother^.father);
					if checkFalse (chk_kin_fatherThatMustExist, pGrandFather = nil,
							[]) then breakOnFailure;
					ancestorsAndTheirOffspring(randomGenerator, kt_greatGrandFather, kt_greatGrandMother, kt_grandAuntUncle, pOfWhom, pGrandFather, pLastRelative, nbTotRelatives);
					posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
					{ASCENDANCE of grandFather 2}
					pGrandFather := LookingForRelative(pOfWhom, kt_grandFather, man, pFather^.father);
					if checkFalse (chk_kin_fatherThatMustExist, pGrandFather = nil,
							[]) then breakOnFailure;
					ancestorsAndTheirOffspring(randomGenerator, kt_greatGrandFather, kt_greatGrandMother, kt_grandAuntUncle, pOfWhom, pGrandFather, pLastRelative, nbTotRelatives);
					posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
					
					{partners of biological great aunts/uncles and (great) first cousins once removed => LATERAL AND DESCENDANCE 2}
					if allKin or (kt_great_cousin_removed in relativeSet) then begin
						while calcStateMan(randomGenerator, kt_grandAuntUncle, kt_great_cousin_removed, pOfWhom, pLastRelative, nbTotRelatives) do
							  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
						while calcStateWoman(randomGenerator, kt_grandAuntUncle, kt_great_cousin_removed, pOfWhom, pLastRelative, nbTotRelatives) do
							  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
						{partners of (great) first cousins once removed and second cousins => DESCENDANCE 3}
						if allKin or (kt_second_cousin in relativeSet) then begin
							while calcStateMan(randomGenerator, kt_great_cousin_removed, kt_second_cousin, pOfWhom, pLastRelative, nbTotRelatives) do
								  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
							while calcStateWoman(randomGenerator, kt_great_cousin_removed, kt_second_cousin, pOfWhom, pLastRelative, nbTotRelatives) do
								  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
							{partners of second cousins and second cousins once removed => DESCENDANCE 4}
							if allKin or (kt_second_cousin_removed in relativeSet) then begin
								while calcStateMan(randomGenerator, kt_second_cousin, kt_second_cousin_removed, pOfWhom, pLastRelative, nbTotRelatives) do
									  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
								while calcStateWoman(randomGenerator, kt_second_cousin, kt_second_cousin_removed, pOfWhom, pLastRelative, nbTotRelatives) do
									  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
								{partners of second cousins once removed and second cousins twice removed => DESCENDANCE 5}
								if allKin or (kt_second_cousin_twice_removed in relativeSet) then begin
									while calcStateMan(randomGenerator, kt_second_cousin_removed, kt_second_cousin_twice_removed, pOfWhom, pLastRelative, nbTotRelatives) do
										  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
									while calcStateWoman(randomGenerator, kt_second_cousin_removed, kt_second_cousin_twice_removed, pOfWhom, pLastRelative, nbTotRelatives) do
										  posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
								end;
							end;
						end;
					end; {partners of biological great aunts/uncles and (great) first cousins once removed}
				end; {great-grandparents and great-aunts/uncles}
				{======}
			end; {grandparents and aunts/uncles}
		end; {parents and siblings}
	end;
	
	procedure calcKinship (randomGenerator: TRandomNumberGenerator; pEgo: pRelativeType; var nbTotRelatives: longint; relativeSet: KinSetType);
	var
		pPartner, pLastRelative: pRelativeType;
		allKin: boolean = false;
		egoHadUnion: boolean = false;
		//for debugging purpose
		indPartner, posInFamily, nbTotRelatives_init: longint;
	begin
		// we include all kin if relativeSet is empty
		allKin := relativeSet = [];
		{pEgo is always the start / head of the kinship linked list and pLastRelative is always the end / tail}
		{Observe that pEgo is normally the 'true' ego, but it can also be any other relative.
		In the case pEgo is not the 'true' ego, the kin will not be biological kin of ego and will not have
		pEgo as kinOf}
		{When we arrive here, pEgo has already, through procedure 'destiny', a sex, an age at death and an age at first union,
		if not single, all the descendants will also get a sex, age at death and age at first union if any,
		but all the ascendants have already that information pre computed}
	
		pLastRelative := tailOfRelativeList (pEgo);
		nbTotRelatives_init := nbTotRelatives;
{$IFDEF VerboseProfiler} timeProfile_start_proc('calcKinship'); {$ENDIF}
		{partner and children of pEgo => DESCENDANCE}
		if 	allKin or
				(kt_partner in relativeSet) or
				(kt_child in relativeSet) or
				(kt_grandChild in relativeSet) or
				(kt_greatGrandChild in relativeSet)
		then begin
			if	(calcStateMan(randomGenerator, pEgo^.typeOfKin, kt_child, pEgo, pLastRelative, nbTotRelatives) or
				calcStateWoman(randomGenerator, pEgo^.typeOfKin, kt_child, pEgo, pLastRelative, nbTotRelatives)) then
				// ego didn't enter into at least an union...
				egoHadUnion := pEgo^.nUnions > 0;
			posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
			if egoHadUnion then begin
				{partners of children and grandchildren => DESCENDANCE 2 & 3}
				getDescendance_2_and_3 (randomGenerator, pEgo, pLastRelative, nbTotRelatives, nbTotRelatives_init, posInFamily, relativeSet, allKin);
				{the partner's ancestors are needed only to find ego's decedents}
				if g_GENPARAM.PARTNER_DECEDENT.value and g_GENPARAM.INHERITANCE.value and g_GENPARAM.FIND_DECEDENTS.value
						and not g_GENPARAM.ALL_EGO_PARTNERS_GENEALOGY.value then begin

					// we have to reconstruct last partner's ancestry, because she/he can be a decedent
					ascendantsForLastPartner (randomGenerator, pEgo, pLastRelative, nbTotRelatives);
					posInFamily := pLastRelative^.indNumber - nbTotRelatives_init + 1;
				end;
				
				if g_GENPARAM.ALL_EGO_PARTNERS_GENEALOGY.value then begin
					for indPartner := 1 to pEgo^.nUnions do begin
						pPartner := getPartner (pEgo, indPartner);
						{partners of children and grandchildren THAT ARE NOT EGO's BLOOD KIN => DESCENDANCE 2 & 3}
						getDescendance_2_and_3 (randomGenerator, pPartner, pLastRelative, nbTotRelatives, nbTotRelatives_init, posInFamily, relativeSet, allKin);
						{ASCENDANCE}
						getAncestry (randomGenerator, pPartner, pLastRelative, nbTotRelatives, nbTotRelatives_init, posInFamily, relativeSet, allKin);
					end;
				end;
				
			end; // egoHadUnion
		end; {DESCENDANCE OF EGO}
		{ASCENDANCE}
		getAncestry (randomGenerator, pEgo, pLastRelative, nbTotRelatives, nbTotRelatives_init, posInFamily, relativeSet, allKin);
		{for all individuals: we create a link to their children.}
{$IFDEF VerboseProfiler} timeProfile_start_proc('linksParentsAndChildren'); {$ENDIF}
		linksParentsAndChildren (pEgo);
{$IFDEF VerboseProfiler} timeProfile_end_proc('linksParentsAndChildren'); {$ENDIF}
		{we assign an age at death and at union for kin who do not have one (but this should have been already done!!)}
{$IFDEF VerboseProfiler} timeProfile_start_proc('assignDestiny'); {$ENDIF}
		assignDestiny (randomGenerator, pEgo);
{$IFDEF VerboseProfiler} timeProfile_end_proc('assignDestiny'); {$ENDIF}
		computeYears (pEgo);
{$IFDEF VerboseProfiler} timeProfile_end_proc('calcKinship'); {$ENDIF}
{$IFDEF VerboseProfiler} timeProfile_start_proc('checkRelatives'); {$ENDIF}
if gRunFromIDE and g_GENPARAM.DEBUG.value then begin
	checkRelatives (pEgo, g_GENPARAM.DEBUG.value and not g_GENPARAM.MULTITHREADING.value);
end;
{$IFDEF VerboseProfiler} timeProfile_end_proc('checkRelatives'); {$ENDIF}
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
//		{the Spanish or the Catalan rules, chosen by COUNTRY_INHERITANCE_RULES inside the second algorithm}
		{the Spanish, Catalan, Swedish or Akan rules, chosen by COUNTRY_INHERITANCE_RULES inside the
		 second algorithm}
// <<< Claude 2026-11-27 end
		if g_GENPARAM.INHERITANCE.value then begin
{$IFDEF VerboseProfiler} timeProfile_start_proc('inheritance'); {$ENDIF}
			{the first algorithm is a cross-check of the second, which gives every result the program
			 writes; it follows the Spanish rules, and runs only with DEBUG}
			if g_GENPARAM.DEBUG.value and (g_GENPARAM.countryInheritance.value = inher_Spain) then begin
				lookForHeirs (pEgo);
				lookForInheritance (pEgo);
			end;
			// second algorithm: the heirs, the decedents and the shares written in the output files
			lookForHeirs_Spain (pEgo);
			lookForDecedents_Spain (pEgo);
{$IFDEF VerboseProfiler} timeProfile_end_proc('inheritance'); {$ENDIF}
		end;
		
{$IFDEF VerboseProfiler} timeProfile_start_proc('endCalcKinship'); {$ENDIF}
		calcCountSize (pEgo, false);
		giveEdStatus (randomGenerator, pEgo);
{$IFDEF VerboseProfiler} timeProfile_end_proc('endCalcKinship'); {$ENDIF}
	end;
	procedure simulFatherMother (randomGenerator: TRandomNumberGenerator; ageEgo: agesLife; out ageFather, ageMother: agesLife);
		var
			pEgo, pRelative: pRelativeType;
			age: longint;
			nbTotRelatives: longint = 0;
	begin
		pEgo := initKinshipTree (nbTotRelatives);
		destiny(randomGenerator, kt_ego, pEgo);
		if pEgo^.ageDeath >= ageEgo then
			begin
				calcFatherMother(randomGenerator, pEgo, nbTotRelatives);
				pRelative := LookingForRelative(pEgo, kt_mother, woman);
				if checkFalse (chk_kin_motherThatMustExist, pRelative = nil,
						[]) then breakOnFailure;
				age := pRelative^.ageAtBirthOfEgo + ageEgo;
				if age <= pRelative^.ageDeath then
					ageMother := age
				else
					ageMother := 0;
				pRelative := LookingForRelative(pEgo, kt_father, man);
				if checkFalse (chk_kin_fatherThatMustExist, pRelative = nil,
						[]) then breakOnFailure;
				age := pRelative^.ageAtBirthOfEgo + ageEgo;
				if age <= pRelative^.ageDeath then
					ageFather := age
				else
					ageFather := 0;
			end
		else
			if reportFailure (chk_kin_egoAgeAtDeathTooLow, []) then breakOnFailure;
		disposeKinship(pEgo);
	end;
	procedure initDataKinship(setAgesEgo: setAges);
	var
		typeOfKin: KinTypes;
		ageEgoInd: longint;
		ageEgo, ind, nbRelatives: longint;
		sexT: SexTotal;
        indState: StateTypes;
	begin
		gAgeFatherAgeSon[ageAtBirthFirst] := 0;
		gAgeFatherAgeSon[ageDeathFather] := 0;
		gAgeFatherAgeSon[ageAtUnionFirstChild] := 0;
		gAgeFatherAgeSon[numberCases] := 0;
		setLength (g_TotalBornKinship, 0);
		if g_GENPARAM.outputs_opt[res_kin_totalNumbers].value then begin
			setLength (g_TotalBornKinship,
				ord(high(KinTypes)) - ord(low(KinTypes)) + 1,
				ord(high(SexTotal)) - ord(low(SexTotal)) + 1,
				kMaxNumRelatives_extended - kTotal + 1);
			// not necessary, but just in case...
			for typeOfKin := kFirstKinInEnum to kLastKinInEnum do
				for ind := kTotal to kMaxNumRelatives_extended do
					for sexT := low(SexTotal) to high(SexTotal) do
						g_TotalBornKinship[ord(typeOfKin), ord(sexT), ind-kTotal] := 0;
				for ind := kTotal to kMaxNumRelatives_extended do
					for sexT := low(SexTotal) to high(SexTotal) do
						g_TotalBornKinship[ord(kt_total), ord(sexT), ind-kTotal] := 0;
		end;
		
		ageEgoInd := -1;
		for ageEgo in setAgesEgo do
		begin
			ageEgoInd := ageEgoInd + 1;
			for typeOfKin := kFirstKinInEnum to kt_total do
			begin
				for indState := low(StateTypes) to high(StateTypes) do
					for sexT := low(SexTotal) to high(SexTotal) do
						g_momEcAge[sexT, ageEgoInd, typeOfKin, indState] := 0.0;
				for nbRelatives := 0 to kMaxNumRelatives do begin
					g_distribKin[ageEgoInd, nbRelatives, typeOfKin] := 0.0;
					for sexT := low(SexTotal) to high(SexTotal) do begin
						g_distribKin_SurvEgo[sexT, ageEgoInd, nbRelatives, typeOfKin] := 0.0;
						g_distribBornKins_SurvEgo[sexT, ageEgoInd, nbRelatives, typeOfKin] := 0.0;
					end;
				end;
			end; {for typeOfKin := kFirstKinInEnum to kLastKinInEnum do}
		end;
	end;
	
	function currPartner (pRelative: pRelativeType; ageEgoRef: longint): StatusUnion;
	// check whether partner pRelative is currently in union with ego or a biological kin of ego, at age ageRef
	var
		ind: longint;
		pPartner: pRelativeType;
		ageAtStartOfUnion, ageAtEndOfUnion: double;
	begin
		result := su_none;
		with pRelative^ do begin
			for ind := 1 to nUnions do begin
				pPartner := getPartner (pRelative, ind);
				if pPartner <> nil then begin
					if (getPartner (pRelative, ind)^.typeOfKin = kinOf^.typeOfKin) then begin
						// found ego or the biological kin of ego
						ageAtStartOfUnion := getAgeUnion (pRelative, ind);
						ageAtEndOfUnion := getAgeEndUnion (pRelative, ind);
						if (ageAtEndOfUnion = kNotDefined) then
							// problem no age at end of union
							ageAtEndOfUnion := ageAtEndOfUnion;
						result := su_before;
						if (ageEgoRef + ageAtBirthOfEgo >= ageAtStartOfUnion) and (ageEgoRef + ageAtBirthOfEgo <= ageAtEndOfUnion) then
							result := su_inUnion
						else if (ageEgoRef + ageAtBirthOfEgo > ageAtEndOfUnion) then
							result := su_after;
						exit;
					end;
				end;
			end;
		end;
		// problem not found
		ind := ind;
	end;
	
	procedure addToTableKinship (pEgo: pRelativeType;
								sa: setAges;
								var tabKinshipAgeEgo: AgeEgo_arrayKinshipStruct;
								var numKinByAgeEgo: KinByAgeEgoStruct);
	var
		pRelative: pRelativeType;
		ageEgo, ageRef, ageEgoInd, ageDeathEgo, ageBirthRef, ageDeathRef: longint;
		ageInd: ageEgoInt;
		a: agesLife;
		aKinType: KinTypes;
		indCohort: longint;
		sexT: SexTotal;
		sexT_Ego: SexTotal;
        setSex: set of SexTotal;
        
		// kin by age and sex of ego
		nLivingKins: array [ageEgoInt, SexTotal, KinTypes] of longint;
		nBornKins: array [ageEgoInt, SexTotal, KinTypes] of longint;
		nBornKins_total: array [SexTotal, KinTypes] of longint;
		
		numKins_alive, numKins_born: longint;
		ageUnionStatus: StatusUnion;
		SelectAllKinsBorn: boolean = true;
		SelectKinsBornAndPossiblyAlive: boolean = false;
	begin
		for aKinType := low (KinTypes) to high (KinTypes) do
			for sexT := low (SexTotal) to high (SexTotal) do begin
				nBornKins_total [sexT, aKinType] := 0;
				for ageInd := low (ageEgoInt) to high (ageEgoInt) do begin
					nBornKins [ageInd, sexT, aKinType] := 0;
					nLivingKins [ageInd, sexT, aKinType] := 0;
				end;
			end;
		if pEgo^.gender = man then
			sexT_Ego := men
		else
			sexT_Ego := women;
		ageDeathEgo := trunc (pEgo^.ageDeath);
		for a := 0 to ageDeathEgo do begin
			InterlockedIncrement (numKinByAgeEgo[sexT_Ego, a, kt_ego]);
			InterlockedIncrement (numKinByAgeEgo[all, a, kt_ego]);
		end;
		// add ego to born kin count
		if (SelectAllKinsBorn) then begin
			if g_GENPARAM.outputs_opt[res_kin_totalNumbers].value then begin
				InterlockedIncrement (g_TotalBornKinship[ord(kt_ego), ord(sexT_Ego), kTotal-kTotal]);
				InterlockedIncrement (g_TotalBornKinship[ord(kt_ego), ord(all), kTotal-kTotal]);
			end;
			Inc (nBornKins_total[sexT_Ego, kt_ego]);
			Inc (nBornKins_total[all, kt_ego]);
		end;
		
		pRelative := pEgo^.nextRelative;
		while (pRelative <> nil) do begin
			with pRelative^ do begin
				aKinType := typeOfKin;
				if kinOf <> pEgo then
					// partners of biological kin like aunts/uncles are classified as 'non-bio'
					aKinType := kt_nonBio;
				if (SelectAllKinsBorn) then begin
					if g_GENPARAM.outputs_opt[res_kin_totalNumbers].value then begin
						InterlockedIncrement (g_TotalBornKinship[ord(aKinType), ord(sexT_Ego), kTotal-kTotal]);
						InterlockedIncrement (g_TotalBornKinship[ord(aKinType), ord(all), kTotal-kTotal]);
					end;
					Inc (nBornKins_total[sexT_Ego, aKinType]);
					Inc (nBornKins_total[all, aKinType]);
				end;
			
				// ageBirthRef is age of ego at birth of relative or 0 if the relative is born before ego
				ageBirthRef := max (0, - ageAtBirthOfEgo);
				// ageDeathRef is age of ego at death of relative or age at death ƒof ego if the relative died after
				ageDeathRef := min (ageDeathEgo, trunc (ageDeath - ageAtBirthOfEgo));
				if (ageDeathRef >= 0) and (ageBirthRef <= ageDeathRef) then begin
					if (typeOfKin <> kt_partner) then begin
	 					for a := ageBirthRef to ageDeathRef do begin
								InterlockedIncrement (numKinByAgeEgo[sexT_Ego, a, aKinType]);
								InterlockedIncrement (numKinByAgeEgo[all, a, aKinType]);
						end;
				   	end else begin
						for a := ageBirthRef to ageDeathRef do begin
							ageUnionStatus := currPartner (pRelative, a);
							if ageUnionStatus = su_inUnion then begin
								InterlockedIncrement (numKinByAgeEgo[sexT_Ego, a, aKinType]);
								InterlockedIncrement (numKinByAgeEgo[all, a, aKinType]);
							end else if ageUnionStatus = su_after then
								break;
						end;
					end;
				end;
			end;
			pRelative := pRelative^.nextRelative;
		end;
		
		ageEgoInd := -1;
		for ageEgo in sa do begin
			ageEgoInd := ageEgoInd + 1;
			InterlockedIncrement (tabKinshipAgeEgo[ageEgoInd, sexT_Ego, born, kt_ego, ageEgo]);
			InterlockedIncrement (tabKinshipAgeEgo[ageEgoInd, all, born, kt_ego, ageEgo]);
			if pEgo^.ageDeath >= ageEgo then
			begin
				// add ego to living kin count
				Inc (nBornKins [ageEgoInd, sexT_Ego, kt_ego]);
				Inc (nBornKins [ageEgoInd, all, kt_ego]);
				Inc (nLivingKins [ageEgoInd, sexT_Ego, kt_ego]);
				Inc (nLivingKins [ageEgoInd, all, kt_ego]);
				InterlockedIncrement (tabKinshipAgeEgo[ageEgoInd, sexT_Ego, alive, kt_ego, ageEgo]);
				InterlockedIncrement (tabKinshipAgeEgo[ageEgoInd, all, alive, kt_ego, ageEgo]);
				
				pRelative := pEgo^.nextRelative;
				while (pRelative <> nil) do begin
					with pRelative^ do begin
						aKinType := typeOfKin;
						if kinOf <> pEgo then
							// partners of biological kin like aunts/uncles are classified as 'non-bio'
							aKinType := kt_nonBio;
							
						ageRef := ageAtBirthOfEgo + ageEgo;
						
						// We have two different options to select birth of kin:
						// 1. Only the kin which are born at current age of ego and possibly still alive
						SelectKinsBornAndPossiblyAlive := (ageRef >= kMinAgeLife) and (ageRef <= kMaxAgeLife);
						// 2. Or all the birth of kin, regardless of their ages or whether they are alive during ego's life
						SelectAllKinsBorn := true;
						
						if (typeOfKin = kt_partner) and not (currPartner (pRelative, ageRef) = su_inUnion) then begin
							// if the partner is not currently in union with ego or a biological kin
							// she/he should not be added to the count of living kin
							// but we add her/him to the count of born kin
							if (SelectKinsBornAndPossiblyAlive) then begin
								InterlockedIncrement (tabKinshipAgeEgo[ageEgoInd, sexT_Ego, born, aKinType, ageRef]);
								InterlockedIncrement (tabKinshipAgeEgo[ageEgoInd, all, born, aKinType, ageRef]);
							end;
							pRelative := pRelative^.nextRelative;
							continue;
						end;
						if (SelectAllKinsBorn) then begin						
							Inc (nBornKins [ageEgoInd, sexT_Ego, aKinType]);
							Inc (nBornKins [ageEgoInd, all, aKinType]);
						end;
						if (SelectKinsBornAndPossiblyAlive) then
						begin
							InterlockedIncrement (tabKinshipAgeEgo[ageEgoInd, sexT_Ego, born, aKinType, ageRef]);
							InterlockedIncrement (tabKinshipAgeEgo[ageEgoInd, all, born, aKinType, ageRef]);
							if ((ageRef >= 0) and (ageRef <= ageDeath)) then begin
								Inc (nLivingKins [ageEgoInd, sexT_Ego, aKinType]);
								Inc (nLivingKins [ageEgoInd, all, aKinType]);
								InterlockedIncrement (tabKinshipAgeEgo[ageEgoInd, sexT_Ego, alive, aKinType, ageRef]);
								InterlockedIncrement (tabKinshipAgeEgo[ageEgoInd, all, alive, aKinType, ageRef]);
							end;
						end;
					end;
					pRelative := pRelative^.nextRelative;
				end;
			end else {pEgo^.ageDeath >= ageEgo}
if checkFalse (chk_kin_ageEgoAddToTableKinship, (ageEgo = 0),
		[]) then breakOnFailure;
		end; {ageEgo}
        setSex := [sexT_Ego, all];
		for aKinType := low (KinTypes) to high (KinTypes) do
			for sexT in setSex do begin
				numKins_born := min (kMaxNumRelatives_extended, nBornKins_total[sexT, aKinType]);
				if g_GENPARAM.outputs_opt[res_kin_totalNumbers].value then
					Inc (g_TotalBornKinship[ord(aKinType), ord(sexT), numKins_born-kTotal]);
			end;
		ageEgoInd := -1;
		for ageEgo in sa do begin
			ageEgoInd := ageEgoInd + 1;
			for aKinType := low (KinTypes) to high (KinTypes) do begin
				numKins_alive := min (kMaxNumRelatives, nLivingKins [ageEgoInd, all, aKinType]);
				g_distribKin [ageEgoInd, numKins_alive, aKinType] :=
					g_distribKin [ageEgoInd, numKins_alive, aKinType] + 1;
				if pEgo^.ageDeath >= ageEgo then begin
					numKins_alive := min (kMaxNumRelatives, nLivingKins [ageEgoInd, all, aKinType]);
					g_distribKin_SurvEgo [all, ageEgoInd, numKins_alive, aKinType] :=
						g_distribKin_SurvEgo [all, ageEgoInd, numKins_alive, aKinType] + 1;
					numKins_born := min (kMaxNumRelatives, nBornKins [ageEgoInd, all, aKinType]);
					g_distribBornKins_SurvEgo [all, ageEgoInd, numKins_born, aKinType] :=
						g_distribBornKins_SurvEgo [all, ageEgoInd, numKins_born, aKinType] + 1;
					if pEgo^.gender = man then begin
						numKins_alive := min (kMaxNumRelatives, nLivingKins [ageEgoInd, men, aKinType]);
						g_distribKin_SurvEgo [men, ageEgoInd, numKins_alive, aKinType] :=
							g_distribKin_SurvEgo [men, ageEgoInd, numKins_alive, aKinType] + 1;
						numKins_born := min (kMaxNumRelatives, nBornKins [ageEgoInd, men, aKinType]);
						g_distribBornKins_SurvEgo [men, ageEgoInd, numKins_born, aKinType] :=
							g_distribBornKins_SurvEgo [men, ageEgoInd, numKins_born, aKinType] + 1;
					end else begin
						numKins_alive := min (kMaxNumRelatives, nLivingKins [ageEgoInd, women, aKinType]);
						g_distribKin_SurvEgo [women, ageEgoInd, numKins_alive, aKinType] :=
							g_distribKin_SurvEgo [women, ageEgoInd, numKins_alive, aKinType] + 1;
						numKins_born := min (kMaxNumRelatives, nBornKins [ageEgoInd, women, aKinType]);
						g_distribBornKins_SurvEgo [women, ageEgoInd, numKins_born, aKinType] :=
							g_distribBornKins_SurvEgo [women, ageEgoInd, numKins_born, aKinType] + 1;
					end;
				end;
			end;
		end;
	end;
	
	// simulate the kinship of one ego
	function simulKinship (	randomGenerator: TRandomNumberGenerator;
                            yearOfBirthEgo: longint;
							var nbTotRelatives: longint ): pRelativeType;
	var
		pEgo: pRelativeType;
	begin
		result := nil;
		
		pEgo := initKinshipTree(nbTotRelatives);
		pEgo^.yearBirth := yearOfBirthEgo;
		destiny(randomGenerator, kt_ego, pEgo);
{$IFDEF VerboseProfiler} timeProfile_start_proc('calcKinship'); {$ENDIF}
		calcKinship(randomGenerator, pEgo, nbTotRelatives, gKinToSimulate);
{$IFDEF VerboseProfiler} timeProfile_end_proc('calcKinship'); {$ENDIF}
		result := pEgo;
	end;
	
	Constructor TSimulEgoTree.Create(pData: pEgoTreeData; ind: longint; maxNumTrees: longint);
	begin
		FreeOnTerminate := true;
		FAFinished := false;
		myExecuteIt := false; // this is the signal for real execution in procedure Execute
		myThreadNumber := ind;
		pMyData := pData;
		setLength (pMyEgos, maxNumTrees);
		myNumTreesStored := 0;
		myFailed := false;
		myErrorMessage := '';
		myRandomGenerator := TRandomNumberGenerator.Create (false);
		{seeded here, on the main thread. Seeding inside Execute used the RTL random(),
		 which is not thread safe: two threads could receive the same seed and then
		 generate identical sequences.}
		myRandomGenerator.initWithSeed (nextThreadSeed);
		inherited Create(false); // start execution now!
	end;
	Destructor TSimulEgoTree.Destroy();
	var
		ind: longint;
	begin
		inherited Destroy;
	end;
	procedure TSimulEgoTree.InitTrees (num: longint);
	var
		ind: longint;
	begin
        if pMyEgos = nil then
        begin
            memoWriteLn(['TSimulEgoTree.InitTrees failed as pMyEgos is nil, with: ', myNumTreesStored, ' trees']);
            exit;
        end;
        for ind := 0 to myNumTreesStored - 1 do
			disposeKinship(pMyEgos[ind]);
        myNumTreesStored := num;
		if (num > length (pMyEgos)) or (num = 0) then begin
			setLength (pMyEgos, num);
		end;
	end;
	
	procedure TSimulEgoTree.Terminate;
	begin
		// we have this in order to check in the debugger whether or not this procedure was correctly called,
		// even if we are computing in Execute
		inherited Terminate;
	end;
	
	function TSimulEgoTree.Simulate(numEgos: longint): boolean;
	begin
		tSetup := Now();
		result := false;
		if numEgos = 0 then begin
			FAFinished := true;
			result := true;
			exit;
		end;
		if FAFinished then begin
			ReadBarrier;
			FAFinished := false;
			myNumTreesStored := numEgos;
			WriteBarrier;
			myExecuteIt := true;
			result := true;
		end;
	end;

	function TSimulEgoTree.GetAFinished: boolean;
	begin
		result := FAFinished;
		ReadBarrier;
	end;
	
	procedure TSimulEgoTree.Execute;
	var
		ind: longint;
        ran: double;
	begin
		FAFinished := true;
		while not terminated do // we end the thread, calling procedure Terminate of this object
		begin
			if myExecuteIt then // this is the signal to start computing
			begin
				ReadBarrier;
 				myExecuteIt := false;
				tSetup := Now() - tSetup;
 				tCompute := Now();
				myTotalKinCount := 0;
		                ran := myRandomGenerator.alea0;
                if g_GENPARAM.DEBUG.value then
                	memoWriteLn (['TSimulEgoTree.Execute first random number: ', ran]);
				{an exception raised while the trees were simulated (an access violation, a
				 range check) ended the thread with FAFinished still false, and the main thread,
				 which waits for it, never returned: the run hung. It is now caught: the batch keeps
				 the trees completed before the failure, so that they can be disposed of, the error
				 is recorded for the main thread, and the batch is reported as finished in every
				 case.}
				ind := 0;
				try
					try
						self.initTrees (myNumTreesStored);
						for ind := 0 to myNumTreesStored - 1 do begin
							pMyEgos [ind] := simulKinship (myRandomGenerator, pMyData^.yearOfBirthEgo, myTotalKinCount);
						end;
					except
						on E: Exception do begin
							myFailed := true;
							myErrorMessage := E.ClassName + ': ' + E.Message;
							myNumTreesStored := ind;	{the trees 0 to ind - 1 are complete}
						end;
					end;
				finally
					tCompute := Now() - tCompute;
					WriteBarrier;
					FAFinished := true;
				end;
			end;
 		end;
	end;
	Procedure TSimulEgoTree.CleanUp();
	var
		ind: longint;
	begin
		self.InitTrees (0);
		myRandomGenerator.Destroy();
	end;
	
	function TSimulEgoTree.UpdateKinNumber (offsetNumber: longint): boolean;
	var
		pRelative: pRelativeType;
		ind, numRelatives: longint;
	begin
		result := false;
		if not FAFinished then exit;
		ReadBarrier;
		for ind := 0 to myNumTreesStored - 1 do begin
			pRelative := pMyEgos [ind];
			while pRelative <> nil do begin
				pRelative^.indNumber := pRelative^.indNumber + offsetNumber;
				pRelative := pRelative^.nextRelative;
			end;
		end;
		result := true;
	end;
	function UpdateKinNumber (obj: TSimulEgoTree; offsetNumber: longint): boolean;
	var
		pRelative: pRelativeType;
		ind: longint;
	begin
		result := false;
		for ind := 0 to obj.myNumTreesStored - 1 do begin
			pRelative := obj.pMyEgos [ind];
			while pRelative <> nil do begin
				pRelative^.indNumber := pRelative^.indNumber + offsetNumber;
				pRelative := pRelative^.nextRelative;
			end;
		end;
		result := true;
	end;
	function TSimulEgoTree.meanNumberOfKin: double;
	begin
		if myNumTreesStored > 0 then
			result := myTotalKinCount / myNumTreesStored
		else
			result := 0;
	end;
	Constructor TSimulEgoTreeCleanUp.Create(objs: arrayOfSimulEgoTree; nThreadsUsed: longint);
	begin
		FreeOnTerminate := false;
		myObjs := objs;
		myThreadsUsed := nThreadsUsed;
		inherited create(false);
	end;
	
	Destructor TSimulEgoTreeCleanUp.Destroy;
	begin
		inherited Destroy();
	end;
	
	procedure TSimulEgoTreeCleanUp.Execute;
	var
		indThread: longint;
	begin
		for indThread := 0 to myThreadsUsed - 1 do begin
			myObjs[indThread].CleanUp;
			myObjs[indThread].Terminate;
		end;
	end;
	procedure writeAgeFatherAgeSon;
	begin
		 if not g_GENPARAM.outputs_opt[res_kin_fathers_son].value then exit;
{age father, age child}
		bWriteLn (gOutFileKin, ['### Interesting relative ages of fathers and sons' +
				' (option ' + g_GENPARAM.outputs_opt[res_kin_fathers_son].name + ')']);
		if gAgeFatherAgeSon[numberCases] > 0.0 then
			begin
				gAgeFatherAgeSon[ageAtBirthFirst] := trunc (gAgeFatherAgeSon[ageAtBirthFirst] / gAgeFatherAgeSon[numberCases]);
				gAgeFatherAgeSon[ageAtBirthLast] := trunc (gAgeFatherAgeSon[ageAtBirthLast] / gAgeFatherAgeSon[numberCases]);
				gAgeFatherAgeSon[ageDeathFather] := trunc (gAgeFatherAgeSon[ageDeathFather] / gAgeFatherAgeSon[numberCases]);
				gAgeFatherAgeSon[ageAtUnionFirstChild] := trunc (gAgeFatherAgeSon[ageAtUnionFirstChild] / gAgeFatherAgeSon[numberCases]);
				gAgeFatherAgeSon[ageAtUnionLastChild] := trunc (gAgeFatherAgeSon[ageAtUnionLastChild] / gAgeFatherAgeSon[numberCases]);
				memoWriteLn([nbCases, gAgeFatherAgeSon[numberCases]]);
				memoWriteLn([fatherAatBofFirstSonToEnterUnion,
				gAgeFatherAgeSon[ageAtBirthFirst]]);
				memoWriteLn([fatherAatDwithAtleastOneSonToEnterUnion,
				gAgeFatherAgeSon[ageDeathFather]]);
				memoWriteLn([AoMFirstSonToEnterUnion,
				gAgeFatherAgeSon[ageAtUnionFirstChild]]);
				bWriteLn(gOutFileKin, [nbCases, tab, gAgeFatherAgeSon[numberCases]]);
				bWriteLn(gOutFileKin, [fatherAatBofFirstSonToEnterUnion, tab, gAgeFatherAgeSon[ageAtBirthFirst]]);
				bWriteLn(gOutFileKin, [fatherAatBofLastSonToEnterUnion, tab, gAgeFatherAgeSon[ageAtBirthLast]]);
				bWriteLn(gOutFileKin, [fatherAatDwithAtleastOneSonToEnterUnion, tab, gAgeFatherAgeSon[ageDeathFather]]);
				bWriteLn(gOutFileKin, [AatMFirstSonToEnterUnion, tab, gAgeFatherAgeSon[ageAtUnionFirstChild]]);
				bWriteLn(gOutFileKin, [AatMLastSonToEnterUnion, tab, gAgeFatherAgeSon[ageAtUnionLastChild]]);
			end;
	end;
	procedure survivalParents (randomGenerator: TRandomNumberGenerator; cohort: longint; writeAges, writeSurvival: boolean);
		var
			pDemReg: pStructDemographicRegimeSettings;
			ageSimpleEgo, ageFather, ageMother: agesLife;
			typeOfKin: KinTypes;
			individual, ind: longint;
			ageDiff: double;
			fatherMotherAgeDiff: array[kMinAgeLife..kMaxAgeLife, kt_father..kt_mother, 0..2] of double;
			LivingParents: array[kMinAgeLife..kMaxAgeLife, 0..2] of double;
	begin
		pDemReg := getCohort_p(cohort);
		
		if writeAges then
			begin
				gAgeFatherAgeSon[ageAtBirthFirst] := 0;
				gAgeFatherAgeSon[ageDeathFather] := 0;
				gAgeFatherAgeSon[ageAtUnionFirstChild] := 0;
				gAgeFatherAgeSon[numberCases] := 0;
			end;
		screenFileWriteLn(ParentsSurvival);
		for ageSimpleEgo := kMinAgeLife to kMaxAgeLife do
			begin
				memoWriteLn([EgoAge, ageSimpleEgo]);
				for ind := 0 to 2 do
					begin
						LivingParents[ageSimpleEgo, ind] := 0.0;
						for typeOfKin := kt_father to kt_mother do
							fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, ind] := 0.0;
					end;
				for individual := 1 to pDemReg^.lp[nEgoPar].value do
					begin
						ind := 0;
						simulFatherMother(randomGenerator, ageSimpleEgo, ageFather, ageMother);
						if ageFather > 0 then
							begin
								ind := ind + 1;
								ageDiff := ageFather - ageSimpleEgo;
								fatherMotherAgeDiff[ageSimpleEgo, kt_father, 0] := fatherMotherAgeDiff[ageSimpleEgo, kt_father, 0] + 1;
								fatherMotherAgeDiff[ageSimpleEgo, kt_father, 1] := fatherMotherAgeDiff[ageSimpleEgo, kt_father, 1] + ageDiff;
								fatherMotherAgeDiff[ageSimpleEgo, kt_father, 2] := fatherMotherAgeDiff[ageSimpleEgo, kt_father, 2] + ageDiff * ageDiff;
							end;
						if ageMother > 0 then
							begin
								ind := ind + 1;
								ageDiff := ageMother - ageSimpleEgo;
								fatherMotherAgeDiff[ageSimpleEgo, kt_mother, 0] := fatherMotherAgeDiff[ageSimpleEgo, kt_mother, 0] + 1;
								fatherMotherAgeDiff[ageSimpleEgo, kt_mother, 1] := fatherMotherAgeDiff[ageSimpleEgo, kt_mother, 1] + ageDiff;
								fatherMotherAgeDiff[ageSimpleEgo, kt_mother, 2] := fatherMotherAgeDiff[ageSimpleEgo, kt_mother, 2] + ageDiff * ageDiff;
							end;
						LivingParents[ageSimpleEgo, ind] := LivingParents[ageSimpleEgo, ind] + 1;
					end; {for individual := 1 to pDemReg^.lp[nEgoPar].value do}
				for typeOfKin := kt_father to kt_mother do
					begin
						if fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 0] > 0 then
							begin
								fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 1] := fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 1] / fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 0];
								fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 2] := sqrt(fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 2] / fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 0] - fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 1] * fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 1]);
								fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 0] := fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 0] / pDemReg^.lp[nEgoPar].value;
							end;
					end; {for typeOfKin := kt_father to kt_mother do}
				LivingParents[ageSimpleEgo, ind] := LivingParents[ageSimpleEgo, ind] / pDemReg^.lp[nEgoPar].value;
			end; {for ageSimpleEgo := kMinAgeLife to kMaxAgeLife do}
		if writeAges then
			writeAgeFatherAgeSon;
		if writeSurvival then
			begin
				cWriteLn(gOutFileKin, '### Statistics on kin');
				for typeOfKin := kt_father to kt_mother do
					begin
						bWriteLn(gOutFileKin, [str_kinship[typeOfKin], tab, meanNumber, tab, meanAgeDev, tab, sqAgeDev]);
						for ageSimpleEgo := kMinAgeLife to kMaxAgeLife do
							bWriteLn(gOutFileKin, [ageSimpleEgo, tab,
								fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 0], tab,
								fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 1], tab,
								fatherMotherAgeDiff[ageSimpleEgo, typeOfKin, 2]]);
					end;
				bWriteLn(gOutFileKin, [noLivRel, tab, oneLivRel, twoLivRel]);
				for ageSimpleEgo := kMinAgeLife to kMaxAgeLife do
					begin
						for ind := 0 to 2 do
							bWrite(gOutFileKin, [LivingParents[ageSimpleEgo, ind]]);
						cWriteLn(gOutFileKin);
					end;
			end;
	end;
	procedure writeTables (writeInfo: boolean);
	var
		ageEgoInd: longint;
		ageEgo: agesLife;
		age: longint;
		nbTotRelatives, nbRelatives, nbRelativesAge, nbRelativesBorn, nbRelativesBornAge: longint;
		ind: longint;
		typeOfKin: KinTypes;
		ageDiff: double;
		nEgos: array [SexTotal] of longint;
		aSexT: SexTotal;
		nbRelatives_calc: double = 0;
		tempDouble: double;
		relativeSet: kinSetType;
		
		outputTab: array of TVarRec;
		outputTabString: array of ShortString;
		lenOutputTab: longint;
	begin
		for ageEgo := kMinAgeLife to kMaxAgeLife do begin
			for aSexT := men to all do begin
				for typeOfKin in gKinToSimulate do begin
					g_NumKinByAgeEgo[g_nRuns_aggrKinship-1, aSexT, ageEgo, kt_total] :=
						g_NumKinByAgeEgo[g_nRuns_aggrKinship-1, aSexT, ageEgo, kt_total] +
						g_NumKinByAgeEgo[g_nRuns_aggrKinship-1, aSexT, ageEgo, typeOfKin];
				end;
			end;
		end;
		ageEgoInd := -1;
		for ageEgo in kSetAgesEgo do
		begin
			ageEgoInd := ageEgoInd + 1;
			for typeOfKin in gKinToSimulate do begin
				for aSexT := men to all do begin
					// total of each kin type for each reference age of ego
					for age := kMinAgeLife to kMaxAgeLife do begin
						gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, alive, typeOfKin, kMaxAgeLife + 1] :=
							gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, alive, typeOfKin, kMaxAgeLife + 1] +
							gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, alive, typeOfKin, age];
						gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, born, typeOfKin, kMaxAgeLife + 1] :=
							gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, born, typeOfKin, kMaxAgeLife + 1] +
							gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, born, typeOfKin, age];
					end;
					// total of kin for each age of life
					for age := kMinAgeLife to kMaxAgeLife + 1 do begin
						gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, alive, kt_total, age] :=
							gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, alive, kt_total, age] +
							gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, alive, typeOfKin, age];
						gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, born, kt_total, age] :=
							gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, born, kt_total, age] +
							gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, born, typeOfKin, age];
					end;
				end;
			end; {typeOfKin}
			for aSexT := low(SexTotal) to high(SexTotal) do begin
    			nEgos[aSexT] := gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, alive, kt_ego, ageEgo];
				for typeOfKin := kFirstKinInEnum to kLastKinInEnum do
				begin
					for age := kMinAgeLife to kMaxAgeLife do
					begin
						nbRelativesAge := gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, alive, typeOfKin, age];
						if nbRelativesAge > 0 then
						begin
							ageDiff := age - ageEgo;
							g_momEcAge[aSexT, ageEgoInd, typeOfKin, number] := g_momEcAge[aSexT, ageEgoInd, typeOfKin, number] + nbRelativesAge;
							g_momEcAge[aSexT, ageEgoInd, typeOfKin, value] := g_momEcAge[aSexT, ageEgoInd, typeOfKin, value] + ageDiff * nbRelativesAge;
							g_momEcAge[aSexT, ageEgoInd, typeOfKin, valueSquared] := g_momEcAge[aSexT, ageEgoInd, typeOfKin, valueSquared] + ageDiff * ageDiff * nbRelativesAge;
						end; {if nbRelativesAge > 0 then}
					end; {for age := kMinAgeLife to kMaxAgeLife do}
				end; {for typeOfKin := kFirstKinInEnum to grandChild do}
			end; {sexT}
			for aSexT := low(SexTotal) to high(SexTotal) do begin
				for typeOfKin := kFirstKinInEnum to kLastKinInEnum do
				begin
					if g_momEcAge[aSexT, ageEgoInd, typeOfKin, number] > 0 then
					begin
						g_momEcAge[aSexT, ageEgoInd, typeOfKin, value] := g_momEcAge[aSexT, ageEgoInd, typeOfKin, value] / g_momEcAge[aSexT, ageEgoInd, typeOfKin, number];
						tempDouble := g_momEcAge[aSexT, ageEgoInd, typeOfKin, valueSquared] /
													g_momEcAge[aSexT, ageEgoInd, typeOfKin, number] -
													g_momEcAge[aSexT, ageEgoInd, typeOfKin, value] *
													g_momEcAge[aSexT, ageEgoInd, typeOfKin, value];
												
						if tempDouble > 0 then
							g_momEcAge[aSexT, ageEgoInd, typeOfKin, valueSquared] := sqrt(tempDouble)
						else
							g_momEcAge[aSexT, ageEgoInd, typeOfKin, valueSquared] := 0;
						
						g_momEcAge[aSexT, ageEgoInd, typeOfKin, number] := g_momEcAge[aSexT, ageEgoInd, typeOfKin, number] / nEgos[aSexT];
					end;
				end; {typeOfKin}
			end; {sexT}
			for typeOfKin := kFirstKinInEnum to kt_nonBio do
				for nbRelatives := 0 to kMaxNumRelatives do begin
					g_distribKin[ageEgoInd, nbRelatives, kt_total] :=
						g_distribKin[ageEgoInd, nbRelatives, kt_total] + 
						g_distribKin[ageEgoInd, nbRelatives, typeOfKin];
					for aSexT := low (SexTotal) to high (SexTotal) do begin
						g_distribKin_SurvEgo[aSexT, ageEgoInd, nbRelatives, kt_total] :=
							g_distribKin_SurvEgo[aSexT, ageEgoInd, nbRelatives, kt_total] + 
							g_distribKin_SurvEgo[aSexT, ageEgoInd, nbRelatives, typeOfKin];
						g_distribBornKins_SurvEgo[aSexT, ageEgoInd, nbRelatives, kt_total] :=
							g_distribBornKins_SurvEgo[aSexT, ageEgoInd, nbRelatives, kt_total] + 
							g_distribBornKins_SurvEgo[aSexT, ageEgoInd, nbRelatives, typeOfKin];
					end;
				end;
		end; {ageEgo}
		{moments of the distribution of surviving relatives according to ego age}
		if writeInfo and g_GENPARAM.outputs_opt[res_kin_stats].value then
        begin
			fileScreenWriteLn(gOutFileKin, ['### Statistics on kin' +
								 ' (option ' + g_GENPARAM.outputs_opt[res_kin_stats].name + ')'], col_none, true, gWriteTableToScreen);
			for aSexT := low(SexTotal) to high(SexTotal) do
            begin
				fileScreenWriteLn(gOutFileKin, ['===> ', sSexTotal [aSexT]], col_none, true, gWriteTableToScreen);
				for typeOfKin := kt_ego to kt_total do
				begin
					if typeOfKin in gKinToSimulate then begin
						fileScreenWriteLn(gOutFileKin, [str_kinship[typeOfKin], tab, meanNumber, tab,
								meanAgeDev, tab, sqAgeDev], col_none, true, gWriteTableToScreen);
						ageEgoInd := -1;
						for ageEgo in kSetAgesEgo do
						begin
							ageEgoInd := ageEgoInd + 1;
							fileScreenWriteLn(gOutFileKin, [ageEgo, tab,
								g_momEcAge[aSexT, ageEgoInd, typeOfKin, number], tab,
								g_momEcAge[aSexT, ageEgoInd, typeOfKin, value], tab,
								g_momEcAge[aSexT, ageEgoInd, typeOfKin, valueSquared]], col_none, true, gWriteTableToScreen);
						end;
					end;
				end;
			end; {aSexT}
		end;
		{age father, age child}
		writeAgeFatherAgeSon;
		{distribution of the size of total and surviving kinship groups according to ego age}
		if writeInfo and g_GENPARAM.outputs_opt[res_kin_dist].value then begin
			bWriteLn (gOutFileKin, ['### Distribution of living kin numbers for all egos, alive or dead, by ego''s age' +
					' (option ' + g_GENPARAM.outputs_opt[res_kin_dist].name + ')']);
			for typeOfKin := kt_ego to kt_total do
			begin
				if (typeOfKin in gKinToSimulate) or (typeOfKin = kt_total) then begin
					bWrite(gOutFileKin, [nOf, str_kinship[typeOfKin]]);
					for ageEgo in kSetAgesEgo do
						bWrite(gOutFileKin, [tab, ageEgo]);
					cWriteLn(gOutFileKin);
					for nbRelatives := 0 to kMaxNumRelatives do
					begin
						bWrite(gOutFileKin, [nbRelatives]);
						for ageEgoInd := 0 to kMaxNbAgeEgo do
						begin
							bWrite(gOutFileKin, [tab, FloatToStrF (g_distribKin[ageEgoInd, nbRelatives, typeOfKin], ffFixed, 6, 0, gFormatSettings)]);
						end;
						cWriteLn(gOutFileKin);
					end; {for nbRelatives := 0 to kMaxNumRelatives do}
				end;
			end; {typeOfKin}
			
			cWriteLn (gOutFileKin, '### Distribution of living kin numbers for surviving egos, by ego''s age and sex');
			for aSexT := low(SexTotal) to high(SexTotal) do begin
				bWriteLn (gOutFileKin, ['===> ', sSexTotal [aSexT]]);
				for typeOfKin := kt_ego to kt_total do
				begin
					if (typeOfKin in gKinToSimulate) or (typeOfKin = kt_total) then begin
						bWrite(gOutFileKin, [nOf, str_kinship[typeOfKin]]);
						for ageEgo in kSetAgesEgo do
							bWrite(gOutFileKin, [tab, ageEgo]);
						cWriteLn(gOutFileKin);
						for nbRelatives := 0 to kMaxNumRelatives do
						begin
							bWrite(gOutFileKin, [nbRelatives]);
							for ageEgoInd := 0 to kMaxNbAgeEgo do
							begin
								bWrite(gOutFileKin, [tab, FloatToStrF (g_distribKin_SurvEgo[aSexT, ageEgoInd, nbRelatives, typeOfKin], ffFixed, 6, 0, gFormatSettings)]);
							end;
							cWriteLn(gOutFileKin);
						end; {for nbRelatives := 0 to kMaxNumRelatives do}
					end;
				end; {typeOfKin}
			end; {aSexT}
			cWriteLn (gOutFileKin, '### Distribution of born kin numbers for surviving egos, by ego''s age and sex');
			for aSexT := low(SexTotal) to high(SexTotal) do begin
				bWriteLn (gOutFileKin, ['===> ', sSexTotal [aSexT]]);
				for typeOfKin := kt_ego to kt_total do
				begin
					if (typeOfKin in gKinToSimulate) or (typeOfKin = kt_total) then begin
						bWrite(gOutFileKin, [nOf, str_kinship[typeOfKin]]);
						for ageEgo in kSetAgesEgo do
							bWrite(gOutFileKin, [tab, ageEgo]);
						cWriteLn(gOutFileKin);
						for nbRelatives := 0 to kMaxNumRelatives do
						begin
							bWrite(gOutFileKin, [nbRelatives]);
							for ageEgoInd := 0 to kMaxNbAgeEgo do
							begin
								bWrite(gOutFileKin, [tab, FloatToStrF (g_distribBornKins_SurvEgo[aSexT, ageEgoInd, nbRelatives, typeOfKin], ffFixed, 6, 0, gFormatSettings)]);
							end;
							cWriteLn(gOutFileKin);
						end; {for nbRelatives := 0 to kMaxNumRelatives do}
					end;
				end; {for typeOfKin := kt_father to kt_total do}
			end; {aSexT}
		end; {g_GENPARAM.outputs_opt[res_kin_dist]}
		if writeInfo and g_GENPARAM.outputs_opt[res_kin_reldist].value then begin
			bWriteLn (gOutFileKin, ['### Relative distribution of living kin numbers for surviving egos, by ego''s age' +
				 ' (option ' + g_GENPARAM.outputs_opt[res_kin_reldist].name + ')']);
				 
			for aSexT := low(SexTotal) to high(SexTotal) do begin
				bWriteLn (gOutFileKin, ['===> ', sSexTotal [aSexT]]);
				for typeOfKin := kt_partner to kt_total do
				begin
					if (typeOfKin in gKinToSimulate) or (typeOfKin = kt_total) then begin
						bWrite(gOutFileKin, [nOf, str_kinship[typeOfKin]]);
						for ageEgo in kSetAgesEgo do
							bWrite(gOutFileKin, [tab, ageEgo]);
						cWriteLn(gOutFileKin);
						for nbRelatives := 0 to kMaxNumRelatives do
						begin
							bWrite(gOutFileKin, [nbRelatives]);
							for ageEgoInd := 0 to kMaxNbAgeEgo do
							begin
                                if (g_distribKin_SurvEgo[aSexT, ageEgoInd, 1, kt_ego] > 0) then
									bWrite(gOutFileKin, [tab,
										g_distribKin_SurvEgo[aSexT, ageEgoInd, nbRelatives, typeOfKin] /
										g_distribKin_SurvEgo[aSexT, ageEgoInd, 1, kt_ego]])
                                else
                                    bWrite (gOutFileKin, [tab, 0.0]);
							end;
							cWriteLn(gOutFileKin);
						end; {for nbRelatives := 0 to kMaxNumRelatives do}
					end;
				end; {for typeOfKin := kt_father to kt_total do}
			end; {aSexT}
			
			bWriteLn (gOutFileKin, ['### Relative distribution of kin born among surviving egos, by ego''s age' +
				 ' (option ' + g_GENPARAM.outputs_opt[res_kin_reldist].name + ')']);
				 
			for aSexT := low(SexTotal) to high(SexTotal) do begin
				bWriteLn (gOutFileKin, ['===> ', sSexTotal [aSexT]]);
				for typeOfKin := kt_partner to kt_total do
				begin
					if (typeOfKin in gKinToSimulate) or (typeOfKin = kt_total) then begin
						bWrite(gOutFileKin, [nOf, str_kinship[typeOfKin]]);
						for ageEgo in kSetAgesEgo do
							bWrite(gOutFileKin, [tab, ageEgo]);
						cWriteLn(gOutFileKin);
						for nbRelatives := 0 to kMaxNumRelatives do
						begin
							bWrite(gOutFileKin, [nbRelatives]);
							for ageEgoInd := 0 to kMaxNbAgeEgo do
							begin
								if (g_distribBornKins_SurvEgo[aSexT, ageEgoInd, 1, kt_ego] > 0) then begin
									bWrite(gOutFileKin, [tab,
										g_distribBornKins_SurvEgo[aSexT, ageEgoInd, nbRelatives, typeOfKin] /
										g_distribBornKins_SurvEgo[aSexT, ageEgoInd, 1, kt_ego]]);
								end else bWrite(gOutFileKin, [tab, 0.0]);
							end;
							cWriteLn(gOutFileKin);
						end; {for nbRelatives := 0 to kMaxNumRelatives do}
					end;
				end; {for typeOfKin := kt_father to kt_total do}
			end {aSexT}
		end; {g_GENPARAM.outputs_opt[res_kin_reldist]}
		
		{age distribution of surviving ego's relatives}
		if writeInfo and g_GENPARAM.outputs_opt[res_kin_agedist].value then begin
			bWriteLn (gOutFileKin, ['### Age distribution of surviving ego''s relatives' +
				' (option ' + g_GENPARAM.outputs_opt[res_kin_agedist].name + ')']);
			for aSexT := men to all do
			begin
				bWriteLn(gOutFileKin, ['### Number of biological kin of surviving ', aSexT]);
				for typeOfKin := kt_ego to kt_total do
				begin
					if (typeOfKin in gKinToSimulate) or (typeOfKin = kt_total) then begin
						bWrite(gOutFileKin, ['age of ', str_kinship[typeOfKin]]);
						for ageEgo in kSetAgesEgo do
							bWrite(gOutFileKin, [tab, ageEgo]);
						cWriteLn(gOutFileKin);
						for age := kMinAgeLife to kMaxAgeLife do
						begin
							bWrite(gOutFileKin, [age]);
							for ageEgoInd := 0 to kMaxNbAgeEgo do
							begin
								bWrite(gOutFileKin, [tab, gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, alive, typeOfKin, age]]);
							end;
							cWriteLn(gOutFileKin);						
						end; {for age := kMinAgeLife to kMaxAgeLife do}
						cWrite(gOutFileKin, 'Total ');
						for ageEgoInd := 0 to kMaxNbAgeEgo do
						begin
							bWrite(gOutFileKin, [tab, gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd, aSexT, alive, typeOfKin, kMaxAgeLife + 1]]);
						end;
						cWriteLn(gOutFileKin);
					end;
				end; {for typeOfKin := kt_father to kt_grandChild do}
			end;
		end; {g_GENPARAM.outputs_opt[res_kin_agedist]}
		
		{Number of kin by age of ego}
		if writeInfo and g_GENPARAM.outputs_opt[res_kin_numByAge].value then begin
			bWriteLn (gOutFileKin, ['### Absolute numbers of kin by age of ego' +
				' (option ' + g_GENPARAM.outputs_opt[res_kin_numByAge].name + ')']);
			for aSexT := men to all do begin
				bWriteLn (gOutFileKin, ['For: ', aSexT]);
				bWrite (gOutFileKin, ['Age', tab]);
				for typeOfKin := kt_ego to kt_total do
					if (typeOfKin in gKinToSimulate) or (typeOfKin = kt_total) then
						bWrite (gOutFileKin, [str_kinship[typeOfKin], tab]);
				cWriteLn (gOutFileKin);
				for ageEgo := kMinAgeLife to kMaxAgeLife do begin
					bWrite (gOutFileKin, [ageEgo, tab]);
					for typeOfKin := kt_ego to kt_total do
						if (typeOfKin in gKinToSimulate) or (typeOfKin = kt_total) then
							bWrite (gOutFileKin, [g_NumKinByAgeEgo[g_nRuns_aggrKinship-1, aSexT, ageEgo, typeOfKin], tab]);
					cWriteLn (gOutFileKin);
				end;
			end;
			bWriteLn (gOutFileKin, ['### Mean number of kin by age of ego' +
				' (option ' + g_GENPARAM.outputs_opt[res_kin_numByAge].name + ')']);
			for aSexT := men to all do begin
				bWriteLn (gOutFileKin, ['For: ', aSexT]);
				bWrite (gOutFileKin, ['Age', tab]);
				for typeOfKin := kt_partner to kt_total do
					if (typeOfKin in gKinToSimulate) or (typeOfKin = kt_total) then
						bWrite (gOutFileKin, [str_kinship[typeOfKin], tab]);
				cWriteLn (gOutFileKin);
				for ageEgo := kMinAgeLife to kMaxAgeLife do begin
					bWrite (gOutFileKin, [ageEgo, tab]);
					for typeOfKin := kt_partner to kt_total do
						if (typeOfKin in gKinToSimulate) or (typeOfKin = kt_total) then begin
							if g_NumKinByAgeEgo[g_nRuns_aggrKinship-1, aSexT, ageEgo, kt_ego] > 0 then
								bWrite (gOutFileKin,
									[g_NumKinByAgeEgo[g_nRuns_aggrKinship-1, aSexT, ageEgo, typeOfKin] /
										g_NumKinByAgeEgo[g_nRuns_aggrKinship-1, aSexT, ageEgo, kt_ego]
									, tab])
							else
								bWrite (gOutFileKin, [0.0, tab]);
						end;
					cWriteLn (gOutFileKin);
				end;
			end;
		end; {g_GENPARAM.outputs_opt[res_kin_numByAge]}
		
		{born kinship}
		if writeInfo and g_GENPARAM.outputs_opt[res_kin_totalNumbers].value then begin
			lenOutputTab := (kMaxNumRelatives_extended + 1 + 2) * 2 - 1;
			SetLength (outputTab{%H-}, lenOutputTab);
			SetLength (outputTabString{%H-}, lenOutputTab);
			for ind := 0 to lenOutputTab - 1 do begin
				if (odd (ind)) then begin
					outputTab [ind].vtype := vtChar;
					outputTab [ind].vChar := tab;
				end else begin
					outputTab [ind].vtype := vtString;
					outputTab [ind].vString := @outputTabString [ind];
				end;
			end;
			outputTabString [0] := 'Kin' + copy(gBlanks, 1, 9);
			outputTabString [1] := tab;
			outputTabString [2] := ' Mean';
			outputTabString [3] := tab;
			for nbRelatives := 0 to kMaxNumRelatives_extended do begin
				if nbRelatives < 10 then
					outputTabString [4 + nbRelatives * 2] := copy(gBlanks, 1, 6) + IntToStr(nbRelatives)
				else
					outputTabString [4 + nbRelatives * 2] := copy(gBlanks, 1, 5) + IntToStr(nbRelatives);
				if (nbRelatives < kMaxNumRelatives_extended) then
					outputTabString [4 + nbRelatives * 2 + 1] := tab;
			end;
			fileScreenWriteLn (gOutFileKin, ['### Mean number and distribution of kin born, for all egos (alive or dead)'], col_none, true, gWriteTableToScreen);
			fileScreenWriteLn (gOutFileKin, outputTab, col_header, true, gWriteTableToScreen);
			for typeOfKin := kt_ego to kt_nonBio do
				if typeOfKin in gKinToSimulate then
					for nbRelatives := kTotal to kMaxNumRelatives_extended do
						for aSexT := men to all do
							g_TotalBornKinship[ord(kt_total), ord(aSexT), nbRelatives-kTotal] :=
								g_TotalBornKinship[ord(kt_total), ord(aSexT), nbRelatives-kTotal] +
								g_TotalBornKinship[ord(typeOfKin), ord(aSexT), nbRelatives-kTotal];
		
			for aSexT := men to all do begin
				fileScreenWriteLn (gOutFileKin, ['===> ', sSexTotal [aSexT]], col_none, true, gWriteTableToScreen);
		
				for typeOfKin := kt_ego to kt_total do
				begin
					if ((typeOfKin in gKinToSimulate) or (typeOfKin = kt_total)) then begin
						outputTabString [0] := str_kinship[typeOfKin];
						nbRelatives_calc := g_TotalBornKinship[ord(typeOfKin), ord(aSexT), kTotal-kTotal] / g_TotalBornKinship[ord(kt_ego), ord(aSexT), kTotal-kTotal];
						outputTabString [2] := FloatToStrF (nbRelatives_calc, fffixed, 6, 3, gFormatSettings);
						for nbRelatives := 0 to kMaxNumRelatives_extended do begin
							nbRelatives_calc := g_TotalBornKinship[ord(typeOfKin), ord(aSexT), nbRelatives-kTotal] / g_TotalBornKinship[ord(kt_ego), ord(aSexT), kTotal-kTotal];
							outputTabString [4 + nbRelatives * 2] := FloatToStrF (nbRelatives_calc, fffixed, 6, 3, gFormatSettings);
						end;
						fileScreenWriteLn (gOutFileKin, outputTab, col_table, true, gWriteTableToScreen);
					end;
				end;
			end;
			SetLength (outputTab, 0);
			SetLength (outputTabString, 0);
		end;
	end;
	
	procedure header_democare;
	begin
		if RP.wKey then bWrite (gOutFileIndivKin, ['key', comma]);
		if RP.wKey then bWrite (gOutFileIndivKin_link, ['key', comma]);
		bWriteLn (gOutFileIndivKin_link, ['id', comma, 'idLink', comma, 'linkType', comma, 'idFamily']);
		if g_GENPARAM.DEMOCARE_LARGE_FIELDS.value then begin
			bWriteLn (gOutFileIndivKin, ['idFamily', comma,'id', comma, 'sex', comma, 'age', comma, 'ageDef', comma,
			'status', comma, 'tickIn', comma, 'tickOut', comma, 'ego', comma, 'partnershipStatus',
			comma, 'cohort', comma, 'cohortRegDem', comma, 'relative', comma, 'byUnion',
			comma, 'ageAtTickZero', comma, 'nChildren']);
		end else begin
			bWriteLn (gOutFileIndivKin, ['idFamily', comma,'id', comma, 'sex', comma, 'age', comma, 'ageDef', comma,
			'status', comma, 'tickIn', comma, 'tickOut', comma, 'ego']);
		end;
	end;
	
	procedure header_EgoGenealogy (sep: char=comma);
	begin
		if RP.wKey then bWrite (gOutFileIndivKin, ['nKey', sep]);
		
		bWrite (gOutFileIndivKin, 	['Family', sep, 'id', sep, 'kinOf', sep, 'kinType', sep, 'kinType_kinOf', sep, 'sex',
									sep, 'idEgo', sep, 'idFather', sep, 'idMother', sep, 'nUnion', sep, 'idPartners']);
									
		if fieldEnabled (fn_yBirth) then bWrite (gOutFileIndivKin, [sep, 'yBirth']);
		if fieldEnabled (fn_mBirth) then bWrite (gOutFileIndivKin, [sep, 'mBirth']);
		if fieldEnabled (fn_yBirthFloat) then bWrite (gOutFileIndivKin, [sep, 'yBirthFloat']);
		if fieldEnabled (fn_yDeathFloat) then bWrite (gOutFileIndivKin, [sep, 'yDeathFloat']);
		if fieldEnabled (fn_nChildren) then bWrite (gOutFileIndivKin, [sep, 'nChildren']);
		if fieldEnabled (fn_birthOrder) then bWrite (gOutFileIndivKin, [sep, 'birthOrder']);
		if fieldEnabled (fn_ageRelEgo) then bWrite (gOutFileIndivKin, [sep, 'ageRelEgo']);
		if fieldEnabled (fn_ageDeath) then bWrite (gOutFileIndivKin, [sep, 'ageDeath']);
		if fieldEnabled (fn_ageUnion) then bWrite (gOutFileIndivKin, [sep, 'ageUnion']);
		if fieldEnabled (fn_ageEndUnion) then bWrite (gOutFileIndivKin, [sep, 'ageEndUnion']);
		if fieldEnabled (fn_causeEnd) then bWrite (gOutFileIndivKin, [sep, 'causeEndUnion']);
		if fieldEnabled (fn_ageMotherAtChildbirth) then bWrite (gOutFileIndivKin, [sep, 'ageMotherAtChildbirth']);
		if fieldEnabled (fn_ageFatherAtChildbirth) then bWrite (gOutFileIndivKin, [sep, 'ageFatherAtChildbirth']);
		if fieldEnabled (fn_status) then bWrite (gOutFileIndivKin, [sep, 'status']);
		if fieldEnabled (fn_cohortDemReg) then bWrite (gOutFileIndivKin, [sep, 'cohortDemReg']);
		if fieldEnabled (fn_motherUnionNumber) then bWrite (gOutFileIndivKin, [sep, 'motherUnionNumber']);
		if fieldEnabled (fn_heirs) then bWrite (gOutFileIndivKin, [sep, 'nHeirs']);
		if fieldEnabled (fn_idHeirs) then
			bWrite (gOutFileIndivKin, [sep, 'idHeirs']);
		if fieldEnabled (fn_shareHeirs) then bWrite (gOutFileIndivKin, [sep, 'share heirs']);
		if fieldEnabled (fn_kinHeirs) then bWrite (gOutFileIndivKin, [sep, 'typeKin heirs']);
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
		if fieldEnabled (fn_yearHeirs) then bWrite (gOutFileIndivKin, [sep, 'year heirs']);
// <<< Claude 2026-11-27 end
		if fieldEnabled (fn_decedents) then bWrite (gOutFileIndivKin, [sep, 'nDecedents']);
		if fieldEnabled (fn_idDecedents) then
			bWrite (gOutFileIndivKin, [sep, 'idDecedents']);
		if fieldEnabled (fn_shareInheritance) then bWrite (gOutFileIndivKin, [sep, 'share inheritances']);
		if fieldEnabled (fn_kinDecedents) then bWrite (gOutFileIndivKin, [sep, 'typeKin decedents']);
// >>> Claude 2026-11-27 start  KF-264 NEW-FEATURE
		if fieldEnabled (fn_yearDecedents) then bWrite (gOutFileIndivKin, [sep, 'year decedents']);
// <<< Claude 2026-11-27 end
		if g_GENPARAM.INHERITANCE.value and g_GENPARAM.DEBUG.value then begin
			bWrite (gOutFileIndivKin, [sep, 'nHeirs_1']);
			bWrite (gOutFileIndivKin, [sep, 'heirs_1']);	{the heirs of the first algorithm; 'heirs' is the column above}
			bWrite (gOutFileIndivKin, [sep, 'nHeirs_2']);
			bWrite (gOutFileIndivKin, [sep, 'heirs_2']);
			bWrite (gOutFileIndivKin, [sep, 'chkHeirs_2']);
			bWrite (gOutFileIndivKin, [sep, 'nInheritances_1']);
			bWrite (gOutFileIndivKin, [sep, 'inheritances_1']);
			bWrite (gOutFileIndivKin, [sep, 'shareInheritances_1']);
			bWrite (gOutFileIndivKin, [sep, 'nInheritances_2']);
			bWrite (gOutFileIndivKin, [sep, 'decedents_2']);
			bWrite (gOutFileIndivKin, [sep, 'shareDecs_2']);
			bWrite (gOutFileIndivKin, [sep, 'chkInheritances_2']);
		end;
		bWriteLn (gOutFileIndivKin, []);
	end;

	procedure header_GEDCOM (fname: string);
	{the header record of a GEDCOM 5.5.1 file and the submitter record it requires. The trailer,
	 0 TRLR, is written by individualKin_end when the file is closed}
	var
		y, m, d: word;
		nDays: longint;
	begin
		DecodeDate (Date, y, m, d);
		if IsLeapYear (y) then nDays := 366 else nDays := 365;
		bWriteLn (gOutFileIndivKin, ['0 HEAD']);
		bWriteLn (gOutFileIndivKin, ['1 SOUR KINFERT']);
		bWriteLn (gOutFileIndivKin, ['2 NAME KinFert']);
		bWriteLn (gOutFileIndivKin, ['1 DATE ', gedcomDate (y + (Date - EncodeDate (y, 1, 1) + 0.5) / nDays)]);
		bWriteLn (gOutFileIndivKin, ['1 SUBM @SUBM1@']);
		bWriteLn (gOutFileIndivKin, ['1 FILE ', ExtractFileName (fname)]);
		bWriteLn (gOutFileIndivKin, ['1 GEDC']);
		bWriteLn (gOutFileIndivKin, ['2 VERS 5.5.1']);
		bWriteLn (gOutFileIndivKin, ['2 FORM LINEAGE-LINKED']);
		bWriteLn (gOutFileIndivKin, ['1 CHAR UTF-8']);
		{CONT starts a new line of the note; CONC, which joins, would need a space kept at the
		 end of a line, and some programs remove it}
		bWriteLn (gOutFileIndivKin, ['1 NOTE Kinship networks simulated by KinFert, a microsimulation model.']);
		bWriteLn (gOutFileIndivKin, ['2 CONT The persons, dates and families are artificial.']);
		bWriteLn (gOutFileIndivKin, ['2 CONT Each network is a separate tree, whose surname is "Tree" and the number of the network.']);
		bWriteLn (gOutFileIndivKin, ['2 CONT The given name of a person is the kin type and the KinFert identifier.']);
		bWriteLn (gOutFileIndivKin, ['0 @SUBM1@ SUBM']);
		bWriteLn (gOutFileIndivKin, ['1 NAME KinFert']);
	end;
	
	function individualKin_openFile (fileFormat: Kinship_FileFormat; var fname: string; openFile: boolean = true): KinSetType;
	const
		ftype_democare = '_indKin.txt';
		ftype_link_democare = '_indKin_link.txt';
		ftype_EgoGenealogy = '_EgoGenealogy.csv';
		ftype_GEDCOM = '.ged';	{the extension genealogy programs expect}
		
	var
		fname_link: string;
		
		ftype, ftype_link: string;
		
	begin
		result := [kt_none];
		if not g_GENPARAM.OUTPUT_INDIVIDUAL_KINSHIP_INFO.value then exit;
			
		if fileFormat = out_DemoCare then begin
			ftype := ftype_democare;
			ftype_link := ftype_link_democare;
		end else if fileFormat = out_EgoGenealogy then begin
			ftype := ftype_EgoGenealogy;
			ftype_link := '';
		end else if fileFormat = out_GEDCOM then begin
			ftype := ftype_GEDCOM;
			ftype_link := '';
		end;
		
		fname := concat (g_FileName.value, ftype);
		if openFile then begin
			if ( not openFileOut(fname, 'gOUTFILEINDIVKIN', gOutFileIndivKin, kAsyncFalse) ) then
			begin
				screenFileWriteLn(concat('Problem opening file: ', fname));
				result := [kt_none];
				exit;
			end;
			if (fileFormat = out_DemoCare) then begin
				{a local name: fname must keep the name of the MAIN file, because the caller
				 uses it afterwards (individualKin_end zips it)}
				fname_link := concat (g_FileName.value, ftype_link);
				if ( not openFileOut(fname_link, 'gOUTFILEINDIVKIN_LINK', gOutFileIndivKin_link, kAsyncFalse) ) then
				begin
					screenFileWriteLn(concat('Problem opening file: ', fname_link));
					{the main file, already open, is closed with the failure of the link file}
					gOutFileIndivKin.Destroy;
					gOutFileIndivKin := nil;
					result := [kt_none];
					exit;
				end;
			end;
		end;
			
		if (fileFormat = out_DemoCare) then begin
			if openFile then header_democare;
			
			result := gKinToSimulate;
			
		end else if fileFormat = out_EgoGenealogy then begin
		
			if openFile then header_EgoGenealogy;
			result := gKinToSimulate;
			
		end else if fileFormat = out_GEDCOM then begin
		
			if openFile then header_GEDCOM (fname);
			result := gKinToSimulate;
		end;
	end {individualKin_openFile};
	function individualKin_init (fileFormat: Kinship_FileFormat; var fname: string; openFile: boolean = true): boolean;
	begin
		result := true;
		if not g_GENPARAM.OUTPUT_INDIVIDUAL_KINSHIP_INFO.value then exit;
		result := false;
		gKinToSimulate := individualKin_openFile(fileFormat, fname, openFile);
		if (gKinToSimulate = [kt_none]) then
			exit;
		memoWriteLn(['======================================================================']);
		memoWriteLn(['================== Writing individual genealogy file =================']);
		result := true;
	end;
	
	procedure individualKin_mid (indEgo, modEgo: longint;
									threadNum: longint;
									var stepEgos: longint;
									var timeForTrees: TDateTime;
									var nEgosSimulatedInTimeSlot: longint);
	var
		msElapsed: longint;
		nEgosPerSecond: double;
	begin
		if not g_GENPARAM.OUTPUT_INDIVIDUAL_KINSHIP_INFO.value then exit;
		while (indEgo >= stepEgos + modEgo) do begin
			stepEgos := stepEgos + modEgo;
			nEgosSimulatedInTimeSlot := indEgo - nEgosSimulatedInTimeSlot;
			msElapsed := DateTimeToMilliseconds (Now() - timeForTrees);
			{msElapsed is whole milliseconds and is 0 when less than one has passed}
			if (msElapsed > 0) then
				nEgosPerSecond := 1000 * nEgosSimulatedInTimeSlot / msElapsed
			else
				nEgosPerSecond := 0;
			if (threadNum = 0) then
            	memoWriteLn([stepEgos, indivs, ' (', nEgosPerSecond, ' trees per second)'])
            else
            	memoWriteLn([stepEgos, indivs, ' (Multithreaded: ', nEgosPerSecond, ' trees per second)']);
            timeForTrees := Now();
			nEgosSimulatedInTimeSlot := indEgo;
		end;
		flushIO;
	end;

	procedure checkKinship (pRel: pRelativeType; nKinsInTree: longint);
	{The network of one ego, walked once, from the IDE only (see the call). It counted the
	 relatives and tested nothing else: a father younger than his child passed, and a loop in
	 the list would not have ended. Each relative is now tested:
	   his place in the list, from his indNumber, which is ego's plus his position, so that a
	   relative listed twice or a list that does not end is reported;
	   his parents, born before him, and his mother alive at his birth (one month allowed for
	   the rounding of the years);
	   each of his unions, recorded also on the side of the partner.}
	var
		nKins, maxSteps, firstNumber, pos, u, v: longint;
		seen: array of boolean;
		pPartner: pRelativeType;
		found: boolean;
	begin
		if (pRel = nil) then exit;
		firstNumber := pRel^.indNumber;
		maxSteps := max (nKinsInTree, 0) + 1;
		SetLength (seen, maxSteps + 1);
		nKins := 0;
		while (pRel <> nil) and (nKins <= maxSteps) do begin
			Inc (nKins);
			with pRel^ do begin
				pos := indNumber - firstNumber;
				if (pos < 0) or (pos > maxSteps) or seen [pos] then begin
					if reportFailure (chk_kin_treeLinks, ['relative ', indNumber, ' is out of place or listed twice',
							' in the network of ego ', firstNumber]) then breakOnFailure;
				end else
					seen [pos] := true;
				if (father <> nil) and (yearBirth > 0) and (father^.yearBirth > 0) and
						(father^.yearBirth >= yearBirth) then
					if reportFailure (chk_kin_treeParentAge, ['father ', father^.indNumber, ' born ', father^.yearBirth,
							', child ', indNumber, ' born ', yearBirth]) then breakOnFailure;
				if (mother <> nil) and (yearBirth > 0) and (mother^.yearBirth > 0) then begin
					if (mother^.yearBirth >= yearBirth) then
						if reportFailure (chk_kin_treeParentAge, ['mother ', mother^.indNumber, ' born ', mother^.yearBirth,
								', child ', indNumber, ' born ', yearBirth]) then breakOnFailure;
					if (mother^.yearDeath > 0) and (mother^.yearDeath < yearBirth - 1.0 / 12.0) then
						if reportFailure (chk_kin_treeParentAge, ['mother ', mother^.indNumber, ' died ', mother^.yearDeath,
								', before her child ', indNumber, ' was born, ', yearBirth]) then breakOnFailure;
				end;
				for u := 1 to nUnions do begin
					pPartner := getPartner (pRel, u);
					if (pPartner = nil) then continue;
					found := false;
					for v := 1 to pPartner^.nUnions do
						if (getPartner (pPartner, v) = pRel) then begin
							found := true;
							break;
						end;
					if not found then
						if reportFailure (chk_kin_treeUnionReciprocal, ['relative ', indNumber, ', union ', u,
								', partner ', pPartner^.indNumber]) then breakOnFailure;
				end;
			end;
			pRel := pRel^.nextRelative;
		end;
		if (pRel <> nil) then begin
			if reportFailure (chk_kin_treeLinks, ['the list of relatives of ego ', firstNumber,
					' goes on beyond ', maxSteps, ' relatives']) then breakOnFailure;
		end else if (nKins <> nKinsInTree) then
			if reportFailure (chk_kin_relativesCount, [nKins, ' relatives found, ', nKinsInTree, ' counted']) then breakOnFailure;
	end;
	
	procedure individualKin_end (fileFormat: Kinship_FileFormat; indFamily, nIndividuals: longint; fname: string;
								 closeIt: boolean = true);
	{closeIt is FALSE for every cohort except the last one: the individual file is opened
	 once, on the first cohort, and must stay open until the last cohort has been written.}
	var
		tStart: TDateTime;  // Begin and end of measurement, and difference
		iHours, iMinutes, iSeconds, iMilliseconds: Word;  // Time components
	begin
		if not g_GENPARAM.OUTPUT_INDIVIDUAL_KINSHIP_INFO.value then exit;
		if not closeIt then begin
			flushIO;
			exit;
		end;
		if (fileFormat = out_GEDCOM) then
			bWriteLn (gOutFileIndivKin, ['0 TRLR']);
		gOutFileIndivKin.myCloseFile;
		if (fileFormat = out_DemoCare) then
			gOutFileIndivKin_link.myCloseFile;
		memoWriteLn(['========== Num families written: ', indFamily, ', num individuals: ', nIndividuals, ' ==========']);
		memoWriteLn(['======================================================================']);
		if (g_GENPARAM.ZIP_INDIVIDUAL.value) then
		begin
			tStart := Now();
			memoWriteLn( ['zipping genealogies file...'] );
			zipIt (gPathToResult + fname);
            stopTime (tStart, '===== zipping genealogies file lasted: ');
		end;
	end;
	{FALSE when the individual file could not be opened or an
	 exception stopped the writing of the tables. run_all went on and the run was reported as
	 finished, with incomplete output.}
	procedure addDemoKinScript (sl: TStringList);
	{the R script, line by line; the fields between double braces are filled in by the caller}
	begin
		sl.Add ('# DemoKin with the rates of the KinFert run {{NAME}} (cohort of egos {{COHORT}}), written by');
		sl.Add ('# KinFert on {{DATE}}. The population of the run is stable: the rates are constant.');
		sl.Add ('#');
		sl.Add ('# Files of this folder:');
		sl.Add ('#   rates_age.csv         by single year of age 0 to {{MAXAGE}}: exposure (woman-years) and births');
		sl.Add ('#                         (both sexes) of the {{NEGOS}} female egos of the run, fx = births / exposure,');
		sl.Add ('#                         and the survival probabilities px = l(x+1)/l(x) of the life tables KinFert');
		sl.Add ('#                         used for women and men (px = 0 at the last age, which closes the table)');
		sl.Add ('#   rates_age_parity.csv  the same exposure and births by age and parity (0 to 5, the last open):');
		sl.Add ('#                         mx = births / exposure, births per woman-year at that parity');
		sl.Add ('#   info.txt              summary of the run and of these rates');
		sl.Add ('#');
		sl.Add ('# Two models of DemoKin are run on the same rates:');
		sl.Add ('#   - the age model of Caswell (2019), kin(), with fx and the proportion of girls at birth;');
		sl.Add ('#   - the age by parity model of Caswell (2020), kin_multi_stage(..., parity = TRUE), with the');
// >>> Claude 2026-11-30 start  KF-269 FIXED-MEDIUM
//		sl.Add ('#     probabilities of a birth in the year u = m / (1 + 0.5 m) (Caswell 2020, equation 37),');
//		sl.Add ('#     daughters f = pf * u, the same survival at every parity, and all births to age 0.');
		sl.Add ('#     probabilities of a birth in the year u = m / (1 + 0.5 m) (Caswell 2020, equation 37), scaled');
		sl.Add ('#     age by age so that the model has the births of the age rates (see section 2), daughters');
		sl.Add ('#     f = pf * u, the same survival at every parity, and all births to age 0.');
// <<< Claude 2026-11-30 end
		sl.Add ('# Results: demokin_age.csv and demokin_parity.csv, the numbers of living and dead kin by age of');
		sl.Add ('# ego and type of kin. Run with Rscript from this folder, or source it in RStudio.');
		sl.Add ('');
		sl.Add ('library(DemoKin)');
		sl.Add ('');
		sl.Add ('# folder of this script, from Rscript, from RStudio, or the working directory');
		sl.Add ('local({');
		sl.Add ('  f <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))');
		sl.Add ('  d <- if (length(f) == 1) dirname(normalizePath(f)) else');
		sl.Add ('    tryCatch(dirname(rstudioapi::getActiveDocumentContext()$path), error = function(e) "")');
		sl.Add ('  if (nzchar(d) && file.exists(file.path(d, "rates_age.csv"))) setwd(d)');
		sl.Add ('})');
		sl.Add ('if (!file.exists("rates_age.csv")) stop("run this script from the folder of rates_age.csv")');
		sl.Add ('');
		sl.Add ('pf <- {{PF}}          # proportion of girls at birth used by KinFert');
		sl.Add ('outputKin <- c("ggm", "gm", "m", "d", "gd", "ggd", "os", "ys", "oa", "ya", "coa", "cya", "nos", "nys")');
		sl.Add ('');
		sl.Add ('');
		sl.Add ('# ==== 1. Age model (Caswell 2019) ====');
		sl.Add ('');
		sl.Add ('a  <- read.csv("rates_age.csv")');
		sl.Add ('px <- a$px_women');
		sl.Add ('fx <- a$fx');
		sl.Add ('cat(sprintf("TFR %.3f, female e0 %.2f\n", sum(fx), sum(c(1, cumprod(px))[seq_along(px)]) - 0.5))');
		sl.Add ('ageModel <- kin(p = px, f = fx, time_invariant = TRUE, birth_female = pf, output_kin = outputKin)');
		sl.Add ('write.csv(ageModel$kin_summary, "demokin_age.csv", row.names = FALSE)');
		sl.Add ('');
		sl.Add ('');
		sl.Add ('# ==== 2. Age by parity model (Caswell 2020) ====');
		sl.Add ('');
		sl.Add ('r <- read.csv("rates_age_parity.csv")');
		sl.Add ('ages    <- sort(unique(r$age))');
		sl.Add ('nAges   <- length(ages)');
		sl.Add ('nStages <- max(r$parity) + 1');
		sl.Add ('m <- matrix(0, nAges, nStages)');
		sl.Add ('m[cbind(match(r$age, ages), r$parity + 1)] <- r$mx');
// >>> Claude 2026-11-30 start  KF-269 FIXED-MEDIUM
//		sl.Add ('u <- pmin(m / (1 + 0.5 * m), 1)');
		sl.Add ('# Yearly probabilities of a birth by age and parity. The conversion u = m / (1 + 0.5 m) (Caswell');
		sl.Add ('# 2020, equation 37) supposes that a woman who reaches a parity during the year can give birth');
		sl.Add ('# again within the same year, which the birth intervals of KinFert do not allow: with it alone, the');
		sl.Add ('# model lost 12 to 14 per cent of the births of the age rates (KDS_1898 and KDS_1740). The');
		sl.Add ('# probabilities are therefore scaled, age by age, so that a cohort of women has the births fx of');
		sl.Add ('# the age rates at every age; the ratios between parities at each age are kept.');
		sl.Add ('u  <- pmin(m / (1 + 0.5 * m), 1)');
		sl.Add ('fx <- a$fx[match(ages, a$age)]');
		sl.Add ('p  <- c(1, rep(0, nStages - 1))                       # parity distribution of the cohort at age x');
		sl.Add ('tfrParity <- 0');
		sl.Add ('for (i in seq_len(nAges)) {');
		sl.Add ('  expected <- sum(u[i, ] * p)');
		sl.Add ('  if (expected > 0) u[i, ] <- pmin(u[i, ] * fx[i] / expected, 1)');
		sl.Add ('  b <- u[i, ] * p');
		sl.Add ('  tfrParity <- tfrParity + sum(b)');
		sl.Add ('  p <- p - b');
		sl.Add ('  p[-1] <- p[-1] + b[-nStages]');
		sl.Add ('  p[nStages] <- p[nStages] + b[nStages]                # the last parity class is open');
		sl.Add ('}');
		sl.Add ('cat(sprintf("Age by parity model: total fertility %.3f, age rates %.3f\n", tfrParity, sum(fx)))');
// <<< Claude 2026-11-30 end
		sl.Add ('U <- lapply(seq_len(nAges), function(i) {');
		sl.Add ('  M <- diag(nStages)                                  # the last parity class is open');
		sl.Add ('  for (k in seq_len(nStages - 1)) {');
		sl.Add ('    M[k, k]     <- 1 - u[i, k]');
		sl.Add ('    M[k + 1, k] <- u[i, k]');
		sl.Add ('  }');
		sl.Add ('  M');
		sl.Add ('})');
		sl.Add ('f <- u * pf                                           # daughters per woman');
		sl.Add ('D <- matrix(px, nAges, nStages)                       # survival does not depend on parity');
		sl.Add ('H <- matrix(0, nAges, nStages)');
		sl.Add ('H[1, ] <- 1                                           # all births at age 0');
		sl.Add ('parityModel <- kin_multi_stage(U = U, f = f, D = D, H = H, birth_female = 1, parity = TRUE,');
		sl.Add ('                               output_kin = outputKin)');
		sl.Add ('write.csv(parityModel, "demokin_parity.csv", row.names = FALSE)');
		sl.Add ('');
		sl.Add ('');
		sl.Add ('# ==== 3. Living kin at a few ages of ego, both models ====');
		sl.Add ('');
		sl.Add ('s1 <- ageModel$kin_summary');
		sl.Add ('p1 <- stats::aggregate(living ~ age_focal + kin, data = parityModel, FUN = sum)');
		sl.Add ('for (age in c(0, 30, 65)) {');
		sl.Add ('  x <- merge(s1[s1$age_focal == age, c("kin", "count_living")],');
		sl.Add ('             p1[p1$age_focal == age, c("kin", "living")], by = "kin")');
		sl.Add ('  names(x) <- c("kin", "age_model", "parity_model")');
		sl.Add ('  cat("\nLiving kin at age", age, "of ego\n")');
		sl.Add ('  print(x, digits = 3, row.names = FALSE)');
		sl.Add ('}');
	end;

	procedure addSocsimScript (sl: TStringList);
	{the R script, line by line; the fields between double braces are filled in by the caller}
	begin
		sl.Add ('# Socsim with the rates of the KinFert run {{NAME}} (cohort of egos {{COHORT}}), written by');
		sl.Add ('# KinFert on {{DATE}}. The population of the run is stable: the rates are constant.');
		sl.Add ('#');
		sl.Add ('# Files of this folder:');
		sl.Add ('#   {{NAME}}.sup     supervisory file: one segment of {{DURATION}} months, no marriage, father');
		sl.Add ('#                    drawn at random, no minimum birth interval (bint 0), no heterogeneity of');
		sl.Add ('#                    fertility (hetfert 0)');
// >>> Claude 2026-11-30 start  KF-268 NEW-FEATURE
		sl.Add ('#   {{NAME}}_het.sup the same with a minimum birth interval of 12 months (bint 12; Socsim raises');
		sl.Add ('#                    the rates to keep the fertility) and heterogeneous fertility (hetfert 1: each');
		sl.Add ('#                    woman has a multiplier of her rates, mean 1, coefficient of variation 0.64)');
// <<< Claude 2026-11-30 end
		sl.Add ('#   rates/fert       monthly birth rates of women, fx / 12, fx being the births of both sexes per');
		sl.Add ('#                    woman-year of the female egos of the run (all women, in union or not)');
		sl.Add ('#   rates/mort       monthly death probabilities 1 - px^(1/12) of the KinFert life tables, women');
		sl.Add ('#                    and men; everyone dies within the last age, {{MAXAGE}}');
		sl.Add ('#   rates/marriage   no marriage (zero rates)');
		sl.Add ('#   rates_age.csv    the same rates by single year of age, used below for the initial population');
		sl.Add ('# Each line "y m r" of a Socsim rate file gives the rate r up to the upper bound of y years and m');
		sl.Add ('# months: the rate of age x is written on the line "x+1 0", so that Socsim applies it at age x.');
		sl.Add ('#');
		sl.Add ('# This script writes the initial population presim.opop (a stable population with these rates,');
// >>> Claude 2026-11-30 start  KF-268 NEW-FEATURE
//		sl.Add ('# about initialSize persons) and presim.omar (no marriage), then runs Socsim with rsocsim:');
		sl.Add ('# about initialSize persons) and presim.omar (no marriage), then runs Socsim with rsocsim on each');
		sl.Add ('# of the two supervisory files, from the same initial population:');
// <<< Claude 2026-11-30 end
		sl.Add ('#   remotes::install_github("MPIDR/rsocsim")');
		sl.Add ('# Run it with Rscript from this folder, or source it in RStudio.');
		sl.Add ('');
		sl.Add ('seed        <- 600');
		sl.Add ('initialSize <- 20000');
		sl.Add ('');
		sl.Add ('local({');
		sl.Add ('  f <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))');
		sl.Add ('  d <- if (length(f) == 1) dirname(normalizePath(f)) else');
		sl.Add ('    tryCatch(dirname(rstudioapi::getActiveDocumentContext()$path), error = function(e) "")');
		sl.Add ('  if (nzchar(d) && file.exists(file.path(d, "rates_age.csv"))) setwd(d)');
		sl.Add ('})');
		sl.Add ('if (!file.exists("rates_age.csv")) stop("run this script from the folder of rates_age.csv")');
		sl.Add ('');
		sl.Add ('pf <- {{PF}}          # proportion of girls at birth used by KinFert');
		sl.Add ('a  <- read.csv("rates_age.csv")');
		sl.Add ('');
		sl.Add ('');
		sl.Add ('# ==== 1. Initial population ====');
		sl.Add ('');
		sl.Add ('# stable population by single year of age, by projection of a stationary population');
		sl.Add ('stablePopulation <- function(fx, px_w, px_m, years = 200, initialPop = 20000, pFemale = 0.488) {');
		sl.Add ('  nAges <- length(px_w)');
		sl.Add ('  w <- pFemale * initialPop * c(1, cumprod(px_w[-nAges]))');
		sl.Add ('  m <- (1 - pFemale) * initialPop * c(1, cumprod(px_m[-nAges]))');
		sl.Add ('  for (y in seq_len(years)) {');
		sl.Add ('    b <- sum(w * fx, na.rm = TRUE)');
		sl.Add ('    w <- c(b * pFemale, w[-nAges] * px_w[-nAges])');
		sl.Add ('    m <- c(b * (1 - pFemale), m[-nAges] * px_m[-nAges])');
		sl.Add ('  }');
		sl.Add ('  data.frame(age = 0:(nAges - 1), women = w, men = m)');
		sl.Add ('}');
		sl.Add ('');
		sl.Add ('# Socsim population (opop format) with the age and sex structure of a stable population;');
		sl.Add ('# dates of birth in months, a person of age x born in the year yBirth - x, yBirth being at least');
		sl.Add ('# the oldest age so that every date of birth is positive');
		sl.Add ('socsimStablePop <- function(popWomen, popMen, initPop = 20000, yBirth = length(popWomen)) {');
		sl.Add ('  tot <- sum(popWomen) + sum(popMen)');
		sl.Add ('  nW  <- round(popWomen * initPop / tot)');
		sl.Add ('  nM  <- round(popMen * initPop / tot)');
		sl.Add ('  ages <- seq_along(nW) - 1');
		sl.Add ('  one <- function(n, fem) {');
		sl.Add ('    x <- rep(ages, n)');
		sl.Add ('    data.frame(fem = fem, dob = (yBirth - x + 1) * 12 + sample(1:12, length(x), replace = TRUE))');
		sl.Add ('  }');
		sl.Add ('  x <- rbind(one(nW, 1), one(nM, 0))');
		sl.Add ('  x <- x[order(-x$dob), ]');
		sl.Add ('  data.frame(pid = seq_len(nrow(x)), fem = x$fem, group = 1, nev = 0, dob = x$dob,');
		sl.Add ('             mom = 0, pop = 0, nesibm = 0, nesibp = 0, lborn = 0, marid = 0,');
		sl.Add ('             mstat = 0, dod = 0, fmult = 0)');
		sl.Add ('}');
		sl.Add ('');
		sl.Add ('set.seed(seed)');
		sl.Add ('st   <- stablePopulation(a$fx, a$px_women, a$px_men, pFemale = pf)');
// >>> Claude 2026-11-30 start  KF-269 FIXED-MEDIUM
		sl.Add ('# The initial population is made large enough that about targetEgoWomen women are born in the');
		sl.Add ('# years where compare_kin_models.R takes its egos, 100 to 200 years after the start. Below');
		sl.Add ('# replacement the population falls fast (KDS_2100: by a factor of about 30 in 200 years, with');
		sl.Add ('# fewer than 600 births left in those years from 20,000 persons), so the size follows the growth');
		sl.Add ('# of the population that these rates imply, between 20,000 and 1,000,000 persons.');
		sl.Add ('womenBornPerPerson <- function(st, fx, px_w, px_m, pFemale, from = 100, to = 200) {');
		sl.Add ('  tot <- sum(st$women) + sum(st$men)');
		sl.Add ('  w <- st$women / tot');
		sl.Add ('  m <- st$men / tot');
		sl.Add ('  n <- length(w)');
		sl.Add ('  born <- 0');
		sl.Add ('  for (y in seq_len(to)) {');
		sl.Add ('    b <- sum(w * fx, na.rm = TRUE)');
		sl.Add ('    if (y > from) born <- born + b * pFemale');
		sl.Add ('    w <- c(b * pFemale, w[-n] * px_w[-n])');
		sl.Add ('    m <- c(b * (1 - pFemale), m[-n] * px_m[-n])');
		sl.Add ('  }');
		sl.Add ('  born');
		sl.Add ('}');
		sl.Add ('targetEgoWomen <- 15000');
		sl.Add ('initialSize <- round(targetEgoWomen / womenBornPerPerson(st, a$fx, a$px_women, a$px_men, pf))');
		sl.Add ('initialSize <- min(max(initialSize, 20000), 1000000)');
// <<< Claude 2026-11-30 end
		sl.Add ('opop <- socsimStablePop(st$women, st$men, initPop = initialSize)');
		sl.Add ('utils::write.table(opop, "presim.opop", row.names = FALSE, col.names = FALSE)');
		sl.Add ('writeLines(character(0), "presim.omar")');
		sl.Add ('cat("Initial population:", nrow(opop), "persons written to presim.opop\n")');
		sl.Add ('');
		sl.Add ('');
		sl.Add ('# ==== 2. Socsim ====');
		sl.Add ('');
		sl.Add ('if (!requireNamespace("rsocsim", quietly = TRUE)) {');
		sl.Add ('  stop("rsocsim is not installed: remotes::install_github(\"MPIDR/rsocsim\")")');
		sl.Add ('}');
// >>> Claude 2026-11-30 start  KF-267 FIXED-MEDIUM, KF-268 NEW-FEATURE, KF-269 FIXED-MEDIUM
//		sl.Add ('rsocsim::socsim(getwd(), "{{NAME}}.sup", as.character(seed))');
		{KF-267: on a Mac, in a Google Drive folder, Socsim left result.opop empty in every run longer
		 than a few seconds (KDS_1740, 1867, 1898 of 30 November 2026): the file is created when the
		 run starts and written when it ends. The script now runs Socsim in a temporary folder and
		 copies the results back. KF-268: it runs the two supervisory files in turn, each in its
		 own R process (a second run of rsocsim in the same session hung in a test). KF-269: the
		 birth rates of the second file are scaled so that Socsim realises the total fertility of
		 the run, which bint and hetfert together lowered by about 4 per cent.}
		sl.Add ('# Two runs on the same rates and initial population: {{NAME}}.sup (bint 0, hetfert 0: the births');
		sl.Add ('# of a woman are a Poisson process at the rates of the run) and {{NAME}}_het.sup (bint 12, hetfert 1).');
		sl.Add ('# Each runs in its own R process: a second simulation in the same R session can hang.');
		sl.Add ('# Socsim creates its result files when the run starts and writes them when it ends. In a folder');
		sl.Add ('# kept in step by Google Drive, Dropbox or OneDrive, the synchronisation can take over a new file');
		sl.Add ('# during a run of more than a few seconds, and the population file is then left empty. Socsim is');
		sl.Add ('# therefore run in a temporary folder of this computer, and its results are copied back here.');
		sl.Add ('#');
		sl.Add ('# Socsim raises the birth rates to make up for the minimum birth interval, but as if every woman');
		sl.Add ('# had the same rates: with heterogeneous fertility the most fertile women lose births, and the');
		sl.Add ('# total fertility of {{NAME}}_het.sup came out about 4 per cent low (2.89 for 3.01 with KDS_1898).');
		sl.Add ('# Its birth rates are therefore scaled by the ratio of the total fertility of the run to the one');
		sl.Add ('# Socsim realised, and Socsim is run again; fertility_calibration.txt records the two runs.');
		sl.Add ('');
		sl.Add ('rscript <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")');
		sl.Add ('targetTFR <- sum(a$fx)');
		sl.Add ('');
		sl.Add ('# period total fertility of a Socsim population, women aged 10 to 59, from 100 years after the');
		sl.Add ('# start (the initial population) to the end of the simulation');
		sl.Add ('socsimTFR <- function(opopFile) {');
		sl.Add ('  op <- utils::read.table(opopFile)[, c(1, 2, 5, 6, 13)]');
		sl.Add ('  names(op) <- c("pid", "fem", "dob", "mom", "dod")');
		sl.Add ('  t1  <- max(op$dob[op$mom == 0]) + 100 * 12');
		sl.Add ('  t2  <- max(op$dob)');
		sl.Add ('  op$dod[op$dod == 0] <- t2');
		sl.Add ('  w   <- op[op$fem == 1, ]');
		sl.Add ('  kid <- op[op$dob >= t1 & op$dob < t2 & op$mom > 0, ]');
		sl.Add ('  ageMother <- (kid$dob - w$dob[match(kid$mom, w$pid)]) %/% 12');
		sl.Add ('  tfr <- 0');
		sl.Add ('  for (x in 10:59) {');
		sl.Add ('    lo   <- pmax(w$dob + 12 * x, t1)');
		sl.Add ('    hi   <- pmin(w$dob + 12 * (x + 1), w$dod, t2)');
		sl.Add ('    expo <- sum(pmax(hi - lo, 0)) / 12');
		sl.Add ('    if (expo > 0) tfr <- tfr + sum(ageMother == x, na.rm = TRUE) / expo');
		sl.Add ('  }');
		sl.Add ('  tfr');
		sl.Add ('}');
		sl.Add ('');
		sl.Add ('# the rate file with every rate multiplied by factor');
		sl.Add ('scaleRates <- function(file, factor) {');
		sl.Add ('  l <- readLines(file)');
		sl.Add ('  isRate <- grepl("^[0-9]+ [0-9]+ [0-9.eE+-]+$", l)');
		sl.Add ('  parts  <- strsplit(l[isRate], " ")');
		sl.Add ('  l[isRate] <- vapply(parts, function(p) paste(p[1], p[2], format(as.numeric(p[3]) * factor, digits = 12)),');
		sl.Add ('                      character(1))');
		sl.Add ('  writeLines(l, file)');
		sl.Add ('}');
		sl.Add ('');
		sl.Add ('runSocsim <- function(work, sup) {');
		sl.Add ('  go <- file.path(work, "go.R")');
		sl.Add ('  writeLines(sprintf("rsocsim::socsim(%s, %s, %s)", deparse(normalizePath(work, winslash = "/")),');
		sl.Add ('                     deparse(sup), deparse(as.character(seed))), go)');
		sl.Add ('  system2(rscript, shQuote(go))');
		sl.Add ('  list.files(work, pattern = "^sim_results", full.names = TRUE)');
		sl.Add ('}');
		sl.Add ('');
		sl.Add ('for (sup in c("{{NAME}}.sup", "{{NAME}}_het.sup")) {');
		sl.Add ('  if (!file.exists(sup)) next');
		sl.Add ('  work <- file.path(tempdir(), paste0("socsim_", sub("\\.sup$", "", sup), "_", seed))');
		sl.Add ('  unlink(work, recursive = TRUE)');
		sl.Add ('  dir.create(file.path(work, "rates"), recursive = TRUE)');
		sl.Add ('  file.copy(c(sup, "presim.opop", "presim.omar"), work)');
		sl.Add ('  file.copy(file.path("rates", c("fert", "mort", "marriage")), file.path(work, "rates"))');
		sl.Add ('  cat("\nSocsim with", sup, "\n")');
		sl.Add ('  res  <- runSocsim(work, sup)');
		sl.Add ('  note <- character()');
		sl.Add ('  if (grepl("_het\\.sup$", sup) && length(res) == 1) {');
		sl.Add ('    tfr1   <- socsimTFR(file.path(res, "result.opop"))');
		sl.Add ('    factor <- targetTFR / tfr1');
		sl.Add ('    note   <- sprintf("First run: total fertility %.3f for %.3f; birth rates multiplied by %.4f", tfr1,');
		sl.Add ('                      targetTFR, factor)');
		sl.Add ('    cat(note, "\n")');
		sl.Add ('    if (abs(factor - 1) > 0.005) {');
		sl.Add ('      unlink(res, recursive = TRUE)');
		sl.Add ('      scaleRates(file.path(work, "rates", "fert"), factor)');
		sl.Add ('      res  <- runSocsim(work, sup)');
		sl.Add ('      tfr2 <- socsimTFR(file.path(res, "result.opop"))');
		sl.Add ('      note <- c(note, sprintf("Second run: total fertility %.3f", tfr2))');
		sl.Add ('      cat(note[2], "\n")');
		sl.Add ('    }');
		sl.Add ('  }');
		sl.Add ('  for (d in res) {');
		sl.Add ('    if (length(note) > 0) writeLines(note, file.path(d, "fertility_calibration.txt"))');
		sl.Add ('    file.copy(d, getwd(), recursive = TRUE, overwrite = TRUE)');
		sl.Add ('    copied <- file.path(getwd(), basename(d), "result.opop")');
		sl.Add ('    if (!file.exists(copied) || file.size(copied) == 0 ||');
		sl.Add ('        file.size(copied) != file.size(file.path(d, "result.opop"))) {');
		sl.Add ('      warning("result.opop is missing, empty or not copied completely in ", dirname(copied))');
		sl.Add ('    } else {');
		sl.Add ('      cat("Results copied to", dirname(copied), "\n")');
		sl.Add ('    }');
		sl.Add ('  }');
		sl.Add ('  unlink(work, recursive = TRUE)');
		sl.Add ('}');
// <<< Claude 2026-11-30 end
	end;
	
// ==> Claude level 8  KF-180 OPEN-LOW
//   KF-180: Input files for DemoKin and Socsim when the rates change over time
//   KF-179 writes the files only in a stable population. You decided to leave the case of a cohort
//   file for later, with a paragraph in the manual (end of section 14.14). The design note docs-
//   private/DemoKin-Socsim-time-varying-regimes.md gives the method (period rates read along the
//   cohort diagonals, fertility from a fertility-only run per cohort, years from the first cohort of
//   the file to the last ego plus 110, one Socsim segment per year), the NWOMEN issue (DemoKin can
//   take the KinFert cohort sizes through n, Socsim cannot), the five decisions A to E, the
//   implementation steps, the validation plan and the points to check first.
// <== Claude end
// ==> Claude level 5  KF-093 KF-094 KF-095 KF-096 KF-097 KF-098 KF-099 CHECK-MEDIUM
//   KF-093: DemoKin comparison: protocol
//   KF-094: Feed DemoKin the realised rates, not the parameters
//   KF-095: What must agree
//   KF-096: What may differ, and in which direction
//   KF-097: Second comparison with heterogeneity reduced
//   KF-098: Say which kin the comparison cannot reach
//   KF-099: Keep the comparison reproducible
//   The comparison of the kin counts with DemoKin, run outside the program with the files written
//   here. Protocol and details of each step are in the checklist; the time-varying export is in
//   docs-private/DemoKin-Socsim-time-varying-regimes.md.
// <== Claude end
	procedure writeDemoKinSocsimInputs (cohort: longint);
	{The input files of DemoKin and Socsim, each set in a zip file, from the rates of this
	 run: the fertility of the female egos by age, and by age and parity (gDK_ tables), and the life
	 tables KinFert used for women and men. Stable populations only: the rates are constant.}
	const
		kDKParityLabels: array [0..kDKMaxParity] of string = ('0', '1', '2', '3', '4', '5');
	var
		pDemReg: pStructDemographicRegimeSettings;
		fs: TFormatSettings;
		sl: TStringList;
		px_w, px_m, fx: array [0..kDKMaxAge] of double;
		a, k: longint;
		expoA, birthsA, pf, pfObserved, tfr, e0w, e0m, lw, lm, q: double;
		base, name, today, monthlyLine: string;
// >>> Claude 2026-11-30 start  KF-268 NEW-FEATURE
//		fileAge, fileParity, fileInfo, fileDK, fileSup, fileFert, fileMort, fileMar, fileSS: string;
		fileAge, fileParity, fileInfo, fileDK, fileSup, fileSupHet, fileFert, fileMort, fileMar, fileSS: string;
// <<< Claude 2026-11-30 end
		
		function num (x: double): string;
		begin
			result := FloatToStrF (x, ffGeneral, 12, 0, fs);
		end;
		
		procedure fillFields;
		var
			j: longint;
		begin
			for j := 0 to sl.Count - 1 do begin
				sl[j] := StringReplace (sl[j], '{{NAME}}', name, [rfReplaceAll]);
				sl[j] := StringReplace (sl[j], '{{COHORT}}', IntToStr (cohort), [rfReplaceAll]);
				sl[j] := StringReplace (sl[j], '{{DATE}}', today, [rfReplaceAll]);
				sl[j] := StringReplace (sl[j], '{{PF}}', num (pf), [rfReplaceAll]);
				sl[j] := StringReplace (sl[j], '{{MAXAGE}}', IntToStr (kDKMaxAge), [rfReplaceAll]);
				sl[j] := StringReplace (sl[j], '{{NEGOS}}', IntToStr (gDK_nEgos), [rfReplaceAll]);
				sl[j] := StringReplace (sl[j], '{{DURATION}}', '3600', [rfReplaceAll]);
			end;
		end;
		
		procedure saveTo (fileName: string);
		begin
			sl.SaveToFile (fileName);
			sl.Clear;
		end;
		
	begin
		if not (g_GENPARAM.DEMOKIN_INPUT.value or g_GENPARAM.SOCSIM_INPUT.value) then exit;
		if not StablePopulation then begin
			memoWriteLn (['===> WARNING: the input files of DemoKin and Socsim are written for a stable population ',
					'only (no cohort file); none written']);
			exit;
		end;
		if not (kt_child in gKinToSimulate) then begin
			memoWriteLn (['===> WARNING: the input files of DemoKin and Socsim need the children of ego, which are ',
					'not simulated (add child to the kin types); none written']);
			exit;
		end;
		if gDK_nEgos = 0 then begin
			memoWriteLn (['===> WARNING: no female ego, so no input file of DemoKin or Socsim written']);
			exit;
		end;
		pDemReg := getCohort_p (cohort);
		fs := DefaultFormatSettings;
		fs.DecimalSeparator := '.';
		today := FormatDateTime ('yyyy-mm-dd', Now);
		name := g_FileName.value;
		base := gPathToResult + name;
		{the rates}
		tfr := 0;
		e0w := 0; e0m := 0; lw := 1; lm := 1;
		for a := 0 to kDKMaxAge do begin
			if (a < kDKMaxAge) and (pDemReg^.mortalityInfo.survival_women [a] > 0) then
				px_w [a] := pDemReg^.mortalityInfo.survival_women [a + 1] / pDemReg^.mortalityInfo.survival_women [a]
			else
				px_w [a] := 0;
			if (a < kDKMaxAge) and (pDemReg^.mortalityInfo.survival_men [a] > 0) then
				px_m [a] := pDemReg^.mortalityInfo.survival_men [a + 1] / pDemReg^.mortalityInfo.survival_men [a]
			else
				px_m [a] := 0;
			expoA := 0; birthsA := 0;
			for k := 0 to kDKMaxParity do begin
				expoA := expoA + gDK_expo [a, k];
				birthsA := birthsA + gDK_births [a, k];
			end;
			if expoA > 0 then fx [a] := birthsA / expoA else fx [a] := 0;
			tfr := tfr + fx [a];
			e0w := e0w + lw; e0m := e0m + lm;
			lw := lw * px_w [a]; lm := lm * px_m [a];
		end;
		e0w := e0w - 0.5; e0m := e0m - 0.5;
		{the proportion of girls KinFert uses at birth; the one observed among the births of the
		 female egos, subject to sampling noise, is given in info.txt}
		pf := pDemReg^.dp[propWomenAtBirth].value;
		if (gDK_birthsBySex [man] + gDK_birthsBySex [woman]) > 0 then
			pfObserved := gDK_birthsBySex [woman] / (gDK_birthsBySex [man] + gDK_birthsBySex [woman])
		else
			pfObserved := 0;
		fileAge := base + '_rates_age.csv';
		fileParity := base + '_rates_age_parity.csv';
		fileInfo := base + '_rates_info.txt';
		fileDK := base + '_run_demokin.R';
		fileSup := base + '_socsim.sup';
// >>> Claude 2026-11-30 start  KF-268 NEW-FEATURE
		fileSupHet := base + '_socsim_het.sup';
// <<< Claude 2026-11-30 end
		fileFert := base + '_socsim_fert';
		fileMort := base + '_socsim_mort';
		fileMar := base + '_socsim_marriage';
		fileSS := base + '_run_socsim.R';
		sl := TStringList.Create;
		try
			{rates by age}
			sl.Add ('age,exposure,births,fx,px_women,px_men');
			for a := 0 to kDKMaxAge do begin
				expoA := 0; birthsA := 0;
				for k := 0 to kDKMaxParity do begin
					expoA := expoA + gDK_expo [a, k];
					birthsA := birthsA + gDK_births [a, k];
				end;
				sl.Add (IntToStr (a) + ',' + num (expoA) + ',' + num (birthsA) + ',' + num (fx [a]) + ',' +
						num (px_w [a]) + ',' + num (px_m [a]));
			end;
			saveTo (fileAge);
			{rates by age and parity}
			sl.Add ('age,parity,exposure,births,mx');
			for a := 0 to kDKMaxAge do
				for k := 0 to kDKMaxParity do begin
					if gDK_expo [a, k] > 0 then q := gDK_births [a, k] / gDK_expo [a, k] else q := 0;
					sl.Add (IntToStr (a) + ',' + kDKParityLabels [k] + ',' + num (gDK_expo [a, k]) + ',' +
							num (gDK_births [a, k]) + ',' + num (q));
				end;
			saveTo (fileParity);
			{summary}
			sl.Add ('Rates of the KinFert run ' + name + ', cohort of egos ' + IntToStr (cohort) + ', written on ' + today + '.');
			sl.Add ('Stable population: the rates are constant.');
			sl.Add ('Female egos: ' + IntToStr (gDK_nEgos) + '. Fertility: their births and exposure (woman-years, while alive), all marital states.');
			sl.Add ('Total fertility (sum of fx): ' + num (tfr) + '. Proportion of girls at birth (pf), as used by KinFert: ' + num (pf) +
					'; observed among the births of the female egos: ' + num (pfObserved) + '.');
			sl.Add ('Life expectancy at birth of the life tables used: women ' + num (e0w) + ', men ' + num (e0m) + '.');
			sl.Add ('Parity classes 0 to ' + IntToStr (kDKMaxParity) + ', the last open. Ages 0 to ' + IntToStr (kDKMaxAge) + '; px = 0 at the last age.');
			saveTo (fileInfo);
			{DemoKin script}
			if g_GENPARAM.DEMOKIN_INPUT.value then begin
				addDemoKinScript (sl);
				fillFields;
				saveTo (fileDK);
				if zipFiles (base + '_DemoKin.zip', [fileAge, fileParity, fileInfo, fileDK],
						['rates_age.csv', 'rates_age_parity.csv', 'info.txt', 'run_demokin.R']) then begin
					DeleteFile (fileDK);
					memoWriteLn (['DemoKin input written to ', name + '_DemoKin.zip']);
				end;
			end;
			{Socsim files}
			if g_GENPARAM.SOCSIM_INPUT.value then begin
				sl.Add ('*************************************************************************');
				sl.Add ('* Supervisory file written by KinFert for the run ' + name + ', cohort of egos ' + IntToStr (cohort));
				sl.Add ('* on ' + today + '. Rates of the run (stable population): see run_socsim.R.');
				sl.Add ('*************************************************************************');
				sl.Add ('segments  1');
				sl.Add ('input_file presim');
				sl.Add ('');
				sl.Add ('random_father 1');
				sl.Add ('marriage_after_childbirth 0');
				sl.Add ('marriage_eval distribution');
				sl.Add ('marriage_queues 1');
				sl.Add ('* no heterogeneity');
				sl.Add ('hetfert 0');
				sl.Add ('* no minimum birth interval');
				sl.Add ('bint 0');
				sl.Add ('* proportion of boys at birth, as in KinFert');
				sl.Add ('proportion_male ' + num (1 - pf));
				sl.Add ('');
				sl.Add ('* 300 years, for complete kinship networks');
				sl.Add ('duration 3600');
				sl.Add ('include rates/fert');
				sl.Add ('include rates/marriage');
				sl.Add ('include rates/mort');
				sl.Add ('run');
				saveTo (fileSup);
// >>> Claude 2026-11-30 start  KF-268 NEW-FEATURE
				{the same with a minimum birth interval and heterogeneous fertility, as Socsim does by
				 default (bint 9, hetfert 1): the births of a woman are no longer a Poisson process}
				sl.Add ('*************************************************************************');
				sl.Add ('* Supervisory file written by KinFert for the run ' + name + ', cohort of egos ' + IntToStr (cohort));
				sl.Add ('* on ' + today + '. Rates of the run (stable population): see run_socsim.R.');
				sl.Add ('* The same as ' + name + '.sup, with a minimum birth interval and heterogeneous fertility.');
				sl.Add ('*************************************************************************');
				sl.Add ('segments  1');
				sl.Add ('input_file presim');
				sl.Add ('');
				sl.Add ('random_father 1');
				sl.Add ('marriage_after_childbirth 0');
				sl.Add ('marriage_eval distribution');
				sl.Add ('marriage_queues 1');
				sl.Add ('* heterogeneous fertility: each woman has a multiplier of her birth rates (mean 1),');
				sl.Add ('* drawn independently of her mother''s (alpha 0, betaT 1, the defaults)');
				sl.Add ('hetfert 1');
				sl.Add ('* minimum birth interval of 12 months; Socsim raises the rates to keep the fertility');
				sl.Add ('bint 12');
				sl.Add ('* proportion of boys at birth, as in KinFert');
				sl.Add ('proportion_male ' + num (1 - pf));
				sl.Add ('');
				sl.Add ('* 300 years, for complete kinship networks');
				sl.Add ('duration 3600');
				sl.Add ('include rates/fert');
				sl.Add ('include rates/marriage');
				sl.Add ('include rates/mort');
				sl.Add ('run');
				saveTo (fileSupHet);
// <<< Claude 2026-11-30 end
				sl.Add ('* Monthly birth rates of women, written by KinFert for the run ' + name + ' on ' + today + ':');
				sl.Add ('* fx / 12, fx being the births of both sexes per woman-year of the female egos (TFR ' + num (tfr) + ').');
				sl.Add ('* Each line "y m r" gives the rate r up to y years and m months: the rate of age x is on the line "x+1 0".');
				sl.Add ('');
				sl.Add ('birth 1 F single 0');
				for a := 0 to kDKMaxAge do
					sl.Add (IntToStr (a + 1) + ' 0 ' + num (fx [a] / 12));
				saveTo (fileFert);
				sl.Add ('* Monthly death probabilities 1 - px^(1/12) of the life tables of the KinFert run ' + name + ',');
				sl.Add ('* written on ' + today + ' (e0: women ' + num (e0w) + ', men ' + num (e0m) + ').');
				sl.Add ('* Each line "y m r" gives the rate r up to y years and m months: the rate of age x is on the line "x+1 0".');
				sl.Add ('');
				sl.Add ('death 1 F single');
				for a := 0 to kDKMaxAge do begin
					if px_w [a] > 0 then monthlyLine := num (1 - power (px_w [a], 1 / 12)) else monthlyLine := '1';
					sl.Add (IntToStr (a + 1) + ' 0 ' + monthlyLine);
				end;
				sl.Add ('');
				sl.Add ('death 1 M single');
				for a := 0 to kDKMaxAge do begin
					if px_m [a] > 0 then monthlyLine := num (1 - power (px_m [a], 1 / 12)) else monthlyLine := '1';
					sl.Add (IntToStr (a + 1) + ' 0 ' + monthlyLine);
				end;
				saveTo (fileMort);
				sl.Add ('* No marriage: the father of a child is drawn at random (random_father 1 in the .sup file)');
				sl.Add ('marriage 1 F single');
				sl.Add ('0 1 0');
				sl.Add ('12 1 0');
				sl.Add ('100 1 0');
				sl.Add ('');
				sl.Add ('marriage 1 M single');
				sl.Add ('0 1 0');
				sl.Add ('12 1 0');
				sl.Add ('100 1 0');
				saveTo (fileMar);
				addSocsimScript (sl);
				fillFields;
				saveTo (fileSS);
// >>> Claude 2026-11-30 start  KF-268 NEW-FEATURE
//				if zipFiles (base + '_Socsim.zip', [fileSup, fileFert, fileMort, fileMar, fileSS, fileAge],
//						[name + '.sup', 'rates/fert', 'rates/mort', 'rates/marriage', 'run_socsim.R', 'rates_age.csv']) then begin
//					DeleteFile (fileSup); DeleteFile (fileFert); DeleteFile (fileMort); DeleteFile (fileMar); DeleteFile (fileSS);
				if zipFiles (base + '_Socsim.zip', [fileSup, fileSupHet, fileFert, fileMort, fileMar, fileSS, fileAge],
						[name + '.sup', name + '_het.sup', 'rates/fert', 'rates/mort', 'rates/marriage', 'run_socsim.R',
						 'rates_age.csv']) then begin
					DeleteFile (fileSup); DeleteFile (fileSupHet); DeleteFile (fileFert); DeleteFile (fileMort); DeleteFile (fileMar);
					DeleteFile (fileSS);
// <<< Claude 2026-11-30 end
					memoWriteLn (['Socsim input written to ', name + '_Socsim.zip']);
				end;
			end;
			{the shared files, once in the zips}
			if not gOutputFailed then begin
				DeleteFile (fileAge); DeleteFile (fileParity); DeleteFile (fileInfo);
			end;
		finally
			sl.Free;
		end;
	end;

	function simulateKinship (randomGenerator: TRandomNumberGenerator; cohortToSimulate: longint; loopPhase: loopTypes): boolean;
	var
		pDemReg: pStructDemographicRegimeSettings;
		ageEgoInd: longint;
		ageEgo: agesLife;
		nbTotRelatives: longint = 0;
		nKinsInTree: longint = 0;
		ind, indEgo, stepEgos: longint;
        modEgo: longint = 1000;
		writeInfo: boolean;
        fname: string;
		pEgo: pRelativeType;
		nIndividuals: longint = 0;
		fileFormat: Kinship_FileFormat;
		
        indThread, numThreads: longint;
        egoData: EgoTreeData;
        aThreadObject: TSimulEgoTree; // used for estimating the optimal number of genealogical trees to be simulated in each batch
        totalNumberOfEgosToSimulateInThisBatch, numberOfEgosToSimulateInNextThread: longint;
        nEgosSimulatedInTimeSlot: longint = 0;
        optimalNumberOfTrees: longint = 1500; // needs to be refined at runtime;
		tStart, tStart_interm, timeForTrees: TDateTime;  // Begin and end of measurement, and difference
		
		MULTITHREADING: boolean = false;
        
arr: array [0..1] of longint;
indEgoValues: longint;
	var
        allThreadsTerminated, allThreadsCleanedUp: boolean;
		tmp: longint;
		cleanUpThread: TSimulEgoTreeCleanUp;
		CTFR50: double;
		workerError: string;
		
		procedure stopAfterFailure (const message: string);
		{a worker that failed, or an individual file that could not be
		 opened, used to leave the worker threads running (a bare exit, or a wait that never
		 ended). The workers are cleaned up and stopped, the array of children is freed and the
		 individual files are closed without being zipped; simulateKinship then returns false
		 and run_all reports the run as stopped.}
		var
			k: longint;
		begin
			memoWriteLn (['===> ERROR: ', message]);
			if MULTITHREADING and not allThreadsCleanedUp then begin
				for k := 0 to length (gMyThreadObjects) - 1 do
					if gMyThreadObjects[k] <> nil then begin
						gMyThreadObjects[k].CleanUp;
						gMyThreadObjects[k].Terminate;
						gMyThreadObjects[k] := nil;
					end;
				allThreadsCleanedUp := true;
			end;
			if gOutFileIndivKin <> nil then begin
				gOutFileIndivKin.Destroy;
				gOutFileIndivKin := nil;
			end;
			if gOutFileIndivKin_link <> nil then begin
				gOutFileIndivKin_link.Destroy;
				gOutFileIndivKin_link := nil;
			end;
		end;
		
	begin {simulateKinship}
		result := false;
		allThreadsCleanedUp := true;	{no worker yet: set to false once they are created}
		workerError := '';
		tStart := Now();
		if (g_GENPARAM.TALKATIVE.value) then begin
			tStart_interm := Now();
		end;
		
        indThread := 0;
		MULTITHREADING := g_GENPARAM.MULTITHREADING.value and g_GENPARAM.MULTITHREADING_SIMKIN.value and (gMaxThreads > 1);
{$IFDEF VerboseProfiler}
timeProfile_init(1000);
timeProfile_talkative();
{$ENDIF}
{$IFDEF VerboseProfiler} timeProfile_start_proc('simulateKinship'); {$ENDIF}
gCheckRelativesCount := 0;
{$IFDEF LAZARUS_GUI}
arr[0] := UtilesForm.FromFamily();
arr[1] := UtilesForm.ToFamily();
{$ELSE}
arr[0] := gViewFromEgo;	{the values the Debug window starts from}
arr[1] := gViewToEgo;
{$ENDIF}
		pDemReg := getCohort_p (cohortToSimulate);
		if MULTITHREADING then begin
			egoData.yearOfBirthEgo := cohortToSimulate;
			// estimate the optimal number of genealogical trees for each thread object
			// simulating 20 trees
			aThreadObject := TSimulEgoTree.Create(@egoData, 0, 20);
			while not aThreadObject.Simulate (20) do ThreadSwitch;
			while not aThreadObject.AFinished do ThreadSwitch;
			if aThreadObject.myFailed then begin
				workerError := aThreadObject.myErrorMessage;
				aThreadObject.CleanUp;
				aThreadObject.Terminate;
				allThreadsCleanedUp := true;	{no worker of the run exists yet}
				stopAfterFailure ('the kinship worker that estimates the batch size failed: ' + workerError);
				exit;
			end;
			optimalNumberOfTrees := g_GENPARAM.OPTIMAL_TREES.value;
			optimalNumberOfTrees := max (optimalNumberOfTrees, trunc(600000 / aThreadObject.meanNumberOfKin));
			aThreadObject.CleanUp;
			aThreadObject.Terminate;
			// now select a value for optimalNumberOfTrees function of the number of threads
			// we have two possible cases: the number of threads is sufficient to compute
			// everything in one step, or on the contrary, we need to run various batches of threads
            gNumThreadsUsed := trunc (pDemReg^.lp[nEgoPar].value / optimalNumberOfTrees);
            if ( pDemReg^.lp[nEgoPar].value > (gNumThreadsUsed * optimalNumberOfTrees) ) then
				Inc (gNumThreadsUsed);
            if (gNumThreadsUsed < gMaxThreads) then
            begin
				gNumThreadsUsed := gMaxThreads;
				optimalNumberOfTrees := round (pDemReg^.lp[nEgoPar].value / gNumThreadsUsed);
				while ( pDemReg^.lp[nEgoPar].value > (gNumThreadsUsed * optimalNumberOfTrees) ) do
					Inc (optimalNumberOfTrees);
            end else begin
            	gNumThreadsUsed := gMaxThreads;
            end;
            allThreadsCleanedUp := false;
            if g_GENPARAM.DEBUG.value then
            	initCheckRN;
			SetLength (gMyThreadObjects{%H-}, gNumThreadsUsed);
			for indThread := 0 to gNumThreadsUsed - 1 do begin
				gMyThreadObjects[indThread] := TSimulEgoTree.Create(@egoData, indThread, optimalNumberOfTrees);
			end;
			memoWriteLn([gNumThreadsUsed, ' threads used, each with: ', optimalNumberOfTrees, ' trees simulated']);
   		end;
		writeInfo := g_GENPARAM.OUTPUT_AGGREGATE_KINSHIP.value;
		
		screenFileWriteLn('======================================================================');
		screenFileWriteLn(KinCohort + ' ' + intToStr(cohortToSimulate));
		screenFileWriteLn(KinshipWithPossibleDeathMother + ' ' + intToStr(pDemReg^.lp[nEgoPar].value));
		initDataKinship (kSetAgesEgo);
		ageEgoInd := -1;
		for ageEgo in kSetAgesEgo do
		begin
			ageEgoInd := ageEgoInd + 1;
			zero_kinshipStruct ( gOut_totKinship[g_nRuns_aggrKinship-1, ageEgoInd] );
		end;
		zero_KinByAgeEgoStruct ( g_NumKinByAgeEgo[g_nRuns_aggrKinship-1] );
		{Family and individual numbers must be unique inside ONE individual file, and that
		 file spans every cohort of the run. So the two counters restart only when a new
		 file is opened, and otherwise continue where the previous cohort left them.}
		if (loopPhase = k_onlyOne) or (loopPhase = k_first) then begin
			gFirstFamilyInFile := 0;
			gFirstRelativeInFile := 0;
			gIndividualsInFile := 0;
		end;
		nbTotRelatives := gFirstRelativeInFile;
		
gIndEgo := 0;
		fileFormat := g_GENPARAM.kinIndFmt.value;
		
		{g_InfoParents is decided once per run, before initComputeStatesKinship sizes and
		 zeroes the ego-parent arrays. See setInfoParents in this unit.}
//   A failure to open the link file leaves the main file open and skips all
//   cleanup
//   In individualKin_openFile, the link file failing to open leaves the main file open; the caller
//   in simulateKinship then takes a bare exit, which skips writeTables, DestroyArrayChildren and
//   all thread cleanup, leaving workers spinning.
		if not individualKin_init (fileFormat, fname{%H-}, ((loopPhase = k_onlyOne) or (loopPhase = k_first))) then
		begin
			stopAfterFailure ('the individual kinship file could not be opened');
			exit;
		end;
//			exit;
		indEgo := 0;		{counts the egos of THIS cohort: the loop below tests it against nEgoPar}
		stepEgos := 0;
        //if gRunFromIDE then
			modEgo := g_GENPARAM.MODEGO.value;
		if (g_GENPARAM.TALKATIVE.value) then begin
			stopTime (tStart_interm, '===== init phase of simulateKinship lasted: ');
		end;
		timeForTrees := Now();
		while indEgo < pDemReg^.lp[nEgoPar].value do
		begin
// ==> Claude level 8  KF-146 OPEN-LOW
//   KF-146: The dead ego breakpoints
//   15 November 2026: the bracket is gone; the block {$IFDEF DEBUG - NOT THREAD AWARE} is still in
//   Kinship.pas.
//   gIndEgo is updated only inside {$IFDEF DEBUG - NOT THREAD AWARE}, which FPC reads as {$IFDEF
//   DEBUG}; the Debug symbol was removed on 29 August, so the block is dead. The two breakpoints
//   (gViewEgos and the Debug dialog range) have not worked since. Restore them under a live symbol,
//   or remove them and the dialog field.
// <== Claude end
{$IFDEF DEBUG - NOT THREAD AWARE}
gIndEgo := indEgo + 1;
if (gIndEgo >= arr[0]) and (gIndEgo <= arr[1]) then
	// breakpoint
		breakOnFailure;
for indEgoValues := 0 to length (gViewEgos)-1 do
	if gIndEgo = gViewEgos[indEgoValues] then
		// breakpoint
     	   breakOnFailure;
//memoWriteLn([gIndEgo]);flushIO;
{$ENDIF}
			if MULTITHREADING then begin
				numThreads := 0;
        		totalNumberOfEgosToSimulateInThisBatch := 0;
				begin
					if (g_GENPARAM.TALKATIVE.value) then begin
						stopTime (tStart_interm, '===== starting one round of multithreading initialisation after: ');
					end;
					for indThread := 0 to gNumThreadsUsed - 1 do begin
						if ( (indEgo + totalNumberOfEgosToSimulateInThisBatch + optimalNumberOfTrees) <= pDemReg^.lp[nEgoPar].value) then
							numberOfEgosToSimulateInNextThread := optimalNumberOfTrees
						else
							numberOfEgosToSimulateInNextThread := pDemReg^.lp[nEgoPar].value - indEgo - totalNumberOfEgosToSimulateInThisBatch;
						totalNumberOfEgosToSimulateInThisBatch := totalNumberOfEgosToSimulateInThisBatch + numberOfEgosToSimulateInNextThread;
						if numberOfEgosToSimulateInNextThread > 0 then begin
							if (g_GENPARAM.TALKATIVE.value) then begin
								tmp := indThread + 1;
								memoWriteLn (['Thread ', tmp, ' started']);
							end;

							while not gMyThreadObjects[indThread].simulate(numberOfEgosToSimulateInNextThread) do
								ThreadSwitch;
							Inc (numThreads);
						end;
					end;
					allThreadsTerminated := false;
					while not allThreadsTerminated do begin
						allThreadsTerminated := true;
						for indThread := 0 to numThreads - 1 do begin
							if not gMyThreadObjects[indThread].AFinished then allThreadsTerminated := false;
						end;
						if not allThreadsTerminated then
							ThreadSwitch;
					end;
					for indThread := 0 to numThreads - 1 do
						if gMyThreadObjects[indThread].myFailed and (workerError = '') then
							workerError := 'kinship worker ' + IntToStr (indThread + 1) + ' of cohort ' +
								IntToStr (cohortToSimulate) + ' failed: ' + gMyThreadObjects[indThread].myErrorMessage;
					if workerError <> '' then begin
						stopAfterFailure (workerError);
						exit;
					end;
					if (g_GENPARAM.TALKATIVE.value) then begin
						stopTime (tStart_interm, '===== ending one round of multithreading initialisation after: ');
					end;
					for indThread := 0 to numThreads - 1 do begin
            			if g_GENPARAM.DEBUG.value then
            				addTableAlea (gMyThreadObjects[indThread].myRandomGenerator.tableAlea);
						UpdateKinNumber (gMyThreadObjects[indThread], nbTotRelatives);
						nbTotRelatives := nbTotRelatives + gMyThreadObjects[indThread].myTotalKinCount;
						for ind := 0 to gMyThreadObjects[indThread].myNumTreesStored - 1 do begin
							pEgo := gMyThreadObjects[indThread].pMyEgos[ind];
							addToTableKinship(pEgo, kSetAgesEgo, gOut_totKinship[g_nRuns_aggrKinship-1], g_NumKinByAgeEgo[g_nRuns_aggrKinship-1]);
							addToStatesKinship(pEgo);
				
							Inc (indEgo);
							nIndividuals := nIndividuals + writeKinship (gFirstFamilyInFile + indEgo, pEgo, gKinToSimulate, fileFormat, indThread);
							if (indEgo > stepEgos) then
								individualKin_mid(indEgo, modEgo, indThread + 1, stepEgos,
																			timeForTrees,
																			nEgosSimulatedInTimeSlot);
						end;
					end;
					if (g_GENPARAM.TALKATIVE.value) then begin
						stopTime (tStart_interm, '===== end of a cycle of writing the results of kinship networks after: ');
					end;
				end;
			end else begin
				nKinsInTree := nbTotRelatives;
				pEgo := simulKinship(randomGenerator, cohortToSimulate, nbTotRelatives);
				nKinsInTree := nbTotRelatives - nKinsInTree;
				addToTableKinship(pEgo, kSetAgesEgo, gOut_totKinship[g_nRuns_aggrKinship-1], g_NumKinByAgeEgo[g_nRuns_aggrKinship-1]);
				addToStatesKinship(pEgo);
				
				inc (indEgo);
				nIndividuals := nIndividuals + writeKinship (gFirstFamilyInFile + indEgo, pEgo, gKinToSimulate, fileFormat);
    			if (indEgo mod modEgo = 0) then
    				individualKin_mid(indEgo, modEgo,
										0,
										stepEgos,
										timeForTrees,
										nEgosSimulatedInTimeSlot);
				{the network is walked from the IDE only: see checkKinship}
				if gRunFromIDE then
					checkKinship (pEgo, nKinsInTree);
				disposeKinship(pEgo);
			end;
		end; {while indEgo < pDemReg^.lp[nEgoPar].value do}
		
		if g_GENPARAM.MULTITHREADING.value and g_GENPARAM.MULTITHREADING_SIMKIN.value then begin
            if g_GENPARAM.DEBUG.value then
            	stopCheckRN('SimulEgoTrees.txt');
			cleanUpThread := TSimulEgoTreeCleanUp.Create (gMyThreadObjects, gNumThreadsUsed);
			cleanUpThread.start;
		end;
		{hand the counters to the next cohort of the same file}
		gFirstFamilyInFile := gFirstFamilyInFile + indEgo;
		gFirstRelativeInFile := nbTotRelatives;
		gIndividualsInFile := gIndividualsInFile + nIndividuals;
		stopTime (tStart, '***=====*** simulateKinship in total lasted: ');
		memoryReport ('at the end of the kinship simulation');
{$IFDEF VerboseProfiler} timeProfile_start_proc('individualKin_end'); {$ENDIF}
		individualKin_end (fileFormat, gFirstFamilyInFile, gIndividualsInFile, fname,
							((loopPhase = k_onlyOne) or (loopPhase = k_last)));
		if (g_GENPARAM.TALKATIVE.value) then begin
			tStart_interm := Now();
		end;
{$IFDEF VerboseProfiler} timeProfile_end_proc('individualKin_end'); {$ENDIF}
		if g_GENPARAM.MULTITHREADING.value and g_GENPARAM.MULTITHREADING_SIMKIN.value then begin
            cleanUpThread.Terminate;
            cleanUpThread.WaitFor;
            FreeAndNil (cleanUpThread);	{FreeOnTerminate is false for this class}
            allThreadsCleanedUp := true;
		end;
try
if g_GENPARAM.DEBUG.value then begin
	checkBrides ('simulateKinship', gThisIsNotAnArrayOfBrides);
	checkChildren ('simulateKinship');
end;
		if (g_GENPARAM.TALKATIVE.value) then begin
			stopTime (tStart_interm, '===== checkBrides & checkChildren lasted: ');
		end;
{$IFDEF VerboseProfiler} timeProfile_start_proc('writeTables'); {$ENDIF}
		writeTables (writeInfo);
		if (loopPhase = k_onlyOne) or (loopPhase = k_last) then
			writeDemoKinSocsimInputs (cohortToSimulate);
{$IFDEF VerboseProfiler} timeProfile_end_proc('writeTables'); {$ENDIF}
		if (g_GENPARAM.TALKATIVE.value) then begin
			stopTime (tStart_interm, '===== writeTables lasted: ');
		end;
		result := true;
		
except
On E: Exception Do
begin
	writeAndWaitConst (['===> ERROR: exception in simulateKinship: ', E.Message]);
	breakOnFailure;
end;
end;
{$IFDEF VerboseProfiler} timeProfile_end_proc('simulateKinship'); {$ENDIF}
		if g_GENPARAM.MULTITHREADING.value and g_GENPARAM.MULTITHREADING_SIMKIN.value then begin
				if not allThreadsCleanedUp then begin
					for indThread := 0 to gNumThreadsUsed - 1 do begin
						gMyThreadObjects[indThread].CleanUp;
						gMyThreadObjects[indThread].Terminate;
					end;
					if (g_GENPARAM.TALKATIVE.value) then begin
						stopTime (tStart_interm, '===== thread objects cleanup lasted: ');
					end;
				end;
		end;

		{Guarded like every other interim timer of this routine. tStart_interm is set only when
		 TALKATIVE is on, so with it off this line measured from an unset TDateTime, that is
		 from 30 December 1899, and stopTime prints the hours, minutes and seconds of the
		 difference: the result was the time of day, which read as a phase of fourteen hours in
		 a run of two minutes.}
		if (g_GENPARAM.TALKATIVE.value) then
			stopTime (tStart_interm, '===== post-phase of simulateKinship lasted: ');
		if (g_GENPARAM.TALKATIVE.value) then begin
			CTFR50 := 0;
			for ind := 0 to 49 do
				CTFR50 := CTFR50 + ind * gChildren [inCohortSet (cohortToSimulate, gCohortSet), ind];
			CTFR50 := CTFR50 / gChildren [inCohortSet (cohortToSimulate, gCohortSet), 50];
			memoWriteLn(['Cohort Total fertility for women ever in union and alive at 50: ', CTFR50, ', for cohort: ', cohortToSimulate]);
		end;
	end; {simulateKinship}
end.
