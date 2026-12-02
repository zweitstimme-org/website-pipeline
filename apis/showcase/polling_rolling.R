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
  library(slider)
  library(ggrepel)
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

# A party an institute did not ask about is absent, not zero.
party_labels <- c(
  CDU_CSU = "CDU/CSU",
  SPD = "SPD",
  GRUENE = "Grüne",
  FDP = "FDP",
  LINKE = "Linke",
  AFD = "AfD",
  BSW = "BSW"
)
party_levels <- c("CDU/CSU", "SPD", "Grüne", "FDP", "Linke", "AfD", "BSW")

polls <- fetch_polls(list(
  scope = "federal",
  election_key = "BUND",
  published_from = "2021-09-26",
  sort = "published_date",
  include_results = "true",
  limit = 10000
))

long <- polls |>
  select(published_date, results) |>
  unnest(results) |>
  mutate(
    published_date = as.Date(published_date),
    party = unname(party_labels[party_key]),
    percentage = as.numeric(percentage)
  ) |>
  filter(!is.na(party), !is.na(percentage)) |>
  mutate(party = factor(party, levels = party_levels))

# On each day with at least one poll, the line is the equal-weighted mean of
# that party's polls in the 14 days ending that day. Empty windows stay missing.
days <- sort(unique(long$published_date))
rolling <- lapply(split(long, long$party, drop = TRUE), function(df) {
  df <- df[order(df$published_date), , drop = FALSE]
  share <- hop_index_vec(
    .x = df$percentage,
    .i = df$published_date,
    .starts = days - 13,
    .stops = days,
    .f = function(x) if (length(x) == 0L) NA_real_ else mean(x),
    .ptype = double()
  )
  tibble(party = df$party[[1]], published_date = days, share = share)
})
rolling <- bind_rows(rolling) |>
  filter(!is.na(share)) |>
  mutate(party = factor(party, levels = party_levels))

ends <- rolling |>
  group_by(party) |>
  slice_max(published_date, n = 1, with_ties = FALSE) |>
  ungroup() |>
  arrange(share)

# Parties that finish within a couple of points get stacked labels.
min_gap <- 3.5
label_y <- ends$share
if (nrow(ends) > 1) {
  for (i in seq(2, nrow(ends))) {
    if (label_y[i] < label_y[i - 1] + min_gap) {
      label_y[i] <- label_y[i - 1] + min_gap
    }
  }
}
ends$nudge_y <- label_y - ends$share
last_day <- max(days)

p <- ggplot() +
  geom_point(
    data = long,
    aes(published_date, percentage, colour = party),
    alpha = 0.35, size = 1.1, show.legend = FALSE
  ) +
  geom_line(
    data = rolling,
    aes(published_date, share, colour = party),
    linewidth = 0.7, show.legend = FALSE
  ) +
  geom_text_repel(
    data = ends,
    aes(published_date, share, label = party, colour = party),
    family = "DejaVu Sans",
    size = 3.05,
    hjust = 0,
    direction = "y",
    nudge_x = 40,
    nudge_y = ends$nudge_y,
    force = 0,
    force_pull = 0,
    min.segment.length = 0,
    segment.colour = "grey65",
    segment.size = 0.25,
    max.overlaps = Inf,
    show.legend = FALSE
  ) +
  scale_colour_manual(values = zs_colours) +
  scale_y_continuous(
    name = "Vote share (%)",
    limits = c(0, max(c(long$percentage, label_y)) + 1.2),
    expand = expansion(mult = c(0, 0))
  ) +
  scale_x_date(
    name = NULL,
    breaks = as.Date(paste0(2022:2026, "-01-01")),
    date_labels = "%Y",
    expand = expansion(add = c(25, 300))
  ) +
  labs(
    title = "German federal polls since the 2021 election",
    subtitle = "Dots are individual polls; the line is the equal-weighted mean of the previous 14 days.",
    caption = "Source: zweitstimme.org Polling API, accessed 2 December 2026. Bundestag polls only."
  ) +
  theme_zs()

save_zs(p, "polling_rolling", height = 4.6)
