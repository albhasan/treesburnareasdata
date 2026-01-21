#!/bin/bash
###############################################################################
# EXPORT DETER SHP TO GEOPACKAGE AND FIX THEIR POLYGONS.
# NOTE: Use deter_public_vis.gpkg for visualization ONLY!
# 2024-10-21
###############################################################################



#---- Setup ----

# Path to the DETER file downloaded from TERRABRASILIS
DETER_SHP="/home/alber/data/terrabrasilis/amazonia_legal/deter-amz-deter-public.shp"

# Path to GRASS GIS database.
GRASS_DATA="/home/alber/Documents/grassdata"

# Path to results.
OUT_DETER="/home/alber/Documents/data/treesburnedareas/deter_public_vis.gpkg"
OUT_SUBAREAS="/home/alber/Documents/data/treesburnedareas/deter_subareas.gpkg"
SUBAREAS_LAYER=deter_subareas



#---- Utilitary functions ----

is_file_valid () {
    if [ -f "$1" ]; then
        echo "INFO: File found: $1"
    else
        echo "ERROR: Missing file: $1" >& 2
        exit 1
    fi
}

is_dir_valid () {
    if [ -d "$1" ]; then
        echo "INFO: Directory found: $GRASS_DATA"
    else
        echo "ERROR: Missing directory: $GRASS_DATA" >& 2
        exit 1
    fi
}



#---- Validation ----

if command -v ogr2ogr &> /dev/null; then
        echo "INFO: ogr2ogr found!"
    else
        echo "ERROR: ogr2ogr could not be found. Please install it." >& 2
        exit 1
fi

if command -v grass &> /dev/null; then
        echo "INFO: grass gis found!"
    else
        echo "ERROR: grass gis could not be found. Please install it." >& 2
        exit 1
fi

is_file_valid $DETER_SHP
is_dir_valid  $GRASS_DATA



#---- Import data to GeoPackage (only for qgis visualization) ----

ogr2ogr -nlt PROMOTE_TO_MULTI -f GPKG ${OUT_DETER} ${DETER_SHP}



#---- Import data to GRASS GIS ----

# NOTE: GRASS GIS is better at this than QGIS.

# Create a GRASS location using DETER properties.
grass -e -c ${DETER_SHP} ${GRASS_DATA}/deter

# Import DETER data to GRASS GIS.
# NOTE: The snap argument was taken from GRASS suggestion during the first 
#       import. See the bottom of this file.
grass ${GRASS_DATA}/deter/PERMANENT --exec v.in.ogr -2 -e -w \
    input=${DETER_SHP} \
    output=deter_public \
    type=boundary \
    snap=1e-06 

# Rename shapefile's FID column
grass ${GRASS_DATA}/deter/PERMANENT --exec v.db.renamecolumn \
    map=deter_public \
    column=fid,fidshp



#---- Export the results ----

grass ${GRASS_DATA}/deter/PERMANENT --exec v.out.ogr -c \
    input=deter_public \
    type=area \
    format=GPKG \
    output=${OUT_SUBAREAS} \
    output_layer=${SUBAREAS_LAYER}

exit 0

