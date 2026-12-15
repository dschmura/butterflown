FactoryBot.define do
  factory :stored_file do
    uploader factory: :user
    kind { "image" }
    state { "waiting" }
  end
end
