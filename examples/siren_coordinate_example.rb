# frozen_string_literal: true

require "dcp"

module DCP
  module Examples
    module SirenCoordinateExample
      HIDDEN = 16
      EPOCHS = 1500
      LEARNING_RATE = 0.05
      TRAIN_SAMPLES = 65

      class Model
        attr_reader :input_weights, :input_biases, :output_weights, :initial_loss, :final_loss

        def initialize(input_weights:, input_biases:, output_weights:, initial_loss:, final_loss:)
          @input_weights = input_weights.dup.force_encoding(Encoding::BINARY).freeze
          @input_biases = input_biases.dup.force_encoding(Encoding::BINARY).freeze
          @output_weights = output_weights.dup.force_encoding(Encoding::BINARY).freeze
          @initial_loss = initial_loss
          @final_loss = final_loss
        end

        def evaluate(x)
          total = 0.0
          HIDDEN.times do |neuron|
            total += dequantize(output_weights.getbyte(neuron)) *
                     Math.sin(
                       (dequantize(input_weights.getbyte(neuron)) * x) +
                       dequantize(input_biases.getbyte(neuron))
                     )
          end
          total
        end

        def parameter_count
          input_weights.bytesize + input_biases.bytesize + output_weights.bytesize
        end

        private

        def dequantize(value)
          (((value & 0xFF) + 128.0) / 255.0) * 3.0 - 1.5
        end
      end

      SirenSummary = Struct.new(
        :parameters, :initial_loss, :final_loss, :sample, :target,
        keyword_init: true
      )

      module_function

      def train
        input_weights = Array.new(HIDDEN) do |neuron|
          Math::PI * (1.0 + ((neuron % 4) * 0.5))
        end
        input_biases = Array.new(HIDDEN) { |neuron| Math.sin(neuron * 1.7) * 0.5 }
        output_weights = Array.new(HIDDEN) { |neuron| Math.cos(neuron * 0.9) / HIDDEN }

        inputs = Array.new(TRAIN_SAMPLES) do |sample|
          -1.0 + (2.0 * sample / (TRAIN_SAMPLES - 1))
        end
        targets = inputs.map { |value| Math.sin(Math::PI * value) }

        initial_loss = loss(input_weights, input_biases, output_weights, inputs, targets)
        input_gradient = Array.new(HIDDEN, 0.0)
        bias_gradient = Array.new(HIDDEN, 0.0)
        output_gradient = Array.new(HIDDEN, 0.0)
        activations = Array.new(HIDDEN, 0.0)

        EPOCHS.times do
          input_gradient.fill(0.0)
          bias_gradient.fill(0.0)
          output_gradient.fill(0.0)
          TRAIN_SAMPLES.times do |sample|
            x = inputs[sample]
            prediction = 0.0
            HIDDEN.times do |neuron|
              pre_activation = (input_weights[neuron] * x) + input_biases[neuron]
              activations[neuron] = Math.sin(pre_activation)
              prediction += output_weights[neuron] * activations[neuron]
            end
            error = prediction - targets[sample]
            HIDDEN.times do |neuron|
              output_gradient[neuron] += error * activations[neuron]
              derivative = output_weights[neuron] *
                           Math.cos((input_weights[neuron] * x) + input_biases[neuron])
              input_gradient[neuron] += error * derivative * x
              bias_gradient[neuron] += error * derivative
            end
          end
          scale = LEARNING_RATE / TRAIN_SAMPLES
          HIDDEN.times do |neuron|
            output_weights[neuron] -= scale * output_gradient[neuron]
            input_weights[neuron] -= scale * input_gradient[neuron]
            input_biases[neuron] -= scale * bias_gradient[neuron]
          end
        end

        final_loss = loss(input_weights, input_biases, output_weights, inputs, targets)
        Model.new(
          input_weights: pack_quantized(input_weights),
          input_biases: pack_quantized(input_biases),
          output_weights: pack_quantized(output_weights),
          initial_loss: initial_loss,
          final_loss: final_loss
        )
      end

      def run
        model = train
        sample = model.evaluate(0.25)
        target = Math.sin(Math::PI * 0.25)
        SirenSummary.new(
          parameters: model.parameter_count,
          initial_loss: model.initial_loss,
          final_loss: model.final_loss,
          sample: sample,
          target: target
        )
      end

      def loss(input_weights, input_biases, output_weights, inputs, targets)
        total = 0.0
        inputs.length.times do |sample|
          prediction = 0.0
          HIDDEN.times do |neuron|
            prediction += output_weights[neuron] *
                          Math.sin((input_weights[neuron] * inputs[sample]) + input_biases[neuron])
          end
          error = prediction - targets[sample]
          total += error * error
        end
        total / inputs.length
      end
      private_class_method :loss

      def pack_quantized(values)
        values.map { |value| quantize(value) }.pack("C*")
      end
      private_class_method :pack_quantized

      def quantize(value)
        clamped = value.clamp(-1.5, 1.5)
        ((clamped + 1.5) / 3.0 * 255.0 - 128.0 + 0.5).floor & 0xFF
      end
      private_class_method :quantize
    end

    SirenSummary = SirenCoordinateExample::SirenSummary
  end
end
