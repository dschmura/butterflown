module Photos
  # A person's own photos to tick, for the forms that use them in a memory or a reflection. Answers the forms' frame.
  # See /docs/developer/screens.
  class ChoicesController < ApplicationController
    def index
      return redirect_to(photos_path) unless turbo_frame_request?

      @pagy, @photos = pagy(Current.user.photos.newest_first, limit: 24)
      Photo.load_file_names_of(@photos)
      @places = Photo::Places.new(@photos.to_a, viewer: Current.user)
    end
  end
end
