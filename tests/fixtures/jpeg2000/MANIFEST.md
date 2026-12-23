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

## Reduced-resolution oracles (`*.rN.oracle.planar8`, `*.rN.oracle.planar16le`)

The fixture decoded with its N highest resolution levels discarded, for
`Jpeglib_Testing.Test_JPEG2000_Reduce`. Channel planes in component order,
each row-major on the reduced grid (ISO/IEC 15444-1 B-15:
ceil (ceil (X1 / XR) / 2 ** N) - ceil (ceil (X0 / XR) / 2 ** N) columns, likewise
rows); `.planar8` one byte per sample, `.planar16le` two bytes little-endian
(two's complement for the signed `writer-signed-16-bit.j2k`).

All but `ffmpeg-gray16-97.jp2` were decoded by OpenJPEG 2.5.0
(`libopenjp2.so.7` of Ubuntu's libopenjp2-7 2.5.0-2ubuntu0.6, the library Pillow 10.2.0
links) called directly, as `opj_decompress -r N` does (`opj_decompress` is not
installed): `opj_create_decompress` (J2K or JP2 codec),
`opj_set_default_decoder_parameters`, `opj_setup_decoder`,
`opj_stream_create_default_file_stream`, `opj_read_header`,
`opj_set_decoded_resolution_factor (codec, N)`, `opj_decode`, then each
component's `data` written as above (palette applied by OpenJPEG for
`ffmpeg-pal8.jp2`, whose full-resolution OpenJPEG decode equals
`ffmpeg-pal8.oracle.rgb`). N runs from 1 to the codestream's number of
decomposition levels; OpenJPEG refuses N beyond it.
`ffmpeg-gray16-97.jp2` (9/7, 16-bit) was decoded by ffmpeg 6.1.1 for the
reason given above: `ffmpeg -lowres N -i ffmpeg-gray16-97.jp2 -f rawvideo
-pix_fmt gray16le ffmpeg-gray16-97.jp2.rN.oracle.planar16le`; OpenJPEG and
ffmpeg differ by up to 2 there at N = 1 and 2.

Cross-checks made when the oracles were written: ffmpeg `-lowres N` equals
every 5/3 oracle it decodes (it refuses images with offsets, "reduction factor
with image offsets is not fully implemented", and reductions that leave a
0-wide plane); Pillow (`im = Image.open (f); im.reduce = N; im.load ()`)
equals every 8-bit oracle without sub-sampling it decodes, but it fails
("broken data stream") at the largest reduction and on offset images, and
returns sub-sampled components up-sampled, so it is not the oracle. The 9/7
`pillow-rgb-97-pcrl-layers.jp2` oracles equal Pillow and are within 1 of
ffmpeg. The test requires 5/3 decodes to equal the oracle and 9/7 decodes to
be within 1.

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
    f01e557d14db8b7bd4700d0fe65cdcbee20b66b70b946c34b21c28df0ea61d12  ffmpeg-gray16-97.jp2.r1.oracle.planar16le
    c0cfb51a00027cfaac7cba963fd56c36f2a2c3b99c03128e6d917f4931fc2b49  ffmpeg-gray16-97.jp2.r2.oracle.planar16le
    55df64c0cb6ee39da8e078d321e92b1e2e43cea408afb3dd5974da03f41a67ad  ffmpeg-gray16-97.jp2.r3.oracle.planar16le
    c53eab4e835ca0257d02520bef46583b108a82888eeb9714685334a0df534911  ffmpeg-gray16-97.jp2.r4.oracle.planar16le
    ffe92c4fba69a162781bb971d46e3a9fdd9246e24a7c441a2a7908f57197a3c3  ffmpeg-gray16-97.jp2.r5.oracle.planar16le
    f87828ac00778f62a63e3e563ae6db488497913ee7257b8374e45efcb964325e  ffmpeg-gray16-97.jp2.r6.oracle.planar16le
    95a50900482ff5ce2b06548bfdf503c6e964e2a760d955c89b812514f83d70dd  ffmpeg-pal8.jp2.r1.oracle.planar8
    29d444c1b06fbf35a5783e207bb8e994f153da5fbb7d7c8665a75f9798d5aaac  ffmpeg-pal8.jp2.r2.oracle.planar8
    e56f0aed80ee59036131b2cc3fae1b9e16563803db5e8017880dd0e2ca4f2ef2  ffmpeg-pal8.jp2.r3.oracle.planar8
    d7a4e9841dbf0e88d8e09e2e238e317681691af4cb58fab5a7ecc9a296aaf6e1  ffmpeg-pal8.jp2.r4.oracle.planar8
    e144d4351afcdcf648bb1f35255bff3d1c45f221b77379a71d42c6c8c5edb5b9  ffmpeg-pal8.jp2.r5.oracle.planar8
    aff786366dde8bf23ed4fa0a2adb739e28b1ff57c94d9670142f216445024348  ffmpeg-pal8.jp2.r6.oracle.planar8
    78e047ed4b6476b6d1b97b24923744a2a37e9a69d778cf0599caa99c143cf91d  ffmpeg-rgb-53-cprl-tiles.jp2.r1.oracle.planar8
    0e68d283a388e490ae147c4c24ca3b7670a17ef8498aebb31a1a4879a157f237  ffmpeg-rgb-53-cprl-tiles.jp2.r2.oracle.planar8
    092f0cc9b8589f71af5a089d390e0b4730637f345a8b44be0d742e2df7fa20b3  ffmpeg-rgb-53-cprl-tiles.jp2.r3.oracle.planar8
    7f29339b45ccace738f415e29b7ecb2ab2688d65b516fd839e2fb25f20302b3f  ffmpeg-rgb-53-cprl-tiles.jp2.r4.oracle.planar8
    c7f5f08713370637a892c84c385ab441dd926eba85f85373de88bf64378acaf6  ffmpeg-rgb-53-cprl-tiles.jp2.r5.oracle.planar8
    506986a1b5146a446ea395f47f120286681dd0c439e880786668aed9f7296e4c  ffmpeg-rgb-53-cprl-tiles.jp2.r6.oracle.planar8
    0942e57594a0b106dd5df469042b209825d02c6bd8aa18651f340adeb999623e  ffmpeg-yuv410-53-pcrl.jp2.r1.oracle.planar8
    b57ffc26ccfcc3c44b151f759e9da38fe3757d1b8b68565ecf8943a1c9541c77  ffmpeg-yuv410-53-pcrl.jp2.r2.oracle.planar8
    90fe4448a9eaec69696a14e35083212a01fbc4293297f151e5a633360a994eda  ffmpeg-yuv410-53-pcrl.jp2.r3.oracle.planar8
    717018e3f2c0e29ca10289cac1dd5e7047ef6f5dbd40f285b68eea4aa45ab7fe  ffmpeg-yuv410-53-pcrl.jp2.r4.oracle.planar8
    0d4d8683f7aabf44ae9696eeacd6eb67967dc622babfc40d6eb8305bccea44f3  ffmpeg-yuv410-53-pcrl.jp2.r5.oracle.planar8
    5e2323ecadc8ff945f4011a1ac2ef1e56cfff74a7dfac755ea748a7a002380f3  ffmpeg-yuv410-53-pcrl.jp2.r6.oracle.planar8
    5ada481d7da4be6f3a37f061d902db0fa4479e16a950eb450adedab7cf218afd  ffmpeg-yuv420-53-sop-eph.jp2.r1.oracle.planar8
    ffb5493db471b3b137602f2bc15fcdb18e90b855f901e294da4f01d1e9ed85d4  ffmpeg-yuv420-53-sop-eph.jp2.r2.oracle.planar8
    74866df38b3cb9a35fd2115c11204a9cc82faed410a8c6fcd6d9e0f4754d6bdf  ffmpeg-yuv420-53-sop-eph.jp2.r3.oracle.planar8
    c890e92b304aaf2d3309b8ad56091c8b63bdacc0be1991fcbb3efaaab680dac5  ffmpeg-yuv420-53-sop-eph.jp2.r4.oracle.planar8
    e1e63148689b34dcc61f5aaf8df147a199ee372176119dde2a8746ae36793001  ffmpeg-yuv420-53-sop-eph.jp2.r5.oracle.planar8
    2dfb3ee5521c08c40a6fc656c8d3d367e7239caf2019cf1004d340916c9f1c0a  ffmpeg-yuv420-53-sop-eph.jp2.r6.oracle.planar8
    25588bb5b61e48ddcd64c7026377b85368e6d2c2db011d29c2bdb223a0e0811b  magick-rgb-rlcp.jp2.r1.oracle.planar8
    01bd83d10f06092050f393b6a85fdae8340271c05fc77d89caa704c03dd35787  magick-rgb-rlcp.jp2.r2.oracle.planar8
    4470f06b9a9a6c602676d2ff37c9d512789e1433affd01ddb7f355e558e0d7ad  magick-rgb-rlcp.jp2.r3.oracle.planar8
    5acfcba07f3b6afc5897de438ab5435cd30f363b058de11af739c574d68e8b56  pillow-rgb-53-rpcl-tiles.j2k.r1.oracle.planar8
    aa335a68ec1ef01a3b0aeed260ac30b5b9775f2df7103b47b0b216fec72b7c69  pillow-rgb-53-rpcl-tiles.j2k.r2.oracle.planar8
    08947821c536ec283107c0e58ddb13a4cef308600272b5d1a5b1522ebc4ea76a  pillow-rgb-97-pcrl-layers.jp2.r1.oracle.planar8
    ec9a795049b0a233418f617adfb2b1f7584b40eef559a6d1cced348e51845c7b  pillow-rgb-97-pcrl-layers.jp2.r2.oracle.planar8
    0c56bd970af8cc36efec096c595e8044eb055a29e940d83c057440daff961dce  pillow-rgb-97-pcrl-layers.jp2.r3.oracle.planar8
    02bfc37d3395f9b3d2b9db070a07b40d768faf2b8a9ce6c0190cf51018c219b4  pillow-rgba-53-cprl.jp2.r1.oracle.planar8
    81851943ac2a355db9e228f04535626293a3cc0718f02f6e169d2902e2edef6d  pillow-rgba-53-cprl.jp2.r2.oracle.planar8
    4237b4dcbe358a0a705d58ea0c1028cbcc23da7655dd4030bf70f17851185d3b  writer-mct-markers-offsets.j2k.r1.oracle.planar8
    c522c4b0eb4d668100efd7a996b49e2ea75aa6e61f5f1c827c7c09ebf47c6848  writer-mct-markers-offsets.j2k.r2.oracle.planar8
    18a75b58978814a57851fd552b1a6feebafccdd20cc2e9d1308f92893d3faea6  writer-ppm-tiles.j2k.r1.oracle.planar8
    c4b4ad2d1a1bcaca22cf4f418da19e9fa7ebd4ba028492895c00194955a655e9  writer-ppm-tiles.j2k.r2.oracle.planar8
    945a590662249f5bb4d6dfdfa0c5b35849f9302b4704b1a26b1feb1947fdf4df  writer-progression-changes.j2k.r1.oracle.planar8
    74e77def6a4d8509c1c11d9e135592dfe9b6f848c204d2c7bbd2f4560cd02e4f  writer-progression-changes.j2k.r2.oracle.planar8
    1671de5f726c54a4404652584ad546984840fce8c5470eb89916bd7f8e0159d9  writer-region-of-interest.j2k.r1.oracle.planar8
    b60bbb2442c12f7cfe2f0a542f5d1b51cd4ae1a8f0a67ac4bb65af5cc21ebf8f  writer-region-of-interest.j2k.r2.oracle.planar8
    e3b8fa4a2817390cb838344604245a48f7dc1f8493f2b5c240015a270feb7be3  writer-signed-16-bit.j2k.r1.oracle.planar16le
    cd169074e6944ec2def485502cc887962a4fae53d71b96f66a23e476a57c3406  writer-signed-16-bit.j2k.r2.oracle.planar16le
    5646290a2ce287b47d0a818826aea59bd046128052e5bb8c5367735cd9278cac  writer-subsampled-411.j2k.r1.oracle.planar8
    db8f5265037a44bf9af2b7ca31fe81a13b816c82e239695d43bed4a20a11e0f1  writer-subsampled-411.j2k.r2.oracle.planar8
    9e59058964728c69ff5de05d8ae72e4955d5a98e535e33a49d2c4c1b3300daf8  writer-subsampled-tiles.j2k.r1.oracle.planar8
    36b27f38d809336de6351aa0200e3f008b795f6401d5bff8d7b4d2a00aa89072  writer-subsampled-tiles.j2k.r2.oracle.planar8
