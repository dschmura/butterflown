module WorkspaceNavHelper
  # Explicit so the helper spec gets the sub-nav that Settings derives from.
  include SettingsNavigationHelper

  # Which workspace section the current request belongs to. Today only
  # :settings is consumed (primary-nav active state + whether the secondary
  # sub-nav renders); Overview/Projects return nil. Derived from the
  # controller/action — a pure read, no per-controller macro. `:all` means
  # every action of that controller is a settings page; the array on
  # "workspaces" matches the old `layout "settings", only:` split, since
  # workspaces#show is the Overview, not a settings page.
  WORKSPACE_SETTINGS_ENDPOINTS = {
    "workspaces" => %w[edit update],
    "workspaces/logos" => :all,
    "workspaces/settings" => :all,
    "workspaces/members" => :all,
    "workspaces/invitations" => :all
  }.freeze

  def current_workspace_section
    path = controller.controller_path
    actions = WORKSPACE_SETTINGS_ENDPOINTS[path]
    return :settings if actions == :all || actions&.include?(controller.action_name)
    # What is under one of those, such as a member's record, is in Settings too.
    return :settings if WORKSPACE_SETTINGS_ENDPOINTS.any? { |parent, all| all == :all && path.start_with?("#{parent}/") }

    nil
  end

  # A community's own pages carry its top bar; its settings keep the sidebar. /docs/developer/screens
  def community_bar? = Current.workspace.present? && current_workspace_section != :settings && !still_joining?

  # Every link into a community leads a new member back to the step they are on, so until they finish it offers none.
  def still_joining?
    return @still_joining if defined?(@still_joining)

    @still_joining = Current.workspace.present? && JoiningGate.unfinished?(Current.workspace, Current.user)
  end

  # The pages of a community this viewer can open, and the controllers that belong to each. One marked `menu` is
  # in the menu under the community's name on narrow screens, not among the tabs.
  def community_nav_items
    workspace = Current.workspace
    @community_nav_items ||= [
      { label: t("workspaces.sidebar.memories"), href: workspace_path(workspace), icon: :home, within: %w[workspaces/memories workspaces/memory_resources] },
      { label: t("workspaces.memories.index.timeline"), href: workspace_timeline_path(workspace), icon: :calendar, within: %w[workspaces/timelines] },
      { label: t("workspaces.memories.index.gallery"), href: workspace_gallery_path(workspace), icon: :photo, within: %w[workspaces/galleries] },
      ({ label: t("workspaces.memories.index.people"), href: workspace_people_path(workspace), icon: :user_group, within: %w[workspaces/people] } if policy(:person).index?),
      ({ label: t("workspaces.memories.index.moderation"), href: workspace_moderation_path(workspace), menu: true, within: %w[workspaces/moderation workspaces/moderations workspaces/audit_logs] } if policy(:moderation).show?)
    ].compact
  end

  # What the menu under the community's name leads to, besides other communities.
  def community_menu_links(narrow: false)
    settings = workspace_settings_nav_items.first
    links = narrow ? community_nav_items.select { |item| item[:menu] }.map { |item| { **item.slice(:label, :href), current: community_nav_current(item) } } : []
    settings ? [ *links, { label: t("workspaces.sidebar.settings"), href: settings[:href] } ] : links
  end

  # "page" on the page itself, "true" on one inside it, such as a single memory.
  def community_nav_current(item)
    return "page" if current_page?(item[:href])

    "true" if item[:within].any? { |path| controller.controller_path == path || controller.controller_path.start_with?("#{path}/") }
  end

  # The bar's search box, but not beside a page's own.
  def community_search_box? = %w[workspaces/browses workspaces/searches].exclude?(controller.controller_path)

  def may_share_a_memory?
    return @may_share_a_memory if defined?(@may_share_a_memory)

    @may_share_a_memory = policy(Current.workspace.draft_memory(by: Current.user)).create?
  end

  # The community's own colour, for what is drawn in it: a desaturated one for a personal community, none without a hue.
  def community_accent_attributes
    return {} unless (workspace = Current.workspace)
    return { data: { workspace_kind: "personal" } } if workspace.personal?

    hue = workspace.identity.custom_hue
    hue ? { data: { workspace_branded: "" }, style: Workspace::Accent.for(hue).style } : {}
  end

  # Workspace-shell nav items (Overview, Projects, and Settings for org
  # workspaces). Settings is active whenever the current page is a
  # workspace-settings-section page (see #current_workspace_section), so the
  # primary nav highlights correctly on every sub-page — Profile, Members,
  # Invitations, Limits & Plan — not just the Profile landing.
  def workspace_shell_nav_items
    workspace = Current.workspace
    items = [
      { label: t("workspaces.sidebar.memories"), href: workspace_path(workspace),
        icon: :home, active: current_page?(workspace_path(workspace)) }
    ]
    # The first sub-nav item this user can open, so Settings never refuses (#1153).
    settings = workspace_settings_nav_items
    if settings.any?
      items << { label: t("workspaces.sidebar.settings"), href: settings.first[:href],
                 icon: :cog, active: current_workspace_section == :settings }
    end
    items
  end
end
