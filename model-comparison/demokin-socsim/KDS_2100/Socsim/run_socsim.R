# Socsim with the rates of the KinFert run KDS_2100 (cohort of egos 2100), written by
# KinFert on 2026-11-30. The population of the run is stable: the rates are constant.
#
# Files of this folder:
#   KDS_2100.sup     supervisory file: one segment of 3600 months, no marriage, father
#                    drawn at random, no minimum birth interval (bint 0), no heterogeneity of
#                    fertility (hetfert 0)
#   KDS_2100_het.sup the same with a minimum birth interval of 12 months (bint 12; Socsim raises
#                    the rates to keep the fertility) and heterogeneous fertility (hetfert 1: each
#                    woman has a multiplier of her rates, mean 1, coefficient of variation 0.64)
#   rates/fert       monthly birth rates of women, fx / 12, fx being the births of both sexes per
#                    woman-year of the female egos of the run (all women, in union or not)
#   rates/mort       monthly death probabilities 1 - px^(1/12) of the KinFert life tables, women
#                    and men; everyone dies within the last age, 110
#   rates/marriage   no marriage (zero rates)
#   rates_age.csv    the same rates by single year of age, used below for the initial population
# Each line "y m r" of a Socsim rate file gives the rate r up to the upper bound of y years and m
# months: the rate of age x is written on the line "x+1 0", so that Socsim applies it at age x.
#
# This script writes the initial population presim.opop (a stable population with these rates,
# about initialSize persons) and presim.omar (no marriage), then runs Socsim with rsocsim on each
# of the two supervisory files, from the same initial population:
#   remotes::install_github("MPIDR/rsocsim")
# Run it with Rscript from this folder, or source it in RStudio.

seed        <- 600
initialSize <- 20000

local({
  f <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  d <- if (length(f) == 1) dirname(normalizePath(f)) else
    tryCatch(dirname(rstudioapi::getActiveDocumentContext()$path), error = function(e) "")
  if (nzchar(d) && file.exists(file.path(d, "rates_age.csv"))) setwd(d)
})
if (!file.exists("rates_age.csv")) stop("run this script from the folder of rates_age.csv")

pf <- 0.488          # proportion of girls at birth used by KinFert
a  <- read.csv("rates_age.csv")


# ==== 1. Initial population ====

# stable population by single year of age, by projection of a stationary population
stablePopulation <- function(fx, px_w, px_m, years = 200, initialPop = 20000, pFemale = 0.488) {
  nAges <- length(px_w)
  w <- pFemale * initialPop * c(1, cumprod(px_w[-nAges]))
  m <- (1 - pFemale) * initialPop * c(1, cumprod(px_m[-nAges]))
  for (y in seq_len(years)) {
    b <- sum(w * fx, na.rm = TRUE)
    w <- c(b * pFemale, w[-nAges] * px_w[-nAges])
    m <- c(b * (1 - pFemale), m[-nAges] * px_m[-nAges])
  }
  data.frame(age = 0:(nAges - 1), women = w, men = m)
}

# Socsim population (opop format) with the age and sex structure of a stable population;
# dates of birth in months, a person of age x born in the year yBirth - x, yBirth being at least
# the oldest age so that every date of birth is positive
socsimStablePop <- function(popWomen, popMen, initPop = 20000, yBirth = length(popWomen)) {
  tot <- sum(popWomen) + sum(popMen)
  nW  <- round(popWomen * initPop / tot)
  nM  <- round(popMen * initPop / tot)
  ages <- seq_along(nW) - 1
  one <- function(n, fem) {
    x <- rep(ages, n)
    data.frame(fem = fem, dob = (yBirth - x + 1) * 12 + sample(1:12, length(x), replace = TRUE))
  }
  x <- rbind(one(nW, 1), one(nM, 0))
  x <- x[order(-x$dob), ]
  data.frame(pid = seq_len(nrow(x)), fem = x$fem, group = 1, nev = 0, dob = x$dob,
             mom = 0, pop = 0, nesibm = 0, nesibp = 0, lborn = 0, marid = 0,
             mstat = 0, dod = 0, fmult = 0)
}

set.seed(seed)
st   <- stablePopulation(a$fx, a$px_women, a$px_men, pFemale = pf)
# The initial population is made large enough that about targetEgoWomen women are born in the
# years where compare_kin_models.R takes its egos, 100 to 200 years after the start. Below
# replacement the population falls fast (KDS_2100: by a factor of about 30 in 200 years, with
# fewer than 600 births left in those years from 20,000 persons), so the size follows the growth
# of the population that these rates imply, between 20,000 and 1,000,000 persons.
womenBornPerPerson <- function(st, fx, px_w, px_m, pFemale, from = 100, to = 200) {
  tot <- sum(st$women) + sum(st$men)
  w <- st$women / tot
  m <- st$men / tot
  n <- length(w)
  born <- 0
  for (y in seq_len(to)) {
    b <- sum(w * fx, na.rm = TRUE)
    if (y > from) born <- born + b * pFemale
    w <- c(b * pFemale, w[-n] * px_w[-n])
    m <- c(b * (1 - pFemale), m[-n] * px_m[-n])
  }
  born
}
targetEgoWomen <- 15000
initialSize <- round(targetEgoWomen / womenBornPerPerson(st, a$fx, a$px_women, a$px_men, pf))
initialSize <- min(max(initialSize, 20000), 1000000)
opop <- socsimStablePop(st$women, st$men, initPop = initialSize)
utils::write.table(opop, "presim.opop", row.names = FALSE, col.names = FALSE)
writeLines(character(0), "presim.omar")
cat("Initial population:", nrow(opop), "persons written to presim.opop\n")


# ==== 2. Socsim ====

if (!requireNamespace("rsocsim", quietly = TRUE)) {
  stop("rsocsim is not installed: remotes::install_github(\"MPIDR/rsocsim\")")
}
# Two runs on the same rates and initial population: KDS_2100.sup (bint 0, hetfert 0: the births
# of a woman are a Poisson process at the rates of the run) and KDS_2100_het.sup (bint 12, hetfert 1).
# Each runs in its own R process: a second simulation in the same R session can hang.
# Socsim creates its result files when the run starts and writes them when it ends. In a folder
# kept in step by Google Drive, Dropbox or OneDrive, the synchronisation can take over a new file
# during a run of more than a few seconds, and the population file is then left empty. Socsim is
# therefore run in a temporary folder of this computer, and its results are copied back here.
#
# Socsim raises the birth rates to make up for the minimum birth interval, but as if every woman
# had the same rates: with heterogeneous fertility the most fertile women lose births, and the
# total fertility of KDS_2100_het.sup came out about 4 per cent low (2.89 for 3.01 with KDS_1898).
# Its birth rates are therefore scaled by the ratio of the total fertility of the run to the one
# Socsim realised, and Socsim is run again; fertility_calibration.txt records the two runs.

rscript <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
targetTFR <- sum(a$fx)

# period total fertility of a Socsim population, women aged 10 to 59, from 100 years after the
# start (the initial population) to the end of the simulation
socsimTFR <- function(opopFile) {
  op <- utils::read.table(opopFile)[, c(1, 2, 5, 6, 13)]
  names(op) <- c("pid", "fem", "dob", "mom", "dod")
  t1  <- max(op$dob[op$mom == 0]) + 100 * 12
  t2  <- max(op$dob)
  op$dod[op$dod == 0] <- t2
  w   <- op[op$fem == 1, ]
  kid <- op[op$dob >= t1 & op$dob < t2 & op$mom > 0, ]
  ageMother <- (kid$dob - w$dob[match(kid$mom, w$pid)]) %/% 12
  tfr <- 0
  for (x in 10:59) {
    lo   <- pmax(w$dob + 12 * x, t1)
    hi   <- pmin(w$dob + 12 * (x + 1), w$dod, t2)
    expo <- sum(pmax(hi - lo, 0)) / 12
    if (expo > 0) tfr <- tfr + sum(ageMother == x, na.rm = TRUE) / expo
  }
  tfr
}

# the rate file with every rate multiplied by factor
scaleRates <- function(file, factor) {
  l <- readLines(file)
  isRate <- grepl("^[0-9]+ [0-9]+ [0-9.eE+-]+$", l)
  parts  <- strsplit(l[isRate], " ")
  l[isRate] <- vapply(parts, function(p) paste(p[1], p[2], format(as.numeric(p[3]) * factor, digits = 12)),
                      character(1))
  writeLines(l, file)
}

runSocsim <- function(work, sup) {
  go <- file.path(work, "go.R")
  writeLines(sprintf("rsocsim::socsim(%s, %s, %s)", deparse(normalizePath(work, winslash = "/")),
                     deparse(sup), deparse(as.character(seed))), go)
  system2(rscript, shQuote(go))
  list.files(work, pattern = "^sim_results", full.names = TRUE)
}

for (sup in c("KDS_2100.sup", "KDS_2100_het.sup")) {
  if (!file.exists(sup)) next
  work <- file.path(tempdir(), paste0("socsim_", sub("\\.sup$", "", sup), "_", seed))
  unlink(work, recursive = TRUE)
  dir.create(file.path(work, "rates"), recursive = TRUE)
  file.copy(c(sup, "presim.opop", "presim.omar"), work)
  file.copy(file.path("rates", c("fert", "mort", "marriage")), file.path(work, "rates"))
  cat("\nSocsim with", sup, "\n")
  res  <- runSocsim(work, sup)
  note <- character()
  if (grepl("_het\\.sup$", sup) && length(res) == 1) {
    tfr1   <- socsimTFR(file.path(res, "result.opop"))
    factor <- targetTFR / tfr1
    note   <- sprintf("First run: total fertility %.3f for %.3f; birth rates multiplied by %.4f", tfr1,
                      targetTFR, factor)
    cat(note, "\n")
    if (abs(factor - 1) > 0.005) {
      unlink(res, recursive = TRUE)
      scaleRates(file.path(work, "rates", "fert"), factor)
      res  <- runSocsim(work, sup)
      tfr2 <- socsimTFR(file.path(res, "result.opop"))
      note <- c(note, sprintf("Second run: total fertility %.3f", tfr2))
      cat(note[2], "\n")
    }
  }
  for (d in res) {
    if (length(note) > 0) writeLines(note, file.path(d, "fertility_calibration.txt"))
    file.copy(d, getwd(), recursive = TRUE, overwrite = TRUE)
    copied <- file.path(getwd(), basename(d), "result.opop")
    if (!file.exists(copied) || file.size(copied) == 0 ||
        file.size(copied) != file.size(file.path(d, "result.opop"))) {
      warning("result.opop is missing, empty or not copied completely in ", dirname(copied))
    } else {
      cat("Results copied to", dirname(copied), "\n")
    }
  }
  unlink(work, recursive = TRUE)
}
