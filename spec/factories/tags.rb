FactoryBot.define do
  factory :tag do
    workspace
    sequence(:name) { |n| "Keyword #{n}" }
  end
end
