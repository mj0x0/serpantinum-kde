# Screenshots

Everything the main README embeds. WebP throughout — the whole set is under 3 MB, which is
less than a couple of the original PNGs.

Stills come straight from the shell's own capture (`qs ipc call screenshot toggle`) or
Spectacle, then:

    magick <in>.png -resize 1400x\> -quality 82 -define webp:method=6 <name>.webp

The `vid-*.webp` files are animated WebP, converted from the recorder's output. Those need
tone mapping: gpu-screen-recorder captures HDR10 (`yuv420p10le`, `bt2020nc`, `smpte2084`),
and converting straight to 8-bit reads PQ values as sRGB, which comes out grey and flat.

    TM="zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,\
    tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p"
    ffmpeg -i <in>.mkv -vf "$TM,fps=14,scale=900:-2" -loop 0 -q:v 70 vid-<name>.webp

Add `setpts=0.5*PTS` to speed a long clip up, and crop before the tone map, not after.

Captions live in the main README. Check a new one against the image at full size — several
were wrong the first time round, written from thumbnails.
