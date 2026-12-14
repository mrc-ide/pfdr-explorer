# This script generates example model output data for
# testing and development purposes.
# It creates Parquet files for admin0, admin1, and admin2 levels with
# simulated prevalence data for a set of genetic variants over time.
# Once we have real model outputs, we can remove this script
# and use the real data instead.

library(arrow)
library(cli)
library(dplyr)
library(here)
library(tibble)
library(tidyr)
library(variantstring)

here::i_am("scripts/create_example_model_outputs.R")

# Constants

model_version <- "v0.1.0"

variants <- c(
  "crt:76:T",
  "k13:441:L",
  "k13:469:F",
  "k13:469:Y",
  "k13:561:H",
  "k13:574:L",
  "k13:622:I",
  "k13:675:V",
  "mdr1:86:Y"
)

# Combined kelch isn't a single locus, so variant_to_long() can't split it.
combined_kelch <- tibble(variant = "k13:combined", gene = "k13", mutation = "combined")

first_month <- as.Date("1990-01-01")
last_month <- as.Date("2024-12-01")

percent_per_whole <- 100

# Bob's list of modelled districts, pinned to one commit so it can't change under us.
included_districts_url <- "https://raw.githubusercontent.com/mrc-ide/PfDR-Inference/47d0be6/prevalence_mask/output/admin2_included_PAR100_2024.csv"

# District-months the model holds back, so the API and the app are tested on NA.
held_back_districts <- c("MLI.1.1_1", "ETH.3.1_1")
held_back_months <- c("2024-01", "2024-02", "2024-03")

# Functions

read_included_districts <- function(url) {
  districts <- tryCatch(
    read.csv(url, colClasses = "character", na.strings = "", encoding = "UTF-8"),
    error = function(e) cli_abort("Could not read {.url {url}}.")
  )
  # Comoros has no admin 2 level, so its three admin1 levels are re-used at admin2 level
  as_tibble(districts) |>
    transmute(admin0 = GID_0, admin1 = GID_1, admin2 = coalesce(GID_2, GID_1))
}

build_level_chunk <- function(level, regions_tbl) {
  base <- tidyr::crossing(regions_tbl, parsed_variants, date = months)

  row_count <- nrow(base)

  mean_prevalence <- rbeta(row_count, shape1 = 2.5, shape2 = 5.5)
  prevalence_sd <- pmax(0.003, pmin(0.18, rnorm(row_count, mean = 0.045, sd = 0.02)))
  median_prevalence <- pmin(1, pmax(0, mean_prevalence + rnorm(row_count, 0, prevalence_sd / 3)))
  lower_95 <- pmax(0, mean_prevalence - 1.96 * prevalence_sd)
  upper_95 <- pmin(1, mean_prevalence + 1.96 * prevalence_sd)

  output_table <- base |>
    mutate(
      date = format(date, "%Y-%m"),
      mean = mean_prevalence * percent_per_whole,
      median = median_prevalence * percent_per_whole,
      SD = prevalence_sd * percent_per_whole,
      lower_95 = lower_95 * percent_per_whole,
      upper_95 = upper_95 * percent_per_whole,
      exceedance_1 = 1 - pnorm(1, mean = median, sd = SD),
      exceedance_2 = 1 - pnorm(2, mean = median, sd = SD),
      exceedance_5 = 1 - pnorm(5, mean = median, sd = SD),
      exceedance_10 = 1 - pnorm(10, mean = median, sd = SD)
    ) |>
    mutate(across(starts_with("exceedance_"), ~pmin(1, pmax(0, .x)))) |>
    select(
      variant,
      gene,
      mutation,
      starts_with("admin"),
      date,
      mean,
      median,
      SD,
      lower_95,
      upper_95,
      exceedance_1,
      exceedance_2,
      exceedance_5,
      exceedance_10,
    ) |>
    mutate(across(c(mean, median, SD, lower_95, upper_95), ~round(.x, digits = 2))) |>
    mutate(across(starts_with("exceedance_"), ~round(.x, digits = 3)))

  if (level == 2) {
    output_table <- output_table |>
      mutate(across(mean:exceedance_10, ~if_else(admin2 %in% held_back_districts & date %in% held_back_months, NA, .x)))
  }

  output_table
}

write_level_table <- function(level, regions_tbl, target_chunk_rows = 500000L) {
  output_path <- file.path(output_dir, sprintf("admin%d.parquet", level))
  temporary_path <- paste0(output_path, ".tmp")
  if (file.exists(temporary_path)) {
    unlink(temporary_path)
  }

  # Limit each expanded table to roughly target_chunk_rows before writing it
  # as one or more row groups to the same Parquet file.
  regions_per_chunk <- max(1L, floor(target_chunk_rows / (nrow(parsed_variants) * length(months))))
  chunk_ids <- ceiling(seq_len(nrow(regions_tbl)) / regions_per_chunk)
  region_chunks <- split(seq_len(nrow(regions_tbl)), chunk_ids)

  output_stream <- NULL
  writer <- NULL
  total_rows <- 0

  on.exit({
    if (!is.null(writer)) {
      writer$Close()
    }
    if (!is.null(output_stream)) {
      output_stream$close()
    }
    if (file.exists(temporary_path)) {
      unlink(temporary_path)
    }
  }, add = TRUE)

  for (region_indices in region_chunks) {
    output_table <- build_level_chunk(level, regions_tbl[region_indices, , drop = FALSE])
    arrow_table_chunk <- arrow_table(output_table)

    if (is.null(writer)) {
      output_stream <- FileOutputStream$create(temporary_path)
      properties <- ParquetWriterProperties$create(names(output_table), compression = "zstd")
      writer <- ParquetFileWriter$create(
        arrow_table_chunk$schema,
        output_stream,
        properties = properties
      )
    }

    writer$WriteTable(arrow_table_chunk, chunk_size = min(100000L, nrow(output_table)))
    total_rows <- total_rows + nrow(output_table)
  }

  writer$Close()
  writer <- NULL
  output_stream$close()
  output_stream <- NULL

  if (!file.rename(temporary_path, output_path)) {
    cli_abort("Failed to move completed output to {.file {output_path}}.")
  }

  total_rows
}

# Steps

output_dir <- here("data", "model", model_version)
dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)

parsed_list <- variant_to_long(variants)
n_rows <- vapply(parsed_list, nrow, integer(1))
if (any(n_rows != 1)) {
  invalid_variants <- variants[n_rows != 1]
  cli_abort(c(
    "Expected each variant to parse to exactly 1 row via {.fn variant_to_long}, but got unexpected row counts for: {.val {unique(invalid_variants)}}.",
    "x" = "The variant string might not be single-locus."
  ))
}

parsed_variants <- bind_rows(Map(
  function(parsed_variant, variant) mutate(parsed_variant, variant = variant),
  parsed_list,
  variants
)) |>
  transmute(variant, gene, mutation = paste0(pos, aa)) |>
  bind_rows(combined_kelch)

admin2_regions <- read_included_districts(included_districts_url)
admin1_regions <- distinct(admin2_regions, admin0, admin1)
admin0_regions <- distinct(admin2_regions, admin0)

months <- seq.Date(first_month, last_month, by = "month")

set.seed(12345678)

admin0_rows <- write_level_table(0, admin0_regions)
admin1_rows <- write_level_table(1, admin1_regions)
admin2_rows <- write_level_table(2, admin2_regions)

cli_inform(c(
  "v" = "Wrote {.file admin0.parquet} with {admin0_rows} rows.",
  "v" = "Wrote {.file admin1.parquet} with {admin1_rows} rows.",
  "v" = "Wrote {.file admin2.parquet} with {admin2_rows} rows.",
  "i" = "Output directory: {.path {output_dir}}."
))
