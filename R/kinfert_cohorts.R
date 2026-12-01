# >>> Claude 2026-11-20 start  new file
# kinfert_cohorts.R
#
# Many runs at once: one run per birth cohort of egos, as in a study that
# simulates every fifth cohort from 1700 to 2100 with a cohort file of
# demographic parameters. Each run's individual kinship file is read once and
# reduced to a few small tables, saved next to each other; the tables of all
# the runs are then bound into big data frames for the analyses and plots.
#
# Needs kinfert_read.R, kinfert_inheritance.R, kinfert_validate.R and
# data.table.
#
#   files <- kf_find_runs("/Volumes/KinFertData/Inheritance")
#   kf_process_runs(files$file, outDir = "/Volumes/KinFertData/R")
#   egos  <- kf_bind_runs("/Volumes/KinFertData/R", "egos")
#   heirs <- kf_bind_runs("/Volumes/KinFertData/R", "heirs")
#   decs  <- kf_bind_runs("/Volumes/KinFertData/R", "decedents")
#
# THE TABLES saved for each run (one .rds file per run, a list):
#   egos       one row per ego: dates, cohort, kf_heirs_by_ego and
#              kf_decedents_by_ego, the numbers of potential heirs and of
#              potential decedents, and the number of relatives of each kin
#              type alive at ego's death (alive_<name>)
#   heirs      one row per ego and heir (kf_heirs)
#   decedents  one row per ego and decedent (kf_decedents)
#   kinCounts  one row per ego and kin type: born, alive at ego's death, died
#              while ego was alive
#   checks     kf_check_inheritance, and kf_validate on a sample of families
#              when validateFamilies > 0
#   info       the file, its format, the date of processing
# In the bound tables, the column run names the run, and run + Family
# identifies an ego (family numbers start at 1 in every run).


# ==== 1. Finding the runs ====

# >>> Claude 2026-11-24 start  KF-259
# # kf_find_runs: the individual kinship files under a folder, one per run.
# # A run that has both the .csv and the .csv.zip is listed once, with the
# # .csv.
# kf_find_runs <- function(root, pattern = "_EgoGenealogy\\.csv(\\.zip)?$",
#                          recursive = TRUE) {
#   files <- list.files(root, pattern = pattern, recursive = recursive,
#                       full.names = TRUE, ignore.case = TRUE)
#   runs <- data.table::data.table(
#     run = sub("_EgoGenealogy\\.csv(\\.zip)?$", "", basename(files), ignore.case = TRUE),
#     file = files,
#     zipped = grepl("\\.zip$", files, ignore.case = TRUE),
#     sizeMB = round(file.size(files) / 1e6, 1)
#   )
#   data.table::setorder(runs, run, zipped)
#   runs[!duplicated(run)]
# }

# kf_find_runs: the individual kinship files under a folder, one per run.
# A run counts as finished when its folder holds verification.txt, which
# KinFert writes at the very end; the others (a run still going on, or one
# that stopped) are left out unless unfinished = TRUE. A run that has both
# the .csv and the .csv.zip is listed once, with the zip: when KinFert zips
# the file it deletes the .csv, and what is left beside the zip is a stub
# (Google Drive left .csv files of 0 or 256 bytes there in November 2026),
# or a .csv that could not be deleted.
kf_find_runs <- function(root, pattern = "_EgoGenealogy\\.csv(\\.zip)?$",
                         recursive = TRUE, unfinished = FALSE) {
  files <- list.files(root, pattern = pattern, recursive = recursive,
                      full.names = TRUE, ignore.case = TRUE)
  runs <- data.table::data.table(
    run = sub("_EgoGenealogy\\.csv(\\.zip)?$", "", basename(files), ignore.case = TRUE),
    file = files,
    zipped = grepl("\\.zip$", files, ignore.case = TRUE),
    sizeMB = round(file.size(files) / 1e6, 1),
    finished = file.exists(file.path(dirname(files), "verification.txt"))
  )
  data.table::setorder(runs, run, -zipped)
  runs <- runs[!duplicated(run)]
  if (!unfinished) {
    if (any(!runs$finished)) {
      cat("Left out, not finished:", paste(runs[finished == FALSE, run], collapse = ", "), "\n")
    }
    runs <- runs[finished == TRUE]
  }
  runs[]
}
# <<< Claude 2026-11-24 end


# ==== 2. One run ====

# kf_run_tables: the tables of one piece of a file (complete families).
# Used by kf_process_run as the FUN of kf_read.
kf_run_tables <- function(piece) {
  out <- list()
  hasDates <- all(c("yBirthFloat", "yDeathFloat") %in% names(piece))
  if (hasDates) kf_add_ego_dates(piece)
  egos <- kf_egos(piece)
  keep <- intersect(c("Family", "id", "cohort", "sex", "yBirthFloat", "yDeathFloat",
                      "ageDeath", "nUnion"), names(egos))
  egos <- egos[, ..keep]
  if ("idHeirs" %in% names(piece)) {
    out$heirs <- kf_heirs(piece)
    h <- kf_heirs_by_ego(piece, out$heirs)
    egos <- egos[h[, .(Family, nHeirs, branch, kinHeir, minDegree, maxDegree,
                       meanDegree, meanShare, maxShare, sumShare)], on = "Family"]
  }
  if ("idDecedents" %in% names(piece)) {
    out$decedents <- kf_decedents(piece)
    d <- kf_decedents_by_ego(piece, out$decedents)
    dcols <- c("Family", grep("^(nDecedents|sumShares|nFrom_|shareFrom_|ageFirst|ageLast)",
                              names(d), value = TRUE))
    egos <- egos[d[, ..dcols], on = "Family"]
  }
  if (hasDates) {
    states <- c("born", "aliveAtEgoDeath", "egoAliveAtKinDeath")
    counts <- lapply(states, function(s) {
      x <- kf_kin_counts(piece, s, wide = FALSE)
      data.table::setnames(x, "N", s)
      x
    })
    kc <- Reduce(function(a, b) a[b, on = .(Family, kinType)], counts)
    out$kinCounts <- kc
    # potential heirs: relatives of a kin type that can inherit, alive at
    # ego's death; potential decedents: relatives ego can inherit from, dead
    # while ego was alive (the old potentialHeirs and potentialDecedents)
    pot <- kc[, .(potentialHeirs = sum(aliveAtEgoDeath[kinType %in% names(KF_HEIR_BRANCH)]),
                  potentialDecedents = sum(egoAliveAtKinDeath[kinType %in% KF_POSSIBLE_DECEDENTS])),
              by = Family]
    egos <- egos[pot, on = "Family"]
    w <- data.table::dcast(kc, Family ~ kinType, value.var = "aliveAtEgoDeath")
    nm <- KF_KIN_TYPES$name[match(names(w)[-1], KF_KIN_TYPES$kinType)]
    data.table::setnames(w, c("Family", paste0("alive_", nm)))
    egos <- egos[w, on = "Family"]
  }
  out$egos <- egos
  out
}

# kf_process_run: read one file and save its tables to outDir/<run>.rds.
#   validateFamilies  number of families on which to apply kf_validate (0:
#                     none). Needs the fields listed in kinfert_validate.R
#   rules             "Spain" or "Catalonia", for kf_validate
#   chunkRows         passed to kf_read
kf_process_run <- function(file, outDir, run = NULL, validateFamilies = 0,
                           rules = "Spain", chunkRows = 2e6, overwrite = FALSE,
                           verbose = TRUE) {
  if (is.null(run)) run <- sub("_EgoGenealogy\\.csv(\\.zip)?$", "", basename(file))
  dir.create(outDir, showWarnings = FALSE, recursive = TRUE)
  target <- file.path(outDir, paste0(run, ".rds"))
  if (file.exists(target) && !overwrite) {
    if (verbose) cat(run, ": already done\n")
    return(invisible(target))
  }
  # Read once, building the tables piece by piece: only the tables stay in
  # memory, never the whole file.
  pieces <- list()
  info <- kf_read(file, chunkRows = chunkRows, verbose = verbose,
                  FUN = function(piece) {
                    pieces[[length(pieces) + 1]] <<- kf_run_tables(piece)
                    piece[0]
                  })
  bind <- function(name) {
    data.table::rbindlist(lapply(pieces, `[[`, name), use.names = TRUE, fill = TRUE)
  }
  res <- list(egos = bind("egos"), heirs = bind("heirs"),
              decedents = bind("decedents"), kinCounts = bind("kinCounts"))
  # Checks on the whole file would need it in memory again: they are run on a
  # sample of families, read a second time.
  checkFam <- if (validateFamilies > 0) {
    sample(res$egos$Family, min(validateFamilies, nrow(res$egos)))
  } else {
    head(res$egos$Family, 200)
  }
  sub <- kf_read(file, families = checkFam, chunkRows = chunkRows, verbose = FALSE)
  res$checks <- list(structure = kf_check_inheritance(sub))
  if (validateFamilies > 0) {
    v <- kf_validate(sub, rules = rules, verbose = FALSE)
    res$checks$validation <- v$summary
    res$checks$validationFailures <- list(
      heirs = v$heirs[!result %in% c("agree", "not checkable")],
      decedents = v$decedents[!result %in% c("agree", "not checkable")])
  }
  res$info <- list(run = run, file = normalizePath(file),
                   format = attr(info, "kf_format"), processed = Sys.time())
  saveRDS(res, target)
  if (verbose) {
    cat(run, ":", nrow(res$egos), "egos saved to", target, "\n")
    if (!is.null(res$checks$validation)) print(res$checks$validation)
  }
  invisible(target)
}

# kf_process_runs: kf_process_run for many files. A run that fails is
# reported and skipped, and the others go on. rules can give one value per
# file, for a set of runs made with different COUNTRY_INHERITANCE_RULES:
# validating a Catalan run with the Spanish rules reports differences.
kf_process_runs <- function(files, outDir, rules = "Spain", ...) {
  status <- data.table::data.table(file = files, ok = NA, message = "")
  rules <- rep_len(rules, length(files))
  for (i in seq_along(files)) {
    r <- tryCatch({ kf_process_run(files[i], outDir, rules = rules[i], ...); "" },
                  error = function(e) conditionMessage(e))
    status$ok[i] <- r == ""
    status$message[i] <- r
    if (r != "") cat("FAILED:", files[i], "\n  ", r, "\n")
  }
  invisible(status)
}


# ==== 3. All the runs together ====

# kf_bind_runs: bind one table of every run saved in outDir into one big
# data.table, with the column run.
#   table  "egos", "heirs", "decedents" or "kinCounts"
#   runs   only these runs (NULL: all the .rds files of outDir)
kf_bind_runs <- function(outDir, table = c("egos", "heirs", "decedents", "kinCounts"),
                         runs = NULL) {
  table <- match.arg(table)
  files <- list.files(outDir, pattern = "\\.rds$", full.names = TRUE)
  if (!is.null(runs)) files <- files[sub("\\.rds$", "", basename(files)) %in% runs]
  if (length(files) == 0) stop("no processed run in ", outDir)
  parts <- lapply(files, function(f) {
    x <- readRDS(f)[[table]]
    if (is.null(x) || nrow(x) == 0) return(NULL)
    x[, run := sub("\\.rds$", "", basename(f))]
    x
  })
  out <- data.table::rbindlist(parts, use.names = TRUE, fill = TRUE)
  data.table::setcolorder(out, "run")
  out[]
}

# kf_runs_checks: the checks of every processed run, in one table.
kf_runs_checks <- function(outDir) {
  files <- list.files(outDir, pattern = "\\.rds$", full.names = TRUE)
  data.table::rbindlist(lapply(files, function(f) {
    x <- readRDS(f)$checks
    run <- sub("\\.rds$", "", basename(f))
    s <- x$structure[, .(run = run, what = check, result = "failed", N = failed)]
    if (!is.null(x$validation)) {
      s <- rbind(s, x$validation[, .(run = run, what, result, N)])
    }
    s
  }))
}


# ==== 4. Tables in the shape of the older scripts ====

# kf_counts_wide: one column per kin type for one state of kinCounts
# ("born", "aliveAtEgoDeath", "egoAliveAtKinDeath"), one row per run and ego.
kf_counts_wide <- function(kinCounts, state = "aliveAtEgoDeath", prefix = paste0(state, "_")) {
  by <- intersect(c("run", "Family"), names(kinCounts))
  w <- data.table::dcast(kinCounts, as.formula(paste(paste(by, collapse = "+"), "~ kinType")),
                         value.var = state, fill = 0L)
  kinCols <- setdiff(names(w), by)
  nm <- KF_KIN_TYPES$name[match(kinCols, KF_KIN_TYPES$kinType)]
  data.table::setnames(w, kinCols, paste0(prefix, nm))
  w[]
}

# kf_as_mEgoInheritsAll: the decedents of every ego in the layout of the
# table mEgoInheritsAll of the older scripts (processInheritance in
# KinFertLib.R), so that the plots of KinFertPlots.R can be drawn from the
# new files. One row per ego and inheritance, ordered by ego's age; an ego
# who inherited nothing has one row with share 0.
#   egos, decedents   from kf_bind_runs (or the tables of one run)
kf_as_mEgoInheritsAll <- function(egos, decedents) {
  key <- intersect(c("run", "Family"), names(egos))
  e <- egos[, c(key, "cohort", "sex", "ageDeath"), with = FALSE]
  d <- decedents[, c(key, "share", "kinType", "ageDecedentAtDeath",
                     "egoAgeAtInheritance"), with = FALSE]
  m <- d[e, on = key]
  m[, `:=`(egoAgeDeath = trunc(ageDeath),
           ageDeath = trunc(ageDecedentAtDeath),
           ageEgo = trunc(egoAgeAtInheritance),
           share = data.table::fifelse(is.na(share), 0, share),
           inheritKin = kinType, typeKin = kinType)]
  m[, nInheritances := sum(!is.na(inheritKin)), by = key]
  data.table::setorderv(m, c(key, "ageEgo"), na.last = TRUE)
  m[, indInheritance := seq_len(.N), by = key]
  m[, inheritKin := factor(inheritKin)]
  cols <- c(key, "cohort", "sex", "egoAgeDeath", "nInheritances", "indInheritance",
            "share", "typeKin", "inheritKin", "ageDeath", "ageEgo")
  as.data.frame(m[, ..cols])
}
# <<< Claude 2026-11-20 end
