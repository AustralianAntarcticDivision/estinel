#!/bin/bash --login
#SBATCH --job-name=estinel
#SBATCH --account=pawsey1362
#SBATCH --partition=work
#SBATCH --nodes=1 --ntasks=1 --cpus-per-task=18 --mem=32G
#SBATCH --time=03:00:00
#SBATCH --output=/scratch/pawsey1362/%u/estinel/estinel-%j.out
## one update of estinel: new scenes, markers, catalogue, browser page.
## Run by scrontab.txt, or by hand from the repo root:
##   sbatch pawsey/daily.sh live
##   sbatch pawsey/daily.sh trial <name> <site,site,...>   # writes to test/<name>/
## The mode is an argument because Pawsey sets SBATCH_EXPORT=NONE: variables
## set before sbatch never reach the job, and a trial would run as live.
cd "${SLURM_SUBMIT_DIR:-$PWD}"
unset ESTINEL_PREFIX ESTINEL_LOCATIONS
case "$1" in
  live) ;;
  trial) export ESTINEL_PREFIX=test/${2:?trial needs a name} ESTINEL_LOCATIONS=${3:?trial needs sites}
         WORK=/scratch/pawsey1362/$USER/estinel/test/$2 ;;
  *) echo "usage: daily.sh live | trial <name> <sites>" >&2; exit 2 ;;
esac
source pawsey/config.sh
echo "estinel $*: $(date -u +%FT%TZ) $(git log -1 --format='%h %s')"

## one run at a time; the lock goes when the process does
exec 9>"$WORK/daily.lock"
flock -n 9 || { echo "another run holds $WORK/daily.lock: not starting"; exit 0; }

status=0
$RUN Rscript -e "targets::tar_config_set(store = '$WORK/_targets')" \
             -e 'targets::tar_make(reporter = "balanced")' || { echo "pipeline FAILED" >&2; status=1; }

## the pages read data files the pipeline writes, so they go up only with them
if [ "$1" = live ] && [ $status = 0 ]; then
  for f in nav.js contrast.js map.html strip.html catalog-browser.html coastline.json coast.json; do
    rclone copyto --checksum inst/docs/$f "$REMOTE/catalog/$f" || { echo "$f FAILED" >&2; status=1; }
  done
  if [ $status = 0 ]; then
    $RUN Rscript -e "piggyback::pb_upload('$WORK/_targets/image-catalog.json.gz', repo = 'AustralianAntarcticDivision/estinel', tag = 'catalog-data')" \
      || { echo "GitHub release copy FAILED" >&2; status=1; }
  fi
fi
rm -rf "$WORK"/tmp/Rtmp*
echo "estinel: done $(date -u +%FT%TZ), status $status"
exit $status
