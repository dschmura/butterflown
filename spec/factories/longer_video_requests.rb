FactoryBot.define do
  factory :longer_video_request do
    workspace
    user
    seconds { 62.minutes.to_i }
    bytes { 700.megabytes }

    trait(:approved) { approved_at { Time.current } }
  end
end
