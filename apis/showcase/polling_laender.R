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
  library(purrr)
})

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

# Stored scope codes. "nw" is not one of them; an unknown scope silently
# returns the federal series. State polls are selected by scope alone.
lands <- c(
  bb = "Brandenburg",
  be = "Berlin",
  bw = "Baden-Württemberg",
  by = "Bayern",
  hb = "Bremen",
  he = "Hessen",
  hh = "Hamburg",
  mv = "Mecklenburg-Vorpommern",
  ni = "Niedersachsen",
  nrw = "Nordrhein-Westfalen",
  rp = "Rheinland-Pfalz",
  sh = "Schleswig-Holstein",
  sl = "Saarland",
  sn = "Sachsen",
  st = "Sachsen-Anhalt",
  th = "Thüringen"
)

# CDU and CSU are one series. The federal key CDU_CSU is never plotted here.
party_labels <- c(
  CDU = "CDU/CSU",
  CSU = "CDU/CSU",
  SPD = "SPD",
  GRUENE = "Grüne",
  AFD = "AfD",
  LINKE = "Linke",
  FDP = "FDP"
)
party_levels <- c("CDU/CSU", "SPD", "Grüne", "AfD", "Linke", "FDP")

pages <- map(names(lands), function(code) {
  fetch_polls(list(
    scope = code,
    published_from = "2021-01-01",
    sort = "published_date",
    include_results = "true",
    limit = 10000
  )) |>
    transmute(
      land = unname(lands[[code]]),
      id,
      published_date = as.Date(published_date),
      results
    )
})

# A party that was not asked is absent. CDU and CSU in the same poll are added.
long <- bind_rows(pages) |>
  unnest(results) |>
  filter(party_key != "CDU_CSU") |>
  mutate(
    party = unname(party_labels[party_key]),
    percentage = as.numeric(percentage)
  ) |>
  filter(!is.na(party), !is.na(percentage)) |>
  group_by(land, id, published_date, party) |>
  summarise(percentage = sum(percentage), .groups = "drop") |>
  mutate(
    land = factor(land, levels = unname(lands)),
    party = factor(party, levels = party_levels),
    month = as.Date(format(published_date, "%Y-%m-15"))
  )

# Equal-weighted monthly mean. A gap longer than three months is not joined,
# so a missing party is not drawn as a bridge across the silence.
monthly <- long |>
  group_by(land, party, month) |>
  summarise(share = mean(percentage), .groups = "drop") |>
  arrange(land, party, month) |>
  group_by(land, party) |>
  mutate(segment = cumsum(c(0L, diff(as.integer(month)) > 100))) |>
  ungroup()

p <- ggplot() +
  geom_point(
    data = long,
    aes(published_date, percentage, colour = party),
    size = 0.55, alpha = 0.5, show.legend = FALSE
  ) +
  geom_line(
    data = monthly,
    aes(month, share, colour = party, group = interaction(land, party, segment)),
    linewidth = 0.45
  ) +
  facet_wrap(~ land, ncol = 4) +
  scale_colour_manual(values = zs_colours, breaks = party_levels, name = NULL) +
  scale_y_continuous(
    name = "Vote share (%)",
    limits = c(0, NA),
    expand = expansion(mult = c(0, 0.04))
  ) +
  scale_x_date(
    name = NULL,
    date_breaks = "2 years",
    date_labels = "%Y",
    expand = expansion(mult = c(0.03, 0.04))
  ) +
  labs(
    title = "State polls since 2021",
    subtitle = "Dots are polls; the line is the monthly mean. CDU and CSU are drawn as one series.",
    caption = "Source: zweitstimme.org Polling API, accessed 2 December 2026. Bremen's public series is thin."
  ) +
  theme_zs() +
  theme(
    legend.position = "bottom",
    legend.text = element_text(size = 8),
    legend.key.width = unit(1.1, "lines"),
    legend.margin = margin(2, 0, 0, 0),
    strip.text = element_text(face = "bold", size = 7.5, margin = margin(2, 1, 2, 1)),
    axis.text = element_text(size = 6.5),
    panel.spacing = unit(0.45, "lines")
  ) +
  guides(colour = guide_legend(
    nrow = 1,
    override.aes = list(alpha = 1, linewidth = 0.8, size = 1.6)
  ))

save_zs(p, "polling_laender", height = 8.6)
