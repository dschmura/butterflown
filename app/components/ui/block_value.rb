# frozen_string_literal: true

module UI
  # Lets a component's block return any value, such as `{ project.closed_on }`.
  # Rails keeps only strings, so a date or a 0 would count as no value at all.
  module BlockValue
    def render_in(view_context, **options, &block)
      return super unless block

      super(view_context, **options) do |*args|
        value = nil
        written = view_context.output_buffer.capture { value = block.call(*args) }
        written.empty? ? block_value_text(value) : written
      end
    end

    private

    # An ERB block that ends in an empty loop returns the list it looped over, which isn't a value.
    def block_value_text(value)
      case value
      when nil, String then value
      when Enumerable then nil
      else value.to_s
      end
    end
  end
end
