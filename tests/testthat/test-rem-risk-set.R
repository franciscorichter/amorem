# rem(method = "gam") on long data with several controls per case: the
# stratified cox.ph fit on every control.

.rs_data <- function(K = 300L, m = 4L, seed = 3L) {
  set.seed(seed)
  eff <- c(a = 0.5, b = -0.5, c = 0, d = 0.3, e = -0.3, f = 0)
  d <- do.call(rbind, lapply(seq_len(K), function(k) {
    x <- stats::rnorm(m); y <- stats::runif(m, -2, 2)
    g <- sample(names(eff), m, TRUE)
    sc <- 0.8 * x + sin(2 * y) + eff[g]
    ev <- integer(m); ev[sample(m, 1L, prob = exp(sc) / sum(exp(sc)))] <- 1L
    data.frame(event = ev, stratum = k, x = x, y = y, g = g,
               time = k + stats::runif(m), o = stats::rnorm(m, sd = 0.2))
  }))
  d[sample(nrow(d)), ]                     # rows need not be grouped
}

test_that("linear terms reproduce clogit, offset included", {
  skip_if_not_installed("mgcv")
  skip_if_not_installed("survival")
  d <- .rs_data()
  f_cl <- rem(event ~ x + offset(o), data = d, method = "clogit")
  f_g <- suppressMessages(rem(~ x + offset(o), data = d, method = "gam"))
  expect_identical(f_g$design, "risk_set")
  expect_equal(unname(coef(f_g)), unname(coef(f_cl)), tolerance = 1e-6)
  expect_equal(unname(sqrt(diag(f_g$fit$Vp))), unname(sqrt(diag(vcov(f_cl$fit)))),
               tolerance = 1e-5)
})

test_that("smooth, random-effect and time-varying terms fit and predict", {
  skip_if_not_installed("mgcv")
  d <- .rs_data()
  f <- suppressMessages(rem(~ x + nl(y, k = 6) + re(g) + tv(x, k = 5),
                            data = d, method = "gam", time = "time",
                            gam_method = "REML"))
  expect_identical(f$design, "risk_set")
  expect_setequal(rownames(summary(f$fit)$s.table),
                  c("s(y)", "s(g)", "s(.time):x"))
  expect_equal(as.numeric(predict(f, d)), as.numeric(predict(f$fit)),
               tolerance = 1e-8)
  sub <- d[c(9, 2, 5), ]
  expect_equal(as.numeric(predict(f, sub)),
               as.numeric(predict(f$fit))[c(9, 2, 5)], tolerance = 1e-8)
  # the fitted curve follows sin(2y) up to a constant
  yy <- seq(-1.5, 1.5, length.out = 40)
  sm <- f$fit$smooth[[which(vapply(f$fit$smooth, `[[`, "", "label") == "s(y)")]]
  est <- drop(mgcv::PredictMat(sm, data.frame(y = yy)) %*%
                coef(f$fit)[sm$first.para:sm$last.para])
  expect_gt(stats::cor(est, sin(2 * yy)), 0.9)
})

test_that("the message names the cox.ph fit and gof_rem() declines it", {
  skip_if_not_installed("mgcv")
  d <- .rs_data(K = 120L)
  expect_message(f <- rem(~ x, data = d, method = "gam"), "cox.ph")
  expect_error(gof_rem(f, "x", test = "functional_form", data = d),
               "one-control fit")
})

test_that("strata with two events warn; strata without events are reported", {
  skip_if_not_installed("mgcv")
  d <- .rs_data(K = 120L)
  d <- d[order(d$stratum, -d$event), ]
  two <- which(d$stratum == 1 & d$event == 0)[1]
  d$event[two] <- 1L
  expect_warning(suppressMessages(rem(~ x, data = d, method = "gam")),
                 "more than one event")
  d2 <- .rs_data(K = 120L)
  d2$event[d2$stratum == 1] <- 0L
  expect_message(rem(~ x, data = d2, method = "gam"), "no event")
})

test_that("one control per case keeps the wide one-control fit", {
  skip_if_not_installed("mgcv")
  d <- .rs_data(K = 150L)
  d <- d[order(d$stratum, -d$event), ]
  d1 <- d[stats::ave(seq_len(nrow(d)), d$stratum, FUN = seq_along) <= 2L, ]
  f1 <- suppressMessages(rem(~ x, data = d1, method = "gam"))
  expect_null(f1$design)
  fw <- rem(~ x, data = widen_case_control(d1, case = "event"), method = "gam")
  expect_equal(coef(f1), coef(fw))
})

test_that("missing long columns give a clear error", {
  skip_if_not_installed("mgcv")
  d <- .rs_data(K = 60L)
  expect_error(suppressMessages(rem(~ z, data = d, method = "gam")),
               "Cannot find column 'z'")
  expect_error(suppressMessages(rem(~ tv(x), data = d, method = "gam")),
               "`time`")
})
