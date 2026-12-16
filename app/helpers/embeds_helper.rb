module EmbedsHelper
  # Nothing where the workspace turned embeds off, so a pasted link stays one.
  def embed_links_data(workspace, project)
    return {} unless workspace.file_type_on?(:embed)

    { controller: "embed-links", action: "lexxy:insert-link->embed-links#insert",
      embed_links_url_value: workspace_project_embeds_path(workspace, project),
      embed_links_hosts_value: Embed::Provider::ALL.flat_map(&:hosts),
      embed_links_made_value: t("embeds.made", provider: "%{provider}") }
  end
end
