# >>> Claude 2026-11-24 start  new file
# kinfert_coherence.R
#
# Are the results of a series of runs coherent? Four groups of tables, each
# with one row per run (or per run and sex, or per run and kin type), from the
# big table of kinfert_parquet.R:
#
#   kf_runs_status       each run folder: finished or not, the checks of
#                        verification.txt that failed, the time it took
#   kf_cohort_inputs     the values the cohort file asks for, interpolated to
#                        the cohorts simulated, as KinFert interpolates them
#   kf_coh_demography    what the egos of each run did: life expectancy,
#                        unions, separations, total fertility, parity
#                        progression ratios; kf_coh_compare puts them next to
#                        the inputs
#   kf_coh_kin           the number of relatives of each kin type per ego:
#                        born, alive at ego's death, alive at ego's 50th
#                        birthday, dead while ego was alive
#   kf_coh_consistency   counts of rows that contradict others: children
#                        counted and children written, a child born after the
#                        death of the mother, an heir dead before ego, shares
#                        that do not sum to one... Every count should be 0, or
#                        has an explanation
#   kf_coh_decedents     one row per ego and decedent, for every run: the big
#                        table of the analysis of ego's decedents
#   kf_coh_egos          one row per ego, with heirs and decedents summarised
#
# Needs kinfert_read.R, kinfert_cohorts.R, kinfert_parquet.R, data.table, DBI
# and duckdb. The queries run in DuckDB on the Parquet files; only the tables
# come back into R. The queries that join the relatives with their parents go
# run by run, so that the memory needed is that of one run.


# ==== 1. The run folders ====

# kf_runs_status: one row per <run>_results folder under the folders given:
# whether the run finished (verification.txt is written at the very end),
# whether the log says FINISHED, the number of checks that failed and which,
# the problems the program reported, the number of egos, and the time.
kf_runs_status <- function(runsDirs) {
  dirs <- unlist(lapply(runsDirs, function(d)
    list.dirs(d, recursive = TRUE, full.names = TRUE)))
  dirs <- dirs[grepl("_results$", dirs)]
  rows <- lapply(dirs, function(d) {
    run <- sub("_results$", "", basename(d))
    logFile <- file.path(d, paste0(run, "_LOG.TXT"))
    verFile <- file.path(d, "verification.txt")
    log <- if (file.exists(logFile)) readLines(logFile, warn = FALSE) else character(0)
    ver <- if (file.exists(verFile)) readLines(verFile, warn = FALSE) else character(0)
    grab <- function(lines, pattern) {
      x <- grep(pattern, lines, value = TRUE)
      if (length(x)) sub(pattern, "\\1", x[1]) else NA_character_
    }
    failedLines <- grep("^\\w+\\s+(invariant|failure point|value|distribution), \\d+ failures?$",
                        ver, value = TRUE)
    failed <- if (length(failedLines)) {
      paste(sub("^(\\w+)\\s+.*, (\\d+) failures?$", "\\1 (\\2)", failedLines), collapse = "; ")
    } else ""
    zips <- list.files(d, pattern = "_EgoGenealogy\\.csv\\.zip$")
    data.table::data.table(
      run = run,
      folder = d,
      finished = file.exists(verFile),
      log = if (!length(log)) "missing" else if (any(grepl("F I N I S H E D", log))) "finished"
            else if (any(grepl("S T O P P E D", log))) "stopped" else "incomplete",
      genealogyZip = length(zips) == 1,
      egos = suppressWarnings(as.integer(grab(log, ".*Nb of egos:\\s+(\\d+).*"))),
      checks = grab(ver, "^(\\d+ checks ran.*)$"),
      failed = failed,
      problems = sum(grepl("^\\s+(===>|WARNING ==>|ERROR ==>)", ver)),
      started = grab(log, "^Started: (.*)$"),
      duration = grab(log, ".*Total main computation lasted: (.*)$")
    )
  })
  out <- data.table::rbindlist(rows)
  data.table::setorder(out, run)
  out[]
}


# ==== 2. What the cohort file asks for ====

# kf_ppr_tfr: the total fertility implied by parity progression ratios
# p[1] = PPR_0, p[2] = PPR_1, ... The last ratio applies to every parity from
# its own on, as in KinFert, so the tail is a geometric series:
# P(N >= k) = p0 p1 ... p(k-1), TFR = sum over k of P(N >= k).
kf_ppr_tfr <- function(p) {
  K <- length(p)
  P <- cumprod(p)                       # P(N >= 1), ..., P(N >= K)
  last <- p[K]
  if (last >= 1) return(Inf)
  sum(P[-K]) + P[K] / (1 - last)
}

# kf_cohort_inputs: the cohort file, interpolated linearly to the cohorts
# asked for (KinFert interpolates the cohorts between those of the file in
# the same way), with the total fertility implied by the PPRs (TFR_input).
kf_cohort_inputs <- function(cohortFile, cohorts) {
  x <- data.table::fread(cohortFile)
  data.table::setorder(x, COHORT)
  out <- data.table::data.table(cohort = as.integer(cohorts))
  for (col in setdiff(names(x), "COHORT")) {
    if (!is.numeric(x[[col]])) next
    data.table::set(out, j = col, value = stats::approx(x$COHORT, x[[col]], xout = cohorts, rule = 2)$y)
  }
  pprCols <- grep("^PPR_\\d+$", names(out), value = TRUE)
  pprCols <- pprCols[order(as.integer(sub("PPR_", "", pprCols)))]
  out[, TFR_input := apply(as.matrix(.SD), 1, kf_ppr_tfr), .SDcols = pprCols]
  out[]
}


# ==== 3. What the egos did ====

# kf_coh_demography: one row per run and sex of ego.
#   egos, e0               number of egos, their mean age at death
#   alive50                egos alive at age 50
#   everUnion50            of those, the share who had entered a union before 50
#   meanAgeFirstUnion      mean age at first union, of the egos ever in union
#   firstEndSep, firstEndWid, firstEndDeath, firstEndNone
#                          how the first union ended, of the egos ever in union:
#                          separation, death of the partner, death of ego, no end
#   repartnerSep, repartnerWid
#                          share with a second union after a first one ended by
#                          separation, by the death of the partner
#   tfrUnion50             mean number of children of the egos alive at 50 who
#                          entered a union (KinFert's TFR_output, for women)
#   tfrAll50               the same for every ego alive at 50
# and, as attribute "parity", the distribution of the number of children of
# the women alive at 50 who entered a union, one row per run and parity.
kf_coh_demography <- function(con) {
  firstAge <- "TRY_CAST(split_part(ageUnion, ';', 1) AS DOUBLE)"
# >>> Claude 2026-11-26 start  repartnering below 60, cases and z
  # Repartnering is possible only when the union ends by age 79 and the new union starts by
  # 74 for a woman, 79 for a man (repartnering_duration in Nuptiality.pas). In the recent
  # cohorts the first union ends by widowhood at 90 on average, so the share of all the widowed
  # who repartner (0.05 in v2090) says nothing about REPARTNERING_WIDOWHOOD (0.72 asked; 0.95
  # among the women widowed before 60). The shares are now those of the first unions that ended
  # before 60, with their number (nSep60, nWid60), the mean age at widowhood, and the number of
  # egos ever in union (nInUnion).
#   firstEnd <- "split_part(causeEndUnion, ';', 1)"
#   sql <- paste0("
#     SELECT run, cohort, sex,
#       count(*) AS egos,
#       avg(ageDeath) AS e0,
#       sum(CASE WHEN ageDeath >= 50 THEN 1 ELSE 0 END) AS alive50,
#       avg(CASE WHEN ageDeath >= 50 THEN
#             CASE WHEN nUnion > 0 AND ", firstAge, " < 50 THEN 1.0 ELSE 0.0 END END) AS everUnion50,
#       avg(CASE WHEN nUnion > 0 THEN ", firstAge, " END) AS meanAgeFirstUnion,
#       avg(CASE WHEN nUnion > 0 THEN CASE WHEN ", firstEnd, " = 'Sep' THEN 1.0 ELSE 0.0 END END) AS firstEndSep,
#       avg(CASE WHEN nUnion > 0 THEN CASE WHEN ", firstEnd, " = 'Wid' THEN 1.0 ELSE 0.0 END END) AS firstEndWid,
#       avg(CASE WHEN nUnion > 0 THEN CASE WHEN ", firstEnd, " = 'Death' THEN 1.0 ELSE 0.0 END END) AS firstEndDeath,
#       avg(CASE WHEN nUnion > 0 THEN CASE WHEN ", firstEnd, " NOT IN ('Sep', 'Wid', 'Death') THEN 1.0 ELSE 0.0 END END) AS firstEndNone,
#       avg(CASE WHEN ", firstEnd, " = 'Sep' THEN CASE WHEN nUnion >= 2 THEN 1.0 ELSE 0.0 END END) AS repartnerSep,
#       avg(CASE WHEN ", firstEnd, " = 'Wid' THEN CASE WHEN nUnion >= 2 THEN 1.0 ELSE 0.0 END END) AS repartnerWid,
#       avg(CASE WHEN ageDeath >= 50 AND nUnion > 0 THEN nChildren END) AS tfrUnion50,
#       avg(CASE WHEN ageDeath >= 50 THEN nChildren END) AS tfrAll50
#     FROM egos
#     GROUP BY run, cohort, sex
#     ORDER BY run, sex")
  firstEnd <- "split_part(causeEndUnion, ';', 1)"
  firstEndAge <- "TRY_CAST(split_part(ageEndUnion, ';', 1) AS DOUBLE)"
  sql <- paste0("
    SELECT run, cohort, sex,
      count(*) AS egos,
      avg(ageDeath) AS e0,
      sum(CASE WHEN ageDeath >= 50 THEN 1 ELSE 0 END) AS alive50,
      avg(CASE WHEN ageDeath >= 50 THEN
            CASE WHEN nUnion > 0 AND ", firstAge, " < 50 THEN 1.0 ELSE 0.0 END END) AS everUnion50,
      avg(CASE WHEN nUnion > 0 THEN ", firstAge, " END) AS meanAgeFirstUnion,
      avg(CASE WHEN nUnion > 0 THEN CASE WHEN ", firstEnd, " = 'Sep' THEN 1.0 ELSE 0.0 END END) AS firstEndSep,
      avg(CASE WHEN nUnion > 0 THEN CASE WHEN ", firstEnd, " = 'Wid' THEN 1.0 ELSE 0.0 END END) AS firstEndWid,
      avg(CASE WHEN nUnion > 0 THEN CASE WHEN ", firstEnd, " = 'Death' THEN 1.0 ELSE 0.0 END END) AS firstEndDeath,
      avg(CASE WHEN nUnion > 0 THEN CASE WHEN ", firstEnd, " NOT IN ('Sep', 'Wid', 'Death') THEN 1.0 ELSE 0.0 END END) AS firstEndNone,
      avg(CASE WHEN ", firstEnd, " = 'Sep' AND ", firstEndAge, " < 60 THEN CASE WHEN nUnion >= 2 THEN 1.0 ELSE 0.0 END END) AS repartnerSep,
      sum(CASE WHEN ", firstEnd, " = 'Sep' AND ", firstEndAge, " < 60 THEN 1 ELSE 0 END) AS nSep60,
      avg(CASE WHEN ", firstEnd, " = 'Wid' AND ", firstEndAge, " < 60 THEN CASE WHEN nUnion >= 2 THEN 1.0 ELSE 0.0 END END) AS repartnerWid,
      sum(CASE WHEN ", firstEnd, " = 'Wid' AND ", firstEndAge, " < 60 THEN 1 ELSE 0 END) AS nWid60,
      avg(CASE WHEN ", firstEnd, " = 'Wid' THEN ", firstEndAge, " END) AS meanAgeWidowhood,
      sum(CASE WHEN nUnion > 0 THEN 1 ELSE 0 END) AS nInUnion,
      avg(CASE WHEN ageDeath >= 50 AND nUnion > 0 THEN nChildren END) AS tfrUnion50,
      avg(CASE WHEN ageDeath >= 50 THEN nChildren END) AS tfrAll50
    FROM egos
    GROUP BY run, cohort, sex
    ORDER BY run, sex")
# <<< Claude 2026-11-26 end
  out <- kf_query(con, sql)
# >>> Claude 2026-11-26 start  parity NA
#   parity <- kf_query(con, "
#     SELECT run, nChildren AS parity, count(*) AS women
#     FROM egos
#     WHERE sex = 'F' AND ageDeath >= 50 AND nUnion > 0
#     GROUP BY run, nChildren
#     ORDER BY run, nChildren")
  # the egos with no number of children (a run written without that column) are left out
  parity <- kf_query(con, "
    SELECT run, nChildren AS parity, count(*) AS women
    FROM egos
    WHERE sex = 'F' AND ageDeath >= 50 AND nUnion > 0 AND nChildren IS NOT NULL
    GROUP BY run, nChildren
    ORDER BY run, nChildren")
# <<< Claude 2026-11-26 end
  attr(out, "parity") <- parity
  out
}

# kf_ppr_from_parity: parity progression ratios from a distribution of the
# number of children (one row per run and parity), PPR_j = P(N > j) / P(N >= j),
# with the parities from maxParity on grouped (their mean ratio, as in the
# verification of KinFert).
kf_ppr_from_parity <- function(parity, maxParity = 6) {
  parity <- data.table::as.data.table(parity)
# >>> Claude 2026-11-26 start  parity NA
  # a missing parity or count gave NA sums and stopped the if below
  parity <- parity[!is.na(parity) & !is.na(women)]
# <<< Claude 2026-11-26 end
  parity[, {
    n <- sapply(0:maxParity, function(j) sum(women[parity >= j]))
    above <- sapply(0:maxParity, function(j) sum(women[parity > j]))
    # the last ratio: births of order maxParity + 1 and above over women at
    # parity maxParity and above, as a mean ratio
    lastAbove <- sum(pmax(parity - maxParity, 0) * women)
    lastAt <- sum(pmax(parity - maxParity + 1, 0) * women * (parity >= maxParity))
    ppr <- above / n
# >>> Claude 2026-11-26 start  parity NA
#     ppr[maxParity + 1] <- if (lastAt > 0) lastAbove / lastAt else NA_real_
    ppr[maxParity + 1] <- if (isTRUE(lastAt > 0)) lastAbove / lastAt else NA_real_
# <<< Claude 2026-11-26 end
    list(ppr = paste0("PPR_", 0:maxParity), value = ppr, women = n)
  }, by = run]
}

# kf_coh_compare: the inputs and the outputs side by side, one row per run,
# sex and quantity: the value asked for, the value obtained, the difference.
# The quantities that the cohort file does not define for both sexes are
# compared for women only.
kf_coh_compare <- function(demography, inputs) {
  d <- data.table::copy(demography)
  inp <- data.table::copy(inputs)
  rows <- list()
# >>> Claude 2026-11-26 start  repartnering below 60, cases and z
  # n: the number of cases the share obtained is computed from, when the quantity is a share
#   add <- function(name, sexes, obsCol, inCols) {
#     for (s in sexes) {
#       x <- d[sex == s, c("run", "cohort", obsCol), with = FALSE]
#       inCol <- if (length(inCols) == 2) inCols[if (s == "F") 1 else 2] else inCols
#       if (!inCol %in% names(inp)) next
#       x <- inp[, c("cohort", inCol), with = FALSE][x, on = "cohort"]
#       data.table::setnames(x, c(obsCol, inCol), c("obtained", "asked"))
  add <- function(name, sexes, obsCol, inCols, nCol = NULL) {
    for (s in sexes) {
      x <- d[sex == s, c("run", "cohort", obsCol, nCol), with = FALSE]
      if (is.null(nCol)) x[, n := NA_real_] else data.table::setnames(x, nCol, "n")
      x[, n := as.numeric(n)]
      inCol <- if (length(inCols) == 2) inCols[if (s == "F") 1 else 2] else inCols
      if (!inCol %in% names(inp)) next
      x <- inp[, c("cohort", inCol), with = FALSE][x, on = "cohort"]
      data.table::setnames(x, c(obsCol, inCol), c("obtained", "asked"))
# <<< Claude 2026-11-26 end
      x[, `:=`(quantity = name, sex = s)]
      rows[[length(rows) + 1]] <<- x
    }
  }
  add("life expectancy at birth", c("F", "M"), "e0",
      c("LIFE_EXPECTANCY_AT_BIRTH_WOMEN", "LIFE_EXPECTANCY_AT_BIRTH_MEN"))
# >>> Claude 2026-11-26 start  repartnering below 60, cases and z
#   add("ever in union by 50", c("F", "M"), "everUnion50",
#       c("EVER_INUNION_PROP", "EVER_INUNION_PROP_MEN"))
#   add("mean age at first union", c("F", "M"), "meanAgeFirstUnion",
#       c("MEAN_AGE_UNION", "MEAN_AGE_UNION_MEN"))
#   add("repartnering after separation", c("F", "M"), "repartnerSep",
#       c("REPARTNERING_WOMEN", "REPARTNERING_MEN"))
#   add("repartnering after widowhood", c("F", "M"), "repartnerWid",
#       c("REPARTNERING_WIDOWHOOD_WOMEN", "REPARTNERING_WIDOWHOOD_MEN"))
#   add("first union ended by separation", "F", "firstEndSep", "SEPARATION")
  add("ever in union by 50", c("F", "M"), "everUnion50",
      c("EVER_INUNION_PROP", "EVER_INUNION_PROP_MEN"), "alive50")
  add("mean age at first union", c("F", "M"), "meanAgeFirstUnion",
      c("MEAN_AGE_UNION", "MEAN_AGE_UNION_MEN"))
  add("repartnering after separation before 60", c("F", "M"), "repartnerSep",
      c("REPARTNERING_WOMEN", "REPARTNERING_MEN"), "nSep60")
  add("repartnering after widowhood before 60", c("F", "M"), "repartnerWid",
      c("REPARTNERING_WIDOWHOOD_WOMEN", "REPARTNERING_WIDOWHOOD_MEN"), "nWid60")
  add("first union ended by separation", "F", "firstEndSep", "SEPARATION", "nInUnion")
# <<< Claude 2026-11-26 end
  add("total fertility (women in union, alive at 50)", "F", "tfrUnion50", "TFR_input")
  out <- data.table::rbindlist(rows, use.names = TRUE)
  ppr <- kf_ppr_from_parity(attr(demography, "parity"))
  if (nrow(ppr)) {
    ppr <- d[sex == "F", .(run, cohort)][ppr, on = "run"]
    long <- data.table::melt(inp, id.vars = "cohort",
                             measure.vars = grep("^PPR_\\d+$", names(inp), value = TRUE),
                             variable.name = "ppr", value.name = "asked")
    long[, ppr := as.character(ppr)]
    ppr <- long[ppr, on = .(cohort, ppr)]
# >>> Claude 2026-11-26 start  repartnering below 60, cases and z
#     out <- rbind(out, ppr[, .(cohort, asked, run, obtained = value,
#                               quantity = paste("parity progression ratio", sub("PPR_", "", ppr)),
#                               sex = "F")], use.names = TRUE)
    out <- rbind(out, ppr[, .(cohort, asked, run, obtained = value,
                              quantity = paste("parity progression ratio", sub("PPR_", "", ppr)),
                              sex = "F", n = as.numeric(women))], use.names = TRUE, fill = TRUE)
# <<< Claude 2026-11-26 end
  }
  out[, difference := obtained - asked]
# >>> Claude 2026-11-26 start  repartnering below 60, cases and z
#   out[, relative := data.table::fifelse(asked != 0, difference / asked, NA_real_)]
#   data.table::setcolorder(out, c("run", "cohort", "sex", "quantity", "asked", "obtained",
#                                  "difference", "relative"))
  out[, relative := data.table::fifelse(asked != 0, difference / asked, NA_real_)]
  # z: the difference in standard errors of a share among n cases, for the shares; with few
  # cases a large relative difference can be chance, a z beyond 3 seldom is
  out[, z := data.table::fifelse(!is.na(n) & n > 0 & asked > 0 & asked < 1,
                                 difference / sqrt(asked * (1 - asked) / n), NA_real_)]
  data.table::setcolorder(out, c("run", "cohort", "sex", "quantity", "asked", "obtained",
                                 "difference", "relative", "n", "z"))
# <<< Claude 2026-11-26 end
  data.table::setorder(out, quantity, sex, cohort)
  out[]
}


# ==== 4. Relatives per ego ====

# kf_coh_kin: one row per run and kin type: the mean number per ego of the
# relatives of that type written in the file (born), alive at ego's death,
# dead while ego was alive, and alive on ego's 50th birthday (this last one
# among the egos who reached 50).
kf_coh_kin <- function(con, runs = kf_runs_in(con), verbose = TRUE) {
  rows <- lapply(runs, function(r) {
    if (verbose) cat("kin counts,", r, "\n")
    rr <- kf_sql_string(r)
    kf_query(con, paste0("
      WITH e AS (
        SELECT Family, cohort, yBirthFloat AS eb, yDeathFloat AS ed,
               ageDeath >= 50 AS reached50
        FROM egos WHERE run = ", rr, "),
      n AS (SELECT count(*) AS egos, sum(CASE WHEN reached50 THEN 1 ELSE 0 END) AS egos50 FROM e)
      SELECT ", rr, " AS run, any_value(e.cohort) AS cohort, k.kinType,
        count(*) / any_value(n.egos) AS born,
        sum(CASE WHEN k.yBirthFloat <= e.ed AND k.yDeathFloat > e.ed THEN 1 ELSE 0 END)
          / any_value(n.egos) AS aliveAtEgoDeath,
        sum(CASE WHEN k.yDeathFloat > e.eb AND k.yDeathFloat <= e.ed THEN 1 ELSE 0 END)
          / any_value(n.egos) AS diedWhileEgoAlive,
        sum(CASE WHEN e.reached50 AND k.yBirthFloat <= e.eb + 50 AND k.yDeathFloat > e.eb + 50
                 THEN 1 ELSE 0 END) / any_value(n.egos50) AS aliveAtEgo50
      FROM kin k JOIN e ON k.Family = e.Family, n
      WHERE k.run = ", rr, " AND k.kinType <> 'ego'
      GROUP BY k.kinType"))
  })
  out <- data.table::rbindlist(rows)
  data.table::setorder(out, kinType, run)
  out[]
}

# kf_coh_jumps: the series of kf_coh_kin (or any table with run, cohort and
# numeric columns) where a cohort differs from the mean of its two neighbours
# by more than tolerance (relative): a jump between successive cohorts that
# the inputs do not explain is worth a look.
kf_coh_jumps <- function(x, by = "kinType", value = "aliveAtEgoDeath", tolerance = 0.15,
                         minimum = 0.05) {
  x <- data.table::copy(data.table::as.data.table(x))
  data.table::setorderv(x, c(by, "cohort"))
  x[, v := get(value)]
  x[, neighbours := (data.table::shift(v) + data.table::shift(v, type = "lead")) / 2, by = by]
  x[, jump := (v - neighbours) / neighbours]
  out <- x[!is.na(jump) & abs(jump) > tolerance & pmax(v, neighbours) > minimum,
           c(by, "run", "cohort", "v", "neighbours", "jump"), with = FALSE]
  data.table::setnames(out, "v", value)
  out[]
}


# ==== 5. Rows that contradict others ====

# kf_coh_consistency: one row per run and check, with the number of cases
# examined and the number of cases that fail. The tolerances are in years.
#   children          ego's nChildren and the number of rows of ego's children
#   partners          ego's nUnion and the number of rows of ego's partners
#                     (a partner met twice is one row: a difference is not
#                     always an error)
#   siblings          the mother's nChildren - 1 and the siblings of ego with
#                     the same mother
#   bornAfterMother   a child born after the death of the mother
#   motherAge         a mother younger than 12 or older than 56 at the birth
#   bornAfterFather   a child born more than eleven months after the death
#                     of the father (a pregnancy of nine months, and the dates
#                     of death and of conception drawn within their months:
#                     tests on runs of November 2026 found gaps up to 0.91
#                     year, none above)
#   deathBeforeBirth  a death before the birth
#   ageDeath          ageDeath and yDeathFloat - yBirthFloat differ by more
#                     than 0.01 year
#   unionAfterDeath   a union that starts after the death of the person
#   unionEndBeforeStart  a union that ends before it starts
#   heirsCount, heirsShares, heirsMissing, heirsKinType, heirsDead
#                     ego's heirs: the lists have nHeirs items; the shares sum
#                     to 1 (within the rounding of three decimals); every heir
#                     is a row of the family, of the kin type written, alive
#                     (or conceived) at ego's death
#   decedentsCount, decedentsShares, decedentsMissing, decedentsKinType,
#   decedentsTiming   ego's decedents: the lists have nDecedents items, each
#                     share between 0 and 1, every decedent a row of the
#                     family, of the kin type written, dead while ego was
#                     alive (or conceived)
kf_coh_consistency <- function(con, runs = kf_runs_in(con), verbose = TRUE) {
  one <- function(r) {
    if (verbose) cat("consistency,", r, "\n")
    rr <- kf_sql_string(r)
    q <- function(sql) kf_query(con, sql)
    res <- list()
    put <- function(check, cases, failed) {
      res[[length(res) + 1]] <<- data.table::data.table(run = r, check = check,
                                                         cases = as.numeric(cases),
                                                         failed = as.numeric(failed))
    }
    x <- q(paste0("
      WITH c AS (SELECT Family, count(*) AS n FROM kin
                 WHERE run = ", rr, " AND kinType = 'child' GROUP BY Family),
           p AS (SELECT Family, count(*) AS n FROM kin
                 WHERE run = ", rr, " AND kinType = 'partner' GROUP BY Family)
      SELECT count(*) AS egos,
        sum(CASE WHEN coalesce(c.n, 0) <> e.nChildren THEN 1 ELSE 0 END) AS children,
        sum(CASE WHEN coalesce(p.n, 0) <> e.nUnion THEN 1 ELSE 0 END) AS partners
      FROM egos e LEFT JOIN c ON e.Family = c.Family LEFT JOIN p ON e.Family = p.Family
      WHERE e.run = ", rr))
    put("children", x$egos, x$children)
    put("partners", x$egos, x$partners)
    x <- q(paste0("
      WITH e AS (SELECT Family, id, idMother FROM egos WHERE run = ", rr, "),
           m AS (SELECT Family, nChildren FROM kin WHERE run = ", rr, " AND kinType = 'mother'),
           s AS (SELECT k.Family, count(*) AS n FROM kin k JOIN e ON k.Family = e.Family
                 WHERE k.run = ", rr, " AND k.kinType = 'sibling' AND k.idMother = e.idMother
                 GROUP BY k.Family)
      SELECT count(*) AS cases,
        sum(CASE WHEN coalesce(s.n, 0) <> m.nChildren - 1 THEN 1 ELSE 0 END) AS failed
      FROM e JOIN m ON e.Family = m.Family LEFT JOIN s ON e.Family = s.Family"))
    put("siblings", x$cases, x$failed)
    x <- q(paste0("
      SELECT count(*) AS cases,
        sum(CASE WHEN k.yBirthFloat > m.yDeathFloat + 0.001 THEN 1 ELSE 0 END) AS bornAfterMother,
        sum(CASE WHEN k.yBirthFloat - m.yBirthFloat < 12
                   OR k.yBirthFloat - m.yBirthFloat > 56 THEN 1 ELSE 0 END) AS motherAge
      FROM kin k JOIN kin m ON k.Family = m.Family AND k.idMother = m.id
      WHERE k.run = ", rr, " AND m.run = ", rr))
    put("bornAfterMother", x$cases, x$bornAfterMother)
    put("motherAge", x$cases, x$motherAge)
    x <- q(paste0("
      SELECT count(*) AS cases,
        sum(CASE WHEN k.yBirthFloat > f.yDeathFloat + 11 / 12 THEN 1 ELSE 0 END) AS bornAfterFather
      FROM kin k JOIN kin f ON k.Family = f.Family AND k.idFather = f.id
      WHERE k.run = ", rr, " AND f.run = ", rr))
    put("bornAfterFather", x$cases, x$bornAfterFather)
    x <- q(paste0("
      SELECT count(*) AS cases,
        sum(CASE WHEN yDeathFloat < yBirthFloat THEN 1 ELSE 0 END) AS deathBeforeBirth,
        sum(CASE WHEN abs(yDeathFloat - yBirthFloat - ageDeath) > 0.01 THEN 1 ELSE 0 END) AS ageDeath
      FROM kin WHERE run = ", rr))
    put("deathBeforeBirth", x$cases, x$deathBeforeBirth)
    put("ageDeath", x$cases, x$ageDeath)
    x <- q(paste0("
      WITH u AS (
        SELECT ageDeath,
          unnest(string_split(ageUnion, ';')) AS a,
          unnest(string_split(ageEndUnion, ';')) AS b
        FROM kin WHERE run = ", rr, " AND nUnion > 0)
      SELECT count(*) AS cases,
        sum(CASE WHEN TRY_CAST(a AS DOUBLE) > ageDeath + 0.01 THEN 1 ELSE 0 END) AS unionAfterDeath,
        sum(CASE WHEN TRY_CAST(b AS DOUBLE) >= 0
                  AND TRY_CAST(b AS DOUBLE) < TRY_CAST(a AS DOUBLE) - 0.01 THEN 1 ELSE 0 END)
          AS unionEndBeforeStart
      FROM u"))
    put("unionAfterDeath", x$cases, x$unionAfterDeath)
    put("unionEndBeforeStart", x$cases, x$unionEndBeforeStart)
    for (side in c("heirs", "decedents")) {
      ids <- if (side == "heirs") "idHeirs" else "idDecedents"
      shares <- if (side == "heirs") "shareHeirs" else "shareInheritances"
      types <- if (side == "heirs") "typeKinHeirs" else "typeKinDecedents"
      n <- if (side == "heirs") "nHeirs" else "nDecedents"
      cols <- kf_query(con, "SELECT * FROM egos LIMIT 0")
      if (!all(c(ids, shares, types, n) %in% names(cols))) next
      x <- q(paste0("
        SELECT sum(CASE WHEN ", n, " > 0 THEN 1 ELSE 0 END) AS cases,
          sum(CASE WHEN ", n, " > 0 AND (len(string_split(", ids, ", ';')) <> ", n, "
                    OR len(string_split(", shares, ", ';')) <> ", n, "
                    OR len(string_split(", types, ", ';')) <> ", n, ") THEN 1 ELSE 0 END) AS count,
          sum(CASE WHEN ", n, " > 0 AND ",
                if (side == "heirs") {
                  paste0("abs(list_sum(TRY_CAST(string_split(", shares,
                         ", ';') AS DOUBLE[])) - 1) > 0.0005 * ", n, " + 0.0005")
                } else {
                  paste0("(list_min(TRY_CAST(string_split(", shares,
                         ", ';') AS DOUBLE[])) <= 0 OR list_max(TRY_CAST(string_split(",
                         shares, ", ';') AS DOUBLE[])) > 1)")
                },
              " THEN 1 ELSE 0 END) AS shares
        FROM egos WHERE run = ", rr))
      put(paste0(side, "Count"), x$cases, x$count)
      put(paste0(side, "Shares"), x$cases, x$shares)
      timing <- if (side == "heirs") {
        "h.yDeathFloat <= e.yDeathFloat OR h.yBirthFloat > e.yDeathFloat + 0.75"
      } else {
        "h.yDeathFloat > e.yDeathFloat OR h.yDeathFloat < e.yBirthFloat - 0.75"
      }
      x <- q(paste0("
        WITH u AS (
          SELECT Family, yBirthFloat, yDeathFloat,
            TRY_CAST(unnest(string_split(", ids, ", ';')) AS INTEGER) AS who,
            unnest(string_split(", types, ", ';')) AS kinType
          FROM egos WHERE run = ", rr, " AND ", n, " > 0)
        SELECT count(*) AS cases,
          sum(CASE WHEN h.id IS NULL THEN 1 ELSE 0 END) AS missing,
          sum(CASE WHEN h.id IS NOT NULL AND h.kinType <> u.kinType THEN 1 ELSE 0 END) AS kinType,
          sum(CASE WHEN h.id IS NOT NULL AND (",
            gsub("e\\.", "u.", timing), ") THEN 1 ELSE 0 END) AS timing
        FROM u LEFT JOIN (SELECT Family, id, kinType, yBirthFloat, yDeathFloat
                          FROM kin WHERE run = ", rr, ") h
          ON h.Family = u.Family AND h.id = u.who"))
      put(paste0(side, "Missing"), x$cases, x$missing)
      put(paste0(side, "KinType"), x$cases, x$kinType)
      put(paste0(side, if (side == "heirs") "Dead" else "Timing"), x$cases, x$timing)
    }
    data.table::rbindlist(res)
  }
  out <- data.table::rbindlist(lapply(runs, one))
  out[, share := data.table::fifelse(cases > 0, failed / cases, NA_real_)]
  out[]
}


# ==== 6. The tables of the inheritance analysis ====

# kf_coh_decedents: one row per ego and decedent, for every run (or the runs
# given): the ego (run, Family, egoId, sex, cohort, dates, age at death), the
# rank of the decedent in ego's list, the decedent (idDecedent, kinType, sex,
# dates), the share of the estate ego receives, the age of the decedent at
# death and ego's age at the inheritance. The column names are those
# kf_as_mEgoInheritsAll (kinfert_cohorts.R) expects. Only the result comes into
# memory: a few rows per ego.
kf_coh_decedents <- function(con, runs = NULL) {
  where <- if (is.null(runs)) "" else
    paste0(" AND run IN (", paste(kf_sql_string(runs), collapse = ", "), ")")
  kf_query(con, paste0("
    WITH u AS (
      SELECT run, Family, id AS egoId, sex, cohort, yBirthFloat AS egoBirth,
        yDeathFloat AS egoDeath, ageDeath,
        string_split(idDecedents, ';') AS ids,
        string_split(shareInheritances, ';') AS shares,
        string_split(typeKinDecedents, ';') AS kinds,
        unnest(range(1, nDecedents + 1)) AS rank
      FROM egos WHERE nDecedents > 0", where, "),
    d AS (
      SELECT run, Family, egoId, sex, cohort, egoBirth, egoDeath, ageDeath, rank,
        TRY_CAST(ids[rank] AS INTEGER) AS idDecedent,
        TRY_CAST(shares[rank] AS DOUBLE) AS share,
        kinds[rank] AS kinType
      FROM u)
    SELECT d.*, k.sex AS sexDecedent, k.yBirthFloat AS decedentBirth,
      k.yDeathFloat AS decedentDeath,
      k.yDeathFloat - k.yBirthFloat AS ageDecedentAtDeath,
      k.yDeathFloat - d.egoBirth AS egoAgeAtInheritance
    FROM d LEFT JOIN kin k ON k.run = d.run AND k.Family = d.Family AND k.id = d.idDecedent
    ORDER BY d.run, d.Family, d.rank"))
}

# kf_coh_egos: one row per ego, for every run (or the runs given): sex,
# cohort, dates, unions and children, the number of heirs and of decedents,
# the shares received added up, and the kin types of the heirs and of the
# decedents as written.
kf_coh_egos <- function(con, runs = NULL) {
  where <- if (is.null(runs)) "" else
    paste0(" WHERE run IN (", paste(kf_sql_string(runs), collapse = ", "), ")")
  cols <- names(kf_query(con, "SELECT * FROM egos LIMIT 0"))
  keep <- intersect(c("run", "Family", "id", "sex", "cohort", "yBirthFloat", "yDeathFloat",
                      "ageDeath", "nUnion", "nChildren", "nHeirs", "typeKinHeirs",
                      "nDecedents", "typeKinDecedents"), cols)
  extra <- if ("shareInheritances" %in% cols) {
    ", coalesce(list_sum(TRY_CAST(string_split(shareInheritances, ';') AS DOUBLE[])), 0) AS sumShares"
  } else ""
  kf_query(con, paste0("SELECT ", paste(keep, collapse = ", "), extra, " FROM egos", where,
                       " ORDER BY run, Family"))
}
# <<< Claude 2026-11-24 end
