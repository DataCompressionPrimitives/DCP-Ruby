# frozen_string_literal: true

module DCP
  # Intermediate block-texture endpoint/selector representation with transcoding headers
  # for BC7, ASTC and ETC2-style consumers.
  class TextureBlockTranscoder
    # Target texture block family tags.
    module Format
      BC7 = 1
      ASTC = 2
      ETC2 = 3
      ALL = [BC7, ASTC, ETC2].freeze
    end

    attr_reader :endpoint0, :endpoint1

    def initialize(endpoint0, endpoint1, selectors)
      if (endpoint0 & ~0xFFFF) != 0 || (endpoint1 & ~0xFFFF) != 0
        raise InvalidArgumentError, "RGB565 endpoints must fit in 16 bits."
      end
      if selectors.nil? || !selectors.respond_to?(:length) || selectors.length != 16
        raise InvalidArgumentError, "Texture block requires 16 selectors."
      end

      copied = selectors.map do |selector|
        unless selector.is_a?(Integer) && selector >= 0 && selector <= 3
          raise InvalidArgumentError, "Selectors must be in range 0-3."
        end

        selector
      end
      @endpoint0 = endpoint0
      @endpoint1 = endpoint1
      @selectors = copied.freeze
    end

    def selectors
      @selectors.dup
    end

    def transcode(format)
      raise InvalidArgumentError, "Format must not be null." if format.nil?

      tag =
        if format.is_a?(Integer)
          format
        elsif format.respond_to?(:tag)
          format.tag
        end
      unless Format::ALL.include?(tag)
        raise InvalidArgumentError, "Unknown texture block format tag: #{format}"
      end

      packed = 0
      @selectors.each_with_index { |selector, index| packed |= selector << (index * 2) }
      [
        tag,
        (@endpoint0 >> 8) & 0xFF,
        @endpoint0 & 0xFF,
        (@endpoint1 >> 8) & 0xFF,
        @endpoint1 & 0xFF,
        (packed >> 24) & 0xFF,
        (packed >> 16) & 0xFF,
        (packed >> 8) & 0xFF,
        packed & 0xFF
      ].pack("C*")
    end

    def self.from_transcoded(payload)
      if payload.nil? || !payload.is_a?(String) || payload.bytesize != 9
        raise InvalidArgumentError, "Transcoded texture block must contain 9 bytes."
      end

      data = payload.b
      tag = data.getbyte(0) & 0xFF
      unless tag >= 1 && tag <= 3
        raise InvalidArgumentError, "Unknown texture block format tag: #{tag}"
      end

      e0 = ((data.getbyte(1) & 0xFF) << 8) | (data.getbyte(2) & 0xFF)
      e1 = ((data.getbyte(3) & 0xFF) << 8) | (data.getbyte(4) & 0xFF)
      packed = ((data.getbyte(5) & 0xFF) << 24) |
               ((data.getbyte(6) & 0xFF) << 16) |
               ((data.getbyte(7) & 0xFF) << 8) |
               (data.getbyte(8) & 0xFF)
      selectors = Array.new(16) { |index| (packed >> (index * 2)) & 3 }
      new(e0, e1, selectors)
    end

    def ==(other)
      other.is_a?(TextureBlockTranscoder) &&
        @endpoint0 == other.endpoint0 &&
        @endpoint1 == other.endpoint1 &&
        @selectors == other.selectors
    end
    alias eql? ==

    def hash
      [@endpoint0, @endpoint1, @selectors].hash
    end
  end
end
