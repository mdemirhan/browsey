#!/bin/bash
# clone.sh <raw|jpeg> <dest>: 2,000 clones (each its own inode)
set -e
kind=$1; dest=$2
rm -rf "$dest"; mkdir -p "$dest"
src=~/Library/Caches/browsey-dev/filmstrip-measure/src
ARW=~/Library/Caches/browsey-dev/guide-raw/2023_08_07_164049_1.ARW
for i in $(seq -w 1 2000); do
  if [[ $kind == raw ]]; then cp -c "$ARW" "$dest/DSC$i.ARW"
  else letters=(a b c d); l=${letters[$((10#$i % 4))]}; cp -c "$src/$l.jpg" "$dest/IMG_$i.JPG"; fi
done
