library(ggplot2)

zs_colours <- c(
  "CDU/CSU" = "#000000",
  "CDU" = "#000000",
  "SPD" = "#E3000F",
  "Grüne" = "#1AA037",
  "FDP" = "#FFEF00",
  "Linke" = "#BE3075",
  "AfD" = "#009EE0",
  "BSW" = "purple",
  "Sonstige" = "grey60"
)

theme_zs <- function() {
  theme_minimal(base_size = 11, base_family = "Fira Sans") +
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

# Load the systemfonts installed beside ragg. An older copy can sit earlier
# on the library path, and ragg then refuses to start.
invisible(loadNamespace("systemfonts", lib.loc = dirname(system.file(package = "ragg"))))

library(httr2)
library(dplyr)
library(tibble)

# Smoothed federal support since the day after the 2025 election,
# with each Bundestag poll drawn on top. The ribbon is the Kalman
# uncertainty of the smoothed series (about one sigma), not the
# spread of the polls.
forecast_api <- "https://forecast.api.zweitstimme.org"
polling_api <- "https://polling.api.zweitstimme.org"

# A JSON null is a missing day. Keep its place in the date index;
# do not turn it into zero and do not drop it.
json_numbers <- function(x, n) {
  if (is.null(x)) {
    return(rep(NA_real_, n))
  }
  vapply(x, function(value) {
    if (is.null(value) || length(value) != 1L || is.na(value)) {
      NA_real_
    } else {
      as.numeric(value)
    }
  }, numeric(1))
}

# Series keys are display labels, except GRÜNE and LINKE, which are
# uppercase. Map those two onto the palette names before colouring.
stimmung_labels <- c(
  "CDU/CSU" = "CDU/CSU",
  "SPD" = "SPD",
  "GRÜNE" = "Grüne",
  "FDP" = "FDP",
  "LINKE" = "Linke",
  "AfD" = "AfD",
  "BSW" = "BSW"
)

fetch_stimmung <- function(year) {
  payload <- request(paste0(forecast_api, "/v2/stimmung/federal/year/", year, ".json")) |>
    req_user_agent("zweitstimme-docs") |>
    req_timeout(120) |>
    req_perform() |>
    resp_body_json()

  dates <- as.Date(vapply(payload$data$dates, as.character, character(1)))
  n <- length(dates)

  bind_rows(lapply(names(stimmung_labels), function(key) {
    tibble(
      date = dates,
      party = unname(stimmung_labels[[key]]),
      series = json_numbers(payload$data$series[[key]], n),
      uncertainty_low = json_numbers(payload$data$uncertainty_low[[key]], n),
      uncertainty_high = json_numbers(payload$data$uncertainty_high[[key]], n)
    )
  }))
}

stimmung <- bind_rows(fetch_stimmung(2025), fetch_stimmung(2026)) |>
  filter(date >= as.Date("2025-02-24")) |>
  arrange(party, date)

# Polling API. Each element of data is one poll. results[].party_key
# carries the percentage; a party that was not published is absent, not zero.
poll_limit <- 10000L
polls_payload <- request(paste0(polling_api, "/v2/polls")) |>
  req_user_agent("zweitstimme-docs") |>
  req_timeout(120) |>
  req_url_query(
    scope = "federal",
    # The response field election_key says "federal", but the query must be
    # BUND. election_key=federal returns zero rows; without this Bundestag
    # filter the feed also includes European-election polls.
    election_key = "BUND",
    published_from = "2025-02-24",
    limit = poll_limit,
    include_results = "true"
  ) |>
  req_perform() |>
  resp_body_json()

if (!is.numeric(polls_payload$pagination$total) || polls_payload$pagination$total > poll_limit) {
  stop("pagination$total exceeds limit; refusing to plot a partial set of polls.")
}

poll_labels <- c(
  CDU_CSU = "CDU/CSU",
  AFD = "AfD",
  SPD = "SPD",
  GRUENE = "Grüne",
  LINKE = "Linke",
  FDP = "FDP",
  BSW = "BSW"
)

polls <- lapply(polls_payload$data, function(poll) {
  results <- poll$results
  if (is.null(results) || !length(results)) {
    return(NULL)
  }
  # Place the dot on the last day of fieldwork.
  fieldwork_end <- poll$survey_end_date
  if (is.null(fieldwork_end) || !nzchar(fieldwork_end)) {
    fieldwork_end <- poll$published_date
  }
  tibble(
    date = as.Date(fieldwork_end),
    party_key = vapply(results, function(row) {
      if (is.null(row$party_key)) NA_character_ else as.character(row$party_key)
    }, character(1)),
    percentage = vapply(results, function(row) {
      if (is.null(row$percentage)) NA_real_ else as.numeric(row$percentage)
    }, numeric(1))
  )
}) |>
  bind_rows() |>
  filter(party_key %in% names(poll_labels), !is.na(percentage), !is.na(date)) |>
  filter(date >= as.Date("2025-02-24")) |>
  mutate(party = unname(poll_labels[party_key]))

# Direct labels in a column to the right of the series. Where two series
# finish within a couple of points, push the upper label up so they do not collide.
ends <- stimmung |>
  filter(!is.na(series)) |>
  group_by(party) |>
  filter(date == max(date)) |>
  slice(1) |>
  ungroup() |>
  arrange(series)

ends$label_y <- ends$series
for (i in seq(2, nrow(ends))) {
  ends$label_y[i] <- max(ends$label_y[i], ends$label_y[i - 1] + 2.2)
}

last_day <- max(c(stimmung$date, polls$date), na.rm = TRUE)
ends$label_date <- last_day + 12

forecast_stimmung <- ggplot(stimmung, aes(x = date, group = party)) +
  geom_ribbon(
    aes(ymin = uncertainty_low, ymax = uncertainty_high, fill = party),
    colour = NA,
    alpha = 0.28
  ) +
  geom_point(
    data = polls,
    aes(y = percentage, colour = party),
    alpha = 0.35,
    size = 1,
    shape = 16
  ) +
  geom_line(aes(y = series, colour = party), linewidth = 0.7) +
  geom_segment(
    data = ends,
    aes(
      x = date + 3,
      xend = label_date - 2,
      y = series,
      yend = label_y,
      colour = party
    ),
    linewidth = 0.3,
    alpha = 0.85
  ) +
  geom_text(
    data = ends,
    aes(x = label_date, y = label_y, label = party, colour = party),
    hjust = 0,
    vjust = 0.5,
    size = 3.15,
    fontface = "bold",
    family = "Fira Sans"
  ) +
  scale_colour_manual(values = zs_colours) +
  scale_fill_manual(values = zs_colours) +
  scale_x_date(
    name = NULL,
    breaks = seq(as.Date("2025-04-01"), as.Date("2026-10-01"), by = "3 months"),
    date_labels = "%b %Y",
    limits = c(as.Date("2025-02-24"), last_day + 92),
    expand = c(0, 0)
  ) +
  scale_y_continuous(
    name = "Vote share (%)",
    breaks = seq(0, 40, by = 5),
    limits = c(0, NA),
    expand = expansion(mult = c(0, 0.05))
  ) +
  labs(
    title = "Polls and smoothed support since the 2025 election",
    subtitle = "The band is the Kalman uncertainty of the smoothed series, not the spread of the polls.",
    caption = paste0(
      "Sources: zweitstimme.org Forecast API (Stimmung) and Polling API\n",
      "(individual polls, Bundestag only), accessed 2 December 2026."
    )
  ) +
  theme_zs() +
  theme(
    axis.text.x = element_text(size = 8),
    plot.margin = margin(4, 8, 4, 4)
  )

save_zs(forecast_stimmung, "forecast_stimmung", height = 5.2)
