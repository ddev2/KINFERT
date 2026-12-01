# >>> Claude 2026-11-20 start  new file
# kinfert_inheritance.R
#
# Ego's heirs and ego's decedents, from the individual kinship file of a run
# with INHERITANCE=ON (and FIND_HEIRS, FIND_DECEDENTS).
#
# Needs kinfert_read.R and data.table.
#
#   kin   <- kf_read("RVS_results/RVS_EgoGenealogy.csv")
#   heirs <- kf_heirs(kin)                # one row per ego and heir
#   decs  <- kf_decedents(kin)            # one row per ego and decedent
#   egoH  <- kf_heirs_by_ego(kin, heirs)  # one row per ego
#   egoD  <- kf_decedents_by_ego(kin, decs)
#   kf_check_inheritance(kin)             # structural checks of the file


# ==== 1. Kin groups used by the rules of succession ====

# The branch of the order of succession each kin type belongs to, with the
# names KinFert uses for the branches (str_typeOfHeirs in Declarations.pas).
# Spain: childrenTree, then ascendants, then partner, then siblingsTree, then
# auntUncleTree, then collateralsDegree4. Catalonia puts the partner before
# the ascendants.
KF_HEIR_BRANCH <- c(
  "child"              = "childrenTree",
  "grand child"        = "childrenTree",
  "great grand child"  = "childrenTree",
  "father"             = "ascendants",
  "mother"             = "ascendants",
  "grand father"       = "ascendants",
  "grand mother"       = "ascendants",
  "great grand father" = "ascendants",
  "great grand mother" = "ascendants",
  "partner"            = "partner",
  "sibling"            = "siblingsTree",
  "niece-nephew"       = "siblingsTree",
  "aunt-uncle"         = "auntUncleTree",
  "first cousin"       = "collateralsDegree4",
  "grand niece-nephew" = "collateralsDegree4",
  "grand aunt-uncle"   = "collateralsDegree4"
)

# Order of the branches (Spain), for sorting and for plots.
KF_BRANCH_ORDER <- c("childrenTree", "ascendants", "partner", "siblingsTree",
                     "auntUncleTree", "collateralsDegree4", "none")

# The closest kin type among a set of heirs, in this order of preference: the
# old granularHeirs() of KinFertLib.R, kept with the same categories.
KF_HEIR_KIN_ORDER <- c(
  "child" = "child", "grand child" = "grandChild",
  "great grand child" = "greatGrandChild",
  "father" = "parent", "mother" = "parent",
  "grand father" = "grandParent", "grand mother" = "grandParent",
  "great grand father" = "greatGrandParent", "great grand mother" = "greatGrandParent",
  "partner" = "partner", "sibling" = "sibling", "niece-nephew" = "nieceNephew",
  "aunt-uncle" = "auntUncle", "first cousin" = "collaterals",
  "grand niece-nephew" = "collaterals", "grand aunt-uncle" = "collaterals"
)

# The kin types from whom ego can inherit (gPossibleDecedents in
# Declarations.pas): the relatives for whom FIND_DECEDENTS looks for heirs.
KF_POSSIBLE_DECEDENTS <- c("partner", "child", "grand child", "great grand child",
                           "father", "mother", "sibling", "niece-nephew",
                           "grand niece-nephew", "grand father", "grand mother",
                           "aunt-uncle", "first cousin", "great grand father",
                           "great grand mother", "grand aunt-uncle")


# ==== 2. One row per ego and heir, or per ego and decedent ====

# kf_unpack: turn the three parallel lists of ego's row (ids, shares, kin
# types) into one row per item. Used by kf_heirs and kf_decedents.
kf_unpack <- function(egos, idCol, shareCol, kinCol, idName) {
  egos <- egos[!is.na(get(idCol)) & get(idCol) != ""]
  ids <- kf_split(egos[[idCol]], "integer")
  shares <- kf_split(egos[[shareCol]], "numeric")
  kinds <- kf_split(egos[[kinCol]])
  if (any(lengths(ids) != lengths(shares)) || any(lengths(ids) != lengths(kinds))) {
    stop("the lists ", idCol, ", ", shareCol, " and ", kinCol,
         " do not have the same length on some rows")
  }
  out <- data.table::data.table(
    Family = rep(egos$Family, lengths(ids)),
    idEgo  = rep(egos$id, lengths(ids)),
    rank   = unlist(lapply(lengths(ids), seq_len)),
    id     = unlist(ids),
    share  = unlist(shares),
    kinType = unlist(kinds)
  )
  data.table::setnames(out, "id", idName)
  out
}

# kf_heirs: one row per ego and heir. The heir's kin type is relative to ego.
# With the dates in the file (yBirthFloat, yDeathFloat), adds the age of the
# heir at ego's death; always adds the branch and the civil degree.
kf_heirs <- function(kin) {
  if (!"idHeirs" %in% names(kin)) stop("the file has no heirs (field 'id heirs', column idHeirs)")  # Claude 2026-11-23 KF-258
  egos <- kin[kinType == "ego"]
  h <- kf_unpack(egos, "idHeirs", "shareHeirs", "typeKinHeirs", "idHeir")
  h[, branch := unname(KF_HEIR_BRANCH[kinType])]
  h[, degree := KF_KIN_TYPES$degree[match(kinType, KF_KIN_TYPES$kinType)]]
  h[kinType == "partner", degree := 0]
  ego <- egos[, .(Family, sexEgo = sex)]
  if ("yDeathFloat" %in% names(egos)) {
    ego[, `:=`(yBirthEgo = egos$yBirthFloat, yDeathEgo = egos$yDeathFloat)]
  }
  h <- ego[h, on = "Family"]
  if (all(c("yBirthFloat", "sex") %in% names(kin))) {
    h[kin, `:=`(sexHeir = i.sex, yBirthHeir = i.yBirthFloat),
      on = .(Family, idHeir = id)]
    if ("yDeathEgo" %in% names(h)) h[, ageHeirAtEgoDeath := yDeathEgo - yBirthHeir]
  }
  h[]
}

# kf_decedents: one row per ego and decedent (a relative ego inherits from).
# The decedent's kin type is relative to ego; share is the share of the
# decedent's estate that ego takes. With the dates, adds the year of the
# decedent's death, ego's age then, and the decedent's age at death.
kf_decedents <- function(kin) {
  if (!"idDecedents" %in% names(kin)) stop("the file has no decedents (field 'id decedents', column idDecedents)")  # Claude 2026-11-23 KF-258
  egos <- kin[kinType == "ego"]
  d <- kf_unpack(egos, "idDecedents", "shareInheritances", "typeKinDecedents",
                 "idDecedent")
# >>> Claude 2026-11-29 start  KF-264
  # the year ego receives each share (field 'year decedents'): the year of the
  # decedent's death, or for a Swedish deferred inheritance the year of the
  # death of the decedent's surviving partner. Same order as kf_unpack.
  if ("yearDecedents" %in% names(egos)) {
    withDecs <- egos[!is.na(idDecedents) & idDecedents != ""]
    d[, yearReceipt := unlist(kf_split(withDecs$yearDecedents, "numeric"))]
  }
# <<< Claude 2026-11-29 end
  d[, line := KF_KIN_TYPES$line[match(kinType, KF_KIN_TYPES$kinType)]]
  d[, degree := KF_KIN_TYPES$degree[match(kinType, KF_KIN_TYPES$kinType)]]
  d[kinType == "partner", degree := 0]
  ego <- egos[, .(Family, sexEgo = sex)]
  if ("yBirthFloat" %in% names(egos)) {
    ego[, `:=`(yBirthEgo = egos$yBirthFloat, yDeathEgo = egos$yDeathFloat)]
  }
  d <- ego[d, on = "Family"]
  if (all(c("yBirthFloat", "yDeathFloat") %in% names(kin))) {
    d[kin, `:=`(sexDecedent = i.sex, yBirthDecedent = i.yBirthFloat,
                yDeathDecedent = i.yDeathFloat),
      on = .(Family, idDecedent = id)]
    d[, `:=`(ageDecedentAtDeath = yDeathDecedent - yBirthDecedent,
             egoAgeAtInheritance = yDeathDecedent - yBirthEgo)]
  }
# >>> Claude 2026-11-29 start  KF-264
  # ego's age when the share is received, which differs from the age at the
  # decedent's death for a Swedish deferred inheritance; it needs only ego's
  # row, so it is there even when kin holds ego rows only
  if (all(c("yearReceipt", "yBirthEgo") %in% names(d))) {
    d[, egoAgeAtInheritance := yearReceipt - yBirthEgo]
  }
# <<< Claude 2026-11-29 end
  data.table::setorder(d, Family, rank)
  d[]
}


# ==== 3. One row per ego ====

# kf_heirs_by_ego: who inherits from each ego, summarised.
#   nHeirs      number of heirs (0: the estate goes to the State)
#   branch      the branch of the order of succession that takes the estate
#   kinHeir     the closest kin type among the heirs (see KF_HEIR_KIN_ORDER)
#   minDegree, maxDegree, meanDegree   civil degree of the heirs (partner 0)
#   meanShare, maxShare, sumShare      sumShare should be 1 when nHeirs > 0
#   kinTypes    the kin types of the heirs, sorted and separated by ";"
kf_heirs_by_ego <- function(kin, heirs = kf_heirs(kin)) {
  egos <- kf_egos(kin)
  keep <- intersect(c("Family", "id", "cohort", "sex", "yBirthFloat",
                      "yDeathFloat", "ageDeath"), names(egos))
  egos <- egos[, ..keep]
  kinRank <- match(heirs$kinType, names(KF_HEIR_KIN_ORDER))
  heirs[, kinRank := kinRank]
  s <- heirs[, .(
    nHeirs     = .N,
    branch     = if (data.table::uniqueN(branch) == 1) branch[1] else "mixed",
    kinHeir    = unname(KF_HEIR_KIN_ORDER[min(kinRank)]),
    minDegree  = min(degree),
    maxDegree  = max(degree),
    meanDegree = mean(degree),
    meanShare  = mean(share),
    maxShare   = max(share),
    sumShare   = sum(share),
    kinTypes   = paste(sort(unique(kinType)), collapse = ";")
  ), by = Family]
  heirs[, kinRank := NULL]
  out <- s[egos, on = "Family"]
  out[is.na(nHeirs), `:=`(nHeirs = 0L, branch = "none", kinHeir = "none")]
  out[, branch := factor(branch, levels = c(KF_BRANCH_ORDER, "mixed"))]
  out[]
}

# kf_decedents_by_ego: what each ego inherits, summarised.
#   nDecedents         number of estates ego takes a share of
#   sumShares          the shares added up (in "whole estates")
#   nFrom<line>        number of decedents by line (descendant, ascendant,
#   shareFrom<line>    partner, collateral), and the shares added up
#   ageFirst, ageLast  ego's age at the first and at the last inheritance
kf_decedents_by_ego <- function(kin, decedents = kf_decedents(kin)) {
  egos <- kf_egos(kin)
  keep <- intersect(c("Family", "id", "cohort", "sex", "yBirthFloat",
                      "yDeathFloat", "ageDeath"), names(egos))
  egos <- egos[, ..keep]
  s <- decedents[, .(nDecedents = .N, sumShares = sum(share)), by = Family]
  # every line gets its columns, even when no ego inherits from it
  lines <- data.table::copy(decedents[, .(Family, line, share)])
  lines[, line := factor(line, levels = c("descendant", "ascendant", "partner",
                                          "collateral"))]
  byLine <- data.table::dcast(lines, Family ~ line, value.var = "share",
                              fun.aggregate = list(length, sum), fill = 0,
                              drop = c(TRUE, FALSE))
  data.table::setnames(byLine, sub("^share_length_", "nFrom_", names(byLine)))
  data.table::setnames(byLine, sub("^share_sum_", "shareFrom_", names(byLine)))
  s <- byLine[s, on = "Family"]
  if ("egoAgeAtInheritance" %in% names(decedents)) {
    a <- decedents[, .(ageFirst = min(egoAgeAtInheritance),
                       ageLast = max(egoAgeAtInheritance)), by = Family]
    s <- a[s, on = "Family"]
  }
  out <- s[egos, on = "Family"]
  num <- setdiff(names(s), c("Family", "ageFirst", "ageLast"))
  for (v in num) data.table::set(out, which(is.na(out[[v]])), v, 0)
  out[]
}


# ==== 4. Structural checks of the file ====

# kf_check_inheritance: what can be checked on the file without applying the
# rules of succession. Returns a data.table with one row per check, the
# number of cases tested and the number that failed; the failing rows are in
# the attribute "failures".
#
# Heirs:
#   heirs_count     nHeirs equals the length of the list of ids
#   heirs_sum       the shares of the heirs of one ego add up to 1, within
#                   the rounding of shares written with three decimals
#   heirs_in_file   every heir is a row of the family
#   heirs_kintype   the kin type in the list is the kin type of that row
#   heirs_alive     every heir was alive when ego died (allowing a child
#                   born up to nine months after the death, the conceived
#                   child of articles 29 and 30 of the civil code)
# Decedents:
#   decs_count, decs_in_file, decs_kintype   as above
#   decs_share      every share is above 0 and at most 1
#   decs_alive      ego was alive (or conceived) when the decedent died
# The rules themselves are checked by kf_validate (kinfert_validate.R).
kf_check_inheritance <- function(kin, tolerance = 0.001) {
  pregnancy <- 9 / 12
  res <- list()
  fails <- list()
  add <- function(name, n, bad) {
    res[[length(res) + 1]] <<- data.table::data.table(check = name, tested = n,
                                                      failed = nrow(bad))
    if (nrow(bad) > 0) fails[[name]] <<- bad
  }
  egos <- kin[kinType == "ego"]
  rows <- kin[, .(Family, id, kinTypeRow = kinType,
                  yBirthRow = if ("yBirthFloat" %in% names(kin)) yBirthFloat else NA_real_,
                  yDeathRow = if ("yDeathFloat" %in% names(kin)) yDeathFloat else NA_real_)]
  hasDates <- all(c("yBirthFloat", "yDeathFloat") %in% names(kin))

  if ("idHeirs" %in% names(kin)) {
    e <- egos[!is.na(nHeirs)]
    add("heirs_count", nrow(e), e[nHeirs != kf_count_items(idHeirs), .(Family, id, nHeirs, idHeirs)])
    h <- kf_heirs(kin)
    # KinFert writes the shares with three decimals: each one can be off by
    # 0.0005, so the sum of n shares can be off by n * 0.0005.
    s <- h[, .(nHeirs = .N, sumShare = sum(share)), by = Family]
    add("heirs_sum", nrow(s), s[abs(sumShare - 1) > pmax(tolerance, nHeirs * 0.0005 + 1e-9)])
    h <- rows[h, on = .(Family, id = idHeir)]
    add("heirs_in_file", nrow(h), h[is.na(kinTypeRow), .(Family, idHeir = id, kinType)])
    add("heirs_kintype", nrow(h), h[!is.na(kinTypeRow) & kinType != kinTypeRow,
                                    .(Family, idHeir = id, kinType, kinTypeRow)])
    if (hasDates) {
      h[egos, yDeathEgo := i.yDeathFloat, on = "Family"]
      add("heirs_alive", nrow(h),
          h[!is.na(kinTypeRow) & !(yBirthRow - pregnancy < yDeathEgo & yDeathRow > yDeathEgo),
            .(Family, idHeir = id, kinType, yBirthRow, yDeathRow, yDeathEgo)])
    }
  }
  if ("idDecedents" %in% names(kin)) {
    e <- egos[!is.na(nDecedents)]
    add("decs_count", nrow(e), e[nDecedents != kf_count_items(idDecedents),
                                 .(Family, id, nDecedents, idDecedents)])
    d <- kf_decedents(kin)
    add("decs_share", nrow(d), d[!(share > 0 & share <= 1 + tolerance)])
    d <- rows[d, on = .(Family, id = idDecedent)]
    add("decs_in_file", nrow(d), d[is.na(kinTypeRow), .(Family, idDecedent = id, kinType)])
    add("decs_kintype", nrow(d), d[!is.na(kinTypeRow) & kinType != kinTypeRow,
                                   .(Family, idDecedent = id, kinType, kinTypeRow)])
    if (hasDates) {
      d[egos, `:=`(yBirthEgo = i.yBirthFloat, yDeathEgo = i.yDeathFloat), on = "Family"]
      add("decs_alive", nrow(d),
          d[!is.na(kinTypeRow) & !(yBirthEgo - pregnancy < yDeathRow & yDeathEgo > yDeathRow),
            .(Family, idDecedent = id, kinType, yDeathRow, yBirthEgo, yDeathEgo)])
    }
  }
  out <- data.table::rbindlist(res)
  data.table::setattr(out, "failures", fails)
  out
}
# <<< Claude 2026-11-20 end
