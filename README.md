# Data Compression Primitives (DCP) for Ruby

**DCP-Ruby** is the Ruby implementation of the Data Compression Primitives
project. The gem is `dcp-ruby`, the require path is `dcp`, and the Ruby module
is `DCP`. The repository is [DCP-Ruby](https://github.com/DataCompressionPrimitives/DCP-Ruby)
and the gem is licensed under the MIT License.

| Implementation | Repository | Distribution | Import / require |
|---|---|---|---|
| Java | [DCP-Java](https://github.com/DataCompressionPrimitives/DCP-Java) | `org.dcp:dcp-java` | `org.dcp` |
| Rust | [DCP-Rust](https://github.com/DataCompressionPrimitives/DCP-Rust) | [`dcp-rust`](https://crates.io/crates/dcp-rust) | `dcp` |
| Python | [DCP-Python](https://github.com/DataCompressionPrimitives/DCP-Python) | [`dcp-python`](https://pypi.org/project/dcp-python/) | `dcp` |
| Ruby | [DCP-Ruby](https://github.com/DataCompressionPrimitives/DCP-Ruby) | `dcp-ruby` | `require "dcp"` |

## Installation

```sh
gem install dcp-ruby
```

Requires Ruby 3.1+ (tested on 3.1–3.4).

## Usage

```ruby
require "dcp"

puts DCP::VERSION
```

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
bundle exec rake lint
bundle exec rake build
```

Publishing uses `gem push dcp-ruby-<version>.gem` with a RubyGems API key in
`RUBYGEMS_API_KEY` / `GEM_HOST_API_KEY`. See [CHANGELOG.md](CHANGELOG.md) for
release history.

## License

MIT License. See [LICENSE.md](LICENSE.md).
