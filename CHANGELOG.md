# Changelog

All notable changes to DCP-Ruby are documented in this file.

Format based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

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
