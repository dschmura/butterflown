require "rails_helper"

# A memory's words in the browser: Lexxy's toolbar from the keyboard, files uploaded through the community's route,
# and a draft kept only in the tab, with no photo in it, until the memory is saved or the member signs out.
RSpec.describe "Writing a memory's words", :photos, type: :system, community_members: true, taking_part: true do
  def editor_text(key) = I18n.t("workspaces.memories.editor.#{key}")

  def focused = page.evaluate_script("document.activeElement.getAttribute('name')")

  def press(*keys) = find(":focus").send_keys(keys)

  def stored(kind) = page.evaluate_script("Object.keys(#{kind}Storage).filter(k => k.startsWith('draft:v1:'))")

  def wait_for_session_draft(draft_key:) = wait_for_draft(draft_key, store: "session")

  def sign_out
    find("#user-menu-button, [aria-controls='user-menu']", match: :first).click
    click_button I18n.t("navigation.sign_out"), match: :first
    expect(page).to have_current_path(new_session_path, ignore_query: true)
  end

  def style(selector, property) = page.evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).#{property}")

  def toolbar_button(name) = find("lexxy-toolbar button[name='#{name}']")

  # Read only when the image never loads: what the browser holds for it, whether it counts as on screen, and what the
  # server answers when asked again.
  def image_report(selector)
    page.evaluate_async_script(<<~JS, selector)
      const [selector, done] = [arguments[0], arguments[arguments.length - 1]]
      const image = document.querySelector(selector)
      const address = image.currentSrc || image.src
      const entry = performance.getEntriesByName(new URL(address, location.href).href).at(-1)
      const style = getComputedStyle(image)
      const seen = { address, currentSrc: image.currentSrc, complete: image.complete, loading: image.loading,
                     box: image.getBoundingClientRect().toJSON(),
                     timing: entry && { status: entry.responseStatus, bytes: entry.transferSize, duration: entry.duration },
                     page: { visibility: document.visibilityState, ready: document.readyState, scrollY, innerWidth, innerHeight },
                     style: { display: style.display, visibility: style.visibility, width: style.width, height: style.height,
                              aspectRatio: style.aspectRatio, contentVisibility: style.contentVisibility },
                     hiddenBy: image.closest("[hidden], details:not([open]), [inert]")?.outerHTML?.slice(0, 120) }
      const onScreen = new Promise((resolve) => {
        const watcher = new IntersectionObserver(([change]) => {
          watcher.disconnect()
          resolve({ intersecting: change.isIntersecting, ratio: change.intersectionRatio, root: change.rootBounds?.toJSON() })
        })
        watcher.observe(image)
        setTimeout(() => resolve("no answer from the observer in 2s"), 2000)
      })
      const fetched = fetch(address).then(async (response) => ({ status: response.status, type: response.headers.get("content-type"),
                                                                 bytes: (await response.arrayBuffer()).byteLength }))
                                    .catch((error) => String(error))
      Promise.all([ onScreen, fetched ]).then(([observed, answer]) => done(JSON.stringify({ ...seen, observed, fetched: answer })))
    JS
  end

  # Chrome's own record of each sized-image request and the page load that made it (#84). Read it before image_report,
  # whose own fetch would join the list.
  def image_requests
    traffic = page.driver.browser.network.traffic.select(&:request)
    loads = traffic.map(&:request).select { it.resource_type?("Document") }.map(&:loader_id).uniq
    traffic.select { it.url.include?("/files/") && it.url.include?("size=") }.map do |exchange|
      { size: exchange.url[/size=(\d+)/, 1], type: exchange.request.resource_type,
        page_load: "#{loads.index(exchange.request.loader_id)&.next || "unknown"} of #{loads.size}",
        status: exchange.response&.status, finished: exchange.finished?,
        error: exchange.error&.then { { type: it.type, text: it.error_text, canceled: it.canceled? } } }
    end
  end

  # This process's own server log, since CI's workers share one file. A request Chrome sent that isn't here never reached the app (#84).
  def server_log
    lines = StringIO.new
    logger = Logger.new(lines, formatter: ->(_, time, _, message) { "#{time.strftime("%T.%L")} [#{Thread.current.object_id}] #{message}\n" })
    Rails.logger.broadcast_to(logger)
    yield -> { lines.string.lines.grep(/\] (Started|Completed) /).map { it.sub(%r{/files/[^?"]+}, "/files/…").strip } }
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  def puma_threads = ObjectSpace.each_object(Puma::Server).map(&:stats)

  # Where each request and background thread is waiting, and which thread holds the connection the tests share (#84).
  def waiting_threads
    holder = ActiveRecord::Base.lease_connection.lock.instance_variable_get(:@owner)
    working = Thread.list.select { it == holder || it.name.to_s.match?(/\A(puma srv tp \d|worker-)/) } - [ Thread.current ]
    working.map do |thread|
      frames = thread.backtrace.to_a.first(40).map { it.sub(%r{\A.*/gems/}, "") }
      "[#{thread.object_id}] #{thread.name} #{thread.status} #{kernel_wait(thread)}\n    #{frames.join("\n    ")}"
    end.push("Holding the connection: #{holder&.object_id || "nobody"}", *disk_pressure)
  end

  # Linux's own view of a thread: its state, the call it's in (1 is a write, 202 a lock), and the file that call is on.
  def kernel_wait(thread)
    task = "/proc/self/task/#{thread.native_thread_id}"
    return unless File.exist?(task)

    call, file = File.read("#{task}/syscall").split.first(2)
    { state: File.read("#{task}/stat")[/\) (\S)/, 1], call:, waits_in: File.read("#{task}/wchan"),
      file: (File.readlink("/proc/self/fd/#{file.hex}") if call == "1") }
  rescue SystemCallError => unreadable
    unreadable.message
  end

  # Temporary: processor ticks (10 ms each) and switches per thread of this process, by kernel thread id.
  def thread_ticks
    Dir["/proc/self/task/*"].to_h do |task|
      stat = File.read("#{task}/stat").split(") ").last.split
      switches = File.readlines("#{task}/status").grep(/ctxt_switches/).map { it[/\d+/].to_i }
      [ File.basename(task).to_i, [ File.read("#{task}/comm").strip, stat[11].to_i, stat[12].to_i, *switches ] ]
    rescue SystemCallError
      [ 0, [ "gone", 0, 0, 0, 0 ] ]
    end
  end

  def busiest_threads(before, since)
    return [] unless File.directory?("/proc/self/task")

    ruby = Thread.list.to_h { [ it.native_thread_id, "#{it.name || (it == Thread.main ? "MAIN" : "?")} #{it.backtrace.to_a.first.to_s.sub(%r{\A.*/gems/}, "")}" ] }
    rows = thread_ticks.map { |id, (name, *now)| [ id, name, *now.zip(before.fetch(id, [ nil, 0, 0, 0, 0 ]).drop(1)).map { _1 - _2.to_i } ] }
    [ "#{(Process.clock_gettime(Process::CLOCK_MONOTONIC) - since).round(1)}s, load #{File.read("/proc/loadavg").strip}",
      *rows.sort_by { -(it[2] + it[3]) }.first(14).map { |id, name, user, system, waited, pushed| "#{id} #{name}: user #{user} system #{system} waited #{waited} pushed off #{pushed} | #{ruby[id]}" },
      *`ps -eo pcpu,etimes,args --sort=-pcpu | head -12 | cut -c1-140`.lines(chomp: true) ]
  end

  def disk_pressure
    %w[/proc/pressure/io /proc/pressure/memory /proc/meminfo].select { File.readable?(it) }.flat_map do |path|
      File.readlines(path, chomp: true).grep(/some|full|MemAvailable|Dirty|Writeback:/).map { "#{path}: #{it}" }
    end
  end

  def form_draft_fields
    page.evaluate_async_script(<<~JS)
      const done = arguments[arguments.length - 1]
      import("controllers/form_draft_controller").then((m) => done(Object.keys(m.serializeForm(document.getElementById("memory-draft-form")))))
    JS
  end

  it "formats with Lexxy's own toolbar, reached and worked from the keyboard, and keeps the formats" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)

    toolbar = find("lexxy-toolbar[role='toolbar']")
    expect(toolbar.all("button[name]", visible: :all).map { |button| button[:name] })
      .to include("bold", "italic", "strikethrough", "underline", "highlight", "link", "quote", "unordered-list", "ordered-list")
    expect(toolbar).to have_css("button[name='image']").and have_css("button[name='file']")
    expect(toolbar).to have_no_css("button[name='table'], button[name='code']")
    write_words label, with: "We rowed "
    press(:shift, :tab)
    expect(focused).to eq("image").or eq("bold")
    press(:right) until focused == "underline"
    press(:enter)
    expect(page).to have_css("lexxy-toolbar button[name='underline'][aria-pressed='true']")
    press(:tab)
    expect(page.evaluate_script("document.activeElement.isContentEditable")).to be(true)
    page.driver.browser.keyboard.type("boldly")
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memories.form.save")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(page).to have_css("[data-memory-words] u", text: "boldly")
  end

  it "uploads an image and audio into the words through the community's route, and shows them on the memory once they are ready" do
    require_media_tools("ffmpeg", "ffprobe", "exiftool")
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    audio = Tempfile.create([ "song", ".mp3" ]).path
    system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "sine=frequency=440:duration=2", audio, exception: true)

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "The dock at dawn. "
    toolbar_button("image").click
    find("lexxy-editor input[type=file]", visible: :all).set(jpeg_tempfile)
    expect(page).to have_css("lexxy-editor action-text-attachment img, lexxy-editor .attachment img", wait: 10)
    toolbar_button("file").click
    find("lexxy-editor input[type=file]", visible: :all).set(audio)
    expect(page).to have_css("lexxy-editor .attachment--file, lexxy-editor action-text-attachment[content-type^='audio']", wait: 10)
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memories.form.save")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(page).to have_text(I18n.t("stored_files.stored_file.preparing_audio"))
    server_log do |served|
      perform_enqueued_jobs(only: StoredFile::ProcessJob)
      page.refresh
      expect(find("[data-memory-words] img")[:src]).to include("/files/")
      ticks, since, log = thread_ticks, Process.clock_gettime(Process::CLOCK_MONOTONIC), File.size("log/test.log")
      tries = 0
      page.document.synchronize(10, errors: [ RSpec::Expectations::ExpectationNotMetError ]) do
        tries += 1
        expect(page.evaluate_script("document.querySelector('[data-memory-words] img').naturalWidth")).to be > 0
      end
      warn ([ "TRIES #{tries}, log grew #{File.size("log/test.log") - log} bytes" ] + busiest_threads(ticks, since)).map { "PASS-BUSY #{it}" }.join("\n")
    rescue RSpec::Expectations::ExpectationNotMetError => error
      busy = [ "TRIES #{tries}, log grew #{File.size("log/test.log") - log} bytes" ] + busiest_threads(ticks, since)
      warn busy.map { "BUSY #{it}" }.join("\n")
      waiting = waiting_threads
      seen = "Chrome's requests for it: #{image_requests}\nPuma: #{puma_threads}\nThe server's log:\n  #{served.call.join("\n  ")}"
      image = begin
        image_report("[data-memory-words] img")
      rescue Ferrum::Error => no_answer
        no_answer.message
      end
      raise error, "#{error.message}\n#{seen}\nThe image: #{image}\nThe threads:\n  #{waiting.join("\n  ")}"
    end
    expect(page).to have_css("[data-memory-words] audio[controls][src*='/files/']")
    expect_aaa_in_both_themes
  end

  it "adds a link from the keyboard, through the link dialog" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "The club"
    3.times { press(:shift, :left) }

    press(:shift, :tab)
    press(:right) until focused == "link"
    press(:enter)
    dialog = find("[data-dropdown-panel][role='dialog']")
    expect(page.evaluate_script("document.activeElement.id")).to eq(dialog.find("input")[:id])
    expect_aaa_in_both_themes
    page.driver.browser.keyboard.type("https://club.example/")
    press(:enter)
    click_button I18n.t("workspaces.memories.form.save")

    expect(page).to have_css("[data-memory-words] a[href='https://club.example/']", text: "lub")
  end

  it "keeps a draft of the words in this tab only, never a photo, and lets it go on save" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    attach_file I18n.t("workspaces.memories.form.add_photo"), jpeg_tempfile
    fill_in I18n.t("workspaces.memories.form.alt_label"), with: "Two canoes on a pebble beach"
    write_words label, with: "The island before breakfast."
    wait_for_session_draft(draft_key:)

    expect(stored("local")).to be_empty
    expect(form_draft_fields.grep(/own_resources_attributes\]\[(?!0\])/)).to be_empty
    expect(form_draft_fields).to include("memory[own_resources_attributes][0][words]")
    visit new_workspace_memory_path(community)
    click_button I18n.t("form_draft.recover")
    expect(words_editor(label)).to have_css("[contenteditable]", text: "The island before breakfast.")
    expect(page).to have_field(I18n.t("workspaces.memories.form.alt_label"), with: "")
    click_button I18n.t("workspaces.memories.form.save")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(stored("session")).to be_empty
  end

  it "lets the tab's drafts go when the member signs out" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)

    sign_out

    expect(stored("session")).to be_empty
  end

  it "says how to reach the formatting, and marks focus and pressed" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)

    editor = words_editor(label)
    hint = find("##{editor[:id]}-keys")
    expect(hint).to have_text(editor_text("keys_hint"))
    expect(editor["aria-describedby"].split).to include(hint[:id])
    expect(page).to have_css("[contenteditable][aria-describedby~='#{hint[:id]}']")
    write_words label, with: "We rowed"
    press(:shift, :tab)
    expect(style(":focus", "outlineStyle")).not_to eq("none")
    unpressed_fill = toolbar_button("bold").style("background-color")["background-color"]
    toolbar_button("bold").click
    expect(page).to have_css("lexxy-toolbar button[name='bold'][aria-pressed='true']")
    expect(toolbar_button("bold").style("background-color")["background-color"]).not_to eq(unpressed_fill)
  end

  it "presses and lets go of every format, and opens and closes the link dialog" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "We rowed"

    %w[bold italic strikethrough underline quote unordered-list].each do |name|
      toolbar_button(name).click
      expect(page).to have_css("lexxy-toolbar button[name='#{name}'][aria-pressed='true']"), name
      toolbar_button(name).click
      expect(page).to have_css("lexxy-toolbar button[name='#{name}'][aria-pressed='false']"), name
    end
    expect(toolbar_button("link")["aria-expanded"]).to eq("false")
    toolbar_button("link").click
    expect(page).to have_css("lexxy-toolbar button[name='link'][aria-expanded='true']")
    find(":focus").send_keys(:escape)
    expect(page).to have_css("lexxy-toolbar button[name='link'][aria-expanded='false']")
  end

  it "offers a draft with a visible notice and buttons, and scrubs both keys from the page" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)
    visit new_workspace_memory_path(community)

    notice = find("[data-form-draft-target='notice']")
    expect(notice).to have_text(I18n.t("form_draft.notice"))
    expect(notice).to have_button(I18n.t("form_draft.recover"))
    expect(page.evaluate_script("document.querySelectorAll('meta[name^=\"form-draft\"][name$=\"-key\"]').length")).to eq(0)
  end

  it "lets a draft go after 48 hours" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)

    cdp_add_init_script("const realNow = Date.now.bind(Date); Date.now = () => realNow() + 49 * 60 * 60 * 1000")
    visit new_workspace_memory_path(community)
    wait_for_storage("!Object.keys(sessionStorage).some(k => k.startsWith('draft:v1:'))")

    expect(page).to have_no_text(I18n.t("form_draft.notice"))
  end

  it "keeps a draft to its tab: a new tab finds none" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)

    within_window(open_new_window) do
      visit new_workspace_memory_path(community)
      expect(words_editor(label)).to have_css("[contenteditable]")
      expect(page).to have_no_text(I18n.t("form_draft.notice"))
      expect(stored("session")).to be_empty
    end
  end

  it "clears a tab's draft once another tab signs out, and a new sign-in never reads it" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)
    other_tab = open_new_window

    within_window(other_tab) do
      visit workspace_path(community)
      sign_out
      sign_in_via_form(author)
    end
    visit new_workspace_memory_path(community)

    expect(words_editor(label)).to have_css("[contenteditable]")
    expect(page).to have_no_text(I18n.t("form_draft.notice"))
    expect(stored("session")).to be_empty
  end

  it "clears a tab's draft on its next page once another tab signed out, though no draft form loads" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)

    within_window(open_new_window) do
      visit workspace_path(community)
      sign_out
    end
    visit new_workspace_memory_path(community)

    expect(page).to have_current_path(new_session_path, ignore_query: true)
    expect(stored("session")).to be_empty
  end

  it "still saves the words when the browser blocks tab storage" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")

    sign_in_via_form(author)
    cdp_add_init_script(<<~JS)
      Object.defineProperty(window, "sessionStorage", { get() { throw new DOMException("blocked", "SecurityError") } })
    JS
    visit new_workspace_memory_path(community)
    write_words label, with: "Kept anyway."
    click_button I18n.t("workspaces.memories.form.save")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(page).to have_css("[data-memory-words]", text: "Kept anyway.")
  end
end
