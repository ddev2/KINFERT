# >>> Claude 2026-11-20 start  new file
# kinfert_validate.R
#
# An independent check of the inheritance results of KinFert. The rules of
# succession are applied again, in R, to the kinship network written in the
# individual kinship file, and the heirs and shares found are compared with
# the ones KinFert wrote:
#
#   - ego's heirs and the share of ego's estate each one takes;
#   - ego's decedents (the relatives ego inherits from) and the share of each
#     estate that ego takes.
#
# Needs kinfert_read.R, kinfert_inheritance.R and data.table.
#
#   kin <- kf_read("RVS_results/RVS_EgoGenealogy.csv")
#   v   <- kf_validate(kin, rules = "Spain")
#   v$summary
#   v$heirs[result != "agree"]
#   v$decedents[result != "agree"]
#
# WHAT THE FILE MUST CONTAIN. The run must write every kin type a heir can
# have (OUTPUT_KINTYPES with the 25 kin types), and the fields 'Year birth
# float', 'Year death float' and 'cause end union'. With 'age at union' and
# 'age end union' as well, more decedents can be checked (see below).
#
# WHAT CANNOT BE CHECKED. KinFert keeps in memory some people it does not
# write: the partners of ego's relatives (the in-laws) and the ascendants of
# ego's partner. Their ids appear in idFather, idMother and idPartners, but
# their dates of birth and death do not. When the heirs of a relative depend
# on whether such a person was alive (an in-law parent of a dead nephew, the
# parents of ego's partner), the case is reported as "not checkable" instead
# of guessed. The union columns of the relative married to that person can
# settle it: a union that was still going on at the time of a death shows
# that the partner was alive, and a union that ended with the cause Wid gives
# the date of the partner's death. Every heir of ego can be checked; most
# decedents can.
#
# THE RULES, as stated by the author of KinFert (29-30 September and 18
# November 2026) and applied by checkTreeForHeirs_2 in inheritance.pas:
#
#   A person can inherit if alive at the death, or conceived before it and
#   born alive (born less than nine months after the death).
#
#   1. Descendants, by lineage, down to the great-grandchildren. The estate is
#      divided among the children's lines that have an heir; the share of a
#      dead child goes to that child's own children in the same way.
#   2. Ascendants: the nearest generation with a living member, up to the
#      great-grandparents. Half for the father's side and half for the
#      mother's side, equal parts within a side; a side with nobody gives its
#      half to the other.
#   3. The partner of the last union, when that union ended by the death of
#      the decedent.
#   4. Siblings and the children of dead siblings. A full sibling counts one
#      share, a half-sibling half a share; the children of a dead sibling
#      divide that sibling's share. When every sibling is dead, the nephews
#      and nieces take equal parts of the whole estate.
#   5. Aunts and uncles (degree three), in equal parts.
#   6. Degree four together, in equal parts: first cousins, grand-nephews and
#      grand-nieces, grand-aunts and grand-uncles.
#   7. Nobody: the estate goes to the State.
#
#   Catalonia: the partner comes between 1 and 2; a half-sibling counts one
#   share; and when a living sibling inherits with the children of two or
#   more dead siblings, the shares of those dead siblings are put together
#   and divided equally among all their children.
#
# The usufruct of the partner is not modelled, in KinFert or here.


# ==== 1. Settings ====

KF_PREGNANCY_YEARS <- 9 / 12      # kLivingBirth_durationPregnancyInMonths / 12
KF_SHARE_TOLERANCE <- 0.00051     # shares are written with three decimals


# ==== 2. The network of one family ====

# kf_family_network: the network of one family, in the form the rules need.
# Every person gets an index. The people of the file come first; then the
# people referred to as a father or a mother without a row of their own
# ("unknown" people: in-laws, the parents of ego's partner). Unknown people
# have no dates and no parents.
kf_family_network <- function(fam, unions = NULL) {
  ids <- fam$id
  nKnown <- length(ids)
  parents <- c(fam$idFather, fam$idMother)
  unknown <- setdiff(unique(parents[parents > 0]), ids)
  allIds <- c(ids, unknown)
  N <- length(allIds)
  fa <- match(fam$idFather, allIds)
  mo <- match(fam$idMother, allIds)
  fa <- c(fa, rep(NA_integer_, length(unknown)))
  mo <- c(mo, rep(NA_integer_, length(unknown)))

  # children of every person, from the fathers and mothers of the file rows
  kids <- vector("list", N)
  byFather <- split(seq_len(nKnown), fa[seq_len(nKnown)])
  byMother <- split(seq_len(nKnown), mo[seq_len(nKnown)])
  for (p in names(byFather)) kids[[as.integer(p)]] <- byFather[[p]]
  for (p in names(byMother)) {
    i <- as.integer(p)
    kids[[i]] <- unique(c(kids[[i]], byMother[[p]]))
  }

  # last partner and how the last union ended
  lastPartner <- suppressWarnings(as.integer(kf_last_item(fam$idPartners)))
  lastPartner[!is.na(lastPartner) & lastPartner <= 0] <- NA_integer_
  causeLast <- if ("causeEndUnion" %in% names(fam)) kf_last_item(fam$causeEndUnion) else
    rep(NA_character_, nKnown)

  # what the unions of the file say about the unknown people
  death <- rep(NA_real_, N)        # date of death, when known
  aliveFrom <- list()              # periods in which they were in a union
  if (length(unknown) > 0 && !is.null(unions) && nrow(unions) > 0) {
    u <- unions[idPartner %in% unknown]
    for (r in seq_len(nrow(u))) {
      i <- match(u$idPartner[r], allIds)
      if (is.na(u$yearUnion[r])) next
      if (identical(u$causeEndUnion[r], "Wid") && !is.na(u$yearEndUnion[r])) {
        death[i] <- u$yearEndUnion[r]
      }
      key <- as.character(i)
      aliveFrom[[key]] <- rbind(aliveFrom[[key]],
                                c(u$yearUnion[r], u$yearEndUnion[r]))
    }
  }

  list(
    ids = allIds, nKnown = nKnown, N = N,
    yb = c(fam$yBirthFloat, rep(NA_real_, length(unknown))),
    yd = c(fam$yDeathFloat, rep(NA_real_, length(unknown))),
    kinType = c(fam$kinType, rep(NA_character_, length(unknown))),
    fa = fa, mo = mo, kids = kids,
    lastPartner = lastPartner, causeLast = causeLast,
    hasCause = "causeEndUnion" %in% names(fam),
    death = death, aliveFrom = aliveFrom
  )
}

# kf_can_inherit: can person i inherit from person d? TRUE, FALSE, or NA when
# i is an unknown person and the file does not tell.
kf_can_inherit <- function(net, d, i) {
  if (is.na(i) || i == d) return(FALSE)
  t <- net$yd[d]
  if (i <= net$nKnown) {
    return(net$yb[i] - KF_PREGNANCY_YEARS < t && net$yd[i] > net$yb[i] && t < net$yd[i])
  }
  periods <- net$aliveFrom[[as.character(i)]]
  if (is.null(periods)) return(NA)
  if (t < min(periods[, 1])) return(NA)          # before any known union
  if (!is.na(net$death[i])) return(t < net$death[i])
  ends <- periods[, 2]
  if (any(periods[, 1] <= t & !is.na(ends) & t < ends)) return(TRUE)
  NA
}


# ==== 3. The rules of succession for one decedent ====

# kf_heirs_of: the heirs of person d (an index of the network) and the share
# each one takes. Returns a list with
#   status  "ok", or "not checkable" when the answer depends on an unknown
#           person
#   branch  the branch that took the estate (names of KF_BRANCH_ORDER)
#   heir, share, kinType   one entry per heir; kinType relative to d
kf_heirs_of <- function(net, d, rules = c("Spain", "Catalonia")) {
  rules <- match.arg(rules)
  catalonia <- rules == "Catalonia"
  can <- function(i) kf_can_inherit(net, d, i)
  done <- function(branch, heir, share, kin) {
    list(status = "ok", branch = branch, heir = net$ids[heir], share = share,
         kinType = kin)
  }
  unsure <- function(branch) {
    list(status = "not checkable", branch = branch, heir = integer(0),
         share = numeric(0), kinType = character(0))
  }

  # --- 1. descendants, by lineage ---
  # lines(p, gen): the heirs below p, for a share of 1 arriving at p
  descLabels <- c("child", "grand child", "great grand child")
  lines <- function(p, gen) {
    parts <- list()
    for (k in net$kids[[p]]) {
      if (isTRUE(can(k))) {
        parts[[length(parts) + 1]] <- list(heir = k, share = 1, kin = descLabels[gen])
      } else if (gen < 3) {
        below <- lines(k, gen + 1)
        if (!is.null(below)) parts[[length(parts) + 1]] <- below
      }
    }
    n <- length(parts)
    if (n == 0) return(NULL)
    list(heir = unlist(lapply(parts, `[[`, "heir")),
         share = unlist(lapply(parts, function(x) x$share / n)),
         kin = unlist(lapply(parts, `[[`, "kin")))
  }
  desc <- lines(d, 1)
  if (!is.null(desc)) return(done("childrenTree", desc$heir, desc$share, desc$kin))

  # --- partner (Catalonia: before the ascendants; Spain: after) ---
  partner <- function() {
    p <- net$lastPartner[d]
    if (is.na(p)) return(list(status = "no"))
    if (!net$hasCause) return(list(status = "not checkable"))
    if (!identical(net$causeLast[d], "Death")) return(list(status = "no"))
    i <- match(p, net$ids)
    # A union that ended by the death of the decedent shows the partner alive.
    # When the partner has a row, the dates must say the same.
    if (!is.na(i) && i <= net$nKnown && !isTRUE(can(i))) return(list(status = "no"))
    list(status = "yes", heir = p)
  }
  if (catalonia) {
    pt <- partner()
    if (pt$status == "not checkable") return(unsure("partner"))
    if (pt$status == "yes") {
      return(list(status = "ok", branch = "partner", heir = pt$heir, share = 1,
                  kinType = "partner"))
    }
  }

  # --- 2. ascendants: the nearest generation, half to each side ---
  ascLabels <- list(c("father", "mother"), c("grand father", "grand mother"),
                    c("great grand father", "great grand mother"))
  front <- data.frame(who = d, side = NA_character_)
  for (g in 1:3) {
    nxt <- list()
    for (r in seq_len(nrow(front))) {
      w <- front$who[r]
      f <- net$fa[w]
      m <- net$mo[w]
      sideF <- if (g == 1) "father" else front$side[r]
      sideM <- if (g == 1) "mother" else front$side[r]
      if (!is.na(f)) nxt[[length(nxt) + 1]] <- data.frame(who = f, side = sideF, role = 1)
      if (!is.na(m)) nxt[[length(nxt) + 1]] <- data.frame(who = m, side = sideM, role = 2)
    }
    if (length(nxt) == 0) break
    front <- do.call(rbind, nxt)
    ok <- vapply(front$who, can, logical(1))
    if (any(is.na(ok))) return(unsure("ascendants"))
    if (any(ok)) {
      h <- front[ok, ]
      nSides <- length(unique(h$side))
      perSide <- table(h$side)
      share <- (1 / nSides) / as.numeric(perSide[h$side])
      return(done("ascendants", h$who, share, ascLabels[[g]][h$role]))
    }
  }

  if (!catalonia) {
    pt <- partner()
    if (pt$status == "not checkable") return(unsure("partner"))
    if (pt$status == "yes") {
      return(list(status = "ok", branch = "partner", heir = pt$heir, share = 1,
                  kinType = "partner"))
    }
  }

  # --- 3. siblings and the children of dead siblings ---
  f <- net$fa[d]
  m <- net$mo[d]
  sibs <- unique(c(if (!is.na(f)) net$kids[[f]], if (!is.na(m)) net$kids[[m]]))
  sibs <- setdiff(sibs, d)
  living <- integer(0); livingW <- numeric(0)
  stirpes <- list()
  grandNephews <- integer(0)
  for (s in sibs) {
    full <- !is.na(f) && !is.na(m) && identical(net$fa[s], f) && identical(net$mo[s], m)
    w <- if (full || catalonia) 1 else 0.5
    if (isTRUE(can(s))) {
      living <- c(living, s); livingW <- c(livingW, w)
    } else {
      neph <- Filter(function(k) isTRUE(can(k)), net$kids[[s]])
      if (length(neph) > 0) stirpes[[length(stirpes) + 1]] <- list(w = w, kids = unlist(neph))
      for (n in net$kids[[s]]) {
        grandNephews <- c(grandNephews, unlist(Filter(function(k) isTRUE(can(k)), net$kids[[n]])))
      }
    }
  }
  if (length(living) + length(stirpes) > 0) {
    nShares <- sum(livingW) + sum(vapply(stirpes, `[[`, numeric(1), "w"))
    nNephews <- sum(vapply(stirpes, function(x) length(x$kids), numeric(1)))
    heir <- living; share <- livingW / nShares; kin <- rep("sibling", length(living))
    for (st in stirpes) {
      if (length(living) == 0) {
        each <- 1 / nNephews
      } else if (catalonia && length(stirpes) >= 2) {
        each <- (length(stirpes) / nShares) / nNephews
      } else {
        each <- (st$w / nShares) / length(st$kids)
      }
      heir <- c(heir, st$kids)
      share <- c(share, rep(each, length(st$kids)))
      kin <- c(kin, rep("niece-nephew", length(st$kids)))
    }
    return(done("siblingsTree", heir, share, kin))
  }

  # --- 4. aunts and uncles; 5. degree four ---
  gps <- unique(na.omit(c(if (!is.na(f)) c(net$fa[f], net$mo[f]),
                          if (!is.na(m)) c(net$fa[m], net$mo[m]))))
  aunts <- integer(0); cousins <- integer(0)
  for (gp in gps) {
    for (a in setdiff(net$kids[[gp]], c(f, m))) {
      if (isTRUE(can(a))) {
        aunts <- c(aunts, a)
      } else {
        cousins <- c(cousins, unlist(Filter(function(k) isTRUE(can(k)), net$kids[[a]])))
      }
    }
  }
  aunts <- unique(aunts)
  if (length(aunts) > 0) {
    return(done("auntUncleTree", aunts, rep(1 / length(aunts), length(aunts)),
                rep("aunt-uncle", length(aunts))))
  }
  ggps <- unique(na.omit(unlist(lapply(gps, function(gp) c(net$fa[gp], net$mo[gp])))))
  grandAunts <- integer(0)
  for (gg in ggps) {
    grandAunts <- c(grandAunts, unlist(Filter(function(k) isTRUE(can(k)), net$kids[[gg]])))
  }
  pool <- data.frame(heir = c(unique(cousins), unique(grandNephews), unique(grandAunts)),
                     kin = c(rep("first cousin", length(unique(cousins))),
                             rep("grand niece-nephew", length(unique(grandNephews))),
                             rep("grand aunt-uncle", length(unique(grandAunts)))))
  pool <- pool[!duplicated(pool$heir), ]
  if (nrow(pool) > 0) {
    return(done("collateralsDegree4", pool$heir, rep(1 / nrow(pool), nrow(pool)), pool$kin))
  }

  list(status = "ok", branch = "none", heir = integer(0), share = numeric(0),
       kinType = character(0))
}


# ==== 4. Comparing with the file ====

# kf_validate: apply the rules again and compare with what KinFert wrote.
#
#   kin        the file, read with kf_read
#   rules      "Spain" or "Catalonia" (COUNTRY_INHERITANCE_RULES 0 or 1)
#   what       "heirs", "decedents", or both
#   families   only these families (NULL: all). A sample is enough for a
#              large file: families = sample(unique(kin$Family), 500)
#   partnerDecedent  FALSE when the run had PARTNER_DECEDENT=OFF, so that the
#              estate of ego's partner is not looked at
#   verbose    print progress
#
# Returns a list:
#   summary    one row per result, for heirs and for decedents
#   heirs      one row per ego: the heirs in the file and in R, and the result
#              ("agree", "heirs differ", "shares differ", "kin types differ",
#              "not checkable")
#   decedents  one row per ego and relative ego inherits from in the file or
#              in R, and the result ("agree", "share differs", "only in the
#              file", "only in R", "not checkable")
kf_validate <- function(kin, rules = c("Spain", "Catalonia"),
                        what = c("heirs", "decedents"), families = NULL,
                        partnerDecedent = TRUE, verbose = TRUE) {
  rules <- match.arg(rules)
  need <- c("Family", "id", "kinType", "idEgo", "idFather", "idMother",
            "idPartners", "yBirthFloat", "yDeathFloat")
  miss <- setdiff(need, names(kin))
  if (length(miss) > 0) stop("kf_validate needs the columns: ", paste(miss, collapse = ", "))
  if (!"causeEndUnion" %in% names(kin)) {
    warning("no field 'cause end union': every estate that could go to a partner ",
            "is reported as not checkable")
  }
  if ("heirs" %in% what && !"idHeirs" %in% names(kin)) what <- setdiff(what, "heirs")
  if ("decedents" %in% what && !"idDecedents" %in% names(kin)) what <- setdiff(what, "decedents")
  if (length(what) == 0) stop("the file has neither heirs nor decedents")

  if (!is.null(families)) kin <- kin[Family %in% families]
  unions <- if (all(c("ageUnion", "ageEndUnion", "causeEndUnion") %in% names(kin))) {
    kf_unions(kin)
  } else NULL
  decedentTypes <- KF_POSSIBLE_DECEDENTS
  if (!partnerDecedent) decedentTypes <- setdiff(decedentTypes, "partner")

  famList <- split(kin, by = "Family", keep.by = TRUE)
  uniList <- if (!is.null(unions)) split(unions, by = "Family") else list()
  outH <- vector("list", length(famList))
  outD <- vector("list", length(famList))
  t0 <- Sys.time()
  for (k in seq_along(famList)) {
    fam <- famList[[k]]
    fno <- fam$Family[1]
    net <- kf_family_network(fam, uniList[[as.character(fno)]])
    e <- which(fam$kinType == "ego")
    egoRow <- fam[e]

    if ("heirs" %in% what) {
      r <- kf_heirs_of(net, e, rules)
      fileIds <- kf_split(egoRow$idHeirs, "integer")[[1]]
      fileShares <- kf_split(egoRow$shareHeirs, "numeric")[[1]]
      fileKin <- kf_split(egoRow$typeKinHeirs)[[1]]
      result <- if (r$status != "ok") {
        "not checkable"
      } else if (!setequal(fileIds, r$heir) || length(fileIds) != length(r$heir)) {
        "heirs differ"
      } else {
        o <- match(fileIds, r$heir)
        if (any(abs(fileShares - r$share[o]) > KF_SHARE_TOLERANCE)) "shares differ"
        else if (any(fileKin != r$kinType[o])) "kin types differ"
        else "agree"
      }
      outH[[k]] <- data.table::data.table(
        Family = fno, idEgo = egoRow$id, branchR = r$branch,
        nHeirsFile = length(fileIds), nHeirsR = length(r$heir),
        heirsFile = paste(fileIds, collapse = ";"),
        heirsR = paste(r$heir, collapse = ";"),
        sharesFile = paste(sprintf("%.3f", fileShares), collapse = ";"),
        sharesR = paste(sprintf("%.3f", r$share), collapse = ";"),
        result = result)
    }

    if ("decedents" %in% what) {
      fileIds <- kf_split(egoRow$idDecedents, "integer")[[1]]
      fileShares <- kf_split(egoRow$shareInheritances, "numeric")[[1]]
      cand <- which(fam$kinType %in% decedentTypes)
      rows <- list()
      for (dd in cand) {
        # ego must be alive (or conceived) at the death of the relative
        if (!isTRUE(kf_can_inherit(net, dd, e))) next
        r <- kf_heirs_of(net, dd, rules)
        pos <- match(egoRow$id, r$heir)
        rows[[length(rows) + 1]] <- data.table::data.table(
          idDecedent = fam$id[dd], kinType = fam$kinType[dd], branchR = r$branch,
          status = r$status,
          shareR = if (r$status == "ok" && !is.na(pos)) r$share[pos] else NA_real_)
      }
      cmp <- data.table::rbindlist(rows)
      if (nrow(cmp) == 0) {
        cmp <- data.table::data.table(idDecedent = integer(0), kinType = character(0),
                                      branchR = character(0), status = character(0),
                                      shareR = numeric(0))
      }
      fileTab <- data.table::data.table(idDecedent = fileIds, shareFile = fileShares)
      both <- merge(cmp, fileTab, by = "idDecedent", all = TRUE)
      both <- both[!(status %in% "ok" & is.na(shareR) & is.na(shareFile))]
      both[, result := data.table::fcase(
        status %in% "not checkable", "not checkable",
        is.na(status) | is.na(shareR), "only in the file",
        is.na(shareFile), "only in R",
        abs(shareFile - shareR) > KF_SHARE_TOLERANCE, "share differs",
        default = "agree")]
      if (nrow(both) > 0) {
        both[is.na(kinType), kinType := fam$kinType[match(idDecedent, fam$id)]]
        both[, `:=`(Family = fno, idEgo = egoRow$id)]
        outD[[k]] <- both
      }
    }
    if (verbose && k %% 200 == 0) {
      cat("  ", k, "families,", round(as.numeric(Sys.time() - t0, units = "secs")), "s\n")
    }
  }

  summary <- list()
  heirs <- NULL
  decedents <- NULL
  if ("heirs" %in% what) {
    heirs <- data.table::rbindlist(outH)
    summary[[1]] <- heirs[, .N, by = result][, what := "heirs"]
  }
  if ("decedents" %in% what) {
    decedents <- data.table::rbindlist(outD, fill = TRUE)
    data.table::setcolorder(decedents, c("Family", "idEgo", "idDecedent", "kinType",
                                         "branchR", "shareFile", "shareR", "result"))
    decedents[, status := NULL]
    summary[[2]] <- decedents[, .N, by = result][, what := "decedents"]
  }
  summary <- data.table::rbindlist(summary)
  data.table::setcolorder(summary, c("what", "result", "N"))
  if (verbose) print(summary)
  list(summary = summary, heirs = heirs, decedents = decedents, rules = rules)
}
# <<< Claude 2026-11-20 end
