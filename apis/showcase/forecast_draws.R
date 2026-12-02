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
library(tidyr)
library(ggdist)

# Posterior vote shares for the Berlin Abgeordnetenhaus election.
# data$draws holds 4,000 vectors on the 0-1 share scale. Multiply by 100
# for the axis. oth is the residual category: omit it, and do not
# renormalise the party shares after dropping it.
forecast_api <- "https://forecast.api.zweitstimme.org"

payload <- request(paste0(forecast_api, "/v2/state/be/draws.json")) |>
  req_user_agent("zweitstimme-docs") |>
  req_timeout(120) |>
  req_perform() |>
  resp_body_json()

party_labels <- c(
  cdu = "CDU",
  spd = "SPD",
  gru = "Grüne",
  fdp = "FDP",
  lin = "Linke",
  afd = "AfD",
  bsw = "BSW"
)

draws <- bind_rows(payload$data$draws) |>
  select(all_of(names(party_labels))) |>
  mutate(across(everything(), ~ .x * 100)) |>
  pivot_longer(everything(), names_to = "code", values_to = "share") |>
  mutate(party = unname(party_labels[code]))

# Lowest median first, so ggplot places the highest median at the top.
party_order <- draws |>
  group_by(party) |>
  summarise(median_share = median(share), .groups = "drop") |>
  arrange(median_share) |>
  pull(party)

draws <- draws |>
  mutate(party = factor(party, levels = party_order))

# Share of draws at or above 5 percent, in percent with one decimal.
# One label per row, in a column just to the right of every slab.
label_x <- max(draws$share) + 1.6
above <- draws |>
  group_by(party, .drop = FALSE) |>
  summarise(pct_above = 100 * mean(share >= 5), .groups = "drop") |>
  mutate(label = sprintf("%.1f%%", pct_above))

forecast_draws <- ggplot(draws, aes(x = share, y = party, fill = party)) +
  stat_halfeye(
    orientation = "horizontal",
    normalize = "groups",
    scale = 0.8,
    .width = 0.95,
    show_interval = FALSE,
    shape = 21,
    point_fill = "white",
    point_colour = "grey20",
    point_size = 1.7,
    stroke = 0.3,
    slab_colour = NA
  ) +
  geom_vline(xintercept = 5, linetype = "dashed", colour = "grey25", linewidth = 0.4) +
  geom_text(
    data = above,
    aes(x = label_x, y = party, label = label),
    inherit.aes = FALSE,
    hjust = 0,
    vjust = 0.5,
    size = 3.05,
    colour = "grey15",
    family = "Fira Sans"
  ) +
  scale_fill_manual(values = zs_colours) +
  scale_x_continuous(
    name = "Vote share (%)",
    breaks = seq(0, 100, by = 5),
    limits = c(0, label_x + 7),
    expand = c(0, 0)
  ) +
  scale_y_discrete(name = NULL, expand = expansion(add = c(0.45, 0.85))) +
  labs(
    title = "Berlin 2026: posterior vote shares",
    subtitle = "4,000 draws. The line is the 5 percent threshold.",
    caption = paste0(
      "Source: zweitstimme.org Forecast API, /v2/state/be/draws.json, accessed 2 December 2026.\n",
      "Draws are vote shares rescaled from 0–1; the residual category is omitted.\n",
      "The published forecast still refers to the September 2026 election."
    )
  ) +
  theme_zs() +
  theme(panel.grid.major.y = element_blank())

save_zs(forecast_draws, "forecast_draws", height = 5.6)
