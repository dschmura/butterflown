# The actions a viewer may take on a memory, a reflection or a comment, each offered only when its policy
# allows. Labels and hints are plain words from the code of conduct. See /docs/developer/screens.
module TakingPartHelper
  # `parts` are the author's resources as the viewer sees them (Memory::Reading#author_parts).
  # Folded, its tags are out of sight, so Tags leads to their own page.
  def memory_actions(memory, reflecting:, parts:, folded: false)
    workspace = memory.workspace
    direct = []
    if reflecting.persisted?
      direct << { label: t("workspaces.memories.actions.change_reflection"), href: edit_workspace_memory_reflection_path(workspace, memory), about: :on } if part_policy(reflecting.words, ReflectionPolicy).update?
    elsif may_reflect?(reflecting)
      direct << { label: t("workspaces.memories.actions.reflect"), href: new_workspace_memory_reflection_path(workspace, memory), about: :on }
    end
    direct << { label: t("workspaces.memories.actions.comment"), href: "#comment-on-memory-body", about: :on, field: true } if may_comment_on?(memory)
    if part_policy(workspace.draft_memory(by: Current.user)).create?
      direct << { label: t("workspaces.memories.actions.follow"), href: new_workspace_memory_path(workspace, follows: memory.id) }
    end
    if parts.any? && may_mention_in?(memory, parts.first)
      direct << { label: t("workspaces.memories.actions.mention"), href: workspace_memory_mentions_path(workspace, memory), about: :in }
    end
    # Its own panel opens the tags, but a memory folded behind a block has none.
    if folded && may_tag?(memory)
      direct << { label: t("workspaces.memories.actions.tag"), href: workspace_memory_tags_path(workspace, memory), about: :on }
    end

    more = []
    if part_policy(PersonalHide.new(user: Current.user, memory: memory)).create?
      more << { label: t("workspaces.memories.actions.hide_memory"), href: new_workspace_memory_hide_path(workspace, memory),
                hint: t("workspaces.memories.actions.hide_memory_hint") }
    end
    more.concat(asking_and_flagging(memory, parts.first, workspace, ask: { memory_id: memory.id }))
    { direct: direct, more: more }
  end

  def reflection_actions(reflection, memory)
    workspace = memory.workspace
    direct = []
    direct << { label: t("workspaces.memories.actions.comment"), href: "#comment-on-reflection-#{reflection.id}-body", about: :on, field: true } if may_comment_on?(reflection)
    if may_mention_in?(memory, reflection)
      direct << { label: t("workspaces.memories.actions.mention"), href: workspace_memory_mentions_path(workspace, memory, part: reflection.id), about: :in }
    end
    if may_tag?(reflection)
      direct << { label: t("workspaces.memories.actions.tag"), href: workspace_memory_tags_path(workspace, memory, part: reflection.id), about: :on,
                  frame: tags_frame_id(reflection) }
    end

    more = []
    if part_policy(PersonalHide.new(user: Current.user, memory_resource: reflection)).create?
      more << { label: t("workspaces.memories.actions.hide_reflection"), href: workspace_memory_resource_hide_path(workspace, reflection),
                method: :post, hint: t("workspaces.memories.actions.hide_reflection_hint") }
    end
    more.concat(asking_and_flagging(reflection, reflection, workspace))
    { direct: direct, more: more }
  end

  def comment_actions(comment, memory)
    workspace = memory.workspace
    direct = []
    if part_policy(comment).update?
      direct << { label: t("workspaces.memories.actions.change_comment"), href: edit_workspace_memory_comment_path(workspace, memory, comment) }
    elsif part_policy(comment).destroy?
      direct << { label: t("workspaces.memories.actions.take_down"), href: edit_workspace_memory_comment_path(workspace, memory, comment) }
    end
    more = []
    more.concat(flagging(comment, workspace))
    { direct: direct, more: more }
  end

  # What an action acts on, for its accessible name: whose memory, reflection or comment, and from when.
  def item_name(record)
    kind = { "Comment" => "comment", "MemoryResource" => "reflection" }.fetch(record.class.name, "memory")
    t("workspaces.memories.actions.item.#{kind}", credit: credit_label(record.credit), date: l(viewer_day(record.created_at), format: :long))
  end

  # Asked by the action row and by the composer; answered once per item on the page.
  def may_comment_on?(commentable)
    @may_comment ||= {}
    @may_comment.fetch([ commentable.class.name, commentable.id ]) do
      @may_comment[[ commentable.class.name, commentable.id ]] = part_policy(Comment.new(commentable: commentable, author: Current.user)).create?
    end
  end

  # Policies as Pundit builds them, sharing the viewer's membership, found once for the page.
  # Whether they may mention people in this memory; the same for each part they can see, so asked once a page.
  def may_mention_in?(memory, part)
    @may_mention ||= {}
    @may_mention.fetch(memory.id) { @may_mention[memory.id] = part_policy(Mention.new(memory_resource: part, mentioned_by: Current.user)).create? }
  end

  # Not for someone who has: theirs is changed, not added to.
  def may_reflect?(reflecting) = !reflecting.persisted? && part_policy(reflecting.words, ReflectionPolicy).create?

  def may_tag?(taggable) = part_policy(Tagging.new(taggable: taggable, added_by: Current.user)).create?

  def part_policy(record, policy_class = nil)
    (policy_class || Pundit::PolicyFinder.new(record).policy!).new(Current.user, record).tap do |found|
      found.known_membership = viewer_membership
    end
  end

  private

  def viewer_membership
    return @viewer_membership if defined?(@viewer_membership)

    @viewer_membership = Current.workspace&.memberships&.kept&.find_by(user: Current.user)
  end

  # Asking for a removal is about one resource; flagging is about the memory or the reflection itself.
  # On a memory with several parts, the request form asks which one.
  def asking_and_flagging(flaggable, resource, workspace, ask: nil)
    actions = []
    if resource && part_policy(RemovalRequest.new(memory_resource: resource, requester: Current.user)).create?
      actions << { label: t("workspaces.memories.actions.ask_to_remove"),
                   href: new_workspace_removal_request_path(workspace, ask || { memory_resource_id: resource.id }),
                   hint: t("workspaces.memories.actions.ask_to_remove_hint") }
    end
    actions.concat(flagging(flaggable, workspace))
  end

  # Flagging it for the admins; and for an admin, hiding it at once, which files a flag another admin decides.
  def flagging(flaggable, workspace)
    flag_policy = part_policy(Flag.new(flaggable: flaggable, flagger: Current.user))
    return [] unless flag_policy.create?

    where = { flaggable_type: flaggable.class.name, flaggable_id: flaggable.id }
    actions = [ { label: t("workspaces.memories.actions.flag"), href: new_workspace_flag_path(workspace, where),
                  hint: t("workspaces.memories.actions.flag_hint") } ]
    if flag_policy.hide_directly?
      actions << { label: t("workspaces.memories.actions.hide_directly"), href: new_workspace_direct_hide_path(workspace, where),
                   hint: t("workspaces.memories.actions.hide_directly_hint") }
    end
    actions
  end
end
