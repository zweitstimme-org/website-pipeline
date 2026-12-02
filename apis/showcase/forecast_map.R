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
library(sf)
library(patchwork)

# Predicted winner and win probability for each Berlin constituency.
# Geometry is not in the Forecast API; it is a website file.
forecast_api <- "https://forecast.api.zweitstimme.org"

payload <- request(paste0(forecast_api, "/v2/state/be/districts.json")) |>
  req_user_agent("zweitstimme-docs") |>
  req_timeout(120) |>
  req_perform() |>
  resp_body_json()

# District party codes are gruene, linke and others, not gru, lin and oth.
# CDU uses the same black as CDU/CSU.
party_labels <- c(
  cdu = "CDU",
  spd = "SPD",
  gruene = "Grüne",
  fdp = "FDP",
  linke = "Linke",
  afd = "AfD",
  bsw = "BSW",
  others = "Sonstige"
)

districts <- bind_rows(payload$data$districts) |>
  transmute(
    wkr = as.integer(wkr),
    party = as.character(party),
    winner = coalesce(as.logical(winner), FALSE),
    probability = as.numeric(probability)
  )

# Prefer the row flagged winner. If a constituency has none, take the
# highest win probability. probability is an integer percent, 0-100.
winners <- districts |>
  arrange(wkr, desc(winner), desc(probability)) |>
  group_by(wkr) |>
  slice(1) |>
  ungroup() |>
  mutate(party_label = unname(party_labels[party]))

if (anyNA(winners$party_label)) {
  stop("Unmapped party code in the district forecast.")
}

geo_path <- tempfile(fileext = ".geojson")
invisible(request("https://zweitstimme.org/data/ltw_wahlkreise_be.geojson") |>
  req_user_agent("zweitstimme-docs") |>
  req_timeout(120) |>
  req_perform(path = geo_path))

constituencies <- st_read(geo_path, quiet = TRUE) |>
  mutate(wkr = as.integer(wkr))
unlink(geo_path)

map_data <- constituencies |>
  left_join(winners, by = "wkr")

if (anyNA(map_data$party_label)) {
  stop("Constituency geometry did not match the district forecast on wkr.")
}

party_order <- c("CDU", "SPD", "Grüne", "FDP", "Linke", "AfD", "BSW", "Sonstige")
party_order <- party_order[party_order %in% map_data$party_label]

theme_map <- function() {
  theme_zs() +
    theme(
      legend.position = "bottom",
      legend.direction = "horizontal",
      legend.title.position = "top",
      legend.title = element_text(size = 8, face = "plain"),
      legend.text = element_text(size = 7.5),
      legend.key.height = unit(0.28, "cm"),
      legend.key.width = unit(0.4, "cm"),
      legend.margin = margin(t = 0, r = 0, b = 0, l = 0),
      legend.box.margin = margin(t = 2, r = 0, b = 0, l = 0),
      axis.text = element_blank(),
      axis.title = element_blank(),
      axis.ticks = element_blank(),
      panel.grid = element_blank(),
      plot.margin = margin(2, 4, 0, 4)
    )
}

winner_map <- ggplot(map_data) +
  geom_sf(aes(fill = party_label), colour = "white", linewidth = 0.15) +
  scale_fill_manual(values = zs_colours, breaks = party_order, name = "Predicted winner") +
  coord_sf(datum = NA, expand = FALSE) +
  guides(fill = guide_legend(
    title.position = "top",
    title.hjust = 0.5,
    nrow = 1,
    override.aes = list(colour = "grey80", linewidth = 0.15)
  )) +
  theme_map()

probability_map <- ggplot(map_data) +
  geom_sf(aes(fill = probability), colour = "grey45", linewidth = 0.15) +
  scale_fill_gradient(
    low = "#d6e4f0",
    high = "#08306b",
    limits = c(0, 100),
    breaks = c(0, 50, 100),
    name = "Win probability"
  ) +
  coord_sf(datum = NA, expand = FALSE) +
  guides(fill = guide_colourbar(
    direction = "horizontal",
    title.position = "top",
    title.hjust = 0.5,
    barwidth = unit(34, "mm"),
    barheight = unit(2.6, "mm")
  )) +
  theme_map()

forecast_map <- winner_map + probability_map +
  plot_layout(widths = c(1, 1)) +
  plot_annotation(
    title = "Berlin constituencies: predicted winner and win probability",
    caption = paste(
      "Constituency boundaries come from zweitstimme.org/data/ltw_wahlkreise_be.geojson and are not part of the Forecast API.",
      "Win probabilities are on a 0–100 scale.",
      "Source: zweitstimme.org Forecast API, /v2/state/be/districts.json, accessed 2 December 2026.",
      sep = "\n"
    ),
    theme = theme(
      plot.title = element_text(
        face = "bold", size = 12, family = "Fira Sans",
        margin = margin(b = 4), hjust = 0
      ),
      plot.title.position = "plot",
      plot.caption = element_text(
        size = 8, colour = "grey40", hjust = 0, family = "Fira Sans",
        margin = margin(t = 6), lineheight = 1.05
      ),
      plot.caption.position = "plot",
      plot.background = element_rect(fill = "white", colour = NA),
      plot.margin = margin(4, 6, 2, 6)
    )
  )

save_zs(forecast_map, "forecast_map", height = 6.2)
