# Data Compression Primitives (DCP) for Ruby

[![CI](https://github.com/DataCompressionPrimitives/DCP-Ruby/actions/workflows/ci.yml/badge.svg)](https://github.com/DataCompressionPrimitives/DCP-Ruby/actions/workflows/ci.yml)
[![Release](https://github.com/DataCompressionPrimitives/DCP-Ruby/actions/workflows/release.yml/badge.svg)](https://github.com/DataCompressionPrimitives/DCP-Ruby/actions/workflows/release.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE.md)

**DCP-Ruby** is the Ruby implementation of the Data Compression Primitives
project. It provides the same streaming bit primitives, variable-length integer
codes, symbol and array containers, and compression codec catalogue as the Java
reference implementation behind one consistent bit-stream API. The gem is
`dcp-ruby`, the require path is `dcp`, and the Ruby module is `DCP`. The
repository is [DCP-Ruby](https://github.com/DataCompressionPrimitives/DCP-Ruby)
and the gem is licensed under the MIT License.

| Implementation | Repository | Distribution | Import / require |
|---|---|---|---|
| Java | [DCP-Java](https://github.com/DataCompressionPrimitives/DCP-Java) | `org.dcp:dcp-java` | `org.dcp` |
| Rust | [DCP-Rust](https://github.com/DataCompressionPrimitives/DCP-Rust) | [`dcp-rust`](https://crates.io/crates/dcp-rust) | `dcp` |
| Python | [DCP-Python](https://github.com/DataCompressionPrimitives/DCP-Python) | [`dcp-python`](https://pypi.org/project/dcp-python/) | `dcp` |
| Ruby | [DCP-Ruby](https://github.com/DataCompressionPrimitives/DCP-Ruby) | [`dcp-ruby`](https://rubygems.org/gems/dcp-ruby) | `require "dcp"` |

[Examples](examples/README.md) | [Changelog](CHANGELOG.md) | [License](LICENSE.md)

## Installation

```sh
gem install dcp-ruby
```

Requires Ruby 3.1+ (tested on Ruby 3.1?3.4).

## Quick start

```ruby
require "dcp"

codec = DCP::HuffmanCodec.new
input = "compression primitives".b

compressed = codec.encode(input)
restored = codec.decode(compressed, input.bytesize)
raise "Huffman round trip mismatch" unless restored == input

puts "compression primitives: #{input.bytesize} -> #{compressed.bytesize} bytes"
```

Byte-oriented codecs implement the `encode(data, hint = nil)` and
`decode(data, hint = nil)` convenience methods. The hint is the number of bytes
to encode and, for `decode`, the number of decoded bytes to produce; `nil`
defaults to the input byte length when encoding. The same codecs implement
`encode_to(output, input, hint)` and `decode_from(input, output, hint)` for
caller-provided `BitOutputStream` / `BitInputStream` instances such as
`DCP::ByteArrayBitOutputStream` and `DCP::ByteArrayBitInputStream`. See
[examples/README.md](examples/README.md) for streaming and fixture-backed
examples.

## What is included

The full DCP library surface is implemented and tested: bit/IO and metrics,
integer primitives, entropy models, the complete statistical and dictionary
codec catalogue, transforms, integrity, seekable chunks, containers, symbols,
succinct structures, signal, lossy, specialized, graphics, video, audio and
radio packages, plus runnable examples and fixture-backed tests under
`examples/` and `test/examples/`. See [examples/README.md](examples/README.md)
for the example inventory.

Ruby naming notes: Java's `Integer` primitive is exposed as
`DCP::SignedInteger`, `Array` as `DCP::ArrayPrimitive` (alias `ValuesArray`),
and `Symbol` as `DCP::SymbolValue` so Ruby's core constants are not shadowed
inside the `DCP` namespace. Ruby has no method overloading; APIs use optional
or keyword arguments and distinct names, and serializable/codec objects use
`read_from`/`write_to` and `encode_to`/`decode_from` conventions.

## Development

```sh
bundle install
bundle exec rake test
bundle exec rake coverage
bundle exec rake lint
bundle exec rake build
```

`rake coverage` uses Ruby's built-in `Coverage` library (no extra gems), writes
line and branch details to `coverage/summary.txt`, and enforces at least 99.5%
line coverage and 98.0% branch coverage in CI. The suite currently covers 99.82%
of lines and 98.45% of branches across 297 tests and 80,484 assertions. Remaining
uncovered lines are defensive guards that cannot be reached through public
inputs.

Publishing uses `gem push dcp-ruby-<version>.gem` with a RubyGems API key in
`RUBYGEMS_API_KEY` / `GEM_HOST_API_KEY`. See [CHANGELOG.md](CHANGELOG.md) for
release history.

## License

MIT License. See [LICENSE.md](LICENSE.md).
