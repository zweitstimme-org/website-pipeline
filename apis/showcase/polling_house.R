library(ggplot2)

zs_colours <- c(
  "CDU/CSU" = "#000000",
  "SPD" = "#E3000F",
  "Grüne" = "#46962b",
  "FDP" = "#E6B800",
  "Linke" = "#BE3075",
  "AfD" = "#009EE0",
  "BSW" = "#FF6B35",
  "Sonstige" = "#666666"
)

theme_zs <- function() {
  theme_minimal(base_size = 11, base_family = "DejaVu Sans") +
    theme(
      panel.grid.minor = element_blank(),
      panel.grid.major.x = element_blank(),
      panel.grid.major.y = element_line(colour = "grey88", linewidth = 0.3),
      plot.title = element_text(face = "bold", size = 12, margin = margin(b = 2)),
      plot.subtitle = element_text(size = 9, colour = "grey30", margin = margin(b = 8)),
      plot.caption = element_text(size = 8, colour = "grey40", hjust = 0, margin = margin(t = 8)),
      plot.caption.position = "plot",
      axis.title = element_text(size = 9),
      legend.position = "none",
      plot.background = element_rect(fill = "white", colour = NA),
      panel.background = element_rect(fill = "white", colour = NA),
      strip.text = element_text(face = "bold", size = 9)
    )
}

save_zs <- function(plot, stem, height = 4.3) {
  dir <- Sys.getenv("ZS_OUT_DIR", ".")
  ggsave(file.path(dir, paste0(stem, ".png")), plot,
         width = 7, height = height, dpi = 160, bg = "white", device = ragg::agg_png)
  ggsave(file.path(dir, paste0(stem, ".pdf")), plot,
         width = 7, height = height, bg = "white", device = grDevices::cairo_pdf)
  invisible(plot)
}

suppressPackageStartupMessages({
  library(httr2)
  library(dplyr)
  library(tidyr)
  library(tibble)
})

# scope=federal also returns European polls; election_key=federal returns no rows, so Bundestag figures use election_key=BUND.
fetch_polls <- function(query) {
  resp <- request("https://polling.api.zweitstimme.org/v2/polls") |>
    req_user_agent("zweitstimme-docs") |>
    req_timeout(120) |>
    req_url_query(!!!query) |>
    req_perform()
  body <- resp_body_json(resp, simplifyVector = TRUE)
  page <- body$pagination
  if (is.null(page$total) || is.null(page$limit) || page$total > page$limit) {
    stop(sprintf(
      "pagination$total (%s) exceeds pagination$limit (%s).",
      page$total, page$limit
    ), call. = FALSE)
  }
  as_tibble(body$data)
}

# UNKNOWN and every institute outside this list is dropped.
institutes <- c(
  INSA = "INSA",
  FORSA = "Forsa",
  FORSCHUNGSGRUPPE_WAHLEN = "Forschungsgruppe Wahlen",
  VERIAN = "Verian",
  INFRATEST = "Infratest dimap",
  GMS = "GMS"
)
# BSW is too short a series for a stable house effect and is left out.
party_labels <- c(
  CDU_CSU = "CDU/CSU",
  SPD = "SPD",
  GRUENE = "Grüne",
  FDP = "FDP",
  LINKE = "Linke",
  AFD = "AfD"
)
party_levels <- c("CDU/CSU", "SPD", "Grüne", "FDP", "Linke", "AfD")
# First level is drawn at the bottom, so this list reads top to bottom as above.
institute_levels <- rev(unname(institutes))

polls <- fetch_polls(list(
  scope = "federal",
  election_key = "BUND",
  published_from = "2017-09-24",
  include_results = "true",
  limit = 10000
))

long <- polls |>
  filter(institute_key %in% names(institutes)) |>
  select(published_date, institute_key, results) |>
  unnest(results) |>
  mutate(
    published_date = as.Date(published_date),
    party = unname(party_labels[party_key]),
    percentage = as.numeric(percentage),
    week = paste0(format(published_date, "%G"), "-W", format(published_date, "%V"))
  ) |>
  filter(!is.na(party), !is.na(percentage))

# Equal-weighted polls. A week with only one of these institutes is not a
# cross-institute mean, so it is dropped.
weekly <- long |>
  group_by(party, week) |>
  summarise(
    n_institutes = n_distinct(institute_key),
    week_mean = mean(percentage),
    .groups = "drop"
  ) |>
  filter(n_institutes >= 2)

# House effect: the poll minus its week's mean. Keep institute-party pairs
# with at least 30 such polls, and a 95 percent t interval.
effects <- long |>
  inner_join(weekly, by = c("party", "week")) |>
  mutate(deviation = percentage - week_mean) |>
  group_by(party, institute_key) |>
  summarise(
    n = n(),
    estimate = mean(deviation),
    sd = sd(deviation),
    .groups = "drop"
  ) |>
  filter(n >= 30) |>
  mutate(
    half = qt(0.975, df = n - 1) * sd / sqrt(n),
    lo = estimate - half,
    hi = estimate + half,
    institute = unname(institutes[institute_key]),
    party = factor(party, levels = party_levels),
    institute = factor(institute, levels = institute_levels)
  )

p <- ggplot(effects, aes(estimate, institute)) +
  geom_vline(xintercept = 0, colour = "grey45", linewidth = 0.3) +
  geom_errorbar(
    aes(xmin = lo, xmax = hi),
    orientation = "y",
    width = 0.18,
    linewidth = 0.35,
    colour = "black"
  ) +
  geom_point(colour = "black", size = 1.7) +
  facet_wrap(~ party, ncol = 3) +
  scale_x_continuous(
    name = "Percentage points",
    breaks = seq(-1, 1, by = 0.5),
    labels = function(x) sub("\\.0$", "", sprintf("%.1f", x)),
    expand = expansion(mult = 0.1)
  ) +
  scale_y_discrete(name = NULL) +
  labs(
    title = "House effects since the 2017 election",
    subtitle = "Mean deviation from the cross-institute weekly mean, with a 95 percent interval.",
    caption = paste(
      "Equal-weighted polls. Weeks with a single institute are dropped from the mean.",
      "BSW is omitted because the series is too short for a stable house effect.",
      "Source: zweitstimme.org Polling API, accessed 2 December 2026.",
      sep = "\n"
    )
  ) +
  theme_zs() +
  theme(
    panel.spacing.x = unit(18, "pt"),
    axis.text.x = element_text(size = 7)
  )

save_zs(p, "polling_house", height = 6.4)
