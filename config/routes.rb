Rails.application.routes.draw do
  # A holder's route into one of its file slots: `concerns :holds_files, controller: "…"`, a controller including UploadsToSlot.
  concern :holds_files do |options|
    resource :slot_upload, **options, path: "slots/:slot", only: :create
  end
  # For a controller that includes ArrangesSet.
  concern :holds_file_sets do |options|
    concerns :holds_files, **options
    resources :slot_files, **options, path: "slots/:slot/files", only: %i[update destroy]
  end

  passwords = Rails.configuration.x.authentication.passwords == :enabled

  mount Markdowndocs::Engine, at: "/docs"
  mount LetterOpenerWeb::Engine, at: "/letter_opener" if Rails.env.development?
  mount Lookbook::Engine, at: "/lookbook" if Rails.env.development?
  mount Biscuit::Engine, at: "/biscuit"

  # Shadows the Active Storage engine's UNAUTHENTICATED direct-upload endpoint
  # (SEC-7). Engine/railtie routes load after this file, so this declaration
  # wins; the engine's rails_direct_uploads_url helper still points here.
  post "/rails/active_storage/direct_uploads" => "direct_uploads#create"

  # Test-only harness exercising every form-draft field archetype (the real
  # adoption forms are text-only). Controller lives in spec/support/harness.
  resource :draft_harness, only: %i[show create], controller: "draft_harness" if Rails.env.test?

  # Test-only holder of file slots (spec/support/test_holders.rb), standing in for a fork's own.
  scope "/test_holders/:workspace_slug" do
    get "test_holders/:id", to: "test_holders#slots_page", as: :test_holder
    get "test_holders/:id/set", to: "test_holders#set_page", as: :test_holder_set
    resources(:test_holders, only: []) { concerns :holds_file_sets, controller: "test_holder_slot_uploads" }
    resources(:test_loose_holders, path: "loose_holders", only: []) { concerns :holds_files, controller: "test_loose_holder_slot_uploads" }
  end if Rails.env.test?

  resource :session, except: (passwords ? [] : [ :create ]) do
    scope module: :sessions do
      # Email-first sign-in (#1007): the lookup renders the next step, whose password form posts to sessions#create.
      resource :lookup, only: [ :create ]
    end
  end
  resource :access_request, only: %i[new create]
  resource :email_verification, only: [ :new, :show, :create ]

  # A WebAuthn ceremony is two creates on two nouns (#1007): the challenge the
  # authenticator signs, then what the signature earns — a credential, a
  # session, or a confirmation of the current one.
  namespace :passkeys do
    namespace :registration do
      resource :challenge, only: :create
      resource :credential, only: :create
    end
    namespace :authentication do
      resource :challenge, only: :create
      resource :session, only: :create
    end
    namespace :reauthentication do
      resource :challenge, only: :create
      resource :confirmation, only: :create
    end
  end

  resource :email_verification_resend, only: [ :create ]

  # Memory photos are served only here, through visibility; see MemoryPhotosController.
  resources :memory_photos, only: :show do
    resource :original, only: :show, module: :memory_photos
  end

  resource :magic_link, only: [ :create ]
  resource :password_reset, only: [ :create ] if passwords
  # GET only renders a confirmation; the session is a nested resource whose
  # create is the POST, so a mail scanner or prefetch can't burn the token or
  # sign anyone in (SEC-5). Registration keeps its POST on the callback itself.
  resources :magic_link_callbacks, param: :token, path: "magic_link_callback", only: [ :show ] do
    resource :session, only: [ :create ], module: :magic_link_callbacks
  end
  post "magic_link_callback/:token", to: "magic_link_callbacks#create"

  get "/auth/:provider/callback", to: "omniauth_callbacks#create"
  # OmniAuth fixes this path (on_failure); the page is its own controller's show (#1007).
  get "/auth/failure", to: "omniauth_failures#show", as: :omniauth_failure

  resource :passkey_prompt, only: [ :update ]

  # A pre-existing user's parked open-link join (Flow B): accept it (create) or
  # dismiss it (destroy). Both act only on the signed-in user's own session.
  resource :pending_join, only: [ :create, :destroy ]

  # Leaving and deleting an account. /docs/developer/leaving
  # A former member's own memories and reflections in each community they went from, for 90 days: download or delete.
  resources :exits, only: %i[index show], param: :slug do
    scope module: :exits do
      resources :memories, only: :destroy
      resources :reflections, only: :destroy
      resource :download, only: :show
    end
  end
  # Signing in while an account waits to be deleted asks first whether to cancel; then the goodbye.
  resource :deletion_question, only: %i[show create]
  resource :farewell, only: :show

  namespace :settings do
    # Deleting your account, after 30 days in which signing in asks whether to cancel.
    resource :account_deletion, only: %i[new create]
    resource :profile, only: [ :edit, :update ]
    resource :password, only: [ :new, :create, :edit, :update, :destroy ] if passwords
    # show is the picker hub the profile page lazy-loads (#1007).
    resource :avatar, only: [ :show, :update, :destroy ]
    resource :theme_preference, only: [ :edit, :update ]
    resource :notification_preferences, only: [ :edit, :update ]
    # How you appear when mentioned, chosen for each community you belong to. /docs/developer/mentions
    resource :mention_settings, only: [ :edit, :update ]
    # The people you blocked, in every community: widen a block, narrow it, or lift it. /docs/developer/blocks
    resources :blocks, only: [ :index, :update, :destroy ]
    namespace :preferences do
      resource :timezone, only: [ :update ]
    end
    resources :sessions, only: [ :index, :destroy ]
    resource :other_sessions, only: [ :destroy ]
    resource :reauthentication, only: [ :new, :create ]
    resource :reauthentication_code, only: [ :create ]
    resources :passkeys, only: [ :index, :destroy ]
    # Self-serve undo for "Don't invite me again", keyed on the address (#812).
    resources :invitation_blocks, only: [ :index, :destroy ]
    resources :connected_accounts, only: [ :index, :destroy ] do
      # Resending the verification email is a resend, created (#1007).
      scope module: :connected_accounts do
        resource :verification_resend, only: :create
      end
    end
    resource :connected_account_verification, only: [ :show, :create ], path: "connected_accounts/verify"
    resource :email_confirmation, only: [ :show, :destroy ]
    resources :notifications, only: [ :index, :update ] do
      # POST-only open-and-mark-read (#686): a GET here MUTATED (read_at), so
      # link prefetchers and mail scanners marked notifications read — the
      # same class of route the magic-link comment below refuses.
      scope module: :notifications do
        resource :reading, only: :create
      end
    end
    # Mark all read: readings for every unread notification, created at once
    # (#1007) — the bulk twin of the per-notification reading above.
    resource :notification_readings, only: :create
  end

  # A community's home is its memories: workspace_path opens the feed, not the template's Overview. /docs/developer/screens
  get "workspaces/:slug", to: "workspaces/memories#index", constraints: { slug: /(?!new\z)[^\/]+/ }
  # The template's Overview (its activity feed) stays reachable by address, out of the sidebar.
  get "workspaces/:slug/overview", to: "workspaces#show", as: :workspace_overview
  resources :workspaces, param: :slug, except: :show do
    scope module: :workspaces do
      # Archived is a state, so it is a singular resource: POST archives, DELETE restores (#1007).
      resource :archival, only: [ :create, :destroy ]
      # The logo picker hub and logo removal; saves post to workspaces#update, where the logo lives (#1007, #1402).
      resource :logo, only: [ :show, :destroy ]
      resources :members, only: [ :index, :edit, :update, :destroy ] do
        # Deactivating is members#destroy; reactivating creates a reactivation (#1007).
        scope module: :members do
          resource :reactivation, only: :create
          resource :ownership_transfer, only: [ :new, :create ]
          # An admin's view of one member: their moderation record, their preset, removing them for cause and
          # clearing what they posted afterwards. /docs/developer/moderation
          resource :record, only: :show
          resource :preset, only: :update
          resource :removal_for_cause, only: %i[new create]
          resource :memory_clearing, only: %i[new create]
        end
      end
      # The admins' side: what they have to handle, each item and what may be done about it, and what admins
      # did. /docs/developer/moderation
      resource :moderation, only: :show
      namespace :moderation do
        resources :removal_requests, only: :show do
          scope module: :removal_requests do
            resource :decision, only: :create
            resource :hide, only: :create
            resource :relay, only: %i[new create]
            resource :reveal, only: %i[new create]
          end
        end
        resources :flags, only: :show do
          scope module: :flags do
            resource :resolution, only: :create
            resource :hide, only: :create
            resource :reveal, only: %i[new create]
          end
        end
        resources :block_reports, only: :show do
          scope module: :block_reports do
            resource :resolution, only: :create
          end
        end
        # A photo an item is about, for those who handle it, whoever else may see it.
        resources :photos, only: :show
      end
      resource :audit_log, only: :show
      # An admin hiding what they came across, at once, with a reason; another admin decides.
      resources :direct_hides, only: %i[new create]
      resources :invitations, only: [ :new, :create, :destroy ] do
        scope module: :invitations do
          resource :resend, only: :create
        end
      end
      resources :join_links, only: [ :create, :destroy ]
      # Token in URL so the link is shareable; GET shows a confirmation page
      # (prevents URL prefetch / link unfurlers from triggering a join), POST
      # executes. Both use the same `workspace_join_path` helper.
      get  "joins/:token", to: "joins#show",   as: :join
      post "joins/:token", to: "joins#create"
      resource :settings, only: [ :edit, :update ]
      # A new member's first steps: the welcome, the code of conduct, mentions, their profile. /docs/developer/joining
      resource :joining, only: %i[show update]
      # Leaving this community, with the choice to take your name off what you shared. /docs/developer/leaving
      resource :leaving, only: %i[new create]
      resources :memories, only: %i[show new create edit update destroy] do
        # Taking part: reflecting, commenting, and hiding a whole memory for yourself. /docs/developer/screens
        scope module: :memories do
          resource :reflection, only: %i[new create edit update destroy]
          resources :comments, only: %i[create edit update destroy]
          resource :hide, only: %i[new create destroy]
          # The people mentioned on its parts, and mentioning someone. /docs/developer/mentions
          resources :mentions, only: %i[index new create destroy]
          # Its tags and a reflection's: adding one of the community's words or a new one, taking one off. /docs/developer/tags
          resources :tags, only: %i[index create destroy]
          # A memory that follows this one, which its upstream author can take off. /docs/developer/memories
          resources :links, only: :destroy
        end
      end
      # One part of a memory, or a reflection: hiding it for yourself, and keeping your reflection as your own.
      resources :memory_resources, only: [] do
        scope module: :memory_resources do
          resource :hide, only: %i[create destroy]
          resource :keeping, only: %i[new create]
        end
      end
      resources :removal_requests, only: %i[new create show] do
        scope module: :removal_requests do
          resource :answer, only: :create
          resource :escalation, only: :create
        end
      end
      resources :flags, only: %i[new create]
      # Images, PDFs and audio in a memory's words: uploaded and served here only. /docs/developer/memories
      resources :word_uploads, only: :create
      # Asking the site admins to allow one longer video. /docs/developer/longer-videos
      resource :longer_video_request, only: %i[new create show]
      resources :word_files, only: :show
      # Finding people and memories: the community's people and each person's page, and searching its
      # memories' words or choosing a tag, always inside what the viewer can see. /docs/developer/people, /docs/developer/browsing
      resources :people, only: %i[index show] do
        # Blocking them, then telling the admins only if the blocker wants to. /docs/developer/blocks
        scope module: :people do
          resource :block, only: %i[new create destroy]
          resource :block_report, only: %i[new create]
        end
      end
      # Someone blocked in another community, met again here: block them here too, or not. /docs/developer/blocks
      resources :block_prompts, only: :create
      resource :gallery, only: :show
      resource :timeline, only: :show
      resource :search, only: :show
      # Where Browse was, for links people kept.
      get :browse, to: redirect("/workspaces/%{workspace_slug}/search")
      # The memories "This follows from…" offers, narrowed by what the author types. /docs/developer/memories
      resources :follow_choices, only: :index
      resources :projects, param: :slug do
        scope module: :projects do
          resource :archival, only: [ :create, :destroy ]
          # Singular end-state resource for MY pin on this project (#686):
          # create/destroy are idempotent where the old PATCH :toggle_pin
          # flipped state on every retry. Hangs off the project (not a
          # membership id) because the controller resolves Current.user's own
          # membership regardless of any param.
          resource :pin, only: [ :create, :destroy ]
          resources :memberships, only: [ :index, :new, :create, :update, :destroy ]
          resources :invitations, only: [ :new, :create ]
          resources :resources, only: [ :index, :new, :create, :show, :edit, :update, :destroy ] do
            # Reordering updates the resource's position (#1007).
            scope module: :resources do
              resource :position, only: :update
            end
          end
          resource :tools, only: %i[edit update]
          # The editor's direct-upload URL: images become waiting stored files. See /docs/developer/stored-files.
          resources :stored_file_uploads, path: "files", only: :create
          resources :embeds, only: :create
          resource :clientside, only: %i[edit update]
          resources :client_invitations, only: %i[new create]
        end
      end
    end
  end

  get "invitations/:token/accept", to: "invitation_accepts#show", as: :accept_invitation
  post "invitations/:token/accept", to: "invitation_accepts#create"
  get "invitations/:token/decline", to: "invitation_declines#show", as: :decline_invitation
  post "invitations/:token/decline", to: "invitation_declines#create"
  # Blocking an inviter is reached only from the signed link in the invitee's
  # own invitation email; the token travels as a query parameter (#951/#916).
  resource :invitation_block, only: [ :show, :create ]

  resource :code_of_conduct, only: %i[show update], path: "code-of-conduct"

  # The editor sends a declared file's bytes here. Rails' log filters the token in the query string; a proxy's request log
  # doesn't, so it works for the uploader alone and for an hour (#916).
  put "files/upload" => "stored_files/uploads#update", as: :stored_file_upload

  # A stored file by its signed id; who may see it is its holder's answer. See /docs/developer/stored-files.
  resources :stored_files, path: "files", only: :show do
    resource :original, only: :show, module: :stored_files
    resource :preview, only: :show, module: :stored_files
    resource :details, only: %i[show update], module: :stored_files
    resource :poster, only: :create, module: :stored_files
    resources :captions, only: %i[create update destroy], module: :stored_files
    resource :transcript, only: :update, module: :stored_files
  end

  resources :embeds, only: :show

  resource :onboarding, only: %i[show update]
  namespace :onboarding do
    resource :workspace, only: %i[new create]
    resource :team,      only: %i[new create]
  end

  namespace :clientside do
    resources :projects, only: %i[index show] do
      resources :resources, only: %i[show], module: :projects
    end
  end

  # Instance operations: above the workspaces, never inside one. Controllers
  # here never include WorkspaceScoped and never set Current.workspace; see
  # /docs/developer/operations and extending.md §Pattern 4.
  namespace :operations do
    root to: "workspaces#index"
    resources :workspaces, param: :slug, only: %i[index show new create] do
      scope module: :workspaces do
        resource :suspension, only: %i[create destroy]
      end
    end
    resources :users, only: %i[index show] do
      scope module: :users do
        resource :lock,       only: :destroy
        resource :suspension, only: %i[create destroy]
      end
    end
    resources :activity_logs, only: :index
    resources :operatorships, only: %i[index create destroy]
    resources :longer_video_requests, only: :index do
      scope module: :longer_video_requests do
        resource :approval, only: :create
        resource :decline,  only: :create
      end
    end
    resources :access_requests, only: :index do
      scope module: :access_requests do
        resource :admission, only: :create
        resource :decline,   only: :create
      end
    end
  end

  # Fork seam: product routes (root, marketing pages, your features) live in
  # the fork-owned config/routes/app.rb. See /docs/developer/forking.
  draw(:app)

  # /up: Rails' health check for Kamal and uptime monitors (200 once booted, else 500), also 503 while an
  # original's key is gone (HealthController, /docs/developer/memories).
  get "up" => "health#show", as: :rails_health_check
end
