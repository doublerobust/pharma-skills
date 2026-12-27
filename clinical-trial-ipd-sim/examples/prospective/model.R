# Ordered study rules. Each input names its role, source rule, relationship and time scope.
anc_rules <- function() {
  count <- function(x) round(max(0.01, x), 2)
  list(
    baseline = rule("screen", "observation", "M1",
      function(x,d,p) count(rnorm(1, p$baseline_mean, p$baseline_sd)), unit = "10^9/L"),

    dose1 = rule("start", "exposure", "P1", function(x,d,p) 1, unit = "unit"),

    anc = rule(c("planned", "repeat"), "observation", "M1",
      function(x,d,p) {
        if (is.null(x$previous)) {
          mu <- p$post_mean + p$slope * (x$reference - p$baseline_mean)
          count(rnorm(1, mu, p$post_sd))
        } else count(x$previous + rnorm(1, p$increment, p$increment_sd))
      },
      inputs = list(reference = link("baseline","mechanism","prior", on = "planned"),
                    exposure = link("dose1","sequence","prior", on = "planned"),
                    previous = link("anc","mechanism","prior", on = "repeat")),
      allow = function(v) is.numeric(v) && length(v) == 1 && is.finite(v) && v >= 0,
      unit = "10^9/L"),

    low = rule(c("planned","repeat"), "state", "P2",
      function(x,d,p) x$result < p$threshold,
      inputs = list(result = link("anc","derivation"))),

    onset = rule("planned", "episode_start", "P2", function(x,d,p) "low",
      inputs = list(flag = link("low","evidence")), when = function(x,d,p) x$flag),

    resolution = rule("repeat", "episode_end", "P2", function(x,d,p) "recovered",
      inputs = list(flag = link("low","evidence"), start = link("onset","sequence","prior")),
      when = function(x,d,p) !x$flag),

    decision = rule(c("planned","repeat"), "decision", "P2",
      function(x,d,p) {
        if (!x$flag) return("give")
        if (d >= p$last_day) "stop" else "hold"
      },
      inputs = list(flag = link("low","decision")),
      schedule = function(value,d,p) {
        if (value == "hold") list(type = "repeat", day = d + p$recheck_days)
      }),

    dose2 = rule(c("planned","repeat"), "exposure", "P2",
      function(x,d,p) if (is.null(x$prior_hold)) 1 else p$restart_units,
      inputs = list(action = link("decision","decision"),
                    prior_hold = link("decision","sequence","prior", on = "repeat")),
      when = function(x,d,p) x$action == "give", unit = "unit"),

    received = rule("close", "endpoint", "P3", function(x,d,p) !is.null(x$dose),
      inputs = list(dose = link("dose2","derivation","prior", optional = TRUE),
                    final_action = link("decision","evidence","prior")))
  )
}
