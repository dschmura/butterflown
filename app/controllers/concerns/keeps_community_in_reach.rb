# A person's own page, outside any community, with the bar of the one they were last in, so its pages stay in
# reach. Someone in none has no bar. See /docs/developer/screens.
module KeepsCommunityInReach
  private

  def keep_community_in_reach
    Current.workspace = Current.user.last_community
  end
end
