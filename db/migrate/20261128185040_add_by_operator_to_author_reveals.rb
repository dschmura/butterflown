class AddByOperatorToAuthorReveals < ActiveRecord::Migration[8.2]
  def change
    # An operator's reveal is shown to the operators only: logging it to admins would tell a sole
    # admin who wrote the memory that they had been revealed.
    add_column :author_reveals, :by_operator, :boolean, default: false, null: false
  end
end
