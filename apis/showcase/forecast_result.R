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

# Bundestag forecast published 21 February 2025.
# fit, low, high, low95 and high95 are already percentage points.
# low/high is the 83 percent interval; low95/high95 is the 95 percent interval.
forecast_api <- "https://forecast.api.zweitstimme.org"

payload <- request(paste0(forecast_api, "/v2/federal/forecast.json")) |>
  req_user_agent("zweitstimme-docs") |>
  req_timeout(120) |>
  req_perform() |>
  resp_body_json()

# Official Bundestag result of 23 February 2025, as published in the
# project's data/last_election_results.json. The forecast API does not
# carry an official result. Names match data$parties$party (Grüne, Linke).
official <- tribble(
  ~party, ~result,
  "CDU/CSU", 28.5,
  "AfD",     20.8,
  "SPD",     16.4,
  "Grüne",   11.6,
  "Linke",    8.8,
  "BSW",     4.98,
  "FDP",      4.3
)

forecast <- bind_rows(payload$data$parties) |>
  select(party, fit, low, high, low95, high95) |>
  left_join(official, by = "party")

if (anyNA(forecast$result) || nrow(forecast) != nrow(official)) {
  stop("Official results did not match the party names in data$parties.")
}

# Lowest fit at the bottom, highest fit at the top.
forecast <- forecast |>
  arrange(fit) |>
  mutate(party = factor(party, levels = party))

forecast_result <- ggplot(forecast, aes(y = party)) +
  geom_segment(
    aes(x = low95, xend = high95, yend = party, colour = party),
    linewidth = 0.5,
    lineend = "butt"
  ) +
  geom_segment(
    aes(x = low, xend = high, yend = party, colour = party),
    linewidth = 2,
    lineend = "butt"
  ) +
  geom_point(
    aes(x = result),
    shape = 21,
    fill = "white",
    colour = "grey15",
    size = 3.4,
    stroke = 0.6
  ) +
  geom_point(
    aes(x = fit, colour = party),
    size = 2.1
  ) +
  scale_colour_manual(values = zs_colours) +
  scale_x_continuous(
    name = "Vote share (%)",
    limits = c(0, NA),
    expand = expansion(mult = c(0, 0.04))
  ) +
  scale_y_discrete(name = NULL, expand = expansion(add = 0.45)) +
  labs(
    title = "Bundestag 2025: forecast and result",
    subtitle = "Thick bar: 83 percent interval. Thin bar: 95 percent interval. Published 21 February 2025.",
    caption = paste0(
      "Open circles are the official result.\n",
      "Source: zweitstimme.org Forecast API, /v2/federal/forecast.json, and the official result.\n",
      "One election, not a calibration check. Accessed 2 December 2026."
    )
  ) +
  theme_zs()

save_zs(forecast_result, "forecast_result", height = 4.6)
