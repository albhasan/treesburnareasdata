#!/usr/bin/env Rscript
###############################################################################
# PROCESS DETER TO PRODUCE THE DATA REQUIRED BY THE EDA'S FIGURES.
###############################################################################

library(dplyr)
library(forcats)
library(ggplot2)
library(ggsankey)
library(magrittr)
library(readr)
library(sf)
library(stringr)
library(terra)
library(tibble)
#library(treemapify)
library(tidyr)
library(units)

library(treesburnareas)


# NOTE: Do NOT use data.table because it scrambles the data in the sf object.


#---- Configuration ----

stopifnot("data directorny not found" = dir.exists("./data"))
stopifnot("Old RDA files found!" =
          length(list.files(path = "./data", pattern = "*.rda")) == 0)

reuse_temporal_files <- FALSE

# Inputs
prodes_year     <- "2022"
prodes_raster   <- "/home/alber/Documents/data/treesburnedareas/prodes_raster.tif"
prodes_viewdate <- "/home/alber/Documents/data/treesburnedareas/prodes_viewdate.tif"
deter_gpkg      <- "/home/alber/Documents/data/treesburnedareas/deter_qgis.gpkg"
deter_lyr       <- "deter_qgis"



# Outputs
tmp_dir <- "/home/alber/Documents/data/treesburnedareas/tmp"

# Validation
stopifnot("GeoPackage with DETER data not found! Use DETER scripts" =
          file.exists(deter_gpkg))
stopifnot("PRODES raster not found! Use script process_prodes.R" =
          file.exists(prodes_raster))
stopifnot("PRODES view dates raster not found! Use script procss_prodes.R" =
          file.exists(prodes_viewdate))
stopifnot("Temporal directory not found!" = dir.exists(tmp_dir))

# Get PRODES codes.
prodes_codes <-
    treesburnareas::get_prodes_codes() %>%
    # NOTE: This throws a warning, but the filter takes care of introduced NAs.
    tidyr::pivot_longer(cols = -tidyselect::any_of("prodes_code"),
                        names_to = c("X1", "source", "year"),
                        names_sep = "_",
                        values_to = "prodes_class") %>%
    suppressWarnings() %>%
    # NOTE: Use source == "shp" for PRODES year 2021 and before and "gpkg" from
    #       2022 on.
    dplyr::filter(source == "gpkg",
                  year == prodes_year) %>%
    dplyr::select(prodes_code, prodes_class) %>%
    (function(x){
 stopifnot("No PRODES codes found for the given year and source" = nrow(x) > 0)
        return(x)
    }) %>%
    (function(x) {
         x %>%
            dplyr::pull(prodes_class) %>%
            magrittr::set_names(as.character(x[["prodes_code"]])) %>%
            return()
    })


#---- Load data ----

# Keep the geometry separated from the data.
sarea_sf <-
    deter_gpkg %>%
    sf::read_sf(layer = deter_lyr) %>%
    dplyr::mutate(subarea_id = as.integer(subarea_id)) %>%
    (function(x) {
        stopifnot("Expected geometry type POLYGON" =
    as.character(sf::st_geometry_type(x, by_geometry = FALSE)) == "POLYGON"
        )
        return(x)
    }) %>%
    (function(x) {
        stopifnot("subarea_id isn't unique!" = 
            nrow(x) == length(unique(x$subarea_id)))
        return(x)
    }) %>%
    dplyr::mutate(view_date = lubridate::as_date(view_date),
                  year = treesburnareas::compute_prodes_year(view_date)) %>%
    dplyr::filter(!is.na(xy_id),
                  !is.na(subarea_ha),
                  subarea_ha > 0,
                  in_prodes == 1,
                  year <= as.integer(prodes_year)) %>%
    sf::st_cast(to = "POLYGON",
                do_split = FALSE) %>%
    dplyr::select(-x, -y) %>%
    dplyr::distinct(xy_id, view_date, .keep_all = TRUE) %>%
    dplyr::arrange(xy_id, view_date) %>%
    # NOTE: This throws a warning because sf::st_centroid assumes attributes 
    #       are constant over geometries
    (function(x) {
        stopifnot("Scrambled subarea ids found!" = 
                      treesburnareas::test_centroids(x))
        invisible(x)
    }) %>%
    suppressWarnings()


sarea_tb <-
    sarea_sf %>%
    sf::st_drop_geometry()


stopifnot("Subarea missmatch!" = nrow(sarea_sf) == nrow(sarea_tb))
stopifnot("Some subareas are missing subarea_id" =
          length(unique(sarea_sf$subarea_id)) == nrow(sarea_sf))
stopifnot("The subareas only have one trajectory step. Nothing more to do!" =
          length(unique(sarea_sf$subarea_id)) >
          length(unique(sarea_sf$xy_id)))

rm(deter_lyr)
rm(deter_gpkg)


#---- Prepare data ----

sarea_flat_sf <-
    sarea_sf %>%
    treesburnareas::get_flat_subarea()

rm(sarea_sf)

# NOTE: To save time, check if we already did this computation.
subarea_prodes_file <- file.path(tmp_dir, "prodes_subarea.rds")
if (reuse_temporal_files && file.exists(subarea_prodes_file)) {
    warning("Existing version of subarea_prodes. I'm gonna use it!")
    subarea_prodes <- readRDS(subarea_prodes_file)
} else {
    subarea_prodes <-
        terra::extract(x = terra::rast(prodes_raster),
                       y = terra::vect(sarea_flat_sf),
                       fun = treesburnareas::the_mode,
                       ID = FALSE,
                       weights = FALSE,
                       exact = FALSE,
                       touches = FALSE,
                       bind = FALSE,
                       raw = FALSE)
    saveRDS(subarea_prodes, file = subarea_prodes_file)
}

# Get the PRODES' view date mode in each subarea.
# NOTE: To save time, check if we already did this computation.
subarea_prodes_date_file <- file.path(tmp_dir, "prodes_subarea_date.rds")
if (reuse_temporal_files && file.exists(subarea_prodes_date_file)) {
    warning("Existing version of subarea_prodes_date_found. I'm gonna use it!")
    subarea_prodes_date <- readRDS(subarea_prodes_date_file)
} else {
    subarea_prodes_date <-
        terra::extract(x = terra::rast(prodes_viewdate),
                       y = terra::vect(sarea_flat_sf),
                       fun = the_mode,
                       ID = FALSE,
                       weights = FALSE,
                       exact = FALSE,
                       touches = FALSE,
                       bind = FALSE,
                       raw = FALSE)
    saveRDS(subarea_prodes_date, file = subarea_prodes_date_file)
}

sarea_flat_sf <- cbind(sarea_flat_sf, subarea_prodes, subarea_prodes_date)

rm(subarea_prodes, subarea_prodes_date)
rm(subarea_prodes_file, subarea_prodes_date_file)
rm(prodes_raster, prodes_viewdate)

subarea_prodes <-
    sarea_flat_sf %>%
    sf::st_drop_geometry() %>%
    tibble::as_tibble() %>%
    dplyr::mutate(prodes_date = as.Date(prodes_date, origin = "1970-01-01"),
                  prodes_code = as.integer(prodes_code),
                  prodes_name = dplyr::recode(prodes_code,
                                              !!!prodes_codes,
                                              .default = NA_character_,
                                              .missing = NA_character_)) %>%
    dplyr::select(-prodes_code) %>%
    dplyr::rename(classname = prodes_name,
                  view_date = prodes_date) %>%
    dplyr::mutate(data_source = "PRODES") %>%
    dplyr::filter(!is.na(classname),
                  !is.na(view_date))

stopifnot("Unique xy_ids expected" =
          length(unique(subarea_prodes[["xy_id"]])) == nrow(subarea_prodes))


#---- Join subarea_prodes to DETER subareas ----

sarea_tb <-
    sarea_tb %>%
    dplyr::mutate(data_source = "DETER") %>%
    dplyr::bind_rows(subarea_prodes)

rm(subarea_prodes)


#---- Make sure the columns are filled for DETER & PRODES ----

sarea_tb <-
    sarea_tb %>%
    dplyr::select(classname, quadrant, path_row, view_date, sensor, satellite,
                  areauckm, uc, areamunkm, municipali, geocodibge, uf,
                  xy_id, subarea_ha, in_prodes, year, data_source) %>%
    dplyr::mutate(year = treesburnareas::compute_prodes_year(view_date))

sarea_tb %>%
    dplyr::summarise(dplyr::across(dplyr::everything(), ~ sum(is.na(.))))

stopifnot("Number of VIEW_DATES should match number of PRODES years" =
    length(unique(colSums(is.na(sarea_tb[, c("VIEW_DATE", "year")])))) == 1)

stopifnot("Scrambled subarea ids found!" = test_centroids(subarea_sf))

subarea_sf <- sarea_flat_sf
subarea_tb <- sarea_tb
rm(sarea_flat_sf)
rm(sarea_tb)


#---- Check for non-utf8 characters ----

stopifnot("Invalid characters found in subarea_tb!" = all(sapply(
    dplyr::select(sf::st_drop_geometry(subarea_tb), dplyr::where(is.character)),
    function(x){validUTF8(x)}
)))

stopifnot("Invalid characters found in subarea_sf!" = all(sapply(
    dplyr::select(sf::st_drop_geometry(subarea_sf), dplyr::where(is.character)),
    function(x){validUTF8(x)}
)))



#---- Save ----

# Save data to package.
usethis::use_data(subarea_tb, subarea_sf, overwrite = TRUE)

