# The adjustment of parity progression ratios in KinFert

Technical report, 17 November 2026. Source: `FertilityRuntime.pas`, procedure
`computeGenFert` and the procedures nested in it. Items KF-075 (the search) and KF-225 (the
table in the log).

## 1. The problem

With `PPR_TARGET` on, the user gives for each cohort the parity progression ratios (PPRs) that
the simulated women ever in union should show at the end of their reproductive life: *a*₀ the
proportion with at least one birth, *a*₁ the proportion of mothers of one child who have a
second, and so on. These are the **targets**.

The simulation does not take the targets as probabilities of a further birth. It takes a
second set of ratios, the **adjusted ratios**, and turns them into an intention to stop
childbearing at each parity (`adjustContraception`):

    stopping[i]  =  1 − (1 − adjusted[i]) × f

with *f* = 1 outside a sweep over contraception steps. A woman who does not intend to stop
still has to conceive, carry the pregnancy to a live birth, stay fecund, stay in union and stay
alive within the fertile ages. Sterility, separation, widowhood, death, long waiting times and a
late age at union all bring the simulated ratio below the adjusted one. The task is to find the
adjusted ratios for which the simulated ratios come back equal to the targets.

There is no closed form for that mapping: it goes through the whole microsimulation. The
program therefore searches for the adjusted ratios by repeated simulation of a calibration
sample (the `NWOMEN` women of the cohort).

### Notation

| Symbol | Array in the source | Meaning |
|---|---|---|
| *t*ₙ | `aPrioriPPR.value[n]` | target at parity *n* |
| *x*ₙ | `aPrioriPPR_adjusted.value[n]` | adjusted ratio used by the simulation |
| *r*ₙ | `parityProgressionRatio[n+1, everInUnion]` | simulated ratio, women ever in union |
| *W*ₙ | `completeFertility[n, everInUnion]` | number of simulated women ever in union who reached parity *n* |

So *r*ₙ = *W*ₙ₊₁ / *W*ₙ. The adjusted ratios start as a copy of the targets, unless the settings
file or the cohort file gives `ADJUSTED_PPR`, in which case those values are the starting point.

The cohort total fertility implied by a set of ratios is

    CTFR  =  a₀ + a₀a₁ + a₀a₁a₂ + …                         (computeTFRfromPPRs)

## 2. Order of operations in `computeGenFert`

1. `findCorrectPropSeparation`: the separation risk is calibrated first (its own search).
2. The state of the random number generator is saved (`randomStateBefore`) together with the
   counter of women (`idWomanBefore`).
3. First simulation of the calibration sample (`init_fecGen`, `compute_fecGen_tables`).
4. If `PPR_TARGET` is on and the cohort has not been adjusted yet (or `FORCE_PPR_TARGET` is on),
   the targets of the search are set up and the search chosen by `PPR_ADJUST_METHOD` runs.
5. The ratios that cannot be reached are reported (`reportUnreached`), then the summary lines
   and the table of section 8 are written to the log.

## 3. The two searches

`PPR_ADJUST_METHOD` (settings file only) chooses between them:

| Value | Procedure | Description |
|---|---|---|
| 0 | `searchByTotal` | the search used until November 2026 |
| 1 (default) | `searchByParity` | the search described in section 4 |
| 2 | both | each runs from the same starting values, the results are compared, the better one is kept (section 6) |

### 3.1 Search by total fertility (method 0)

This is Daniel Devolder's original algorithm, kept as it was apart from three corrections made
earlier (item N7): a parity that nobody reached is skipped instead of being driven to 0.99999,
the factor applied above `kMaxNbChildrenCalc` is the factor of the last parity actually reached,
and the best pass is kept instead of the last.

Each pass:

1. For every parity *n* reached by somebody, *x*ₙ ← min(0.99999, *x*ₙ × *t*ₙ / *r*ₙ).
2. The parities above `kMaxNbChildrenCalc` are multiplied by the factor of the last parity
   reached.
3. The sample is simulated again **with new random numbers**.
4. The pass is judged on |CTFR(*r*) − CTFR(*t*)| alone.

The search stops when that distance is at most `kPPRTargetTolerance` (0.01) or after
`kMaxPassesByTotal` (4) passes. The best pass is kept; if it is not the last, the sample is
simulated again from it so that the tables in memory are those of the ratios kept.

Two properties limit this search. Judging on the total fertility lets errors of opposite sign
cancel: a parity 0.05 too high and the next one 0.05 too low can give a CTFR almost on target.
And because every pass draws new random numbers, the difference between two passes mixes the
effect of the new parameters with sampling noise, which at high parities (few women) is larger
than the correction itself.

## 4. Search by parity (method 1)

### 4.1 Why parity by parity works

The simulated ratio at parity *n* depends on the adjusted ratios of parities 0 to *n* (through
the timing of the earlier births, which leaves more or less fertile time) but not on the
adjusted ratios of higher parities, which only act after the *n*+1-th birth. The system is
therefore triangular. A correction applied to every parity at once still converges from the
bottom up: once the low parities are right, the higher ones see a stable history and settle in
turn.

### 4.2 Pooling of the thinly populated parities

At high parities few women are at risk and the simulated ratio swings from pass to pass. A
search that corrected each of them separately would chase noise. The parities are therefore
split in two groups once per cohort, from the first simulation (`pprPoolFrom`):

* parities below *m* are adjusted one by one;
* from the first parity *m* reached by fewer than `kMinWomenOwnPPR` (500) women ever in union,
  all the parities are adjusted together, on their **mean progression ratio**.

The mean progression ratio from parity *m* up (Devolder 2018, *Population* 73(1), equation 5)
is

    ā(m+)  =  F(m+1)+ / F(m+),        F(n+)  =  F(n) + F(n+1) + …

where F(n) is the proportion of women who reached parity *n*. It is the mean of the ratios
*a*ₘ, *a*ₘ₊₁, … weighted by the women who reached each parity, so it is well defined and stable
even where the single ratios are not. The target ā(m+) is computed from the targets
(`pprTargets`, with F(0) = 1 and F(n+1) = F(n) *t*ₙ), and the simulated value from the counts
*W*ₙ (`pprResults`). One common factor is applied to every adjusted ratio from *m* up, which
keeps the shape of the targets among the high parities.

With low fertility *m* falls at about 2 or 3, with high fertility at 7 to 9, and it moves up
as the number of women simulated grows.

### 4.3 Tolerance

The gap at parity *n* (or for the pooled group) is compared with twice the standard error of a
proportion among the women at risk:

    tolₙ  =  max( 0.005 ,  2 √( tₙ (1 − tₙ) / Wₙ ) )           (pprTolerance)

with `kPPRMinTolerance` = 0.005 as a floor. A parity within its tolerance is not corrected: the
remaining gap is compatible with sampling error and correcting it would only move the
parameter by noise.

### 4.4 One pass

For each parity *n* < *m*, and for the pooled group:

1. if nobody is at risk, or the simulated ratio is zero, nothing is done;
2. if |*r*ₙ − *t*ₙ| ≤ tolₙ, nothing is done;
3. otherwise *x*ₙ ← min(0.99999, *x*ₙ × *t*ₙ / *r*ₙ); for the pooled group the same factor
   ā*t* / ā*r* is applied to every *x*ₖ, *k* ≥ *m*.

The sample is then simulated again (`simulatePPR`).

### 4.5 Common random numbers

Before each simulation of the search the generator is put back to the state saved before the
first simulation (`TRandomState`, `getState` / `setState` in `RandomNumbers.pas`), and the
counter of women is reset. Every pass therefore simulates the same women with the same draws,
and two passes differ only by their adjusted ratios. This turns the search into a deterministic
fixed-point iteration on one sample and removes the noise that made the passes of method 0
hard to compare. A consequence is that the result is fitted to the calibration sample: the
ratios found are those that bring this sample on target, and a different seed gives slightly
different adjusted ratios.

### 4.6 Score, stopping rule and the pass kept

Each pass, including the first simulation (pass 0), receives a score (`pprScore`): the largest
gap over all the groups, measured in tolerances,

    score  =  max over n ≤ m of  |rₙ − tₙ| / tolₙ.

A parity that is short of its target while its adjusted ratio is already at the natural limit
(`kPPRNaturalLimit` = 0.999, nobody stops by choice) is left out of the score: it cannot be
brought nearer, and counting it would keep the search running for nothing and could make it
prefer a worse pass.

The search stops when every counted group is within its tolerance, or after `kMaxIterationsPPR`
(10) passes. The pass with the lowest score is kept. If it is not the last one, the sample is
simulated again from its adjusted ratios; with common random numbers this gives exactly the
tables of that pass.

### 4.7 Pseudo-code

```
m      := pprPoolFrom                       { first parity with fewer than 500 women }
t      := pprTargets (m)                    { t[0..m-1] as asked, t[m] the mean ratio }
pass   := 0
loop
    r, W := pprResults (m)                  { from the tables of the last simulation }
    score, allWithin := pprScore (r, W)
    keep the adjusted ratios if score is the best so far
    if allWithin or pass >= 10 then stop
    for each group g in 0..m:
        if W[g] > 0 and r[g] > 0 and |r[g] - t[g]| > tol[g]:
            factor := t[g] / r[g]
            multiply x[g] (or every x[k], k >= m, for the pooled group) by factor, capped at 0.99999
    pass := pass + 1
    restore the random state; simulate
end
if the best pass is not the last: restore its ratios; restore the random state; simulate
```

## 5. Targets that cannot be reached

Whatever the search, `reportUnreached` looks at the final tables. For each group outside its
tolerance it writes a warning in the log and a failure of the check `chk_fer_pprTarget` in
`verification.txt`, and says why:

* **out of reach**: the simulated ratio is below the target while the adjusted ratio is at the
  natural limit. With these settings no woman stops by choice and the target is still not
  reached. The cause lies elsewhere in the model: a late age at union, long waiting times to
  conception, sterility, separation or mortality. The message asks the user to check them.
* **not reached by the search**: the adjusted ratio is not at the limit, so the search ran out
  of passes or could not do better.

The summary line `PPR adjustment, cohort …` gives the search used, the number of groups outside
their tolerance and the distance of the total fertility to its target.

## 6. Both searches compared (method 2)

The two searches run one after the other from the same starting values. The adjusted ratios of
the search by total fertility are kept aside, the starting ratios are restored and simulated
again, and the search by parity runs. The two sets of ratios are then each simulated with the
random numbers of the first simulation (`evaluatePPR`) and scored as in section 4.6. The log
gives both scores, both total fertilities and one line per group with the target, the two
simulated values and the two adjusted values. The set with the lower score is kept and its
tables are left in memory.

Results of the comparison on the test configurations (worst group, in tolerances; lower is
better):

| Configuration | Women | Fertility | By total | By parity |
|---|---|---|---|---|
| PL1 | 1,000 | low | 1.00 | 0.77 |
| PL10 | 10,000 | low | 2.60 | 0.64 |
| PH5 | 5,000 | high | 5.60 | 0.67 |
| PX5 | 5,000 | high, age at union 33 | 0.85 | 0.57 |

The search by parity was better in the four cases. The gap widens with the size of the sample,
because the tolerances shrink and the search by total fertility, which never looks at single
parities, leaves gaps of opposite sign in place. PH5 and PX5 also produced the warnings of
section 5 for the highest parities.

Method 0 reproduces the program before the rework exactly (output files identical on PL1 and
R4).

## 7. Constants

| Constant | Value | Role |
|---|---|---|
| `kMaxIterationsPPR` | 10 | passes of the search by parity |
| `kMaxPassesByTotal` | 4 | passes of the search by total fertility |
| `kPPRTargetTolerance` | 0.01 | stopping distance of the search by total fertility, on the CTFR |
| `kMinWomenOwnPPR` | 500 | women at a parity below which the parities are pooled |
| `kPPRMinTolerance` | 0.005 | floor of the tolerance of a ratio |
| `kPPRNaturalLimit` | 0.999 | adjusted ratio above which nobody stops by choice |

## 8. What the log shows

After the line `Iterated CTFR value for cohort …` the log now gives a table of the first nine
ratios (KF-225):

```
Parity progression ratios of cohort 2000, women ever in union:
  parity      asked  adjusted  simulated  difference  women  tolerance
  0 -> 1     0.9000    0.9743     0.8999     -0.0001    949     0.0195
  1 -> 2     0.8500    0.9006     0.8665     +0.0165    854     0.0244
  2 -> 3     0.4500    0.5008     0.4568     +0.0068    740     0.0366
  3 -> 4*    0.3500    0.3500     0.3521     +0.0021    338     0.0519
  4 -> 5*    0.3500    0.3500     0.2605     -0.0895    119     0.0874
  5 -> 6*    0.3500    0.3500     0.2258     -0.1242     31     0.1713
  6 -> 7*    0.3500    0.3500     0.1429     -0.2071      7     0.3606
  7 -> 8*    0.3500    0.3500     0.0000     -0.3500      1     0.9539
  8 -> 9*    0.3500    0.3500     0.0000     -0.3500      0     0.0050
  * adjusted together from parity 3 up, on their mean ratio (fewer than 500 women at the parity)
```

This is the configuration PL1 (1,000 women). Parities 0 to 2 are each within their tolerance.
From parity 3 up the ratios are adjusted on their mean: parity 3 is on target and the higher
ones fall short, but those parities are reached by 119 women or fewer and only their mean is
fitted. The pooled adjusted ratios stayed at 0.35 because the mean ratio was within its
tolerance from the first simulation.

* **asked**: the target *t*ₙ;
* **adjusted**: *x*ₙ at the end of the search, the value the simulation used;
* **simulated**: *r*ₙ from the simulation kept;
* **difference**: simulated less asked;
* **women**: *W*ₙ, the women ever in union who reached parity *n*;
* **tolerance**: tolₙ of section 4.3.

A star marks the pooled parities. For those, the mean ratio and not each single ratio is what
the search brings back on target, so a single starred ratio can lie outside its own tolerance
without anything being wrong. With `TALKATIVE` on, the log also gives one line per group and per
pass.

## 9. Limitations and open questions

* **The threshold of 500 women** is a count, so *m* depends on the size of the calibration
  sample. A proportion of the women ever in union, or a rule based on the tolerance itself,
  would make the split independent of `NWOMEN`. Not changed yet.
* **The multiplicative correction** *t*/*r* is a secant step through the origin. It converges
  fast when the simulated ratio is roughly proportional to the adjusted one, which is the case
  far from the natural limit. Near the limit the response flattens and the step can overshoot;
  the cap at 0.99999 and the choice of the best pass keep this from doing harm, but a step on the
  odds scale (already present, switched off, in method 0) could converge faster there.
* **Fit to the sample.** With common random numbers the ratios are fitted to one sample. For a
  large `NWOMEN` this matters little; for a small one the adjusted ratios carry the noise of that
  sample, and a production run drawn with other numbers will scatter around the targets within
  the usual sampling error.
* **Women ever in union.** The targets refer to women ever in union. Women who never enter a
  union, and in the FERTILITY model women whose first union would come after age 59, are not in
  the denominators.
* **Separation is calibrated first** and kept fixed during the search. A change of the adjusted
  ratios changes the number of children, which changes the separation risk (it depends on the
  number of living children and the age of the youngest), so the proportion separated reached
  by the separation search can drift slightly once the ratios have moved.
