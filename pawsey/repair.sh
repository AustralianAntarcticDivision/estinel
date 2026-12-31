#!/bin/bash --login
#SBATCH --job-name=estinel-repair
#SBATCH --account=pawsey1362
#SBATCH --partition=work
#SBATCH --nodes=1 --ntasks=1 --cpus-per-task=18 --mem=32G
#SBATCH --time=02:00:00
#SBATCH --output=/scratch/pawsey1362/%u/estinel/estinel-repair-%j.out
## one-off, live bucket: make the missing views of images already there.
## An image with no data at all stays incomplete.   sbatch pawsey/repair.sh
cd "${SLURM_SUBMIT_DIR:-$PWD}"
source pawsey/config.sh
$RUN Rscript pawsey/repair.R 16
