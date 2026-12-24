# frozen_string_literal: true

# Renders a UI::* component by short name, forwarding all arguments to its initializer:
#   ui :button, "Save", variant: :solid. Usage: /docs/developer/components.
module UIHelper
  def ui(name, *args, **kwargs, &block)
    render(ui_component_class(name).new(*args, **kwargs), &block)
  end

  private

  # Asks before loading, so a NameError from inside a component file is never reworded.
  def ui_component_class(name)
    constant = "#{name.to_s.camelize}Component"
    return UI.const_get(constant) if UI.const_defined?(constant, false)

    raise NameError.new(<<~MESSAGE.chomp, constant.to_sym, receiver: UI)
      There is no UI::#{constant}. Run `bin/rails g modelrails_ui:list` to see what exists,
      or see "When a component is missing" at /docs/developer/components.
    MESSAGE
  end
end
