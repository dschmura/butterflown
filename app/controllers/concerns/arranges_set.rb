# The including controller defines `slot_holder`, found through the workspace. See /docs/developer/files-on-records.
module ArrangesSet
  extend ActiveSupport::Concern
  include UploadsToSlot

  def update
    stored_file = file_to_arrange or return head(:not_found)
    position = Integer(params[:position], exception: false)
    return head(:bad_request) unless position || params.key?(:label)

    position ? move(stored_file, position) : relabel(stored_file)
    redirect_to_referer
  rescue ActiveRecord::RecordInvalid => error
    raise unless error.record.is_a?(StoredFile) && error.record.set_refused?

    refuse_upload(error.record.errors.full_messages.first)
  end

  def destroy
    stored_file = file_to_arrange or return head(:not_found)
    stored_file.release!
    flash[:notice] = t("stored_files.set.removed")
    redirect_to_referer
  end

  private

  def file_to_arrange
    holder = slot_holder
    authorize holder, :update?
    holder.files_in_set(params[:slot]).find_by(id: params[:id]) if holder.holds_set_in?(params[:slot])
  end

  def move(stored_file, position)
    stored_file.move_to!(position)
    count = stored_file.holder.files_in_set(stored_file.slot).count
    flash[:notice] = t("stored_files.set.moved", place: stored_file.position + 1, count:)
  end

  def relabel(stored_file)
    stored_file.update!(label: params[:label].presence)
    flash[:notice] = t("stored_files.set.labelled")
  end
end
