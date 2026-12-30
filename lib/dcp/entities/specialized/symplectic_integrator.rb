# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module SymplecticIntegrator
    class Result
      attr_reader :positions, :velocities, :initial_energy, :final_energy,
                  :initial_momentum, :final_momentum

      def initialize(positions, velocities, initial_energy, final_energy,
                     initial_momentum, final_momentum)
        @positions = positions.dup.freeze
        @velocities = velocities.dup.freeze
        @initial_energy = initial_energy
        @final_energy = final_energy
        @initial_momentum = initial_momentum
        @final_momentum = final_momentum
        freeze
      end
    end

    module_function

    def simulate(initial_positions, initial_velocities, steps, time_step, acceleration)
      if initial_positions.nil? || initial_velocities.nil?
        raise InvalidArgumentError, "Initial positions and velocities must not be null."
      end
      if initial_positions.length != initial_velocities.length
        raise InvalidArgumentError, "Positions and velocities must have equal lengths."
      end
      raise InvalidArgumentError, "Steps must be non-negative." if steps < 0
      unless time_step.is_a?(Numeric) && time_step.to_f.positive? && time_step.to_f.finite?
        raise InvalidArgumentError, "Time step must be positive and finite."
      end
      raise InvalidArgumentError, "Acceleration must not be null." if acceleration.nil?

      dimensions = initial_positions.length
      positions = initial_positions.map(&:to_f)
      velocities = initial_velocities.map(&:to_f)
      initial_energy = kinetic_energy(velocities) + potential_energy(positions, acceleration, 0)
      initial_momentum = momentum(velocities)
      steps.times do |step|
        dimensions.times do |dimension|
          velocities[dimension] += accelerate(acceleration, step, dimension, positions) * time_step
        end
        dimensions.times do |dimension|
          positions[dimension] += velocities[dimension] * time_step
        end
      end
      final_energy = kinetic_energy(velocities) + potential_energy(positions, acceleration, steps)
      final_momentum = momentum(velocities)
      Result.new(
        positions, velocities, initial_energy, final_energy,
        initial_momentum, final_momentum
      )
    end

    def kinetic_energy(velocities)
      velocities.sum(0.0) { |velocity| 0.5 * velocity * velocity }
    end
    private_class_method :kinetic_energy

    def potential_energy(positions, acceleration, step)
      energy = 0.0
      positions.length.times do |dimension|
        energy += -0.5 * positions[dimension] * accelerate(acceleration, step, dimension, positions)
      end
      energy
    end
    private_class_method :potential_energy

    def momentum(velocities)
      velocities.sum(0.0)
    end
    private_class_method :momentum

    def accelerate(acceleration, step, dimension, positions)
      if acceleration.respond_to?(:accelerate)
        acceleration.accelerate(step, dimension, positions).to_f
      elsif acceleration.respond_to?(:call)
        acceleration.call(step, dimension, positions).to_f
      else
        raise InvalidArgumentError, "Acceleration must respond to accelerate or call."
      end
    end
    private_class_method :accelerate
  end
end
