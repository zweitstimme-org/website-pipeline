library(ggplot2)

zs_colours <- c(
  "CDU/CSU" = "black",
  "SPD" = "#E3000F"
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

save_zs <- function(plot, stem, height = 4.4) {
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

party_labels <- c(CDU_CSU = "CDU/CSU", SPD = "SPD")

polls <- fetch_polls(list(
  scope = "federal",
  election_key = "BUND",
  published_from = "2016-01-01",
  published_to = "2018-06-30",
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
  mutate(party = factor(party, levels = c("CDU/CSU", "SPD")))

# The SPD executive nominated Martin Schulz on 24 January 2017.
nominated <- as.Date("2017-01-24")

p <- ggplot(long, aes(published_date, percentage, colour = party)) +
  geom_vline(xintercept = nominated, linetype = "dashed", linewidth = 0.3) +
  geom_point(size = 1.4) +
  annotate(
    "text",
    x = nominated,
    y = max(long$percentage) + 1.5,
    label = "Schulz nominated",
    family = "Fira Sans",
    size = 3,
    hjust = -0.05
  ) +
  scale_colour_manual(values = zs_colours, name = NULL) +
  scale_x_date(date_labels = "%b %Y", date_breaks = "4 months") +
  scale_y_continuous(labels = scales::label_percent(scale = 1)) +
  labs(
    x = NULL,
    y = "Polled vote share",
    title = "The Schulz nomination, 2017",
    subtitle = "SPD support jumped after the nomination and was back down within a few months.",
    caption = "Source: zweitstimme.org Polling API, election_key BUND, accessed 2 December 2026. The line is 24 January 2017."
  ) +
  guides(colour = guide_legend(override.aes = list(size = 2))) +
  theme_zs()

save_zs(p, "polling_schulz")
