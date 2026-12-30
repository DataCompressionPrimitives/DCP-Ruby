# frozen_string_literal: true

require_relative "statistical/base"
require_relative "statistical/prefix_codec_support"
require_relative "statistical/canonical_huffman"
require_relative "statistical/huffman_codec"
require_relative "statistical/canonical_huffman_codec"
require_relative "statistical/adaptive_huffman_codec"
require_relative "statistical/shannon_fano_codec"
require_relative "statistical/tunstall_codec"
require_relative "statistical/arithmetic_codec"
require_relative "statistical/range_codec"
require_relative "statistical/ans_codec"
require_relative "statistical/interleaved_ans_codec"
require_relative "statistical/tans_codec"
require_relative "statistical/acb_codec"
require_relative "statistical/cabac_codec"
require_relative "statistical/dmc_codec"
require_relative "statistical/ctw_codec"
require_relative "statistical/ppm_codec"
require_relative "statistical/ngram_codec"
require_relative "statistical/burrows_wheeler_codec"
require_relative "statistical/token_arithmetic_codec"

module DCP
end
