# >>> Claude 2026-11-20 start  new file
# 01_first_steps.R
#
# A first look at the individual kinship file of one KinFert run. Run it line
# by line in RStudio. It needs a run with OUTPUT_INDIVIDUAL_KINSHIP_INFO=ON
# and KINSHIP_INDIV_FORMAT=0 (the ego genealogy file); the settings file
# tools/verif/RVS.txt of the repository writes one with every field used here.

library(data.table)
kinfertR <- "~/KINFERT/R"            # the folder of these scripts
source(file.path(kinfertR, "kinfert_read.R"))
source(file.path(kinfertR, "kinfert_inheritance.R"))

runFile <- "~/KinFertRuns/RVS_results/RVS_EgoGenealogy.csv"


# ==== 1. Read the file ====

kin <- kf_read(runFile)
dim(kin)              # one row per person
names(kin)
attr(kin, "kf_format")

# The first family: ego is the first row, then every relative.
kin[Family == 1, .(id, kinType, sex, idFather, idMother, yBirthFloat, yDeathFloat)]

# How many relatives of each kin type, for all the egos together.
kin[, .N, by = kinType][order(-N)]


# ==== 2. Egos, unions and dates ====

egos <- kf_egos(kin)
egos[, .(Family, id, sex, cohort, ageDeath)]

unions <- kf_unions(kin)                 # one row per union
unions[, .N, by = causeEndUnion]

kf_add_last_union(kin)                   # adds idLastPartner, causeEndLastUnion
kf_add_ego_dates(kin)                    # adds yDeathEgo, aliveAtEgoDeath, ...

# Relatives alive when ego died, per ego, one column per kin type.
alive <- kf_kin_counts(kin, "aliveAtEgoDeath")
alive[, .(Family, child, sibling, nieceNephew)]


# ==== 3. Ego's heirs ====

heirs <- kf_heirs(kin)                   # one row per ego and heir
heirs[Family == 1]

egoHeirs <- kf_heirs_by_ego(kin, heirs)  # one row per ego
egoHeirs[, .N, by = branch]              # which branch takes the estate
egoHeirs[, .(meanHeirs = mean(nHeirs)), by = sex]


# ==== 4. Ego's decedents ====

decs <- kf_decedents(kin)                # one row per ego and decedent
decs[Family == 3]

egoDecs <- kf_decedents_by_ego(kin, decs)
egoDecs[, .(meanInheritances = mean(nDecedents), meanShares = mean(sumShares))]

# Ego's age when inheriting, by kin type of the decedent.
decs[, .(N = .N, meanAge = mean(egoAgeAtInheritance)), by = kinType][order(-N)]


# ==== 5. Checks ====

kf_check_inheritance(kin)                # the file is consistent with itself

source(file.path(kinfertR, "kinfert_validate.R"))
v <- kf_validate(kin, rules = "Spain")   # the rules applied again, in R
v$summary
# <<< Claude 2026-11-20 end
