module StoredFiles
  class DetailsController < ApplicationController
    before_action :set_stored_file
    rescue_from Pundit::NotAuthorizedError, with: :not_found

    def show
      authorize @stored_file, :update?
    end

    def update
      authorize @stored_file

      change = params.key?(:stored_file) ? describe : show_or_hide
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

    def not_found = head(:not_found)
  end
end
