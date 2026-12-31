## shared settings for estinel on Setonix, sourced by the scripts in pawsey/
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=${WORK:-/scratch/pawsey1362/$USER/estinel}
mkdir -p "$WORK/tmp"

## modules as in trend.t2m: a non-login shell needs Lmod first
if ! type module >/dev/null 2>&1; then source /etc/profile; fi
module load pawseyenv/2024.05 singularity/4.1.0-slurm rclone/1.68.1 2>/dev/null
command -v singularity >/dev/null || { echo "singularity not found after module load" >&2; exit 1; }
RUN=${RUN:-"singularity exec $MYSOFTWARE/sif_lib/gdal-r-python-extras_2026-10-25.sif"}

## bucket keys: the pawsey1197 profile in ~/.aws/credentials (GDAL) and the
## rclone remote of the same name. Nothing secret lives in this repo.
export AWS_PROFILE=${AWS_PROFILE:-pawsey1197}
REMOTE=${REMOTE:-pawsey1197:estinel}

## targets keeps its store in WORK; it is disposable (see _targets.R)
export TAR_CONFIG=$WORK/targets.yaml
export TMPDIR=$WORK/tmp
export ESTINEL_WORKERS=${ESTINEL_WORKERS:-16}
export GDAL_CACHEMAX=256 GDAL_HTTP_CONNECTTIMEOUT=30 GDAL_HTTP_TIMEOUT=120
export OMP_NUM_THREADS=1
