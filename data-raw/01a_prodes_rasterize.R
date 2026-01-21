#!/usr/bin/env Rscript
###############################################################################
# Proces PRODES data.
# - Rasterize PRODES using PRODES' shapefiles
#------------------------------------------------------------------------------
# NOTE: We rasterize the PRODES shapefiles to get acces to the VIEW_DATE column
#       and to be sure the raster VIEW_DATE fits the PRODES raster. Our PRODES
#       raster doesn't fit exactly the TerraBrasilies raster. This could, for
#       example, change the results of computing the mode in each DETER
#       subarea.
#------------------------------------------------------------------------------
# 2024-10-16
###############################################################################

library(dplyr)
library(readr)
library(sf)
library(tidyr)
library(terra)


#---- Set up ----

out_dir <- "/home/alber/Documents/data/treesburnedareas"
stopifnot("Output directory not found: " = dir.exists(out_dir))

prodes_year <- "2022"

prodes_raster   <- file.path(out_dir, "prodes_raster.tif")
prodes_viewdate <- file.path(out_dir, "prodes_viewdate.tif")
rm(out_dir)

# NOTE: Use the biome, not the Brazilian Legal Amazon.
data_dir <- "/home/alber/data/prodes/amazonia"
stopifnot("Data directory not found: " = dir.exists(data_dir))

prodes_gpkg <- file.path(data_dir, "prodes_amazonia.gpkg")
prodes_tif <- file.path(data_dir, 
    "prodes_amazonia_raster_2000_2022_v20231109.tif")

stopifnot("PRODES files not found!" = file.exists(prodes_gpkg, prodes_tif))
stopifnot("The PRODES year doesn't match the PRODES tif" =
          all(stringr::str_detect(basename(prodes_tif),
                                  pattern = prodes_year)))
stopifnot("Ouput file already exists!" = !(file.exists(prodes_raster)))
stopifnot("Ouput file already exists!" = !(file.exists(prodes_viewdate)))

#NOTE: Clouds are no longer part of PRODES raster. However, without them,
#      PRODES raster presents holes.
cloud_vf <- "cloud_biome"
def07_vf <- "accumulated_deforestation_2007_biome"
defor_vf <- "yearly_deforestation_biome"
#defsm_vf <- "yearly_deforestation_smaller_than_625ha_biome"
#defnf_vf <- "yearly_deforestation_nf_biome"
fores_vf <- "forest_biome"
hydro_vf <- "hydrography_biome"
nofor_vf <- "no_forest_biome"
resid_vf <- "residual_biome"



#---- Rasterize PRODES ----

# Get PRODES codes.
prodes_codes <-
    treesburnareas::get_prodes_codes() %>%
    tidyr::pivot_longer(cols = -tidyselect::any_of("prodes_code"),
                        names_to = c("X1", "source", "year"),
                        names_sep = "_",
                        values_to = "prodes_class") %>%
    #dplyr::filter(source %in% c("shp", "gpkg"),
    #              year == prodes_year) %>%
    dplyr::select(prodes_code, prodes_class) %>%
    (function(x) {
        stopifnot(
            "No PRODES codes found for the given type and year" = nrow(x) > 0
        )
        return(x)
    }) %>%
    # Remove classes that don't exits in PRODES of the given year.
    tidyr::drop_na(prodes_class) %>%
    (function(x) {
        x %>%
            dplyr::pull(prodes_code) %>%
            magrittr::set_names(x[["prodes_class"]]) %>%
            return()
    })

# Read PRODES' shapefiles.
cloud_sf <- 
    prodes_gpkg %>%
    sf::read_sf(layer = cloud_vf) %>%
    dplyr::filter(class_name == paste0("NUVEM_", prodes_year)) %>%
    (function(x) {
        stopifnot("No clouds found!" = nrow(x) > 0)
        return(x)
    })
fores_sf <- 
    prodes_gpkg %>%
    sf::read_sf(layer = fores_vf) %>%
    dplyr::filter(class_name == paste0("FOREST_", prodes_year)) %>%
    (function(x) {
        stopifnot("No forests found!" = nrow(x) > 0)
        return(x)
    })

def07_sf <- sf::read_sf(dsn = prodes_gpkg, layer = def07_vf)
defor_sf <- sf::read_sf(dsn = prodes_gpkg, layer = defor_vf)
hydro_sf <- sf::read_sf(dsn = prodes_gpkg, layer = hydro_vf)
nofor_sf <- sf::read_sf(dsn = prodes_gpkg, layer = nofor_vf)
resid_sf <- sf::read_sf(dsn = prodes_gpkg, layer = resid_vf)

#NOTE: Are small areas part of Prodes' raster? No, they aren't.

# Find the common names among PRODES' shapefiles.
common_names <- Reduce(intersect, lapply(
    list(cloud_sf, def07_sf, defor_sf, fores_sf, hydro_sf, nofor_sf, resid_sf), 
    colnames
))

# Bind the PRODES' shapefiles into one.
prodes_sf <- rbind(
    cloud_sf[cloud_sf$class_name == paste0("NUVEM_", prodes_year),
             common_names],
    def07_sf[common_names],
    defor_sf[common_names],
    fores_sf[common_names],
    hydro_sf[common_names],
    nofor_sf[common_names],
    resid_sf[common_names]
)
rm(cloud_sf, def07_sf, defor_sf, fores_sf, hydro_sf, nofor_sf, resid_sf,
   common_names)

stopifnot("Missmatch between PRODES' codes obtained versus expected !" = 
    sort(unique(prodes_sf$class_name)) %in% names(prodes_codes))

# Recode class names into integers.
prodes_sf <-
    prodes_sf %>%
    dplyr::mutate(prodes_code = dplyr::recode(class_name, !!!prodes_codes,
                                              .default = NA_integer_,
                                              .missing = NA_integer_)) %>%
    dplyr::select(prodes_code, image_date)


# Rasterize PRODES.
terra::rasterize(terra::vect(prodes_sf),
                 terra::rast(prodes_tif),
                 fun = "min",
                 field = "prodes_code",
                 background = 255,
                 touches = FALSE,
                 update = FALSE,
                 sum = FALSE,
                 cover = FALSE,
                 filename = prodes_raster,
                 overwrite = FALSE,
                 wopt = list(datatype = "INT1U",
                             gdal = c("COMPRESS=LZW",
                                      "BIGTIFF=YES"),
                             NAflag = 255))


#---- Rasterize PRODES' view date ----

# NOTE: Convert PRODES' image date to number of days since 1970-01-01.
if (inherits(prodes_sf[["image_date"]], what = "Date")) {
    prodes_date_sf <-
        prodes_sf %>%
        dplyr::filter(!is.na(image_date)) %>%
        dplyr::mutate(prodes_date = as.integer(as.Date(image_date)))
} else {
    prodes_date_sf <-
        prodes_sf %>%
        dplyr::filter(!is.na(image_date),
                      image_date != " ") %>%
        dplyr::mutate(prodes_date = as.integer(as.Date(image_date)))
}

terra::rasterize(x = terra::vect(prodes_date_sf),
                 y = terra::rast(prodes_tif),
                 fun = "min",
                 field = "prodes_date",
                 background = -32768,
                 touches = FALSE,
                 update = FALSE,
                 sum = FALSE,
                 cover = FALSE,
                 filename = prodes_viewdate,
                 overwrite = FALSE,
                 wopt = list(datatype = "INT2S",
                             gdal = c("COMPRESS=LZW",
                                      "BIGTIFF=YES"),
                             NAflag = -32768))

