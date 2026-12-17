FactoryBot.define do
  factory :embed do
    workspace
    creator factory: :user
    provider { "youtube" }
    media_key { "dQw4w9WgXcQ" }
    state { "ready" }
    title { "A talk" }
    checked_at { Time.current }
  end
end
