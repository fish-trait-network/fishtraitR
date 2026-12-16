
#' @title Convert constant mortality to mortality-at-age
#'
#' @description
#' Comparative analysis often estimates a natural mortality rate that is constant
#' across ages.  However, other studies have estimated a decline in natural
#' mortality rate with animal length.
#'
#' @param K von Bertalanffy growth coefficient for length at age
#' @param M Constant natural mortality rate (per year)
#' @param t0 Implied age with zero length
#' @param a_ref cumulative survival proportion at which age-varying
#'        and constant mortality are likely to be equal
#' @param logL_slope assumed rate of change in log-natural mortality rate
#'        with a change in log-individual length.
#'        Gislason et al. 2010 (\doi{10.1111/j.1467-2979.2009.00350.x})
#'        estimates a slope of -1.61 so that is the default here.
#' @param ages ... TODO: describe
#'
#' @examplesIf interactive()
#' # Get traits for selected species
#' download_traits()
#' traits = get_traits( "Micromesistius poutassou" )
#'
#' # Extract growth rate
#' a_ref = seq(
#'   from = exp(traits$est['log(age_maturity)',1]),
#'   to = exp(traits$est['log(age_max)',1]),
#'   length = 10
#' )
#' convert_M(
#'   K = exp(traits$est['log(growth_coefficient)',1]),
#'   M = exp(traits$est['log(natural_mortality)',1]),
#'   a_ref = a_ref,
#'   ages = 1:20
#' )
#'
#' # Sample from predictive distribution
#' traits_i = mvtnorm::rmvnorm(
#'   n = 250,
#'   mean = traits$est[,1],
#'   sigma = traits$cov[,,1]
#' )
#'
#' # Calculate and plot
#' pred_az = mapply(
#'   FUN = convert_M,
#'   K = exp(traits_i[,'log(growth_coefficient)']),
#'   M = exp(traits_i[,'log(natural_mortality)']),
#'   MoreArgs = list(
#'     a_ref = a_ref,
#'     ages = 1:20
#'   )
#' )
#'
#' if (requireNamespace("ggplot2", quietly = TRUE)) {
#'   library(ggplot2)
#'   q <- t(apply(pred_az, 1, quantile,
#'                probs = c(0.025, 0.25, 0.5, 0.75, 0.975),
#'                na.rm = TRUE))
#'   colnames(q) <- c("lo95", "lo50", "med", "hi50", "hi95")
#'   df <- data.frame(
#'     a = as.numeric(rownames(pred_az)),
#'     q
#'   )
#'
#'   ggplot(df, aes(x = a)) +
#'     geom_ribbon(aes(ymin = lo95, ymax = hi95), alpha = 0.2) +
#'     geom_ribbon(aes(ymin = lo50, ymax = hi50), alpha = 0.4) +
#'     geom_line(aes(y = med)) +
#'     labs(x = "age", y = "Natural mortality rate")
#' }
#' @export
convert_M <-
function( K,
          M,
          a_ref,
          logL_slope = -1.61,
          t0 = -0.1,
          ages = 0:100
){

  # Length-at-age
  Linf = 1 # Drops out, but leaving dummy here for clarity
  L_a = Linf * (1 - exp( -K*(ages - t0)))
  logL_a = log(L_a)
  L_ref = Linf * (1 - exp( -K*(a_ref-t0)))

  #
  logM0 = log(M) - log(mean(exp(logL_slope * log(L_ref))))
  if( abs(mean(exp(logM0 + logL_slope * log(L_ref))) - M) > 1e-5 ) stop("Check 'convert_M'")

  M_a = exp(logM0 + logL_slope * logL_a)
  names(M_a) = ages

  return(M_a)
}
