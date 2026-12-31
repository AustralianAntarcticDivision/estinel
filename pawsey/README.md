# estinel on Setonix

| What | Where |
|---|---|
| Code | `$MYSOFTWARE/estinel`, a clone of this repo |
| Emperor colonies | `locations-private.csv` in the clone, copied by hand, not committed; positions are published in the catalogue |
| Work files, logs | `/scratch/pawsey1362/$USER/estinel` (disposable) |
| Schedule | `scrontab.txt`, 12:20 AWST daily, selected with `scron` |
| Container | `gdal-r-python-extras_2026-10-25.sif`, set in `config.sh` |
| Keys | the `pawsey1197` profile and rclone remote; none in this repo |
| Output | `https://projects.pawsey.org.au/estinel/` |

**Install or restore the schedule** (never `scrontab <file>`: it replaces every job):

    scron enable 60-estinel $MYSOFTWARE/estinel/pawsey/scrontab.txt
    scron diff; scron install

**Run now:** `sbatch pawsey/daily.sh live` from the clone.

**Trial that cannot touch the live site:**

    sbatch pawsey/daily.sh trial x Casey_Station

A site with no marker starts from 2015, so a trial makes about ten years of scenes
unless you write a marker under the test prefix first.

**Add a site:** add a row to `inst/extdata/locations.csv` and merge. The next run
fills it from 2015. Renaming a site makes it a new one.

**Coast strips** (`strip.html`): the page goes up with the others, its images do not.
They are fixed sets under `catalog/strips/<area>/`, about 50 MB each, put
there by hand with `rclone copy`. Upload a set before merging a link to it.
`casey-shackleton` uses the daily images in `shackleton`, so keep both.

**If a run fails,** read the newest `estinel-daily-*.out`. Rerunning is always safe:
finished scenes are skipped, and the last 10 days are checked again each time.
"catalogue would shrink" means the bucket listing came back short, or images were
deleted on purpose (then set `ESTINEL_ALLOW_SHRINK=1` once).
