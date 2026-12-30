# DCP-Ruby examples

Runnable example logic and fixture-backed Minitest tests live in `examples/`
and `test/examples/`. Tests run as part of `rake test`.

## Inventory

| Example | Ruby entry point | Notes |
|---|---|---|
| DNA | `DCP::Examples::DnaCompressionExample` | Real TP53 fragment `NM_000546.6:1-500`; symbols via `SymbolMultiton` / `SymbolIterator` and `SymbolSequenceCodec` |
| PNG decode | `DCP::Examples::PngDecoder` / `PngDecodingExample` | Non-interlaced 8-bit grayscale, RGB, RGBA; CRC checks and filters; stdlib `Zlib::Inflate` |
| JPEG encode | `DCP::Examples::JpegEncoder` / `JpegEncodingExample` | Baseline grayscale JPEG with DCT, quantization, standard Huffman tables and bit stuffing |
| JPEG 2000 | `DCP::Examples::Jpeg2000Example` / `Jpeg2000Encoder` | Simplified JPEG 2000-style wavelet codec with CDF 9/7 lifting, quantization and range coding |
| LVQ image | `DCP::Examples::LvqImageExample` | Adaptive LVQ codebook and packed index stream |
| MP3 audio | `DCP::Examples::Mp3AudioExample` | Simplified 576-sample-granule MP3-style pipeline |
| MP4 video | `DCP::Examples::Mp4BpFrameExample` | I/B/P GOP with motion prediction, LZ/range residuals and display/coding order |
| VVC video | `DCP::Examples::VvcFrameExample` / `VvcFrameCodec` | Simplified VVC-style intra frame with quadtree, prediction, DCT quantization and deblocking |
| Next-gen video | `DCP::Examples::NextGenVideoExample` | MP4 B/P GOPs + VVC intra with latent temporal conditioning, blended refresh and film grain |
| Audio/radio | `DCP::Examples::NextGenRadioAudioExample` | Factorized/semantic RVQ, progressive hints, sinusoidal vocoder, APRS Base-91, FT8 CRC/LDPC, LT fountain |
| Shared-dictionary telemetry | `DCP::Examples::SharedDictionaryTelemetryExample` | Baseline dictionary plus sparse residual frames through RFC 9842 DCZ/DCB framing |
| Codec showcase | `DCP::Examples::CodecShowcaseExample` | Core and extended byte codecs on synthetic/public payloads and real format fixtures |
| Teapot mesh | `DCP::Examples::TeapotMeshCompressionExample` | Utah teapot OBJ load, Morton ordering and frame-of-reference compression |
| Teapot splat LOD | `DCP::Examples::TeapotSplatLodExample` | Teapot vertices as Gaussian splats: clusters, residuals and attribute atlas |
| Teapot graph | `DCP::Examples::TeapotGraphCompressionExample` | Composable graph compression on teapot faces with CSR adjacency and varints |
| Splat fountain LOD | `DCP::Examples::TeapotSplatFountainExample` | Teapot splat parents/residuals as progressive fountain symbols |
| Event-camera Morton | `DCP::Examples::EventCameraMortonExample` | Sparse event stream, 3D Morton ordering and quadtree timestamp deltas |
| Tensor-train coordinate | `DCP::Examples::TensorTrainCoordinateExample` | Quantized TT cores, packing and contraction queries |
| SIREN coordinate | `DCP::Examples::SirenCoordinateExample` | Quantized SIREN coordinate model training/evaluation |

Shared helpers: `examples/support.rb` (`DCP::Examples::Support.fixture_path`),
`examples/example_metrics.rb` and `examples/example_streams.rb`.

## Run and test

```sh
ruby -Ilib -Itest test/examples/core_examples_test.rb
rake test
rake lint
```

## Public datasets

Fixtures mirror DCP-Java/DCP-Rust/DCP-Python under
`examples/resources/public/`: PNGSuite `basn2c08.png`, libjpeg-turbo
`testorig.jpg`, OpenJPEG `gray.j2k`, Google Speech Commands `bed.wav`,
PhotoPrism `90rotation.mp4` and `bbb_360p.vvc`, Utah teapot OBJ, and the
embedded NCBI RefSeq TP53 fragment. See `resources/public/README.md` for
attribution.

## Scope

Examples are realistic, testable DCP demonstrations rather than production
format SDKs: JPEG is baseline grayscale, JPEG 2000 is a simplified wavelet
pipeline, PNG decoding covers non-interlaced 8-bit grayscale/RGB/RGBA, and
MP3/VVC/MP4 are simplified DCP pipelines using library primitives.
