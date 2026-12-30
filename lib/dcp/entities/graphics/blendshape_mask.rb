# frozen_string_literal: true

module DCP
  # Mutual-exclusion validation and enforcement for blendshape bitmasks.
  module BlendshapeMask
    MASK_BITS = 32
    MAXIMUM_BLENDSHAPE_COUNT = MASK_BITS - 1

    module_function

    def is_valid(mask, exclusive_groups)
      validate(mask, exclusive_groups)
      exclusive_groups.all? do |group|
        active = group.count { |index| (mask & (1 << index)) != 0 }
        active <= 1
      end
    end

    def enforce(mask, exclusive_groups)
      validate(mask, exclusive_groups)
      result = mask
      exclusive_groups.each do |group|
        selected = -1
        group.each do |index|
          next if (result & (1 << index)).zero?

          if selected == -1
            selected = index
          else
            result &= ~(1 << index)
          end
        end
      end
      result
    end

    def combine(first_mask, second_mask, exclusive_groups)
      if first_mask < 0 || second_mask < 0
        raise InvalidArgumentError, "Masks must be non-negative."
      end

      enforce(first_mask | second_mask, exclusive_groups)
    end

    def validate(mask, exclusive_groups)
      raise InvalidArgumentError, "Mask must be non-negative." if mask < 0
      raise InvalidArgumentError, "Exclusive groups must not be null." if exclusive_groups.nil?

      exclusive_groups.each do |group|
        if group.nil? || group.empty?
          raise InvalidArgumentError, "Exclusive group must be non-empty."
        end

        seen = nil
        group.each do |index|
          unless index.is_a?(Integer) && index >= 0 && index < MAXIMUM_BLENDSHAPE_COUNT
            raise InvalidArgumentError, "Blendshape index out of range: #{index}"
          end

          seen ||= Array.new(MASK_BITS, false)
          if seen[index]
            raise InvalidArgumentError, "Duplicate index in exclusive group: #{index}"
          end

          seen[index] = true
        end
      end
    end
    private_class_method :validate
  end
end
