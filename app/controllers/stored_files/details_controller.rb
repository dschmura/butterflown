module StoredFiles
  class DetailsController < ApplicationController
    # Each pick is one field of its own form; a refused one is shown beside that field. See /docs/developer/stored-files.
    PICKS = %w[audio_track video_track poster_at cover_shown].freeze

    # A pick costs the processing an upload does, so it spends the same budget; a description or a shown detail does not.
    rate_limit to: StoredFile::NewFileBudget::LIMIT, within: StoredFile::NewFileBudget::WINDOW, scope: StoredFile::NewFileBudget::SCOPE,
      by: -> { Current.user&.id || request.remote_ip }, only: :update, if: -> { PICKS.any? { params.key?(it) } },
      with: -> { redirect_to stored_file_details_path(params[:stored_file_id]), status: :see_other, alert: t("direct_uploads.rate_limited") }
    before_action :set_stored_file
    rescue_from Pundit::NotAuthorizedError, with: :not_found

    def show
      authorize @stored_file, :update?
    end

    def update
      authorize @stored_file
      pick = PICKS.find { params.key?(it) }
      change = if pick then picked(pick) elsif params.key?(:stored_file) then describe else show_or_hide end
      return if performed?

      redirect_to stored_file_details_path(params[:stored_file_id]), status: :see_other, notice: (t(".#{change}") if change)
    end

    private

    def set_stored_file
      @stored_file = StoredFile.find_signed(params[:stored_file_id], purpose: :stored_file)
      not_found unless @stored_file
    end

    def describe
      @stored_file.update!(params.expect(stored_file: [ :description ]))
      :described
    end

    def show_or_hide
      field = params[:detail].to_s
      return unless StoredFile::Details::FIELDS.include?(field) && @stored_file.details.to_h.key?(field)

      if params[:shown] == "true"
        @stored_file.show_detail!(field, by: Current.user)
        :shown
      else
        @stored_file.hide_detail!(field, by: Current.user)
        :hidden
      end
    end

    # The change made, or nil once a refusal is rendered; a file being prepared goes back to the page that says so.
    def picked(pick)
      return if @stored_file.state.in?(%w[waiting processing])

      apply(pick)
    rescue StoredFile::Processing::NotAPick
      refuse_pick(pick, t("stored_files.details.refused.#{pick}", max: @stored_file.details.to_h["duration"].to_f.floor))
    rescue StoredFile::Processing::NotReprocessable
      refuse_pick(pick, @stored_file.original_removed? ? t("stored_files.details.refused.original_removed") : t("stored_files.details.refused.preparing"))
    rescue StoredFile::Processing::Unavailable => refusal
      refuse_pick(pick, refusal.reason == :media_unavailable ? StoredFiles.media_unavailable_sentence(@stored_file.kind) : StoredFiles.turned_off_sentence(@stored_file.kind))
    rescue ActiveRecord::RecordInvalid => error
      raise unless error.record.waiting_refused?

      refuse_pick(pick, StoredFile.waiting_sentence(error.record.kind))
    end

    # Base ten only, so "0x1" is no number rather than one; an empty track is the one as uploaded.
    def apply(pick)
      value = params[pick].to_s
      case pick
      when "audio_track", "video_track"
        track = value.empty? ? nil : Integer(value, 10, exception: false) || value
        @stored_file.pick_track!(pick.delete_suffix("_track"), track, by: Current.user) ? :track_picked : :track_unchanged
      when "poster_at"
        @stored_file.pick_poster_frame!(Integer(value, 10, exception: false), by: Current.user)
        :frame_picked
      else
        @stored_file.show_cover!(value == "true", by: Current.user)
        value == "true" ? :cover_shown : :cover_hidden
      end
    end

    def refuse_pick(pick, message)
      @pick_errors = { pick => message }
      render :show, status: :unprocessable_content
      nil
    end

    def not_found = head(:not_found)
  end
end
