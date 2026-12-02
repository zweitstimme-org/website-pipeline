library(ggplot2)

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

polls <- fetch_polls(list(
  scope = "federal",
  election_key = "BUND",
  published_from = "2009-01-01",
  sort = "published_date",
  include_results = "true",
  limit = 10000
))

greens <- polls |>
  select(published_date, results) |>
  unnest(results) |>
  filter(party_key == "GRUENE") |>
  mutate(
    published_date = as.Date(published_date),
    percentage = as.numeric(percentage)
  ) |>
  filter(!is.na(percentage))

marks <- tibble(
  date = as.Date(c("2011-03-11", "2019-05-26")),
  label = c("Fukushima", "European election")
)

p <- ggplot(greens, aes(published_date, percentage)) +
  geom_vline(
    data = marks,
    aes(xintercept = date),
    linetype = "dashed",
    linewidth = 0.3
  ) +
  geom_point(colour = "#1AA037", size = 1.2) +
  geom_text(
    data = marks,
    aes(x = date, y = 35, label = label),
    family = "Fira Sans",
    size = 3,
    hjust = -0.06,
    vjust = 0,
    colour = "grey20"
  ) +
  geom_hline(yintercept = 5, linetype = "dashed", linewidth = 0.3) +
  scale_x_date(
    breaks = seq(as.Date("2010-01-01"), as.Date("2025-01-01"), by = "5 years"),
    date_labels = "%Y",
    expand = expansion(mult = c(0.02, 0.12))
  ) +
  scale_y_continuous(labels = scales::label_percent(scale = 1), limits = c(0, 38)) +
  labs(
    x = NULL,
    y = "Polled vote share",
    title = "Green support when climate was salient",
    subtitle = "Federal polls for the Greens. The lines mark Fukushima and the 2019 European election.",
    caption = "Source: zweitstimme.org Polling API, election_key BUND, accessed 2 December 2026. The dashed horizontal line is 5 percent."
  ) +
  theme_zs()

save_zs(p, "polling_greens")
