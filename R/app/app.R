# >>> Claude 2026-11-20 start  new file
# app.R
#
# KinFert inheritance explorer: a Shiny app on top of the scripts of the
# folder above (kinfert_read.R, kinfert_inheritance.R, kinfert_validate.R,
# kinfert_cohorts.R).
#
# Start it from R or RStudio:
#   shiny::runApp("path/to/KINFERT/R/app")
# or open this file in RStudio and press "Run App".
#
# It needs shiny, ggplot2 and data.table; DT is used for the tables when it
# is installed.
#
# Two kinds of data can be opened:
#   - one run: the individual kinship file of one run (.csv or .csv.zip);
#   - many runs: a folder of runs processed by kf_process_runs (one .rds per
#     run), for the series by birth cohort.

library(shiny)
library(ggplot2)
library(data.table)

appDir <- getwd()
scriptsDir <- if (file.exists(file.path(appDir, "..", "kinfert_read.R"))) {
  file.path(appDir, "..")
} else {
  appDir
}
for (f in c("kinfert_read.R", "kinfert_inheritance.R", "kinfert_validate.R",
            "kinfert_cohorts.R")) {
  source(file.path(scriptsDir, f), local = FALSE)
}

hasDT <- requireNamespace("DT", quietly = TRUE)
options(shiny.maxRequestSize = 4 * 1024^3)     # uploads up to 4 GB


# ==== 1. Helpers ====

# a table output, with DT when it is installed
tableOut <- function(id) if (hasDT) DT::DTOutput(id) else tableOutput(id)
renderTab <- function(expr, env = parent.frame(), quoted = FALSE) {
  if (!quoted) expr <- substitute(expr)
  raw <- shiny::exprToFunction(expr, env, quoted = TRUE)
  fun <- function() {
    x <- as.data.frame(raw())
    for (v in names(x)) if (is.double(x[[v]])) x[[v]] <- round(x[[v]], 4)
    x
  }
  if (hasDT) {
    DT::renderDT(DT::datatable(fun(), rownames = FALSE,
                               options = list(pageLength = 15, scrollX = TRUE)))
  } else {
    renderTable(fun())
  }
}

# The tables of one run, from the rows of its file (the same tables
# kf_process_run saves).
tablesOfRun <- function(kin, run) {
  t <- kf_run_tables(copy(kin))
  for (n in names(t)) if (!is.null(t[[n]])) t[[n]][, run := run]
  t
}

# The grouping variable chosen by the user, as a column "group".
addGroup <- function(dt, by) {
  dt <- copy(dt)
  dt[, group := switch(by,
                       none = "all",
                       cohort = as.numeric(cohort),
                       sex = as.character(sex),
                       run = as.character(run))]
  dt
}

branchColours <- c(childrenTree = "#1b9e77", ascendants = "#d95f02",
                   partner = "#7570b3", siblingsTree = "#e7298a",
                   auntUncleTree = "#66a61e", collateralsDegree4 = "#e6ab02",
                   none = "#666666", mixed = "#a6761d")


# ==== 2. User interface ====

ui <- navbarPage(
  "KinFert inheritance",
  id = "tabs",

  # --- Data ---
  tabPanel("Data",
    sidebarLayout(
      sidebarPanel(
        radioButtons("mode", "Open",
                     c("One run (individual kinship file)" = "file",
                       "Many runs (folder processed by kf_process_runs)" = "folder")),
        conditionalPanel("input.mode == 'file'",
          textInput("filePath", "Path of the file (.csv or .csv.zip)", ""),
          fileInput("fileUpload", "... or choose it", accept = c(".csv", ".zip")),
          helpText("Choosing a file copies it first: for a large file, typing",
                   "the path is faster.")
        ),
        conditionalPanel("input.mode == 'folder'",
          textInput("folderPath", "Folder of the processed runs (.rds)", ""),
          helpText("Made with kf_process_runs(files, outDir).")
        ),
        actionButton("load", "Open", class = "btn-primary"),
        hr(),
        selectInput("rules", "Rules of succession of the runs",
                    c("Spain", "Catalonia"))
      ),
      mainPanel(
        h4("What is open"),
        verbatimTextOutput("dataInfo"),
        h4("Checks of the file against itself"),
        tableOutput("checks")
      )
    )
  ),

  # --- Heirs ---
  tabPanel("Ego's heirs",
    sidebarLayout(
      sidebarPanel(width = 3,
        selectInput("hBy", "Compare by", c("cohort", "sex", "run", "none")),
        checkboxGroupInput("hSex", "Sex of ego", c("F", "M"), c("F", "M")),
        uiOutput("hCohortUI"),
        selectInput("hPlot", "Show",
                    c("Branch that takes the estate" = "branch",
                      "Closest kin type among the heirs" = "kinHeir",
                      "Mean number of heirs" = "nHeirs",
                      "Egos without heir" = "noHeir",
                      "Distribution of the number of heirs" = "distHeirs",
                      "Mean degree of the heirs" = "degree",
                      "Share of the estate by kin type of the heir" = "shareKin",
                      "Age of the heirs at ego's death" = "ageHeir"))
      ),
      mainPanel(width = 9,
        plotOutput("hPlotOut", height = "480px"),
        h4("Numbers behind the plot"),
        tableOut("hTable")
      )
    )
  ),

  # --- Decedents ---
  tabPanel("Ego's decedents",
    sidebarLayout(
      sidebarPanel(width = 3,
        selectInput("dBy", "Compare by", c("cohort", "sex", "run", "none")),
        checkboxGroupInput("dSex", "Sex of ego", c("F", "M"), c("F", "M")),
        uiOutput("dCohortUI"),
        selectInput("dPlot", "Show",
                    c("Mean number of inheritances" = "nDec",
                      "Mean of the shares received (whole estates)" = "sumShares",
                      "Inheritances by kin type of the decedent" = "kinDec",
                      "Shares received by kin type of the decedent" = "shareKin",
                      "Ego's age at inheritance" = "ageInh",
                      "Inheritances per ego by ego's age" = "ageProfile",
                      "Egos who inherit nothing" = "noDec"))
      ),
      mainPanel(width = 9,
        plotOutput("dPlotOut", height = "480px"),
        h4("Numbers behind the plot"),
        tableOut("dTable")
      )
    )
  ),

  # --- One family ---
  tabPanel("One family",
    sidebarLayout(
      sidebarPanel(width = 3,
        uiOutput("famRunUI"),
        numericInput("famNo", "Family (ego) number", 1, min = 1, step = 1),
        actionButton("famPrev", "Previous"),
        actionButton("famNext", "Next"),
        hr(),
        checkboxInput("famInherOnly", "Only the heirs and the decedents", FALSE),
        helpText("For many runs, the family is read from the run's file,",
                 "which must still be where it was processed.")
      ),
      mainPanel(width = 9,
        verbatimTextOutput("famSummary"),
        h4("Ego's heirs"),
        tableOutput("famHeirs"),
        h4("Ego's decedents"),
        tableOutput("famDecs"),
        h4("The relatives"),
        tableOut("famKin")
      )
    )
  ),

  # --- Validation ---
  tabPanel("Validation",
    sidebarLayout(
      sidebarPanel(width = 3,
        helpText("The rules of succession are applied again, in R, to the",
                 "network written in the file, and the heirs, decedents and",
                 "shares are compared with those KinFert wrote",
                 "(kinfert_validate.R)."),
        uiOutput("valRunUI"),
        numericInput("valN", "Families to check (0: all)", 300, min = 0, step = 100),
        actionButton("valGo", "Check", class = "btn-primary")
      ),
      mainPanel(width = 9,
        h4("Summary"),
        tableOutput("valSummary"),
        h4("Heirs that differ"),
        tableOut("valHeirs"),
        h4("Decedents that differ"),
        tableOut("valDecs"),
        h4("Decedents that cannot be checked from the file"),
        tableOutput("valUnsure")
      )
    )
  )
)


# ==== 3. Server ====

server <- function(input, output, session) {

  data <- reactiveVal(NULL)

  # --- opening the data ---
  observeEvent(input$load, {
    withProgress(message = "Reading", value = 0.2, {
      res <- tryCatch({
        if (input$mode == "file") {
          path <- trimws(input$filePath)
          name <- NULL
          if (path == "" && !is.null(input$fileUpload)) {
            path <- input$fileUpload$datapath
            name <- input$fileUpload$name
          }
          if (path == "") stop("give the path of a file, or choose one")
          path <- path.expand(path)
          if (is.null(name)) name <- basename(path)
          run <- sub("_EgoGenealogy\\.csv(\\.zip)?$", "", name)
          kin <- kf_read(path, verbose = FALSE)
          incProgress(0.5, message = "Computing")
          t <- tablesOfRun(kin, run)
          list(mode = "file", runs = run, files = setNames(path, run),
               kin = kin, format = attr(kin, "kf_format"),
               egos = t$egos, heirs = t$heirs, decedents = t$decedents,
               kinCounts = t$kinCounts,
               checks = kf_check_inheritance(kin))
        } else {
          dir <- path.expand(trimws(input$folderPath))
          if (!dir.exists(dir)) stop("folder not found: ", dir)
          rds <- list.files(dir, pattern = "\\.rds$", full.names = TRUE)
          if (length(rds) == 0) stop("no .rds file in ", dir)
          info <- lapply(rds, function(f) readRDS(f)$info)
          runs <- vapply(info, `[[`, "", "run")
          files <- setNames(vapply(info, `[[`, "", "file"), runs)
          incProgress(0.3)
          bind <- function(t) tryCatch(kf_bind_runs(dir, t), error = function(e) NULL)
          list(mode = "folder", runs = runs, files = files, kin = NULL,
               format = paste(unique(vapply(info, `[[`, "", "format")), collapse = ", "),
               egos = bind("egos"), heirs = bind("heirs"),
               decedents = bind("decedents"), kinCounts = bind("kinCounts"),
               checks = kf_runs_checks(dir))
        }
      }, error = function(e) {
        showNotification(conditionMessage(e), type = "error", duration = 10)
        NULL
      })
      if (!is.null(res)) data(res)
    })
  })

  output$dataInfo <- renderText({
    d <- data()
    if (is.null(d)) return("Nothing open yet.")
    cohorts <- range(d$egos$cohort, na.rm = TRUE)
    paste0(
      "Runs: ", length(d$runs), " (", paste(head(d$runs, 8), collapse = ", "),
      if (length(d$runs) > 8) ", ..." else "", ")\n",
      "Egos: ", format(nrow(d$egos), big.mark = ","), "\n",
      "Birth cohorts of ego: ", cohorts[1], " to ", cohorts[2], "\n",
      "Format of the inheritance columns: ", d$format, "\n",
      "Heirs: ", if (is.null(d$heirs)) "none in the file" else format(nrow(d$heirs), big.mark = ","), "\n",
      "Decedents: ", if (is.null(d$decedents)) "none in the file" else format(nrow(d$decedents), big.mark = ","), "\n",
      if (d$mode == "file") paste0("Relatives (rows): ", format(nrow(d$kin), big.mark = ","), "\n") else ""
    )
  })
  output$checks <- renderTable({
    d <- data()
    req(d)
    d$checks
  })

  # --- cohort filters ---
  cohortSlider <- function(id) {
    renderUI({
      d <- data()
      req(d)
      r <- range(d$egos$cohort, na.rm = TRUE)
      if (r[1] == r[2]) return(helpText("Birth cohort of ego:", r[1]))
      sliderInput(id, "Birth cohorts of ego", r[1], r[2], r, step = 1, sep = "")
    })
  }
  output$hCohortUI <- cohortSlider("hCohort")
  output$dCohortUI <- cohortSlider("dCohort")

  filtered <- function(tab, sexes, cohorts) {
    d <- data()
    req(d, d[[tab]])
    x <- d[[tab]]
    egos <- d$egos[sex %in% sexes]
    if (!is.null(cohorts)) egos <- egos[cohort >= cohorts[1] & cohort <= cohorts[2]]
    if (tab == "egos") return(egos)
    key <- egos[, .(run, Family, cohort, sex)]
    x <- copy(x)
    drop <- intersect(c("cohort", "sex"), names(x))
    if (length(drop) > 0) x[, (drop) := NULL]
    key[x, on = .(run, Family), nomatch = 0]
  }

  # --- heirs ---
  heirsResult <- reactive({
    d <- data()
    req(d, d$heirs)
    by <- input$hBy
    egos <- addGroup(filtered("egos", input$hSex, input$hCohort), by)
    heirs <- addGroup(filtered("heirs", input$hSex, input$hCohort), by)
    num <- by %in% c("cohort")
    xlab <- switch(by, cohort = "Birth cohort of ego", sex = "Sex of ego",
                   run = "Run", none = "")
    pt <- switch(input$hPlot,
      branch = {
        tab <- egos[, .N, by = .(group, branch)][, p := N / sum(N), by = group]
        g <- ggplot(tab, aes(group, p, fill = branch)) +
          geom_col(width = if (num) 1 else 0.7) +
          scale_fill_manual(values = branchColours) +
          labs(x = xlab, y = "Share of egos", fill = "Branch")
        list(g, tab)
      },
      kinHeir = {
        tab <- egos[, .N, by = .(group, kinHeir)][, p := N / sum(N), by = group]
        g <- ggplot(tab, aes(group, p, fill = kinHeir)) +
          geom_col(width = if (num) 1 else 0.7) +
          labs(x = xlab, y = "Share of egos", fill = "Closest heir")
        list(g, tab)
      },
      nHeirs = {
        tab <- egos[, .(egos = .N, meanHeirs = mean(nHeirs),
                        meanPotentialHeirs = if ("potentialHeirs" %in% names(egos))
                          mean(potentialHeirs) else NA_real_), by = group]
        long <- melt(tab, id.vars = c("group", "egos"))
        g <- ggplot(long, aes(group, value, colour = variable, group = variable)) +
          geom_line() + geom_point() +
          labs(x = xlab, y = "Mean per ego", colour = "")
        list(g, tab)
      },
      noHeir = {
        tab <- egos[, .(egos = .N, noHeir = mean(nHeirs == 0)), by = group]
        g <- ggplot(tab, aes(group, noHeir, group = 1)) + geom_line() + geom_point() +
          labs(x = xlab, y = "Share of egos without heir")
        list(g, tab)
      },
      distHeirs = {
        tab <- egos[, .N, by = .(group, nHeirs)][, p := N / sum(N), by = group]
        g <- ggplot(tab[nHeirs <= 15], aes(nHeirs, p, colour = group, group = group)) +
          geom_line() + geom_point() +
          labs(x = "Number of heirs", y = "Share of egos", colour = xlab)
        list(g, tab[order(group, nHeirs)])
      },
      degree = {
        tab <- egos[nHeirs > 0, .(egos = .N, meanDegree = mean(meanDegree),
                                  maxDegree = mean(maxDegree)), by = group]
        long <- melt(tab, id.vars = c("group", "egos"))
        g <- ggplot(long, aes(group, value, colour = variable, group = variable)) +
          geom_line() + geom_point() +
          labs(x = xlab, y = "Civil degree (partner 0)", colour = "")
        list(g, tab)
      },
      shareKin = {
        nEgos <- egos[, .(egos = .N), by = group]
        tab <- heirs[, .(share = sum(share)), by = .(group, kinType)]
        tab <- nEgos[tab, on = "group"][, share := share / egos]
        g <- ggplot(tab, aes(group, share, fill = kinType)) +
          geom_col(width = if (num) 1 else 0.7) +
          labs(x = xlab, y = "Share of all estates", fill = "Kin type of the heir")
        list(g, tab)
      },
      ageHeir = {
        req("ageHeirAtEgoDeath" %in% names(heirs))
        g <- ggplot(heirs, aes(ageHeirAtEgoDeath, colour = kinType)) +
          geom_density() +
          labs(x = "Age of the heir at ego's death", y = "Density",
               colour = "Kin type of the heir")
        if (by != "none") g <- g + facet_wrap(~group)
        tab <- heirs[, .(heirs = .N, meanAge = mean(ageHeirAtEgoDeath),
                         medianAge = median(ageHeirAtEgoDeath)), by = .(group, kinType)]
        list(g, tab[order(group, -heirs)])
      }
    )
    pt
  })
  output$hPlotOut <- renderPlot(heirsResult()[[1]] + theme_minimal(base_size = 14))
  output$hTable <- renderTab(heirsResult()[[2]])

  # --- decedents ---
  decsResult <- reactive({
    d <- data()
    req(d, d$decedents)
    by <- input$dBy
    egos <- addGroup(filtered("egos", input$dSex, input$dCohort), by)
    decs <- addGroup(filtered("decedents", input$dSex, input$dCohort), by)
    num <- by %in% c("cohort")
    xlab <- switch(by, cohort = "Birth cohort of ego", sex = "Sex of ego",
                   run = "Run", none = "")
    nEgos <- egos[, .(egos = .N), by = group]
    switch(input$dPlot,
      nDec = {
        tab <- egos[, .(egos = .N, meanInheritances = mean(nDecedents),
                        meanPotentialDecedents = if ("potentialDecedents" %in% names(egos))
                          mean(potentialDecedents) else NA_real_), by = group]
        long <- melt(tab, id.vars = c("group", "egos"))
        g <- ggplot(long, aes(group, value, colour = variable, group = variable)) +
          geom_line() + geom_point() + labs(x = xlab, y = "Mean per ego", colour = "")
        list(g, tab)
      },
      sumShares = {
        tab <- egos[, .(egos = .N, meanShares = mean(sumShares),
                        medianShares = median(sumShares)), by = group]
        long <- melt(tab, id.vars = c("group", "egos"))
        g <- ggplot(long, aes(group, value, colour = variable, group = variable)) +
          geom_line() + geom_point() +
          labs(x = xlab, y = "Shares received per ego (whole estates)", colour = "")
        list(g, tab)
      },
      kinDec = {
        tab <- decs[, .N, by = .(group, kinType)]
        tab <- nEgos[tab, on = "group"][, perEgo := N / egos]
        g <- ggplot(tab, aes(group, perEgo, fill = kinType)) +
          geom_col(width = if (num) 1 else 0.7) +
          labs(x = xlab, y = "Inheritances per ego", fill = "Kin type of the decedent")
        list(g, tab)
      },
      shareKin = {
        tab <- decs[, .(share = sum(share)), by = .(group, kinType)]
        tab <- nEgos[tab, on = "group"][, perEgo := share / egos]
        g <- ggplot(tab, aes(group, perEgo, fill = kinType)) +
          geom_col(width = if (num) 1 else 0.7) +
          labs(x = xlab, y = "Shares received per ego (whole estates)",
               fill = "Kin type of the decedent")
        list(g, tab)
      },
      ageInh = {
        req("egoAgeAtInheritance" %in% names(decs))
        g <- ggplot(decs, aes(egoAgeAtInheritance, colour = line)) +
          geom_density() +
          labs(x = "Ego's age at inheritance", y = "Density", colour = "Decedent")
        if (by != "none") g <- g + facet_wrap(~group)
        tab <- decs[, .(inheritances = .N, meanAge = mean(egoAgeAtInheritance),
                        medianAge = median(egoAgeAtInheritance)), by = .(group, kinType)]
        list(g, tab[order(group, -inheritances)])
      },
      ageProfile = {
        req("egoAgeAtInheritance" %in% names(decs))
        decs[, age := floor(egoAgeAtInheritance)]
        tab <- decs[, .(inheritances = .N, shares = sum(share)), by = .(group, age)]
        tab <- nEgos[tab, on = "group"][, `:=`(perEgo = inheritances / egos,
                                               sharesPerEgo = shares / egos)]
        g <- ggplot(tab, aes(age, perEgo, colour = group)) + geom_line() +
          labs(x = "Ego's age", y = "Inheritances per ego born", colour = xlab)
        list(g, tab[order(group, age)])
      },
      noDec = {
        tab <- egos[, .(egos = .N, noInheritance = mean(nDecedents == 0)), by = group]
        g <- ggplot(tab, aes(group, noInheritance, group = 1)) + geom_line() + geom_point() +
          labs(x = xlab, y = "Share of egos who inherit nothing")
        list(g, tab)
      }
    )
  })
  output$dPlotOut <- renderPlot(decsResult()[[1]] + theme_minimal(base_size = 14))
  output$dTable <- renderTab(decsResult()[[2]])

  # --- one family ---
  output$famRunUI <- renderUI({
    d <- data()
    req(d)
    selectInput("famRun", "Run", d$runs)
  })
  observeEvent(input$famPrev, updateNumericInput(session, "famNo", value = max(1, input$famNo - 1)))
  observeEvent(input$famNext, updateNumericInput(session, "famNo", value = input$famNo + 1))

  family <- reactive({
    d <- data()
    req(d, input$famRun, input$famNo)
    f <- as.integer(input$famNo)
    kin <- if (d$mode == "file") {
      d$kin[Family == f]
    } else {
      file <- d$files[[input$famRun]]
      validate(need(file.exists(file), paste("the file of this run is not where it was:", file)))
      kf_read(file, families = f, verbose = FALSE)
    }
    validate(need(nrow(kin) > 0, "no such family"))
    kin <- copy(kin)
    if (all(c("yBirthFloat", "yDeathFloat") %in% names(kin))) kf_add_ego_dates(kin)
    list(kin = kin, run = input$famRun, f = f)
  })

  output$famSummary <- renderText({
    fam <- family()
    e <- fam$kin[kinType == "ego"]
    paste0("Run ", fam$run, ", family ", fam$f, ": ego ", e$id, " (", e$sex, "), born ",
           round(e$yBirthFloat, 2), ", died ", round(e$yDeathFloat, 2),
           " at ", round(e$yDeathFloat - e$yBirthFloat, 1), "; ",
           nrow(fam$kin) - 1, " relatives in the file.")
  })
  famHeirs <- reactive({
    fam <- family()
    if (!"idHeirs" %in% names(fam$kin)) return(NULL)
    h <- kf_heirs(fam$kin)
    if (nrow(h) == 0) return(data.table(heirs = "none: the estate goes to the State"))
    if ("ageHeirAtEgoDeath" %in% names(h)) h[, ageHeirAtEgoDeath := round(ageHeirAtEgoDeath, 1)]
    cols <- intersect(c("idHeir", "kinType", "share", "branch", "degree", "sexHeir",
                        "ageHeirAtEgoDeath"), names(h))
    h <- h[, ..cols]
    setnames(h, c("idHeir"), c("id"))
    h
  })
  famDecs <- reactive({
    fam <- family()
    if (!"idDecedents" %in% names(fam$kin)) return(NULL)
    d <- kf_decedents(fam$kin)
    if (nrow(d) == 0) return(data.table(decedents = "none: ego inherits nothing"))
    for (v in intersect(c("yDeathDecedent", "egoAgeAtInheritance", "ageDecedentAtDeath"), names(d))) {
      set(d, j = v, value = round(d[[v]], 2))
    }
    cols <- intersect(c("idDecedent", "kinType", "share", "line", "yDeathDecedent",
                        "egoAgeAtInheritance", "ageDecedentAtDeath"), names(d))
    d <- d[, ..cols]
    setnames(d, "idDecedent", "id")
    d
  })
  output$famHeirs <- renderTable(famHeirs(), digits = 3)
  output$famDecs <- renderTable(famDecs(), digits = 3)
  output$famKin <- renderTab({
    fam <- family()
    k <- fam$kin
    cols <- intersect(c("id", "kinType", "sex", "idFather", "idMother", "idPartners",
                        "yBirthFloat", "yDeathFloat", "causeEndUnion",
                        "aliveAtEgoDeath", "egoAliveAtKinDeath"), names(k))
    k <- k[, ..cols]
    h <- famHeirs()
    dd <- famDecs()
    k[, heirShare := if (!is.null(h) && "share" %in% names(h)) h$share[match(id, h$id)] else NA_real_]
    k[, inheritedShare := if (!is.null(dd) && "share" %in% names(dd)) dd$share[match(id, dd$id)] else NA_real_]
    if (input$famInherOnly) k <- k[!is.na(heirShare) | !is.na(inheritedShare) | kinType == "ego"]
    for (v in intersect(c("yBirthFloat", "yDeathFloat"), names(k))) set(k, j = v, value = round(k[[v]], 2))
    k
  })

  # --- validation ---
  output$valRunUI <- renderUI({
    d <- data()
    req(d)
    selectInput("valRun", "Run", d$runs)
  })
  validation <- eventReactive(input$valGo, {
    d <- data()
    req(d, input$valRun)
    withProgress(message = "Checking", value = 0.3, {
      kin <- if (d$mode == "file") {
        d$kin
      } else {
        file <- d$files[[input$valRun]]
        validate(need(file.exists(file), paste("the file of this run is not where it was:", file)))
        fams <- d$egos[run == input$valRun]$Family
        if (input$valN > 0) fams <- sample(fams, min(input$valN, length(fams)))
        kf_read(file, families = fams, verbose = FALSE)
      }
      fams <- unique(kin$Family)
      if (input$valN > 0 && length(fams) > input$valN) fams <- sample(fams, input$valN)
      tryCatch(kf_validate(kin, rules = input$rules, families = fams, verbose = FALSE),
               error = function(e) {
                 showNotification(conditionMessage(e), type = "error", duration = 10)
                 NULL
               })
    })
  })
  output$valSummary <- renderTable({ v <- validation(); req(v); v$summary })
  output$valHeirs <- renderTab({
    v <- validation(); req(v, v$heirs)
    v$heirs[!result %in% c("agree", "not checkable")]
  })
  output$valDecs <- renderTab({
    v <- validation(); req(v, v$decedents)
    v$decedents[!result %in% c("agree", "not checkable")]
  })
  output$valUnsure <- renderTable({
    v <- validation(); req(v, v$decedents)
    v$decedents[result == "not checkable", .N, by = .(kinType, stoppedAt = branchR)][order(-N)]
  })
}

shinyApp(ui, server)
# <<< Claude 2026-11-20 end
