# >>> Claude 2026-11-20 start  new file
# 02_many_cohorts.R
#
# From many runs (one per birth cohort of egos) to the big data frames used
# for the plots. Each file is read once; the tables of every run are saved in
# outDir, so that a new run or a failed one can be added later without
# reading the others again.

library(data.table)
kinfertR <- "~/KINFERT/R"
for (f in c("kinfert_read.R", "kinfert_inheritance.R", "kinfert_validate.R",
            "kinfert_cohorts.R")) {
  source(file.path(kinfertR, f))
}

runsDir <- "/Volumes/KinFertData/Inheritance"   # where the runs are
outDir  <- "/Volumes/KinFertData/R"             # where the tables go


# ==== 1. Find and process the runs ====

runs <- kf_find_runs(runsDir)
runs

# validateFamilies applies the rules again, in R, to a sample of families of
# every run (see kinfert_validate.R). rules = "Catalonia" for runs made with
# COUNTRY_INHERITANCE_RULES=1; one value per run when the runs differ.
status <- kf_process_runs(runs$file, outDir, validateFamilies = 300,
                          rules = "Spain")
status[ok == FALSE]


# ==== 2. The big data frames ====

egos  <- kf_bind_runs(outDir, "egos")        # one row per ego
heirs <- kf_bind_runs(outDir, "heirs")       # one row per ego and heir
decs  <- kf_bind_runs(outDir, "decedents")   # one row per ego and decedent
kinC  <- kf_bind_runs(outDir, "kinCounts")   # one row per ego and kin type

# Were the checks passed in every run?
checks <- kf_runs_checks(outDir)
checks[result != "agree" & result != "not checkable" & N > 0]


# ==== 3. A few cohort series ====

byCohort <- egos[, .(
  egos            = .N,
  noHeir          = mean(nHeirs == 0),
  meanHeirs       = mean(nHeirs),
  potentialHeirs  = mean(potentialHeirs),
  meanDecedents   = mean(nDecedents),
  meanShares      = mean(sumShares)
), by = cohort][order(cohort)]
byCohort

# Share of egos whose estate goes to each branch, by cohort.
branches <- egos[, .N, by = .(cohort, branch)][, p := N / sum(N), by = cohort]

library(ggplot2)
ggplot(branches, aes(cohort, p, fill = branch)) +
  geom_area() +
  labs(x = "Birth cohort of ego", y = "Share of egos", fill = "Heirs")


# ==== 4. The table of the older plotting scripts ====

# KinFertPlots.R (in legacy/) draws from a table called mEgoInheritsAll.
mEgoInheritsAll <- kf_as_mEgoInheritsAll(egos, decs)
# <<< Claude 2026-11-20 end
