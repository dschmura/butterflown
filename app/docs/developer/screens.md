---
title: Screens
description: The community's memory feed and the page of one memory, how they read only what the viewer may see, sharing a memory, taking part in one (reflecting, commenting, hiding, asking for removal, flagging, keeping a reflection), My Butterflown, the community accent colour, and the Lakeside School seeds
keywords: screens feed memory page reading Memory::Feed Memory::Reading credit accent colour theme stone serif seeds Lakeside School development sign in content warning reflect reflection comment take down hide for me undo toast removal request ask to remove answer escalate flag keep as my own Memory::Reflecting MyButterflown SeenThrough actions
---

# Screens

The pages members use to read and share their community's memories, and My Butterflown, their home outside any community. Reflecting, commenting and the other actions arrive in later slices.

## The feed

A community's home, `/workspaces/:slug` (`workspace_path`), is its memories feed. It lists the memories the viewer may see, newest first, twenty to a page.

The template's Overview and Projects are gone from the community's sidebar, which holds Memories and Settings. Every link and redirect that leads to `workspace_path` now lands on the feed. The Overview page itself (`WorkspacesController#show`, its activity feed) stays reachable by address at `/workspaces/:slug/overview`, so its code and specs keep working; the Projects pages keep their routes.

Inside a community the footer is one quiet line: Privacy, Contact and the copyright. About, Docs and Cookie settings stay in the footer outside communities. Every cookie the app sets is necessary (`config/initializers/biscuit.rb`), so no consent control is needed on these pages; the consent banner still shows wherever Biscuit asks for it.

- It reads `Memory.visible_to(viewer)`, then `hiding_authors_blocked_by(viewer)`: someone you blocked drops out of your feed, but an anonymous memory stays, or the block would say who wrote it. See [memory visibility](/docs/developer/memory-visibility).
- `Memory::Feed` builds each card from one page of memories: the author's own first written words and first photo the viewer may see, and how many reflections and comments the viewer may see. Every count reads through `MemoryResource.reflections_for` and `Comment.visible_to`, so a number never counts something hidden from the reader.
- A resource with a content warning shows only its label in the feed. The words and photo wait for the memory's page.
- A card says "Only you" or "Specific people" when the memory isn't shared with the whole community, so an author can tell a draft at a glance.
- A card shows its counts only when there is something to count, read as a phrase ("1 reflection, 2 comments").
- Its "Read the memory" link carries the rest of its name for a screen reader, after the visible words: who it's from, the date, and any content warning.
- Every day shown, here and on the other pages, is the reader's own: `viewer_day(time)`, in the time zone kept from their browser, or UTC until one is known. A time's own `to_date` is UTC's day, which is already tomorrow in the American evening; `days_are_the_readers_own_spec.rb` catches it.
- A thin rule in the community's accent tops each card, so each community's feed looks its own.

## A memory's page

`/workspaces/:slug/memories/:id` shows one memory. A memory the viewer can't see answers exactly as one that doesn't exist: the redirect and "not found" message every missing record gets, so the answer never says one is there.

`Memory::Reading` loads what the page shows, all through what the viewer may see:

| On the page | Read through |
| --- | --- |
| The author's own words and photos | `MemoryResource.visible_to` |
| Reflections, each standing on its own with its writer's photos and its comments | `MemoryResource.visible_to`, then `reflection?` |
| Comments under the memory | `Comment.visible_to` |
| Names on a resource | `Mention.visible_to`, approved, and only where `name_shown?` |
| Tags on the memory and on each reflection | `Tagging.visible_to`, shown under each, inside any fold |

- Photos load only from `memory_photo_path`, the photo controller that asks `visible_to` on every request. See [memories](/docs/developer/memories#photos).
- A photo's date and place show only when its contributor shared them (`details_shown_to?`). The caption sits under the photo; the alt text describes it to someone who can't see it.
- **People go by their initials** (`credit_initials`), taken from the name the page shows, so someone anonymous or who removed their name has none. Their picture isn't used: a Gravatar's address holds a hash of its owner's email, and every reader's browser would ask Gravatar for it.
- **The side column** (`_side.html.erb`) gives when, where, who was there, the memory's tags and who can see it (`memory_audience_line`) beside the story, in one panel. On a narrow screen the names and tags come after the story, and when and where are a line under the title instead. Behind a content warning, when and where stay with the words; for someone who blocked the author there is no side column, and all of it waits in the fold.
- **Who was there** (`Reading#who_was_there`) lists everyone named on the author's own words and photos, once each, the author first; it isn't drawn when nobody is named. A photo still says who is in it, and a part behind a content warning of its own keeps its names there. A reflection keeps its own "With" line.
- **The photos stand together under the words**, the author's and a reflection's alike (`_parts.html.erb`, `_photo_grid.html.erb`), whichever was added first: one alone wide with its caption, several as squares. Six are shown, and the last counts the rest. Pressing one opens it whole in a dialog, with its caption, who is in it, its tags and Tags, and Previous, Next and the arrow keys go through them all (`photo_viewer_controller.js`, beside the shared `modal`). A photo with a content warning of its own stays out of the gallery (`photo_in_the_open?`), folded after it.
- **Their order** (`memory_resources.position`, `place_in_order`) is the one their author gives them, on the page, in the viewer and on the form; those without a place follow in the order they were added.
- **The menu on each photo** of a memory's form (`_photo_menu.html.erb`, `photo_steps_controller.js`) makes it the cover or not, and moves it earlier or later. A cover shows at once as the page will show it, large and before the others, and goes back to its own place when another is chosen. It writes the photo's hidden `cover` and `position` fields, saved with the form, and after a refused save the photos go back to the places they were given. A reflection's form has no menu, and neither has a page without script.
- **A photo opened larger** has its own "Use as the cover" and "Remove photo" (`_photo_tools.html.erb`). Removing, there or from the menu, takes it out of sight at once; a line says how many are removed, and Undo brings the last one back first. A saved photo has its `_destroy` ticked and goes when the form is saved; one still being added has its fieldset disabled, so it is never sent. Without script, or after a refused save, each saved photo shows a "Remove this photo" box instead.
- **Dragging** (`photo_drag_controller.js`) does what the menu's moves do, with a mouse. A photo is picked up only by its picture, so the text in its fields can still be selected, and let go on another it takes that one's place. Letting go anywhere else changes nothing.
- **A cover** (`memory_resources.cover`, one a memory by the index `index_memory_resources_on_one_cover`) is a photo its author chose to stand above the words, with its caption. The viewer opens on it first. Choosing another takes its place in the same save (`Memory::Composing#one_cover`). Behind a content warning of its own it is folded like any other.
- A photo not described yet, which only its author sees, goes by its number among theirs ("Photo 2", `photo_name`), so several can be told apart.
- A resource with a content warning is folded in a `details` element, closed until the reader opens it. No script is involved, so it works with the keyboard and a screen reader as the browser provides.
- What the viewer blocked is folded behind one line only they see, "Hidden because you blocked this person · Show", a native `details` they can open (`Memory::Reading#folded?`):
  - the whole body of a memory whose author they blocked;
  - a blocked person's reflection, with the comments under it;
  - a blocked person's comment.

  Nothing credited anonymously is ever folded, since the fold would say who wrote it. Only the viewer's own block folds: a block by the writer against the viewer already hides everything through `visible_to`.

### Credits

Every name on these pages comes from a model's `credit` (`Memory::Credit`), shown by `credit_label`: a name, "Name (former member)", "A former member" when they removed their name, or "A community member" for an anonymous memory. A page reads every credit from the community's memberships loaded once, so naming twenty people costs one query, not twenty.

## Sharing a memory

Someone whose preset may post (`MemoryPolicy#create?`) sees a question above the feed, from the list under `workspaces.memories.prompt.questions`, chosen by the day of the year, with a "Share a memory" button. It leads to the form at `/workspaces/:slug/memories/new`; the author changes or deletes a memory from `/workspaces/:slug/memories/:id/edit`, linked from its page.

The form writes through the models, never around them:

- **A new memory** goes through `Workspace#post_memory`, credited to the signed-in author. **A change** goes through `Memory#update`, after `MemoryPolicy#update?`, which only the author passes, whatever their preset has become since: their words and audience stay theirs. Adding a part asks `MemoryPolicy#add_parts?`, which also wants a preset that may post. In an archived or suspended community nobody changes or deletes anything.
- **While moderation holds it** (a hide in force, or any of the author's parts hidden), the form refuses with a plain line; deleting still works, as deleting settles it.
- **The author's own parts only.** `Memory::Composing` adds `own_resources`, the author's resources alone, and the form's nested attributes go through it. A part is one of the author's resources: their words, or one photo. An id belonging to someone else's resource, such as their [reflection](/docs/developer/memories#reflections) on the memory, is not found, so the form can never reach it. A memory keeps at least one of the author's parts: removing the last is refused (`needs_a_resource`).
- **Strong parameters** take the visibility, the guests choice, who may comment and who may reflect, the content warning, the people named, and each part's words or photo fields; a part's kind only when it is added. They never take the author, the community, anything moderation or deletion sets, or `kept_as_memory_id`. In a community that doesn't allow anonymous posting, `anonymous` is dropped from the parameters, and the model would refuse it even if it got through.
- **Private by default.** A new memory starts "Only me". Each choice of audience explains itself in a sentence.
- **Who will see it comes first.** A line at the top of the form says who will see the memory, and opens onto the choices. It turns amber once anyone but the author will. The save button says the same thing ("Save for myself", "Share with Ben Lund"), or "Save changes" while an existing memory keeps its audience. `memory_audience_controller.js` writes both from the choices and from the members ticked under "Who was there" (`Memory#named_by_author` for an author who can't name anyone now), since a member the author named sees a shared memory whatever its audience. Without script the line reads "Who can see it" and the button "Save memory", and everything still opens and works.
- **When** asks how exactly the author knows, then shows only the fields for that. CSS alone does it, so it works without script; what was typed under another choice is ignored. See [title, when and where](/docs/developer/memories#title-when-and-where).
- **Guests** are offered only with the whole community, the one audience that can open to them.
- **What only matters to viewers waits.** The content warning and "Replies" step out of view while the memory is "Only me", unless one is already set. "When", "Where", "[Who was there](/docs/developer/mentions#screens)" and "Follows from" sit under "Details, if you like", each open when it is filled in, and opened by a recovered draft that fills it. The details stand beside the writing where the form is wide enough (a container query, since the sidebar takes its share), and below it otherwise.
- **Keep as a draft**, beside the save button on a new memory once its audience is anyone but the author, saves it as Only me whatever audience was picked (which lets any people chosen go); a hint under the buttons says so. The draft shows under "Your drafts" on My Butterflown, and sharing it later is a change of audience.
- **Specific people.** The checklist, shown under "Specific people" once it is chosen, is `Workspace#people_to_name(by:)`: the community's current members, less the author and anyone the author blocked. Someone who blocked the author stays listed, as they are on the community's member list, so the list never tells; naming them gives them nothing their block doesn't already fold away. `MemoryAccess` refuses the author themselves, anyone missing or not a member, and anyone the author blocked. A "Find a person" box above the checklist narrows it by name, ignoring case and accents (`people_filter_controller.js`); the rows that don't match step out of view and stay in the form, so someone ticked stays ticked, the count goes to a polite status, and Enter in the box never sends the form. Choosing "Specific people" with nobody ticked asks for someone. While there is no one to pick, the choice is disabled and says why beside it, with a link to invite someone, in a new tab so nothing typed is lost, for whoever `InvitationPolicy#create?` passes. A memory already shared that way keeps it. Sharing any other way lets the names go, so they never come back on their own; withdrawing from people is changing who can see it.
- **Who may comment, and who may add a reflection,** are under "Replies": everyone who can see it (the default), or only the author. `CommentPolicy` and `ReflectionPolicy` hold them.
- **Anonymous**, offered only where the community allows it, explains itself in the code of conduct's words: an admin can find out who posted it only while a flag or a removal request about it is open, with a reason, logged where the other admins can see it.
- **Descriptions** are one short line, always in view, since people choose by them; a longer answer sits in a `<details>` beside what it explains ("How this works", "Which photos work").
- **Photos.** Up to ten at a time (`Memory::Composing::PHOTOS_AT_A_TIME`): "Photos" in the button's menu opens the browser's chooser, which takes several, or they can be dragged in together and dropped anywhere on the page but the writing box, which takes its own drops. The photos' part of the form, with an "Add more photos" button at its end, stays out of view until there is one. Each photo is a thumbnail, and pressing it opens it larger with its name, a description and the rest about it. A photo that is too big or past the ten is left out, and a status line says which; a dropped file that isn't a photo goes to the writing. Without script one photo can still be added each save. A description is needed once anyone but the author sees the memory (`MemoryResource#description_needed?`): a private memory's photos can wait, sharing it checks every photo the author has on it, sent with the form or not, and a part that isn't the author's always needs one. `memory_form_controller.js` asks for missing descriptions before the form goes, since a refused save loses every file chosen. After a refusal, picking the same photos again puts each back with its description, matched by name. With four photos or more, new and saved together, `photo_steps_controller.js` shows them as a grid: pressing a picture ticks it, those ticked are given one when and where from the box under the grid (a box left blank leaves what each has), and "Describe them one at a time" steps through their fields, Enter going on to the next. Each photo's own fields stay the only ones sent, so the server knows nothing of the grid. With three or fewer, without script, or when a save was refused, every photo's fields show. The caption, when and where sit under "About the photo", and when and where stay private unless "Show when and where with the photo" is ticked. Every photo is cleaned on the server like any upload, so a refusal (over 20 MB, over 100 megapixels, or one that can't be cleaned) comes back on that photo and in the summary as "Photo 3: …", with everything else the author typed kept and nothing stored; only the files must be chosen again, since a browser never refills a file field. A photo's refusals read as whole sentences through a `format` key (`config/initializers/error_messages.rb`).
- **Adding things.** One button under the writing, "Add photos, video and more" (`_add_menu.html.erb`, `memory_add_controller.js`), on a memory's form and a reflection's. Its menu offers photos, video, sound, a PDF and a link, each with its limit, and only what the community takes (`memory_adds`). All but photos go into the words, through the editor's own upload, so the same checks and refusals apply. "Link" asks for an address in a small field, adds `https://` when it is left off, and puts the link where the cursor is; a link to a video stays a link, not a player. The toolbar's own picture and file buttons are hidden on these two forms, since they would be a second way to do the same; a comment's box keeps them. Files can still be pasted or dropped into the writing. Without script the button stays hidden, and one photo can be added each save.
- **"Stuck?"** (`_stuck.html.erb`, `memory_question_controller.js`), under the memory form's writing, offers other questions, three at a time and two on a phone, from `workspaces.memories.form.stuck.questions`. Pressing one puts it in place of "What do you remember?" and the cursor in the writing. The question is the writing's label and nothing more: it is never saved, and a refused save goes back to the first one. The row steps out of view once anything is written or added, and comes back if it all goes. With four photos or more, "What do you remember?" becomes "Anything to say about them?". Without script the row stays hidden.
- **A comment's box** (`_comment_form.html.erb`, `comment_box_controller.js`) is one line until it is pressed, on the memory and on each reflection, then the full editor with the cursor in it. "Comment" under the story opens it too. A refused save sends it back open, with the focus on what is wrong, and once a comment is posted it is one line again. It is a `details` element, so it opens without script.
- **Sharing after a private save.** While a memory is "Only me", the side column on its author's page says so, with "Share it with others" (`may_share_with_others?`, not while moderation holds it). That opens the form with the audience choices open and the cursor on them (`?share=true`). Nothing changes until the author picks an audience and saves.
- **Words** are written with Lexxy's form helper and its own toolbar, with the `memory` preset (`app/javascript/memory_editor.js`): images, PDFs, audio and video upload through the community's route ([Words](/docs/developer/memories#words)), and there are no remote images, tables, code or headings. Lexxy asks for an image's description in its own dialog; leaving it blank marks the image decorative. The toolbar is one tab stop, and a hint under the words (tied to them by `aria-describedby`) says so. The arrow keys move along it, and Tab goes back to the words with the format kept. The writing area is 12rem tall, so it stays a reachable target under the link dialog. What's kept is in [Words](/docs/developer/memories#words).
- **A draft of the words** is kept in the tab (`sessionStorage`), under a key for this sign-in ([Drafts of the words](/docs/developer/memories#drafts-of-the-words)). It's tab-only and unreadable after you sign out, but not protected from code running on the page. It ends when the tab closes, after 48 hours, when the memory is saved, or on sign-out, in this tab or another. The notice offering it is a visible chip with Recover and Discard buttons, not a live region alone. It never holds photos: the photos section is left out of the draft, so neither files nor their descriptions are kept.
- **What a member writes stays out of the logs:** words, descriptions, when and where, the content warning and the people named are filtered parameters.
- **One content warning** over everything of the author's (`Memory#content_warning=`), previewed as the feed shows it while it's typed. On the memory's page, parts that share one warning fold together behind it.
- **Deleting** asks first, in plain words: it leaves everyone's view at once, and is gone for good after 90 days, the purge in [memories](/docs/developer/memories). It calls `discard!`, which starts that clock.

## Taking part

Below a memory, each reflection and each comment sits a quiet row of actions: the everyday ones as links (Write a reflection, Comment, Change), the rest under a native "More…" disclosure, each with one sentence from the code of conduct's "When something is wrong": Hide for me, Ask to remove, Flag. Every name starts with its visible words and ends with the item it acts on, visually hidden ("Comment on Dev Mehta's reflection from November 30, 2026"), so a list of links never repeats a name. The disclosure closes on Escape, returning focus to "More…", and on a click elsewhere (`disclosure` controller); "Comment" moves focus into the composer (`field-jump`). On wider screens a comment's row appears on hover or focus, and always on touch. `TakingPartHelper` offers an action only when its policy allows it, so an empty row renders nothing; the action itself is authorized again when it runs. Everything works without script, and nothing is broadcast: each action answers the person who took it, and every state survives a reload.

A page asks a policy about every item it shows. Two things keep that from costing a query per item: `TakingPartHelper#part_policy` hands each policy the viewer's membership, found once (`ApplicationPolicy#known_membership=`, only that user's own, in this community); and a record `Memory::Reading` read through `visible_to` for the viewer remembers it (`SeenThrough#seen_by?`), which the policies accept before asking the database. While it does, a question about it is asked once (`SeenThrough#answer_once`): moderation's hold on the memory, and who has blocked the viewer. A record found any other way, as when an action runs, is checked in full. The open removal requests are read once for the page. `spec/requests/workspaces/memory_page_queries_spec.rb` keeps one reflection and five at the same count.

- **Reflecting** (`/memories/:id/reflection`): the writer's words and photos, written, changed or deleted together through `Memory::Reflecting`, which reaches only the writer's own parts on the memory. It reuses the memory form's photo pieces: up to ten photos, each with its description, refused photos named. `ReflectionPolicy#create?`, `#update?` and `#destroy?` decide; a reflection is always credited by name, even on an anonymous memory. While moderation holds the memory or hides a part of theirs, changing is refused in a plain line and deleting still works. Deleting takes their words, their photos and the comments under it.
- **Commenting**: a composer under the memory and under each reflection, shown only when `CommentPolicy#create?` allows (the memory's comment rule, the preset, a block by the reflection's writer, moderation's hold). A comment goes under a reflection only if that reflection is on this memory and in sight. Its writer changes it; its writer, the memory's author or the reflection's writer takes it down, from a page that shows it and asks once (`CommentPolicy#edit?`).
- **Hide for me** (`PersonalHidePolicy`): a reflection goes at once; a whole memory asks first, saying its reflections and comments go with it, including later ones. Either way the next page starts with a notice in a polite status region, "Undo" focused, which stays until closed (`shared/_undo_notice`), and "Hidden by you" on My Butterflown lists each with "Show again", so closing it loses nothing.
- **Ask to remove** (`RemovalRequest`): about the memory's words or one photo, or a reflection; to the author or to the admins, each route explained in a sentence; with a reason; with "also hide it from me" ticked unless they untick it. A request about an anonymous memory's own part goes to the admins only, and the form never offers the author route. The author finds it under "Asked of you", reads the reason (never who asked: `RemovalRequestPolicy#show?`), sees the deadline as a date, and answers "Keep it", with an optional note, or "Remove it", with nothing chosen until they choose; changing it stays theirs to do on their own form. A request about an anonymous memory reaches its author only once an admin relays it, and then only to read: the admins decide it. On the resource, "Someone asked for this to be removed" links to the request when the viewer may read it, and otherwise says the admins have it. The requester sees each request and where it stands under "Your removal requests", and takes a kept or unanswered one to the admins.
- **Flag** (`Flag`): a memory, a reflection or a comment, with a reason, for the admins. Nothing changes for anyone else. Only a kind `Flag::FLAGGABLE_TYPES` names, and only one the flagger can see, is found; anything else is refused like something they can't see.
- **Keep as my own memory**: "Reflections you can keep" on My Butterflown lists the writer's reflections whose original is out of their sight, as `keepable_by?` decides. The page shows only their own words, says what comes along (their words and their photos) and what doesn't (nothing of the original author's), and says in general terms that a deleted memory, with its reflections, is gone for good 90 days later. It never gives a date or a reason, which would say whether the original was deleted, withdrawn or blocked. They choose "Only me" (the default) or the whole community.
- **Tags** (`/memories/:id/tags`): see [tags](/docs/developer/tags#screens).
- **Read-only communities**: in an archived or suspended community nobody reflects or comments, changes or takes down.
- **Strong parameters** never take who acted, the author, the requester, a recipient beyond the two routes, an outcome, a clock or a hide. An answer is "kept" or "removed", nothing else. Reasons, notes and comment and reflection words are filtered from the logs (`:reason`, `:note`, `:body`).
- **After a refused form** the page renders at the same address, where Turbo may morph it; `navigation_focus.js` then moves focus to the error summary, only after a refused submission and while focus is parked, as it does after a morphing redirect.
- **While moderation holds a memory**, a comment under it can't be changed, though its writer can still take it down.

### Linked memories

A memory's page offers "Write a memory that follows from this" to anyone who may post here; it opens the form with that memory chosen under "Follows from". A following memory names what it follows under its heading ("Follows from a memory by …"), and the memory it follows lists "Related memories" as feed cards, each only for a viewer who can see both ([memories](/docs/developer/memories#linked-memories)). Its author can take a link off from there. `Memory::Reading#follows` and `#related` read them, credits preloaded, so five following memories cost what one does.

## My Butterflown

`/home` is where signing in lands for anyone in a community (`ApplicationController#authenticated_home_path`; a deep link still returns the person where they were, and someone in no community yet goes on to set one up), the signed-in home outside any community, twenty memories to a page: the person's drafts (their "Only me" memories) and what they've shared, grouped by community, read through `Memory.visible_to`, so a community they've left drops out. The feed links to it. Taking part adds to it (`MyButterflown`), only from communities the person still belongs to: "Needs you" first, only when it has something ("Mentions", a count of the mentions waiting for their answer with a link to [their mentions](/docs/developer/mentions#screens); "Asked of you"; "Reflections you can keep"); then "Yours" (drafts and shared); then a closed "Set aside" ("Your removal requests", "Hidden by you"). Activity arrives with its slice.

## Colour and type

The direction is quiet, warm and archival, so photos and words carry the page.

- **Warm neutrals.** `_brand.css` maps the neutral tokens to Tailwind's stone family, sets the light page to a warm paper, and puts the dark page and its cards a step apart so a card lifts off the page. Every surface, border and body text colour follows, in both themes.
- **Memory text in a serif.** Memory words, reflections and page headings use `font-serif`, the system serif stack; interface text stays sans-serif. No web font is loaded.
- **A community's accent.** Each community has a hue, `primary_color` (0–360), picked on its profile. `Workspace::Accent` turns it into the two OKLCH shades the branded layout cascade reads, `--ws-primary-light` and `--ws-primary-dark`:
  - It searches for the lightest shade in the light theme, and the darkest in the dark theme, that still reads at 7.2:1 (AAA's 7:1, with room for renderers) as text on the page, on a card, on its own subtle tint, and as a fill under the text it carries.
  - It lowers chroma until the shade is in sRGB, so what renders is what was measured, never a browser's gamut mapping.
  - Hues differ in perceived lightness, which is why a fixed lightness failed AAA for greens and yellow-greens. `spec/models/workspace/accent_spec.rb` checks every hue, in both themes.
  - It measures against the surfaces `_brand.css` paints (`Workspace::Accent::PAPER`, `DARK_PAGE`, `DARK_CARD`); a spec fails if the two drift apart. The focus ring is the accent itself, so it clears 3:1 wherever the text clears 7:1.

A setting screen for the hue comes with community settings.

## Looking around: the Lakeside School seeds

In development, `bin/rails db:seed` plants Lakeside School, a made-up community, from `db/seeds/lakeside.rb`. It plants once; running it again changes nothing. It never runs in test or production.

To sign in as one of them, enter their email at `/session/new` and open the link from `/letter_opener`, where development mail lands. With `AUTH_PASSWORDS=enabled` in `.env`, each also signs in by password with `Lakeside-memories-2026`.

| Person | Email | Role | Preset |
| --- | --- | --- | --- |
| Ana Ruiz | `ana@lakeside.test` | Owner | |
| Ben Okafor | `ben@lakeside.test` | Admin | |
| Cleo Park | `cleo@lakeside.test` | Member | Contributor |
| Pat Lindqvist | `pat@lakeside.test` | Member | Participant |
| Dev Mehta | `dev@lakeside.test` | Member | Reader |
| Rosa Alvarez | `rosa@lakeside.test` | Guest | |
| Sam Whitfield | `sam@lakeside.test` | Left the community | |

What they planted:

- Ana's frozen-lake memory with a photo, Ben's reflection on it, and comments under both.
- Ben's regatta photo with its date and place shared, and Cleo named on it.
- Cleo's porch memory naming Ben, and an anonymous memory with a content warning.
- Pat's letter shared with Ana alone, and Ana's private draft.
- Sam's memory, credited to a former member since Sam left.

Signing in as different people shows the rules at work: Ana sees Pat's letter and her own draft, Rosa sees nothing until a memory is opened to guests, and nobody sees who wrote the anonymous memory.

The photos are soft gradients made when the seeds run, uploaded through the same cleaning as any photo, so no image file ships with the repo.
