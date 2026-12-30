# frozen_string_literal: true

require_relative "../errors"
require_relative "constants"
require_relative "bit"
require_relative "../util"
require_relative "bit_buffer"
require_relative "../io"
require_relative "entropy_util"
require_relative "bit_stream_codec_support"
require_relative "primitives"

require_relative "succinct/rank_select_bit_vector"
require_relative "succinct/wavelet_tree"
require_relative "succinct/compressed_query_support"

module DCP
end
