#!/bin/bash
###############################################################################
# DOWNLOAD INPE WEATHER PREDICTIONS
###############################################################################

OUT_DIR="${HOME}/data/bam12_ensm"
[ -d "${OUT_DIR}" ] || { echo "ERROR: Directory ${OUT_DIR} does not exist!" >&2; exit 1; }

URL="https://dataserver.cptec.inpe.br/dataserver_subsaz/calibrated/t2mt_mnth/totals/"

wget -e robots=off -m -np -R .html,.tmp -nH -U mozilla -nH --cut-dirs=4 -P "${OUT_DIR}" -t 5 -A '*.dat' ${URL}
wget -e robots=off -m -np -R .html,.tmp -nH -U mozilla -nH --cut-dirs=4 -P "${OUT_DIR}" -t 5 -A '*.ctl' ${URL}

exit 0
