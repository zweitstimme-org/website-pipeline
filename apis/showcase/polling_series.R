library(ggplot2)

# Palette and theme follow the polling vignette: theme_minimal, Fira Sans,
# a dashed 5 percent line, and the legend along the bottom.
zs_colours <- c(
  "CDU/CSU" = "black",
  "CDU" = "black",
  "CSU" = "lightblue",
  "SPD" = "#E3000F",
  "AfD" = "#009EE0",
  "Grüne" = "#1AA037",
  "FDP" = "#FFEF00",
  "Linke" = "#BE3075",
  "BSW" = "purple",
  "Sonstige" = "grey60"
)

theme_zs <- function() {
  theme_minimal(base_size = 11, base_family = "Fira Sans") +
    theme(
      text = element_text(family = "Fira Sans"),
      legend.position = "bottom",
      panel.grid.minor = element_blank(),
      plot.title = element_text(face = "bold"),
      plot.subtitle = element_text(colour = "grey30"),
      plot.caption = element_text(colour = "grey40", hjust = 0),
      plot.caption.position = "plot",
      plot.background = element_rect(fill = "white", colour = NA),
      panel.background = element_rect(fill = "white", colour = NA)
    )
}

save_zs <- function(plot, stem, height = 4.6) {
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

# scope=federal also returns European polls. election_key=federal returns no
# rows, so Bundestag figures use election_key=BUND.
fetch_polls <- function(query) {
  resp <- request("https://polling.api.zweitstimme.org/v2/polls") |>
    req_user_agent("zweitstimme-docs") |>
    req_timeout(180) |>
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
  AFD = "AfD",
  BSW = "BSW"
)

polls <- fetch_polls(list(
  scope = "federal",
  election_key = "BUND",
  published_from = "1990-01-01",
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
  filter(!is.na(party), !is.na(percentage))

party_order <- long |>
  group_by(party) |>
  slice_max(published_date, n = 1, with_ties = FALSE) |>
  ungroup() |>
  arrange(desc(percentage)) |>
  pull(party)

long <- long |>
  mutate(party = factor(party, levels = party_order))

p <- ggplot(
  long,
  aes(published_date, percentage, colour = party)
) +
  geom_point(size = 1) +
  geom_hline(
    data = data.frame(yint = 5, lbl = "Electoral threshold"),
    aes(yintercept = yint, linetype = lbl),
    colour = "black",
    inherit.aes = FALSE
  ) +
  scale_colour_manual(values = zs_colours, name = NULL) +
  scale_linetype_manual(values = c("Electoral threshold" = "dashed"), name = NULL) +
  scale_x_date(
    breaks = seq(as.Date("1990-01-01"), as.Date("2025-01-01"), by = "5 years"),
    date_labels = "%Y"
  ) +
  scale_y_continuous(labels = scales::label_percent(scale = 1)) +
  labs(
    x = NULL,
    y = "Polled vote share",
    title = "Federal polls since 1990",
    subtitle = "Each point is one poll. The dashed line is the 5 percent threshold.",
    caption = "Source: zweitstimme.org Polling API, election_key BUND, accessed 2 December 2026."
  ) +
  guides(colour = guide_legend(override.aes = list(size = 2))) +
  theme_zs()

save_zs(p, "polling_series", height = 4.8)
