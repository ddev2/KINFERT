# DemoKin with the rates of the KinFert run KDS_1954 (cohort of egos 1954), written by
# KinFert on 2026-11-30. The population of the run is stable: the rates are constant.
#
# Files of this folder:
#   rates_age.csv         by single year of age 0 to 110: exposure (woman-years) and births
#                         (both sexes) of the 10137 female egos of the run, fx = births / exposure,
#                         and the survival probabilities px = l(x+1)/l(x) of the life tables KinFert
#                         used for women and men (px = 0 at the last age, which closes the table)
#   rates_age_parity.csv  the same exposure and births by age and parity (0 to 5, the last open):
#                         mx = births / exposure, births per woman-year at that parity
#   info.txt              summary of the run and of these rates
#
# Two models of DemoKin are run on the same rates:
#   - the age model of Caswell (2019), kin(), with fx and the proportion of girls at birth;
#   - the age by parity model of Caswell (2020), kin_multi_stage(..., parity = TRUE), with the
#     probabilities of a birth in the year u = m / (1 + 0.5 m) (Caswell 2020, equation 37), scaled
#     age by age so that the model has the births of the age rates (see section 2), daughters
#     f = pf * u, the same survival at every parity, and all births to age 0.
# Results: demokin_age.csv and demokin_parity.csv, the numbers of living and dead kin by age of
# ego and type of kin. Run with Rscript from this folder, or source it in RStudio.

library(DemoKin)

# folder of this script, from Rscript, from RStudio, or the working directory
local({
  f <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  d <- if (length(f) == 1) dirname(normalizePath(f)) else
    tryCatch(dirname(rstudioapi::getActiveDocumentContext()$path), error = function(e) "")
  if (nzchar(d) && file.exists(file.path(d, "rates_age.csv"))) setwd(d)
})
if (!file.exists("rates_age.csv")) stop("run this script from the folder of rates_age.csv")

pf <- 0.488          # proportion of girls at birth used by KinFert
outputKin <- c("ggm", "gm", "m", "d", "gd", "ggd", "os", "ys", "oa", "ya", "coa", "cya", "nos", "nys")


# ==== 1. Age model (Caswell 2019) ====

a  <- read.csv("rates_age.csv")
px <- a$px_women
fx <- a$fx
cat(sprintf("TFR %.3f, female e0 %.2f\n", sum(fx), sum(c(1, cumprod(px))[seq_along(px)]) - 0.5))
ageModel <- kin(p = px, f = fx, time_invariant = TRUE, birth_female = pf, output_kin = outputKin)
write.csv(ageModel$kin_summary, "demokin_age.csv", row.names = FALSE)


# ==== 2. Age by parity model (Caswell 2020) ====

r <- read.csv("rates_age_parity.csv")
ages    <- sort(unique(r$age))
nAges   <- length(ages)
nStages <- max(r$parity) + 1
m <- matrix(0, nAges, nStages)
m[cbind(match(r$age, ages), r$parity + 1)] <- r$mx
# Yearly probabilities of a birth by age and parity. The conversion u = m / (1 + 0.5 m) (Caswell
# 2020, equation 37) supposes that a woman who reaches a parity during the year can give birth
# again within the same year, which the birth intervals of KinFert do not allow: with it alone, the
# model lost 12 to 14 per cent of the births of the age rates (KDS_1898 and KDS_1740). The
# probabilities are therefore scaled, age by age, so that a cohort of women has the births fx of
# the age rates at every age; the ratios between parities at each age are kept.
u  <- pmin(m / (1 + 0.5 * m), 1)
fx <- a$fx[match(ages, a$age)]
p  <- c(1, rep(0, nStages - 1))                       # parity distribution of the cohort at age x
tfrParity <- 0
for (i in seq_len(nAges)) {
  expected <- sum(u[i, ] * p)
  if (expected > 0) u[i, ] <- pmin(u[i, ] * fx[i] / expected, 1)
  b <- u[i, ] * p
  tfrParity <- tfrParity + sum(b)
  p <- p - b
  p[-1] <- p[-1] + b[-nStages]
  p[nStages] <- p[nStages] + b[nStages]                # the last parity class is open
}
cat(sprintf("Age by parity model: total fertility %.3f, age rates %.3f\n", tfrParity, sum(fx)))
U <- lapply(seq_len(nAges), function(i) {
  M <- diag(nStages)                                  # the last parity class is open
  for (k in seq_len(nStages - 1)) {
    M[k, k]     <- 1 - u[i, k]
    M[k + 1, k] <- u[i, k]
  }
  M
})
f <- u * pf                                           # daughters per woman
D <- matrix(px, nAges, nStages)                       # survival does not depend on parity
H <- matrix(0, nAges, nStages)
H[1, ] <- 1                                           # all births at age 0
parityModel <- kin_multi_stage(U = U, f = f, D = D, H = H, birth_female = 1, parity = TRUE,
                               output_kin = outputKin)
write.csv(parityModel, "demokin_parity.csv", row.names = FALSE)


# ==== 3. Living kin at a few ages of ego, both models ====

s1 <- ageModel$kin_summary
p1 <- stats::aggregate(living ~ age_focal + kin, data = parityModel, FUN = sum)
for (age in c(0, 30, 65)) {
  x <- merge(s1[s1$age_focal == age, c("kin", "count_living")],
             p1[p1$age_focal == age, c("kin", "living")], by = "kin")
  names(x) <- c("kin", "age_model", "parity_model")
  cat("\nLiving kin at age", age, "of ego\n")
  print(x, digits = 3, row.names = FALSE)
}
