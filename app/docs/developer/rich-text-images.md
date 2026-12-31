---
title: Images in a Rich-Text Field
description: A recipe for letting a rich-text field on a model of your own take images and PDFs as stored files, from the model to the upload route, the form, the save and the specs
keywords: rich text images pdf upload stored files lexxy editor direct upload writes_rich_text_files holdsfiles richtextuploadscontroller write without_pasted fork recipe
---

# Images in a Rich-Text Field

In the base, the document body is the only rich-text field that takes images and PDFs. Any other `rich_text_area` renders with no attach buttons (see [Rich text without files](/docs/developer/files-in-documents#rich-text-without-files)). This recipe gives a field on a model of your own the same behaviour as the document body: an upload becomes a `waiting` stored file, a save claims it, and readers get the cleaned copy. [Stored Files](/docs/developer/stored-files) explains each of those parts; this page only shows how to connect them.

The example is a workspace-level `Note` with `has_rich_text :content`, built as in [Adding a workspace-scoped feature](/docs/developer/extending#adding-a-workspace-scoped-feature): `Tenanted`, a `NotePolicy` and a `Workspaces::NotesController`. The Note files are yours to write; every other class and method named here comes with the base, Rails or a gem the base uses.

## 1. The model

Read the [warnings](#warnings) before you choose the model: the field must not go on `User`, `Workspace` or `Project`.

```bash
bin/rails generate model Note workspace:references
bin/rails db:migrate
```

The rich text needs no column of its own: `has_rich_text` keeps it in Action Text's `action_text_rich_texts` table. The generator writes a factory with `workspace { nil }`; change that line to `workspace`, or the first `create(:note)` fails.

Then give the workspace its notes. This is an edit to a base model, `app/models/workspace.rb`, so it is one more line to carry through merges from the template:

```ruby
has_many :notes, dependent: :destroy
```

Step 4 finds notes through `@workspace.notes`, so it needs this association. `dependent: :destroy` destroys each note with its workspace, and `HoldsFiles` destroys each note's stored files with the note.

```ruby
# app/models/note.rb
class Note < ApplicationRecord
  include Tenanted
  include WritesRichTextFiles

  has_rich_text :content
  writes_rich_text_files :content

  # Who is served this note's figures and, unless the note says otherwise, who may copy them.
  def stored_file_visible_to?(user, _stored_file) = workspace.opens_for?(user)
end
```

- **`HoldsFiles`** (`app/models/concerns/holds_files.rb`) comes with `WritesRichTextFiles`, which includes it, so the note doesn't include it again. It gives the note `has_many :stored_files`, destroyed with it, and the holder methods a model may override. The default `stored_file_visible_to?` answers yes for the uploader alone, so without the override above, nobody else would see the note's figures.
- **`WritesRichTextFiles`** (`app/models/concerns/writes_rich_text_files.rb`) gives the note `write` and `without_pasted` (step 4). `writes_rich_text_files :content` names the field the same way `has_rich_text` does. A model that includes the concern but never makes that call raises `NotImplementedError` when it writes, and the error names the missing call.
- **`stored_file_visible_to?(user, stored_file)`** should match who may open the page that shows the note. `Workspace#opens_for?` is true for a current member of a workspace that is neither deleted nor suspended. The answer decides two things:
  - who is served the cleaned file through `/files` (`StoredFilePolicy#show?`);
  - who may copy it. When a writer puts one of the note's figures into a document, or into another note, `write` copies it for them if this method says yes for that writer and `stored_file_copyable_by?` (below) does too. The copy then reaches the new holder's readers, who may include clients. By default, letting too many people see the file lets too many people copy it as well.

  The original stays with its uploader: `HoldsFiles`'s default `stored_file_original_for?` answers yes for the uploader alone.
- **`stored_file_copyable_by?(user, stored_file)`** is optional. It says whether someone who can see one of the note's figures may copy it into other writing. The default says yes to everyone for a file in the note's own text. Override it to narrow that, for example to the uploader alone:

  ```ruby
  def stored_file_copyable_by?(user, stored_file) = user == stored_file.uploader
  ```

  Anyone else who pastes the figure gets `:file_not_copyable`. `write` checks that the writer can see the file before it asks, so an override can't open up a file they can't see. The note's own saves never ask, so it keeps its figures. See [Who may copy a file](/docs/developer/files-in-documents#who-may-copy-a-file).
- **`self.preload_stored_file_visibility(holders)`** is optional. Define it when `stored_file_visible_to?` reads associations, as the note's reads `workspace`. `write` calls it once with all the holders of one class whose files a save pastes, so it can load what the check reads in one go, for example `ActiveRecord::Associations::Preloader.new(records: holders, associations: :workspace).call`. `Document` defines one. Without it, a save that copies from several notes loads each note's associations one at a time, and Bullet's N+1 check fails the fork's request specs.
- **`stored_file_in_rich_text?(stored_file)`** says whether a file the note holds belongs to its written field. `write` keeps or releases a held file only when this is true, and the default `stored_file_copyable_by?` gives the same answer. The default reads the saved field, never the posted body, and is true for a file that field names, or one re-homed from a blob that field still embeds. Keep the default. Override it to answer `true` only for a model that holds files through that one field and nothing else. `Document` overrides it, because a document holds files for its body and nothing else.
- **The refusal messages.** `write` adds each refusal to `errors` on the written field, under a key of its own. Copy the document's messages from `config/locales/en/stored_files.en.yml` and change "document" to your model's word where it names the field being saved:

  ```yaml
  # config/locales/en/notes.en.yml
  en:
    activerecord:
      errors:
        models:
          note:
            attributes:
              content:
                file_from_another_workspace: "A file you added belongs to another %{workspace}. Remove it, or upload it here, then save again."
                file_not_visible: "A file you added comes from somewhere you can't open. Remove it, or upload it yourself, then save again."
                file_not_copyable: "A file you added can't be reused here. Remove it, or upload your own copy, then save again."
                file_not_ready: "A file you added is still being prepared. Wait a moment and save again, or remove it."
                file_original_removed: "A file you added can no longer be copied. Remove it, or upload it yourself, then save again."
                file_changed: "A file you added changed while you were saving. Reload the page and save again."
                file_pasted: "An image or PDF in this edit isn't part of the note as it was last saved. Remove it, or upload it here, then save again."
                storage_full: "There is no room to copy the files you added. Remove them, or remove files this %{workspace} no longer needs, then save again."
                new_files_spent: "Many images and PDFs were added in the last few minutes. Wait a few minutes, then save again."
                too_many_copies: "This edit adds more than %{count} images or PDFs from other documents. Add up to %{count} at a time, saving in between."
  ```

  You don't supply `%{workspace}`; the vocabulary backend fills it in (`config/initializers/vocabulary.rb`). `write` supplies `%{count}`. `too_many_copies` keeps "other documents", since a note's copies come from any written field in the workspace, a document's included. If a key is missing, the test environment raises `I18n::MissingTranslationData` when that refusal's message is read.

## 2. The upload route

The editor uploads each file before the note is saved, so a new note has no id yet. The upload route therefore hangs off the workspace, not the note. The note's own routes go in the same block:

```ruby
# config/routes/app.rb
resources :workspaces, param: :slug, only: [] do
  scope module: :workspaces do
    resources :notes, only: %i[show new create edit update]
    resources :note_uploads, path: "note-files", only: :create
  end
end
```

Put this block in `config/routes/app.rb`, not `config/routes.rb`. `config/routes.rb` is the template's and loads yours with `draw(:app)`; `config/routes/app.rb` is the fork's own routes file: the template freezes it once created, and `.gitattributes` marks it `merge=ours`, so a sync keeps the fork's copy.

That gives `POST /workspaces/:workspace_slug/note-files`, the helper `workspace_note_uploads_path(workspace)`, and the controller `Workspaces::NoteUploadsController`, beside the note's `workspace_notes_path`, `workspace_note_path`, `new_workspace_note_path` and `edit_workspace_note_path`.

The upload route and the note's own actions both authorize through `NotePolicy`. Its `create?` should refuse some members, so that step 5 has someone to refuse. Here, as in the extending page's example policy, it asks for the `manage_projects` permission, which the viewer role lacks:

```ruby
# app/policies/note_policy.rb
class NotePolicy < ApplicationPolicy
  def show?
    membership.present?
  end

  def create?
    can?("manage_projects")
  end

  def new? = create?

  def update? = create?

  def edit? = update?
end
```

```ruby
# app/controllers/workspaces/note_uploads_controller.rb
module Workspaces
  class NoteUploadsController < RichTextUploadsController
    include WorkspaceScoped

    def create
      authorize Note, :create?
      super
    end

    private

    def upload_workspace = @workspace
  end
end
```

`RichTextUploadsController` (`app/controllers/rich_text_uploads_controller.rb`) does the rest. Always subclass it, never `DirectUploadsController`, which would store the file unencrypted and make no stored file. It takes images, SVG images and PDFs, makes a `waiting` stored file that its uploader owns and that no record holds yet, and answers the JSON the editor needs. The editor then sends the bytes to the app's own `PUT /files/upload`, which encrypts them before they are stored ([Sending the bytes](/docs/developer/files-in-documents#sending-the-bytes)); you draw no route for that. A subclass supplies one call and one method:

- **The call: `authorize` in the subclass's own `create`, before `super`.** The base's `create` calls `verify_authorized` first, so a subclass that never authorizes raises `Pundit::AuthorizationNotPerformedError` before any stored file exists. `spec/code_smells/mutating_actions_are_authorized_spec.rb` reads the routed controller's own `create`, so that is where the call has to be. Never use `skip_authorization`. It satisfies both of those checks, and it checks nothing.
- **The method: a private `upload_workspace`.** It returns the request's scoped workspace, the same one the `authorize` call checked. Here that is `@workspace`, which `WorkspaceScoped` finds from the URL among the signed-in user's own workspaces, and which also gives the policy its `Current.workspace`. Never look the workspace up from a param. If the subclass doesn't define the method, the base raises `NotImplementedError`; if the method returns `nil`, the base raises too. Both happen before any stored file is written.
- **Don't override the base's limits in a subclass.** The form's `editor_messages_data(workspace)` helper reads `RichTextUploadsController.editor_limits(workspace)`, which reads the base's `CONTENT_TYPES` and the workspace's own limits (never above the app's in `config/stored_files.yml`), not the subclass's `allowed_content_types` or `max_byte_size`. A subclass that overrides those would refuse files its editor lets through, or let through files its editor refuses. To change what rich text takes, change the base, as [Security](/docs/developer/security) describes under Rich-Text Direct Uploads.

An upload that no save claims is destroyed by `StoredFilesSweepJob` once it is older than `sweep_after` (see [Sweeping](/docs/developer/files-processing#sweeping)).

## 3. The form

This is the editor from the document form (`app/views/workspaces/projects/resources/types/_document_form.html.erb`), pointed at your route, in a form that posts to the note's own routes:

```erb
<%# app/views/workspaces/notes/_form.html.erb %>
<%= form_with model: [@workspace, @note], url: (@note.persisted? ? workspace_note_path(@workspace, @note) : workspace_notes_path(@workspace)) do |form| %>
  <%= render UI::FormFieldComponent.new(
        label: t("workspaces.notes.form.content_label"),
        error: @note.errors.messages_for(:content).first,
        id: "note_content"
      ) do |field| %>
    <%= tag.div data: editor_messages_data(@workspace) do %>
      <%= form.rich_text_area :content,
            **field.html_input_attrs,
            data: { direct_upload_url: workspace_note_uploads_path(@workspace),
                    blob_url_template: stored_file_preview_path(":signed_id") },
            class: "lexxy-content block w-full" %>
      <div role="status" aria-live="polite" data-editor-messages-target="status"></div>
      <template data-editor-messages-target="message">
        <%= render UI::AlertComponent.new(tone: :warning, description: " ", class: "mt-2") %>
      </template>
    <% end %>
  <% end %>
  <%= form.submit t("workspaces.notes.form.submit") %>
<% end %>
```

The label and the button's words come from your locale file, as the document form's do. Add them to the note's locale file from step 1, under the same `en:` key:

```yaml
# config/locales/en/notes.en.yml, beside activerecord:
en:
  workspaces:
    notes:
      form:
        content_label: "Content"
        submit: "Save note"
```

The `new` and `edit` views each render this partial.

- **`direct_upload_url`** is the route from step 2. Without it, `config/initializers/rich_text_attachments.rb` turns the editor's attachments off.
- **`blob_url_template`** is the uploader-only preview route, so the editor draws a new image from it. Lexxy's default template points at an Active Storage route that doesn't know the stored file's signed id.
- **`editor-messages`** refuses a file before it uploads if its type isn't allowed or it is over the size limit, and says why in the live region. `editor_messages_data(@workspace)` (`app/helpers/editor_messages_helper.rb`) writes the wrapper's controller, actions, types, limits and wording: the types and limits from `RichTextUploadsController.editor_limits`, and the wording from `stored_files.editor`. The live region has to be in the page, empty, from the first render.
- **`video-preview`**, on the same wrapper, shows a picked video's still, name and length while the writer works. See [Files in Documents](/docs/developer/files-in-documents).
- **The field's chrome and error.** `UI::FormFieldComponent` gives the editor its label, and shows the first of `@note.errors.messages_for(:content)`, where `write` puts its refusals. `**field.html_input_attrs` passes the label's and the error's wiring to the editor.

## 4. The save

```ruby
# app/controllers/workspaces/notes_controller.rb
module Workspaces
  class NotesController < ApplicationController
    include WorkspaceScoped

    def show
      @note = @workspace.notes.find(params[:id])
      authorize @note
    end

    def new
      authorize Note
      @note = @workspace.notes.build
    end

    def edit
      @note = @workspace.notes.find(params[:id])
      authorize @note
    end

    def create
      authorize Note
      @note = @workspace.notes.build(note_params.except(:content))
      save_note(:new)
    end

    def update
      @note = @workspace.notes.find(params[:id])
      authorize @note
      @note.assign_attributes(note_params.except(:content))
      save_note(:edit)
    end

    private

    def note_params
      params.expect(note: [ :content ])
    end

    def save_note(form)
      @note.write(note_params[:content].to_s, by: Current.user, workspace: @workspace)
      return redirect_to(workspace_note_path(@workspace, @note)) if @note.errors.none?

      render_refused(form)
    rescue ActiveRecord::RecordInvalid
      render_refused(form)
    end

    def render_refused(form)
      @note.content = @note.without_pasted(note_params[:content].to_s, by: Current.user)
      render form, status: :unprocessable_entity
    end
  end
end
```

Each action finds the note through `@workspace.notes`, never `Note.find`. `note_params` permits only `content` here; add your model's other attributes to it, and `note_params.except(:content)` assigns them before `write`.

- **Save the field only through `write`.** `write` is where every refusal, claim, copy and release happens. A field saved any other way, such as `update(content:)`, skips all of them: nothing claims the uploads it names, so the sweep destroys them, and nothing checks for a pasted blob. The default `stored_file_in_rich_text?` would then trust whatever was saved.
- **`write(html, by:, workspace:)`.** `by:` is the writer, and `workspace:` is the note's workspace, the request's `@workspace`; the model never reads `Current`. A file from another workspace is refused, and a `waiting` upload is claimed only by the user who uploaded it. [Writing a document](/docs/developer/files-in-documents#writing-a-document) lists what happens to each node.
- **Assign the other attributes before calling `write`.** `write` saves the record itself with `save!`, so it is what creates a new note. If the note fails its own validations, `save!` raises `ActiveRecord::RecordInvalid` and the whole write is rolled back.
- **A refusal does not raise.** `write` returns the note unsaved, with the reason in `errors` on `:content`. Nothing is claimed, copied or released, and the field still holds its saved value.
- **`without_pasted(html, by:)`** is the posted body without each node that `:file_pasted` refuses, and without each embed the writer (`by:`) can't see. Without `by:`, every embed is left out. Set it back on the field before you re-render the form, so the writer keeps what they typed and the editor doesn't draw a blob that is not theirs.
- **Showing the note.** `<%= @note.content %>` draws each stored file with `app/views/stored_files/_stored_file.html.erb`, the partial documents use. Each file is drawn as "being prepared" until processing finishes. Processing then broadcasts a refresh to the file's holder (`StoredFile::Processing`), so add `turbo_stream_from @note` to the note's page to redraw it then.

## 5. Specs to write

- **The upload route**, as a request spec modeled on `spec/requests/workspaces/projects/stored_file_uploads_spec.rb`:
  - Someone `NotePolicy#create?` allows (a member) gets a `waiting` `StoredFile` in the workspace, with themselves as uploader and no holder, and the answer's `attachable_sgid` is that file's.
  - Someone it refuses (a viewer), a non-member and a signed-out visitor each leave `ActiveStorage::Blob.count` and `StoredFile.count` unchanged.
  - Don't copy that spec's `expect_nothing_created` helper. `spec/code_smells/spec_helpers_are_defined_once_spec.rb` fails a helper defined with the same name and body in two spec files. Write your own in the new spec, under a name no other spec uses, for example `def blob_and_file_counts = [ ActiveStorage::Blob.count, StoredFile.count ]`, and assert `expect { ... }.not_to change { blob_and_file_counts }`.
- **The save**, as a request spec. Write the body's attachment node yourself, naming a file by its sgid:

  ```ruby
  def note_node(sgid) = %(<action-text-attachment sgid="#{sgid}" content-type="image/png"></action-text-attachment>)
  ```

  - Content naming the writer's own upload saves, and the upload's holder is now the note, in `processing`. Get the upload by posting to `workspace_note_uploads_path` first and reading `attachable_sgid` from the answer.
  - Content naming a blob the note never saved answers 422, with the `file_pasted` message, and the re-rendered form doesn't name that blob. Another workspace's logo blob is one: `create(:workspace, :with_logo).logo.blob`, named by its `attachable_sgid`. Assert the same on an edit (`patch`).
- **`Note#stored_file_visible_to?`**, as a model spec, one example per person, from `Workspace#opens_for?`:
  - yes: a current member of the note's workspace, in any role, a viewer included;
  - no: someone outside the workspace, a deactivated member, a member of a suspended workspace, a member of a deleted (discarded) workspace, and `nil`.

  An archived workspace still answers yes, as its pages still open.
- **Run `spec/code_smells/mutating_actions_are_authorized_spec.rb`.** It already covers the new route.

`spec/models/concerns/writes_rich_text_files_spec.rb` covers the concern's rules with a stand-in holder. You don't need to test them again for the note.

## The address the editor uses for older images

An image from before stored files is a bare Active Storage blob until it is [moved into a stored file](/docs/developer/files-upgrading#files-from-before-stored-files). Until then, the editor draws it from `RichTextImage.path`, a copy with its metadata stripped. If your app already serves those images from a route of its own, tell the editor to use that instead, in an initializer of your own:

```ruby
# config/initializers/older_images.rb
Rails.application.config.to_prepare do
  RichTextImage.editor_address = ->(blob) do
    file = CommunityFile.find_by(blob_id: blob.id)
    Rails.application.routes.url_helpers.community_file_path(file) if file
  end
end
```

`CommunityFile` and its route stand for your own.

- **Keep the `to_prepare` block.** Without it the app doesn't boot, because an initializer can't name a class in `app/models`. It also runs again each time development reloads your code, which clears the setting.
- **What it answers.** It is given the blob and returns the address as a string. For `nil` or a blank string, the editor uses the stock address.
- **The address must check for itself who may see the image.** The setting is given the blob and no user, and nothing in the base checks a request to your route. The route must refuse anyone who may not see the image, and serve a copy without the photo's metadata, such as its GPS location.
- **Only the editor uses it.** It is asked about every older image the editor would otherwise draw from `RichTextImage.path`. SVGs, and images named only by their address, keep the address they have. Readers still get the stock address. `write` stores the stock address too, whichever one the editor drew from. A model that saves its rich text without `write` stores what the editor posts, your address included.
- **An error in it is raised.** The edit page fails, and the saved text is unchanged.
- **Another host needs your content security policy.** Add it to `img_src` in `config/initializers/content_security_policy.rb`, or the browser blocks the image.

Once an image has been moved, the setting is no longer asked about it.

## Warnings

- **Never put the concern on `User`, `Workspace` or `Project`.** Their own file code assumes that every stored file they hold is their avatar or logo:
  - `Identity::StoredOriginal` (`app/lib/identity/stored_original.rb`) takes the newest file as the cropper's original, and releases every file the model holds when a new original is saved, or when the model switches from an uploaded picture to another source;
  - `Project#logo_file` is the newest stored file the project holds, and `Project#upload_logo!` destroys every earlier one.

  On one of those models, an image claimed into the field could become the logo, or a new logo could destroy the field's images. If the content belongs to one of them, put the field on a record of its own that belongs to it.
- **One holder, one audience, one written field.** `writes_rich_text_files` names one field, and calling it again replaces that name. `stored_file_visible_to?` answers for the whole record, not for a single field. A second field that takes files, or a field with a narrower audience, belongs on its own record.
- **Older images move by themselves.** A bare Active Storage blob already in the note's saved field becomes a stored file in the note's workspace, unless anything else embeds or attaches that blob. The daily `StoredFile::RehomeJob` does it, and so does `write` when the note is saved. Override `stored_file_visible_to?` before you deploy, as the note does: its default shows a file to its uploader alone, and a moved image has none unless the model names one, so nobody would see it. Until a blob is moved, and for a blob that is left alone, the node is drawn as before. A new field holds no such blobs, since the global upload route refuses images and PDFs. If notes share images, or you know who uploaded them, see [What a model says about its older files](/docs/developer/files-upgrading#what-a-model-says-about-its-older-files).
- **Key cached text on the rich text.** The job changes the note's text without touching the note, so a fragment cached on `note` would go on naming images that are gone. Use `cache note.content`.
