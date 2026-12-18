

get_dataset <- function(record_id = "latest", ...) {
  key <- paste0("ds_", record_id)
  ds <- .traits_env[[key]]
  if (is.null(ds)) {
    dir <- download_traits(record_id, ...)
    files <- list.files(dir, pattern = "parquet$",
                        recursive = TRUE, full.names = TRUE)
    if (length(files) == 0) stop("No parquet files found in ", dir)
    ds <- arrow::open_dataset(files)
    .traits_env[[key]] <- ds
  }
  ds
}

get_trait_names <- function(record_id = "latest") {
        key <- paste0("names_", record_id)
        nm <- .traits_env[[key]]
        if (is.null(nm)) {
                dir <- download_traits(record_id)
                f <- list.files(dir,
                        pattern = "trait_names\\.txt$",
                        recursive = TRUE, full.names = TRUE
                )
                if (length(f) == 0) stop("trait_names.txt not found in ", dir)
                nm <- readLines(f[1])
                .traits_env[[key]] <- nm
        }
        nm
}

get_measurement_variance <-
function(record_id = "latest") {
        key <- paste0("measurement_variance_", record_id)
        measurement_variance <- .traits_env[[key]]
        if (is.null(measurement_variance)) {
                dir <- download_traits(record_id)
                f <- list.files(dir,
                        pattern = "trait_measurement_variance\\.txt$",
                        recursive = TRUE, full.names = TRUE
                )
                if (length(f) == 0) stop("trait_measurement_variance.txt not found in ", dir)
                measurement_variance <- as.numeric(readLines(f[1]))
                .traits_env[[key]] <- measurement_variance
        }
        measurement_variance
}

#' @title Get predicted traits and covariances
#'
#' @description Extract values and predictive covariance from trait imputation
#'   for fishes, as stage-3 of the fish-trait-network
#'
#' @inheritParams download_traits
#'
#' @param taxon "Genus species" (with space between) to extract traits
#'
#' @importFrom dplyr filter collect
#' @importFrom arrow open_dataset
#' @importFrom jsonlite fromJSON
#' @importFrom tools R_user_dir
#' @importFrom utils askYesNo download.file unzip
#' @importFrom stats plogis weighted.mean
#' @importFrom mvtnorm rmvnorm
#' @importFrom graphics hist
#' @importFrom checkmate assertDataFrame assertNames
#'
#' @examplesIf interactive()
#' # Get traits for selected species
#' download_traits()
#' traits = get_traits(c("Gadus morhua", "Gadus chalcogrammus"))
#'
#' @export
get_traits <-
function( taxon,
          record_id = "latest") {

        do_one = function(taxon_name) {
                ds <- get_dataset(record_id)

                res <- ds |>
                        dplyr::filter(taxon == !!taxon_name) |>
                        dplyr::collect()
                nm <- get_trait_names(record_id)

                if (nrow(res) == 0) stop("Taxon not found: ", taxon_name)

                est <- res$mu[[1]]
                names(est) <- nm
                p <- length(est)

                # cov = matrix( res$Vlt_vz[[1]], p, p)
                lt <- lower.tri(diag(p), diag = TRUE)
                S <- matrix(0, p, p)
                S[lt] <- res$Vlt_vz[[1]]
                cov <- S + t(S) - diag(diag(S))
                dimnames(cov) <- list(nm, nm)
                list(est = est, cov = cov)
        }
        all = lapply(taxon, do_one)
        est = sapply(all, \(x)x$est)
        cov = sapply(all, \(x)x$cov)
        cov = array(cov, dim = c(nrow(est), nrow(est), ncol(est)))
        dimnames(est) = list(names(all[[1]]$est), taxon)
        dimnames(cov) = list(names(all[[1]]$est), names(all[[1]]$est), taxon)
        out = list(est = est, cov = cov)
        class(out) = "get_traits"
        return(out)
}

#' @title Plot predicted traits and covariances
#'
#' @description Plot extracted traits
#'
#' @param x output from \code{\link{get_traits}}
#' @param variables which traits to plot
#' @param y not used
#' @param ... arguments passed to \code{plot.predict_phylosem}
#'
#' @examplesIf interactive()
#' # Get traits for selected species
#' download_traits()
#' traits = get_traits( c("Gadus morhua", "Gadus chalcogrammus") )
#'
#' # Plot single traits
#' plot( traits, variables = "phi" )
#'
#' # Plot pair of traits
#' plot( traits, variables = c("log(natural_mortality)", "log(growth_coefficient)") )
#' @export
plot.get_traits =
function( x,
          variables,
          y,
          ... ){

  if( !requireNamespace("phylosem", quietly = TRUE) ){
    stop("Please install phylosem to use this function")
  }
  class(x) = "predict_phylosem"
  plot(x, variables = variables, ...)

}

#' @title update predictions given new data
#'
#' @description
#' See \code{phylosem:::update.phylosem} for details
#'
#' @param object output from \link{get_traits} for a single taxon
#' @param newdata data frame of new data with same columns as original \code{data}
#' @param fraction_measurement_variance What fraction of the measurement error variance
#'        is due to uncertainty in \code{newdata} vs. variation among stocks.
#'        \code{fraction_measurement_variance = 1} weights newdata equally to the original
#'        data using when estimating traits across species, whereas \code{fraction_measurement_variance = 0}
#'        specifies that newdata are known exactly.
#' @param tol tolerance used internally for calculations involving
#'   \code{family = fixed()}.  Any small value should give essentially identical results
#' @param ... Not used
#'
#' @examples
#' # Download predictive distribution
#' traits = get_traits( "Micromesistius poutassou" )
#'
#' # Hypothetical data-frame of new measurements
#' newdata = matrix(NA * traits$est[,1], nrow = 1)
#' newdata = setNames(
#'   data.frame(newdata),
#'   names(traits$est[,1])
#' )
#' newdata['log(age_max)'] = log(18)   # local records of individuals 18 years old
#'
#' # Run update
#' # assuming 90% of measurement error is within-stock variation
#' updated_traits = update(
#'   traits,
#'   newdata = newdata,
#'   fraction_measurement_variance = 0.1
#' )
#' cbind(
#'   original = traits$est,
#'   updated = updated_traits$est
#' )
#' @method update get_traits
#' @export
update.get_traits <-
function( object,
          newdata,
          fraction_measurement_variance = 1,
          tol = sqrt(.Machine$double.eps),
          ... ){

  # Drop rows with no data
  newdata = newdata[ rowSums(!is.na(newdata))>0, , drop = FALSE ]
  measurement_variance = get_measurement_variance()

  # Check for input errors
  assertDataFrame(newdata)
  assertNames( names(newdata), identical.to = names(object$est) )
  if(ncol(object$est)>1) stop("only update traits for a single taxon at a time")

  # Prior mean given model
  mu_j = object$est[,1]
  # Prior variance given model
  V_jj = object$cov[,,1]
  # Measurement variance given model
  I_jj = diag(length(mu_j))
  S_jj = diag( tol + fraction_measurement_variance * measurement_variance )

  # Start cumulative sum of prediction and precision
  Qpost = solve(V_jj)
  mupost = Qpost %*% mu_j
  # Loop through rows of data
  for(zi in seq_len(nrow(newdata))){
    y_j = as.numeric(newdata[zi,])
    include_j = which(!is.na(y_j))
    # Projection from data to available data
    Pz = I_jj[include_j,,drop=FALSE]
    # Precision for available data
    Qz = t(Pz) %*% solve(Pz %*% S_jj %*% t(Pz)) %*% Pz
    # Cumulative sum of precision
    Qpost = Qpost + Qz
    # Cumulative sum of weighted predictions
    mupost = mupost + Qz %*% ifelse( is.na(y_j), 0, y_j )
  }
  # Denominator for weighted sum of predictions
  mupost = solve(Qpost) %*% mupost

  # Back correct for tolerance
  Vpost = solve(Qpost)
  Vpost = ifelse( Vpost < tol, 0, Vpost )

  out = list(
    est = mupost[,1],
    cov = Vpost
  )
  return(out)
}

