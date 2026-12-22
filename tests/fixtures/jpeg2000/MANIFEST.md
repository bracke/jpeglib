# JPEG 2000 fixtures

Inputs for `Jpeglib_Testing.Test_JPEG2000`. No script produced them; the exact
commands are recorded here. Tool versions: ffmpeg 6.1.1-3ubuntu5 (native
`jpeg2000` encoder and decoder), ImageMagick 7.1.1-43 Q16 (OpenJPEG 2.5.0
delegate), Pillow 10.2.0 with OpenJPEG 2.5.0 (system Python 3, used
interactively). Licence: generated for this project from synthetic ffmpeg
`testsrc2` frames; same licence as jpeglib.

## Source frames (not committed)

    ffmpeg -f lavfi -i testsrc2=size=61x43:rate=1 -frames:v 1 src-61x43.png
    ffmpeg -f lavfi -i testsrc2=size=48x32:rate=1 -frames:v 1 src-48x32.png

## External encodes

| File | Command |
|---|---|
| pillow-gray-53-lrcp.j2k | `python3 -c "from PIL import Image; Image.open('src-61x43.png').convert('L').save('pillow-gray-53-lrcp.j2k', no_jp2=True, irreversible=False, num_resolutions=3, progression='LRCP')"` |
| pillow-rgb-53-rpcl-tiles.j2k | `python3 -c "from PIL import Image; Image.open('src-61x43.png').convert('RGB').save('pillow-rgb-53-rpcl-tiles.j2k', no_jp2=True, irreversible=False, num_resolutions=3, progression='RPCL', offset=(5,3), tile_offset=(2,1), tile_size=(32,24), precinct_size=[(16,16),(8,8)], codeblock_size=(8,8))"` |
| pillow-rgb-97-pcrl-layers.jp2 | `python3 -c "from PIL import Image; Image.open('src-61x43.png').convert('RGB').save('pillow-rgb-97-pcrl-layers.jp2', irreversible=True, num_resolutions=4, progression='PCRL', quality_mode='rates', quality_layers=[40,20,10], precinct_size=[(32,32),(16,16)])"` |
| pillow-rgba-53-cprl.jp2 | `python3 -c "from PIL import Image; Image.open('src-61x43.png').convert('RGBA').save('pillow-rgba-53-cprl.jp2', irreversible=False, num_resolutions=3, progression='CPRL', codeblock_size=(16,8))"` |
| pillow-rgb-53-rlcp-plt.j2k | `python3 -c "from PIL import Image; Image.open('src-61x43.png').convert('RGB').save('pillow-rgb-53-rlcp-plt.j2k', no_jp2=True, irreversible=False, num_resolutions=2, progression='RLCP', plt=True, tile_size=(40,30))"` |
| ffmpeg-yuv420-53-sop-eph.jp2 | `ffmpeg -i src-48x32.png -pix_fmt yuv420p -c:v jpeg2000 -pred 1 -prog rpcl -sop 1 -eph 1 -f image2 ffmpeg-yuv420-53-sop-eph.jp2` |
| ffmpeg-gray16-97.jp2 | `ffmpeg -i src-48x32.png -pix_fmt gray16le -c:v jpeg2000 -pred 0 -f image2 ffmpeg-gray16-97.jp2` |
| ffmpeg-pal8.jp2 | `ffmpeg -i src-48x32.png -pix_fmt pal8 -c:v jpeg2000 -pred 1 -f image2 ffmpeg-pal8.jp2` |
| ffmpeg-rgb-53-cprl-tiles.jp2 | `ffmpeg -i src-48x32.png -pix_fmt rgb24 -c:v jpeg2000 -pred 1 -prog cprl -tile_width 16 -tile_height 16 -f image2 ffmpeg-rgb-53-cprl-tiles.jp2` |
| ffmpeg-yuv410-53-pcrl.jp2 | `ffmpeg -i src-48x32.png -pix_fmt yuv410p -c:v jpeg2000 -pred 1 -prog pcrl -f image2 ffmpeg-yuv410-53-pcrl.jp2` |
| magick-rgb-rlcp.jp2 | `magick src-61x43.png -define jp2:progression-order=RLCP -define jp2:number-resolutions=4 -quality 0 magick-rgb-rlcp.jp2` |

## Oracles

Decoded by a tool other than jpeglib. `.gray`, `.rgb`, `.rgba`: 8-bit
interleaved; `.gray16le`: 16-bit little-endian; `.yuv`: 8-bit planes.

| Oracle | Command |
|---|---|
| pillow-gray-53-lrcp.oracle.gray | `ffmpeg -i pillow-gray-53-lrcp.j2k -f rawvideo -pix_fmt gray pillow-gray-53-lrcp.oracle.gray` |
| pillow-rgb-53-rpcl-tiles.oracle.rgb | `ffmpeg -i pillow-rgb-53-rpcl-tiles.j2k -f rawvideo -pix_fmt rgb24 pillow-rgb-53-rpcl-tiles.oracle.rgb` |
| pillow-rgb-97-pcrl-layers.oracle.rgb | `ffmpeg -i pillow-rgb-97-pcrl-layers.jp2 -f rawvideo -pix_fmt rgb24 pillow-rgb-97-pcrl-layers.oracle.rgb` |
| pillow-rgba-53-cprl.oracle.rgba | `ffmpeg -i pillow-rgba-53-cprl.jp2 -f rawvideo -pix_fmt rgba pillow-rgba-53-cprl.oracle.rgba` |
| pillow-rgb-53-rlcp-plt.oracle.rgb | `ffmpeg -i pillow-rgb-53-rlcp-plt.j2k -f rawvideo -pix_fmt rgb24 pillow-rgb-53-rlcp-plt.oracle.rgb` |
| ffmpeg-yuv420-53-sop-eph.oracle.yuv | `ffmpeg -i ffmpeg-yuv420-53-sop-eph.jp2 -f rawvideo -pix_fmt yuv420p ffmpeg-yuv420-53-sop-eph.oracle.yuv` |
| ffmpeg-gray16-97.oracle.gray16le | `ffmpeg -i ffmpeg-gray16-97.jp2 -f rawvideo -pix_fmt gray16le ffmpeg-gray16-97.oracle.gray16le` |
| ffmpeg-pal8.oracle.rgb | `magick ffmpeg-pal8.jp2 -depth 8 rgb:ffmpeg-pal8.oracle.rgb` |
| ffmpeg-rgb-53-cprl-tiles.oracle.rgb | `magick ffmpeg-rgb-53-cprl-tiles.jp2 -depth 8 rgb:ffmpeg-rgb-53-cprl-tiles.oracle.rgb` |
| ffmpeg-yuv410-53-pcrl.oracle.yuv | `ffmpeg -i ffmpeg-yuv410-53-pcrl.jp2 -f rawvideo -pix_fmt yuv410p ffmpeg-yuv410-53-pcrl.oracle.yuv` |
| magick-rgb-rlcp.oracle.rgb | `ffmpeg -i magick-rgb-rlcp.jp2 -f rawvideo -pix_fmt rgb24 magick-rgb-rlcp.oracle.rgb` |

Reversible (5/3) files must match exactly; the two 9/7 files within 1. For
`ffmpeg-gray16-97.jp2`, OpenJPEG (ImageMagick) and ffmpeg differ from each
other by up to 2 (OpenJPEG computes the 9/7 wavelet in single precision);
jpeglib is within 1 of ffmpeg and within 2 of OpenJPEG, so the ffmpeg decode
is the oracle.

## Test-encoder codestreams (`writer-*.j2k`)

Written by `Jpeglib_Testing.J2K_Writer.Encode` with the parameters
`Jpeglib_Testing.J2K_Cases.Params_For` gives for each `Fixture_Case` and the
image `Test_Image (P, Seed_For (Id))`; they cover code-block styles, ROI,
PPM, PPT, POC, tile-parts and sub-sampling that no installed encoder writes.
The test re-encodes them and requires the committed bytes, so the encoder
cannot drift. Each was decoded, when committed, by OpenJPEG 2.5.0 (Pillow:
`Image.open(f).load()`) to exactly the encoded samples (signed 16-bit after
OpenJPEG's +32768 shift); the two sub-sampled files, which Pillow cannot
return as planes, were decoded exactly by ffmpeg
(`ffmpeg -i f -f rawvideo -pix_fmt yuv420p` / `yuv411p`). OpenJPEG rejects
nothing here; ffmpeg's decoder lacks ROI and PPT support.

## SHA-256

    84931cfd85744c0ec81b2a966854383db3dc24bf0a260ac97e4937e11ce4ca78  ffmpeg-gray16-97.jp2
    c1064fe273255f1e7a9f2834238c34d07117441894a390343fd778c097dce6d9  ffmpeg-gray16-97.oracle.gray16le
    5d9b71573d526ea624a309dca609a495713f45a2412080a7b4cb60ac7131ceac  ffmpeg-pal8.jp2
    f8f9a2cc5ac17fff05b6969b91b2330d954735ccb93e30680f978fee75742e0a  ffmpeg-pal8.oracle.rgb
    462b83bc45251d4a47fcaa8dd68e15542d8068cede4ece5aad820ade6ac30a4a  ffmpeg-rgb-53-cprl-tiles.jp2
    db33a05cbbaeb371863808b3c3fad4b1912444aaffbe5bba8e19baf99c87cfc8  ffmpeg-rgb-53-cprl-tiles.oracle.rgb
    4d0987e93e863c63561b12da0bd1dc7ccdc70ac9cf8d7f60520ff8fe9c92e0b4  ffmpeg-yuv410-53-pcrl.jp2
    6532b842b56cb3cd81db70455f566f6fa918f7ea76e9502c57d7e446fabf46f5  ffmpeg-yuv410-53-pcrl.oracle.yuv
    ca436389f8a7dbf54e0e9500d61fd908d37195705b65f404a9a2702c5fa1dae8  ffmpeg-yuv420-53-sop-eph.jp2
    9d146cb1551122b3c82ff63bfe6f968343f87aa758f510fd9c23964d0baa3236  ffmpeg-yuv420-53-sop-eph.oracle.yuv
    7da76aa454a84283e989a5efc2da77c8d5542b7cb5f65035aa8f6c340bb34cb1  magick-rgb-rlcp.jp2
    cb3adb904e46db7da2fab5b901a8567c5268f1cadefc05d4c3d460d9bf993110  magick-rgb-rlcp.oracle.rgb
    18cc18fc321fa36b5cbb596821c9c2ee56250830a7cc87cc1d6eea88758ada68  pillow-gray-53-lrcp.j2k
    062bb845bada29491c073040ca9120a2e226ee06f0ee80b57c050c882d20612e  pillow-gray-53-lrcp.oracle.gray
    e23a4f587377e4f49cd8c1124e17d97c2e7f44f145cc1e82460d8366c9f98683  pillow-rgb-53-rlcp-plt.j2k
    cb3adb904e46db7da2fab5b901a8567c5268f1cadefc05d4c3d460d9bf993110  pillow-rgb-53-rlcp-plt.oracle.rgb
    e20ebdabdc756f87657236092339198aa4cc3cba41212a1a1a23100cec03cca4  pillow-rgb-53-rpcl-tiles.j2k
    cb3adb904e46db7da2fab5b901a8567c5268f1cadefc05d4c3d460d9bf993110  pillow-rgb-53-rpcl-tiles.oracle.rgb
    b3ece3dcbcdead77c53d6328382343b996915659788276d5710494cb0f416fa3  pillow-rgb-97-pcrl-layers.jp2
    4efc83df448d1dc0159c50a7e532bc8d8a20f8389cb6ff63f486e3a5d7fe0cd6  pillow-rgb-97-pcrl-layers.oracle.rgb
    48c93eeba770f8c5f8b3ab77d00feaba3c6545c0889e56e910bd835253454164  pillow-rgba-53-cprl.jp2
    5a448225757c9b6eea674e54aa9419951c3245bce408cbecf7f72eb5a87453e1  pillow-rgba-53-cprl.oracle.rgba
    5783b711671d59cfbe23cedde101d03993c296b77deb18eeef1325996872b890  writer-all-styles-layers.j2k
    1f1e854096aadaedaf9d18dbfb84fb46bf2d826f4f78d9107f1a3537ca6ac9db  writer-bypass-causal-16-bit.j2k
    95846bc7ebaa7cc23408311c3c4fb91894f13d84d3a22033ed53e2d3ad173161  writer-bypass.j2k
    66ecc4525df40fe3f1731b888da89dc5acc10f56ec695ca977f351e3ff5b37a3  writer-bypass-terminate-layers.j2k
    0a9d023ddc7edf5eec80bed2b20411d9f9797d6482e48313223414b60486e286  writer-mct-markers-offsets.j2k
    cd4efc5eab8dda1a762eba28f28c33734a7069a81b85dbd29b2834471f8c08fa  writer-ppm-tiles.j2k
    f76b23cdd3006d77285b9e773f28a2906be24be1eec73a649182bfad09072f23  writer-ppt-interleaved-parts.j2k
    f3e1fac1c462f7511ddf71cf7319683f6c9709f3c7fc6555ee65b572b1562362  writer-predictable.j2k
    55442f68f1b9f22090e771d2d39f1ed7e54ba971137be8600fda574104767df6  writer-progression-changes.j2k
    4e1a2174f979f80fb53ea4d147fe2fdd9d3a4050d050d345e2c10b80d1bee2db  writer-region-of-interest.j2k
    18394064c115a1773b13204a14e8251ab7b836c1c59437f97bac5aa8d7161853  writer-reset-contexts.j2k
    99dbe5be6e5ef879643c9d8fb5c6718fb7a53bf94c11993a720d25221bd96bcb  writer-segmentation-symbols.j2k
    6f1ca692a2b4f46d0bbda0318aec63ff64fc2018afbdcf9b154b1043f5c23751  writer-signed-16-bit.j2k
    e1669604a387a2da62d9669b5417919f4d1ca3cff92b5854e43a30e786b7181b  writer-subsampled-411.j2k
    59e3f9e5da41a789498ab1a8b291c6f86f838bbe2c124de22e6234f7546c7482  writer-subsampled-tiles.j2k
    8453ac826b9be153f1bcc62ba520dd4282f6574363cd474c9be993261a1849a4  writer-terminate-all.j2k
    b537865581ee8787a786b7ac4f40a7087e735f7c6303bf9db804b9244b71fd1c  writer-vertically-causal.j2k
