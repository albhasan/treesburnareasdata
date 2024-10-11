#!/bin/bash
###############################################################################
# EXPORT DETER SHP TO GEOPACKAGE AND FIX THEIR POLYGONS.
# EXPORT FIRE SPOTS
###############################################################################

echo "DEPRECATED: Use QGIS instead (process_deter_qgis)"
exit 1

#---- Setup ----

# Path to the DETER file downloaded from TERRABRASILIS
DETER_SHP="/home/alber/data/terrabrasilis/amazonia_legal/deter-amz-deter-public_TEST.shp"

# Path to PRODES' vector mask.
PRODES_GPKG="/home/alber/Documents/data/treesburnedareas/prodes_mask.gpkg"
PRODES_MASK="prodes_mask"

# Path to fire data.
FIRE_DIR="/home/alber/data/queimadas/focos_queimadas/NPP-375"

# Path to GRASS GIS database.
GRASS_DATA="/home/alber/Documents/grassdata"
GRASS_DB=deter
GRASS_MS="${GRASS_DATA}/${GRASS_DB}/PERMANENT"

# Path to results.
OUT_GPKG="/home/alber/Documents/data/deter/amazonia_legal/"\
"deter_subareas_grass.gpkg"
OUT_LAYER_SUBAREAS=deter_subareas
OUT_LAYER_FIRE_SPOTS=fire_spots

# Path to temporal directory.
TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp/}$(basename $0).XXXXXXXXXXXX")


#---- Utilitary functions ----

is_file_valid () {
    if [ -f "$1" ]; then
        echo "INFO: File found: $1"
    else
        echo "ERROR: Missing file: $1"
        exit 1
    fi
}

is_dir_valid () {
    if [ -d "$1" ]; then
        echo "INFO: Directory found: $1" 
    else
        echo "ERROR: Missing directory: $1"
        exit 1
    fi
}


#---- Validation ----

if command -v grass &> /dev/null; then
        echo "INFO: grass gis found!"
    else
        echo "ERROR: grass gis could not be found. Please install it."
        exit 1
fi

if command -v ogr2ogr &> /dev/null; then
        echo "INFO: ogr2ogr found!"
    else
        echo "ERROR: ogr2ogr could not be found. Please install it."
        exit 1
fi

is_file_valid "$DETER_SHP"
is_file_valid "$PRODES_GPKG"
is_dir_valid "$GRASS_DATA"
is_dir_valid "$FIRE_DIR"
is_dir_valid "$TMP_DIR"

if [ -d "${GRASS_DATA}/${GRASS_DB}" ]; then
    echo "ERROR: GRASS GIS location ${GRASS_DB} already exists in: ${GRASS_DATA}" 
    exit 1
fi

if [ -f "${OUT_GPKG}" ]; then
    echo "ERROR: Output GeoPackage already exits: ${OUT_GPKG}" 
    #exit 1
fi



#---- Create a GRASS location using DETER properties ----

grass -e -c ${DETER_SHP} ${GRASS_DATA}/${GRASS_DB}



#---- Import PRODES mask ----

grass ${GRASS_MS} --exec v.in.ogr \
    input=${PRODES_GPKG} \
    layer=${PRODES_MASK} \
    output=prodes_mask

# Add an ID.
grass ${GRASS_MS} --exec v.db.addcolumn \
    map=prodes_mask \
    columns="in_prodes integer"
grass ${GRASS_MS} --exec v.db.update \
    map=prodes_mask \
    col=in_prodes \
    query_column=DN



# ---- Import DETER ----

# NOTE: Do not clean polygons when importing!
# NOTE: The snap argument was taken from GRASS suggestions.
grass ${GRASS_MS} --exec v.in.ogr -c \
    input=${DETER_SHP} \
    output=deter \
    snap=1e-06 \
    min_area=900

# Use the CAT code as an ID.
grass ${GRASS_MS} --exec v.db.addcolumn \
    map=deter \
    columns="deter_warning int"
grass ${GRASS_MS} --exec v.db.update \
    map=deter \
    col=deter_warning \
    qcol=cat

# Clean polygons.
grass ${GRASS_MS} --exec v.clean -c \
    input=deter \
    output=deter_subareas \
    type=boundary \
    tool=rmline,rmdangle,rmsa,break,bpol,rmdupl,rmarea,rmbridge \
    threshold=0,-1,0,0,0,0,900,0

# NOTE: Do not Add centroids because it converts islands into polygons. I 
#       didn't find a way to identify the islands on the table.
# grass ${GRASS_MS} --exec v.centroids input=deter_subareas_clean \
# output=deter_subareas

# Add xy_id. It is created by combining centroids' coordinates.
grass ${GRASS_MS} --exec v.to.db \
    map=deter_subareas \
    type=centroid option=coor \
    columns="x,y"
grass ${GRASS_MS} --exec v.db.update \
    map=deter_subareas \
    col=x \
    qcol="round(x, 6)"
grass ${GRASS_MS} --exec v.db.update \
    map=deter_subareas \
    col=y \
    qcol="round(y, 6)"
grass ${GRASS_MS} --exec v.db.addcolumn \
    map=deter_subareas \
    columns="xy_id varchar"
# NOTE: Polygons miss xy_id because they have overlap.
grass ${GRASS_MS} --exec v.db.update \
    map=deter_subareas \
    col=xy_id \
    qcol="x || ';' || y"
grass ${GRASS_MS} --exec v.db.dropcolumn \
    map=deter_subareas \
    columns=x,y

# Add area.
# NOTE: Polygons miss areas because they have overlap.
grass ${GRASS_MS} --exec v.to.db \
    map=deter_subareas \
    option=area type=boundary \
    columns=subarea_ha units=hectares

# Use PRODES mask to identify DETER warnings inside PRODES.
grass ${GRASS_MS} --exec v.type \
    input=deter_subareas \
    from_type=centroid \
    to_type=point \
    output=deter_point 
grass ${GRASS_MS} --exec g.remove -f \
    type=vect \
    name=deter_subareas
grass ${GRASS_MS} --exec v.db.addcolumn \
    map=deter_point \
    column="in_prodes INT"
grass ${GRASS_MS} --exec v.what.vect \
    map=deter_point \
    column=in_prodes \
    query_map=prodes_mask \
    query_column=in_prodes \
    dmax=0.0
grass ${GRASS_MS} --exec v.type \
    input=deter_point \
    from_type=point \
    to_type=centroid \
    output=deter_subareas
grass ${GRASS_MS} --exec g.remove -f \
    type=vect name=deter_point



#---- Import fire spots ----

# Merge the fire shapefiles.
find ${FIRE_DIR} -type f -iname "*.shp" \
    -exec ogr2ogr -update -append "${TMP_DIR}"/fire_spots.shp {} \
    -nln fire_spots \;

# Import fire shapefile to GRASS.
grass ${GRASS_MS} --exec v.import \
    input="${TMP_DIR}/fire_spots.shp" \
    output=fire_spots \
    extent=input

# Add xy_id to fire_spots.
grass ${GRASS_MS} --exec v.db.addcolumn \
    map=fire_spots \
    columns="xy_id varchar"
grass ${GRASS_MS} --exec v.what.vect --quiet \
    map=fire_spots \
    column=xy_id \
    query_map=deter_subareas \
    query_column=xy_id \
    dmax=0.0

# Export the results.
# NOTE: Some subareas are left without neither xy_id area.
# NOTE: Those subareas without xy_id are overlapped with some other subareas.

grass ${GRASS_MS} --exec v.out.ogr \
    input=deter_subareas \
    type=area \
    format=GPKG \
    output="${OUT_GPKG}" \
    output_layer=${OUT_LAYER_SUBAREAS}

grass ${GRASS_MS} --exec v.out.ogr \
    input=fire_spots \
    type=point \
    format=GPKG \
    output=${OUT_GPKG} \
    output_layer=${OUT_LAYER_FIRE_SPOTS}

exit 0
