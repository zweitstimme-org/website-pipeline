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
  library(readr)
  library(ggrepel)
})

options(timeout = 120)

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

party_labels <- c(
  CDU_CSU = "CDU/CSU",
  SPD = "SPD",
  GRUENE = "Grüne",
  FDP = "FDP",
  LINKE = "Linke",
  AFD = "AfD"
)
party_levels <- c("CDU/CSU", "SPD", "Grüne", "FDP", "Linke", "AfD")
elections <- as.Date(c("2009-09-27", "2013-09-22", "2017-09-24", "2021-09-26"))

# The polling API has no election results. Shares below come from ParlGov.
# ParlGov id 1727 is the advertised Union id, but it is not a row in these
# elections, so the Union share is CDU (808) plus CSU (1180).
parlgov_url <- "https://www.parlgov.org/data/parlgov-development_csv-utf-8/view_election.csv"
parlgov <- read_csv(parlgov_url, show_col_types = FALSE, progress = FALSE) |>
  filter(country_name_short == "DEU", election_type == "parliament") |>
  mutate(
    election_date = as.Date(election_date),
    party_id = as.integer(party_id),
    vote_share = as.numeric(vote_share)
  ) |>
  filter(election_date %in% elections)

other_ids <- c(SPD = 558L, "Grüne" = 772L, FDP = 543L, Linke = 791L, AfD = 2253L)
official <- bind_rows(
  parlgov |>
    filter(party_id %in% c(808L, 1180L)) |>
    group_by(election_date) |>
    summarise(result = sum(vote_share), .groups = "drop") |>
    mutate(party = "CDU/CSU"),
  parlgov |>
    filter(party_id %in% other_ids) |>
    mutate(party = names(other_ids)[match(party_id, other_ids)]) |>
    group_by(election_date, party) |>
    summarise(result = mean(vote_share), .groups = "drop")
)

pages <- lapply(elections, function(election_day) {
  # Window is election day and the 13 days before it.
  fetch_polls(list(
    scope = "federal",
    election_key = "BUND",
    published_from = as.character(election_day - 13),
    published_to = as.character(election_day),
    include_results = "true",
    limit = 1000
  )) |>
    mutate(election_date = election_day)
})

# Fewer than three polls reporting a party drops that party-year (AfD in 2009).
poll_means <- bind_rows(pages) |>
  select(election_date, results) |>
  unnest(results) |>
  mutate(
    party = unname(party_labels[party_key]),
    percentage = as.numeric(percentage)
  ) |>
  filter(!is.na(party), !is.na(percentage)) |>
  group_by(election_date, party) |>
  summarise(poll = mean(percentage), n_polls = n(), .groups = "drop") |>
  filter(n_polls >= 3)

compare <- poll_means |>
  inner_join(official, by = c("election_date", "party")) |>
  mutate(
    party = factor(party, levels = party_levels),
    year = factor(format(election_date, "%Y"), levels = c("2009", "2013", "2017", "2021"))
  )

# One label per party, nudged into open space so it does not cover a point.
label_spec <- tribble(
  ~party, ~year, ~nudge_x, ~nudge_y,
  "CDU/CSU", "2013", -9.0, -3.0,
  "SPD", "2013", 4.4, -2.4,
  "Grüne", "2021", 3.6, -2.2,
  "FDP", "2009", -1.6, 3.8,
  "AfD", "2017", -6.6, 4.2,
  "Linke", "2021", 2.4, -2.6
)
labels <- compare |>
  mutate(year = as.character(year)) |>
  inner_join(label_spec, by = c("party", "year"))

upper <- max(compare$poll, compare$result) * 1.1

p <- ggplot(compare, aes(poll, result)) +
  geom_abline(slope = 1, intercept = 0, colour = "grey70", linewidth = 0.4) +
  geom_point(aes(fill = party, shape = year), colour = "black", size = 2.5, stroke = 0.35) +
  geom_text_repel(
    data = labels,
    aes(label = party, colour = party),
    family = "DejaVu Sans",
    size = 3.05,
    nudge_x = labels$nudge_x,
    nudge_y = labels$nudge_y,
    force = 0,
    force_pull = 0,
    min.segment.length = 0,
    segment.colour = "grey60",
    segment.size = 0.25,
    max.overlaps = Inf,
    show.legend = FALSE
  ) +
  scale_fill_manual(values = zs_colours, guide = "none") +
  scale_colour_manual(values = zs_colours, guide = "none") +
  scale_shape_manual(
    name = "Election",
    values = c("2009" = 21, "2013" = 24, "2017" = 22, "2021" = 23)
  ) +
  scale_x_continuous(name = "Mean poll (%)", limits = c(0, upper), expand = c(0, 0)) +
  scale_y_continuous(name = "ParlGov vote share (%)", limits = c(0, upper), expand = c(0, 0)) +
  coord_fixed() +
  labs(
    title = "Final polls and the Bundestag result, 2009\u20132021",
    subtitle = "Mean of polls published in the 14 days before election day.",
    caption = paste(
      "ParlGov release ends in 2021, so 2025 is not shown.",
      "2005 is omitted because the public API has only two polls in that final fortnight.",
      "Source: zweitstimme.org Polling API and ParlGov, accessed 2 December 2026.",
      sep = "\n"
    )
  ) +
  theme_zs() +
  theme(
    legend.position = "inside",
    legend.position.inside = c(0.02, 0.98),
    legend.justification = c(0, 1),
    legend.background = element_rect(fill = "white", colour = NA),
    legend.title = element_text(size = 8),
    legend.text = element_text(size = 8),
    legend.key.size = unit(0.75, "lines"),
    plot.margin = margin(4, 14, 4, 4)
  ) +
  guides(shape = guide_legend(override.aes = list(fill = "grey25", colour = "black", size = 2.4)))

save_zs(p, "polling_parlgov", height = 4.6)
