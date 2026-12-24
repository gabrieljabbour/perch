#!/bin/bash
# assemble.sh FRAMES_DIR score.wav title.png out.mp4 [frame step used when rendering]
set -e; F=$1; ST=${5:-1}; L=$(mktemp); for s in 1 2 3 4 5 6 7 8 9; do for p in "$F"/s${s}_????.png; do echo "file '$(realpath "$p")'"; echo "duration $(python3 -c "print($ST/24)")"; done; done > "$L"
ffmpeg -loglevel error -y -f concat -safe 0 -i "$L" -loop 1 -framerate 24 -t 30 -i "$3" -i "$2" -filter_complex "
[0:v]fps=24,scale=1920:1080:flags=lanczos,unsharp=5:5:0.45:3:3:0,vignette=PI/6.5,noise=alls=3:allf=t,format=yuv420p[v];
[1:v]format=rgba,fade=t=in:st=28.0:d=0.6:alpha=1[t];
[v][t]overlay=enable='gte(t,28)',fade=t=in:st=0:d=0.5,fade=t=out:st=29.7:d=0.3[o]" -map "[o]" -map 2:a -t 30 -r 24 -c:v libx264 -preset medium -crf 18 -pix_fmt yuv420p -c:a aac -b:a 256k -movflags +faststart "$4"
