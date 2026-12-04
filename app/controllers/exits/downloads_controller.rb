module Exits
  # Your words from one community, as a single page to keep: your memories and your reflections, never anyone else's
  # parts. Photos download one by one from the exit page, as their originals. See /docs/developer/leaving.
  class DownloadsController < ApplicationController
    include ExitPageScoped

    DOWNLOADS_AN_HOUR = 30

    rate_limit to: DOWNLOADS_AN_HOUR, within: 1.hour, name: "exit_downloads", by: -> { Current.user.id },
      with: -> { redirect_to exit_path(params[:exit_slug]), alert: t("exits.rate_limited") }

    def show
      response.headers["X-Content-Type-Options"] = "nosniff"
      send_data render_to_string(:show, layout: false, formats: :html), type: "text/html; charset=utf-8",
        disposition: "attachment", filename: "#{@exit_page.workspace.slug}-memories.html"
    end
  end
end
