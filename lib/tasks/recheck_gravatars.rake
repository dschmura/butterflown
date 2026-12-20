namespace :users do
  desc "Check Gravatar again for every user marked as having none"
  task recheck_gravatars: :environment do
    queued = 0
    User.where(has_gravatar: false).find_each do |user|
      CheckGravatarJob.perform_later(user)
      queued += 1
    end

    puts "Queued a Gravatar check for #{queued} #{"user".pluralize(queued)}."
  end
end
