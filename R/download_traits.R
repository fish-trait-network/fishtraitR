
# Necessary to declare here
.traits_env <- new.env(parent = emptyenv())

latest_record_id <- function(any_id = "23590966") {
        key <- paste0("latest_", any_id)
        id <- .traits_env[[key]]
        if (is.null(id)) {
                rec <- jsonlite::fromJSON(
                        paste0("https://zenodo.org/api/records/", any_id, "/versions/latest"))
                id <- as.character(rec$id)
                .traits_env[[key]] <- id
        }
        id
}


#' @title List available releases of trait predictions
#'
#' @description List all versions of the trait database on Zenodo
#'
#' @param any_id Zenodo ID of any version of the record
#'
#' @return data.frame with record_id, version, publication_date, doi
#'
#' @export
list_trait_versions <- function(any_id = "23590966") {
        old <- options(timeout = max(300, getOption("timeout")))
        on.exit(options(old), add = TRUE)
        hits <- jsonlite::fromJSON(
                paste0(
                        "https://zenodo.org/api/records/", any_id,
                        "/versions?size=25"
                )
        )$hits$hits
        data.frame(
                record_id = as.character(hits$id),
                version = hits$metadata$version,
                publication_date = hits$metadata$publication_date,
                doi = hits$doi,
                latest = hits$id == max(hits$id)
        )
}


cache_dir <- function() {
  getOption(
          "fishtraitR.cache_dir",
          tools::R_user_dir("ftn-distribution", "cache")
  )
}


#' @title Download a release of trait predictions
#'
#' @description Download a numbered release of predicted traits from Zenodo
#'
#' @param record_id Zenodo ID to access
#' @param force whether to force an update to cache
#' @param quiet whether to silence terminal output
#' @param cache `TRUE` keep the download in a persistent user cache, `FALSE` use
#'   a temporary folder, `NA` ask (interactive sessions only). Defaults to
#'   `getOption("fishtraitR.cache", NA)`.
#'
#' @details Set `options(fishtraitR.cache = TRUE)` to always keep downloads in a
#'   persistent cache (`FALSE`: always use a temporary folder) and skip the
#'   interactive prompt.
#'
#' @export
download_traits <-
function( record_id = "latest",
          force = FALSE,
         quiet = FALSE,
         cache = getOption("fishtraitR.cache", NA)) {

  if (identical(record_id, "latest")) record_id <- latest_record_id()
  key <- as.character(record_id)
  persistent <- file.path(cache_dir(), paste0("zenodo_", key))

  # 1. Reuse an existing copy (persistent first, then this session's tempdir)
  if (!force) {
    if (file.exists(file.path(persistent, ".complete"))) return(persistent)
    tmp <- .traits_env[[key]]
    if (!is.null(tmp) && file.exists(file.path(tmp, ".complete"))) return(tmp)
  }

  # 2. Decide where to store it: TRUE/FALSE via argument or option, otherwise ask
  if (is.na(cache)) {
    cache <- interactive() && isTRUE(utils::askYesNo(
      paste0("Cache the traits data in\n  ", persistent,
             "\nso it is not re-downloaded in future sessions?\n",
             "(No = use a temporary folder deleted when R closes)"),
      default = FALSE))
  }
  target <- if (isTRUE(cache)) persistent else tempfile("traits_")

  # 3. Look up the file on Zenodo
  rec <- jsonlite::fromJSON(paste0("https://zenodo.org/api/records/", key))
  files <- rec$files
  i <- grep("\\.zip$", files$key)[1]
  if (is.na(i)) i <- 1
  url <- files$links$self[i]

  # 4. Download and extract into a staging folder, then move into place
  old <- options(timeout = max(600, getOption("timeout")))
  on.exit(options(old), add = TRUE)

  dir.create(dirname(target), recursive = TRUE, showWarnings = FALSE)
  stage <- paste0(target, ".partial")
  unlink(stage, recursive = TRUE)
  dir.create(stage)
  zipfile <- tempfile(fileext = ".zip")
  on.exit(unlink(c(zipfile, stage), recursive = TRUE), add = TRUE)

  if (!quiet) message("Downloading traits from Zenodo record ", key, " ...")
  utils::download.file(url, zipfile, mode = "wb", quiet = quiet)
  utils::unzip(zipfile, exdir = stage)
  file.create(file.path(stage, ".complete"))   # written last

  unlink(target, recursive = TRUE)
  if (!file.rename(stage, target)) stop("Could not move download into ", target)

  if (!isTRUE(cache)) .traits_env[[key]] <- target
  if (!quiet) message("Traits stored in ", target)
  target
}

