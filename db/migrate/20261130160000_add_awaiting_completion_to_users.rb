class AddAwaitingCompletionToUsers < ActiveRecord::Migration[8.2]
  def change
    # True only for an account made through Google or GitHub until it ticks the code of conduct; every
    # account before this was made through a form that asked, or by the operator.
    add_column :users, :awaiting_completion, :boolean, default: false, null: false
  end
end
