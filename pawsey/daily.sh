#!/bin/bash --login
#SBATCH --job-name=estinel
#SBATCH --account=pawsey1362
#SBATCH --partition=work
#SBATCH --nodes=1 --ntasks=1 --cpus-per-task=18 --mem=32G
#SBATCH --time=03:00:00
#SBATCH --output=/scratch/pawsey1362/%u/estinel/estinel-%j.out
## one update of estinel: new scenes, markers, catalogue, browser page.
## Run by scrontab.txt, or by hand from the repo root:
##   sbatch pawsey/daily.sh
## A trial that cannot touch the live site:
##   ESTINEL_PREFIX=test/x ESTINEL_LOCATIONS=Casey_Station sbatch pawsey/daily.sh
cd "${SLURM_SUBMIT_DIR:-$PWD}"
source pawsey/config.sh
echo "estinel: $(date -u +%FT%TZ) $(git log -1 --format='%h %s')"

## one run at a time; the lock goes when the process does
exec 9>"$WORK/daily.lock"
flock -n 9 || { echo "another run holds $WORK/daily.lock: not starting"; exit 0; }

status=0
$RUN Rscript -e "targets::tar_config_set(store = '$WORK/_targets')" \
             -e 'targets::tar_make(reporter = "balanced")' || { echo "pipeline FAILED" >&2; status=1; }

if [ -z "$ESTINEL_PREFIX" ]; then
  rclone copyto --checksum inst/docs/catalog-browser.html "$REMOTE/catalog/catalog-browser.html" \
    || { echo "browser page FAILED" >&2; status=1; }
  if [ $status = 0 ]; then
    $RUN Rscript -e "piggyback::pb_upload('$WORK/_targets/image-catalog.json.gz', repo = 'AustralianAntarcticDivision/estinel', tag = 'catalog-data')" \
      || { echo "GitHub release copy FAILED" >&2; status=1; }
  fi
fi
rm -rf "$WORK"/tmp/Rtmp*
echo "estinel: done $(date -u +%FT%TZ), status $status"
exit $status
