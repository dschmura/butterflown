# Your photos: every photo the signed-in person has added, across their communities, and each image. Someone
# else's is not found, like one that doesn't exist. See /docs/developer/memories.
class PhotosController < ApplicationController
  # It sets no-store for HTML only; an image sets its own headers.
  skip_after_action :prevent_authenticated_html_caching, only: :show

  UPLOADS_AN_HOUR = 300
  rate_limit to: UPLOADS_AN_HOUR, within: 1.hour, only: :create, name: "own_photos", by: -> { Current.user.id },
    with: -> { redirect_to photos_path, alert: t("photos.create.rate_limited"), status: :see_other }

  def index
    load_the_page
  end

  # Whole photos only: an id of a file already stored is no upload, and is left out.
  def create
    uploads = Array(params[:photos]).grep(ActionDispatch::Http::UploadedFile)
    return redirect_to(photos_path, alert: t(".none_chosen"), status: :see_other) if uploads.empty?

    @batch = Photo::Batch.new(owner: Current.user, uploads: uploads)
    if @batch.save
      redirect_to photos_path, notice: t(".added", count: @batch.added.size), status: :see_other
    else
      load_the_page
      render :index, status: :unprocessable_content
    end
  end

  def show
    photo = mine.find_by(id: params[:id])
    return head :not_found unless photo&.ready_to_serve?

    response.headers["Cache-Control"] = "private, no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "inline", filename: photo.image.filename.to_s)
    response.content_type = "image/jpeg"
    response.charset = false
    # Streamed, not buffered, so Rack::ETag has no body to digest.
    bytes = photo.image.download
    self.response_body = Enumerator.new { |out| out << bytes }
  end

  # Whether it can go now is the photo's to say; whose it is, `mine` answers.
  def destroy
    photo = mine.find(params[:id])
    if photo.delete_for_good
      redirect_to photos_path, notice: t(".deleted"), status: :see_other
    else
      refusal = photo.errors.full_messages.to_sentence
      redirect_to photos_path, status: :see_other, alert: refusal
    end
  end

  private

  def mine = Current.user.photos

  def load_the_page
    @pagy, @photos = pagy(mine.order(created_at: :desc, id: :desc), limit: 24)
    @places = Photo::Places.new(@photos.to_a, viewer: Current.user)
    @allowance = Photo::Allowance.new(Current.user)
  end
end
