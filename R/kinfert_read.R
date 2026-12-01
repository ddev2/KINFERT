# >>> Claude 2026-11-20 start  new file
# kinfert_read.R
#
# Reading the individual kinship file of KinFert (the "ego genealogy" file,
# <name>_EgoGenealogy.csv, or .csv.zip when ZIP_INDIVIDUAL is on).
#
# The functions are written to be read as well as used. The comments explain
# what the file contains, so that a new user can learn the format here.
#
# Needs: data.table. Nothing else.
#
#   source("kinfert_read.R")
#   kin  <- kf_read("RVS_results/RVS_EgoGenealogy.csv")
#   egos <- kf_egos(kin)


# ==== 1. What the file contains ====

# ONE ROW PER PERSON IN ONE KINSHIP NETWORK.
#
# A run simulates NEGO egos. Around each ego, KinFert builds a network of
# relatives (a "family") and writes one row per relative, ego included. The
# rows of one family are contiguous, and the first row of a family is ego.
# A person appears once in a family.
#
# FIXED COLUMNS, always present, in this order:
#   Family         number of the network, 1 to NEGO
#   id             number of the person, unique within the run
#   kinOf          the relative through whom this person enters the network
#                  (ego for every blood relative and for ego's partner)
#   kinType        kin type of the person relative to kinOf (see KF_KIN_TYPES)
#   kinType_kinOf  kin type of kinOf relative to ego
#   sex            M or F
#   idEgo          id of ego of this family
#   idFather       id of the father; -1 when the father was not simulated
#   idMother       id of the mother; -1 when the mother was not simulated
#   nUnion         number of unions
#   idPartners     ids of the partners, one per union, separated by ";".
#                  0 when there was no union; -1 for a partner not simulated
#
# OPTIONAL COLUMNS, chosen in the settings file with OUTPUT_FIELDS, in this
# order when present:
#   yBirth, mBirth             year and month of birth
#   yBirthFloat, yDeathFloat   dates of birth and death as decimal years
#   nChildren, birthOrder, ageRelEgo, ageDeath
#   ageUnion, ageEndUnion      one age per union, separated by ";"
#   causeEndUnion              one cause per union: Death (the person died in
#                              the union), Wid (the partner died), Sep
#                              (separation), None (no end recorded)
#   ageMotherAtChildbirth, ageFatherAtChildbirth, status, cohortDemReg,
#   motherUnionNumber
#
# INHERITANCE COLUMNS (INHERITANCE=ON), filled on ego's row only, empty on the
# other rows. Since November 2026 (KF-235):
#   nHeirs              number of ego's heirs
# >>> Claude 2026-11-23 start  KF-258
# #   id heirs            their ids, separated by ";"
#   idHeirs             their ids, separated by ";" ("id heirs" until 23 November 2026)
# <<< Claude 2026-11-23 end
#   share heirs         the share of ego's estate each one takes, same order
#   typeKin heirs       their kin types relative to ego, same order
#   nDecedents          number of relatives ego inherits from
# >>> Claude 2026-11-23 start  KF-258
# #   id decedents        their ids
#   idDecedents         their ids ("id decedents" until 23 November 2026)
# <<< Claude 2026-11-23 end
#   share inheritances  the share of each estate that ego takes
#   typeKin decedents   their kin types relative to ego
# kf_read renames them without spaces: nHeirs, idHeirs, shareHeirs,
# typeKinHeirs, nDecedents, idDecedents, shareInheritances, typeKinDecedents.
#
# DEBUG COLUMNS (INHERITANCE=ON and DEBUG=ON), from nHeirs_1 to
# chkInheritances_2: the internal cross-check of the two algorithms of
# KinFert. kf_read drops them unless keepDebug = TRUE.
#
# OLDER FILES. Before November 2026 the inheritance columns were called
# heirs, share heirs, typeKin heirs, decedents, share inheritances and
# typeKin decedents, and could be filled on every row. A column nHeirs, when
# it came after them, started the debug columns. kf_read recognises this
# format and gives it the same names as the current one.

# One person can be reached through another relative: kinType is then
# relative to kinOf, not to ego. In the files written since 2026 every row
# has kinType_kinOf equal to "ego", because KinFert writes only ego's blood
# relatives and ego's partner. The partners of the other relatives, and the
# parents of ego's partner, exist inside KinFert but are not written; their
# ids still appear in idPartners, idFather and idMother.


# ==== 2. Constants ====

# The 25 kin types KinFert can simulate, in the order of the program, with the
# generation relative to ego (positive above ego) and the civil degree of
# kinship (the number of steps up to the common ancestor and down again).
KF_KIN_TYPES <- data.frame(
  kinType = c("ego", "partner",
              "child", "grand child", "great grand child",
              "father", "mother",
              "sibling", "niece-nephew", "grand niece-nephew",
              "great grand niece-nephew",
              "grand father", "grand mother",
              "aunt-uncle", "first cousin", "first cousin once removed",
              "first cousin twice removed", "first cousin thrice removed",
              "great grand father", "great grand mother",
              "grand aunt-uncle", "great first cousin once removed",
              "second cousin", "second cousin once removed",
              "second cousin twice removed"),
  name = c("ego", "partner",
           "child", "grandChild", "greatGrandChild",
           "father", "mother",
           "sibling", "nieceNephew", "grandNieceNephew",
           "greatGrandNieceNephew",
           "grandFather", "grandMother",
           "auntUncle", "firstCousin", "firstCousinOnceRemoved",
           "firstCousinTwiceRemoved", "firstCousinThriceRemoved",
           "greatGrandFather", "greatGrandMother",
           "grandAuntUncle", "greatFirstCousinOnceRemoved",
           "secondCousin", "secondCousinOnceRemoved",
           "secondCousinTwiceRemoved"),
  generation = c(0, 0, -1, -2, -3, 1, 1, 0, -1, -2, -3, 2, 2, 1, 0, -1, -2, -3,
                 3, 3, 2, 1, 0, -1, -2),
  degree = c(0, NA, 1, 2, 3, 1, 1, 2, 3, 4, 5, 2, 2, 3, 4, 5, 6, 7, 3, 3, 4, 5,
             6, 7, 8),
  line = c("ego", "partner", rep("descendant", 3), rep("ascendant", 2),
           rep("collateral", 4), rep("ascendant", 2), rep("collateral", 5),
           rep("ascendant", 2), rep("collateral", 5)),
  stringsAsFactors = FALSE
)

# Names given by kf_read to the inheritance columns: file name -> R name.
KF_INHERITANCE_NAMES <- c(
  "nHeirs"             = "nHeirs",
  "id heirs"           = "idHeirs",
# >>> Claude 2026-11-23 start  KF-258
  "idHeirs"            = "idHeirs",
# <<< Claude 2026-11-23 end
  "share heirs"        = "shareHeirs",
  "typeKin heirs"      = "typeKinHeirs",
  "nDecedents"         = "nDecedents",
  "id decedents"       = "idDecedents",
# >>> Claude 2026-11-23 start  KF-258
  "idDecedents"        = "idDecedents",
# <<< Claude 2026-11-23 end
  "share inheritances" = "shareInheritances",
  "typeKin decedents"  = "typeKinDecedents",
# >>> Claude 2026-11-29 start  KF-264
  # the year each share is received: the year of the death, or for a Swedish
  # deferred inheritance the year of the death of the surviving partner
  "year heirs"         = "yearHeirs",
  "year decedents"     = "yearDecedents"
# <<< Claude 2026-11-29 end
)

# Debug columns written with DEBUG=ON.
KF_DEBUG_COLUMNS <- c("nHeirs_1", "heirs_1", "nHeirs_2", "heirs_2", "chkHeirs_2",
                      "nInheritances_1", "inheritances_1", "shareInheritances_1",
                      "nInheritances_2", "decedents_2", "shareDecs_2",
                      "chkInheritances_2")

# Column types. Lists ("a;b;c") are kept as character and unpacked on demand
# with kf_split, so that a file of several million rows stays small.
KF_INTEGER_COLUMNS <- c("nKey", "Family", "id", "kinOf", "idEgo", "idFather",
                        "idMother", "nUnion", "yBirth", "mBirth", "nChildren",
                        "birthOrder", "motherUnionNumber", "nHeirs",
                        "nDecedents")
KF_NUMERIC_COLUMNS <- c("yBirthFloat", "yDeathFloat", "ageRelEgo", "ageDeath",
                        "ageMotherAtChildbirth", "ageFatherAtChildbirth")
KF_CHARACTER_COLUMNS <- c("kinType", "kinType_kinOf", "sex", "idPartners",
                          "ageUnion", "ageEndUnion", "causeEndUnion", "status",
                          "id heirs", "share heirs", "typeKin heirs",
                          "id decedents", "share inheritances",
                          "typeKin decedents", "heirs", "decedents",
# >>> Claude 2026-11-23 start  KF-258
                          "idHeirs", "idDecedents",
# <<< Claude 2026-11-23 end
# >>> Claude 2026-11-29 start  KF-264
                          "year heirs", "year decedents",
# <<< Claude 2026-11-29 end
                          "heirs_1", "heirs_2", "inheritances_1",
                          "shareInheritances_1", "decedents_2", "shareDecs_2")


# ==== 3. Reading a file ====

# kf_read: read one individual kinship file into a data.table.
#
#   file       the .csv file, or the .csv.zip written with ZIP_INDIVIDUAL=ON
#   kinTypes   keep only these kin types (NULL keeps all). Ego is always kept
#   columns    keep only these columns (file names or R names; NULL keeps all).
#              The fixed columns Family, id, kinType and idEgo are always kept
#   families   keep only these family numbers (NULL keeps all)
#   keepDebug  keep the debug columns of DEBUG=ON
#   chunkRows  rows read at a time. A large file is read in pieces, and each
#              piece is filtered before the next is read, so that only what
#              is kept needs memory. A family is never split between pieces
#   FUN        optional function applied to each piece (complete families,
#              after filtering and renaming). kf_read then returns the pieces
#              returned by FUN bound together, instead of the rows. This is
#              how a file too large for memory is summarised in one pass
#   verbose    print progress
#
# The result carries two attributes: "kf_file" (the file read) and
# "kf_format" ("2026-11" for the current inheritance columns, "old" for the
# older ones, "none" when the file has no inheritance column).
kf_read <- function(file, kinTypes = NULL, columns = NULL, families = NULL,
                    keepDebug = FALSE, chunkRows = 2e6, FUN = NULL,
                    verbose = TRUE) {
  if (!requireNamespace("data.table", quietly = TRUE)) {
    stop("kf_read needs the data.table package")
  }
  if (!file.exists(file)) stop("file not found: ", file)

  # --- A zipped file is extracted to a temporary folder first ---
  csvFile <- file
  if (grepl("\\.zip$", file, ignore.case = TRUE)) {
    inside <- utils::unzip(file, list = TRUE)$Name
    inside <- inside[grepl("\\.csv$", inside, ignore.case = TRUE)]
    if (length(inside) != 1) stop("the zip file should contain one .csv file: ", file)
    tmpDir <- tempfile("kinfert_")
    dir.create(tmpDir)
    on.exit(unlink(tmpDir, recursive = TRUE), add = TRUE)
    if (verbose) cat("Unzipping", basename(file), "...\n")
    utils::unzip(file, files = inside, exdir = tmpDir, junkpaths = TRUE)
    csvFile <- file.path(tmpDir, basename(inside))
  }

  # --- The header tells which columns, and which format, the file has ---
  header <- names(data.table::fread(csvFile, nrows = 0, sep = ","))
  layout <- kf_layout(header, keepDebug)
  selected <- kf_select_columns(header, layout, columns)
  # Without a header line, fread knows the columns by position only.
  colClasses <- lapply(kf_col_classes(header), match, header)
  selectedPos <- match(selected, header)

  # --- Read piece by piece ---
  nLines <- kf_count_lines(csvFile) - 1
  if (verbose) cat("Reading", basename(file), "(", format(nLines, big.mark = ","),
                   "rows, format", layout$format, ")\n")
  pieces <- list()
  carry <- NULL
  skip <- 1
  repeat {
    piece <- if (skip - 1 >= nLines) {
      NULL
    } else {
      data.table::fread(csvFile, sep = ",", header = FALSE, skip = skip,
                        nrows = chunkRows, colClasses = colClasses,
                        select = selectedPos, col.names = selected,
                        na.strings = "", showProgress = FALSE)
    }
    nRead <- if (is.null(piece)) 0 else nrow(piece)
    skip <- skip + nRead
    last <- (nRead < chunkRows) || (skip - 1 >= nLines)
    if (!is.null(carry)) piece <- data.table::rbindlist(list(carry, piece))
    if (is.null(piece) || nrow(piece) == 0) break
    # The last family of a piece may continue in the next one: keep it back.
    if (!last) {
      lastFamily <- piece$Family[nrow(piece)]
      carry <- piece[Family == lastFamily]
      piece <- piece[Family != lastFamily]
    } else {
      carry <- NULL
    }
    piece <- kf_tidy(piece, layout, kinTypes, families)
    if (!is.null(FUN)) piece <- FUN(piece)
    pieces[[length(pieces) + 1]] <- piece
    if (verbose && !last) cat("  ...", format(skip - 1, big.mark = ","), "rows\n")
    if (last) break
  }
  result <- data.table::rbindlist(pieces, use.names = TRUE, fill = TRUE)
  data.table::setattr(result, "kf_file", normalizePath(file))
  data.table::setattr(result, "kf_format", layout$format)
  if (verbose) cat("Done:", format(nrow(result), big.mark = ","), "rows kept\n")
  result
}

# kf_layout: from the header, the format of the inheritance columns and the
# names to give to the columns. Used by kf_read.
kf_layout <- function(header, keepDebug = FALSE) {
  rename <- character(0)
  drop <- character(0)
# >>> Claude 2026-11-23 start  KF-258
  # if (any(c("id heirs", "id decedents") %in% header)) {
  if (any(c("id heirs", "id decedents", "idHeirs", "idDecedents") %in% header)) {
# <<< Claude 2026-11-23 end
    format <- "2026-11"
    rename <- KF_INHERITANCE_NAMES[names(KF_INHERITANCE_NAMES) %in% header]
  } else if (any(c("heirs", "decedents") %in% header)) {
    format <- "old"
    # In the older files nHeirs, when present, started the debug columns.
    if ("nHeirs" %in% header) {
      first <- which(header == "nHeirs")
      if (first > max(which(header %in% c("heirs", "decedents")))) {
        drop <- header[first:length(header)]
      }
    }
    old <- c("heirs" = "idHeirs", "share heirs" = "shareHeirs",
             "typeKin heirs" = "typeKinHeirs", "decedents" = "idDecedents",
             "share inheritances" = "shareInheritances",
             "typeKin decedents" = "typeKinDecedents")
    rename <- old[names(old) %in% header]
  } else {
    format <- "none"
  }
  drop <- union(drop, intersect(KF_DEBUG_COLUMNS, header))
  if (keepDebug) drop <- character(0)
  list(format = format, rename = rename, drop = drop)
}

# kf_col_classes: the type of each known column; the others are guessed by
# fread.
kf_col_classes <- function(header) {
  classes <- list(
    integer = intersect(KF_INTEGER_COLUMNS, header),
    numeric = intersect(KF_NUMERIC_COLUMNS, header),
    character = intersect(KF_CHARACTER_COLUMNS, header)
  )
  classes[lengths(classes) > 0]
}

# kf_select_columns: the file columns to read, given the user's choice.
kf_select_columns <- function(header, layout, columns) {
  keep <- setdiff(header, layout$drop)
  if (is.null(columns)) return(keep)
  # Accept the R names as well as the file names.
  fileNames <- columns
  hit <- match(columns, layout$rename)
  fileNames[!is.na(hit)] <- names(layout$rename)[hit[!is.na(hit)]]
  intersect(header, union(c("Family", "id", "kinType", "idEgo"), fileNames))
}

# kf_tidy: rename, normalise the empty values of the older format, filter.
kf_tidy <- function(piece, layout, kinTypes = NULL, families = NULL) {
  present <- layout$rename[names(layout$rename) %in% names(piece)]
  if (length(present) > 0) {
    data.table::setnames(piece, names(present), unname(present))
  }
  if (layout$format == "old") {
    # Older files wrote 0 for "no heir" and -1 for "no share".
    for (v in intersect(c("idHeirs", "idDecedents"), names(piece))) {
      data.table::set(piece, which(piece[[v]] %in% c("0", "-1")), v, NA_character_)
    }
    for (v in intersect(c("shareHeirs", "shareInheritances"), names(piece))) {
      data.table::set(piece, which(piece[[v]] %in% c("-1", "0")), v, NA_character_)
    }
    # The counts did not exist: compute them.
    if ("idHeirs" %in% names(piece) && !"nHeirs" %in% names(piece)) {
      piece[, nHeirs := kf_count_items(idHeirs)]
    }
    if ("idDecedents" %in% names(piece) && !"nDecedents" %in% names(piece)) {
      piece[, nDecedents := kf_count_items(idDecedents)]
    }
  }
  if (!is.null(families)) piece <- piece[Family %in% families]
  if (!is.null(kinTypes)) piece <- piece[kinType %in% union("ego", kinTypes)]
  piece
}

# kf_count_lines: number of lines of a text file, read in blocks so that a
# large file does not need memory.
kf_count_lines <- function(file) {
  con <- file(file, open = "rb")
  on.exit(close(con))
  n <- 0
  repeat {
    block <- readBin(con, "raw", 64L * 1024L * 1024L)
    if (length(block) == 0) break
    n <- n + sum(block == as.raw(10L))
  }
  n
}


# ==== 4. Lists inside a cell ====

# kf_split: unpack a column of lists ("3;4;5") into an R list of vectors.
# Empty cells give a vector of length 0.
#
#   kf_split(kin$idHeirs, "integer")
#   kf_split(kin$shareHeirs, "numeric")
kf_split <- function(x, as = c("character", "integer", "numeric")) {
  as <- match.arg(as)
  x[is.na(x)] <- ""
  out <- strsplit(x, ";", fixed = TRUE)
  switch(as,
         integer = lapply(out, as.integer),
         numeric = lapply(out, as.numeric),
         out)
}

# kf_count_items: number of items in each cell of a list column.
kf_count_items <- function(x) {
  x[is.na(x)] <- ""
  ifelse(x == "", 0L, lengths(regmatches(x, gregexpr(";", x, fixed = TRUE))) + 1L)
}

# kf_last_item: the last item of each list ("2;7;9" -> "9").
kf_last_item <- function(x) {
  ifelse(is.na(x) | x == "", NA_character_, sub(".*;", "", x))
}


# ==== 5. Egos, unions and dates ====

# kf_egos: one row per ego, with the cohort (year of birth of ego).
kf_egos <- function(kin) {
  egos <- kin[kinType == "ego"]
  if ("yBirth" %in% names(egos)) {
    egos[, cohort := yBirth]
  } else if ("yBirthFloat" %in% names(egos)) {
    egos[, cohort := floor(yBirthFloat)]
  }
  egos
}

# kf_unions: one row per union, from the union columns of the persons that
# have at least one union. The years of start and end are computed when
# yBirthFloat is present. An age of -1 means "not recorded".
kf_unions <- function(kin) {
  need <- c("Family", "id", "kinType", "nUnion", "idPartners")
  if (!all(need %in% names(kin))) stop("kf_unions needs the fixed columns")
  u <- kin[nUnion > 0]
  out <- u[, .(Family, id, kinType,
               union = lapply(nUnion, seq_len),
               idPartner = kf_split(idPartners, "integer"))]
  if ("ageUnion" %in% names(u)) out[, ageUnion := kf_split(u$ageUnion, "numeric")]
  if ("ageEndUnion" %in% names(u)) out[, ageEndUnion := kf_split(u$ageEndUnion, "numeric")]
  if ("causeEndUnion" %in% names(u)) out[, causeEndUnion := kf_split(u$causeEndUnion)]
  listCols <- setdiff(names(out), c("Family", "id", "kinType"))
  out <- out[, lapply(.SD, unlist), by = .(Family, id, kinType), .SDcols = listCols]
  if ("yBirthFloat" %in% names(kin)) {
    out[kin, yBirthFloat := i.yBirthFloat, on = .(Family, id)]
    if ("ageUnion" %in% names(out)) {
      out[, yearUnion := ifelse(ageUnion < 0, NA_real_, yBirthFloat + ageUnion)]
    }
    if ("ageEndUnion" %in% names(out)) {
      out[, yearEndUnion := ifelse(ageEndUnion < 0, NA_real_, yBirthFloat + ageEndUnion)]
    }
    out[, yBirthFloat := NULL]
  }
  out[idPartner <= 0, idPartner := NA_integer_]
  out[]
}

# kf_add_last_union: add the partner and the end of the last union of each
# person (idLastPartner, ageEndLastUnion, causeEndLastUnion).
kf_add_last_union <- function(kin) {
  kin[, idLastPartner := as.integer(kf_last_item(idPartners))]
  kin[idLastPartner <= 0, idLastPartner := NA_integer_]
  if ("ageEndUnion" %in% names(kin)) {
    kin[, ageEndLastUnion := as.numeric(kf_last_item(ageEndUnion))]
    kin[ageEndLastUnion < 0, ageEndLastUnion := NA_real_]
  }
  if ("causeEndUnion" %in% names(kin)) {
    kin[, causeEndLastUnion := kf_last_item(causeEndUnion)]
  }
  kin[]
}

# kf_add_ego_dates: add ego's dates to every row, and the relation in time
# between each relative and ego. Needs yBirthFloat and yDeathFloat.
#   yBirthEgo, yDeathEgo
#   aliveAtEgoDeath       the relative was born before ego died and died after
#   egoAliveAtKinDeath    ego was alive when the relative died
#   aliveDuringEgoLife    the two lives overlap
#   ageAtEgoDeath         age of the relative when ego died (can be negative)
#   egoAgeAtKinDeath      age of ego when the relative died
kf_add_ego_dates <- function(kin) {
  if (!all(c("yBirthFloat", "yDeathFloat") %in% names(kin))) {
    stop("kf_add_ego_dates needs the fields 'Year birth float' and 'Year death float'")
  }
  egos <- kin[kinType == "ego", .(Family, yBirthEgo = yBirthFloat,
                                  yDeathEgo = yDeathFloat)]
  kin[egos, `:=`(yBirthEgo = i.yBirthEgo, yDeathEgo = i.yDeathEgo), on = "Family"]
  kin[, `:=`(
    aliveAtEgoDeath    = yBirthFloat < yDeathEgo & yDeathFloat > yDeathEgo,
    egoAliveAtKinDeath = yBirthEgo < yDeathFloat & yDeathEgo > yDeathFloat,
    aliveDuringEgoLife = yBirthFloat < yDeathEgo & yDeathFloat > yBirthEgo,
    ageAtEgoDeath      = yDeathEgo - yBirthFloat,
    egoAgeAtKinDeath   = yDeathFloat - yBirthEgo
  )]
  kin[kinType == "ego", `:=`(aliveAtEgoDeath = FALSE, egoAliveAtKinDeath = FALSE)]
  kin[]
}


# ==== 6. Counting relatives ====

# kf_kin_counts: number of relatives of each kin type, per ego.
#
#   state = "born"                all the relatives in the file
#           "aliveAtEgoDeath"     alive when ego died (the potential heirs)
#           "egoAliveAtKinDeath"  died while ego was alive (the potential
#                                 decedents)
#           "aliveDuringEgoLife"  lives that overlap ego's
#   wide  = TRUE gives one column per kin type (the names of KF_KIN_TYPES$name),
#           FALSE one row per ego and kin type
#   lastPartnerOnly  count only ego's last partner, as the inheritance rules do
kf_kin_counts <- function(kin, state = "born", wide = TRUE, lastPartnerOnly = TRUE) {
  k <- kin[kinType != "ego"]
  if (state != "born") {
    if (!state %in% names(k)) k <- kf_add_ego_dates(data.table::copy(k))
    k <- k[get(state) == TRUE]
  }
  if (lastPartnerOnly) {
    last <- kin[kinType == "ego", .(Family, idLast = as.integer(kf_last_item(idPartners)))]
    k <- k[kinType != "partner" | id %in% last$idLast]
  }
  counts <- k[, .N, by = .(Family, kinType)]
  # every ego, every kin type of the file, zero when absent
  grid <- data.table::CJ(Family = unique(kin$Family),
                         kinType = setdiff(unique(kin$kinType), "ego"))
  counts <- counts[grid, on = .(Family, kinType)]
  counts[is.na(N), N := 0L]
  if (!wide) return(counts[])
  counts[, name := KF_KIN_TYPES$name[match(kinType, KF_KIN_TYPES$kinType)]]
  counts[is.na(name), name := make.names(kinType)]
  data.table::dcast(counts, Family ~ name, value.var = "N", fill = 0L)
}
# <<< Claude 2026-11-20 end
