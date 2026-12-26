# frozen_string_literal: true

module UI
  # A part of a page that loads after the rest, in a Turbo Frame.
  # Usage, options and the accessibility contract: docs/components/deferred.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class DeferredComponent < ApplicationComponent
    LOADING = %i[lazy eager].freeze

    # Without JavaScript the frame never loads, so its placeholder goes and a link takes over.
    FRAME = "block rounded-md focus-ring [@media(scripting:none)]:hidden"

    # The controller knows by this comment that a frame still holds its placeholder.
    PLACEHOLDER = "<!--deferred-placeholder-->".html_safe

    ACTIONS = "turbo:before-fetch-request->deferred#started turbo:frame-load->deferred#loaded " \
              "turbo:frame-missing->deferred#missing turbo:before-fetch-response->deferred#answered " \
              "turbo:fetch-request-error->deferred#unreachable turbo:before-frame-render->deferred#rendering " \
              "turbo:submit-start@document->deferred#submitting turbo:submit-end@document->deferred#submitted " \
              "input->deferred#leaveAlone:capture change->deferred#leaveAlone:capture " \
              "lexxy:change->deferred#leaveAlone:capture reset->deferred#release " \
              "keydown@document->deferred#touched:capture pointerdown@document->deferred#touched:capture " \
              "click@document->deferred#touched:capture"

    def initialize(id:, src:, loading: :lazy, **html_attrs)
      { id: id, src: src }.each do |name, value|
        raise ArgumentError, "UI::DeferredComponent #{name}: can't be blank" if value.blank?
      end

      @loading = loading.respond_to?(:to_sym) ? loading.to_sym : loading
      unless LOADING.include?(@loading)
        raise ArgumentError, "UI::DeferredComponent loading: must be one of #{LOADING.map(&:inspect).join(", ")}"
      end

      @id = id
      @src = src
      @html_attrs = html_attrs.symbolize_keys
    end

    def call
      content_tag(:div, safe_join([ frame, status, message, retry_button, link ]), **merge_html_attrs({
        id: "#{@id}-section",
        data: add_caller_data(controller: "deferred", action: ACTIONS, deferred_src_value: @src,
          deferred_loading_value: loading_text, deferred_failed_value: failed_text, deferred_unsure_value: unsure_text)
      }, @html_attrs))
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

    def loading_text = I18n.t("modelrails_ui.deferred.loading", default: "Loading…")

    def failed_text
      I18n.t("modelrails_ui.deferred.failed", default: "This section couldn't load.")
    end

    def unsure_text
      I18n.t("modelrails_ui.deferred.unsure", default: "We can't tell if that worked. Anything you typed is still here.")
    end

    def frame
      placeholder = content.presence || render(UI::SkeletonComponent.new(class: "h-24 w-full"))
      content_tag(:"turbo-frame", safe_join([ PLACEHOLDER, placeholder ]),
        id: @id, src: @src, loading: @loading, class: FRAME, data: { deferred_target: "frame" })
    end

    def status = tag.p(role: "status", class: "sr-only", data: { deferred_target: "status" })

    def message
      tag.p(id: "#{@id}-message", role: "alert", class: "text-sm text-danger", data: { deferred_target: "message" })
    end

    def retry_button
      text = I18n.t("modelrails_ui.deferred.retry", default: "Try again")
      render(UI::ButtonComponent.new(text, variant: :outline, tone: :neutral, hidden: true, class: "mt-3",
        "aria-describedby": "#{@id}-message", data: { deferred_target: "retry", action: "deferred#retry" }))
    end

    def link
      text = I18n.t("modelrails_ui.deferred.open", default: "Open this section")
      tag.noscript(render(UI::ButtonComponent.new(text, href: @src, variant: :outline, tone: :neutral)))
    end
  end
end
