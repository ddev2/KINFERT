# >>> Claude 2026-11-30 start  new file
# compare_kin_models.R
#
# KinFert, DemoKin and Socsim on the same rates: the number of kin of a female ego by her age,
# in the kin types of the one-sex model of DemoKin (female kin through women), two plots per run:
#
#   <run>_kin_living.pdf     living kin at exact age x of ego
#   <run>_kin_everborn.pdf   kin ever born and alive at some time since ego's birth, at age x
#                            (the definition of DemoKin's kin(): living + deaths since ego's birth)
#   <run>_kin_models.csv     the numbers of both plots, one row per model, kin type and age
#
# A run is a KinFert results folder (KDS_1740_results, for instance) with, after the two scripts
# KinFert wrote have been run:
#   <run>_EgoGenealogy.csv(.zip)            the KinFert individual kinship file
#   <run>_DemoKin/demokin_age.csv           from run_demokin.R (and demokin_parity.csv)
#   <run>_Socsim/.../result.opop            from run_socsim.R: one per supervisory file, <run>.sup
#                                           (bint 0, hetfert 0) and <run>_het.sup (bint 12, hetfert 1)
# A model whose files are missing is left out, with a message. A zip <run>_DemoKin.zip or
# <run>_Socsim.zip without its folder is extracted, so that its script can be run.
#
# How to run it:
#   from a run folder:              Rscript ../compare_kin_models.R
#   from the folder of the runs:    Rscript compare_kin_models.R          (every *_results folder)
#   naming the folders:             Rscript compare_kin_models.R KDS_1740_results KDS_1954_results
#   DemoKin's age by parity model: the script asks whether to plot it (a dialog in RStudio, a
#   question in a terminal); --parity or --no-parity answer in advance (SHOW_DEMOKIN_PARITY)
#   in RStudio: source it; it takes the working directory, or else the folder of the script.
#
# The kin types (DemoKin codes): m mother, gm maternal grandmother, d daughters, gd daughters of
# daughters, os / ys older / younger sisters (daughters of the mother), oa / ya older / younger
# aunts (daughters of the grandmother, older or younger than the mother), coa / cya their
# daughters, nos / nys daughters of the older / younger sisters. Great-grandmothers and
# great-granddaughters are not in the KinFert file and are left out.
#
# The egos: the female egos of the KinFert run; in Socsim a sample of women born after a burn-in
# (so that their mother's and grandmother's families are simulated) and early enough to be
# followed to MAX_AGE. As in DemoKin, the numbers are averages over the egos alive at age x.
#
# DemoKin's two models count deaths differently: in the age model (kin) count_cum_dead starts at
# ego's birth, while in the age by parity model (kin_multi_stage) dead also counts older kin who
# died before ego was born. The parity model is therefore on the living kin plot only, and only when
# asked for (SHOW_DEMOKIN_PARITY): once its fertility level is right it gives the older kin of the
# age model and more younger kin, which a simple comparison should not have to explain.

library(data.table)
library(ggplot2)

MAX_AGE        <- 100     # ages of ego 0 to MAX_AGE
MIN_EGOS       <- 200     # an age of a simulation model is shown only with this many egos alive
N_SOCSIM_EGOS  <- 10000   # female egos drawn from the Socsim population
SOCSIM_BURN_IN <- 100     # years after the start of Socsim before the first ego is born
SEED           <- 1
# DemoKin's age by parity model (Caswell 2020, kin_multi_stage) gives the same older kin as the age
# model and more younger kin. NA: the script asks whether to show it (a dialog in RStudio, a
# question in a terminal); TRUE or FALSE: it does not ask. --parity and --no-parity do the same.
SHOW_DEMOKIN_PARITY <- NA

KIN_LABELS <- c(m   = "Mother",                    gm  = "Grandmother (maternal)",
                d   = "Daughters",                 gd  = "Granddaughters (through daughters)",
                os  = "Older sisters",             ys  = "Younger sisters",
                oa  = "Older aunts (maternal)",    ya  = "Younger aunts (maternal)",
                coa = "Cousins from older aunts",  cya = "Cousins from younger aunts",
                nos = "Nieces from older sisters", nys = "Nieces from younger sisters")
# Socsim: <run>.sup gives "Socsim" (bint 0, hetfert 0), <run>_het.sup "Socsim het" (bint 12, hetfert 1).
# One colour per model, solid for the simpler version and dashed for the other.
MODEL_COLOURS <- c("KinFert" = "black",
                   "Socsim" = "#1B9E77", "Socsim het" = "#1B9E77",
                   "DemoKin" = "#D7301F", "DemoKin parity" = "#D7301F")
MODEL_LINES   <- c("KinFert" = "solid",
                   "Socsim" = "solid", "Socsim het" = "dashed",
                   "DemoKin" = "solid", "DemoKin parity" = "dashed")
MODEL_LABELS  <- c("KinFert" = "KinFert",
                   "Socsim" = "Socsim (bint 0, hetfert 0)", "Socsim het" = "Socsim (bint 12, hetfert 1)",
                   "DemoKin" = "DemoKin (age)", "DemoKin parity" = "DemoKin (age and parity)")


# ==== 1. Kin of female egos through women ====

# P:    everybody, with grp (the family in KinFert, 0 in Socsim), id, mom, fem, yB, yD (years)
# egos: grp, fam (the label of the ego's network), id, mom, yB, yD
buildKin <- function(P, egos) {
  P <- P[, .(grp, id, mom, fem, yB, yD)]
  e <- egos[, .(grp, fam, egoId = id, egoMom = mom, egoB = yB)]

  daughtersOf <- function(par) {      # par: grp, fam, parId
    merge(P[fem == TRUE, .(grp, mom, id, yB, yD)],
          par[, .(grp, mom = parId, fam)], by = c("grp", "mom"), allow.cartesian = TRUE)
  }

  m  <- merge(P, e[, .(grp, id = egoMom, fam)], by = c("grp", "id"))
  gm <- merge(P, m[, .(grp, id = mom, fam)], by = c("grp", "id"))

  sis <- merge(daughtersOf(e[, .(grp, fam, parId = egoMom)]), e[, .(fam, egoId, egoB)], by = "fam")
  sis <- sis[id != egoId]
  os  <- sis[yB < egoB]
  ys  <- sis[yB >= egoB]

  aunts <- merge(daughtersOf(gm[, .(grp, fam, parId = id)]), m[, .(fam, mId = id, mB = yB)],
                 by = "fam")
  aunts <- aunts[id != mId]
  oa <- aunts[yB < mB]
  ya <- aunts[yB >= mB]

  d  <- daughtersOf(e[, .(grp, fam, parId = egoId)])
  gd <- daughtersOf(d[, .(grp, fam, parId = id)])

  kin <- list(m = m, gm = gm, d = d, gd = gd, os = os, ys = ys, oa = oa, ya = ya,
              coa = daughtersOf(oa[, .(grp, fam, parId = id)]),
              cya = daughtersOf(ya[, .(grp, fam, parId = id)]),
              nos = daughtersOf(os[, .(grp, fam, parId = id)]),
              nys = daughtersOf(ys[, .(grp, fam, parId = id)]))
  rbindlist(lapply(kin, function(x) x[, .(fam, yB, yD)]), idcol = "kin")
}


# ==== 2. Mean numbers by age of ego ====

# number of rows with lo <= x < hi at each age x = 0..maxAge (lo, hi already clipped)
countBetween <- function(lo, hi, maxAge) {
  ok <- lo < hi
  n  <- maxAge + 1
  cumsum(tabulate(lo[ok] + 1, n + 1) - tabulate(hi[ok] + 1, n + 1))[seq_len(n)]
}

countKin <- function(K, egos, model, maxAge = MAX_AGE) {
  n    <- maxAge + 1
  clip <- function(v) pmin(pmax(v, 0), n)
  e    <- egos[, .(fam, eB = yB, eD = yD)]
  K    <- merge(K, e, by = "fam")
  K[, `:=`(lo  = clip(ceiling(yB - eB)),                          # born by age x
           hiL = clip(pmin(ceiling(yD - eB), ceiling(eD - eB))),  # alive at x, ego alive at x
           hiE = clip(ceiling(eD - eB)),                          # ego alive at x
           sinceBirth = yD > eB)]                                 # alive after ego's birth
  res <- K[, .(age      = 0:maxAge,
               living   = countBetween(lo, hiL, maxAge),
               everborn = countBetween(lo[sinceBirth], hiE[sinceBirth], maxAge)), by = kin]
  res <- merge(CJ(kin = names(KIN_LABELS), age = 0:maxAge), res, by = c("kin", "age"), all.x = TRUE)
  res[is.na(living), `:=`(living = 0, everborn = 0)]
  nEgos <- countBetween(rep(0, nrow(e)), clip(ceiling(e$eD - e$eB)), maxAge)
  res[, nEgos := nEgos[age + 1]]
  res[, `:=`(living = living / nEgos, everborn = everborn / nEgos, model = model)]
  res[nEgos >= MIN_EGOS]
}


# ==== 3. Reading the three models ====

readKinFert <- function(f) {
  cols <- c("Family", "id", "kinType", "sex", "idMother", "yBirthFloat", "yDeathFloat")
  if (grepl("\\.zip$", f)) {
    if (nzchar(Sys.which("unzip"))) {
      x <- fread(cmd = paste("unzip -p", shQuote(f)), select = cols)
    } else {
      td <- tempfile()
      utils::unzip(f, exdir = td)
      x <- fread(list.files(td, full.names = TRUE)[1], select = cols)
      unlink(td, recursive = TRUE)
    }
  } else {
    x <- fread(f, select = cols)
  }
  missing <- setdiff(cols, names(x))
  if (length(missing) > 0) {
    stop(basename(f), " has no column ", paste(missing, collapse = ", "),
         ": the run needs the fields Year birth float and Year death float")
  }
  x[, yD := fifelse(yDeathFloat < 0, Inf, yDeathFloat)]
  P    <- x[, .(grp = Family, id, mom = idMother, fem = sex == "F", yB = yBirthFloat, yD)]
  egos <- x[kinType == "ego" & sex == "F",
            .(grp = Family, fam = Family, id, mom = idMother, yB = yBirthFloat, yD)]
  list(P = P, egos = egos)
}

readSocsim <- function(f, nEgos = N_SOCSIM_EGOS, burnIn = SOCSIM_BURN_IN, maxAge = MAX_AGE) {
  op <- fread(f, header = FALSE)
  if (ncol(op) < 14) stop(f, " does not look like a Socsim .opop file")
  setnames(op, 1:14, c("pid", "fem", "group", "nev", "dob", "mom", "pop", "nesibm", "nesibp",
                       "lborn", "marid", "mstat", "dod", "fmult"))
  start <- max(op[mom == 0, dob])                       # the initial population is born by then
  end   <- max(op$dob, op$dod)
  first <- start + burnIn * 12
  last  <- end - maxAge * 12
  P <- op[, .(grp = 0L, id = pid, mom, fem = fem == 1, yB = dob / 12,
              yD = fifelse(dod == 0, Inf, dod / 12))]
  cand <- op[fem == 1 & dob >= first & dob <= last, pid]
  if (length(cand) == 0) {
    stop("no Socsim woman born between months ", first, " and ", last,
         ": the simulation is too short for a burn-in of ", burnIn, " years and ages to ", maxAge)
  }
  set.seed(SEED)
  pick <- if (length(cand) > nEgos) sample(cand, nEgos) else cand
  egos <- P[.(pick), on = "id"][, .(grp, fam = id, id, mom, yB, yD)]
  attr(egos, "window") <- c(first, last) / 12
  list(P = P, egos = egos)
}

readDemoKin <- function(dir) {
  out <- list()
  fa  <- file.path(dir, "demokin_age.csv")
  if (file.exists(fa)) {
    a <- fread(fa)
    setorder(a, kin, age_focal)
    # count_cum_dead at age x includes the deaths during the year x: ever born at exact age x is
    # the living at x plus the deaths up to x - 1 (for the mother: 1 at every age)
    a[, everborn := count_living + shift(count_cum_dead, fill = 0), by = kin]
    out$age <- a[kin %in% names(KIN_LABELS),
                 .(kin, age = age_focal, living = count_living, everborn, model = "DemoKin")]
  }
  fp <- file.path(dir, "demokin_parity.csv")
  if (SHOW_DEMOKIN_PARITY && file.exists(fp)) {
    p <- fread(fp, select = c("kin", "age_focal", "living"))
    out$parity <- p[kin %in% names(KIN_LABELS), .(living = sum(living), everborn = NA_real_,
                                                  model = "DemoKin parity"),
                    by = .(kin, age = age_focal)]
  }
  rbindlist(out, use.names = TRUE)
}

readInfo <- function(dir) {
  f <- file.path(dir, "info.txt")
  if (!file.exists(f)) return("")
  s <- paste(readLines(f, warn = FALSE), collapse = " ")
  tfr <- regmatches(s, regexpr("Total fertility \\(sum of fx\\): [0-9]+\\.?[0-9]*", s))
  e0  <- regmatches(s, regexpr("women [0-9]+\\.?[0-9]*", s))
  paste0(if (length(tfr)) sprintf("TFR %.2f", as.numeric(sub(".*: ", "", tfr))) else "",
         if (length(e0)) sprintf(", female e0 %.1f", as.numeric(sub("women ", "", e0))) else "")
}


# ==== 4. Plots ====

plotKin <- function(d, what, yTitle, title, subtitle, file) {
  d <- d[!is.na(get(what)) & age <= MAX_AGE]
  if (nrow(d) == 0) {
    message("  nothing to plot in ", basename(file), ": no model has ", MIN_EGOS, " egos alive at any age")
    return(invisible(NULL))
  }
  d[, kinLabel := factor(KIN_LABELS[kin], levels = KIN_LABELS)]
  d[, model := factor(model, levels = names(MODEL_COLOURS))]
  p <- ggplot(d, aes(age, .data[[what]], colour = model, linetype = model)) +
    geom_line(linewidth = 0.6) +
    expand_limits(y = 0) +
    facet_wrap(~kinLabel, scales = "free_y", ncol = 4) +
    scale_colour_manual(values = MODEL_COLOURS, labels = MODEL_LABELS, name = NULL, drop = TRUE) +
    scale_linetype_manual(values = MODEL_LINES, labels = MODEL_LABELS, name = NULL, drop = TRUE) +
    guides(colour = guide_legend(nrow = 1, override.aes = list(linewidth = 0.9))) +
    scale_x_continuous(breaks = seq(0, MAX_AGE, 20)) +
    labs(x = "Age of ego", y = yTitle, title = title, subtitle = subtitle) +
    theme_bw(base_size = 10) +
    theme(legend.position = "bottom", legend.key.width = unit(1.6, "cm"),
          strip.background = element_rect(fill = "grey95"),
          panel.grid.minor = element_blank())
  ggsave(file, p, width = 11, height = 8)
  invisible(p)
}


# ==== 5. One run ====

findModelDir <- function(runDir, run, model) {
  dir <- file.path(runDir, paste0(run, "_", model))
  zip <- paste0(dir, ".zip")
  if (!dir.exists(dir) && file.exists(zip)) {
    message("  extracting ", basename(zip))
    utils::unzip(zip, exdir = dir)
    inner <- list.dirs(dir, recursive = FALSE)          # a zip that holds one folder
    if (length(list.files(dir)) == 1 && length(inner) == 1) dir <- inner
  }
  if (dir.exists(dir)) dir else NA_character_
}

compareRun <- function(runDir) {
  genFile <- list.files(runDir, "_EgoGenealogy\\.csv(\\.zip)?$", full.names = TRUE)[1]
  run     <- sub("_EgoGenealogy.*$", "", basename(genFile))
  message("Run ", run)
  res  <- list()
  note <- character()

  kf <- readKinFert(genFile)
  res$KinFert <- countKin(buildKin(kf$P, kf$egos), kf$egos, "KinFert")
  note <- c(note, sprintf("KinFert %s female egos", format(nrow(kf$egos), big.mark = ",")))
  rm(kf)

  info <- ""
  dkDir <- findModelDir(runDir, run, "DemoKin")
  if (!is.na(dkDir)) {
    info <- readInfo(dkDir)
    dk <- readDemoKin(dkDir)
    if (nrow(dk) > 0) {
      res$DemoKin <- dk
    } else {
      message("  DemoKin: no demokin_age.csv in ", dkDir, "; run run_demokin.R there first")
    }
  } else {
    message("  DemoKin: no folder ", run, "_DemoKin")
  }

  ssDir <- findModelDir(runDir, run, "Socsim")
  opop  <- if (is.na(ssDir)) character() else
    list.files(ssDir, "^result\\.opop$", recursive = TRUE, full.names = TRUE)
  opop  <- opop[file.size(opop) > 0]
  if (length(opop) > 0) {
    # one model per supervisory file (the name of the results folder), the newest run of each
    variant <- ifelse(grepl("_het\\.sup", basename(dirname(opop))), "Socsim het", "Socsim")
    for (v in unique(variant)) {
      f  <- opop[variant == v]
      f  <- f[which.max(file.mtime(f))]
      ss <- readSocsim(f)
      res[[v]] <- countKin(buildKin(ss$P, ss$egos), ss$egos, v)
      w <- attr(ss$egos, "window")
      note <- c(note, sprintf("%s %s women born in years %.0f to %.0f", v,
                              format(nrow(ss$egos), big.mark = ","), w[1], w[2]))
      rm(ss)
    }
  } else {
    message("  Socsim: no result.opop with data under ", run, "_Socsim; run run_socsim.R there first")
  }

  all <- rbindlist(res, use.names = TRUE, fill = TRUE)
  fwrite(all, file.path(runDir, paste0(run, "_kin_models.csv")))
  sub <- paste0(c(info, paste(note, collapse = "; ")), collapse = ". ")
  sub <- paste(strwrap(paste0(sub, "."), width = 170), collapse = "\n")
  sub <- paste0(sub, "\nFemale ego, female kin through women (DemoKin one-sex kin types)")
  plotKin(all, "living", "Mean number of living kin", paste0(run, ": living kin by age of ego"),
          sub, file.path(runDir, paste0(run, "_kin_living.pdf")))
  plotKin(all, "everborn", "Mean number of kin ever born and alive since ego's birth",
          paste0(run, ": kin ever born by age of ego (DemoKin definition)"),
          paste0(sub, "; ever born = living + deaths since ego's birth"),
          file.path(runDir, paste0(run, "_kin_everborn.pdf")))
  message("  written: ", run, "_kin_living.pdf, ", run, "_kin_everborn.pdf, ", run, "_kin_models.csv")
  invisible(all)
}


# ==== 6. Which runs ====

isRun <- function(d) length(list.files(d, "_EgoGenealogy\\.csv(\\.zip)?$")) > 0

runsIn <- function(d) {
  if (isRun(d)) return(normalizePath(d))
  sub <- list.dirs(d, recursive = FALSE)
  normalizePath(sub[vapply(sub, isRun, logical(1))])
}

args <- commandArgs(trailingOnly = TRUE)
if ("--parity" %in% args) SHOW_DEMOKIN_PARITY <- TRUE
if ("--no-parity" %in% args) SHOW_DEMOKIN_PARITY <- FALSE
args <- setdiff(args, c("--parity", "--no-parity"))

askParity <- function() {
  q <- "Do you want the plots with DemoKin's age by parity model?"
  if (interactive()) {
    if (requireNamespace("rstudioapi", quietly = TRUE) && rstudioapi::isAvailable()) {
      return(isTRUE(rstudioapi::showQuestion("DemoKin age by parity", q, ok = "Yes", cancel = "No")))
    }
    return(utils::menu(c("Yes", "No"), title = q) == 1)
  }
  cat(q, "[y/N] ")
  answer <- readLines(file("stdin"), n = 1)
  length(answer) == 1 && tolower(substr(trimws(answer), 1, 1)) %in% c("y", "s", "o")
}
if (is.na(SHOW_DEMOKIN_PARITY)) SHOW_DEMOKIN_PARITY <- askParity()
runs <- if (length(args) > 0) unlist(lapply(args, runsIn)) else runsIn(getwd())
if (length(runs) == 0 && interactive()) {
  scriptDir <- tryCatch(dirname(rstudioapi::getActiveDocumentContext()$path), error = function(e) "")
  if (nzchar(scriptDir)) runs <- runsIn(scriptDir)
}
if (length(runs) == 0) stop("no KinFert run (a folder with *_EgoGenealogy.csv.zip) found")
for (r in runs) compareRun(r)
# <<< Claude 2026-11-30 end
