# frozen_string_literal: true

module UI
  # A button that shows a toast you wrote in the page, with no request to the server.
  # Usage, options and the accessibility contract: docs/components/toast_trigger.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class ToastTriggerComponent < ApplicationComponent
    def initialize(template:, region:, **html_attrs)
      { template: template, region: region }.each do |name, value|
        raise ArgumentError, "UI::ToastTriggerComponent #{name}: can't be blank" if value.blank?
      end

      @template = template
      @region = region
      @html_attrs = html_attrs.symbolize_keys
    end

    def call
      if content.blank? && @html_attrs.values_at(:"aria-label", :"aria-labelledby").all?(&:blank?)
        raise ArgumentError, "UI::ToastTriggerComponent needs text: pass it as a block, or an aria-label"
      end

      data = add_caller_data(controller: "toast-trigger", action: "toast-trigger#show",
        toast_trigger_template_value: @template, toast_trigger_region_value: @region,
        toast_trigger_debug_value: Rails.env.local?)
      render(UI::ButtonComponent.new(**@html_attrs, data: data)) { content }
    end

    private

    # Takes the caller's data out of the attributes. Their controller and action run beside ours.
    def add_caller_data(**wiring)
      nested = @html_attrs.delete(:data).to_h
      names = @html_attrs.keys.grep(/\Adata-/)
      flat = names.to_h { |name| [ name[/\Adata-(.+)/, 1], @html_attrs.delete(name) ] }
      given = flat.merge(nested).transform_keys { |key| key.to_s.tr("-", "_").to_sym }

      given.merge(wiring) do |name, theirs, ours|
        %i[controller action].include?(name) ? "#{ours} #{theirs}" : ours
      end
    end
  end
end
