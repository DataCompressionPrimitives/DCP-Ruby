# Changelog

All notable changes to DCP-Ruby are documented in this file.

Format based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

## [0.5.0] - 2026

### Added
- Built-in line and branch coverage via `rake coverage` (using Ruby's stdlib
  `Coverage`, no extra gems) with a CI gate of 99.5% lines / 98.0% branches.
- Coverage tests for fallback definitions, symbol and succinct containers,
  codec support paths, primitives and domain primitives: 297 tests and 80,484
  assertions, at 99.82% line and 98.45% branch coverage.
- README quick start now runs a Huffman round trip of `"compression primitives"`,
  matching the Java, Rust, Python and Go quick starts, with CI/Release/License
  badges and coverage documentation.

## [0.4.0] - 2026

### Added
- Runnable Ruby examples and fixture-backed tests mirroring DCP-Java, DCP-Rust
  and DCP-Python: DNA, PNG, JPEG, JPEG 2000, LVQ, MP3-style audio, MP4/VVC/
  next-gen video, teapot mesh/splat/graph, shared-dictionary telemetry,
  event-camera Morton, tensor-train, SIREN and codec showcase.
- Public fixture set under `examples/resources/public/` and
  `examples/README.md`.
- Full test suite: 209 runs, 78,961 assertions.

## [0.3.2] - 2026

### Fixed
- CI/Release lint gate now performs a Ruby syntax check across all library and
  test files (RuboCop remains available as an optional `rake rubocop` task
  while style findings are cleaned up).

## [0.3.1] - 2026

### Fixed
- Declared the `base64` runtime dependency so Ruby 3.4+ bundle installs load
  shared-dictionary transport on CI and in clean gemsets.

## [0.3.0] - 2026

### Added
- Complete Ruby library parity port: entropy models and arithmetic engine,
  integrity (CRC-32/FT8, SHA-256), transforms and transform graphs, seekable
  chunk container, all 45 dictionary/statistical codecs, arrays/objects/
  iterators, symbol model and tries, succinct structures, signal transforms,
  lossy/quantization primitives, specialized primitives, graphics, video, audio
  and radio primitives.
- `ProgressiveHint` and `BitStreamCodec` / `BitStreamSerializable` core
  contracts.
- Comprehensive Minitest coverage: 172 runs, 55,871 assertions.

## [0.2.0] - 2026

### Added
- Ruby 3.1+ compatibility target and CI matrix for 3.1-3.4.
- Core bit/IO layer, metrics, mock/byte-array/IO-backed streams, `BitBuffer`,
  `BitUtil`, `ZigZagUtil`, `Mix64Util` and exhaustive tests.
- Full integer primitive family: Boolean, UnsignedInteger, SignedInteger,
  Decimal formats, big integers/decimals, VarUnsignedInteger, Base128Varint and
  all Elias/Golomb/Rice/Fibonacci/Boldi-Vigna/Comma/Escape/Even-Rodeh/
  Levenstein/Start-Stop/Taboo coded integers, plus codec support helpers.

## [0.1.0] - 2026

### Added
- Initial `dcp-ruby` gem scaffold: gemspec, Gemfile, Rake test/lint/build tasks,
  RuboCop configuration, Minitest smoke tests, MIT license and README.
- CI matrix for Ruby 3.1-3.4 and tag-driven RubyGems release workflow.
