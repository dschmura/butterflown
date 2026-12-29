# Fork-owned: your product's routes live here. Upstream (modelrails_base)
# freezes this file after creation — add and rewrite routes freely in a fork
# without merge conflicts on config/routes.rb. See /docs/developer/forking.

# Static pages are one resource, shown by name: the constraint keeps the URLs
# at the top level, and the templates under app/views/pages are the allowlist
# (PagesController::PAGES). Add a page by adding its template, its name here,
# and its name to PAGES.
root to: "pages#show", defaults: { id: "home" }
resources :pages, only: :show, path: "", constraints: { id: /about|privacy|contact/ }

# The code of conduct, open to anyone so an invitee can read it before they have an account. /docs/developer/joining
resource :code_of_conduct, only: :show, path: "code-of-conduct"

# My Butterflown: the signed-in home outside any community. /docs/developer/screens
resource :home, only: :show

# Your photos: every photo of your own, and each image, for you alone. /docs/developer/memories
# The forms' dialog of them, before the photos so its name isn't read as one's id.
namespace :photos, as: :photo do
  resources :choices, only: :index
end
resources :photos, only: %i[index show create destroy]

# My mentions: every mention of you, to approve, take your name off or put it back. /docs/developer/mentions
resources :mentions, only: %i[index update]
