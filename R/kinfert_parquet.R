# >>> Claude 2026-11-24 start  new file
# kinfert_parquet.R
#
# The individual kinship files of many runs in one queryable "big file".
#
# A genealogy file of a run (<name>_EgoGenealogy.csv, often zipped) has tens
# of millions of rows and takes about 10 GB: it does not fit in memory, and
# reading it again for every question takes too long. Each file is therefore
# converted once into a Parquet file (compressed, by column, about five times
# smaller), and all the Parquet files are then read together as one table with
# DuckDB, which answers queries on files far larger than the memory: only the
# result comes back into R.
#
# Needs the packages duckdb and DBI (install.packages("duckdb")), data.table,
# and kinfert_read.R and kinfert_cohorts.R (for the column names and types,
# and kf_find_runs). A zipped file is extracted first, with the unzip program
# of the system (or ditto on macOS, tar on Windows), into a temporary folder
# that needs about 12 GB free; the extracted file is deleted after each run.
#
#   runs <- kf_find_runs("/Volumes/dani_4TB/KinFert/TestFW/inheritance")
#   kf_runs_to_parquet(runs, parquetDir = "/Volumes/dani_4TB/KinFert/parquet",
#                      tmpDir = "/Volumes/dani_4TB/KinFert/tmp")
#   con <- kf_connect("/Volumes/dani_4TB/KinFert/parquet")
#   DBI::dbGetQuery(con, "SELECT run, count(*) AS egos FROM egos GROUP BY run")
#   DBI::dbDisconnect(con, shutdown = TRUE)
#
# THE BIG TABLE. kf_connect opens a DuckDB database in memory with two views:
#   kin    every row of every run: the columns of the genealogy file, with the
#          names kf_read gives them (idHeirs, shareHeirs, typeKinHeirs,
#          nDecedents, idDecedents, shareInheritances, typeKinDecedents), and
#          the column run (the name of the run, as v1720). run + Family
#          identifies an ego, run + id a person.
#   egos   the rows of kin where kinType = 'ego', with cohort = yBirth.
# The lists ("3;4;5") stay text; in SQL, string_split(idHeirs, ';') makes a
# list of them and unnest() one row per item.


# ==== 1. The columns ====

# kf_parquet_columns: for the header of a file, the type DuckDB reads each
# column with, and the name it gets in the Parquet file.
kf_parquet_columns <- function(header) {
  type <- rep("VARCHAR", length(header))
  type[header %in% KF_INTEGER_COLUMNS] <- "INTEGER"
  type[header %in% KF_NUMERIC_COLUMNS] <- "DOUBLE"
  name <- header
  hit <- header %in% names(KF_INHERITANCE_NAMES)
  name[hit] <- KF_INHERITANCE_NAMES[header[hit]]
  data.frame(file = header, name = name, type = type, stringsAsFactors = FALSE)
}

kf_sql_string <- function(x) paste0("'", gsub("'", "''", x), "'")
kf_sql_name <- function(x) paste0('"', gsub('"', '""', x), '"')


# ==== 2. Extracting a zipped file ====

# kf_zip_entry: the name and the size of the .csv inside a zip, read with
# unzip -l (Info-ZIP reads the Zip64 sizes of files above 4 GB correctly).
kf_zip_entry <- function(zipFile) {
  if (nzchar(Sys.which("unzip"))) {
    out <- system2("unzip", c("-l", shQuote(zipFile)), stdout = TRUE, stderr = TRUE)
    line <- grep("\\.csv\\s*$", out, value = TRUE, ignore.case = TRUE)
    if (length(line) == 1) {
      parts <- strsplit(trimws(line), "\\s+")[[1]]
      return(list(name = basename(paste(parts[-(1:3)], collapse = " ")),
                  size = as.numeric(parts[1])))
    }
  }
  inside <- utils::unzip(zipFile, list = TRUE)
  inside <- inside[grepl("\\.csv$", inside$Name, ignore.case = TRUE), ]
  if (nrow(inside) != 1) stop("the zip file should contain one .csv file: ", zipFile)
  list(name = basename(inside$Name), size = NA_real_)
}

# kf_unzip_csv: extract the .csv of a zip into tmpDir and return its path.
# The size of the file extracted is compared with the size the zip gives, so
# that a file cut short is not converted.
kf_unzip_csv <- function(zipFile, tmpDir, verbose = TRUE) {
  dir.create(tmpDir, showWarnings = FALSE, recursive = TRUE)
  entry <- kf_zip_entry(zipFile)
  csv <- file.path(tmpDir, entry$name)
  if (file.exists(csv)) unlink(csv)
  if (verbose) cat("  unzipping", basename(zipFile), "...\n")
  ok <- FALSE
  if (nzchar(Sys.which("unzip"))) {
    status <- system2("unzip", c("-o", "-j", "-qq", shQuote(zipFile), "-d", shQuote(tmpDir)))
    ok <- identical(as.integer(status), 0L) && file.exists(csv)
  }
  if (!ok && Sys.info()[["sysname"]] == "Darwin" && nzchar(Sys.which("ditto"))) {
    status <- system2("ditto", c("-x", "-k", shQuote(zipFile), shQuote(tmpDir)))
    ok <- identical(as.integer(status), 0L) && file.exists(csv)
  }
  if (!ok && .Platform$OS.type == "windows" && nzchar(Sys.which("tar"))) {
    status <- system2("tar", c("-xf", shQuote(zipFile), "-C", shQuote(tmpDir)))
    ok <- identical(as.integer(status), 0L) && file.exists(csv)
  }
  if (!ok) stop("could not extract ", zipFile)
  if (!is.na(entry$size) && file.size(csv) != entry$size) {
    unlink(csv)
    stop("the file extracted from ", zipFile, " has ", file.size(csv),
         " bytes instead of ", entry$size)
  }
  csv
}


# ==== 3. Converting a run ====

# kf_csv_to_parquet: one genealogy file (.csv) to one Parquet file, with the
# column run added. DuckDB reads the file in pieces and spills to tmpDir when
# it needs more memory than memoryLimit, so the file never has to fit in
# memory. The Parquet file is written under a temporary name and renamed at
# the end, so that a conversion that stops leaves no half file behind.
kf_csv_to_parquet <- function(csv, parquetFile, run, tmpDir = tempdir(),
                              memoryLimit = "8GB", threads = NULL) {
  header <- names(data.table::fread(csv, nrows = 0, sep = ","))
  cols <- kf_parquet_columns(header)
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DBI::dbExecute(con, paste0("SET memory_limit = ", kf_sql_string(memoryLimit)))
  DBI::dbExecute(con, paste0("SET temp_directory = ", kf_sql_string(tmpDir)))
  DBI::dbExecute(con, "SET preserve_insertion_order = false")
  if (!is.null(threads)) DBI::dbExecute(con, paste0("SET threads = ", threads))
  columnsSpec <- paste0("{", paste(kf_sql_string(cols$file), ":", kf_sql_string(cols$type),
                                   collapse = ", "), "}")
  select <- paste(kf_sql_name(cols$file), "AS", kf_sql_name(cols$name), collapse = ", ")
  tmpFile <- paste0(parquetFile, ".tmp")
  sql <- paste0(
    "COPY (SELECT ", kf_sql_string(run), " AS run, ", select,
    " FROM read_csv(", kf_sql_string(normalizePath(csv)),
    ", header = true, delim = ',', quote = '\"', auto_detect = false, columns = ", columnsSpec,
    ")) TO ", kf_sql_string(tmpFile),
    " (FORMAT PARQUET, COMPRESSION ZSTD, ROW_GROUP_SIZE 1000000)")
  DBI::dbExecute(con, sql)
  if (file.exists(parquetFile)) unlink(parquetFile)
  file.rename(tmpFile, parquetFile)
  invisible(parquetFile)
}

# kf_runs_to_parquet: every run of kf_find_runs to parquetDir/<run>.parquet.
# A run already converted is skipped unless overwrite = TRUE, so that the
# conversion can be stopped and started again. A run that fails is reported
# and the others go on. Returns one row per run: done, skipped or failed.
kf_runs_to_parquet <- function(runs, parquetDir, tmpDir = file.path(tempdir(), "kinfert"),
                               overwrite = FALSE, memoryLimit = "8GB", threads = NULL,
                               verbose = TRUE) {
  dir.create(parquetDir, showWarnings = FALSE, recursive = TRUE)
  dir.create(tmpDir, showWarnings = FALSE, recursive = TRUE)
  status <- data.frame(run = runs$run, result = "", seconds = NA_real_,
                       sizeMB = NA_real_, message = "", stringsAsFactors = FALSE)
  for (i in seq_len(nrow(runs))) {
    target <- file.path(parquetDir, paste0(runs$run[i], ".parquet"))
    if (file.exists(target) && !overwrite) {
      status$result[i] <- "skipped (already converted)"
      next
    }
    if (verbose) cat(format(Sys.time(), "%H:%M:%S"), runs$run[i], "\n")
    t0 <- Sys.time()
    msg <- tryCatch({
      csv <- runs$file[i]
      if (isTRUE(runs$zipped[i])) {
        csv <- kf_unzip_csv(runs$file[i], file.path(tmpDir, runs$run[i]), verbose)
      }
      if (verbose) cat("  converting to", basename(target), "...\n")
      kf_csv_to_parquet(csv, target, runs$run[i], tmpDir, memoryLimit, threads)
      ""
    }, error = function(e) conditionMessage(e))
    # the extracted file is deleted whether the conversion worked or not
    if (isTRUE(runs$zipped[i])) unlink(file.path(tmpDir, runs$run[i]), recursive = TRUE)
    status$seconds[i] <- round(as.numeric(difftime(Sys.time(), t0, units = "secs")))
    if (msg == "") {
      status$result[i] <- "done"
      status$sizeMB[i] <- round(file.size(target) / 1e6)
      if (verbose) cat("  done in", status$seconds[i], "s,", status$sizeMB[i], "MB\n")
    } else {
      status$result[i] <- "failed"
      status$message[i] <- msg
      if (verbose) cat("  FAILED:", msg, "\n")
    }
  }
  status
}


# ==== 4. The big table ====

# kf_connect: a DuckDB connection with the views kin and egos over every
# Parquet file of parquetDir (or of several folders). memoryLimit and tmpDir
# as for the conversion: a query that needs more memory spills to tmpDir.
kf_connect <- function(parquetDir, memoryLimit = "8GB", tmpDir = file.path(tempdir(), "kinfert"),
                       threads = NULL) {
  files <- unlist(lapply(parquetDir, list.files, pattern = "\\.parquet$", full.names = TRUE))
  if (length(files) == 0) stop("no Parquet file in ", paste(parquetDir, collapse = ", "))
  dir.create(tmpDir, showWarnings = FALSE, recursive = TRUE)
  con <- DBI::dbConnect(duckdb::duckdb())
  DBI::dbExecute(con, paste0("SET memory_limit = ", kf_sql_string(memoryLimit)))
  DBI::dbExecute(con, paste0("SET temp_directory = ", kf_sql_string(tmpDir)))
  if (!is.null(threads)) DBI::dbExecute(con, paste0("SET threads = ", threads))
  fileList <- paste0("[", paste(kf_sql_string(normalizePath(files)), collapse = ", "), "]")
  DBI::dbExecute(con, paste0("CREATE VIEW kin AS SELECT * FROM read_parquet(", fileList,
                             ", union_by_name = true)"))
  DBI::dbExecute(con, "CREATE VIEW egos AS SELECT *, yBirth AS cohort FROM kin WHERE kinType = 'ego'")
  con
}

# kf_query: DBI::dbGetQuery returning a data.table.
kf_query <- function(con, sql) data.table::as.data.table(DBI::dbGetQuery(con, sql))

# kf_runs_in: the runs of the big table.
kf_runs_in <- function(con) {
  kf_query(con, "SELECT DISTINCT run FROM kin ORDER BY run")$run
}
# <<< Claude 2026-11-24 end
