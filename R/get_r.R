
#' @title Calculate intrinsic growth rate, generation time, and steepness
#'
#' @description Calculate intrinsic growth rate for fishes using
#'   size, growth, maturity, and juvenile density-dependence traits
#'
#' @param K von Bertalanffy growth coefficient for length at age
#' @param Winf Asymptotic maximum body mass
#' @param a_mat age at maturity (in years)
#' @param CR Compensation ratio, i.e., \eqn{CR = 1 + MLER} or
#'   \eqn{CR = 1 + MAER / (1-exp(-M))} where MLER and MAER are maximum lifetime
#'   and maximum annual excess replacement, respectively
#' @param M Natural mortality rate (per year)
#' @param t0 Implied age with zero length
#' @param a_slope slope of logistic maturity at age
#' @param d Scaling of catabolism with length (specialized von Bertalanffy
#'   growth function assumes \code{d = 2/3})
#' @param a_max maximum age for computing life table
#'
#' @examplesIf interactive()
#' # Get traits for selected species
#' download_traits()
#' traits = get_traits( "Lutjanus campechanus" )
#'
#' # Extract growth rate
#' derived = get_r(
#'   K = exp(traits$est['log(growth_coefficient)',1]),
#'   Winf = exp(traits$est['log(weight_infinity)',1]),
#'   a_mat = exp(traits$est['log(age_maturity)',1]),
#'   CR = 1 + exp(traits$est['phi',1]),
#'   M = exp(traits$est['log(natural_mortality)',1])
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
#' pred_zi = mapply(
#'   FUN = get_r,
#'   K = exp(traits_i[,'log(growth_coefficient)']),
#'   Winf = exp(traits_i[,'log(weight_infinity)']),
#'   a_mat = exp(traits_i[,'log(age_maturity)']),
#'   CR = 1 + exp(traits_i[,'phi']),
#'   M = exp(traits_i[,'log(natural_mortality)'])
#' )
#' hist(pred_zi['intrinsic_growth_rate',])
#'
#' \dontrun{
#' # Delta-method calculation for SD of derived quantities
#' library(numDeriv)
#' trait_names = c('log(growth_coefficient)', 'log(weight_infinity)', 'log(age_maturity)', 'phi', 'log(natural_mortality)' )
#' J = jacobian(
#'   function(theta){
#'     vec = get_r(
#'       K = exp(theta[1]),
#'       Winf = exp(theta[2]),
#'       a_mat = exp(theta[3]),
#'       CR = 1 + exp(theta[4]),
#'       M = exp(theta[5])
#'     )
#'     c(vec, "log(r)" = log(vec['intrinsic_growth_rate']))
#'   },
#'   x = traits$est[trait_names,1]
#' )
#' V = J %*% traits$cov[trait_names,trait_names,1] %*% t(J)
#' std = setNames( sqrt(diag(V)), c(names(derived), "log(r)"))
#'
#' # Compare delta method and sample-based SD for log(r)
#' c("delta" = unname(std["log(r)"]), "samples" = sd(log(pred_zi['intrinsic_growth_rate',])) )
#' }
#' @export
get_r <-
function( K,
          Winf,
          a_mat,
          CR,
          M,
          t0 = -0.1,
          a_slope = a_mat / 4,
          d = 2/3, # Exponent for generalized VBGF
          a_max = 100
){

  # vector of ages
  age_vec = 0:a_max
  nages = length(age_vec)

  # Length-at-age
  #length_a = Linf * (1 - exp( -K*(age_vec-t0)))
  # Biomass-at-age
  mass_a = Winf * (1 - exp( -K*(1-d)*(age_vec-t0)))^(1/(1-d))
  #biomass_a = W_a * length_a^W_b
  # Maturity-at-age
  #maturity_a = 1 / (1+exp(-(age_vec-a_mat)/a_slope))
  maturity_a = plogis( (age_vec-a_mat) / a_slope)
  # Spawning-biomass-at-age
  SB_a = mass_a * maturity_a

  # Survival per recruit given no fishing
  #n0_a = rep(0,nages)
  #for(aI in 1:nages){
  #  if(aI==1) n0_a[aI] = 1
  #  if(aI>=2) n0_a[aI] = n0_a[aI-1]*exp(-M)
  #  if(aI==nages) n0_a[aI] = n0_a[aI] / (1-exp(-M))
  #}
  S_a = exp(-M * age_vec)          # plain survival
  n0_a = S_a
  n0_a[nages] = n0_a[nages] / (1-exp(-M))

  # Maximum lifetime spawners per spawner (MLSPS)
  #MLSPS = 1 + MASPS / (1 - exp(-M))
  # Maximum lifetime spawners per spawner (MLSPS)
  #MLSPS = 4 / ( 1/h - 1 )
  # Steepness
  h = CR / (4 + CR)
  # Unfished spawning biomass per recruit
  SBPR0 = sum( n0_a * SB_a )
  # Maximum annual recruits per spawning biomass (Alpha)
  Alpha = CR / SBPR0   # Alpha * SBPR_F=0 = MLSPS

  # Make Leslie matrix
  LeslieM_numbers = matrix(0, nrow=nages, ncol=nages)
  LeslieM_numbers[1,] = Alpha * SB_a # maximum recruits per spawning biomass * unfished spawning biomass per recruit

  # OLD WAY:  from FishLife
  ## fill rest of Matrix with Survival
  #for(i  in 2:nages){
  #  LeslieM_numbers[i,(i-1)] = exp(-M)
  #}
  #LeslieM_numbers[i,i] = exp(-M)
  #
  ## return intrinsic rate of population increase r and generation GT
  #r_numbers = log( Re(eigen(LeslieM_numbers,only.values=TRUE)$values[1]) )

  # NEW WAY: Sonnet 5.5 on 2026-12-18
  # Euler-Lotka root finder
  fec = Alpha * SB_a * S_a
  euler = function(r){
    x = exp(-r * (age_vec + 1))
    # plus group: geometric series of survivors staying in the last class
    x[nages] = exp(-r * nages) / (1 - exp(-(M + r)))
    sum(fec * x) - 1
  }

  # euler(r) -> +Inf as r -> -M from above, and is decreasing in r
  root = uniroot(
    euler,
    interval = c(-M + 1e-8, 5),
    tol = 1e-12,
    extendInt = "downX"
  )
  # Informative error
  if( root$iter < 0 || !is.finite(root$root) ){
    stop( "uniroot failed to converge in get_r3: iter = ", root$iter,
          ", estim.prec = ", root$estim.prec )
  }

  # Outputs
  generation_time = weighted.mean( x = age_vec, w = n0_a * SB_a )
  out = c(
    intrinsic_growth_rate = unname(root$root),
    generation_time = unname(generation_time),
    steepness_h = unname(h),
    mature_biomass_per_recruit = unname(SBPR0)
  )

  # Generate Leslie matrix in biomass
  if( FALSE ){
    Bratio_aa = outer( biomass_a, biomass_a^-1 )
    LeslieM_biomass = LeslieM_numbers * Bratio_aa
    r_biomass = log( Re(eigen(LeslieM_biomass,only.values=TRUE)$values[1]) )
    out = c(out, "r_biomass"=r_biomass)
  }

  return(out)
}
