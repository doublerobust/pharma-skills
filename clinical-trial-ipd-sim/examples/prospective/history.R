# Study-specific historical bridge. Inputs are pre-qualified, local, one-row-per-subject
# pairs from comparable cohorts. Never write the IDs, rows, paths or fitted model object.
read_pairs <- function(source, folder) {
  check(isTRUE(source$comparable) && source$unit %in% c("10^9/L","cells/uL"),
        "Review population, timing, regimen and units before using history")
  cols <- c(source$id_column, source$baseline_column, source$day15_column)
  check(length(cols) == 3 && !anyDuplicated(cols), "Supply three distinct columns")
  raw <- read_table(file.path(folder, source$file))
  check(all(cols %in% names(raw)), "Missing historical column")
  ids <- trimws(raw[[cols[1]]])
  check(all(nzchar(ids)) && !anyDuplicated(ids), "Historical keys must be unique and complete")
  scale <- if (source$unit == "cells/uL") 0.001 else 1
  pairs <- data.frame(id = ids, baseline = as.numeric(raw[[cols[2]]]) * scale,
                      post = as.numeric(raw[[cols[3]]]) * scale)
  check(all(is.finite(pairs$baseline) & is.finite(pairs$post) &
            pairs$baseline >= 0 & pairs$post >= 0), "Invalid or missing ANC pair")
  pairs
}

learn_history <- function(study, path) {
  h <- read_spec(path)
  check(isTRUE(h$use_for_simulation) && valid_id(h$version), "Explicit historical opt-in required")
  fit_data <- read_pairs(h$train, dirname(path))
  test <- read_pairs(h$evaluation, dirname(path))
  check(!length(intersect(fit_data$id,test$id)), "Overlapping linked participant keys")
  check(nrow(fit_data) >= 3 && nrow(test) > 0, "Insufficient rows")
  fit <- lm(post ~ baseline, data = fit_data)
  check(fit$rank == 2 && is.finite(sigma(fit)) && sigma(fit) > 0, "Degenerate historical fit")
  prior <- study$params
  learned <- prior
  learned$slope <- unname(coef(fit)[2])
  learned$post_mean <- unname(coef(fit)[1]) + learned$slope * prior$baseline_mean
  learned$post_sd <- sigma(fit)
  score <- function(p) {
    mu <- p$post_mean + p$slope * (test$baseline - p$baseline_mean)
    list(rmse = sqrt(mean((test$post - mu)^2)), bias = mean(mu - test$post))
  }
  fields <- c("post_mean","slope","post_sd")
  report <- list(version = h$version, train_n = nrow(fit_data), evaluation_n = nrow(test),
                 method = "Day 15 ANC conditional linear regression, independent participant evaluation",
                 assumed = prior[fields], fitted = learned[fields],
                 assumed_score = score(prior), fitted_score = score(learned))
  study$params <- learned
  study$model_version <- paste(study$model_version,h$version,sep = "+")
  study$evidence <- lapply(study$evidence, function(record) {
    record$fields <- as.list(setdiff(unlist(record$fields), fields))
    record
  })
  study$evidence[[length(study$evidence)+1L]] <- list(source = h$version,
    status = "fitted", fields = fields)
  list(study = study, report = report)
}
