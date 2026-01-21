#!/usr/bin/Rscript

###############################################################################
# DOWNLOAD BRAZILIAN STATES VECTOR.
# 2024-10-16
###############################################################################

library(dplyr)
library(geobr)
library(sf)

out_dir <- "~/Documents/data/geodata"
out_file <- file.path(out_dir, "brazilian_states_2010.gpkg")

if (!dir.exists(out_dir))
    stop(sprintf("Output directory not found: %s", out_dir))

sf::sf_use_s2(FALSE)

br_state <-
    geobr::read_state(year = 2010) %>%
    sf::st_make_valid()

stopifnot("Brazilian states are invalid!" = all(sf::st_is_valid(br_state)))

sf::st_write(br_state, out_file)

